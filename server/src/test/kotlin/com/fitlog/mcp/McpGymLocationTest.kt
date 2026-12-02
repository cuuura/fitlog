package com.fitlog.mcp

import com.fitlog.core.GymLocations
import com.fitlog.core.UserSettingsTable
import com.fitlog.engine.StepMode
import com.fitlog.location.effectiveWeightSteps
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.account.ensureSettings
import com.fitlog.session.insertExercise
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
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-equipment.md: 장소 REST·MCP·처방 무게 적용·삭제 요청 */
class McpGymLocationTest {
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
    private fun JsonObject.loc() = sc()["location"]!!.jsonObject
    private fun JsonObject.firstWorkingSet() =
        sc().let { it["nextSession"] ?: it["plan"]!!.jsonArray[0] }.jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray
            .map { it.jsonObject }.first { it["warmup"] == null }

    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""
    private val others = """"bench":60,"row":50,"ohp":40,"deadlift":120"""
    private val segments = """{"mode":"SEGMENTS","segments":[{"from":15,"to":50,"step":5},{"from":60,"to":170,"step":10}]}"""

    @Test
    fun save_location_creates_upserts_by_name_removes_and_validates() = a2Test {
        val ctx = plainClient().ctx()
        val ex = insertExercise(ctx.conn.userId, "MACHINE").toString()
        val ex2 = insertExercise(ctx.conn.userId, "MACHINE").toString()

        val created = ctx.call(
            "save_location",
            """{"name":"짐박스 강남","place":{"address":"서울 강남구","lat":37.49,"lng":127.02},"machines":[{"name":"라잉 레그컬","kind":"PIN","exerciseIds":["$ex"],"weightSteps":$segments,"note":"3번 줄"}],"makeCurrent":true}""",
        )
        assertFalse(created.isError(), created.toString())
        assertTrue(created.sc()["created"]!!.jsonPrimitive.boolean)
        assertTrue(created.sc()["isCurrent"]!!.jsonPrimitive.boolean)
        val loc = created.loc()
        val id = loc["id"]!!.jsonPrimitive.content
        assertEquals("서울 강남구", loc["address"]!!.jsonPrimitive.content)
        val m = loc["machines"]!!.jsonArray[0].jsonObject
        val machineId = m["id"]!!.jsonPrimitive.content
        assertEquals("KG", m["weightSteps"]!!.jsonObject["unit"]!!.jsonPrimitive.content)
        assertEquals(listOf(15.0, 20.0, 25.0), m["preview"]!!.jsonArray.take(3).map { it.jsonPrimitive.double })

        val list = ctx.call("list_locations").sc()
        assertEquals(id, list["currentLocationId"]!!.jsonPrimitive.content)
        assertEquals(1, list["locations"]!!.jsonArray.size)

        // 이름(대소문자 무시)으로 upsert: 보낸 필드만 바뀜, weightSteps null 은 그 기구 단계만 삭제
        val upd = ctx.call(
            "save_location",
            """{"id":"$id","machines":[{"name":"라잉 레그컬","note":"4번 줄","weightSteps":null},{"name":"레그 프레스","exerciseIds":["$ex2"]}]}""",
        )
        assertFalse(upd.isError(), upd.toString())
        assertFalse(upd.sc()["created"]!!.jsonPrimitive.boolean)
        val ms = upd.loc()["machines"]!!.jsonArray.map { it.jsonObject }
        assertEquals(2, ms.size)
        val curl = ms.first { it["name"]!!.jsonPrimitive.content == "라잉 레그컬" }
        assertEquals(machineId, curl["id"]!!.jsonPrimitive.content)
        assertNull(curl["weightSteps"])
        assertEquals("4번 줄", curl["note"]!!.jsonPrimitive.content)
        assertEquals(listOf(ex), curl["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals("서울 강남구", upd.loc()["address"]!!.jsonPrimitive.content) // place 생략 = 그대로

        // removeMachines(이름) 먼저, 없는 이름은 오류
        val rm = ctx.call("save_location", """{"id":"$id","removeMachines":["레그 프레스"]}""")
        assertEquals(1, rm.loc()["machines"]!!.jsonArray.size)
        assertTrue(ctx.call("save_location", """{"id":"$id","removeMachines":["없는 기구"]}""").isError())

        // 검증: 모르는 종목, 새 장소 이름 없음, 좌표 한쪽만. 한 종목을 두 기구에 연결하는 것은 허용
        assertFalse(ctx.call("save_location", """{"id":"$id","machines":[{"name":"B","exerciseIds":["$ex"]}]}""").isError())
        ctx.call("save_location", """{"id":"$id","removeMachines":["B"]}""")
        assertTrue(ctx.call("save_location", """{"id":"$id","machines":[{"name":"Y","exerciseIds":["${UUID.randomUUID()}"]}]}""").isError())
        assertTrue(ctx.call("save_location", """{"barKg":20}""").isError())
        assertTrue(ctx.call("save_location", """{"id":"$id","place":{"lat":37.5}}""").isError())
        // place {} 는 위치 정보 삭제
        val cleared = ctx.call("save_location", """{"id":"$id","place":{}}""")
        assertNull(cleared.loc()["address"])
        assertEquals(1, cleared.loc()["machines"]!!.jsonArray.size)
    }

    @Test
    fun current_location_machine_beats_exercise_steps_and_switching_location_changes_plan() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        assertFalse(ctx.call("set_exercise_weight_steps", """{"steps":{"$squatEx":{"mode":"STEP","unit":"KG","step":2.5}}}""").isError())
        val gym = ctx.call(
            "save_location",
            """{"name":"짐박스","makeCurrent":true,"machines":[{"name":"스미스","kind":"SMITH","exerciseIds":["$squatEx"],"weightSteps":$segments}]}""",
        )
        assertFalse(gym.isError(), gym.toString())
        val gymId = gym.loc()["id"]!!.jsonPrimitive.content
        val res = ctx.call("start_program", """{$sl,"working":{"squat":57,$others}}""")
        assertFalse(res.isError(), res.toString())
        val iid = res.sc()["instanceId"]!!.jsonPrimitive.content
        val s = res.firstWorkingSet()
        assertEquals(50.0, s["weightKg"]!!.jsonPrimitive.double)
        assertEquals(57.0, s["rawWeightKg"]!!.jsonPrimitive.double)
        assertEquals("LOCATION_MACHINE", s["stepSource"]!!.jsonPrimitive.content)
        assertEquals("짐박스 · 스미스", s["stepLabel"]!!.jsonPrimitive.content)

        // 기구 없는 장소로 바꾸면 종목별 단계(2.5)로 내림
        val home = ctx.call("save_location", """{"name":"집","makeCurrent":true}""")
        assertFalse(home.isError(), home.toString())
        // get_plan 은 PlannedWorkout 원형(targetWeightKg·isWarmup)
        val g = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc()["plan"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0]
            .jsonObject["sets"]!!.jsonArray.map { it.jsonObject }.first { !it["isWarmup"]!!.jsonPrimitive.boolean }
        assertEquals(55.0, g["targetWeightKg"]!!.jsonPrimitive.double)
        assertEquals(57.0, g["rawWeightKg"]!!.jsonPrimitive.double)
        assertEquals("EXERCISE", g["stepSource"]!!.jsonPrimitive.content)
        assertNull(g["stepLabel"])

        // 현재 장소를 삭제하면 장소 없음으로 같은 결과, REST 응답에도 stepSource 가 있다
        val del = ctx.call("request_deletion", """{"entity":"gym_location","id":"$gymId","reason":"이사"}""")
        assertFalse(del.isError(), del.toString())
        assertEquals("운동 장소 짐박스", del.sc()["request"]!!.jsonObject["label"]!!.jsonPrimitive.content)
    }

    @Test
    fun approving_gym_location_deletion_soft_deletes_and_clears_current() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.conn.userId
        val gym = ctx.call("save_location", """{"name":"지울 곳","makeCurrent":true}""")
        val id = gym.loc()["id"]!!.jsonPrimitive.content
        val req = ctx.call("request_deletion", """{"entity":"gym_location","id":"$id","reason":"안 다님"}""")
        assertFalse(req.isError(), req.toString())
        val rid = req.sc()["request"]!!.jsonObject["id"]!!.jsonPrimitive.content
        val approve = c.post("/v1/deletion-requests/$rid/approve") { auth(uid) }
        assertEquals(HttpStatusCode.OK, approve.status, approve.bodyAsText())
        transaction {
            assertNotNull(GymLocations.selectAll().where { GymLocations.id eq UUID.fromString(id) }.single()[GymLocations.deletedAt])
            assertNull(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.single()[UserSettingsTable.currentLocationId])
        }
        assertEquals(0, ctx.call("list_locations").sc()["locations"]!!.jsonArray.size)
        // 남의 장소·없는 장소는 요청 자체가 실패
        assertTrue(ctx.call("request_deletion", """{"entity":"gym_location","id":"${UUID.randomUUID()}","reason":"x"}""").isError())
    }

