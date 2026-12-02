package com.fitlog.mcp

import com.fitlog.core.GymLocations
import com.fitlog.export.MiniSchema
import com.fitlog.core.GymMachines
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
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/location-uses-bundle1.md 서버·MCP 부분(1-1, 2, 3-1, 5)과 6절 서버 행 */
class LocationUsesBundle1Test {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        suspend fun get(path: String) = Json.parseToJsonElement(c.get(path) { auth(uid) }.bodyAsText())
        suspend fun settings() = get("/v1/me/settings").jsonObject
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.status() = sc().str("status")

    /** 장소 + 기구 [(이름, 기구 JSON 조각)] 를 만든다. 돌려주는 값: (장소 id, 기구 이름 → id) */
    private suspend fun Ctx.gym(name: String, current: Boolean, vararg machines: Pair<String, String>): Pair<String, Map<String, String>> {
        val ms = machines.joinToString(",") { (n, extra) -> """{"name":"$n","kind":"PLATE_LOADED","exerciseIds":["$squatEx"]$extra}""" }
        val r = call("save_location", """{"name":"$name","makeCurrent":$current,"machines":[$ms]}""")
        assertFalse(r.isError(), r.toString())
        val loc = r.sc()["location"]!!.jsonObject
        return loc.str("id") to loc.arr("machines").associate { it.str("name") to it.str("id") }
    }

    private fun session(startedAt: Instant, machine: String? = null, location: String? = null, weight: Int = 80, id: String? = null) =
        """{"session":{${id?.let { "\"id\":\"$it\"," } ?: ""}"startedAt":"$startedAt"${location?.let { ""","location":$it""" } ?: ""},"exercises":[{"exercise":{"id":"$squatEx"}${machine?.let { ""","machine":$it""" } ?: ""},"sets":[{"weightKg":$weight,"reps":8}]}]}}"""

