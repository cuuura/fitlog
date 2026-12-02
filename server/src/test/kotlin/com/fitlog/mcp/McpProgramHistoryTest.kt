package com.fitlog.mcp

import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramRevisions
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.session.newId
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** program-history.md 0·1절 MCP: update_program 의 revision·changes·expectedRevision·applyToInstances(차단·override)·actor AI */
class McpProgramHistoryTest {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private fun snapshots(programId: String) = transaction {
        ProgramRevisions.selectAll().where { ProgramRevisions.programId eq UUID.fromString(programId) }
            .orderBy(ProgramRevisions.revision, SortOrder.ASC).toList()
    }

    /** stronglifts 복사본을 만들고 시작까지 한 인스턴스 */
    private class Setup(val ctx: Ctx, val pid: String, val iid: String, val def: JsonObject)

    private suspend fun HttpClient.setup(withInstance: Boolean = true): Setup {
        val conn = connect(write = true)
        val ctx = Ctx(this, conn, mcpInit(conn.access))
        val uid = conn.userId
        val tpl = Json.parseToJsonElement(get("/v1/programs/${ProgramTemplates.idOf("stronglifts-5x5")}") { auth(uid) }.bodyAsText()).jsonObject
        val def = JsonObject(tpl["definition"]!!.jsonObject.filterKeys { it != "family" && it != "variantLabel" })
        val pid = newId()
        val created = post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }
        assertEquals(HttpStatusCode.Created, created.status, created.bodyAsText())
        val iid = newId()
        if (withInstance) {
            val started = post("/v1/program-instances") {
                auth(uid); jsonBody()
                setBody("""{"id":"$iid","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":80,"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
            }
            assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())
        }
        return Setup(ctx, pid, iid, def)
    }

    private fun JsonObject.withName(n: String) = JsonObject(this + ("name" to kotlinx.serialization.json.JsonPrimitive(n)))

    @Test
    fun update_program_records_ai_actor_revision_changes_and_noop() = a2Test {
        val c = plainClient()
        val s = c.setup(withInstance = false)
        val r = s.ctx.call("update_program", """{"programId":"${s.pid}","definition":${s.def.withName("AI 수정")}}""")
        assertFalse(r.isError(), r.toString())
        val sc = r.sc()
        assertEquals(2, sc["revision"]!!.jsonPrimitive.int)
        assertTrue(sc["changed"]!!.jsonPrimitive.boolean)
        assertEquals(2, sc["program"]!!.jsonObject["revision"]!!.jsonPrimitive.int)
        val ch = sc["changes"]!!.jsonArray.map { it.jsonObject }.single { it["path"]!!.jsonPrimitive.content == "/name" }
        assertEquals("AI 수정", ch["after"]!!.jsonPrimitive.content)
        assertNotNull(ch["before"])
        val rows = snapshots(s.pid)
        assertEquals(listOf(1, 2), rows.map { it[ProgramRevisions.revision] })
        assertEquals("USER", rows[0][ProgramRevisions.actor])
        assertEquals("AI", rows[1][ProgramRevisions.actor])
        assertEquals("Claude Test", rows[1][ProgramRevisions.actorLabel])

        // 같은 내용은 그대로
        val again = s.ctx.call("update_program", """{"programId":"${s.pid}","definition":${s.def.withName("AI 수정")}}""")
        assertFalse(again.isError(), again.toString())
        assertEquals(2, again.sc()["revision"]!!.jsonPrimitive.int)
        assertFalse(again.sc()["changed"]!!.jsonPrimitive.boolean)
        assertTrue(again.sc()["changes"]!!.jsonArray.isEmpty())
        assertEquals(2, snapshots(s.pid).size)
    }

    @Test
    fun update_program_revision_conflict_is_structured_and_saves_nothing() = a2Test {
        val c = plainClient()
        val s = c.setup(withInstance = false)
        val r = s.ctx.call("update_program", """{"programId":"${s.pid}","expectedRevision":7,"definition":${s.def.withName("충돌")}}""")
        assertTrue(r.isError(), r.toString())
        val sc = r.sc()
        assertEquals("REVISION_CONFLICT", sc["error"]!!.jsonPrimitive.content)
        assertEquals(1, sc["currentRevision"]!!.jsonPrimitive.int)
        assertEquals(7, sc["expectedRevision"]!!.jsonPrimitive.int)
        assertEquals(1, snapshots(s.pid).size)
        val ok = s.ctx.call("update_program", """{"programId":"${s.pid}","expectedRevision":1,"definition":${s.def.withName("맞음")}}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(2, ok.sc()["revision"]!!.jsonPrimitive.int)
    }

    @Test
    fun apply_to_instances_updates_instance_and_returns_next_session() = a2Test {
        val c = plainClient()
        val s = c.setup()
        val r = s.ctx.call("update_program", """{"programId":"${s.pid}","applyToInstances":true,"definition":${s.def.withName("적용본")}}""")
        assertFalse(r.isError(), r.toString())
        val sc = r.sc()
        assertEquals(listOf(s.iid), sc["appliedInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertTrue(sc["nextSession"]!!.jsonObject["exercises"]!!.jsonArray.isNotEmpty())
        val row = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(s.iid) }.single() }
        assertTrue(row[ProgramInstances.definition].contains("적용본"))
        assertEquals(2, row[ProgramInstances.definitionRevision])
        // 다른 프로그램의 인스턴스 id 는 입력 오류
        val bad = s.ctx.call("update_program", """{"programId":"${s.pid}","applyToInstances":["${UUID.randomUUID()}"],"definition":${s.def.withName("x")}}""")
        assertTrue(bad.isError())
        assertEquals(2, snapshots(s.pid).size)
    }

    @Test
    fun apply_to_instances_blocked_by_guard_rolls_back_program_and_override_passes() = a2Test {
        val c = plainClient()
        val s = c.setup()
        // 스쿼트 실측 1RM 104kg: 80kg×5 는 가능, 80kg×12 는 불가능
        val one = c.post("/v1/exercises/$squatEx/one-rm") {
            auth(s.ctx.conn.userId); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","weightKg":104,"measuredAt":"${java.time.Instant.now().minusSeconds(86400L * 30).toString()}"}""")
        }
        assertEquals(HttpStatusCode.Created, one.status, one.bodyAsText())
        val heavy = Json.parseToJsonElement(s.def.toString().replace("\"reps\":5", "\"reps\":12")).jsonObject
        assertTrue(heavy != s.def)

        // 적용하지 않으면 저장(경고만 없음)
        val blocked = s.ctx.call("update_program", """{"programId":"${s.pid}","applyToInstances":true,"definition":$heavy}""")
        assertTrue(blocked.isError(), blocked.toString())
        assertEquals("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY", blocked.sc()["error"]!!.jsonPrimitive.content)
        // 프로그램도 인스턴스도 그대로
        assertEquals(1, snapshots(s.pid).size)
        assertEquals(1, Json.parseToJsonElement(c.get("/v1/programs/${s.pid}") { auth(s.ctx.conn.userId) }.bodyAsText()).jsonObject["revision"]!!.jsonPrimitive.int)
        val row = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(s.iid) }.single() }
        assertFalse(Regex("\"reps\":\\s*12").containsMatchIn(row[ProgramInstances.definition]))

