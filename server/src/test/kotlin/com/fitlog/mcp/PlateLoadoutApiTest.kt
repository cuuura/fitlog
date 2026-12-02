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
import java.time.LocalDate
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/plate-loadout.md 2·3·5절: 장소 원판으로 구성 가능한 무게(LOCATION_PLATES)·plateLoadout·PLATES_UNKNOWN */
class PlateLoadoutApiTest {
    private val latEx = "019b76da-4000-7000-8000-000000000028" // 랫 풀다운(MACHINE)
    private val squatEx = "019b76da-4000-7000-8000-000000000001" // 스쿼트(BARBELL)
    private val plates = """[{"kg":2.5},{"kg":5},{"kg":10},{"kg":20}]"""

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean

    private suspend fun Ctx.program(exId: String, rule: String = """{"type":"LINEAR","incrementKg":2.5}"""): String {
        val pid = UUID.randomUUID().toString()
        val def = """{"schemaVersion":1,"name":"원판 프로그램","description":"d",
            "lifts":{"lift":{"exercise":{"id":"$exId"}}},
            "progression":{"lift":$rule},
            "days":[{"key":"A","name":"Day A","exercises":[{"lift":"lift","sets":[
              {"count":1,"reps":5,"warmup":true,"load":{"type":"WORKING","value":0.5}},
              {"count":2,"reps":5,"load":{"type":"WORKING"}},
              {"count":1,"reps":8,"load":{"type":"WORKING","value":0.85}}]}]}]}"""
        val r = c.post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return pid
    }

    private suspend fun Ctx.location(machines: String, platesJson: String = plates, barKg: Int = 20) {
        val r = call("save_location", """{"name":"짐박스","makeCurrent":true,"barKg":$barKg,"plates":$platesJson,"machines":[$machines]}""")
        assertFalse(r.isError(), r.toString())
    }

    private suspend fun Ctx.previewSets(pid: String, working: Double): List<JsonObject> {
        val r = call("preview_program", """{"programId":"$pid","working":{"lift":$working},"count":1}""")
        assertFalse(r.isError(), r.toString())
        return r.sc().arr("sessions")[0].arr("exercises").first().arr("sets")
    }

    private fun JsonObject.perSide() = this["plateLoadout"]!!.jsonObject["perSideKg"]!!.jsonArray.map { it.jsonPrimitive.double }
    private fun JsonObject.w() = this["weightKg"]!!.jsonPrimitive.double

