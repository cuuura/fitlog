package com.fitlog.trainer

import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.TrainerFeedbacks
import com.fitlog.core.TrainerInvites
import com.fitlog.core.TrainerLinks
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.support.fitlogTest
import io.ktor.http.HttpStatusCode
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class TrainerDeletionTest {
    @Test
    fun trainer_account_deletion_keeps_member_programs_with_null_assigned_by() = fitlogTest {
        val p = linkedPair()
        val programId = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""").obj().s("programId")
        val inst = newId()
        p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"$inst","programId":"$programId","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)
        val s = p.c.createMemberSession(p.member)
        val fb = p.c.post("/v1/trainer/members/${p.member}/feedback", p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"x"}""").obj()
        p.c.post("/v1/feedback", p.member, """{"parentId":"${fb.s("id")}","body":"답"}""").expect(HttpStatusCode.Created)

        p.c.del("/v1/me", p.trainer).expect(HttpStatusCode.NoContent)

        transaction {
            val prog = Programs.selectAll().where { Programs.id eq UUID.fromString(programId) }.single()
            assertEquals(p.member, prog[Programs.ownerId])
            assertNull(prog[Programs.assignedBy])
            val instance = ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(inst) }.single()
            assertEquals(p.member, instance[ProgramInstances.userId])
            assertNull(instance[ProgramInstances.assignedBy])
            assertEquals(0L, TrainerLinks.selectAll().where { TrainerLinks.trainerId eq p.trainer }.count())
            assertEquals(0L, TrainerInvites.selectAll().where { TrainerInvites.trainerId eq p.trainer }.count())
            // 트레이너가 쓴 피드백과 거기 달린 답글은 지워진다
            assertEquals(0L, TrainerFeedbacks.selectAll().where { TrainerFeedbacks.memberId eq p.member }.count())
        }
        // 회원은 그대로 쓸 수 있다: 프로그램·인스턴스·세션
        assertEquals(HttpStatusCode.OK, p.c.get("/v1/programs/$programId", p.member).status)
        val one = p.c.get("/v1/program-instances/$inst", p.member).obj()
        assertNull(one["assignedBy"])
        assertEquals(HttpStatusCode.OK, p.c.get("/v1/sessions/${s.session}", p.member).status)
        assertEquals(0, p.c.get("/v1/me/trainers", p.member).obj().a("items").size)
        assertEquals(0, p.c.get("/v1/feedback", p.member).obj().a("items").size)
    }

    @Test
    fun member_account_deletion_removes_links_and_feedback() = fitlogTest {
        val p = linkedPair()
        val s = p.c.createMemberSession(p.member)
        p.c.post("/v1/trainer/members/${p.member}/feedback", p.trainer, """{"targetType":"SESSION","targetId":"${s.session}","body":"x"}""").expect(HttpStatusCode.Created)
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""").expect(HttpStatusCode.Created)

        p.c.del("/v1/me", p.member).expect(HttpStatusCode.NoContent)

        transaction {
            assertEquals(0L, TrainerLinks.selectAll().where { TrainerLinks.memberId eq p.member }.count())
            assertEquals(0L, TrainerFeedbacks.selectAll().where { TrainerFeedbacks.memberId eq p.member }.count())
            assertEquals(0L, Programs.selectAll().where { Programs.ownerId eq p.member }.count())
        }
        assertEquals(0, p.c.get("/v1/trainer/members", p.trainer).obj().a("items").size)
        p.c.get("/v1/trainer/members/${p.member}/overview", p.trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        // 트레이너 계정과 초대는 남는다
        assertEquals(1, p.c.get("/v1/trainer/invites", p.trainer).obj().a("items").size)
    }
}