        // 적용 없이 프로그램만 고치는 것은 막지 않는다(REST 와 같이 경고 대상 아님)
        val only = s.ctx.call("update_program", """{"programId":"${s.pid}","definition":$heavy}""")
        assertFalse(only.isError(), only.toString())
        assertEquals(2, only.sc()["revision"]!!.jsonPrimitive.int)

        // override 로 적용: AI actor 에 reason
        val back = Json.parseToJsonElement(s.def.toString().replace("\"reps\":5", "\"reps\":13")).jsonObject
        val ok = s.ctx.call("update_program", """{"programId":"${s.pid}","applyToInstances":true,"definition":$back,"override":{"reason":"사용자 요청"}}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(listOf(s.iid), ok.sc()["appliedInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals("사용자 요청", ok.sc()["overridden"]!!.jsonObject["reason"]!!.jsonPrimitive.content)
        val last = snapshots(s.pid).last()
        assertEquals(3, last[ProgramRevisions.revision])
        assertEquals("AI", last[ProgramRevisions.actor])
        assertEquals("사용자 요청", last[ProgramRevisions.reason])
    }

    @Test
    fun create_program_via_mcp_records_ai_snapshot() = a2Test {
        val c = plainClient()
        val s = c.setup(withInstance = false)
        val def = s.def.withName("MCP 새 프로그램")
        val r = s.ctx.call("create_program", """{"definition":$def}""")
        assertFalse(r.isError(), r.toString())
        val programs = Json.parseToJsonElement(c.get("/v1/programs?source=MINE") { auth(s.ctx.conn.userId) }.bodyAsText()).jsonArray
        val created = programs.map { it.jsonObject }.single { it["name"]!!.jsonPrimitive.content == "MCP 새 프로그램" }
        val rows = snapshots(created["id"]!!.jsonPrimitive.content)
        assertEquals(1, rows.size)
        assertEquals("AI", rows[0][ProgramRevisions.actor])
        assertEquals("Claude Test", rows[0][ProgramRevisions.actorLabel])
        assertEquals(1, Json.parseToJsonElement(c.get("/v1/programs/${created["id"]!!.jsonPrimitive.content}") { auth(s.ctx.conn.userId) }.bodyAsText()).jsonObject["revision"]!!.jsonPrimitive.int)
    }

    @Test
    fun history_tools_program_branch_lists_and_restores() = a2Test {
        val c = plainClient()
        val s = c.setup()
        val up = s.ctx.call("update_program", """{"programId":"${s.pid}","definition":${s.def.withName("AI 수정")}}""")
        assertFalse(up.isError(), up.toString())
        val hist = s.ctx.call("get_change_history", """{"programId":"${s.pid}"}""")
        assertFalse(hist.isError(), hist.toString())
        assertTrue(hist.toString().contains("AI 수정"), hist.toString())
        // 틀린 expectedRevision → REVISION_CONFLICT, 저장 안 됨
        val bad = s.ctx.call("restore_change", """{"programId":"${s.pid}","revision":1,"expectedRevision":1}""")
        assertTrue(bad.isError(), bad.toString())
        assertEquals("REVISION_CONFLICT", bad.sc()["error"]!!.jsonPrimitive.content)
        assertEquals(2, snapshots(s.pid).size)
        // revision 1 로 되돌리기 + 진행 중 인스턴스 적용
        val r = s.ctx.call("restore_change", """{"programId":"${s.pid}","revision":1,"expectedRevision":2,"applyToInstances":true}""")
        assertFalse(r.isError(), r.toString())
        val rows = snapshots(s.pid)
        assertEquals(3, rows.size)
        assertEquals(1, rows[2][ProgramRevisions.restoredFrom])
        assertEquals("AI", rows[2][ProgramRevisions.actor])
        val inst = Json.parseToJsonElement(c.get("/v1/program-instances/${s.iid}") { auth(s.ctx.conn.userId) }.bodyAsText()).jsonObject
        assertEquals(3, inst["definitionRevision"]!!.jsonPrimitive.int)
        assertFalse(inst["stale"]!!.jsonPrimitive.boolean)
    }
}
