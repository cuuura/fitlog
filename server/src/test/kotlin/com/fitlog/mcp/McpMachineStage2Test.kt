package com.fitlog.mcp

import com.fitlog.core.Exercises
import com.fitlog.core.GymMachineExercises
import com.fitlog.core.GymMachines
import com.fitlog.core.UserSettingsTable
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
import io.ktor.client.request.put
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
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage2.md 1·3절: 마지막 기구 기억, 계획 machine, list_exercise_machines, 기구 기록, 종목 생성 가드 */
class McpMachineStage2Test {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"
    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""
    private val others = """"bench":60,"row":50,"ohp":40,"deadlift":120"""
    private val steps5 = """{"mode":"STEP","step":5}"""
    private val steps10 = """{"mode":"STEP","step":10}"""

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        suspend fun settings() = Json.parseToJsonElement(c.get("/v1/me/settings") { auth(uid) }.bodyAsText()).jsonObject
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
    private fun JsonObject.conflict(code: String) = sc()["conflicts"]!!.jsonArray.map { it.jsonObject }.first { it.str("code") == code }

    /** 장소 + 기구 [(이름, 단계 JSON 또는 null)] 를 만들고 id 들을 돌려준다 */
    private suspend fun Ctx.gym(name: String, current: Boolean, machines: List<Triple<String, String?, List<String>>>): Pair<String, Map<String, String>> {
        val ms = machines.joinToString(",") { (n, st, ex) ->
            """{"name":"$n","kind":"PIN","exerciseIds":[${ex.joinToString(",") { "\"$it\"" }}]""" + (st?.let { ""","weightSteps":$it""" } ?: "") + "}"
        }
        val r = call("save_location", """{"name":"$name","makeCurrent":$current,"machines":[$ms]}""")
        assertFalse(r.isError(), r.toString())
        val loc = r.sc()["location"]!!.jsonObject
        return loc.str("id") to loc.arr("machines").associate { it.str("name") to it.str("id") }
    }

    private suspend fun Ctx.putSession(sid: String, startedAt: String, locationId: String?, exerciseId: String, machineId: String?, includeKeys: Boolean = true): HttpStatusCode {
        val se = UUID.randomUUID()
        val loc = if (includeKeys) ""","locationId":${locationId?.let { "\"$it\"" } ?: "null"}""" else ""
        val mac = if (includeKeys) ""","machineId":${machineId?.let { "\"$it\"" } ?: "null"}""" else ""
        val r = c.put("/v1/sessions/$sid") {
            auth(uid); jsonBody()
            setBody("""{"id":"$sid","startedAt":"$startedAt","endedAt":"$startedAt","tz":"Asia/Seoul"$loc,"exercises":[{"id":"$se","exerciseId":"$exerciseId","position":0$mac,"sets":[]}]}""")
        }
        return r.status
    }

