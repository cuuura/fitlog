package com.fitlog.mcp

import com.fitlog.core.ProgramAdjustments
import com.fitlog.core.ProgramInstanceChanges
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.WorkoutSessions
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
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
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/program-history.md 4절 중 인스턴스 쪽: get_change_history · restore_change · preview_program, MCP 주체(AI) */
class McpHistoryToolsTest {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"
    private val frontSquatEx = "019b76da-4000-7000-8000-000000000002"

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""
    private val all = """"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130"""

    private suspend fun HttpClient.setOneRm(ctx: Ctx, ex: String, kg: Double) {
        val res = post("/v1/exercises/$ex/one-rm") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","weightKg":$kg,"measuredAt":"${java.time.Instant.now().minusSeconds(86400L * 30).toString()}"}""")
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
    }

    private fun changes(instanceId: String) = transaction {
        ProgramInstanceChanges.selectAll().where { ProgramInstanceChanges.instanceId eq UUID.fromString(instanceId) }
            .map { it[ProgramInstanceChanges.kind] to it }.toList()
    }

    private fun rowCounts(uid: UUID): List<Long> = transaction {
        listOf(
            Programs.selectAll().where { Programs.ownerId eq uid }.count(),
            ProgramInstances.selectAll().where { ProgramInstances.userId eq uid }.count(),
            ProgramInstanceChanges.selectAll().where { ProgramInstanceChanges.userId eq uid }.count(),
            WorkoutSessions.selectAll().where { WorkoutSessions.userId eq uid }.count(),
            ProgramAdjustments.selectAll().count(),
        )
    }

    @Test
    fun mcp_writes_record_ai_actor_with_client_name_and_override_reason() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        // 차단을 override 로 넘겨 시작 → START 의 reason 에 사유
        val started = ctx.call("start_program", """{$sl,"working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120},"override":{"reason":"사용자 요청"}}""")
        assertFalse(started.isError(), started.toString())
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content
        val start = changes(iid).single { it.first == "START" }.second
        assertEquals("AI", start[ProgramInstanceChanges.actor])
        assertEquals("Claude Test", start[ProgramInstanceChanges.actorLabel])
        assertEquals("사용자 요청", start[ProgramInstanceChanges.reason])
        // adjust
        assertFalse(ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":80}}""").isError())
        val adjust = changes(iid).single { it.first == "ADJUST" }.second
        assertEquals("AI", adjust[ProgramInstanceChanges.actor])
        assertEquals("Claude Test", adjust[ProgramInstanceChanges.actorLabel])
        // 일시중지는 STATUS
        assertFalse(ctx.call("adjust_program_instance", """{"instanceId":"$iid","status":"PAUSED"}""").isError())
        assertEquals("AI", changes(iid).single { it.first == "STATUS" }.second[ProgramInstanceChanges.actor])
        // 정의 교체(edit_program_instance)는 DEFINITION
        val inst = Json.parseToJsonElement(c.get("/v1/program-instances/$iid") { auth(ctx.conn.userId) }.bodyAsText()).jsonObject
        val def = inst["definition"]!!.jsonObject
        val renamed = JsonObject(def + ("name" to kotlinx.serialization.json.JsonPrimitive("AI 가 바꿈")))
        val edit = ctx.call("edit_program_instance", """{"instanceId":"$iid","definition":$renamed}""")
        assertFalse(edit.isError(), edit.toString())
        val d = changes(iid).single { it.first == "DEFINITION" }.second
        assertEquals("AI", d[ProgramInstanceChanges.actor])
        assertEquals("Claude Test", d[ProgramInstanceChanges.actorLabel])
    }

    @Test
    fun get_change_history_lists_instance_changes_without_definition_bodies() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val iid = ctx.call("start_program", """{$sl,"oneRm":{$all}}""").sc()["instanceId"]!!.jsonPrimitive.content
        ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":75}}""")
        val inst = Json.parseToJsonElement(c.get("/v1/program-instances/$iid") { auth(ctx.conn.userId) }.bodyAsText()).jsonObject
        val renamed = JsonObject(inst["definition"]!!.jsonObject + ("name" to kotlinx.serialization.json.JsonPrimitive("새 이름")))
        assertFalse(ctx.call("edit_program_instance", """{"instanceId":"$iid","definition":$renamed}""").isError())

        val res = ctx.call("get_change_history", """{"instanceId":"$iid"}""")
        assertFalse(res.isError(), res.toString())
        val list = res.sc()["changes"]!!.jsonArray.map { it.jsonObject }
        assertEquals(setOf("START", "ADJUST", "DEFINITION"), list.map { it["kind"]!!.jsonPrimitive.content }.toSet())
        val def = list.first { it["kind"]!!.jsonPrimitive.content == "DEFINITION" }
        assertNull(def["before"]!!.jsonObject["definition"])
        assertTrue(def["changedPaths"]!!.jsonArray.map { it.jsonPrimitive.content }.contains("/name"))
        assertEquals(true, def["revertible"]!!.jsonPrimitive.boolean)
        assertEquals(false, list.first { it["kind"]!!.jsonPrimitive.content == "START" }["revertible"]!!.jsonPrimitive.boolean)
        assertEquals("AI", def["actor"]!!.jsonPrimitive.content)
        assertEquals("Claude Test", def["actorLabel"]!!.jsonPrimitive.content)
        // limit
        assertEquals(1, ctx.call("get_change_history", """{"instanceId":"$iid","limit":1}""").sc()["changes"]!!.jsonArray.size)
        // 입력 검사: 둘 다/아무것도 없음, limit 범위
        assertTrue(ctx.call("get_change_history", """{"instanceId":"$iid","programId":"${UUID.randomUUID()}"}""").isError())
        assertTrue(ctx.call("get_change_history", "{}").isError())
        assertTrue(ctx.call("get_change_history", """{"instanceId":"$iid","limit":51}""").isError())
        // 남의 인스턴스는 못 본다
        val other = c.ctx()
        assertTrue(other.call("get_change_history", """{"instanceId":"$iid"}""").isError())
    }

    @Test
    fun restore_change_reverts_adjust_and_second_try_fails() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val iid = ctx.call("start_program", """{$sl,"oneRm":{$all}}""").sc()["instanceId"]!!.jsonPrimitive.content
        ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":60}}""")
        val adjustId = ctx.call("get_change_history", """{"instanceId":"$iid"}""").sc()["changes"]!!.jsonArray
            .map { it.jsonObject }.first { it["kind"]!!.jsonPrimitive.content == "ADJUST" }["id"]!!.jsonPrimitive.content
        val res = ctx.call("restore_change", """{"instanceId":"$iid","changeId":"$adjustId"}""")
        assertFalse(res.isError(), res.toString())
        assertEquals(80.0, res.sc()["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        assertTrue(res.sc()["message"]!!.jsonPrimitive.content.contains("증량"))
        assertNotNull(res.sc()["nextSession"])
        val revertId = res.sc()["revertChangeId"]!!.jsonPrimitive.content
        val rows = changes(iid)
        assertEquals(revertId, rows.single { it.first == "ADJUST" }.second[ProgramInstanceChanges.revertedBy].toString())
        assertEquals("AI", rows.single { it.first == "REVERT" }.second[ProgramInstanceChanges.actor])
        // 두 번째 되돌리기·START 되돌리기는 오류
        assertTrue(ctx.call("restore_change", """{"instanceId":"$iid","changeId":"$adjustId"}""").isError())
        val startId = rows.single { it.first == "START" }.second[ProgramInstanceChanges.id].toString()
        assertTrue(ctx.call("restore_change", """{"instanceId":"$iid","changeId":"$startId"}""").isError())
        // 입력 검사
        assertTrue(ctx.call("restore_change", """{"instanceId":"$iid"}""").isError())
        assertTrue(ctx.call("restore_change", """{"changeId":"$adjustId"}""").isError())
    }

    @Test
    fun restore_change_is_blocked_by_the_guard_and_rolled_back_unless_overridden() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val iid = ctx.call("start_program", """{$sl,"oneRm":{$all}}""").sc()["instanceId"]!!.jsonPrimitive.content
        // 처방 가능 범위 안의 값으로 조정해 두고, 그 전 값(80)이 나중에 너무 무거워지는 상황을 만든다
        assertFalse(ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":60}}""").isError())
        c.setOneRm(ctx, squatEx, 70.0)
        val adjustId = ctx.call("get_change_history", """{"instanceId":"$iid"}""").sc()["changes"]!!.jsonArray
            .map { it.jsonObject }.first { it["kind"]!!.jsonPrimitive.content == "ADJUST" }["id"]!!.jsonPrimitive.content
        val blocked = ctx.call("restore_change", """{"instanceId":"$iid","changeId":"$adjustId"}""")
        assertTrue(blocked.isError(), blocked.toString())
        assertEquals("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY", blocked.sc()["error"]!!.jsonPrimitive.content)
        // 되돌려졌다: REVERT 줄 없음, 값 그대로
        assertEquals(0, changes(iid).count { it.first == "REVERT" })
        val state = Json.parseToJsonElement(c.get("/v1/program-instances/$iid") { auth(ctx.conn.userId) }.bodyAsText()).jsonObject["state"]!!.jsonObject
        assertEquals(60.0, state["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        // override 하면 통과, REVERT 에 사유
        val forced = ctx.call("restore_change", """{"instanceId":"$iid","changeId":"$adjustId","override":{"reason":"되돌려 달라고 함"}}""")
        assertFalse(forced.isError(), forced.toString())
        assertEquals("되돌려 달라고 함", changes(iid).single { it.first == "REVERT" }.second[ProgramInstanceChanges.reason])
    }

    @Test
    fun preview_program_writes_nothing_and_returns_count_sessions_with_flags() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        val before = rowCounts(ctx.conn.userId)
        // 기본 6회차. 스쿼트 working 104 는 신뢰 1RM(실측 104)로 6~8회... 5회엔 너무 무겁다
        val res = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120},"startDate":"2026-11-02"}""")
        assertFalse(res.isError(), res.toString())
        val sessions = res.sc()["sessions"]!!.jsonArray.map { it.jsonObject }
        assertEquals(6, sessions.size)
        assertEquals(1, sessions[0]["session"]!!.jsonPrimitive.content.toInt())
        val heavy = sessions[0]["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(true, heavy["tooHeavy"]!!.jsonPrimitive.boolean)
        assertEquals(true, heavy["wouldBlock"]!!.jsonPrimitive.boolean)
        assertEquals(true, sessions[0]["wouldBlock"]!!.jsonPrimitive.boolean)
        assertTrue(res.sc()["violations"]!!.jsonArray.isNotEmpty())
        assertEquals("MEASURED", res.sc()["violations"]!!.jsonArray[0].jsonObject["oneRmSource"]!!.jsonPrimitive.content)
        assertTrue(res.sc()["warnings"]!!.jsonArray.any { it.jsonObject["code"]!!.jsonPrimitive.content == "TOO_HEAVY" })
        assertEquals(before, rowCounts(ctx.conn.userId))
        // count 지정, oneRm 로 계산하면 무겁지 않다
        val ok = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":3}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(3, ok.sc()["sessions"]!!.jsonArray.size)
        assertNull(ok.sc()["sessions"]!!.jsonArray[0].jsonObject["wouldBlock"])
        assertNotNull(ok.sc()["basis"])
        val set = ok.sc()["sessions"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertTrue(set.containsKey("displayWeight"))
        assertEquals(before, rowCounts(ctx.conn.userId))
        // 범위 밖 count·여러 출처·없는 프로그램은 오류
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":61}""").isError())
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":0}""").isError())
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","programId":"${UUID.randomUUID()}"}""").isError())
        assertTrue(ctx.call("preview_program", """{"templateKey":"no-such-template","oneRm":{$all}}""").isError())
        assertTrue(ctx.call("preview_program", "{}").isError())
    }

    @Test
    fun preview_program_with_inline_definition_validates_and_reports_missing_inputs() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val before = rowCounts(ctx.conn.userId)
        val def = """{"schemaVersion":1,"name":"미리보기 전용","lifts":{"squat":{"exercise":{"id":"$squatEx"}}},"progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},"days":[{"key":"A","name":"Day A","exercises":[{"lift":"squat","sets":[{"count":3,"reps":5,"load":{"type":"WORKING"}}]}]}]}"""
        val ok = ctx.call("preview_program", """{"definition":$def,"working":{"squat":80},"count":2}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(2, ok.sc()["sessions"]!!.jsonArray.size)
        assertEquals("미리보기 전용", ok.sc()["programName"]!!.jsonPrimitive.content)
        // 값이 없으면 계산하지 않고 missingInputs
        val missing = ctx.call("preview_program", """{"definition":$def}""")
        assertFalse(missing.isError(), missing.toString())
        assertEquals(0, missing.sc()["sessions"]!!.jsonArray.size)
        assertEquals("squat", missing.sc()["missingInputs"]!!.jsonArray[0].jsonObject["liftKey"]!!.jsonPrimitive.content)
        // 잘못된 정의는 저장 경로와 같은 검증 오류
        assertTrue(ctx.call("preview_program", """{"definition":{"schemaVersion":1,"name":"","lifts":{},"days":[]}}""").isError())
        assertEquals(before, rowCounts(ctx.conn.userId))
    }

    @Test
    fun list_program_instances_exposes_revision_fields_only_for_own_programs() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        // 템플릿 인스턴스는 생략
        ctx.call("start_program", """{$sl,"oneRm":{$all}}""")
        val tpl = ctx.call("list_program_instances").sc()["instances"]!!.jsonArray[0].jsonObject
        assertNull(tpl["definitionRevision"])
        assertNull(tpl["programRevision"])
        assertEquals(false, tpl["stale"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun front_squat_swap_by_mcp_records_swap_only() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val iid = ctx.call("start_program", """{$sl,"oneRm":{$all}}""").sc()["instanceId"]!!.jsonPrimitive.content
        val res = ctx.call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"squat","exerciseId":"$frontSquatEx"},"working":{"squat":60}}""")
        assertFalse(res.isError(), res.toString())
        val kinds = changes(iid).map { it.first }
        assertTrue("SWAP" in kinds)
        assertFalse("DEFINITION" in kinds)
        assertEquals("AI", changes(iid).single { it.first == "SWAP" }.second[ProgramInstanceChanges.actor])
    }
}
