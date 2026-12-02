package com.fitlog.mcp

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
import io.ktor.client.request.patch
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
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/start-from-1rm.md 3절: oneRm 입력, nextSession·warnings, adjust 로 비어 있던 키 넣기 (진짜 importer) */
class McpOneRmTest {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.text() = this["content"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content

    private fun JsonObject.firstSets(exercise: Int = 0) =
        sc()["nextSession"]!!.jsonObject["exercises"]!!.jsonArray[exercise].jsonObject["sets"]!!.jsonArray.map { it.jsonObject }

    private fun JsonObject.warningCodes() = sc()["warnings"]?.jsonArray?.map { it.jsonObject["code"]!!.jsonPrimitive.content }.orEmpty()

    private suspend fun HttpClient.setOneRm(ctx: Ctx, ex: String, kg: Double) {
        val res = post("/v1/exercises/$ex/one-rm") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","weightKg":$kg,"measuredAt":"${java.time.Instant.now().minusSeconds(86400L * 30).toString()}"}""")
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
    }

    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""

    @Test
    fun start_with_one_rm_converts_and_reports_next_session() = a2Test {
        val ctx = plainClient().ctx()
        // stronglifts: workingPercent 0.8 → 104 × 0.8 = 83.2 → 2.5 단위 82.5
        val res = ctx.call("start_program", """{$sl,"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        assertFalse(res.isError(), res.toString())
        assertEquals("SAVED", res.sc()["status"]!!.jsonPrimitive.content)
        val sets = res.firstSets()
        assertEquals(5, sets.size)
        assertEquals(82.5, sets[0]["weightKg"]!!.jsonPrimitive.double)
        assertEquals(5, sets[0]["reps"]!!.jsonPrimitive.content.toInt())
        assertNull(sets[0]["tooHeavy"])
        assertTrue(res.text().contains("82.5×5 ×5"), res.text())
        assertTrue(res.text().contains("다음 회차"), res.text())
        assertTrue(res.warningCodes().isEmpty())
        assertNotNull(res.sc()["instanceId"])
    }

    @Test
    fun explicit_working_wins_over_one_rm_and_unknown_key_lists_valid_keys() = a2Test {
        val ctx = plainClient().ctx()
        val res = ctx.call("start_program", """{$sl,"working":{"squat":80},"oneRm":{"squat":104,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        assertFalse(res.isError(), res.toString())
        assertEquals(80.0, res.firstSets()[0]["weightKg"]!!.jsonPrimitive.double)

        val bad = ctx.call("start_program", """{$sl,"oneRm":{"squats":104,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        assertTrue(bad.isError(), bad.toString())
        assertTrue(bad.text().contains("valid keys") && bad.text().contains("squat"), bad.text())
    }

    @Test
    fun working_equal_to_one_rm_warns_and_marks_too_heavy() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        // 사용자 사례: 1RM 104kg 을 working 에 넣음 → 104×5 는 너무 무겁다. 신뢰 1RM 이면 막히지만 override 로는 저장(prescription-guard.md)
        val res = ctx.call("start_program", """{$sl,"working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120},"override":{"reason":"테스트: 일부러 무겁게"}}""")
        assertFalse(res.isError(), res.toString())
        assertEquals("SAVED", res.sc()["status"]!!.jsonPrimitive.content)
        val codes = res.warningCodes()
        assertTrue("LOOKS_LIKE_ONE_RM" in codes && "TOO_HEAVY" in codes, codes.toString())
        val first = res.firstSets()[0]
        assertEquals(true, first["tooHeavy"]!!.jsonPrimitive.boolean)
        assertEquals(87.5, first["maxKgForReps"]!!.jsonPrimitive.double)
        assertTrue(res.text().contains("경고"), res.text())
        val w = res.sc()["warnings"]!!.jsonArray.first { it.jsonObject["code"]!!.jsonPrimitive.content == "LOOKS_LIKE_ONE_RM" }.jsonObject
        assertEquals("squat", w["liftKey"]!!.jsonPrimitive.content)
    }

    @Test
    fun adjust_with_one_rm_and_one_lift_and_new_optional_key() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val started = ctx.call("start_program", """{$sl,"oneRm":{"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130}}""")
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content

        val adj = ctx.call("adjust_program_instance", """{"instanceId":"$iid","oneRm":{"squat":104}}""")
        assertFalse(adj.isError(), adj.toString())
        assertEquals(82.5, adj.sc()["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        assertEquals(82.5, adj.firstSets()[0]["weightKg"]!!.jsonPrimitive.double)
        // 명시한 working 이 oneRm 보다 우선, 한 종목만 바꿔도 다른 종목은 그대로
        val both = ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":80},"oneRm":{"squat":104}}""")
        assertEquals(80.0, both.sc()["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        assertEquals(55.0, both.sc()["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["bench"]!!.jsonPrimitive.double)
        // 모르는 oneRm 키는 오류
        assertTrue(ctx.call("adjust_program_instance", """{"instanceId":"$iid","oneRm":{"nope":100}}""").isError())
        // 숫자 문자열도 받는다
        assertFalse(ctx.call("adjust_program_instance", """{"instanceId":"$iid","working":{"squat":"77.5"}}""").isError())

        // 첫 운동에서 정하기로 비워 둔(선택) 키를 adjust 로 새로 넣을 수 있다
        val db = ctx.call("start_program", """{"program":{"templateKey":"dumbbell-home-3day"},"startDate":"2026-11-03","tz":"Asia/Seoul","working":{"goblet":12}}""")
        assertFalse(db.isError(), db.toString())
        val did = db.sc()["instanceId"]!!.jsonPrimitive.content
        val state0 = c.get("/v1/program-instances/$did") { auth(ctx.conn.userId) }.bodyAsText().let { Json.parseToJsonElement(it).jsonObject["state"]!!.jsonObject["working"]!!.jsonObject }
        assertFalse("db_press" in state0)
        val set = ctx.call("adjust_program_instance", """{"instanceId":"$did","working":{"db_press":10}}""")
        assertFalse(set.isError(), set.toString())
        assertEquals(10.0, set.sc()["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["db_press"]!!.jsonPrimitive.double)
        // 요구하지 않는 키는 400 + 쓸 수 있는 키 목록
        val bad = ctx.call("adjust_program_instance", """{"instanceId":"$did","working":{"squat":10}}""")
        assertTrue(bad.isError() && bad.text().contains("usable working keys") && bad.text().contains("db_press"), bad.text())
        // REST 도 같다
        val rest = c.patch("/v1/program-instances/$did") { auth(ctx.conn.userId); jsonBody(); setBody("""{"adjust":{"working":{"squat":10}}}""") }
        assertEquals(HttpStatusCode.BadRequest, rest.status)
        assertTrue(rest.bodyAsText().contains("usable working keys"), rest.bodyAsText())
        val restOk = c.patch("/v1/program-instances/$did") { auth(ctx.conn.userId); jsonBody(); setBody("""{"adjust":{"working":{"lateral":6}}}""") }
        assertEquals(HttpStatusCode.OK, restOk.status, restOk.bodyAsText())
    }

    @Test
    fun plan_route_marks_too_heavy_sets() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0)
        val started = ctx.call("start_program", """{$sl,"working":{"squat":104,"bench":40,"row":40,"ohp":30,"deadlift":100},"override":{"reason":"테스트"}}""")
        val iid = started.sc()["instanceId"]!!.jsonPrimitive.content
        val plan = Json.parseToJsonElement(c.get("/v1/program-instances/$iid/plan?count=2") { auth(ctx.conn.userId) }.bodyAsText()).jsonArray
        val squat = plan[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(true, squat["tooHeavy"]!!.jsonPrimitive.boolean)
        assertEquals(87.5, squat["maxKgForReps"]!!.jsonPrimitive.double)
        val bench = plan[0].jsonObject["exercises"]!!.jsonArray[1].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertNull(bench["tooHeavy"]) // 1RM 을 모르는 종목은 표시 없음
        // MCP get_plan 도 같은 필드
        val g = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""")
        val gs = g.sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(true, gs["tooHeavy"]!!.jsonPrimitive.boolean)
    }
}