    @Test
    fun session_save_remembers_last_machine_and_plan_follows_it_without_touching_settings() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("핀 A", steps5, listOf(squatEx)), Triple("핀 B", steps10, listOf(squatEx))))
        val (other, oms) = ctx.gym("다른 곳", false, listOf(Triple("플레이트", """{"mode":"STEP","step":2.5}""", listOf(squatEx))))
        // 현재 장소는 첫 장소 그대로여야 한다
        assertEquals(loc, ctx.settings().str("currentLocationId"))
        val started = ctx.call("start_program", """{$sl,"working":{"squat":57,$others}}""")
        assertFalse(started.isError(), started.toString())
        val iid = started.sc().str("instanceId")

        fun squat(plan: JsonObject) = plan.arr("plan")[0].arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content == squatEx }
        // 기억이 없으면 position 이 가장 작은 기구(FIRST), 옵션 둘, get_plan 옵션에는 단계가 없다
        var e = squat(ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc())
        assertEquals(ms.getValue("핀 A"), e["machine"]!!.jsonObject.str("id"))
        assertEquals("FIRST", e["machine"]!!.jsonObject.str("source"))
        assertEquals(2, e["machineOptions"]!!.jsonArray.size)
        assertNull(e["machineOptions"]!!.jsonArray[0].jsonObject["weightSteps"])
        assertEquals("핀 A", e["machineOptions"]!!.jsonArray[0].jsonObject.str("name"))

        // 세션 저장(PUT): 핀 B 로 11/20
        val s1 = UUID.randomUUID().toString()
        assertEquals(HttpStatusCode.OK, ctx.putSession(s1, "2026-11-20T01:00:00Z", loc, squatEx, ms.getValue("핀 B")))
        val last = ctx.settings()["lastMachine"]!!.jsonObject
        assertEquals(ms.getValue("핀 B"), last[loc]!!.jsonObject.str(squatEx))
        e = squat(ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc())
        assertEquals(ms.getValue("핀 B"), e["machine"]!!.jsonObject.str("id"))
        assertEquals("LAST_USED", e["machine"]!!.jsonObject.str("source"))
        val set = e["sets"]!!.jsonArray.map { it.jsonObject }.first { it["isWarmup"]!!.jsonPrimitive.boolean.not() }
        assertEquals(50.0, set["targetWeightKg"]!!.jsonPrimitive.double) // 핀 B 단계 10 → 57 → 50
        assertEquals("짐박스 · 핀 B", set.str("stepLabel"))

        // 더 오래된 세션(11/10)이 핀 A 로 저장돼도 기억은 그대로
        assertEquals(HttpStatusCode.OK, ctx.putSession(UUID.randomUUID().toString(), "2026-11-10T01:00:00Z", loc, squatEx, ms.getValue("핀 A")))
        assertEquals(ms.getValue("핀 B"), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))
        // 기구를 안 고른(null) 세션은 지우지 않는다, 더 최근 세션이 다른 기구면 바뀐다
        assertEquals(HttpStatusCode.OK, ctx.putSession(UUID.randomUUID().toString(), "2026-11-25T01:00:00Z", loc, squatEx, null))
        assertEquals(ms.getValue("핀 B"), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))
        assertEquals(HttpStatusCode.OK, ctx.putSession(UUID.randomUUID().toString(), "2026-11-26T01:00:00Z", loc, squatEx, ms.getValue("핀 A")))
        assertEquals(ms.getValue("핀 A"), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))
        // 장소가 없는 세션은 기억하지 않는다
        assertEquals(HttpStatusCode.OK, ctx.putSession(UUID.randomUUID().toString(), "2026-11-27T01:00:00Z", null, squatEx, ms.getValue("핀 B")))
        assertEquals(ms.getValue("핀 A"), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))

        // 계획 locationId: 다른 장소의 기구·단계. 설정의 현재 장소는 그대로
        val r = ctx.c.get("/v1/program-instances/$iid/plan?count=1&locationId=$other") { auth(ctx.uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val ex = Json.parseToJsonElement(r.bodyAsText()).jsonArray[0].jsonObject.arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content == squatEx }
        assertEquals(oms.getValue("플레이트"), ex["machine"]!!.jsonObject.str("id"))
        assertEquals("ONLY", ex["machine"]!!.jsonObject.str("source"))
        assertEquals(1, ex["machineOptions"]!!.jsonArray.size)
        assertEquals(2.5, ex["machineOptions"]!!.jsonArray[0].jsonObject["weightSteps"]!!.jsonObject["step"]!!.jsonPrimitive.double) // REST 옵션은 단계 포함
        val w = ex["sets"]!!.jsonArray.map { it.jsonObject }.first { it["isWarmup"]!!.jsonPrimitive.boolean.not() }
        assertEquals(55.0, w["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals(loc, ctx.settings().str("currentLocationId"))
        // MCP get_plan 도 locationId
        val mp = squat(ctx.call("get_plan", """{"instanceId":"$iid","count":1,"locationId":"$other"}""").sc())
        assertEquals(oms.getValue("플레이트"), mp["machine"]!!.jsonObject.str("id"))
        // 모르는 장소 400
        assertEquals(
            HttpStatusCode.BadRequest,
            ctx.c.get("/v1/program-instances/$iid/plan?locationId=${UUID.randomUUID()}") { auth(ctx.uid) }.status,
        )
        // 연결 기구가 없는 종목에는 machine 이 없다
        val bench = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc().arr("plan")[0].arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content != squatEx }
        assertNull(bench["machine"]); assertNull(bench["machineOptions"])
        // nextSession(start 응답)에도 기구 이름
        val ns = started.sc()["nextSession"]!!.jsonObject.arr("exercises").first { it.str("name") == "스쿼트" }
        assertEquals("핀 A", ns["machine"]!!.jsonObject.str("name"))
    }

    @Test
    fun list_exercise_machines_shows_machines_last_used_last_result_and_other_gyms() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("핀 A", steps5, listOf(squatEx)), Triple("핀 B", null, listOf(squatEx))))
        val (_, oms) = ctx.gym("다른 곳", false, listOf(Triple("플레이트", null, listOf(squatEx))))
        assertEquals(HttpStatusCode.OK, ctx.putSession(UUID.randomUUID().toString(), "2026-11-20T01:00:00Z", loc, squatEx, ms.getValue("핀 B")))
        // 세트가 있는 세션을 log_session 으로
        val lg = ctx.call(
            "log_session",
            """{"session":{"startedAt":"2026-11-21T10:00:00+09:00","exercises":[{"exercise":{"name":"스쿼트"},"machine":{"name":"핀 B"},"sets":[{"weightKg":60,"reps":8},{"weightKg":70,"reps":5}]}]}}""",
        )
        assertEquals("SAVED", lg.status(), lg.toString())
        val r = ctx.call("list_exercise_machines", """{"exerciseName":"스쿼트"}""")
        assertFalse(r.isError(), r.toString())
        val sc = r.sc()
        assertEquals(squatEx, sc["exercise"]!!.jsonObject.str("id"))
        assertEquals(loc, sc["location"]!!.jsonObject.str("id"))
        val m = sc.arr("machines")
        assertEquals(listOf("핀 A", "핀 B"), m.map { it.str("name") })
        assertEquals(listOf(5.0, 10.0, 15.0), m[0]["preview"]!!.jsonArray.take(3).map { it.jsonPrimitive.double })
        assertNull(m[1]["preview"])
        assertEquals(listOf(false, true), m.map { it["isLastUsed"]!!.jsonPrimitive.boolean })
        assertNull(m[0]["last"])
        assertEquals(70.0, m[1]["last"]!!.jsonObject["weightKg"]!!.jsonPrimitive.double)
        assertEquals(5, m[1]["last"]!!.jsonObject["reps"]!!.jsonPrimitive.content.toInt())
        assertEquals("2026-11-21", m[1]["last"]!!.jsonObject.str("date"))
        val o = sc.arr("otherLocations")
        assertEquals(1, o.size)
        assertEquals("다른 곳", o[0].str("locationName"))
        assertEquals(oms.getValue("플레이트"), o[0].arr("machines")[0].str("id"))
        // locationId 지정 → 그 장소 기준(현재 장소는 otherLocations 로)
        val other = ctx.call("list_exercise_machines", """{"exerciseId":"$squatEx","locationId":"${o[0].str("locationId")}"}""").sc()
        assertEquals(listOf("플레이트"), other.arr("machines").map { it.str("name") })
        assertEquals(listOf("짐박스"), other.arr("otherLocations").map { it.str("locationName") })
        // 입력 검증
        assertTrue(ctx.call("list_exercise_machines", "{}").isError())
        assertTrue(ctx.call("list_exercise_machines", """{"exerciseId":"$squatEx","exerciseName":"스쿼트"}""").isError())
        assertTrue(ctx.call("list_exercise_machines", """{"exerciseName":"없는 종목 xyz"}""").isError())
    }

    @Test
    fun log_session_machine_by_name_unknown_machine_create_machine_and_locations() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym(
            "짐박스", true,
            listOf(Triple("MAG 랫풀", null, listOf(squatEx)), Triple("해머 스트렝스 랫풀", null, listOf(squatEx)), Triple("해머 로우", null, listOf(squatEx))),
        )
        fun sess(day: Int, machine: String?, location: String? = null) =
            """{"session":{"startedAt":"2026-11-${day}T10:00:00+09:00"${location?.let { ""","location":$it""" } ?: ""},"exercises":[{"exercise":{"name":"스쿼트"}${machine?.let { ""","machine":$it""" } ?: ""},"sets":[{"weightKg":60,"reps":8}]}]}}"""

        // 정확 일치(대소문자·공백 무시) → NAME
        var r = ctx.call("log_session", sess(10, """{"name":"mag랫풀"}"""))
        assertEquals("SAVED", r.status(), r.toString())
        var res = r.sc().arr("resolved")[0]
        assertEquals("스쿼트", res["exercise"]!!.jsonObject.str("name"))
        assertEquals(ms.getValue("MAG 랫풀"), res["machine"]!!.jsonObject.str("id"))
        assertEquals("짐박스", res["machine"]!!.jsonObject.str("locationName"))
        assertEquals("NAME", res.str("matchedBy"))
        // 마지막 기구 기억(import 경로)
        assertEquals(ms.getValue("MAG 랫풀"), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))
        // 세션 장소는 기구가 있어서 현재 장소로 저장됨
        val saved = transaction {
            com.fitlog.core.WorkoutSessions.selectAll().where { com.fitlog.core.WorkoutSessions.userId eq ctx.uid }.single()[com.fitlog.core.WorkoutSessions.locationId]
        }
        assertEquals(loc, saved.toString())

        // 부분 일치 하나 → 허용
        r = ctx.call("log_session", sess(11, """{"name":"스트렝스"}"""))
        assertEquals("SAVED", r.status(), r.toString())
        assertEquals(ms.getValue("해머 스트렝스 랫풀"), r.sc().arr("resolved")[0]["machine"]!!.jsonObject.str("id"))

        // '해머' 는 두 기구에 부분 일치 → UNKNOWN_MACHINE, 후보 2
        r = ctx.call("log_session", sess(12, """{"name":"해머"}"""))
        assertEquals("NEEDS_RESOLUTION", r.status())
        val c = r.conflict("UNKNOWN_MACHINE")
        assertEquals(2, c["candidates"]!!.jsonArray.size)
        assertEquals(setOf("해머 스트렝스 랫풀", "해머 로우"), c["candidates"]!!.jsonArray.map { it.jsonObject.str("name") }.toSet())
        assertEquals(listOf("MAP_TO", "CREATE_MACHINE", "NO_MACHINE"), c["allowed"]!!.jsonArray.map { it.jsonPrimitive.content })
        val cid = c.str("conflictId")
        // MAP_TO
        r = ctx.call("log_session", sess(12, """{"name":"해머"}""").dropLast(1) + ""","resolutions":{"$cid":{"action":"MAP_TO","machineId":"${ms.getValue("해머 로우")}"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        res = r.sc().arr("resolved")[0]
        assertEquals(ms.getValue("해머 로우"), res["machine"]!!.jsonObject.str("id"))
        assertEquals("ID", res.str("matchedBy"))
        // NO_MACHINE: 기구 없이 저장
        r = ctx.call("log_session", sess(13, """{"name":"해머"}""").dropLast(1) + ""","resolutions":{"$cid":{"action":"NO_MACHINE"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        assertNull(r.sc().arr("resolved")[0]["machine"])
        // CREATE_MACHINE: 못 찾는 이름 → 새 기구, 종목 연결, matchedBy CREATED
        r = ctx.call("log_session", sess(14, """{"name":"새 케이블 머신"}"""))
        assertEquals("NEEDS_RESOLUTION", r.status())
        val c2 = r.conflict("UNKNOWN_MACHINE")
        r = ctx.call("log_session", sess(14, """{"name":"새 케이블 머신"}""").dropLast(1) + ""","resolutions":{"${c2.str("conflictId")}":{"action":"CREATE_MACHINE"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        res = r.sc().arr("resolved")[0]
        assertEquals("CREATED", res.str("matchedBy"))
        assertEquals("새 케이블 머신", res["machine"]!!.jsonObject.str("name"))
        val newId = UUID.fromString(res["machine"]!!.jsonObject.str("id"))
        transaction {
            assertEquals("새 케이블 머신", GymMachines.selectAll().where { GymMachines.id eq newId }.single()[GymMachines.name])
            assertTrue(GymMachineExercises.selectAll().where { GymMachineExercises.machineId eq newId }.any { it[GymMachineExercises.exerciseId] == UUID.fromString(squatEx) })
        }
        assertEquals(newId.toString(), ctx.settings()["lastMachine"]!!.jsonObject[loc]!!.jsonObject.str(squatEx))
        // 기구 id 로
        r = ctx.call("log_session", sess(15, """{"id":"${ms.getValue("MAG 랫풀")}"}"""))
        assertEquals("ID", r.sc().arr("resolved")[0].str("matchedBy"))
        // 남의 기구 id / 모르는 기구 id → 오류
        assertTrue(ctx.call("log_session", sess(16, """{"id":"${UUID.randomUUID()}"}""")).isError())

        // 장소 이름: 못 찾음 → UNKNOWN_LOCATION(MAP_TO·NO_LOCATION)
        val (loc2, ms2) = ctx.gym("두번째 짐", false, listOf(Triple("다른 랫풀", null, listOf(squatEx))))
        r = ctx.call("log_session", sess(17, """{"name":"다른 랫풀"}""", """{"name":"두번째 짐"}"""))
        assertEquals("SAVED", r.status(), r.toString())
        assertEquals("두번째 짐", r.sc().arr("resolved")[0]["machine"]!!.jsonObject.str("locationName"))
        assertEquals(ms2.getValue("다른 랫풀"), ctx.settings()["lastMachine"]!!.jsonObject[loc2]!!.jsonObject.str(squatEx))
        r = ctx.call("log_session", sess(18, null, """{"name":"없는 헬스장"}"""))
        assertEquals("NEEDS_RESOLUTION", r.status())
        val lc = r.conflict("UNKNOWN_LOCATION")
        assertEquals(listOf("MAP_TO", "NO_LOCATION"), lc["allowed"]!!.jsonArray.map { it.jsonPrimitive.content })
        r = ctx.call("log_session", sess(18, null, """{"name":"없는 헬스장"}""").dropLast(1) + ""","resolutions":{"${lc.str("conflictId")}":{"action":"MAP_TO","locationId":"$loc2"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        // 기구 없는 줄은 resolved 에 종목만
        assertNull(r.sc().arr("resolved")[0]["machine"])
        // 스키마 위반: machine 에 id·name 둘 다
        assertTrue(ctx.call("log_session", sess(19, """{"id":"${ms.getValue("MAG 랫풀")}","name":"x"}""")).isError())
    }

    @Test
    fun create_exercise_guard_looks_like_machine_suggests_base_exercise_and_resolutions() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, _) = ctx.gym("짐박스", true, emptyList())
        fun create(name: String, res: String = "") =
            """{"nameKo":"$name","type":"MACHINE","primaryMuscle":"LATS"$res}"""

        var r = ctx.call("create_exercise", create("해머 랫풀다운"))
        assertEquals("NEEDS_RESOLUTION", r.status(), r.toString())
        val c = r.conflict("EXERCISE_LOOKS_LIKE_MACHINE")
        val sug = c["suggested"]!!.jsonObject
        assertEquals("랫 풀다운", sug.str("exerciseName"))
        assertEquals("해머 랫풀다운", sug.str("machineName"))
        assertNotNull(sug["exerciseId"])
        assertEquals(listOf("USE_EXISTING_WITH_MACHINE", "CREATE_ANYWAY"), c["allowed"]!!.jsonArray.map { it.jsonPrimitive.content })
        val cid = c.str("conflictId")
        assertEquals(0, transaction { Exercises.selectAll().where { (Exercises.nameKo eq "해머 랫풀다운") and (Exercises.ownerId eq ctx.uid) }.count() }.toInt())

        // USE_EXISTING_WITH_MACHINE: 종목은 만들지 않고 현재 장소에 기구를 만들어 기존 종목에 연결
        r = ctx.call("create_exercise", create("해머 랫풀다운").dropLast(1) + ""","resolutions":{"$cid":{"action":"USE_EXISTING_WITH_MACHINE"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        assertEquals(0, transaction { Exercises.selectAll().where { (Exercises.nameKo eq "해머 랫풀다운") and (Exercises.ownerId eq ctx.uid) }.count() }.toInt())
        val list = ctx.call("list_locations").sc().arr("locations").first { it.str("id") == loc }.arr("machines")
        assertEquals(listOf("해머 랫풀다운"), list.map { it.str("name") })
        assertEquals(listOf(sug.str("exerciseId")), list[0]["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content })

        // CREATE_ANYWAY: 종목 생성
        r = ctx.call("create_exercise", create("해머 랫풀다운").dropLast(1) + ""","resolutions":{"$cid":{"action":"CREATE_ANYWAY"}}}""")
        assertEquals("SAVED", r.status(), r.toString())
        assertEquals(1, transaction { Exercises.selectAll().where { (Exercises.nameKo eq "해머 랫풀다운") and (Exercises.ownerId eq ctx.uid) }.count() }.toInt())

        // 가드 대상이 아닌 것: 기본 종목과 이름이 같은 것(스미스 머신 스쿼트), 아무 종목 이름도 품지 않은 것
        r = ctx.call("create_exercise", create("스미스 머신 스쿼트"))
        assertEquals("SAVED", r.status(), r.toString())
        r = ctx.call("create_exercise", create("내 특이한 운동"))
        assertEquals("SAVED", r.status(), r.toString())

        // log_session 의 새 종목 CREATE 경로도 같은 가드
        r = ctx.call("log_session", """{"session":{"startedAt":"2026-11-10T10:00:00+09:00","exercises":[{"exercise":{"name":"사이벡스 랫풀다운"},"sets":[{"weightKg":50,"reps":10}]}]}}""")
        assertEquals("NEEDS_RESOLUTION", r.status(), r.toString())
        val unk = r.conflict("UNKNOWN_EXERCISE")
        val createRes = """"${unk.str("conflictId")}":{"action":"CREATE","exercise":{"type":"MACHINE","primaryMuscle":"LATS"}}"""
        r = ctx.call("log_session", """{"session":{"startedAt":"2026-11-10T10:00:00+09:00","exercises":[{"exercise":{"name":"사이벡스 랫풀다운"},"sets":[{"weightKg":50,"reps":10}]}]},"resolutions":{$createRes}}""")
        assertEquals("NEEDS_RESOLUTION", r.status(), r.toString())
        val g = r.conflict("EXERCISE_LOOKS_LIKE_MACHINE")
        assertEquals("랫 풀다운", g["suggested"]!!.jsonObject.str("exerciseName"))
        // USE_EXISTING_WITH_MACHINE → 기존 종목 + 그 이름의 기구로 기록
        r = ctx.call(
            "log_session",
            """{"session":{"startedAt":"2026-11-10T10:00:00+09:00","exercises":[{"exercise":{"name":"사이벡스 랫풀다운"},"sets":[{"weightKg":50,"reps":10}]}]},"resolutions":{$createRes,"${g.str("conflictId")}":{"action":"USE_EXISTING_WITH_MACHINE"}}}""",
        )
        assertEquals("SAVED", r.status(), r.toString())
        val res = r.sc().arr("resolved")[0]
        assertEquals("랫 풀다운", res["exercise"]!!.jsonObject.str("name"))
        assertEquals("사이벡스 랫풀다운", res["machine"]!!.jsonObject.str("name"))
        assertEquals("CREATED", res.str("matchedBy"))

        // REST(앱) 종목 생성은 가드 대상이 아니다
        val rest = ctx.c.post("/v1/exercises") {
            auth(ctx.uid); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","nameKo":"해머 랫풀다운 2","type":"MACHINE","primaryMuscle":"LATS"}""")
        }
        assertEquals(HttpStatusCode.Created, rest.status, rest.bodyAsText())
    }
}
