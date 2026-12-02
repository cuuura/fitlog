package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/prescription-guard.md 2·3절: MCP 쓰기 차단·override·입력 충돌·basis·displayWeight (진짜 importer) */
class McpPrescriptionGuardTest {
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
    private fun JsonObject.warningCodes() = sc()["warnings"]?.jsonArray?.map { it.jsonObject["code"]!!.jsonPrimitive.content }.orEmpty()
    private fun JsonObject.firstSets() =
        sc()["nextSession"]!!.jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray.map { it.jsonObject }

    private suspend fun HttpClient.setOneRm(ctx: Ctx, ex: String, kg: Double) {
        val res = post("/v1/exercises/$ex/one-rm") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","weightKg":$kg,"measuredAt":"${java.time.Instant.now().minusSeconds(86400L * 30).toString()}"}""")
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
    }

    private suspend fun HttpClient.instanceCount(ctx: Ctx): Int {
        val el = Json.parseToJsonElement(get("/v1/program-instances") { auth(ctx.conn.userId) }.bodyAsText())
        return if (el is JsonArray) el.size else el.jsonObject.values.filterIsInstance<JsonArray>().first().size
    }

    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""
    private val others = """"bench":60,"row":50,"ohp":40,"deadlift":120"""

    @Test
    fun start_blocks_trusted_one_rm_too_heavy_saves_nothing_and_suggests() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        val res = ctx.call("start_program", """{$sl,"working":{"squat":104,$others}}""")
        assertTrue(res.isError(), res.toString())
        val sc = res.sc()
        assertEquals("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY", sc["error"]!!.jsonPrimitive.content)
        assertNotNull(sc["howToFix"])
        val v = sc["violations"]!!.jsonArray[0].jsonObject
        assertEquals("squat", v["liftKey"]!!.jsonPrimitive.content)
        assertEquals("/working/squat", v["path"]!!.jsonPrimitive.content)
        assertEquals(1, v["session"]!!.jsonPrimitive.content.toInt())
        assertEquals(0, v["setIndex"]!!.jsonPrimitive.content.toInt())
        assertEquals(105.0, v["weightKg"]!!.jsonPrimitive.double) // 2.5 단위 반올림
        assertEquals(5, v["reps"]!!.jsonPrimitive.content.toInt())
        assertEquals(104.0, v["oneRmKg"]!!.jsonPrimitive.double)
        assertEquals("MEASURED", v["oneRmSource"]!!.jsonPrimitive.content)
        assertEquals(87.5, v["maxKgForReps"]!!.jsonPrimitive.double)
        assertEquals(82.5, v["suggested"]!!.jsonObject["working"]!!.jsonPrimitive.double)
        // 되돌렸으므로 아무것도 저장되지 않았다
        assertEquals(0, c.instanceCount(ctx))
        // 같은 호출을 oneRm 으로 하면 통과(제안값 사용)
        val ok = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(1, c.instanceCount(ctx))
    }

    @Test
    fun override_saves_and_reports_warnings_and_overridden_codes() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        val res = ctx.call("start_program", """{$sl,"working":{"squat":104,$others},"override":{"reason":"사용자가 직접 원함"}}""")
        assertFalse(res.isError(), res.toString())
        assertEquals("SAVED", res.sc()["status"]!!.jsonPrimitive.content)
        assertTrue("TOO_HEAVY" in res.warningCodes(), res.warningCodes().toString())
        val o = res.sc()["overridden"]!!.jsonObject
        assertEquals("사용자가 직접 원함", o["reason"]!!.jsonPrimitive.content)
        assertEquals(listOf("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY"), o["codes"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(1, c.instanceCount(ctx))
        // 사유가 비었거나 200자 넘으면 입력 오류
        val bad = ctx.call("start_program", """{$sl,"working":{"squat":104,$others},"override":{"reason":""}}""")
        assertTrue(bad.isError())
        assertNull(bad["structuredContent"]?.jsonObject?.get("error"))
    }

    @Test
    fun inferred_one_rm_only_warns_and_does_not_block() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val started = ctx.call("start_program", """{$sl,"oneRm":{"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content
        // 스쿼트 실측 104 → 프런트 스쿼트는 3대에서 유추(INFERRED 83.2). 100kg×5 는 너무 무겁지만 막지 않는다
        c.setOneRm(ctx, squatEx, 104.0)
        val res = ctx.call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"squat","exerciseId":"$frontSquatEx"},"working":{"squat":100}}""")
        assertFalse(res.isError(), res.toString())
        assertTrue("TOO_HEAVY" in res.warningCodes(), res.warningCodes().toString())
        assertNull(res.sc()["overridden"])
    }

    @Test
    fun edit_blocks_and_rolls_back_when_trusted_one_rm_is_exceeded() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val started = ctx.call("start_program", """{$sl,"oneRm":{"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content
        c.setOneRm(ctx, frontSquatEx, 104.0)
        val res = ctx.call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"squat","exerciseId":"$frontSquatEx"},"working":{"squat":100}}""")
        assertTrue(res.isError(), res.toString())
        assertEquals("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY", res.sc()["error"]!!.jsonPrimitive.content)
        // 종목이 바뀌지 않았다: 계획은 여전히 스쿼트(1RM 100 기준 80 = 문제 없음)이고 working 도 그대로
        val plan = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""")
        val set0 = plan.sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(squatEx, set0["exerciseId"]!!.jsonPrimitive.content)
        assertEquals(80.0, set0["sets"]!!.jsonArray[0].jsonObject["targetWeightKg"]!!.jsonPrimitive.double)
        // override 하면 저장된다
        val forced = ctx.call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"squat","exerciseId":"$frontSquatEx"},"working":{"squat":100},"override":{"reason":"테스트"}}""")
        assertFalse(forced.isError(), forced.toString())
        assertEquals(listOf("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY"), forced.sc()["overridden"]!!.jsonObject["codes"]!!.jsonArray.map { it.jsonPrimitive.content })
    }

    @Test
    fun adjust_blocks_without_changing_state_and_status_only_is_not_checked() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val started = ctx.call("start_program", """{$sl,"oneRm":{"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content
        c.setOneRm(ctx, squatEx, 104.0)
        val res = ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":104}}""")
        assertTrue(res.isError(), res.toString())
        assertEquals("WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY", res.sc()["error"]!!.jsonPrimitive.content)
        val state = Json.parseToJsonElement(c.get("/v1/program-instances/$iid") { auth(ctx.conn.userId) }.bodyAsText()).jsonObject["state"]!!.jsonObject
        assertEquals(80.0, state["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        // 일시중지만 하는 호출은 검사하지 않는다
        assertFalse(ctx.call("adjust_program_instance", """{"instanceId":"$iid","status":"PAUSED"}""").isError())
        // override 하면 저장
        val forced = ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":104},"override":{"reason":"원함"}}""")
        assertFalse(forced.isError(), forced.toString())
        assertEquals("원함", forced.sc()["overridden"]!!.jsonObject["reason"]!!.jsonPrimitive.content)
    }

    @Test
    fun conflicting_one_rm_and_explicit_value_blocks_only_beyond_five_percent() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        // oneRm 104 → working 82.5(0.8). 명시 100 은 21% 차이 → 충돌
        val res = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130},"working":{"squat":100}}""")
        assertTrue(res.isError(), res.toString())
        assertEquals("CONFLICTING_WEIGHT_INPUT", res.sc()["error"]!!.jsonPrimitive.content)
        val v = res.sc()["violations"]!!.jsonArray[0].jsonObject
        assertEquals("squat", v["liftKey"]!!.jsonPrimitive.content)
        assertEquals("/working/squat", v["path"]!!.jsonPrimitive.content)
        assertEquals(100.0, v["given"]!!.jsonPrimitive.double)
        assertEquals(82.5, v["fromOneRm"]!!.jsonPrimitive.double)
        assertEquals(0, c.instanceCount(ctx))
        // 5% 이내(80 vs 82.5 = 3%)면 명시값을 쓰고 통과
        val ok = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130},"working":{"squat":80}}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(80.0, ok.firstSets()[0]["weightKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun override_also_passes_a_conflict_and_lists_its_code() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val forced = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130},"working":{"squat":100},"override":{"reason":"원함"}}""")
        assertFalse(forced.isError(), forced.toString())
        assertEquals(listOf("CONFLICTING_WEIGHT_INPUT"), forced.sc()["overridden"]!!.jsonObject["codes"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(100.0, forced.firstSets()[0]["weightKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun rest_start_with_same_values_still_saves_and_only_marks_too_heavy() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        val id = UUID.randomUUID()
        val r = c.post("/v1/program-instances") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"id":"$id","programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":104,$others}}""")
        }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val plan = Json.parseToJsonElement(c.get("/v1/program-instances/$id/plan?count=1") { auth(ctx.conn.userId) }.bodyAsText()).jsonArray
        val squat = plan[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(true, squat["tooHeavy"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun basis_reports_how_each_value_was_computed() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val res = ctx.call("start_program", """{$sl,"oneRm":{"squat":104},"working":{"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
        assertFalse(res.isError(), res.toString())
        val basis = res.sc()["basis"]!!.jsonArray.map { it.jsonObject }
        val squat = basis.first { it["liftKey"]!!.jsonPrimitive.content == "squat" }
        assertEquals("WORKING", squat["needs"]!!.jsonPrimitive.content)
        assertEquals(82.5, squat["valueKg"]!!.jsonPrimitive.double)
        assertEquals(104.0, squat["oneRmKg"]!!.jsonPrimitive.double)
        assertEquals("INPUT", squat["oneRmSource"]!!.jsonPrimitive.content)
        assertEquals(0.8, squat["percent"]!!.jsonPrimitive.double)
        assertEquals("PROGRAM_WORKING_PERCENT", squat["percentSource"]!!.jsonPrimitive.content)
        assertEquals(83.2, squat["rawKg"]!!.jsonPrimitive.double)
        assertEquals(82.5, squat["roundedKg"]!!.jsonPrimitive.double)
        assertEquals("NEAREST_PLATE", squat["rounding"]!!.jsonPrimitive.content)
        // 직접 넣은 값은 valueKg 만
        val bench = basis.first { it["liftKey"]!!.jsonPrimitive.content == "bench" }
        assertEquals(60.0, bench["valueKg"]!!.jsonPrimitive.double)
        assertNull(bench["oneRmKg"])
        assertEquals("null", bench["percentSource"]!!.jsonPrimitive.content)
        // adjust 도 같은 basis
        val iid = res.sc()["instanceId"]!!.jsonPrimitive.content
        val adj = ctx.call("adjust_program_instance", """{"instanceId":"$iid","oneRm":{"squat":100}}""")
        assertEquals(80.0, adj.sc()["basis"]!!.jsonArray[0].jsonObject["valueKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun lb_exercise_gets_display_weight_and_unit_in_next_session_and_get_plan() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        assertFalse(ctx.call("set_exercise_units", """{"units":{"$squatEx":"LB"}}""").isError())
        val res = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        assertFalse(res.isError(), res.toString())
        val s = res.firstSets()[0]
        val kg = s["weightKg"]!!.jsonPrimitive.double
        assertEquals("LB", s["displayUnit"]!!.jsonPrimitive.content)
        assertEquals(Math.round(kg / 0.45359237 * 10) / 10.0, s["displayWeight"]!!.jsonPrimitive.double, 1e-9)
        // KG 종목은 같은 값
        val bench = res.sc()["nextSession"]!!.jsonObject["exercises"]!!.jsonArray[1].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals("KG", bench["displayUnit"]!!.jsonPrimitive.content)
        assertEquals(bench["weightKg"]!!.jsonPrimitive.double, bench["displayWeight"]!!.jsonPrimitive.double)
        // get_plan 도 같은 필드
        val iid = res.sc()["instanceId"]!!.jsonPrimitive.content
        val g = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals("LB", g["displayUnit"]!!.jsonPrimitive.content)
        assertEquals(s["displayWeight"]!!.jsonPrimitive.double, g["displayWeight"]!!.jsonPrimitive.double)
    }

    @Test
    fun one_rm_conversion_and_plan_follow_exercise_weight_steps() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val st = ctx.call("set_exercise_weight_steps", """{"steps":{"$squatEx":{"mode":"STEP","unit":"KG","step":10}}}""")
        assertFalse(st.isError(), st.toString())
        val res = ctx.call("start_program", """{$sl,"oneRm":{"squat":104},"working":{$others}}""")
        assertFalse(res.isError(), res.toString())
        val squat = res.sc()["basis"]!!.jsonArray.map { it.jsonObject }.first { it["liftKey"]!!.jsonPrimitive.content == "squat" }
        assertEquals(80.0, squat["valueKg"]!!.jsonPrimitive.double)
        assertEquals("STEP_PROFILE", squat["rounding"]!!.jsonPrimitive.content)
        val sets = res.firstSets().filter { it["warmup"] == null }
        assertTrue(sets.isNotEmpty())
        sets.forEach { assertEquals(80.0, it["weightKg"]!!.jsonPrimitive.double) }
        // 단계 사이 값(85)을 직접 넣으면 처방은 80 으로 내림, rawWeightKg 85
        val iid = res.sc()["instanceId"]!!.jsonPrimitive.content
        val adj = ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":85}}""")
        assertFalse(adj.isError(), adj.toString())
        val s0 = adj.firstSets().first { it["warmup"] == null }
        assertEquals(80.0, s0["weightKg"]!!.jsonPrimitive.double)
        assertEquals(85.0, s0["rawWeightKg"]!!.jsonPrimitive.double)
    }
}
