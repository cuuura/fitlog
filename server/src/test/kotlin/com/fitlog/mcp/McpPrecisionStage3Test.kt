package com.fitlog.mcp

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
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.session.exJson
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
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
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/precision-stage3.md 2절(1RM 신뢰도)·3절(시나리오 미리보기) */
class McpPrecisionStage3Test {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"
    private val all = """"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130"""

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun ago(days: Long) = Instant.now().minus(days, ChronoUnit.DAYS).truncatedTo(ChronoUnit.SECONDS).toString()

    private suspend fun HttpClient.setOneRm(ctx: Ctx, ex: String, kg: Double, daysAgo: Long) {
        val res = post("/v1/exercises/$ex/one-rm") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","weightKg":$kg,"measuredAt":"${ago(daysAgo)}"}""")
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
    }

    private suspend fun HttpClient.doneSet(ctx: Ctx, ex: String, w: String, reps: String, daysAgo: Long) {
        val sid = newId()
        val at = ago(daysAgo)
        val set = setJson(position = 0, weightKg = w, reps = reps, completed = false, extra = """"completedAt":"$at"""")
        val res = putSession(ctx.conn.userId, sid, sessionJson(id = sid, startedAt = at, endedAt = at, exercises = listOf(exJson(exerciseId = UUID.fromString(ex), sets = listOf(set)))))
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
    }

    private suspend fun HttpClient.records(ctx: Ctx, ex: String): JsonObject =
        Json.parseToJsonElement(get("/v1/exercises/$ex/records") { auth(ctx.conn.userId) }.bodyAsText()).jsonObject["currentOneRm"]!!.jsonObject

    private fun rowCounts(uid: UUID): List<Long> = transaction {
        listOf(
            Programs.selectAll().where { Programs.ownerId eq uid }.count(),
            ProgramInstances.selectAll().where { ProgramInstances.userId eq uid }.count(),
            ProgramInstanceChanges.selectAll().where { ProgramInstanceChanges.userId eq uid }.count(),
            WorkoutSessions.selectAll().where { WorkoutSessions.userId eq uid }.count(),
        )
    }

    // ---------------------------------------------------------------- 2절: 1RM 신뢰도

    @Test
    fun stale_measured_300_days_with_recent_estimate_uses_estimate_and_warns() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 140.0, 300)
        c.doneSet(ctx, squatEx, "100", "5", 5)
        val cur = c.records(ctx, squatEx)
        assertEquals("ESTIMATED", cur["source"]!!.jsonPrimitive.content)
        assertEquals(5, cur["ageDays"]!!.jsonPrimitive.content.toInt())
        assertEquals("MEDIUM", cur["confidence"]!!.jsonPrimitive.content) // 5회 세트, 45일 이내
        assertEquals(140.0, cur["bestEverKg"]!!.jsonPrimitive.double)
        assertEquals(cur["oneRmKg"]!!.jsonPrimitive.double, cur["recentEstimateKg"]!!.jsonPrimitive.double)
        assertEquals(5, cur["basis"]!!.jsonObject["reps"]!!.jsonPrimitive.content.toInt())
        assertEquals("STALE_ONE_RM", cur["staleWarning"]!!.jsonObject["code"]!!.jsonPrimitive.content)
        // MCP get_strength_summary 에도 같은 필드가 나온다
        val lift = ctx.call("get_strength_summary").sc()["summary"]!!.jsonObject["lifts"]!!.jsonArray[0].jsonObject
        assertEquals("ESTIMATED", lift["source"]!!.jsonPrimitive.content)
        assertEquals("STALE_ONE_RM", lift["staleWarning"]!!.jsonObject["code"]!!.jsonPrimitive.content)
        assertNotNull(lift["recentEstimateKg"])
    }

    @Test
    fun measured_30_days_ago_is_high_confidence_without_warning() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 140.0, 30)
        val cur = c.records(ctx, squatEx)
        assertEquals("MEASURED", cur["source"]!!.jsonPrimitive.content)
        assertEquals("HIGH", cur["confidence"]!!.jsonPrimitive.content)
        assertEquals(30, cur["ageDays"]!!.jsonPrimitive.content.toInt())
        assertNull(cur["staleWarning"])
        // 최근 추정이 90% 미만이면(100×5 ≈ 116 < 126) 값은 그대로 두고 경고만
        c.doneSet(ctx, squatEx, "100", "5", 3)
        val low = c.records(ctx, squatEx)
        assertEquals("MEASURED", low["source"]!!.jsonPrimitive.content)
        assertEquals("STALE_ONE_RM", low["staleWarning"]!!.jsonObject["code"]!!.jsonPrimitive.content)
    }

    @Test
    fun old_measured_only_low_confidence_warns_instead_of_blocking_start_program() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        c.setOneRm(ctx, squatEx, 104.0, 300)
        assertEquals("LOW", c.records(ctx, squatEx)["confidence"]!!.jsonPrimitive.content)
        val res = ctx.call(
            "start_program",
            """{"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
        )
        assertFalse(res.isError(), res.toString())
        val codes = res.sc()["warnings"]!!.jsonArray.map { it.jsonObject["code"]!!.jsonPrimitive.content }
        assertTrue("TOO_HEAVY" in codes, codes.toString())
        // 신선한 같은 값이면 막는다(대조)
        val ctx2 = c.ctx()
        c.setOneRm(ctx2, squatEx, 104.0, 30)
        val blocked = ctx2.call(
            "start_program",
            """{"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
        )
        assertTrue(blocked.isError(), blocked.toString())
        val v = blocked.sc()["violations"]!!.jsonArray[0].jsonObject
        assertEquals("HIGH", v["confidence"]!!.jsonPrimitive.content)
        assertEquals(30, v["oneRmAgeDays"]!!.jsonPrimitive.content.toInt())
    }

    // ---------------------------------------------------------------- 3절: 시나리오 미리보기

    private fun JsonObject.sessions() = sc()["sessions"]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.squatWeight() =
        this["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject["weightKg"]!!.jsonPrimitive.double

    @Test
    fun preview_all_success_raises_weights_marks_projected_and_leaves_rows_unchanged() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val before = rowCounts(ctx.conn.userId)
        val res = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":6,"scenario":"ALL_SUCCESS"}""")
        assertFalse(res.isError(), res.toString())
        val s = res.sessions()
        assertEquals(6, s.size)
        assertNull(s[0]["projected"])
        assertTrue(s.drop(1).all { it["projected"]!!.jsonPrimitive.boolean })
        assertTrue(s[5].squatWeight() > s[0].squatWeight(), "${s[5].squatWeight()} vs ${s[0].squatWeight()}")
        val events = s[0]["events"]!!.jsonArray.map { it.jsonObject }
        assertTrue(events.any { it["kind"]!!.jsonPrimitive.content == "INCREASE" && it["key"]!!.jsonPrimitive.content == "squat" }, events.toString())
        val e = events.first { it["key"]!!.jsonPrimitive.content == "squat" }
        assertTrue(e["after"]!!.jsonPrimitive.double > e["before"]!!.jsonPrimitive.double)
        assertEquals(before, rowCounts(ctx.conn.userId))
        // HOLD(기본)은 events·projected 없음
        val hold = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":3}""").sessions()
        assertTrue(hold.all { it["events"] == null && it["projected"] == null })
    }

    @Test
    fun preview_all_fail_deloads_and_fail_every_validates() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val before = rowCounts(ctx.conn.userId)
        val res = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":12,"scenario":"ALL_FAIL"}""")
        assertFalse(res.isError(), res.toString())
        val kinds = res.sessions().flatMap { it["events"]?.jsonArray.orEmpty() }.map { it.jsonObject["kind"]!!.jsonPrimitive.content }
        assertTrue("DELOAD" in kinds, kinds.toString())
        assertTrue("INCREASE" !in kinds, kinds.toString())
        assertEquals(before, rowCounts(ctx.conn.userId))
        // FAIL_EVERY 는 failEvery(2~6) 필수
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"scenario":"FAIL_EVERY"}""").isError())
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"scenario":"FAIL_EVERY","failEvery":7}""").isError())
        assertTrue(ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"scenario":"NOPE"}""").isError())
        val ok = ctx.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":4,"scenario":"FAIL_EVERY","failEvery":2}""")
        assertFalse(ok.isError(), ok.toString())
        assertEquals(4, ok.sessions().size)
    }

    @Test
    fun rest_preview_accepts_scenario() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val pid = ProgramTemplates.idOf("stronglifts-5x5")
        val r = c.post("/v1/programs/$pid/preview") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"working":{"squat":60,"bench":50,"row":40,"ohp":30,"deadlift":80},"count":3,"scenario":"ALL_SUCCESS"}""")
        }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val w = Json.parseToJsonElement(r.bodyAsText()).jsonObject["workouts"]!!.jsonArray.map { it.jsonObject }
        assertNull(w[0]["projected"])
        assertEquals(true, w[1]["projected"]!!.jsonPrimitive.boolean)
        assertTrue(w[0]["events"]!!.jsonArray.isNotEmpty())
        val bad = c.post("/v1/programs/$pid/preview") {
            auth(ctx.conn.userId); jsonBody()
            setBody("""{"working":{"squat":60,"bench":50,"row":40,"ohp":30,"deadlift":80},"scenario":"FAIL_EVERY"}""")
        }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
    }
}
