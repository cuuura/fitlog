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
import java.time.DayOfWeek
import java.time.LocalDate
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** preview_program 확장: skipPolicy·weekdays·전체 날짜·fromSession 페이지·기구 보정(실제 계획과 같음)·ASSISTED 올림 */
class McpPreviewFullTest {
    private val latEx = "019b76da-4000-7000-8000-000000000028" // 랫 풀다운(MACHINE)

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }

    private val lifts4 = """"oneRm":{"squat":140,"bench":100,"deadlift":160,"ohp":60}"""
    private val sl = """"templateKey":"stronglifts-5x5","working":{"squat":104,"bench":60,"row":50,"ohp":40,"deadlift":120}"""

    @Test
    fun fixed_date_with_weekdays_puts_every_session_on_those_weekdays() = a2Test {
        val ctx = plainClient().ctx()
        val r = ctx.call("preview_program", """{$lifts4,"templateKey":"wendler-531-fsl","startDate":"2027-01-04","count":16,"skipPolicy":"FIXED_DATE","weekdays":{"D1":"MON","D2":"WED","D3":"THU","D4":"SAT"}}""")
        assertFalse(r.isError(), r.toString())
        val ss = r.sc().arr("sessions")
        assertEquals(16, ss.size)
        val allowed = setOf(DayOfWeek.MONDAY, DayOfWeek.WEDNESDAY, DayOfWeek.THURSDAY, DayOfWeek.SATURDAY)
        ss.forEach { assertTrue(LocalDate.parse(it.str("scheduledDate")).dayOfWeek in allowed, it.toString()); assertNull(it["estimatedDate"]) }
        val dates = ss.map { LocalDate.parse(it.str("scheduledDate")) }
        assertEquals(dates.sorted(), dates)
        assertEquals(dates.toSet().size, dates.size)
        val sch = r.sc()["schedule"]!!.jsonObject
        assertEquals("FIXED_DATE", sch.str("skipPolicy"))
        assertEquals(dates.first().toString(), sch.str("firstDate")); assertEquals(dates.last().toString(), sch.str("lastDate"))
        assertEquals("WED", sch["weekdays"]!!.jsonObject.str("D2"))
        // 잘못된 weekdays 는 검증 오류
        assertTrue(ctx.call("preview_program", """{$lifts4,"templateKey":"wendler-531-fsl","weekdays":{"ZZ":"MON"}}""").isError())
        assertTrue(ctx.call("preview_program", """{$lifts4,"templateKey":"wendler-531-fsl","weekdays":{"D1":"MON","D2":"MON"}}""").isError())
    }

    /** 단계마다 날 키가 다른 4주 16회 월·화·목·금: 다른 단계끼리 같은 요일 허용, 단계 전환 뒤에도 날짜가 이어진다 */
    @Test
    fun phased_program_shares_weekdays_across_phases_and_ends_on_expected_date() = a2Test {
        val ctx = plainClient().ctx()
        val keys = listOf("A1", "B1", "A2", "B2", "A1D", "B1D", "A2D", "B2D")
        val days = keys.joinToString(",", "[", "]") { """{"key":"$it","name":"$it","exercises":[{"lift":"lat","sets":[{"count":1,"reps":8,"load":{"type":"WORKING"}}]}]}""" }
        val def = """{"schemaVersion":1,"name":"Build3 Recover1","roundingKg":2.5,"barKg":0,"lifts":{"lat":{"exercise":{"id":"$latEx"}}},
            "phases":[{"key":"build","name":"Build","weeks":3,"days":["A1","B1","A2","B2"]},{"key":"recover","name":"Recover","weeks":1,"days":["A1D","B1D","A2D","B2D"]}],
            "days":$days}"""
        val wd = """"weekdays":{"A1":"MON","B1":"TUE","A2":"THU","B2":"FRI","A1D":"MON","B1D":"TUE","A2D":"THU","B2D":"FRI"}"""
        val r = ctx.call("preview_program", """{"definition":$def,"working":{"lat":40},"startDate":"2026-12-07","count":16,"skipPolicy":"FIXED_DATE",$wd}""")
        assertFalse(r.isError(), r.toString())
        val dates = r.sc().arr("sessions").map { it.str("scheduledDate") }
        assertEquals(16, dates.size)
        assertEquals("2026-12-07", dates.first())
        assertEquals(listOf("2026-12-28", "2026-12-29", "2026-12-31", "2027-01-01"), dates.takeLast(4))
        assertEquals("2027-01-01", r.sc()["schedule"]!!.jsonObject.str("lastDate"))
        // 같은 단계 안에서 겹치면 여전히 오류
        val dup = wd.replace(""""B1":"TUE"""", """"B1":"MON"""")
        assertTrue(ctx.call("preview_program", """{"definition":$def,"working":{"lat":40},$dup}""").isError())
    }

    /** 단계 2개 x 날 키 4개(키 8개)인 SHIFT 프로그램: 한 주 4회 간격(0·1·3·5일째)이지 매일이 아니다 */
    @Test
    fun shift_preview_for_eight_key_phased_program_is_not_daily() = a2Test {
        val ctx = plainClient().ctx()
        val keys = listOf("A1", "B1", "A2", "B2", "A1D", "B1D", "A2D", "B2D")
        val days = keys.joinToString(",", "[", "]") { """{"key":"$it","name":"$it","exercises":[{"lift":"lat","sets":[{"count":1,"reps":8,"load":{"type":"WORKING"}}]}]}""" }
        val def = """{"schemaVersion":1,"name":"Build3 Recover1","roundingKg":2.5,"barKg":0,"lifts":{"lat":{"exercise":{"id":"$latEx"}}},
            "phases":[{"key":"build","name":"Build","weeks":3,"days":["A1","B1","A2","B2"]},{"key":"recover","name":"Recover","weeks":1,"days":["A1D","B1D","A2D","B2D"]}],
            "days":$days}"""
        val r = ctx.call("preview_program", """{"definition":$def,"working":{"lat":40},"startDate":"2026-12-07","count":8}""")
        assertFalse(r.isError(), r.toString())
        val dates = r.sc().arr("sessions").map { it.str("estimatedDate") }
        assertEquals(listOf("2026-12-07", "2026-12-08", "2026-12-10", "2026-12-12", "2026-12-14", "2026-12-15", "2026-12-17", "2026-12-19"), dates)
    }

    @Test
    fun fixed_date_requires_weekday_on_every_day_and_shift_estimates_dates() = a2Test {
        val ctx = plainClient().ctx()
        // stronglifts 는 요일이 없다 → FIXED_DATE 거부, 일부만 줘도 거부
        assertTrue(ctx.call("preview_program", """{$sl,"skipPolicy":"FIXED_DATE"}""").isError())
        assertTrue(ctx.call("preview_program", """{$sl,"skipPolicy":"FIXED_DATE","weekdays":{"A":"MON"}}""").isError())
        assertTrue(ctx.call("preview_program", """{$sl,"skipPolicy":"NOPE"}""").isError())
        assertFalse(ctx.call("preview_program", """{$sl,"skipPolicy":"FIXED_DATE","weekdays":{"A":"MON","B":"THU"}}""").isError())

        // SHIFT + 요일 전부 있음 → 다음 해당 요일
        val w = ctx.call("preview_program", """{$sl,"startDate":"2027-01-04","count":6,"weekdays":{"A":"MON","B":"THU"}}""").sc()
        val wd = w.arr("sessions").map { LocalDate.parse(it.str("estimatedDate")) }
        assertEquals(listOf(DayOfWeek.MONDAY, DayOfWeek.THURSDAY, DayOfWeek.MONDAY, DayOfWeek.THURSDAY, DayOfWeek.MONDAY, DayOfWeek.THURSDAY), wd.map { it.dayOfWeek })
        assertEquals("SHIFT", w["schedule"]!!.jsonObject.str("skipPolicy"))

        // SHIFT + 요일 없음 → start + i * round(7/2)=4일
        val n = ctx.call("preview_program", """{$sl,"startDate":"2027-01-04","count":4}""").sc()
        assertEquals(listOf("2027-01-04", "2027-01-07", "2027-01-11", "2027-01-14"), n.arr("sessions").map { it.str("estimatedDate") })
        assertEquals("2027-01-14", n["schedule"]!!.jsonObject.str("lastDate"))
    }

    @Test
    fun count_up_to_60_fromSession_pages_match_tail_of_longer_call() = a2Test {
        val ctx = plainClient().ctx()
        val base = """$sl,"scenario":"ALL_SUCCESS","startDate":"2027-01-04""""
        val big = ctx.call("preview_program", """{$base,"count":20}""")
        assertFalse(big.isError(), big.toString())
        assertEquals(20, big.sc().arr("sessions").size)
        val full = ctx.call("preview_program", """{$base,"count":18}""").sc().arr("sessions")
        val page = ctx.call("preview_program", """{$base,"count":6,"fromSession":13}""").sc()
        val ps = page.arr("sessions")
        assertEquals((13..18).toList(), ps.map { it["session"]!!.jsonPrimitive.content.toInt() })
        assertEquals(full.drop(12), ps) // 무게·날짜·events 모두 같다
        val pg = page["page"]!!.jsonObject
        assertEquals(13, pg["fromSession"]!!.jsonPrimitive.content.toInt()); assertEquals(6, pg["returned"]!!.jsonPrimitive.content.toInt())
        assertEquals(19, pg["nextFromSession"]!!.jsonPrimitive.content.toInt())
        // 60 은 되고 61 은 안 된다
        assertEquals(60, ctx.call("preview_program", """{$base,"count":60}""").sc().arr("sessions").size)
        assertTrue(ctx.call("preview_program", """{$base,"count":61}""").isError())
        assertTrue(ctx.call("preview_program", """{$base,"count":6,"fromSession":201}""").isError())
        assertTrue(ctx.call("preview_program", """{$base,"count":6,"fromSession":0}""").isError())
    }

    @Test
    fun call_without_new_args_keeps_old_shape() = a2Test {
        val ctx = plainClient().ctx()
        val sc = ctx.call("preview_program", """{$sl}""").sc()
        assertEquals(6, sc.arr("sessions").size)
        assertEquals(1, sc.arr("sessions")[0]["session"]!!.jsonPrimitive.content.toInt())
        assertEquals("SHIFT", sc["schedule"]!!.jsonObject.str("skipPolicy"))
        assertEquals(7, sc["page"]!!.jsonObject["nextFromSession"]!!.jsonPrimitive.content.toInt())
        assertNull(sc.arr("sessions")[0]["scheduledDate"])
        assertNotNull(sc.arr("sessions")[0]["estimatedDate"])
    }

    // ---- 기구 보정이 실제 계획과 같다 ----

    private suspend fun Ctx.latProgram(): String {
        val pid = UUID.randomUUID().toString()
        val def = """{"schemaVersion":1,"name":"랫 프로그램","description":"d",
            "lifts":{"lat":{"exercise":{"id":"$latEx"}}},
            "progression":{"lat":{"type":"LINEAR","incrementKg":2.5}},
            "days":[{"key":"A","name":"Day A","exercises":[{"lift":"lat","sets":[{"count":2,"reps":5,"load":{"type":"WORKING"}}]}]}]}"""
        val r = c.post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return pid
    }

    private suspend fun Ctx.planExercise(iid: String): JsonObject {
        val r = c.get("/v1/program-instances/$iid/plan?count=1") { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return Json.parseToJsonElement(r.bodyAsText()).jsonArray[0].jsonObject.arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content == latEx }
    }

    private fun machineScenario(assisted: Boolean) = a2Test {
        val ctx = plainClient().ctx()
        if (assisted) assertFalse(ctx.call("set_exercise_units", """{"meanings":{"$latEx":"ASSISTED"}}""").isError())
        val sv = ctx.call(
            "save_location",
            """{"name":"짐박스","makeCurrent":true,"machines":[
                {"name":"MAG","kind":"PIN","exerciseIds":["$latEx"],"weightSteps":{"mode":"STEP","step":2.5}},
                {"name":"해머","kind":"PIN","exerciseIds":["$latEx"],"weightSteps":{"mode":"STEP","step":5}}]}""",
        )
        assertFalse(sv.isError(), sv.toString())
        // MAG 를 먼저 쓰면 기준 기구, 해머를 마지막에 쓰면 해머가 고른 기구. 해머 비율은 직접 1.2
        for ((hoursAgo, m) in listOf(100L to "MAG", 10L to "해머")) {
            val lg = ctx.call("log_session", """{"session":{"startedAt":"${java.time.Instant.now().minus(hoursAgo, java.time.temporal.ChronoUnit.HOURS)}","exercises":[{"exercise":{"id":"$latEx"},"machine":{"name":"$m"},"sets":[{"weightKg":50,"reps":8}]}]}}""")
            assertEquals("SAVED", lg.sc().str("status"), lg.toString())
        }
        assertFalse(ctx.call("save_location", """{"id":"${sv.sc()["location"]!!.jsonObject.str("id")}","machines":[{"name":"해머","ratioOverride":1.2}]}""").isError())
        val pid = ctx.latProgram()
        val iid = UUID.randomUUID().toString()
        val s = ctx.c.post("/v1/program-instances") {
            auth(ctx.uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$pid","startDate":"${LocalDate.now()}","tz":"Asia/Seoul","tm":{},"working":{"lat":47.5}}""")
        }
        assertEquals(HttpStatusCode.Created, s.status, s.bodyAsText())

        val pv = ctx.call("preview_program", """{"programId":"$pid","working":{"lat":47.5},"count":3}""")
        assertFalse(pv.isError(), pv.toString())
        val pe = pv.sc().arr("sessions")[0].arr("exercises").first()
        val planEx = ctx.planExercise(iid)
        assertEquals(planEx["machine"]!!.jsonObject.str("id"), pe["machine"]!!.jsonObject.str("id"))
        val planSets = planEx.arr("sets"); val pvSets = pe.arr("sets")
        assertEquals(planSets.size, pvSets.size)
        planSets.zip(pvSets).forEach { (a, b) ->
            assertEquals(a["targetWeightKg"]!!.jsonPrimitive.double, b["weightKg"]!!.jsonPrimitive.double)
            for (k in listOf("rawWeightKg", "stepSource", "stepLabel")) assertEquals(a[k], b[k], k)
        }
        val w = pvSets[0]["weightKg"]!!.jsonPrimitive.double
        if (assisted) {
            // 보조 종목은 기구 비율을 쓰지 않는다(MachineRatio.kt). 엔진이 47.5 를 기구 단계 5 로 올림(50)하고 raw 를 남긴다
            assertEquals(50.0, w)
            assertEquals(47.5, pvSets[0]["rawWeightKg"]!!.jsonPrimitive.double)
            assertEquals("LOCATION_MACHINE", pvSets[0].str("stepSource"))
        } else {
            // 47.5 × 1.2 = 57 → 해머 단계 5 로 내림 55
            assertEquals(55.0, w)
            assertEquals(57.0, pvSets[0]["rawWeightKg"]!!.jsonPrimitive.double)
            assertEquals("LOCATION_MACHINE", pvSets[0].str("stepSource"))
            assertTrue(pvSets[0].str("stepLabel").contains("해머"))
        }
        // 장소 지정(locationId)도 같은 결과
        val locId = sv.sc()["location"]!!.jsonObject.str("id")
        val pv2 = ctx.call("preview_program", """{"programId":"$pid","working":{"lat":47.5},"count":1,"locationId":"$locId"}""").sc().arr("sessions")[0]
        assertEquals(w, pv2.arr("exercises")[0].arr("sets")[0]["weightKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun preview_matches_real_plan_machine_correction_normal_floors() = machineScenario(false)

    @Test
    fun preview_matches_real_plan_machine_correction_assisted_ceils() = machineScenario(true)
}