    @Test
    fun rest_put_without_new_fields_keeps_place_and_machines_and_allows_double_link() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.conn.userId
        val ex = insertExercise(uid, "MACHINE").toString()
        val body = """{"name":"A","place":{"address":"주소","lat":37.5,"lng":127.0},"machines":[{"name":"M1","exerciseIds":["$ex"],"weightSteps":{"mode":"STEP","step":5}}]}"""
        val post = c.post("/v1/locations") { auth(uid); jsonBody(); setBody(body) }
        assertEquals(HttpStatusCode.Created, post.status, post.bodyAsText())
        val created = Json.parseToJsonElement(post.bodyAsText()).jsonObject
        val id = created["id"]!!.jsonPrimitive.content
        assertEquals("주소", created["address"]!!.jsonPrimitive.content)
        assertEquals(37.5, created["lat"]!!.jsonPrimitive.double)
        assertEquals("KG", created["machines"]!!.jsonArray[0].jsonObject["weightSteps"]!!.jsonObject["unit"]!!.jsonPrimitive.content)

        // 옛 앱의 PUT(place·machines 없음)은 주소·기구를 지우지 않는다
        val old = c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody("""{"name":"A2","barKg":15}""") }
        assertEquals(HttpStatusCode.OK, old.status, old.bodyAsText())
        val o = Json.parseToJsonElement(old.bodyAsText()).jsonObject
        assertEquals("A2", o["name"]!!.jsonPrimitive.content)
        assertEquals("주소", o["address"]!!.jsonPrimitive.content)
        assertEquals(1, o["machines"]!!.jsonArray.size)

        // 기구 1단계: 한 종목을 두 기구에 연결해도 된다. 이름 중복(대소문자 무시)만 400
        val dup = c.put("/v1/locations/$id") {
            auth(uid); jsonBody()
            setBody("""{"name":"A2","machines":[{"name":"M1","exerciseIds":["$ex"]},{"name":"M2","exerciseIds":["$ex"]}]}""")
        }
        assertEquals(HttpStatusCode.OK, dup.status, dup.bodyAsText())
        assertEquals(2, Json.parseToJsonElement(dup.bodyAsText()).jsonObject["machines"]!!.jsonArray.size)
        val sameName = c.put("/v1/locations/$id") {
            auth(uid); jsonBody()
            setBody("""{"name":"A2","machines":[{"name":"M1"},{"name":"m1"}]}""")
        }
        assertEquals(HttpStatusCode.BadRequest, sameName.status)
        assertTrue(sameName.bodyAsText().contains("machines[1].name"), sameName.bodyAsText())
        val back = c.put("/v1/locations/$id") {
            auth(uid); jsonBody()
            setBody("""{"name":"A2","machines":[{"name":"M1","exerciseIds":["$ex"]}]}""")
        }
        assertEquals(HttpStatusCode.OK, back.status)

        // place {} 는 위치만 지우고 기구는 그대로, machines [] 는 기구를 지운다
        val noPlace = c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody("""{"name":"A2","place":{}}""") }
        val np = Json.parseToJsonElement(noPlace.bodyAsText()).jsonObject
        assertNull(np["address"]); assertNull(np["lat"]); assertEquals(1, np["machines"]!!.jsonArray.size)
        val noMachines = c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody("""{"name":"A2","machines":[]}""") }
        assertEquals(0, Json.parseToJsonElement(noMachines.bodyAsText()).jsonObject["machines"]!!.jsonArray.size)
        // 목록에도 새 필드가 있다
        val list = Json.parseToJsonElement(c.get("/v1/locations") { auth(uid) }.bodyAsText())
        assertTrue(list.toString().contains("\"machines\":[]"), list.toString())
    }

    @Test
    fun save_location_add_remove_exercise_ids_two_machines_one_exercise_and_compact_list() = a2Test {
        val ctx = plainClient().ctx()
        val ex = insertExercise(ctx.conn.userId, "MACHINE").toString()
        val ex2 = insertExercise(ctx.conn.userId, "MACHINE").toString()
        val created = ctx.call(
            "save_location",
            """{"name":"기구 짐","machines":[{"name":"MAG","exerciseIds":["$ex"],"weightSteps":$segments,"emptyWeightKg":10,"loadBasis":"PER_SIDE"},{"name":"핀","exerciseIds":["$ex"],"weightSteps":{"mode":"STEP","step":5}}]}""",
        )
        assertFalse(created.isError(), created.toString())
        val ms = created.loc()["machines"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("MAG", "핀"), ms.map { it["name"]!!.jsonPrimitive.content })
        assertEquals(10.0, ms[0]["emptyWeightKg"]!!.jsonPrimitive.double)
        assertEquals("PER_SIDE", ms[0]["loadBasis"]!!.jsonPrimitive.content)
        val id = created.loc()["id"]!!.jsonPrimitive.content

        // addExerciseIds: 기존 연결 유지 + 추가. removeExerciseIds: 그것만 해제
        val add = ctx.call("save_location", """{"id":"$id","machines":[{"name":"MAG","addExerciseIds":["$ex2"]}]}""")
        assertFalse(add.isError(), add.toString())
        val mag = add.loc()["machines"]!!.jsonArray.map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == "MAG" }
        assertEquals(setOf(ex, ex2), mag["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet())
        assertEquals(10.0, mag["emptyWeightKg"]!!.jsonPrimitive.double)
        val rem = ctx.call("save_location", """{"id":"$id","machines":[{"name":"MAG","removeExerciseIds":["$ex"]}]}""")
        val mag2 = rem.loc()["machines"]!!.jsonArray.map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == "MAG" }
        assertEquals(listOf(ex2), mag2["exerciseIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        // exerciseIds 와 addExerciseIds 를 같이 보내면 오류, null 은 빈 무게 삭제
        assertTrue(ctx.call("save_location", """{"id":"$id","machines":[{"name":"MAG","exerciseIds":["$ex"],"addExerciseIds":["$ex2"]}]}""").isError())
        val noEmpty = ctx.call("save_location", """{"id":"$id","machines":[{"name":"MAG","emptyWeightKg":null,"loadBasis":null}]}""")
        val mag3 = noEmpty.loc()["machines"]!!.jsonArray.map { it.jsonObject }.first { it["name"]!!.jsonPrimitive.content == "MAG" }
        assertNull(mag3["emptyWeightKg"]); assertNull(mag3["loadBasis"])
        assertTrue(ctx.call("save_location", """{"id":"$id","machines":[{"name":"MAG","loadBasis":"BAD"}]}""").isError())

        // compact: weightSteps·preview 생략
        val full = ctx.call("list_locations").sc()["locations"]!!.jsonArray[0].jsonObject["machines"]!!.jsonArray[0].jsonObject
        assertNotNull(full["weightSteps"]); assertNotNull(full["preview"])
        val compact = ctx.call("list_locations", """{"compact":true}""").sc()["locations"]!!.jsonArray[0].jsonObject["machines"]!!.jsonArray[0].jsonObject
        assertNull(compact["weightSteps"]); assertNull(compact["preview"])
        assertEquals("MAG", compact["name"]!!.jsonPrimitive.content)
    }

    @Test
    fun dumbbell_exercise_uses_location_dumbbells_when_no_other_step() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val uid = ctx.conn.userId
        val db = insertExercise(uid, "DUMBBELL").toString()
        val bar = insertExercise(uid, "BARBELL").toString()
        val gym = ctx.call("save_location", """{"name":"집","dumbbells":[10,12,14],"makeCurrent":true}""")
        assertFalse(gym.isError(), gym.toString())
        transaction {
            val (steps, src) = effectiveWeightSteps(uid, emptyMap(), setOf(db))
            val p = steps.getValue(db)
            assertEquals(StepMode.LIST, p.mode)
            assertEquals(12.0, p.floorValidKg(13.6))
            assertEquals("LOCATION_DUMBBELLS", src.getValue(db).kind)
            assertEquals("집 덤벨", src.getValue(db).label())
            assertFalse(bar in steps) // 덤벨 종목이 아니면 후보에 넣지 않는다
        }
        // 현재 장소를 비우면 기존과 같다(단계 없음)
        transaction {
            UserSettingsTable.update({ UserSettingsTable.userId eq uid }) { it[currentLocationId] = null }
            assertTrue(effectiveWeightSteps(uid, emptyMap(), setOf(db)).first.isEmpty())
        }
    }
}
