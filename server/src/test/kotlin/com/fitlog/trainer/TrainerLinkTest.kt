package com.fitlog.trainer

import com.fitlog.core.RateLimitConfig
import com.fitlog.core.TrainerInvites
import com.fitlog.module
import com.fitlog.session.arr
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.TestEnv
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonClient
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.testApplication
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TrainerLinkTest {
    // ---------------------------------------------------------------- 3.1 역할

    @Test
    fun trainer_can_be_enabled_and_disabled_and_me_reports_it() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val u = createUser()
        val me = c.get("/v1/me", u).expect(HttpStatusCode.OK).obj()
        assertEquals("false", me["trainerEnabled"]!!.jsonPrimitive.content)
        assertEquals("true", me["trainerSelfEnable"]!!.jsonPrimitive.content)

        // 켜기 전에는 트레이너 API 가 403
        c.get("/v1/trainer/members", u).expect(HttpStatusCode.Forbidden, "TRAINER_DISABLED")
        c.post("/v1/trainer/invites", u).expect(HttpStatusCode.Forbidden, "TRAINER_DISABLED")

        val on = c.put("/v1/me/trainer", u, """{"enabled":true}""").expect(HttpStatusCode.OK).obj()
        assertEquals("true", on["trainerEnabled"]!!.jsonPrimitive.content)
        assertEquals("true", c.get("/v1/me", u).obj()["trainerEnabled"]!!.jsonPrimitive.content)
        c.get("/v1/trainer/members", u).expect(HttpStatusCode.OK)

        val off = c.put("/v1/me/trainer", u, """{"enabled":false}""").expect(HttpStatusCode.OK).obj()
        assertEquals("false", off["trainerEnabled"]!!.jsonPrimitive.content)
        c.get("/v1/trainer/members", u).expect(HttpStatusCode.Forbidden, "TRAINER_DISABLED")
    }

    @Test
    fun disabling_with_active_members_is_conflict_until_link_ended() = fitlogTest {
        val p = linkedPair()
        p.c.put("/v1/me/trainer", p.trainer, """{"enabled":false}""").expect(HttpStatusCode.Conflict, "HAS_ACTIVE_MEMBERS")
        p.c.del("/v1/trainer/members/${p.member}", p.trainer).expect(HttpStatusCode.NoContent)
        p.c.put("/v1/me/trainer", p.trainer, """{"enabled":false}""").expect(HttpStatusCode.OK)
    }

    @Test
    fun self_enable_off_blocks_everyone_but_admin() = testApplication {
        val adminEmail = "admin-${UUID.randomUUID()}@test.local"
        application { module(TestEnv.config.copy(trainerSelfEnable = false, adminUsernames = setOf(adminEmail))) }
        startApplication()
        val c = jsonClient()
        val plain = createUser()
        val admin = createUser(adminEmail)

        val me = c.get("/v1/me", plain).obj()
        assertEquals("false", me["trainerSelfEnable"]!!.jsonPrimitive.content)
        c.put("/v1/me/trainer", plain, """{"enabled":true}""").expect(HttpStatusCode.Forbidden, "TRAINER_SELF_ENABLE_OFF")
        // 관리자는 본인도 켤 수 있고, 다른 사용자를 켜 줄 수 있다
        assertEquals("true", c.get("/v1/me", admin).obj()["trainerSelfEnable"]!!.jsonPrimitive.content)
        c.put("/v1/me/trainer", admin, """{"enabled":true}""").expect(HttpStatusCode.OK)
        c.put("/v1/admin/users/$plain/trainer", plain, """{"enabled":true}""").expect(HttpStatusCode.Forbidden)
        val res = c.put("/v1/admin/users/$plain/trainer", admin, """{"enabled":true}""").expect(HttpStatusCode.OK).obj()
        assertEquals("true", res["trainerEnabled"]!!.jsonPrimitive.content)
        assertEquals("true", c.get("/v1/me", plain).obj()["trainerEnabled"]!!.jsonPrimitive.content)
        // 켜진 뒤 끄는 것은 누구나
        c.put("/v1/me/trainer", plain, """{"enabled":false}""").expect(HttpStatusCode.OK)
    }

    // ---------------------------------------------------------------- 3.2 초대

    @Test
    fun invite_create_validates_and_lists() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t = createUser()
        c.enableTrainer(t)
        c.post("/v1/trainer/invites", t, """{"maxUses":0}""").expect(HttpStatusCode.BadRequest)
        c.post("/v1/trainer/invites", t, """{"maxUses":101}""").expect(HttpStatusCode.BadRequest)
        c.post("/v1/trainer/invites", t, """{"expiresInDays":0}""").expect(HttpStatusCode.BadRequest)
        c.post("/v1/trainer/invites", t, """{"expiresInDays":31}""").expect(HttpStatusCode.BadRequest)

        val inv = c.post("/v1/trainer/invites", t, """{"note":"김OO 회원","maxUses":3,"expiresInDays":30}""")
            .expect(HttpStatusCode.Created).obj()
        val code = inv.s("code")
        assertTrue(Regex("^[A-HJ-KM-NP-Z2-9]{8}$").matches(code), code) // 0 O 1 I L 제외
        assertEquals("ACTIVE", inv.s("state"))
        assertEquals("3", inv.s("maxUses"))
        assertEquals("0", inv.s("usedCount"))
        assertEquals("김OO 회원", inv.s("note"))

        val items = c.get("/v1/trainer/invites", t).expect(HttpStatusCode.OK).obj().a("items")
        assertEquals(1, items.size)
        assertEquals(code, items[0].str("code"))
        // 다른 사용자의 목록에는 보이지 않는다
        val other = createUser()
        c.enableTrainer(other)
        assertEquals(0, c.get("/v1/trainer/invites", other).obj().a("items").size)
        c.del("/v1/trainer/invites/${inv.s("id")}", other).expect(HttpStatusCode.NotFound)
    }

    @Test
    fun preview_and_accept_ignore_case_spaces_and_hyphens() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t = createUser()
        val m = createUser()
        c.enableTrainer(t)
        val code = c.post("/v1/trainer/invites", t).obj().s("code")
        val messy = " " + code.substring(0, 4).lowercase() + "-" + code.substring(4).lowercase() + " "

        val pv = c.get("/v1/trainer-invites/${messy.replace(" ", "%20")}", m).expect(HttpStatusCode.OK).obj()
        assertEquals(code, pv.s("code"))
        assertEquals(t.toString(), pv.o("trainer").s("id"))
        assertTrue(pv.o("trainer").s("displayName").isNotEmpty())

        val acc = c.post("/v1/trainer-invites/${code.lowercase()}/accept", m, """{"shareBody":false}""").expect(HttpStatusCode.Created).obj()
        assertEquals("false", acc.s("shareBody"))
        assertEquals(t.toString(), acc.o("trainer").s("id"))

        val mine = c.get("/v1/me/trainers", m).expect(HttpStatusCode.OK).obj().a("items")
        assertEquals(1, mine.size)
        assertEquals(acc.s("linkId"), mine[0].str("linkId"))
        // 초대 사용 횟수 증가
        val inv = c.get("/v1/trainer/invites", t).obj().a("items")[0]
        assertEquals("1", inv.str("usedCount"))
        assertEquals("USED_UP", inv.str("state"))
    }

    @Test
    fun invalid_unknown_revoked_expired_and_used_up_invites_are_404() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t = createUser()
        val m = createUser()
        c.enableTrainer(t)

        c.get("/v1/trainer-invites/ZZZZZZZZ", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
        c.get("/v1/trainer-invites/short", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
        c.post("/v1/trainer-invites/ZZZZZZZZ/accept", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")

        // 취소
        val revoked = c.post("/v1/trainer/invites", t).obj()
        c.del("/v1/trainer/invites/${revoked.s("id")}", t).expect(HttpStatusCode.NoContent)
        c.del("/v1/trainer/invites/${revoked.s("id")}", t).expect(HttpStatusCode.NoContent) // 멱등
        c.get("/v1/trainer-invites/${revoked.s("code")}", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
        c.post("/v1/trainer-invites/${revoked.s("code")}/accept", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")

        // 만료
        val expired = c.post("/v1/trainer/invites", t).obj()
        transaction {
            TrainerInvites.update({ TrainerInvites.id eq UUID.fromString(expired.s("id")) }) { it[expiresAt] = Instant.now().minusSeconds(60) }
        }
        c.get("/v1/trainer-invites/${expired.s("code")}", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
        c.post("/v1/trainer-invites/${expired.s("code")}/accept", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")

        val states = c.get("/v1/trainer/invites", t).obj().a("items").associate { it.str("id")!! to it.str("state") }
        assertEquals("REVOKED", states[revoked.s("id")])
        assertEquals("EXPIRED", states[expired.s("id")])

        // max_uses: 2 명까지만
        val limited = c.post("/v1/trainer/invites", t, """{"maxUses":2}""").obj().s("code")
        val m2 = createUser()
        val m3 = createUser()
        c.post("/v1/trainer-invites/$limited/accept", m).expect(HttpStatusCode.Created)
        c.post("/v1/trainer-invites/$limited/accept", m2).expect(HttpStatusCode.Created)
        c.get("/v1/trainer-invites/$limited", m3).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
        c.post("/v1/trainer-invites/$limited/accept", m3).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
    }

    @Test
    fun own_invite_and_already_linked_are_conflicts() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t = createUser()
        val m = createUser()
        c.enableTrainer(t)
        val code = c.post("/v1/trainer/invites", t, """{"maxUses":5}""").obj().s("code")
        c.get("/v1/trainer-invites/$code", t).expect(HttpStatusCode.Conflict, "INVITE_SELF")
        c.post("/v1/trainer-invites/$code/accept", t).expect(HttpStatusCode.Conflict, "INVITE_SELF")

        c.post("/v1/trainer-invites/$code/accept", m).expect(HttpStatusCode.Created)
        c.get("/v1/trainer-invites/$code", m).expect(HttpStatusCode.Conflict, "ALREADY_LINKED")
        c.post("/v1/trainer-invites/$code/accept", m).expect(HttpStatusCode.Conflict, "ALREADY_LINKED")
        // 사용 횟수는 늘지 않았다
        assertEquals("1", c.get("/v1/trainer/invites", t).obj().a("items")[0].str("usedCount"))

        // 트레이너 기능을 끈 트레이너의 초대는 쓸 수 없다(연결이 없는 다른 회원)
        val t2 = createUser()
        c.enableTrainer(t2)
        val code2 = c.post("/v1/trainer/invites", t2).obj().s("code")
        c.put("/v1/me/trainer", t2, """{"enabled":false}""").expect(HttpStatusCode.OK)
        c.get("/v1/trainer-invites/$code2", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID")
    }

    @Test
    fun concurrent_accepts_never_exceed_max_uses() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t = createUser()
        c.enableTrainer(t)
        val code = c.post("/v1/trainer/invites", t, """{"maxUses":2}""").obj().s("code")
        val members = (1..6).map { createUser() }
        val statuses = coroutineScope {
            members.map { m -> async { c.post("/v1/trainer-invites/$code/accept", m).status } }.awaitAll()
        }
        assertEquals(2, statuses.count { it == HttpStatusCode.Created }, statuses.toString())
        assertEquals(4, statuses.count { it == HttpStatusCode.NotFound }, statuses.toString())
        assertEquals(2, c.get("/v1/trainer/members", t).obj().a("items").size)
        assertEquals("2", c.get("/v1/trainer/invites", t).obj().a("items")[0].str("usedCount"))
    }

    @Test
    fun invite_preview_and_accept_use_the_auth_rate_limit_bucket() = testApplication {
        application { module(TestEnv.config.copy(rateLimits = RateLimitConfig(enabled = true, authPerMinute = 3, apiPerMinute = 1000))) }
        startApplication()
        val c = jsonClient()
        val m = createUser()
        repeat(3) { c.get("/v1/trainer-invites/ZZZZZZZZ", m).expect(HttpStatusCode.NotFound, "INVITE_INVALID") }
        c.get("/v1/trainer-invites/ZZZZZZZZ", m).expect(HttpStatusCode.TooManyRequests)
    }

    // ---------------------------------------------------------------- 연결 관리

    @Test
    fun member_lists_patches_and_ends_links_and_trainer_loses_access() = fitlogTest {
        val p = linkedPair()
        val c = p.c
        val patched = c.patch("/v1/me/trainers/${p.linkId}", p.member, """{"shareBody":false}""").expect(HttpStatusCode.OK).obj()
        assertEquals("false", patched.s("shareBody"))
        c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.OK)

        // 남의 연결은 건드릴 수 없다
        val stranger = createUser()
        c.patch("/v1/me/trainers/${p.linkId}", stranger, """{"shareBody":true}""").expect(HttpStatusCode.NotFound)
        c.del("/v1/me/trainers/${p.linkId}", stranger).expect(HttpStatusCode.NotFound)

        c.del("/v1/me/trainers/${p.linkId}", p.member).expect(HttpStatusCode.NoContent)
        assertEquals(0, c.get("/v1/me/trainers", p.member).obj().a("items").size)
        // 끝난 뒤 트레이너는 즉시 모든 회원 경로에서 404
        c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.get("/v1/trainer/members/${p.member}/sessions", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        assertEquals(0, c.get("/v1/trainer/members", p.trainer).obj().a("items").size)
        c.patch("/v1/me/trainers/${p.linkId}", p.member, """{"shareBody":true}""").expect(HttpStatusCode.NotFound)

        // 다시 초대받으면 새 연결이 된다
        val (_, link2) = c.connect(p.trainer, p.member)
        assertFalse(link2 == p.linkId)
        c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.OK)
    }

    @Test
    fun trainer_member_list_label_and_end_link() = fitlogTest {
        val p = linkedPair()
        val c = p.c
        val sess = c.createMemberSession(p.member, "2099-01-01T10:00:00Z")
        val list = c.get("/v1/trainer/members", p.trainer).expect(HttpStatusCode.OK).obj().a("items")
        assertEquals(1, list.size)
        val ms = list[0].jsonObjectOrFail()
        assertEquals(p.linkId, ms.s("linkId"))
        assertEquals(p.member.toString(), ms.o("member").s("id"))
        assertTrue(ms.o("member").s("email").isNotEmpty())
        assertEquals("true", ms.s("shareBody"))
        assertTrue(ms["lastSessionAt"] != null)
        assertEquals("0", ms.s("unreadFeedback"))
        assertTrue(sess.session.isNotEmpty())

        val patched = c.patch("/v1/trainer/members/${p.member}", p.trainer, """{"label":"  김OO  "}""").expect(HttpStatusCode.OK).obj()
        assertEquals("김OO", patched.s("label"))
        val cleared = c.patch("/v1/trainer/members/${p.member}", p.trainer, """{"label":""}""").expect(HttpStatusCode.OK).obj()
        assertNull(cleared["label"])

        c.del("/v1/trainer/members/${p.member}", p.trainer).expect(HttpStatusCode.NoContent)
        c.del("/v1/trainer/members/${p.member}", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        assertEquals(0, c.get("/v1/me/trainers", p.member).obj().a("items").size)
    }

    @Test
    fun one_member_can_have_several_trainers() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val t1 = createUser()
        val t2 = createUser()
        val m = createUser()
        c.enableTrainer(t1)
        c.enableTrainer(t2)
        c.connect(t1, m)
        c.connect(t2, m)
        assertEquals(2, c.get("/v1/me/trainers", m).obj().a("items").size)
        c.get("/v1/trainer/members/$m/overview", t1).expect(HttpStatusCode.OK)
        c.get("/v1/trainer/members/$m/overview", t2).expect(HttpStatusCode.OK)
    }

    private fun kotlinx.serialization.json.JsonElement.jsonObjectOrFail() = this as kotlinx.serialization.json.JsonObject
}
