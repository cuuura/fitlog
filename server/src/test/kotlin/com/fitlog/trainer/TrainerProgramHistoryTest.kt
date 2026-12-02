package com.fitlog.trainer

import com.fitlog.core.ProgramRevisions
import com.fitlog.session.obj
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import com.fitlog.support.fitlogTest
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** program-history.md 0·1절: 트레이너 배정·수정은 actor TRAINER, label = 트레이너 표시 이름 */
class TrainerProgramHistoryTest {
    @Test
    fun trainer_assign_and_edit_record_trainer_actor_with_display_name() = fitlogTest {
        val p = linkedPair()
        val programId = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()}}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        p.c.put("/v1/trainer/members/${p.member}/programs/$programId", p.trainer, """{"definition":${programDef("Edited")}}""")
            .expect(HttpStatusCode.OK)
        // 같은 내용 재전송은 이력을 늘리지 않는다
        p.c.put("/v1/trainer/members/${p.member}/programs/$programId", p.trainer, """{"definition":${programDef("Edited")}}""")
            .expect(HttpStatusCode.OK)

        val rows = transaction {
            ProgramRevisions.selectAll().where { ProgramRevisions.programId eq UUID.fromString(programId) }
                .orderBy(ProgramRevisions.revision, SortOrder.ASC).toList()
        }
        assertEquals(listOf(1, 2), rows.map { it[ProgramRevisions.revision] })
        assertEquals(listOf("TRAINER", "TRAINER"), rows.map { it[ProgramRevisions.actor] })
        assertTrue(rows[0][ProgramRevisions.actorLabel]!!.isNotEmpty())
        assertEquals("Edited", rows[1][ProgramRevisions.name])
        // 회원이 보는 이력에도 같은 모양
        val list = p.c.get("/v1/programs/$programId/revisions", p.member).expect(HttpStatusCode.OK)
        assertTrue(kotlinx.serialization.json.Json.parseToJsonElement(list.bodyAsText()).toString().contains("\"actor\":\"TRAINER\""))
        assertEquals(2, p.c.get("/v1/programs/$programId", p.member).obj()["revision"]!!.jsonPrimitive.int)
    }
}