    private fun sessionLocation(uid: UUID): List<UUID?> = transaction {
        WorkoutSessions.selectAll().where { (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() }
            .orderBy(WorkoutSessions.startedAt).map { it[WorkoutSessions.locationId] }
    }

    @Test
    fun instructions_and_tool_count_carry_the_weight_rule_without_new_tools() = a2Test {
        assertTrue(INSTRUCTIONS.contains("PER_SIDE") && INSTRUCTIONS.contains("양쪽 원판 합계"), "weight rule")
        assertTrue(INSTRUCTIONS.contains("get_profile.currentLocation") && INSTRUCTIONS.contains("makeCurrent"), "current location rule")
    }

    @Test
    fun per_side_machine_saves_weight_as_given_and_resolved_interpreted_as_explains_it() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym(
            "짐박스", true,
            "레그프레스" to ""","loadBasis":"PER_SIDE","emptyWeightKg":50""",
            "스미스" to ""","loadBasis":"TOTAL","emptyWeightKg":15""",
            "핀" to ""","loadBasis":"STACK"""",
            "표기 없음" to "",
        )
        var r = ctx.call("log_session", session(Instant.now().minus(1, ChronoUnit.HOURS), """{"name":"레그프레스"}"""))
        assertEquals("SAVED", r.status(), r.toString())
        val res = r.sc().arr("resolved")[0]
        assertEquals(ms.getValue("레그프레스"), res["machine"]!!.jsonObject.str("id"))
        val ia = res["interpretedAs"]!!.jsonObject
        assertEquals("PER_SIDE", ia.str("loadBasis"))
        assertEquals(50.0, ia["emptyWeightKg"]!!.jsonPrimitive.content.toDouble())
        assertTrue(ia.str("text").startsWith("PER_SIDE: 80kg = 양쪽 원판 합계(한쪽 40kg)"), ia.str("text"))
        assertTrue(ia.str("text").contains("50"), ia.str("text"))
        // 저장 값은 말한 그대로 80
        val sid = ctx.get("/v1/sessions").jsonArray[0].jsonObject.str("id")
        val saved = ctx.get("/v1/sessions/$sid").jsonObject
        assertEquals(80.0, saved["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject.str("weightKg").toDouble())

        r = ctx.call("log_session", session(Instant.now().minus(5, ChronoUnit.HOURS), """{"name":"스미스"}""", weight = 55))
        val tot = r.sc().arr("resolved")[0]["interpretedAs"]!!.jsonObject
        assertEquals("TOTAL", tot.str("loadBasis"))
        assertTrue(tot.str("text").contains("55") && tot.str("text").contains("빈 무게 포함 합계"), tot.str("text"))
        r = ctx.call("log_session", session(Instant.now().minus(9, ChronoUnit.HOURS), """{"name":"핀"}""", weight = 55))
        assertEquals("STACK", r.sc().arr("resolved")[0]["interpretedAs"]!!.jsonObject.str("loadBasis"))
        // loadBasis 가 없는 기구·기구 없음에는 interpretedAs 가 없다
        r = ctx.call("log_session", session(Instant.now().minus(13, ChronoUnit.HOURS), """{"name":"표기 없음"}"""))
        assertNull(r.sc().arr("resolved")[0]["interpretedAs"])
        r = ctx.call("log_session", session(Instant.now().minus(17, ChronoUnit.HOURS)))
        assertNull(r.sc().arr("resolved")[0]["interpretedAs"])
        assertEquals(loc, ctx.settings().str("currentLocationId"))
    }

    @Test
    fun omitted_location_uses_current_only_within_36_hours() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, _) = ctx.gym("짐박스", true, "레그프레스" to "")
        var r = ctx.call("log_session", session(Instant.now().minus(3, ChronoUnit.DAYS)))
        assertEquals("SAVED", r.status(), r.toString())
        r = ctx.call("log_session", session(Instant.now().minus(2, ChronoUnit.HOURS)))
        assertEquals("SAVED", r.status(), r.toString())
        // 오래된 것(3일 전) 먼저: 장소 없음, 오늘: 현재 장소
        assertEquals(listOf<UUID?>(null, UUID.fromString(loc)), sessionLocation(ctx.uid))
        // 명시하면 오래된 기록에도 붙는다
        r = ctx.call("log_session", session(Instant.now().minus(10, ChronoUnit.DAYS), location = """{"name":"짐박스"}"""))
        assertEquals("SAVED", r.status(), r.toString())
        assertEquals(UUID.fromString(loc), sessionLocation(ctx.uid).first())
    }

