package com.fitlog.mcp

import com.fitlog.core.ExerciseAliases
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.engine.StepMode
import com.fitlog.location.effectiveWeightSteps
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.json
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.mcpPost
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.insertExercise
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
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
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-registration-fixes.md: 덤벨 상태·범위, 원판 장 수, 기구 칸, 연결 후보, 점검 목록 */
class GymRegistrationFixesTest {
    private val seatedRow = "019b76da-4000-7000-8000-000000000033" // 시티드 로우 머신(기본 제공)

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        val uid: UUID get() = conn.userId
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.loc() = sc()["location"]!!.jsonObject
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.items(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.review(code: String) = items("reviewItems").filter { it.str("code") == code }
    private fun JsonObject.machine(name: String) = items("machines").first { it.str("name") == name }
    private suspend fun HttpResponse.obj(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject

    // ---- 2절: 덤벨 PARTIAL/UNKNOWN 은 목록 범위 안에서만 목록을 쓴다

    @Test
    fun partial_dumbbell_list_floors_only_inside_range() = a2Test {
        val ctx = plainClient().ctx()
        val uid = ctx.uid
        val db = insertExercise(uid, "DUMBBELL").toString()
        val gym = ctx.call("save_location", """{"name":"집","dumbbells":[10,12,14],"makeCurrent":true}""")
        assertFalse(gym.isError(), gym.toString())
        assertEquals("PARTIAL", gym.loc().str("dumbbellsStatus")) // MCP 로 넣은 목록 기본값

        transaction {
            val (steps, src) = effectiveWeightSteps(uid, emptyMap(), setOf(db))
            val p = steps.getValue(db)
            assertEquals(StepMode.LIST, p.mode)
            // 범위 안: 목록으로 내림
            assertEquals(12.0, p.floorValidKg(13.0))
            assertEquals(14.0, p.floorValidKg(14.0))
            assertTrue(p.usesList(13.0))
            // 범위 밖(목록 최대보다 무거움·최소보다 가벼움): 목록을 쓰지 않고 기본 반올림
            assertEquals(20.0, p.floorValidKg(20.0))
            assertFalse(p.usesList(20.0))
            assertEquals(22.5, p.floorValidKg(22.4))
            assertEquals(5.0, p.floorValidKg(5.1))
            assertFalse(p.usesList(5.0))
            assertEquals("LOCATION_DUMBBELLS", src.getValue(db).kind)
            // 칸 이동도 범위를 넘으면 기본 단계
            assertEquals(16.5, p.stepKg(14.0, 1, up = true))
            assertEquals(14.0, p.stepKg(12.0, 1, up = true))
            assertEquals(7.5, p.stepKg(10.0, 1, up = false))
        }
    }

    @Test
    fun plan_prescription_uses_list_inside_range_and_default_rounding_outside() = a2Test {
        val ctx = plainClient().ctx()
        val gym = ctx.call("save_location", """{"name":"집","dumbbells":[10,12,14],"makeCurrent":true}""")
        assertFalse(gym.isError(), gym.toString())
        val res = ctx.call(
            "start_program",
            """{"program":{"templateKey":"dumbbell-home-3day"},"startDate":"2026-11-02","tz":"Asia/Seoul","working":{"goblet":20,"db_press":13,"db_row":16,"db_rdl":9,"split":12,"db_ohp":8}}""",
        )
        assertFalse(res.isError(), res.toString())
        val iid = res.sc()["instanceId"]!!.jsonPrimitive.content
        val exercises = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray.map { it.jsonObject }
        fun set(i: Int) = exercises[i]["sets"]!!.jsonArray.map { it.jsonObject }.first { !it["isWarmup"]!!.jsonPrimitive.boolean }
        // goblet 20: 목록(10~14) 밖 → 기본 반올림 20, 덤벨 단계 출처 없음
        assertEquals(20.0, set(0)["targetWeightKg"]!!.jsonPrimitive.double)
        assertNull(set(0)["stepSource"])
        assertNull(set(0)["rawWeightKg"])
        // db_press 13: 범위 안 → 12 로 내림, 출처 덤벨
        assertEquals(12.0, set(1)["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals("LOCATION_DUMBBELLS", set(1)["stepSource"]!!.jsonPrimitive.content)
        // db_row 16: 범위 밖(목록 최대 14 초과) → 목록을 쓰지 않는 기본 반올림(사용자 최소 원판 2.5 단위) 15
        assertEquals(15.0, set(2)["targetWeightKg"]!!.jsonPrimitive.double)
        assertNull(set(2)["stepSource"])
        // COMPLETE 로 올리면 지금처럼 목록 최대 14 로 내림
        val id = gym.loc().str("id")
        assertFalse(ctx.call("save_location", """{"id":"$id","dumbbellsStatus":"COMPLETE"}""").isError())
        val again = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray.map { it.jsonObject }
        val g = again[0]["sets"]!!.jsonArray.map { it.jsonObject }.first { !it["isWarmup"]!!.jsonPrimitive.boolean }
        assertEquals(14.0, g["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals("LOCATION_DUMBBELLS", g["stepSource"]!!.jsonPrimitive.content)
    }

    @Test
    fun unknown_status_behaves_like_partial_and_complete_keeps_old_behavior() = a2Test {
        val ctx = plainClient().ctx()
        val uid = ctx.uid
        val db = insertExercise(uid, "DUMBBELL").toString()
        val id = ctx.call("save_location", """{"name":"집","dumbbells":[10,12,14],"makeCurrent":true,"dumbbellsStatus":"UNKNOWN"}""").loc().str("id")
        transaction {
            val p = effectiveWeightSteps(uid, emptyMap(), setOf(db)).first.getValue(db)
            assertEquals(20.0, p.floorValidKg(20.0))
            assertEquals(12.0, p.floorValidKg(13.0))
        }
        val done = ctx.call("save_location", """{"id":"$id","dumbbellsStatus":"COMPLETE"}""")
        assertEquals("COMPLETE", done.loc().str("dumbbellsStatus"))
        transaction {
            val p = effectiveWeightSteps(uid, emptyMap(), setOf(db)).first.getValue(db)
            assertEquals(14.0, p.floorValidKg(20.0)) // 지금과 같음: 목록 최대로 내림
            assertTrue(p.usesList(20.0))
            assertEquals(10.0, p.floorValidKg(5.0))
        }
    }

    @Test
    fun rest_dumbbells_default_complete_and_old_clients_keep_status() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val created = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"앱 장소","dumbbells":[10,12,14]}""") }.obj()
        assertEquals("COMPLETE", created.str("dumbbellsStatus"))
        assertEquals("UNKNOWN", created.str("platesStatus"))
        val id = created.str("id")
        // 같은 목록으로 다시 PUT 해도 상태 유지, MCP 가 목록을 바꾸면 PARTIAL
        val same = c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody("""{"name":"앱 장소","dumbbells":[10,12,14]}""") }.obj()
        assertEquals("COMPLETE", same.str("dumbbellsStatus"))
        val mcp = ctx.call("save_location", """{"id":"$id","dumbbells":[10,12,14,16]}""")
        assertEquals("PARTIAL", mcp.loc().str("dumbbellsStatus"))
        // 안 건드리는 MCP 호출은 상태를 바꾸지 않는다
        assertEquals("PARTIAL", ctx.call("save_location", """{"id":"$id","name":"앱 장소 2"}""").loc().str("dumbbellsStatus"))
        // 잘못된 상태 400
        assertEquals(HttpStatusCode.BadRequest, c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody("""{"name":"x","dumbbellsStatus":"MOST"}""") }.status)
    }

    // ---- 3-1: 덤벨 범위

    @Test
    fun dumbbell_range_expands_to_list_and_is_complete() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val r = ctx.call("save_location", """{"name":"범위","dumbbellRange":{"fromKg":2,"toKg":40,"stepKg":2,"extra":[45]}}""")
        assertFalse(r.isError(), r.toString())
        val dumbbells = r.loc()["dumbbells"]!!.jsonArray.map { it.jsonPrimitive.double }
        assertEquals(21, dumbbells.size)
        assertEquals(2.0, dumbbells.first()); assertEquals(40.0, dumbbells[19]); assertEquals(45.0, dumbbells.last())
        assertEquals("COMPLETE", r.loc().str("dumbbellsStatus"))
        val id = r.loc().str("id")
        // 통째 교체 + 상태 직접 지정
        val r2 = ctx.call("save_location", """{"id":"$id","dumbbellRange":{"fromKg":5,"toKg":10,"stepKg":2.5},"dumbbellsStatus":"PARTIAL"}""")
        assertEquals(listOf(5.0, 7.5, 10.0), r2.loc()["dumbbells"]!!.jsonArray.map { it.jsonPrimitive.double })
        assertEquals("PARTIAL", r2.loc().str("dumbbellsStatus"))
        // dumbbells 와 같이 오면 오류, 개수·간격 한도
        assertTrue(ctx.call("save_location", """{"id":"$id","dumbbells":[10],"dumbbellRange":{"fromKg":2,"toKg":4,"stepKg":2}}""").isError())
        assertTrue(ctx.call("save_location", """{"id":"$id","dumbbellRange":{"fromKg":1,"toKg":100,"stepKg":1}}""").isError())
        assertTrue(ctx.call("save_location", """{"id":"$id","dumbbellRange":{"fromKg":1,"toKg":10,"stepKg":0.25}}""").isError())
        assertTrue(ctx.call("save_location", """{"id":"$id","dumbbellRange":{"fromKg":10,"toKg":5,"stepKg":1}}""").isError())
        // REST
        val rest = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"REST 범위","dumbbellRange":{"fromKg":2,"toKg":40,"stepKg":2,"extra":[45]}}""") }
        assertEquals(HttpStatusCode.Created, rest.status, rest.bodyAsText())
        val ro = rest.obj()
        assertEquals(21, ro["dumbbells"]!!.jsonArray.size)
        assertEquals("COMPLETE", ro.str("dumbbellsStatus"))
        val both = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"둘 다","dumbbells":[10],"dumbbellRange":{"fromKg":2,"toKg":4,"stepKg":2}}""") }
        assertEquals(HttpStatusCode.BadRequest, both.status)
    }

    // ---- 3-2: 원판 장 수 선택

    @Test
    fun plates_pairs_optional_and_platesAssumed_when_empty() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val empty = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"빈 원판","equipment":["BARBELL"]}""") }.obj()
        assertEquals("STANDARD", empty.str("platesAssumed"))
        val rest = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"원판","plates":[{"kg":20},{"kg":10,"pairs":2}]}""") }
        assertEquals(HttpStatusCode.Created, rest.status, rest.bodyAsText())
        val ro = rest.obj()
        assertNull(ro["platesAssumed"])
        assertEquals("COMPLETE", ro.str("platesStatus"))
        val plates = ro.items("plates")
        assertEquals(20.0, plates[0]["kg"]!!.jsonPrimitive.double)
        assertNull(plates[0]["pairs"]) // 장 수 모름 = 충분히 있음
        assertEquals(2, plates[1]["pairs"]!!.jsonPrimitive.content.toInt())
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"나쁜 원판","plates":[{"kg":20,"pairs":99}]}""") }.status)
        // MCP: pairs 생략 가능, 상태 기본 PARTIAL
        val m = ctx.call("save_location", """{"name":"AI 원판","plates":[{"kg":25},{"kg":5,"pairs":1}]}""")
        assertFalse(m.isError(), m.toString())
        assertEquals("PARTIAL", m.loc().str("platesStatus"))
        assertNull(m.loc().items("plates")[0]["pairs"])
        assertNull(m.loc()["platesAssumed"])
    }

    // ---- 3-3: 기구 칸 + 출처·확인

    @Test
    fun machine_fields_roundtrip_and_source_verified_by_channel_with_verify_endpoint() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val ex = insertExercise(uid, "MACHINE").toString()
        val r = ctx.call(
            "save_location",
            """{"name":"짐","machines":[{"name":"MTS 로우","kind":"PLATE_LOADED","brand":"Hammer Strength","model":"MTS Iso-Lateral Row","isoLateral":true,"exerciseIds":["$ex"]},{"name":"케이블"}]}""",
        )
        assertFalse(r.isError(), r.toString())
        val id = r.loc().str("id")
        val m = r.loc().machine("MTS 로우")
        assertEquals("Hammer Strength", m.str("brand"))
        assertEquals("MTS Iso-Lateral Row", m.str("model"))
        assertTrue(m["isoLateral"]!!.jsonPrimitive.boolean)
        assertEquals("AI", m.str("source"))
        assertFalse(m["verified"]!!.jsonPrimitive.boolean)
        assertEquals(2, r.loc().review("MACHINES_UNVERIFIED").single()["count"]!!.jsonPrimitive.content.toInt())
        // 같은 기구를 그대로 다시 보내면 변하지 않고, brand null 은 지움
        val cleared = ctx.call("save_location", """{"id":"$id","machines":[{"name":"MTS 로우","brand":null,"model":null,"isoLateral":false}]}""")
        val m2 = cleared.loc().machine("MTS 로우")
        assertNull(m2["brand"]); assertNull(m2["model"])
        assertFalse(m2["isoLateral"]!!.jsonPrimitive.boolean)

        // REST GET: 같은 필드, 점검 목록 포함
        val get = c.get("/v1/locations") { auth(uid) }.bodyAsText().let { Json.parseToJsonElement(it).jsonArray[0].jsonObject }
        assertEquals("AI", get.machine("케이블").str("source"))
        assertEquals(1, get.review("MACHINES_UNVERIFIED").size)

        // verify: 일부 → 나머지는 그대로
        val cable = get.machine("케이블").str("id")
        val v1 = c.post("/v1/locations/$id/machines/verify") { auth(uid); jsonBody(); setBody("""{"machineIds":["$cable"]}""") }
        assertEquals(HttpStatusCode.OK, v1.status, v1.bodyAsText())
        val o1 = v1.obj()
        assertTrue(o1.machine("케이블")["verified"]!!.jsonPrimitive.boolean)
        assertFalse(o1.machine("MTS 로우")["verified"]!!.jsonPrimitive.boolean)
        assertEquals(1, o1.review("MACHINES_UNVERIFIED").single()["count"]!!.jsonPrimitive.content.toInt())
        // verify all
        val v2 = c.post("/v1/locations/$id/machines/verify") { auth(uid); jsonBody(); setBody("""{"all":true}""") }.obj()
        assertTrue(v2.items("machines").all { it["verified"]!!.jsonPrimitive.boolean })
        assertTrue(v2.review("MACHINES_UNVERIFIED").isEmpty())
        assertEquals("AI", v2.machine("케이블").str("source")) // 출처는 그대로
        // 잘못된 본문 / 남의 기구
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/locations/$id/machines/verify") { auth(uid); jsonBody(); setBody("""{}""") }.status)
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/locations/$id/machines/verify") { auth(uid); jsonBody(); setBody("""{"all":true,"machineIds":[]}""") }.status)
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/locations/$id/machines/verify") { auth(uid); jsonBody(); setBody("""{"machineIds":["${UUID.randomUUID()}"]}""") }.status)

        // AI 가 다시 고치면 미확인으로 돌아간다
        val again = ctx.call("save_location", """{"id":"$id","machines":[{"name":"케이블","note":"바뀜"}]}""")
        assertFalse(again.loc().machine("케이블")["verified"]!!.jsonPrimitive.boolean)
        assertEquals(1, again.loc().review("MACHINES_UNVERIFIED").single()["count"]!!.jsonPrimitive.content.toInt())

        // 앱(REST)이 만든 기구는 USER + 확인됨, 기구 단위 PATCH 도 USER + 확인됨
        val made = c.post("/v1/locations/$id/machines") { auth(uid); jsonBody(); setBody("""{"name":"앱 기구","brand":"Life Fitness","isoLateral":true}""") }
        assertEquals(HttpStatusCode.Created, made.status, made.bodyAsText())
        val mo = made.obj()
        assertEquals("USER", mo.str("source"))
        assertTrue(mo["verified"]!!.jsonPrimitive.boolean)
        assertEquals("Life Fitness", mo.str("brand"))
        assertTrue(mo["isoLateral"]!!.jsonPrimitive.boolean)
        val patchRes = c.patch("/v1/locations/$id/machines/${get.machine("케이블").str("id")}") { auth(uid); jsonBody(); setBody("""{"model":"X1"}""") }
        assertEquals(HttpStatusCode.OK, patchRes.status, patchRes.bodyAsText())
        val patched = patchRes.obj()
        assertEquals("USER", patched.str("source"))
        assertTrue(patched["verified"]!!.jsonPrimitive.boolean)
        assertEquals("X1", patched.str("model"))
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/locations/$id/machines") { auth(uid); jsonBody(); setBody("""{"name":"긴 이름","brand":"${"a".repeat(41)}"}""") }.status)
    }

    // ---- 4·5절: 연결 후보, 점검 목록

    @Test
    fun unlinked_machine_gets_suggestions_from_keywords_names_and_aliases() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val r = ctx.call("save_location", """{"name":"짐","machines":[{"name":"TORQUE LINE Low Row"},{"name":"레그 프레스"},{"name":"Rare Thing 9000"}]}""")
        assertFalse(r.isError(), r.toString())
        val unlinked = r.loc().review("MACHINE_UNLINKED")
        assertEquals(3, unlinked.size)
        val byMachine = r.loc().items("machines").associate { it.str("id") to it.str("name") }
        fun sug(name: String) = unlinked.first { byMachine[it.str("machineId")] == name }["suggestions"]?.jsonArray?.map { it.jsonObject }.orEmpty()
        val low = sug("TORQUE LINE Low Row")
        assertTrue(low.isNotEmpty() && low.size <= 3)
        assertEquals(seatedRow, low.first().str("exerciseId")) // 시티드 로우
        assertTrue(low.first().str("name").contains("시티드 로우"))
        assertTrue(sug("레그 프레스").any { it.str("name") == "레그 프레스" }) // 이름 포함 일치
        assertTrue(sug("Rare Thing 9000").isEmpty())
        // MCP 응답의 unlinked
        val un = r.sc().items("unlinked")
        assertEquals(3, un.size)
        val u1 = un.first { it.str("name") == "TORQUE LINE Low Row" }
        assertEquals(seatedRow, u1["suggestions"]!!.jsonArray[0].jsonObject.str("exerciseId"))
        assertTrue(un.first { it.str("name") == "Rare Thing 9000" }["suggestions"]!!.jsonArray.isEmpty())

        // 별칭(exercise_alias): 합친 종목의 옛 이름이 기구 이름에 들어 있으면 후보
        val own = insertExercise(uid, "MACHINE")
        transaction {
            ExerciseAliases.insert {
                it[exerciseId] = own
                it[userId] = uid
                it[name] = "플레이트 로디드 체스트"
            }
        }
        val a = ctx.call("save_location", """{"id":"${r.loc().str("id")}","machines":[{"name":"플레이트로디드체스트 2호"}]}""")
        val aliasHit = a.loc().review("MACHINE_UNLINKED").first { it["machineId"]!!.jsonPrimitive.content == a.loc().machine("플레이트로디드체스트 2호").str("id") }
        assertEquals(own.toString(), aliasHit["suggestions"]!!.jsonArray[0].jsonObject.str("exerciseId"))

        // 연결하면 사라지고, REST 에서도 같은 항목이 보인다
        val linked = ctx.call("save_location", """{"id":"${r.loc().str("id")}","machines":[{"name":"TORQUE LINE Low Row","addExerciseIds":["$seatedRow"]}]}""")
        assertTrue(linked.sc().items("unlinked").none { it.str("name") == "TORQUE LINE Low Row" })
        val rest = c.get("/v1/locations") { auth(uid) }.bodyAsText().let { Json.parseToJsonElement(it).jsonArray[0].jsonObject }
        assertEquals(setOf("레그 프레스", "Rare Thing 9000", "플레이트로디드체스트 2호"), rest.review("MACHINE_UNLINKED").map { u -> rest.items("machines").first { it.str("id") == u.str("machineId") }.str("name") }.toSet())
    }

    @Test
    fun review_items_cover_dumbbells_plates_and_iso_lateral() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.uid
        val perHand = insertExercise(uid, "MACHINE").toString()
        transaction { Exercises.update({ Exercises.id eq UUID.fromString(perHand) }) { it[weightMeaning] = "PER_HAND" } }
        val plain = insertExercise(uid, "MACHINE").toString()

        // 덤벨 있다고 했지만 목록 없음 + 원판 없음 + 바벨
        val a = ctx.call("save_location", """{"name":"빈","equipment":["DUMBBELL","BARBELL"]}""")
        assertEquals(1, a.loc().review("DUMBBELLS_EMPTY").size)
        assertEquals(1, a.loc().review("PLATES_ASSUMED").size)
        assertEquals("STANDARD", a.loc().str("platesAssumed"))
        assertTrue(a.loc().review("DUMBBELLS_PARTIAL").isEmpty())
        // 장비도 기구도 없으면 원판 안내 항목은 없다
        val bare = ctx.call("save_location", """{"name":"맨몸"}""")
        assertTrue(bare.loc().review("PLATES_ASSUMED").isEmpty())
        assertTrue(bare.loc().review("DUMBBELLS_EMPTY").isEmpty())
        // 한쪽 원판(PER_SIDE) 기구가 있으면 원판 안내
        val side = ctx.call("save_location", """{"name":"기구만","machines":[{"name":"해머","loadBasis":"PER_SIDE","exerciseIds":["$plain"]}]}""")
        assertEquals(1, side.loc().review("PLATES_ASSUMED").size)

        // 덤벨 PARTIAL: 메시지에 범위
        val id = a.loc().str("id")
        val p = ctx.call("save_location", """{"id":"$id","dumbbells":[10,12.5,14],"plates":[{"kg":20}]}""")
        val partial = p.loc().review("DUMBBELLS_PARTIAL").single()
        assertTrue(partial.str("message").contains("10") && partial.str("message").contains("14"))
        assertTrue(p.loc().review("DUMBBELLS_EMPTY").isEmpty())
        assertTrue(p.loc().review("PLATES_ASSUMED").isEmpty())
        assertNull(p.loc()["platesAssumed"])
        // 상태를 COMPLETE 로 올리면 사라진다
        assertTrue(ctx.call("save_location", """{"id":"$id","dumbbellsStatus":"COMPLETE"}""").loc().review("DUMBBELLS_PARTIAL").isEmpty())

        // 좌우 독립인데 PER_HAND 종목이 없으면 정보성 항목, 있으면 없음
        val iso = ctx.call("save_location", """{"id":"$id","machines":[{"name":"MTS","isoLateral":true,"exerciseIds":["$plain"]},{"name":"MTS2","isoLateral":true,"exerciseIds":["$perHand"]}]}""")
        val isoItems = iso.loc().review("ISO_LATERAL_NO_SINGLE")
        assertEquals(1, isoItems.size)
        assertEquals(iso.loc().machine("MTS").str("id"), isoItems[0].str("machineId"))

        // list_locations 에도 같은 항목
        val listed = ctx.call("list_locations").sc().items("locations").first { it.str("id") == id }
        assertEquals(1, listed.review("ISO_LATERAL_NO_SINGLE").size)
        assertEquals("COMPLETE", listed.str("dumbbellsStatus"))
    }

    @Test
    fun tool_count_stays_46_and_save_location_schema_has_new_fields() = a2Test {
        val ctx = plainClient().ctx()
        val tools = ctx.c.mcpPost(ctx.conn.access, ctx.sid, """{"jsonrpc":"2.0","id":3,"method":"tools/list"}""").json()
            .result()["tools"]!!.jsonArray.map { it.jsonObject }
        assertEquals(46, tools.size)
        val props = tools.first { it.str("name") == "save_location" }["inputSchema"]!!.jsonObject["properties"]!!.jsonObject
        assertNotNull(props["dumbbellRange"]); assertNotNull(props["dumbbellsStatus"]); assertNotNull(props["platesStatus"])
        val machineProps = props["machines"]!!.jsonObject["items"]!!.jsonObject["properties"]!!.jsonObject
        assertNotNull(machineProps["brand"]); assertNotNull(machineProps["model"]); assertNotNull(machineProps["isoLateral"])
    }
}
