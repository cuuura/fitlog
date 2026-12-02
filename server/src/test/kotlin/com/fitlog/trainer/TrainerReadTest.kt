package com.fitlog.trainer

import com.fitlog.core.Ids
import com.fitlog.session.arr
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonClient
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TrainerReadTest {
    private val readPaths = listOf(
        "overview", "sessions", "body/measurements", "program-instances", "programs",
        "analysis/dashboard", "stats/progress?exerciseId=$SQUAT_ID", "feedback",
    )

    @Test
    fun unlinked_members_are_404_on_every_member_path() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val trainer = createUser()
        val stranger = createUser()
        c.enableTrainer(trainer)
        for (path in readPaths) {
            c.get("/v1/trainer/members/$stranger/$path", trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        }
        val sid = newId()
        c.get("/v1/trainer/members/$stranger/sessions/$sid", trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.get("/v1/trainer/members/$stranger/program-instances/$sid/plan", trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.post("/v1/trainer/members/$stranger/programs", trainer, """{"definition":${programDef()}}""").expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.post("/v1/trainer/members/$stranger/feedback", trainer, """{"targetType":"SESSION","targetId":"$sid","body":"x"}""")
            .expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.patch("/v1/trainer/members/$stranger", trainer, """{"label":"x"}""").expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.del("/v1/trainer/members/$stranger", trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        // 없는 사용자도 같은 응답(존재 여부를 숨긴다)
        c.get("/v1/trainer/members/${UUID.randomUUID()}/overview", trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
    }

    @Test
    fun trainer_not_enabled_is_403_before_link_check() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val u = createUser()
        c.get("/v1/trainer/members/${createUser()}/overview", u).expect(HttpStatusCode.Forbidden, "TRAINER_DISABLED")
    }

    @Test
    fun another_trainers_member_is_404_for_a_third_trainer() = fitlogTest {
        val p = linkedPair()
        val other = createUser()
        p.c.enableTrainer(other)
        p.c.get("/v1/trainer/members/${p.member}/overview", other).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        p.c.get("/v1/trainer/members/${p.member}/sessions", other).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
    }

    @Test
    fun share_body_false_blocks_body_read_but_not_records() = fitlogTest {
        val p = linkedPair(shareBody = false)
        val c = p.c
        c.post("/v1/body/measurements", p.member, """{"id":"${newId()}","measuredAt":"2026-11-26T07:00:00Z","weightKg":80}""").expect(HttpStatusCode.Created)
        c.get("/v1/trainer/members/${p.member}/body/measurements", p.trainer).expect(HttpStatusCode.Forbidden, "BODY_NOT_SHARED")
        val ov = c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.OK).obj()
        assertEquals("false", ov.s("shareBody"))
        assertNull(ov["latestBody"])
        assertNull(ov.o("big3")["bodyweightKg"]) // 체중이 3대 요약으로 새지 않는다
        c.createMemberSession(p.member)
        assertEquals(1, c.get("/v1/trainer/members/${p.member}/sessions", p.trainer).expect(HttpStatusCode.OK).arr().size)

        // 회원이 공유를 켜면 즉시 보인다
        c.patch("/v1/me/trainers/${p.linkId}", p.member, """{"shareBody":true}""").expect(HttpStatusCode.OK)
        val list = c.get("/v1/trainer/members/${p.member}/body/measurements", p.trainer).expect(HttpStatusCode.OK).arr()
        assertEquals(1, list.size)
        assertEquals("80.0", list[0].str("weightKg"))
        val ov2 = c.get("/v1/trainer/members/${p.member}/overview", p.trainer).obj()
        assertEquals("80.0", ov2.o("latestBody").s("weightKg"))
        assertEquals("80.0", ov2.o("big3").s("bodyweightKg"))
    }

    @Test
    fun read_endpoints_return_the_members_own_data() = fitlogTest {
        val p = linkedPair()
        val c = p.c
        val s1 = c.createMemberSession(p.member, "2026-11-20T10:00:00Z")
        val s2 = c.createMemberSession(p.member, "2026-11-26T10:00:00Z")
        // 트레이너 본인의 세션은 회원 목록에 섞이지 않는다
        c.createMemberSession(p.trainer, "2026-11-27T10:00:00Z")

        val list = c.get("/v1/trainer/members/${p.member}/sessions", p.trainer).expect(HttpStatusCode.OK).arr()
        assertEquals(listOf(s2.session, s1.session), list.map { it.str("id") })
        assertEquals("0", list[0].str("feedbackCount"))

        // from/to
        val ranged = c.get("/v1/trainer/members/${p.member}/sessions?from=2026-11-25T00:00:00Z&to=2026-11-30T00:00:00Z", p.trainer).arr()
        assertEquals(listOf(s2.session), ranged.map { it.str("id") })
        c.get("/v1/trainer/members/${p.member}/sessions?limit=0", p.trainer).expect(HttpStatusCode.BadRequest)

        val detail = c.get("/v1/trainer/members/${p.member}/sessions/${s1.session}", p.trainer).expect(HttpStatusCode.OK).obj()
        assertEquals(s1.session, detail.s("id"))
        assertEquals(1, detail.a("exercises").size)
        assertEquals(0, detail.a("feedback").size)
        // 트레이너 자기 세션 id 로는 못 읽는다
        val mine = c.createMemberSession(p.trainer)
        c.get("/v1/trainer/members/${p.member}/sessions/${mine.session}", p.trainer).expect(HttpStatusCode.NotFound)

        val ov = c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.OK).obj()
        assertEquals(p.member.toString(), ov.o("member").s("id"))
        assertEquals(2, ov.a("recentSessions").size)
        assertNotNull(ov["big3"])
        assertEquals(3, ov.o("big3").a("lifts").size)

        // 통계·분석은 회원 기준
        c.get("/v1/trainer/members/${p.member}/stats/progress?exerciseId=${UUID.randomUUID()}", p.trainer).expect(HttpStatusCode.NotFound)
        c.get("/v1/trainer/members/${p.member}/stats/progress", p.trainer).expect(HttpStatusCode.BadRequest)
        val dash = c.get("/v1/trainer/members/${p.member}/analysis/dashboard", p.trainer).expect(HttpStatusCode.OK).obj()
        val own = c.get("/v1/analysis/dashboard", p.member).obj()
        // 회원이 보는 것과 같다(생성 시각만 다름)
        assertEquals(JsonObject(own - "generatedAt"), JsonObject(dash - "generatedAt"))
        c.get("/v1/trainer/members/${p.member}/analysis/nope", p.trainer).expect(HttpStatusCode.NotFound)
        c.get("/v1/trainer/members/${p.member}/analysis/plateau?weeks=0", p.trainer).expect(HttpStatusCode.BadRequest)
    }

    @Test
    fun program_reads_and_plan_come_from_the_member() = fitlogTest {
        val p = linkedPair()
        val c = p.c
        val programId = c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        val inst = newId()
        c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"$inst","programId":"$programId","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)

        val list = c.get("/v1/trainer/members/${p.member}/program-instances", p.trainer).expect(HttpStatusCode.OK).arr()
        assertEquals(1, list.size)
        assertEquals("true", list[0].str("assignedByMe"))
        assertEquals(p.trainer.toString(), list[0].o("assignedBy").s("id"))
        val plan = c.get("/v1/trainer/members/${p.member}/program-instances/$inst/plan?count=2", p.trainer).expect(HttpStatusCode.OK).arr()
        assertEquals(2, plan.size)
        assertEquals("1", plan[0].str("planSeq"))
        // 트레이너 자신의 인스턴스 id 로 회원 경로를 부르면 404
        val own = c.get("/v1/trainer/members/${p.member}/program-instances/${Ids.newId()}/plan", p.trainer)
        assertEquals(HttpStatusCode.NotFound, own.status)
        assertEquals(1, c.get("/v1/trainer/members/${p.member}/programs", p.trainer).arr().size)
        assertEquals("ACTIVE", c.get("/v1/trainer/members/${p.member}/program-instances/$inst", p.trainer).obj().s("status"))

        val apis = (c.get("/v1/trainer/members", p.trainer).obj().a("items")[0] as kotlinx.serialization.json.JsonObject).a("activePrograms")
        assertEquals(1, apis.size)
        assertEquals("true", apis[0].str("assignedByMe"))
    }
}