    @Test
    fun plate_loaded_machine_without_steps_floors_to_constructible_with_combo_in_every_set() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"플레이트 로디드 로우","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        assertEquals(4, sets.size)
        // 워밍업 38.75 → 35, 메인 77.5 → 75, 백오프 65.875 → 65
        assertEquals(listOf(35.0, 75.0, 75.0, 65.0), sets.map { it.w() })
        sets.forEach { assertEquals("LOCATION_PLATES", it.str("stepSource")); assertEquals("원판 기준 · 2.5·5·10·20", it.str("stepLabel")) }
        assertEquals(77.5, sets[1]["rawWeightKg"]!!.jsonPrimitive.double)
        assertEquals(listOf(20.0, 10.0, 5.0, 2.5), sets[1].perSide())
        assertEquals("PER_SIDE", sets[1]["plateLoadout"]!!.jsonObject.str("basis"))
        assertEquals(0.0, sets[1]["plateLoadout"]!!.jsonObject["emptyKg"]!!.jsonPrimitive.double)
        assertNull(sets[1]["stepWarning"])
    }

    @Test
    fun exact_weight_gets_combo_without_raw() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"플레이트 로디드 로우","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 80.0)
        assertEquals(80.0, sets[1].w())
        assertNull(sets[1]["rawWeightKg"]); assertNull(sets[1]["stepSource"])
        assertEquals(listOf(20.0, 20.0), sets[1].perSide())
    }

    @Test
    fun machine_weight_steps_take_priority_over_plates() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"MAG","kind":"PLATE_LOADED","exerciseIds":["$latEx"],"weightSteps":{"mode":"STEP","step":2.5}}""")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        assertEquals(77.5, sets[1].w())
        assertNull(sets[1]["plateLoadout"]); assertNull(sets[1]["stepWarning"])
    }

    @Test
    fun no_plates_registered_is_unknown_and_not_assumed_constructible() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"플레이트 로디드 로우","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""", platesJson = "[]")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        assertEquals(77.5, sets[1].w()) // 기본 반올림(2.5 단위)
        sets.forEach { assertEquals("PLATES_UNKNOWN", it.str("stepWarning")); assertNull(it["plateLoadout"]); assertNull(it["stepSource"]) }
    }

    @Test
    fun stack_machine_is_not_a_plate_target() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"레그컬","kind":"PLATE_LOADED","loadBasis":"STACK","exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        assertEquals(77.5, sets[1].w()); assertNull(sets[1]["plateLoadout"]); assertNull(sets[1]["stepWarning"])
    }

    @Test
    fun total_basis_machine_adds_empty_weight() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"스미스","kind":"SMITH","emptyWeightKg":15,"exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        // 15 + 2·s: 77.5 → s 31.25 → 30 → 75
        assertEquals(75.0, sets[1].w())
        assertEquals(listOf(20.0, 10.0), sets[1].perSide())
        assertEquals("TOTAL", sets[1]["plateLoadout"]!!.jsonObject.str("basis"))
        assertEquals(15.0, sets[1]["plateLoadout"]!!.jsonObject["emptyKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun per_arm_machine_uses_single_arm_plates() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"MTS","kind":"PLATE_LOADED","isoLateral":true,"loadBasis":"PER_ARM","exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 27.7)
        assertEquals(27.5, sets[1].w())
        assertEquals(listOf(20.0, 5.0, 2.5), sets[1].perSide())
        assertEquals("PER_ARM", sets[1]["plateLoadout"]!!.jsonObject.str("basis"))
    }

    @Test
    fun barbell_without_machine_uses_location_bar_as_total() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("", barKg = 20)
        val sets = ctx.previewSets(ctx.program(squatEx), 77.5)
        assertEquals(75.0, sets[1].w()); assertEquals(77.5, sets[1]["rawWeightKg"]!!.jsonPrimitive.double)
        assertEquals("TOTAL", sets[1]["plateLoadout"]!!.jsonObject.str("basis"))
        assertEquals(20.0, sets[1]["plateLoadout"]!!.jsonObject["emptyKg"]!!.jsonPrimitive.double)
        assertEquals(listOf(20.0, 5.0, 2.5), sets[1].perSide())
        assertEquals("LOCATION_PLATES", sets[1].str("stepSource"))
    }

    @Test
    fun barbell_without_plates_has_no_warning() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("", platesJson = "[]")
        val sets = ctx.previewSets(ctx.program(squatEx), 77.5)
        assertEquals(77.5, sets[1].w()); assertNull(sets[1]["stepWarning"]); assertNull(sets[1]["plateLoadout"])
    }

    @Test
    fun barbell_with_other_bar_weight() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("", barKg = 15)
        val sets = ctx.previewSets(ctx.program(squatEx), 62.5)
        // 15 + 2·s: 62.5 → s 23.75 → 22.5 → 60
        assertEquals(60.0, sets[1].w())
        assertEquals(15.0, sets[1]["plateLoadout"]!!.jsonObject["emptyKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun assisted_exercise_ceils_to_constructible() = a2Test {
        val ctx = plainClient().ctx()
        assertFalse(ctx.call("set_exercise_units", """{"meanings":{"$latEx":"ASSISTED"}}""").isError())
        ctx.location("""{"name":"어시스트 풀업","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""")
        val sets = ctx.previewSets(ctx.program(latEx), 77.5)
        assertEquals(80.0, sets[1].w()); assertEquals(77.5, sets[1]["rawWeightKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun no_location_means_no_plate_logic_and_no_warning() = a2Test {
        val ctx = plainClient().ctx()
        val sets = ctx.previewSets(ctx.program(squatEx), 77.5)
        assertEquals(77.5, sets[1].w()); assertNull(sets[1]["stepWarning"]); assertNull(sets[1]["plateLoadout"])
    }

    @Test
    fun get_plan_and_deload_today_carry_the_same_combo() = a2Test {
        val ctx = plainClient().ctx()
        ctx.location("""{"name":"플레이트 로디드 로우","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""")
        val pid = ctx.program(latEx, """{"type":"LINEAR","incrementKg":2.5,"deloadPercent":0.1}""")
        val iid = UUID.randomUUID().toString()
        val s = ctx.c.post("/v1/program-instances") {
            auth(ctx.uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$pid","startDate":"${LocalDate.now()}","tz":"Asia/Seoul","tm":{},"working":{"lift":85}}""")
        }
        assertEquals(HttpStatusCode.Created, s.status, s.bodyAsText())
        val plan = Json.parseToJsonElement(ctx.c.get("/v1/program-instances/$iid/plan?count=1") { auth(ctx.uid) }.bodyAsText()).jsonArray[0].jsonObject
        val ps = plan.arr("exercises")[0].arr("sets")
        assertEquals(85.0, ps[1]["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals(listOf(20.0, 20.0, 2.5), ps[1]["plateLoadout"]!!.jsonObject["perSideKg"]!!.jsonArray.map { it.jsonPrimitive.double })
        // 디로드: 85 × 0.9 = 76.5 → 75, 원판 조합·출처가 새 무게에 맞다
        val d = ctx.c.post("/v1/program-instances/$iid/deload-today") { auth(ctx.uid); jsonBody(); setBody("""{"planSeq":1,"accept":true}""") }
        assertEquals(HttpStatusCode.OK, d.status, d.bodyAsText())
        val ds = Json.parseToJsonElement(d.bodyAsText()).jsonObject["workout"]!!.jsonObject.arr("exercises")[0].arr("sets")
        assertEquals(75.0, ds[1]["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals(76.5, ds[1]["rawWeightKg"]!!.jsonPrimitive.double)
        assertEquals("LOCATION_PLATES", ds[1]["stepSource"]!!.jsonPrimitive.content)
        assertEquals(listOf(20.0, 10.0, 5.0, 2.5), ds[1]["plateLoadout"]!!.jsonObject["perSideKg"]!!.jsonArray.map { it.jsonPrimitive.double })
        assertTrue(ds.all { it["plateLoadout"] != null || it["targetWeightKg"] == null })
    }
}
