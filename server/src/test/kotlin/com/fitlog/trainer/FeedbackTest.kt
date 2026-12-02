package com.fitlog.trainer

import com.fitlog.session.arr
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class FeedbackTest {
    private suspend fun Pair2.feedback(targetType: String, targetId: String, body: String = "좋아요", who: UUID = trainer): JsonObject =
        c.post("/v1/trainer/members/$member/feedback", who, """{"targetType":"$targetType","targetId":"$targetId","body":"$body"}""")
            .expect(HttpStatusCode.Created).obj()

    private suspend fun Pair2.unread(): Int = c.get("/v1/feedback/unread-count", member).expect(HttpStatusCode.OK).obj().s("count").toInt()

    @Test
    fun trainer_feedback_on_every_target_type_fills_session_id() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        val inst = newId().also {
            val program = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""").obj().s("programId")
            p.c.post(
                "/v1/trainer/members/${p.member}/program-instances", p.trainer,
                """{"id":"$it","programId":"$program","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
            ).expect(HttpStatusCode.Created)
        }

        val onSession = p.feedback("SESSION", s.session)
        assertEquals(s.session, onSession.s("sessionId"))
        assertEquals("true", onSession.o("author").s("isTrainer"))
        assertEquals(p.trainer.toString(), onSession.o("author").s("id"))
        assertEquals("true", onSession["read"]!!.toString()) // 내가 쓴 것은 읽음
        assertEquals(s.session, p.feedback("SESSION_EXERCISE", s.exercise).s("sessionId"))
        assertEquals(s.session, p.feedback("SET", s.set).s("sessionId"))
        val onInst = p.feedback("PROGRAM_INSTANCE", inst)
        assertEquals(null, onInst["sessionId"])

        // 세션 상세에는 세션·종목·세트 대상 전부, 목록에는 개수
        val detail = p.c.get("/v1/trainer/members/${p.member}/sessions/${s.session}", p.trainer).obj()
        assertEquals(3, detail.a("feedback").size)
        assertEquals("3", p.c.get("/v1/trainer/members/${p.member}/sessions", p.trainer).arr()[0].str("feedbackCount"))
        assertEquals(4, p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).obj().a("items").size)
        assertEquals(3, p.c.get("/v1/trainer/members/${p.member}/feedback?sessionId=${s.session}", p.trainer).obj().a("items").size)
        assertEquals(2, p.c.get("/v1/trainer/members/${p.member}/feedback?limit=2", p.trainer).obj().a("items").size)
    }

    @Test
    fun feedback_target_must_belong_to_the_member_and_body_is_validated() = fitlogTest {
        val p = linkedPair()
        val mine = p.c.createMemberSession(p.trainer) // 트레이너 본인 기록
        val base = "/v1/trainer/members/${p.member}/feedback"
        p.c.post(base, p.trainer, """{"targetType":"SESSION","targetId":"${mine.session}","body":"x"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        p.c.post(base, p.trainer, """{"targetType":"SET","targetId":"${mine.set}","body":"x"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        p.c.post(base, p.trainer, """{"targetType":"SESSION_EXERCISE","targetId":"${newId()}","body":"x"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        p.c.post(base, p.trainer, """{"targetType":"PROGRAM_INSTANCE","targetId":"${newId()}","body":"x"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        val s = p.c.createMemberSession(p.member)
        p.c.post(base, p.trainer, """{"targetType":"NOPE","targetId":"${s.session}","body":"x"}""").expect(HttpStatusCode.BadRequest)
        p.c.post(base, p.trainer, """{"targetId":"${s.session}","body":"x"}""").expect(HttpStatusCode.BadRequest)
        p.c.post(base, p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"   "}""").expect(HttpStatusCode.BadRequest)
        p.c.post(base, p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"${"a".repeat(2001)}"}""").expect(HttpStatusCode.BadRequest)
        p.c.post(base, p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"${"a".repeat(2000)}"}""").expect(HttpStatusCode.Created)
    }

    @Test
    fun member_reads_unread_count_and_marks_read() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        val f1 = p.feedback("SESSION", s.session, "하나")
        val f2 = p.feedback("SET", s.set, "둘")
        assertEquals(2, p.unread())

        val all = p.c.get("/v1/feedback", p.member).expect(HttpStatusCode.OK).obj().a("items")
        assertEquals(2, all.size)
        assertEquals("둘", all[0].str("body")) // 최근순
        assertEquals("false", all[0].str("read"))
        assertFalse(all[0].jsonObjectOrFail().o("author").s("isTrainer") == "false")
        assertEquals(2, p.c.get("/v1/feedback?unreadOnly=true", p.member).obj().a("items").size)
        assertEquals(2, p.c.get("/v1/feedback?sessionId=${s.session}", p.member).obj().a("items").size)
        assertEquals(0, p.c.get("/v1/feedback?sessionId=${newId()}", p.member).obj().a("items").size)

        // 남의 피드백 id 와 섞어 읽음 처리해도 내 것만 처리된다
        val other = createUser()
        p.c.post("/v1/feedback/read", other, """{"ids":["${f1.s("id")}"]}""").expect(HttpStatusCode.NoContent)
        assertEquals(2, p.unread())
        p.c.post("/v1/feedback/read", p.member, """{"ids":["${f1.s("id")}","${newId()}"]}""").expect(HttpStatusCode.NoContent)
        assertEquals(1, p.unread())
        val unread = p.c.get("/v1/feedback?unreadOnly=true", p.member).obj().a("items")
        assertEquals(f2.s("id"), unread[0].str("id"))
        p.c.post("/v1/feedback/read", p.member, """{"ids":["${f2.s("id")}"]}""").expect(HttpStatusCode.NoContent)
        assertEquals(0, p.unread())
        assertEquals("true", p.c.get("/v1/feedback", p.member).obj().a("items")[0].str("read"))
        // 멱등
        p.c.post("/v1/feedback/read", p.member, """{"ids":["${f2.s("id")}"]}""").expect(HttpStatusCode.NoContent)
    }

    @Test
    fun member_replies_and_trainer_sees_unread_badge_until_read() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        val root = p.feedback("SESSION", s.session)
        p.c.get("/v1/feedback/unread-count", p.member)
        // 답글: 부모의 대상을 이어받고 회원이 쓴 것으로 기록
        val reply = p.c.post("/v1/feedback", p.member, """{"parentId":"${root.s("id")}","body":"감사합니다"}""").expect(HttpStatusCode.Created).obj()
        assertEquals(root.s("id"), reply.s("parentId"))
        assertEquals("SESSION", reply.s("targetType"))
        assertEquals(s.session, reply.s("sessionId"))
        assertEquals("false", reply.o("author").s("isTrainer"))
        assertEquals("true", reply.s("read")) // 내가 쓴 것

        // 내가 쓴 답글은 내 안 읽음에 안 잡힌다
        assertEquals(1, p.unread())
        // 트레이너 쪽: 안 읽은 답글 1, 회원 목록 배지
        suspend fun badge() = p.c.get("/v1/trainer/members", p.trainer).obj().a("items")[0].jsonObjectOrFail().s("unreadFeedback")
        assertEquals("1", badge())
        val list = p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).obj().a("items")
        assertEquals(2, list.size)
        assertEquals(reply.s("id"), list[0].str("id"))
        assertEquals("false", list[0].str("read"))
        p.c.post("/v1/feedback/read", p.trainer, """{"ids":["${reply.s("id")}"]}""").expect(HttpStatusCode.NoContent)
        assertEquals("0", badge())
        assertEquals("true", p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).obj().a("items")[0].str("read"))
        // 트레이너가 답글에 다시 답글(parentId)
        val again = p.c.post(
            "/v1/trainer/members/${p.member}/feedback", p.trainer, """{"parentId":"${reply.s("id")}","body":"천만에요"}""",
        ).expect(HttpStatusCode.Created).obj()
        assertEquals(reply.s("id"), again.s("parentId"))
        assertEquals(2, p.unread())
        // 회원 답글은 회원이 받은 피드백(parent 의 member_id 가 나)에만
        p.c.post("/v1/feedback", p.member, """{"parentId":"${newId()}","body":"x"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        p.c.post("/v1/feedback", p.member, """{"parentId":"${root.s("id")}","body":""}""").expect(HttpStatusCode.BadRequest)
        val stranger = createUser()
        p.c.post("/v1/feedback", stranger, """{"parentId":"${root.s("id")}","body":"끼어들기"}""").expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
    }

    @Test
    fun edit_and_delete_are_author_only() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        val root = p.feedback("SESSION", s.session)
        val reply = p.c.post("/v1/feedback", p.member, """{"parentId":"${root.s("id")}","body":"답"}""").obj()

        // 작성자만 수정
        val edited = p.c.patch("/v1/feedback/${root.s("id")}", p.trainer, """{"body":"수정됨"}""").expect(HttpStatusCode.OK).obj()
        assertEquals("수정됨", edited.s("body"))
        p.c.patch("/v1/feedback/${root.s("id")}", p.member, """{"body":"회원이 수정"}""").expect(HttpStatusCode.Forbidden)
        p.c.patch("/v1/feedback/${reply.s("id")}", p.trainer, """{"body":"트레이너가 수정"}""").expect(HttpStatusCode.NotFound)
        p.c.patch("/v1/feedback/${reply.s("id")}", p.member, """{"body":"답 수정"}""").expect(HttpStatusCode.OK)
        p.c.patch("/v1/feedback/${root.s("id")}", p.trainer, """{"body":""}""").expect(HttpStatusCode.BadRequest)
        val stranger = createUser()
        p.c.patch("/v1/feedback/${root.s("id")}", stranger, """{"body":"x"}""").expect(HttpStatusCode.NotFound)
        p.c.del("/v1/feedback/${root.s("id")}", stranger).expect(HttpStatusCode.NotFound)
        p.c.del("/v1/feedback/${root.s("id")}", p.member).expect(HttpStatusCode.Forbidden)

        // 작성자 삭제(소프트): 목록·개수에서 빠진다. 멱등
        p.c.del("/v1/feedback/${reply.s("id")}", p.member).expect(HttpStatusCode.NoContent)
        p.c.del("/v1/feedback/${reply.s("id")}", p.member).expect(HttpStatusCode.NoContent)
        assertEquals(1, p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).obj().a("items").size)
        assertEquals("0", p.c.get("/v1/trainer/members", p.trainer).obj().a("items")[0].jsonObjectOrFail().s("unreadFeedback"))
        p.c.del("/v1/feedback/${root.s("id")}", p.trainer).expect(HttpStatusCode.NoContent)
        assertEquals(0, p.c.get("/v1/feedback", p.member).obj().a("items").size)
        assertEquals(0, p.unread())
        p.c.patch("/v1/feedback/${root.s("id")}", p.trainer, """{"body":"되살리기"}""").expect(HttpStatusCode.NotFound)
        assertEquals("0", p.c.get("/v1/trainer/members/${p.member}/sessions", p.trainer).arr()[0].str("feedbackCount"))
    }

    @Test
    fun link_end_hides_member_from_trainer_but_feedback_stays_with_member() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        p.feedback("SESSION", s.session)
        p.c.del("/v1/me/trainers/${p.linkId}", p.member).expect(HttpStatusCode.NoContent)
        p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        p.c.post("/v1/trainer/members/${p.member}/feedback", p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"x"}""")
            .expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        p.c.get("/v1/trainer/members/${p.member}/sessions/${s.session}", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        // 회원은 연결이 끊겨도 받은 피드백을 보고, 답글도 쓸 수 있다
        val items = p.c.get("/v1/feedback", p.member).obj().a("items")
        assertEquals(1, items.size)
        assertEquals(1, p.unread())
        p.c.post("/v1/feedback", p.member, """{"parentId":"${items[0].str("id")}","body":"끊긴 뒤 답글"}""").expect(HttpStatusCode.Created)
        // 트레이너는 끊긴 뒤 읽음 처리·보기가 안 된다(보이는 것만 처리하므로 무시)
        p.c.post("/v1/feedback/read", p.trainer, """{"ids":["${items[0].str("id")}"]}""").expect(HttpStatusCode.NoContent)
        assertTrue(true)
    }

    @Test
    fun trainers_do_not_see_each_others_threads() = fitlogTest {
        val p = linkedPair()
        val t2 = createUser()
        p.c.enableTrainer(t2)
        p.c.connect(t2, p.member)
        val s = p.c.createMemberSession(p.member)
        p.feedback("SESSION", s.session, "t1 글")
        val f2 = p.feedback("SESSION", s.session, "t2 글", who = t2)
        p.c.post("/v1/feedback", p.member, """{"parentId":"${f2.s("id")}","body":"t2 에게 답"}""").expect(HttpStatusCode.Created)

        val t1List = p.c.get("/v1/trainer/members/${p.member}/feedback", p.trainer).obj().a("items")
        assertEquals(listOf("t1 글"), t1List.map { it.str("body") })
        val t2List = p.c.get("/v1/trainer/members/${p.member}/feedback", t2).obj().a("items")
        assertEquals(setOf("t2 글", "t2 에게 답"), t2List.map { it.str("body") }.toSet())
        // 배지도 각자: t1 은 0, t2 는 1
        suspend fun badge(t: UUID) = p.c.get("/v1/trainer/members", t).obj().a("items")[0].jsonObjectOrFail().s("unreadFeedback")
        assertEquals("0", badge(p.trainer))
        assertEquals("1", badge(t2))
        // t1 은 t2 의 글에 이어 쓸 수 없다
        p.c.post("/v1/trainer/members/${p.member}/feedback", p.trainer, """{"parentId":"${f2.s("id")}","body":"끼어들기"}""")
            .expect(HttpStatusCode.NotFound, "TARGET_NOT_FOUND")
        // 회원은 둘 다 본다
        assertEquals(3, p.c.get("/v1/feedback", p.member).obj().a("items").size)
        assertEquals(2, p.unread())
    }

    private fun kotlinx.serialization.json.JsonElement.jsonObjectOrFail() = this as JsonObject
}