    @Test
    fun sessions_list_filters_by_location_and_none_and_shows_deleted_location_names_and_cleans_last_machine() = a2Test {
        val ctx = plainClient().ctx()
        val (gymA, msA) = ctx.gym("짐A", true, "머신A" to "")
        val (gymB, _) = ctx.gym("짐B", false, "머신B" to "")
        val now = Instant.now()
        assertEquals("SAVED", ctx.call("log_session", session(now.minus(2, ChronoUnit.HOURS), """{"name":"머신A"}""")).status())
        assertEquals("SAVED", ctx.call("log_session", session(now.minus(10, ChronoUnit.HOURS), """{"name":"머신B"}""", """{"name":"짐B"}""")).status())
        assertEquals("SAVED", ctx.call("log_session", session(now.minus(4, ChronoUnit.DAYS))).status())
        assertEquals(3, ctx.get("/v1/sessions").jsonArray.size)

        val a = ctx.get("/v1/sessions?locationId=$gymA").jsonArray.map { it.jsonObject }
        assertEquals(1, a.size)
        assertEquals(gymA, a[0].str("locationId"))
        assertEquals("짐A", a[0].str("locationName"))
        assertNull(a[0]["locationDeleted"])
        val none = ctx.get("/v1/sessions?locationId=none").jsonArray.map { it.jsonObject }
        assertEquals(1, none.size)
        assertNull(none[0]["locationId"])
        assertNull(none[0]["locationName"])
        assertEquals(1, ctx.get("/v1/sessions?locationId=$gymB").jsonArray.size)
        assertEquals(0, ctx.get("/v1/sessions?locationId=${UUID.randomUUID()}").jsonArray.size)
        assertEquals(HttpStatusCode.BadRequest, ctx.c.get("/v1/sessions?locationId=abc") { auth(ctx.uid) }.status)
        // 세션 상세에도 장소 이름
        val detail = ctx.get("/v1/sessions/${a[0].str("id")}").jsonObject
        assertEquals("짐A", detail.str("locationName"))

        // last_machine 에 짐A 키가 있다 → 장소를 지우면 사라진다
        assertTrue(ctx.settings()["lastMachine"]!!.jsonObject.containsKey(gymA))
        assertEquals(HttpStatusCode.NoContent, ctx.c.delete("/v1/locations/$gymA") { auth(ctx.uid) }.status)
        val lm = ctx.settings()["lastMachine"]!!.jsonObject
        assertFalse(lm.containsKey(gymA), lm.toString())
        assertTrue(lm.containsKey(gymB))
        // 삭제된 장소 세션: 이름은 그대로, locationDeleted true
        val del = ctx.get("/v1/sessions?locationId=$gymA").jsonArray.map { it.jsonObject }
        assertEquals(1, del.size)
        assertEquals("짐A", del[0].str("locationName"))
        assertEquals(true, del[0]["locationDeleted"]!!.jsonPrimitive.boolean)
        val delDetail = ctx.get("/v1/sessions/${del[0].str("id")}").jsonObject
        assertEquals("짐A", delDetail.str("locationName"))
        assertEquals(true, delDetail["locationDeleted"]!!.jsonPrimitive.boolean)
        assertNotNull(msA["머신A"])
    }

