package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.engine.ProgramDefinition
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.json
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.mcpPost
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.instance.insertProgram
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/location-uses-bundle2-3.md: 규칙 A(atLocation·machineNames), 장소 복제, save_location 다듬기 */
class LocationUsesBundle23Test {
    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.items(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.strs(k: String) = this[k]!!.jsonArray.map { it.jsonPrimitive.content }
    private fun JsonObject.text() = this["content"]!!.jsonArray[0].jsonObject.str("text")
    private suspend fun HttpResponse.obj(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject
    private suspend fun HttpResponse.list(): List<JsonObject> = Json.parseToJsonElement(bodyAsText()).jsonArray.map { it.jsonObject }

    private suspend fun Ctx.exercise(name: String, muscle: String, type: String, equipment: List<String>): String {
        val id = Ids.newId().toString()
        val r = c.post("/v1/exercises") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","nameKo":"$name","type":"$type","primaryMuscle":"$muscle","equipment":[${equipment.joinToString(",") { "\"$it\"" }}]}""")
        }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return id
    }

    private suspend fun Ctx.location(body: String): JsonObject {
        val r = c.post("/v1/locations") { auth(uid); jsonBody(); setBody(body) }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return r.obj()
    }

    private suspend fun Ctx.setCurrent(id: String) {
        assertEquals(HttpStatusCode.OK, c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"currentLocationId":"$id"}""") }.status)
    }

    private val chestEq = """["BARBELL","BENCH","RACK","DUMBBELL"]"""

    // ------------------------------------------------------------ 보조운동 추천

    @Test
    fun accessory_recommendations_mark_machine_and_equipment_and_rank_machine_first_on_ties() = a2Test {
        val x = plainClient().ctx()
        val ex = x.exercise("힣머신프레스", "CHEST", "MACHINE", listOf("MACHINE"))
        val loc = x.location(
            """{"name":"짐A","equipment":$chestEq,"machines":[{"id":"${Ids.newId()}","name":"체스트 프레스","kind":"PIN","exerciseIds":["$ex"]}]}""",
        ).str("id")

        val items = x.c.get("/v1/recommendations/accessories?limit=20&locationId=$loc") { auth(x.uid) }.obj().items("items")
        val chest = items.filter { it.str("muscle") == "CHEST" }
        // 장소 equipment 에 MACHINE 이 없어도 기구가 연결된 종목은 가능(MACHINE)이고, 점수가 같으면 가장 먼저
        assertEquals(ex, chest.first().str("exerciseId"))
        assertEquals("MACHINE", chest.first().str("atLocation"))
        assertEquals(listOf("체스트 프레스"), chest.first().strs("machineNames"))
        // 나머지는 장비로 가능(EQUIPMENT)이고 machineNames 는 없다
        assertTrue(chest.drop(1).all { it.str("atLocation") == "EQUIPMENT" && it["machineNames"] == null })

        // 인자가 없으면 현재 장소
        x.setCurrent(loc)
        val byCurrent = x.c.get("/v1/recommendations/accessories?limit=20") { auth(x.uid) }.obj().items("items")
        assertEquals(items.map { it.str("exerciseId") }, byCurrent.map { it.str("exerciseId") })

        // MCP recommend_accessories: locationId 입력, 출력 필드, 텍스트
        val r = x.call("recommend_accessories", """{"limit":20,"locationId":"$loc"}""")
        assertFalse(r.isError(), r.toString())
        val mchest = r.sc().items("items").first { it.str("muscle") == "CHEST" }
        assertEquals("MACHINE", mchest.str("atLocation"))
        assertEquals(listOf("체스트 프레스"), mchest.strs("machineNames"))
        assertTrue("이 헬스장에 있음" in r.text(), r.text())
    }

    @Test
    fun accessory_recommendations_without_location_equipment_have_no_atLocation_and_same_order() = a2Test {
        val x = plainClient().ctx()
        val before = x.c.get("/v1/recommendations/accessories?limit=20") { auth(x.uid) }.obj().items("items")
        val open = x.location("""{"name":"열린 곳"}""").str("id")
        val after = x.c.get("/v1/recommendations/accessories?limit=20&locationId=$open") { auth(x.uid) }.obj().items("items")
        assertEquals(before.map { it.str("exerciseId") }, after.map { it.str("exerciseId") })
        assertTrue(after.all { it["atLocation"] == null && it["machineNames"] == null })
    }

    // ------------------------------------------------------------ 종목 목록·검색

    @Test
    fun exercise_list_and_search_exercises_carry_atLocation_and_machineNames() = a2Test {
        val x = plainClient().ctx()
        val ex = x.exercise("힣머신로우", "BACK", "MACHINE", listOf("MACHINE"))
        val plain = x.exercise("가나다덤벨컬", "BICEPS", "DUMBBELL", listOf("DUMBBELL"))
        val noReq = x.exercise("라마바맨몸", "ABS", "BODYWEIGHT", emptyList())
        val loc = x.location(
            """{"name":"짐B","equipment":["DUMBBELL"],"machines":[{"id":"${Ids.newId()}","name":"시티드 로우","kind":"PIN","exerciseIds":["$ex"]},{"id":"${Ids.newId()}","name":"로우 2","kind":"PIN","exerciseIds":["$ex"]}]}""",
        ).str("id")

        // locationId 를 주면 REST 는 기존처럼 거르고 atLocation 을 붙이며, MACHINE 이 먼저
        val list = x.c.get("/v1/exercises?locationId=$loc") { auth(x.uid) }.list()
        assertEquals(ex, list.first().str("id"))
        assertEquals("MACHINE", list.first().str("atLocation"))
        assertEquals(listOf("시티드 로우", "로우 2"), list.first().strs("machineNames"))
        val byId = list.associateBy { it.str("id") }
        assertEquals("EQUIPMENT", byId.getValue(plain).str("atLocation"))
        assertEquals("EQUIPMENT", byId.getValue(noReq).str("atLocation"))
        assertTrue(list.none { it.str("id") != ex && it["atLocation"] == null })
        // 내 장소가 아니면 404
        assertEquals(HttpStatusCode.NotFound, x.c.get("/v1/exercises?locationId=${UUID.randomUUID()}") { auth(x.uid) }.status)

        // MCP search_exercises: 현재 장소가 없으면 필드 없음, 있으면 붙고 거르지 않음
        val none = x.call("search_exercises", """{"query":"힣머신로우"}""").sc().items("exercises").single()
        assertNull(none["atLocation"])
        x.setCurrent(loc)
        val cur = x.call("search_exercises", """{"query":"힣머신로우"}""")
        val one = cur.sc().items("exercises").single()
        assertEquals("MACHINE", one.str("atLocation"))
        assertEquals(2, one.strs("machineNames").size)
        assertTrue("이 헬스장에 있음" in cur.text(), cur.text())
        // 장비가 안 맞는 종목도 목록에는 남고 atLocation 만 없다
        val squat = x.call("search_exercises", """{"query":"스쿼트","limit":100}""").sc().items("exercises")
        assertTrue(squat.isNotEmpty() && squat.any { it["atLocation"] == null })
        // locationId 입력이 현재 장소보다 우선
        val other = x.location("""{"name":"빈 곳"}""").str("id")
        val viaOther = x.call("search_exercises", """{"query":"힣머신로우","locationId":"$other"}""").sc().items("exercises").single()
        assertNull(viaOther["atLocation"])
        assertTrue(x.call("search_exercises", """{"locationId":"${UUID.randomUUID()}"}""").isError())
    }

    // ------------------------------------------------------------ 슬롯 후보

    @Test
    fun slot_candidates_carry_atLocation_with_machine_before_equipment() = a2Test {
        val x = plainClient().ctx()
        val machine = x.exercise("힣슬롯머신", "BACK", "MACHINE", listOf("CABLE"))
        val dumb = x.exercise("가슬롯덤벨", "BACK", "DUMBBELL", listOf("DUMBBELL"))
        val loc = x.location(
            """{"name":"짐C","equipment":["DUMBBELL"],"machines":[{"id":"${Ids.newId()}","name":"케이블 로우","kind":"CABLE","exerciseIds":["$machine"]}]}""",
        ).str("id")
        val def = AppJson.decodeFromString<ProgramDefinition>(
            """{"schemaVersion":1,"name":"슬롯","roundingKg":2.5,"barKg":0,
              "lifts":{"pull1":{"slot":{"label":"당기기","muscles":["BACK"],"type":["DUMBBELL","MACHINE"]}}},
              "progression":{"pull1":{"type":"DOUBLE","incrementKg":2.5}},
              "days":[{"key":"A","name":"A","exercises":[{"lift":"pull1","sets":[{"count":3,"reps":8,"repsMax":12,"load":{"type":"WORKING"}}]}]}]}""",
        )
        val programId = insertProgram(x.uid, def)
        val iid = Ids.newId().toString()
        val start = x.c.post("/v1/program-instances") {
            auth(x.uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$programId","startDate":"2026-11-02","tz":"Asia/Seoul"}""")
        }
        assertEquals(HttpStatusCode.Created, start.status, start.bodyAsText())
        val items = x.c.get("/v1/program-instances/$iid/slot-candidates?liftKey=pull1&locationId=$loc") { auth(x.uid) }.obj().items("items")
        assertEquals(machine, items.first().str("exerciseId"))
        assertEquals("MACHINE", items.first().str("atLocation"))
        assertEquals(listOf("케이블 로우"), items.first().strs("machineNames"))
        assertEquals("EQUIPMENT", items.first { it.str("exerciseId") == dumb }.str("atLocation"))
    }

    // ------------------------------------------------------------ 장소 복제

    @Test
    fun rest_copy_clones_machines_with_new_ids_keeps_links_and_leaves_source_untouched() = a2Test {
        val x = plainClient().ctx()
        val ex = x.exercise("복제종목", "CHEST", "MACHINE", listOf("MACHINE"))
        val mid = Ids.newId().toString()
        val src = x.location(
            """{"name":"원본","isDefault":true,"barKg":15,"plates":[{"kg":20,"pairs":2}],"dumbbells":[10,12],"equipment":["BARBELL","MACHINE"],
              "place":{"address":"서울 강남구","lat":37.49,"lng":127.02,"provider":"KAKAO","placeId":"123"},
              "machines":[{"id":"$mid","name":"레그 프레스","kind":"PLATE_LOADED","exerciseIds":["$ex"],"emptyWeightKg":50,"loadBasis":"PER_SIDE","note":"메모"}]}""",
        )
        val sid = src.str("id")
        val r = x.c.post("/v1/locations/$sid/copy") { auth(x.uid); jsonBody(); setBody("""{"name":"집 복제"}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val copy = r.obj()
        assertNotEquals(sid, copy.str("id"))
        assertEquals("집 복제", copy.str("name"))
        assertNull(copy["address"]); assertNull(copy["lat"]); assertNull(copy["lng"]); assertNull(copy["placeProvider"]); assertNull(copy["placeId"])
        assertEquals(false, copy["isDefault"]!!.jsonPrimitive.boolean)
        assertEquals(15.0, copy.str("barKg").toDouble())
        assertEquals(listOf("BARBELL", "MACHINE"), copy.strs("equipment"))
        assertEquals(1, copy["plates"]!!.jsonArray.size)
        assertEquals(2, copy["dumbbells"]!!.jsonArray.size)
        val cm = copy.items("machines").single()
        assertNotEquals(mid, cm.str("id"))
        assertEquals("레그 프레스", cm.str("name"))
        assertEquals(listOf(ex), cm.strs("exerciseIds"))
        assertEquals("PER_SIDE", cm.str("loadBasis"))
        assertEquals(50.0, cm.str("emptyWeightKg").toDouble())

        // 원본은 그대로
        val all = x.c.get("/v1/locations") { auth(x.uid) }.list()
        val orig = all.first { it.str("id") == sid }
        assertEquals("서울 강남구", orig.str("address"))
        assertEquals(mid, orig.items("machines").single().str("id"))
        assertTrue(orig["isDefault"]!!.jsonPrimitive.boolean)
        assertEquals(2, all.size)
        // 현재 장소는 안 바뀐다
        assertNull(x.c.get("/v1/me/settings") { auth(x.uid) }.obj()["currentLocationId"])

        // makeCurrent
        val cur = x.c.post("/v1/locations/$sid/copy") { auth(x.uid); jsonBody(); setBody("""{"name":"세번째","makeCurrent":true}""") }
        assertEquals(HttpStatusCode.Created, cur.status)
        assertEquals(cur.obj().str("id"), x.c.get("/v1/me/settings") { auth(x.uid) }.obj().str("currentLocationId"))

        // 검증: 빈 이름 400, 없는 장소 404
        assertEquals(HttpStatusCode.BadRequest, x.c.post("/v1/locations/$sid/copy") { auth(x.uid); jsonBody(); setBody("""{"name":" "}""") }.status)
        assertEquals(HttpStatusCode.NotFound, x.c.post("/v1/locations/${UUID.randomUUID()}/copy") { auth(x.uid); jsonBody(); setBody("""{"name":"x"}""") }.status)
    }

    @Test
    fun copy_respects_the_location_limit() = a2Test {
        val x = plainClient().ctx()
        val first = x.location("""{"name":"L0"}""").str("id")
        repeat(9) { x.location("""{"name":"L${it + 1}"}""") }
        val r = x.c.post("/v1/locations/$first/copy") { auth(x.uid); jsonBody(); setBody("""{"name":"넘침"}""") }
        assertEquals(HttpStatusCode.Conflict, r.status)
    }

    @Test
    fun save_location_copyFromLocationId_matches_rest_copy_and_validates() = a2Test {
        val x = plainClient().ctx()
        val ex = x.exercise("복제종목2", "CHEST", "MACHINE", listOf("MACHINE"))
        val mid = Ids.newId().toString()
        val src = x.location(
            """{"name":"원본2","dumbbells":[10],"equipment":["MACHINE"],"place":{"address":"주소","lat":37.0,"lng":127.0},
              "machines":[{"id":"$mid","name":"체스트 프레스","kind":"PIN","exerciseIds":["$ex"]}]}""",
        ).str("id")
        val r = x.call("save_location", """{"copyFromLocationId":"$src","name":"원본2 복제"}""")
        assertFalse(r.isError(), r.toString())
        assertTrue(r.sc()["created"]!!.jsonPrimitive.boolean)
        val loc = r.sc()["location"]!!.jsonObject
        assertNotEquals(src, loc.str("id"))
        assertEquals("원본2 복제", loc.str("name"))
        assertNull(loc["address"])
        val m = loc.items("machines").single()
        assertNotEquals(mid, m.str("id"))
        assertEquals(listOf(ex), m.strs("exerciseIds"))
        assertEquals(listOf(10.0), loc["dumbbells"]!!.jsonArray.map { it.jsonPrimitive.content.toDouble() })
        // 원본 기구 id 는 그대로
        val origMachines = x.c.get("/v1/locations") { auth(x.uid) }.list().first { it.str("id") == src }.items("machines")
        assertEquals(mid, origMachines.single().str("id"))

        // 같이 보낸 필드는 복제 뒤에 덮어씀, makeCurrent 도 동작
        val r2 = x.call("save_location", """{"copyFromLocationId":"$src","name":"집","barKg":10,"makeCurrent":true,"machines":[{"name":"레그 컬","kind":"PIN"}]}""")
        assertFalse(r2.isError(), r2.toString())
        assertTrue(r2.sc()["isCurrent"]!!.jsonPrimitive.boolean)
        assertEquals(setOf("체스트 프레스", "레그 컬"), r2.sc()["location"]!!.jsonObject.items("machines").map { it.str("name") }.toSet())
        assertEquals(10.0, r2.sc()["location"]!!.jsonObject.str("barKg").toDouble())

        // 검증: 이름 필수, id 와 함께 쓸 수 없음, 없는 원본
        assertTrue(x.call("save_location", """{"copyFromLocationId":"$src"}""").isError())
        assertTrue(x.call("save_location", """{"id":"$src","copyFromLocationId":"$src","name":"x"}""").isError())
        assertTrue(x.call("save_location", """{"copyFromLocationId":"${UUID.randomUUID()}","name":"x"}""").isError())
        // 원본 장소의 살아 있는 기구는 그대로 1개
        assertEquals(1L, transaction { GymMachines.selectAll().where { (GymMachines.locationId eq UUID.fromString(src)) and GymMachines.deletedAt.isNull() }.count() })
    }

    // ------------------------------------------------------------ save_location 스키마

    @Test
    fun save_location_schema_lists_equipment_enum_and_guidance() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = true)
        val sid = c.mcpInit(conn.access)
        val list = c.mcpPost(conn.access, sid, """{"jsonrpc":"2.0","id":3,"method":"tools/list"}""").json()
        val t = list["result"]!!.jsonObject["tools"]!!.jsonArray.map { it.jsonObject }.first { it.str("name") == "save_location" }
        val props = t["inputSchema"]!!.jsonObject["properties"]!!.jsonObject
        val enum = props["equipment"]!!.jsonObject["items"]!!.jsonObject.strs("enum")
        assertEquals(com.fitlog.exercise.EQUIPMENT_CODES, enum.toSet())
        assertTrue("스미스" in props["equipment"]!!.jsonObject.str("description"))
        assertTrue("search_gyms" in props["place"]!!.jsonObject["properties"]!!.jsonObject["provider"]!!.jsonObject.str("description"))
        assertTrue("copyFromLocationId" in props)
        assertTrue("log_session" in t.str("description"))
        // 도구 46개(edit_sessions 로 +1)
        assertEquals(47, list["result"]!!.jsonObject["tools"]!!.jsonArray.size)
    }
}
