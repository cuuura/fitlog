package com.fitlog.trainer

import com.fitlog.core.AppUsers
import com.fitlog.session.arr
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.fitlogTest
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonObject
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/** contracts/v1.2/program-history.md 0·3절: 트레이너가 건드린 인스턴스 변경의 주체는 TRAINER(표시 이름) */
class TrainerInstanceHistoryTest {
    private fun JsonArray.ofKind(kind: String) = filter { it.jsonObject.str("kind") == kind }.map { it.jsonObject }

    @Test
    fun trainer_start_and_edits_are_recorded_with_trainer_actor_and_member_start_as_user() = fitlogTest {
        val p = linkedPair()
        val programId = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        val inst = newId()
        p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"$inst","programId":"$programId","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/$inst", p.trainer, """{"adjust":{"working":{"squat":90}}}""")
            .expect(HttpStatusCode.OK)
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/$inst", p.trainer, """{"status":"PAUSED"}""")
            .expect(HttpStatusCode.OK)

        val trainerName = transaction { AppUsers.selectAll().where { AppUsers.id eq p.trainer }.single().displayNameOf() }
        val list = p.c.get("/v1/program-instances/$inst/changes", p.member).expect(HttpStatusCode.OK).arr()
        for (kind in listOf("START", "ADJUST", "STATUS")) {
            val row = list.ofKind(kind).single()
            assertEquals("TRAINER", row.str("actor"), kind)
            assertEquals(trainerName, row.str("actorLabel"), kind)
        }
        assertNotNull(list.ofKind("ADJUST").single()["before"])

        // 회원이 앱에서 되돌리면 REVERT 의 주체는 USER
        val adjust = list.ofKind("ADJUST").single()
        val res = p.c.post("/v1/program-instances/$inst/changes/${adjust.str("id")}/revert", p.member, "{}").expect(HttpStatusCode.OK).obj()
        val after = p.c.get("/v1/program-instances/$inst/changes", p.member).arr()
        assertEquals("USER", after.ofKind("REVERT").single().str("actor"))
        assertEquals(res.str("revertChangeId"), after.ofKind("REVERT").single().str("id"))
    }
}
