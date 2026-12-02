package com.fitlog.mcp

import com.fitlog.core.Exercises
import com.fitlog.core.Ids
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
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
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

/** contracts/v1.2/location-uses-bundle2-3.md 1-4: 시작 전 '이 장소에서 못 하는 종목'(locationCheck) */
class LocationCheckTest {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"
    private val all = """"squat":100,"bench":70,"row":60,"ohp":45,"deadlift":130"""
    private val working = """"squat":60,"bench":50,"row":40,"ohp":30,"deadlift":80"""

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    private suspend fun Ctx.exercise(name: String, muscle: String, equipment: List<String>): String {
        val id = Ids.newId().toString()
        val r = c.post("/v1/exercises") {
            auth(conn.userId); jsonBody()
            setBody("""{"id":"$id","nameKo":"$name","type":"DUMBBELL","primaryMuscle":"$muscle","equipment":[${equipment.joinToString(",") { "\"$it\"" }}]}""")
        }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return id
    }

    private suspend fun Ctx.location(equipment: String, status: String = "COMPLETE"): String {
        val r = c.post("/v1/locations") { auth(conn.userId); jsonBody(); setBody("""{"name":"덤벨짐","equipment":$equipment,"equipmentStatus":"$status"}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return Json.parseToJsonElement(r.bodyAsText()).jsonObject["id"]!!.jsonPrimitive.content
    }

    private fun squatMuscle() = transaction { Exercises.selectAll().where { Exercises.id eq UUID.fromString(squatEx) }.single()[Exercises.primaryMuscle] }

    @Test
    fun preview_lists_barbell_squat_as_unavailable_at_dumbbell_only_gym_with_alternatives_and_scenario_together() = a2Test {
        val c = plainClient()
        val x = c.ctx()
        val alt = x.exercise("가가덤벨스쿼트", squatMuscle(), listOf("DUMBBELL"))
        val loc = x.location("""["DUMBBELL"]""")

        val res = x.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":3,"scenario":"ALL_SUCCESS","locationId":"$loc"}""")
        assertFalse(res.isError(), res.toString())
        // 기존 계산(scenario)은 그대로
        assertTrue(res.sc()["sessions"]!!.jsonArray[1].jsonObject["projected"]!!.jsonPrimitive.boolean)
        val check = res.sc()["locationCheck"]!!.jsonObject
        assertEquals(loc, check["locationId"]!!.jsonPrimitive.content)
        assertEquals("덤벨짐", check["locationName"]!!.jsonPrimitive.content)
        val squat = check["unavailable"]!!.jsonArray.map { it.jsonObject }.first { it["exerciseId"]!!.jsonPrimitive.content == squatEx }
        assertEquals("squat", squat["liftKey"]!!.jsonPrimitive.content)
        assertEquals("NO_EQUIPMENT", squat["reason"]!!.jsonPrimitive.content)
        assertTrue(squat["missing"]!!.jsonArray.isNotEmpty())
        val alts = squat["alternatives"]!!.jsonArray.map { it.jsonObject }
        assertTrue(alts.size in 1..3)
        assertTrue(alts.any { it["exerciseId"]!!.jsonPrimitive.content == alt && it["atLocation"]!!.jsonPrimitive.content == "EQUIPMENT" })
        assertTrue("덤벨짐" in res["content"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content)

        // validate_program 도 같은 점검
        val prog = c.mcpCall(x.conn.access, x.sid, "get_program", """{"templateKey":"stronglifts-5x5"}""").result().sc()["program"]!!.jsonObject
        val def = prog["definition"]!!
        val v = x.call("validate_program", """{"definition":$def,"locationId":"$loc"}""")
        assertFalse(v.isError(), v.toString())
        assertNotNull(v.sc()["locationCheck"])

        // REST 시작 미리보기
        val pid = ProgramTemplates.idOf("stronglifts-5x5")
        val r = c.post("/v1/programs/$pid/preview") {
            auth(x.conn.userId); jsonBody(); setBody("""{"working":{$working},"count":1,"locationId":"$loc"}""")
        }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val rc = Json.parseToJsonElement(r.bodyAsText()).jsonObject["locationCheck"]!!.jsonObject
        assertTrue(rc["unavailable"]!!.jsonArray.any { it.jsonObject["exerciseId"]!!.jsonPrimitive.content == squatEx })
    }

    @Test
    fun partial_or_unknown_equipment_gives_not_registered_and_complete_gives_no_equipment() = a2Test {
        val c = plainClient()
        val x = c.ctx()
        for (status in listOf("PARTIAL", "UNKNOWN")) {
            val loc = x.location("""["DUMBBELL"]""", status)
            val res = x.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":1,"locationId":"$loc"}""")
            val squat = res.sc()["locationCheck"]!!.jsonObject["unavailable"]!!.jsonArray.map { it.jsonObject }.first { it["exerciseId"]!!.jsonPrimitive.content == squatEx }
            assertEquals("NOT_REGISTERED", squat["reason"]!!.jsonPrimitive.content, status)
            assertTrue(squat["missing"]!!.jsonArray.isNotEmpty())
        }
        val complete = x.location("""["DUMBBELL"]""", "COMPLETE")
        val res = x.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":1,"locationId":"$complete"}""")
        val squat = res.sc()["locationCheck"]!!.jsonObject["unavailable"]!!.jsonArray.map { it.jsonObject }.first { it["exerciseId"]!!.jsonPrimitive.content == squatEx }
        assertEquals("NO_EQUIPMENT", squat["reason"]!!.jsonPrimitive.content)
    }

    @Test
    fun no_location_has_no_check_and_empty_equipment_gym_lists_nothing() = a2Test {
        val c = plainClient()
        val x = c.ctx()
        // 현재 장소 없음 → 필드 없음
        assertNull(x.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":1}""").sc()["locationCheck"])
        // 장소 equipment 가 비어 있으면 모름 → 목록에 넣지 않음
        val empty = x.location("[]")
        val r = x.call("preview_program", """{"templateKey":"stronglifts-5x5","oneRm":{$all},"count":1,"locationId":"$empty"}""")
        assertTrue(r.sc()["locationCheck"]!!.jsonObject["unavailable"]!!.jsonArray.isEmpty())
    }

    @Test
    fun start_program_is_never_blocked_and_warns_not_available_here() = a2Test {
        val c = plainClient()
        val x = c.ctx()
        val loc = x.location("""["DUMBBELL"]""")
        val res = x.call(
            "start_program",
            """{"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul","working":{$working},"locationId":"$loc"}""",
        )
        assertFalse(res.isError(), res.toString())
        assertEquals("SAVED", res.sc()["status"]!!.jsonPrimitive.content)
        val warn = res.sc()["warnings"]!!.jsonArray.map { it.jsonObject }.filter { it["code"]!!.jsonPrimitive.content == "NOT_AVAILABLE_HERE" }
        assertTrue(warn.any { it["liftKey"]!!.jsonPrimitive.content == "squat" }, warn.toString())
        assertTrue(warn.all { it["message"]!!.jsonPrimitive.content.isNotEmpty() && it["exercise"] != null })
        assertTrue(res.sc()["locationCheck"]!!.jsonObject["unavailable"]!!.jsonArray.isNotEmpty())
    }
}
