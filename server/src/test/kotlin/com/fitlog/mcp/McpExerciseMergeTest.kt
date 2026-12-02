package com.fitlog.mcp

import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.support.auth
import io.ktor.client.request.post
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage5-merge.md 5절·7절(MCP, 별칭 이름 일치) */
class McpExerciseMergeTest {
    private fun mkEx(owner: UUID?, name: String): UUID {
        val id = Ids.newId()
        transaction {
            Exercises.insert {
                it[Exercises.id] = id; it[ownerId] = owner; it[nameKo] = name; it[type] = "MACHINE"
                it[primaryMuscle] = "LATS"; it[secondaryMuscles] = emptyList()
                it[createdAt] = Times.now(); it[updatedAt] = Times.now(); it[serverSeq] = ChangeSeq.next
            }
        }
        return id
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content

    @Test
    fun request_is_pending_until_app_approves_then_alias_resolves_in_log_session() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = true)
        val sid = c.mcpInit(conn.access)
        val uid = conn.userId
        suspend fun call(tool: String, args: String) = c.mcpCall(conn.access, sid, tool, args).result()
        val tag = UUID.randomUUID().toString().take(6)
        val from = mkEx(uid, "MAG 그립 랫풀다운 $tag")
        val into = mkEx(null, "랫풀다운 $tag")

        // 기본 제공 종목은 원본이 될 수 없다
        assertTrue(call("request_exercise_merge", """{"fromExerciseId":"$into","intoExerciseId":"$from","reason":"x"}""").isError())

        val r = call("request_exercise_merge", """{"fromExerciseName":"MAG 그립 랫풀다운 $tag","intoExerciseName":"랫풀다운 $tag","reason":"기구별 종목 정리"}""")
        assertFalse(r.isError(), r.toString())
        assertEquals("PENDING", r.sc().s("status")); assertTrue(r.sc()["created"]!!.jsonPrimitive.boolean)
        val req = r.sc()["request"]!!.jsonObject
        assertEquals("PENDING", req.s("status")); assertEquals("AI", req.s("source"))
        // DB 는 그대로
        transaction {
            val f = Exercises.selectAll().where { Exercises.id eq from }.single()
            assertNull(f[Exercises.mergedIntoId]); assertNull(f[Exercises.deletedAt])
        }
        // 같은 원본에 PENDING 이 있으면 그것
        val again = call("request_exercise_merge", """{"fromExerciseId":"$from","intoExerciseId":"$into","reason":"또"}""")
        assertFalse(again.sc()["created"]!!.jsonPrimitive.boolean)
        assertEquals(req.s("id"), again.sc()["request"]!!.jsonObject.s("id"))
        val l = call("list_merge_requests", "{}")
        assertEquals(1, l.sc()["requests"]!!.jsonArray.size)

        // 앱 승인
        val ap = c.post("/v1/exercise-merges/${req.s("id")}/approve") { auth(uid) }
        assertEquals(HttpStatusCode.OK, ap.status)
        transaction { assertEquals(into, Exercises.selectAll().where { Exercises.id eq from }.single()[Exercises.mergedIntoId]) }
        val done = call("list_merge_requests", """{"status":"DONE"}""")
        val d = done.sc()["requests"]!!.jsonArray[0].jsonObject
        assertEquals("DONE", d.s("status")); assertNotNull(d["undoUntil"])

        // 원본 이름으로 기록 → 대상 종목(ALIAS)
        val lg = call("log_session", """{"session":{"startedAt":"2026-11-21T10:00:00+09:00","exercises":[{"exercise":{"name":"MAG 그립 랫풀다운 $tag"},"sets":[{"weightKg":50,"reps":10}]}]}}""")
        assertEquals("SAVED", lg.sc().s("status"), lg.toString())
        val res = lg.sc()["resolved"]!!.jsonArray[0].jsonObject
        assertEquals(into.toString(), res["exercise"]!!.jsonObject.s("id"))
        assertEquals("ALIAS", res.s("matchedBy"))
        transaction { assertTrue(SessionExercises.selectAll().where { SessionExercises.exerciseId eq into }.any()) }
        // list_exercise_machines 도 별칭을 따른다
        val lm = call("list_exercise_machines", """{"exerciseName":"MAG 그립 랫풀다운 $tag"}""")
        assertFalse(lm.isError(), lm.toString())
        assertEquals(into.toString(), lm.sc()["exercise"]!!.jsonObject.s("id"))
    }
}