    @Test
    fun export_to_new_account_recreates_locations_and_links_sessions_then_reimport_reuses_and_revert_deletes_only_new() = a2Test {
        val a = plainClient().ctx()
        val (gym, ms) = a.gym(
            "짐박스", true,
            "레그프레스" to ""","loadBasis":"PER_SIDE","emptyWeightKg":50,"note":"메모"""",
            "핀 머신" to ""","weightSteps":{"mode":"STEP","step":5}""",
        )
        val gone = a.gym("지워질 곳", false, "삭제기구" to "")
        val now = Instant.now()
        assertEquals("SAVED", a.call("log_session", session(now.minus(2, ChronoUnit.HOURS), """{"name":"레그프레스"}""")).status())
        assertEquals("SAVED", a.call("log_session", session(now.minus(30, ChronoUnit.HOURS), """{"name":"삭제기구"}""", """{"name":"지워질 곳"}""")).status())
        assertEquals(HttpStatusCode.NoContent, a.c.delete("/v1/locations/${gone.first}") { auth(a.uid) }.status)

        val exportText = a.c.get("/v1/export.json") { auth(a.uid) }.bodyAsText()
        val export = Json.parseToJsonElement(exportText).jsonObject
        assertEquals(emptyList(), MiniSchema.load().validate(export), "내보내기가 공개 스키마를 지킨다")
        // 장소·기구 내보내기: 삭제된 장소는 빠지고, 기구 필드·좌표 칸이 들어 있다
        val locs = export.arr("locations")
        assertEquals(listOf("짐박스"), locs.map { it.str("name") })
        val lp = locs[0].arr("machines").first { it.str("name") == "레그프레스" }
        assertEquals(ms.getValue("레그프레스"), lp.str("id"))
        assertEquals("PER_SIDE", lp.str("loadBasis"))
        assertEquals(listOf(squatEx), lp["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals("메모", lp.str("note"))
        // 세션: location {id,name}, 종목 machine {id,name}(삭제된 장소·기구도 이름 스냅샷)
        val sess = export.arr("sessions")
        assertEquals(2, sess.size)
        val s1 = sess.first { it["location"]!!.jsonObject.str("id") == gym }
        assertEquals("짐박스", s1["location"]!!.jsonObject.str("name"))
        assertEquals("레그프레스", s1.arr("exercises")[0]["machine"]!!.jsonObject.str("name"))
        val s2 = sess.first { it["location"]!!.jsonObject.str("id") == gone.first }
        assertEquals("지워질 곳", s2["location"]!!.jsonObject.str("name"))
        assertEquals("삭제기구", s2.arr("exercises")[0]["machine"]!!.jsonObject.str("name"))

        // 새 계정으로 가져오기(앱 채널)
        val b = plainClient().ctx()
        suspend fun imp(uid: UUID, path: String = "/v1/imports", body: String = exportText) =
            b.c.post(path) { auth(uid); jsonBody(); setBody("""{"bundle":$body}""") }
        val prev = Json.parseToJsonElement(imp(b.uid, "/v1/imports/preview").bodyAsText()).jsonObject
        assertEquals(1, prev["counts"]!!.jsonObject["locations"]!!.jsonObject["create"]!!.jsonPrimitive.content.toInt())
        val first = imp(b.uid)
        assertEquals(HttpStatusCode.Created, first.status, first.bodyAsText())
        val batch = Json.parseToJsonElement(first.bodyAsText()).jsonObject
        val bLocs = b.get("/v1/locations").jsonArray.map { it.jsonObject }
        assertEquals(listOf("짐박스"), bLocs.map { it.str("name") })
        val newLoc = bLocs[0]
        assertNotEquals(gym, newLoc.str("id"), "다른 계정이 쓰는 id 라 새 id")
        val nm = newLoc["machines"]!!.jsonArray.map { it.jsonObject }
        assertEquals(setOf("레그프레스", "핀 머신"), nm.map { it.str("name") }.toSet())
        val leg = nm.first { it.str("name") == "레그프레스" }
        assertEquals("PER_SIDE", leg.str("loadBasis"))
        assertEquals(50.0, leg["emptyWeightKg"]!!.jsonPrimitive.content.toDouble())
        assertEquals(listOf(squatEx), leg["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertTrue(nm.first { it.str("name") == "핀 머신" }["weightSteps"] != null)
        // 세션이 새 장소·새 기구로 연결(옛 id 가 아님). 지워진 장소 세션은 장소 없이 + 기구 이름만
        val bs = b.get("/v1/sessions").jsonArray.map { it.jsonObject }
        assertEquals(2, bs.size)
        val linked = bs.first { it["locationId"] != null }
        assertEquals(newLoc.str("id"), linked.str("locationId"))
        val ld = b.get("/v1/sessions/${linked.str("id")}").jsonObject
        assertEquals(leg.str("id"), ld["exercises"]!!.jsonArray[0].jsonObject.str("machineId"))
        assertNotEquals(ms.getValue("레그프레스"), leg.str("id"))
        val orphan = bs.first { it["locationId"] == null }
        val od = b.get("/v1/sessions/${orphan.str("id")}").jsonObject
        assertEquals("삭제기구", od["exercises"]!!.jsonArray[0].jsonObject.str("machineName"))
        assertNull(od["exercises"]!!.jsonArray[0].jsonObject["machineId"])

        // 같은 계정 재가져오기: 장소 재사용, 새로 안 만듦
        val again = Json.parseToJsonElement(imp(b.uid, "/v1/imports/preview").bodyAsText()).jsonObject
        assertEquals(1, again["counts"]!!.jsonObject["locations"]!!.jsonObject["reuse"]!!.jsonPrimitive.content.toInt())
        assertNull(again["counts"]!!.jsonObject["locations"]!!.jsonObject["create"])
        imp(b.uid)
        assertEquals(1, b.get("/v1/locations").jsonArray.size)
        // 원래 계정(id 가 내 장소)에도 재사용: 새 장소·기구를 만들지 않는다
        val before = a.get("/v1/locations").jsonArray.single().jsonObject["machines"]!!.jsonArray.size
        imp(a.uid)
        val aLocs = a.get("/v1/locations").jsonArray.map { it.jsonObject }
        assertEquals(1, aLocs.size)
        assertEquals(before, aLocs[0]["machines"]!!.jsonArray.size)

        // 되돌리기: 이번에 만든 장소·기구만 소프트 삭제
        val rv = b.c.post("/v1/imports/${batch.str("id")}/revert") { auth(b.uid) }
        assertEquals(HttpStatusCode.OK, rv.status)
        assertEquals(0, b.get("/v1/locations").jsonArray.size)
        transaction {
            assertNotNull(GymLocations.selectAll().where { GymLocations.id eq UUID.fromString(newLoc.str("id")) }.single()[GymLocations.deletedAt])
            assertTrue(GymMachines.selectAll().where { GymMachines.locationId eq UUID.fromString(newLoc.str("id")) }.all { it[GymMachines.deletedAt] != null })
            // 원래 계정의 장소·기구는 그대로
            assertNull(GymLocations.selectAll().where { GymLocations.id eq UUID.fromString(gym) }.single()[GymLocations.deletedAt])
            assertTrue(GymMachines.selectAll().where { GymMachines.locationId eq UUID.fromString(gym) }.all { it[GymMachines.deletedAt] == null })
        }
    }

    @Test
    fun import_reuses_location_by_name_and_maps_machines_by_name() = a2Test {
        val a = plainClient().ctx()
        a.gym("짐박스", true, "레그프레스" to ""","loadBasis":"PER_SIDE"""")
        val b = plainClient().ctx()
        val (bLoc, bMs) = b.gym("짐박스", true, "레그프레스" to "")
        val bundle = """{"schemaVersion":1,"locations":[{"id":"${UUID.randomUUID()}","name":"짐박스","machines":[{"id":"${UUID.randomUUID()}","name":"레그프레스","kind":"OTHER","exerciseIds":["$squatEx"]}]}]}"""
        val r = b.c.post("/v1/imports/preview") { auth(b.uid); jsonBody(); setBody("""{"bundle":$bundle}""") }
        val counts = Json.parseToJsonElement(r.bodyAsText()).jsonObject["counts"]!!.jsonObject["locations"]!!.jsonObject
        assertEquals("1", counts.str("reuse"))
        assertEquals(bLoc, b.get("/v1/locations").jsonArray.single().jsonObject.str("id"))
        assertNotNull(bMs["레그프레스"])
    }

    @Test
    fun csv_sets_ends_with_location_and_machine_columns() = a2Test {
        val ctx = plainClient().ctx()
        ctx.gym("짐박스", true, "레그프레스" to "")
        assertEquals("SAVED", ctx.call("log_session", session(Instant.now().minus(2, ChronoUnit.HOURS), """{"name":"레그프레스"}""")).status())
        val csv = ctx.c.get("/v1/export.csv?kind=sets") { auth(ctx.uid) }.bodyAsText().removePrefix("﻿").lines()
        assertTrue(csv[0].endsWith(",set_type,location,machine"), csv[0])
        assertTrue(csv[1].endsWith(",NORMAL,짐박스,레그프레스"), csv[1])
    }

    @Test
    fun get_profile_current_location_summary_has_no_coordinates_and_counts_locations() = a2Test {
        val ctx = plainClient().ctx()
        var p = ctx.call("get_profile").sc()
        assertNull(p["currentLocation"])
        assertEquals(0, p["locationCount"]!!.jsonPrimitive.content.toInt())
        val r = ctx.call(
            "save_location",
            """{"name":"짐박스","makeCurrent":true,"dumbbells":[10,20],"equipment":["BARBELL"],"place":{"address":"서울 어딘가 1","lat":37.5,"lng":127.0},"machines":[{"name":"레그프레스","exerciseIds":["$squatEx"]},{"name":"랫풀"}]}""",
        )
        assertFalse(r.isError(), r.toString())
        ctx.call("save_location", """{"name":"두번째"}""")
        p = ctx.call("get_profile").sc()
        assertEquals(2, p["locationCount"]!!.jsonPrimitive.content.toInt())
        val cur = p["currentLocation"]!!.jsonObject
        assertEquals("짐박스", cur.str("name"))
        assertEquals(2, cur["machineCount"]!!.jsonPrimitive.content.toInt())
        assertEquals(true, cur["hasDumbbells"]!!.jsonPrimitive.boolean)
        assertEquals(listOf("BARBELL"), cur["equipment"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(setOf("id", "name", "machineCount", "equipment", "hasDumbbells"), cur.keys)
        assertFalse(cur.toString().contains("서울") || cur.toString().contains("37.5"), cur.toString())
    }

    @Test
    fun list_sessions_filters_by_location_id_and_name_and_get_session_names_location_and_machine() = a2Test {
        val ctx = plainClient().ctx()
        val (gymA, _) = ctx.gym("짐A", true, "머신A" to "")
        ctx.gym("짐B", false, "머신B" to "")
        val now = Instant.now()
        ctx.call("log_session", session(now.minus(2, ChronoUnit.HOURS), """{"name":"머신A"}"""))
        ctx.call("log_session", session(now.minus(10, ChronoUnit.HOURS), """{"name":"머신B"}""", """{"name":"짐B"}"""))
        ctx.call("log_session", session(now.minus(5, ChronoUnit.DAYS)))

        var r = ctx.call("list_sessions").sc()
        assertEquals(3, r["count"]!!.jsonPrimitive.content.toInt())
        assertEquals(setOf("짐A", "짐B"), r.arr("sessions").mapNotNull { it["locationName"]?.jsonPrimitive?.content }.toSet())
        r = ctx.call("list_sessions", """{"locationId":"$gymA"}""").sc()
        assertEquals(listOf("짐A"), r.arr("sessions").map { it.str("locationName") })
        r = ctx.call("list_sessions", """{"locationName":"짐b"}""").sc()
        assertEquals(listOf("짐B"), r.arr("sessions").map { it.str("locationName") })
        r = ctx.call("list_sessions", """{"locationId":"none"}""").sc()
        assertEquals(1, r["count"]!!.jsonPrimitive.content.toInt())
        r = ctx.call("list_sessions", """{"locationName":"없는 곳"}""").sc()
        assertEquals(0, r["count"]!!.jsonPrimitive.content.toInt())
        assertNotNull(r["note"])

        val sid = ctx.call("list_sessions", """{"locationId":"$gymA"}""").sc().arr("sessions")[0].str("id")
        val s = ctx.call("get_session", """{"id":"$sid"}""").sc()
        assertEquals("짐A", s.str("locationName"))
        assertEquals("머신A", s["session"]!!.jsonObject.arr("exercises")[0].str("machineName"))
    }

    @Test
    fun save_location_make_current_returns_previous_current_location_id() = a2Test {
        val ctx = plainClient().ctx()
        var r = ctx.call("save_location", """{"name":"홈짐","makeCurrent":true}""")
        assertNull(r.sc()["previousCurrentLocationId"])
        val home = r.sc()["location"]!!.jsonObject.str("id")
        r = ctx.call("save_location", """{"name":"출장지","makeCurrent":true}""")
        assertEquals(home, r.sc().str("previousCurrentLocationId"))
        // 현재 장소를 그대로 다시 지정하거나 makeCurrent 가 아니면 없다
        val trip = r.sc()["location"]!!.jsonObject.str("id")
        r = ctx.call("save_location", """{"id":"$trip","makeCurrent":true}""")
        assertNull(r.sc()["previousCurrentLocationId"])
        r = ctx.call("save_location", """{"name":"세번째"}""")
        assertNull(r.sc()["previousCurrentLocationId"])
    }
}
