package com.fitlog.location

import com.fitlog.core.UserSettingsTable
import com.fitlog.session.change
import com.fitlog.session.getSession
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.pull
import com.fitlog.session.push
import com.fitlog.session.putSession
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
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
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage1.md 2~5절: 기구 표·기구 단위 API·세션/동기화 새 칸 보존 */
class MachineStage1ApiTest {
    private suspend fun HttpResponse.jobj(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject

    private suspend fun HttpClient.newLocation(uid: UUID, name: String = "짐박스"): String {
        val r = post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"$name"}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return r.jobj()["id"]!!.jsonPrimitive.content
    }

    private suspend fun HttpClient.newMachine(uid: UUID, loc: String, body: String): JsonObject {
        val r = post("/v1/locations/$loc/machines") { auth(uid); jsonBody(); setBody(body) }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        return r.jobj()
    }

    private suspend fun HttpClient.firstLocation(uid: UUID): JsonObject =
        Json.parseToJsonElement(get("/v1/locations") { auth(uid) }.bodyAsText()).jsonArray[0].jsonObject

    private fun JsonObject.ids(key: String) = this[key]!!.jsonArray.map { it.jsonPrimitive.content }.toSet()
    private fun JsonObject.errField() = this["error"]!!.jsonObject["field"]!!.jsonPrimitive.content

    private val steps5 = """{"mode":"STEP","step":5}"""
    private val steps10 = """{"mode":"STEP","step":10}"""

    @Test
    fun machine_endpoints_create_patch_delete_and_many_machines_per_exercise() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex1 = insertExercise(uid, "MACHINE").toString()
        val ex2 = insertExercise(uid, "MACHINE").toString()
        val loc = c.newLocation(uid)

        val a = c.newMachine(uid, loc, """{"name":"MAG 랫풀","kind":"PLATE_LOADED","exerciseIds":["$ex1"],"emptyWeightKg":12.5,"loadBasis":"PER_SIDE","weightSteps":$steps5,"note":"3번"}""")
        assertEquals(loc, a["locationId"]!!.jsonPrimitive.content)
        assertEquals(12.5, a["emptyWeightKg"]!!.jsonPrimitive.content.toDouble())
        assertEquals("PER_SIDE", a["loadBasis"]!!.jsonPrimitive.content)
        assertEquals(0, a["position"]!!.jsonPrimitive.content.toInt())
        assertTrue(a["updatedAt"] != null)
        assertEquals("KG", a["weightSteps"]!!.jsonObject["unit"]!!.jsonPrimitive.content)
        // 같은 종목에 두 번째 기구(허용), position 은 뒤로
        val b = c.newMachine(uid, loc, """{"name":"핀 랫풀","exerciseIds":["$ex1"]}""")
        assertEquals(1, b["position"]!!.jsonPrimitive.content.toInt())
        // 이름 중복(대소문자 무시) 400
        val dup = c.post("/v1/locations/$loc/machines") { auth(uid); jsonBody(); setBody("""{"name":"mag 랫풀"}""") }
        assertEquals(HttpStatusCode.BadRequest, dup.status)
        assertEquals("body.name", dup.jobj().errField())

        // PATCH: 있는 필드만. addExerciseIds 는 기존 연결 유지 + 추가
        val aid = a["id"]!!.jsonPrimitive.content
        val p1 = c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"addExerciseIds":["$ex2"]}""") }
        assertEquals(HttpStatusCode.OK, p1.status, p1.bodyAsText())
        val p1o = p1.jobj()
        assertEquals(setOf(ex1, ex2), p1o.ids("exerciseIds"))
        assertEquals("3번", p1o["note"]!!.jsonPrimitive.content) // 안 보낸 필드는 그대로
        assertEquals(12.5, p1o["emptyWeightKg"]!!.jsonPrimitive.content.toDouble())
        val p2 = c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"removeExerciseIds":["$ex1"]}""") }
        assertEquals(setOf(ex2), p2.jobj().ids("exerciseIds"))
        // exerciseIds 와 add/remove 를 같이 보내면 400
        val both = c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"exerciseIds":["$ex1"],"addExerciseIds":["$ex2"]}""") }
        assertEquals(HttpStatusCode.BadRequest, both.status)
        // null 은 지움
        val cleared = c.patch("/v1/locations/$loc/machines/$aid") {
            auth(uid); jsonBody(); setBody("""{"weightSteps":null,"emptyWeightKg":null,"loadBasis":null,"note":null}""")
        }.jobj()
        for (k in listOf("weightSteps", "emptyWeightKg", "loadBasis", "note")) assertNull(cleared[k], k)
        assertEquals("MAG 랫풀", cleared["name"]!!.jsonPrimitive.content)
        // 잘못된 값
        assertEquals(HttpStatusCode.BadRequest, c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"loadBasis":"X"}""") }.status)
        assertEquals(HttpStatusCode.BadRequest, c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"emptyWeightKg":501}""") }.status)
        assertEquals(HttpStatusCode.BadRequest, c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"name":"핀 랫풀"}""") }.status)

        // 장소 응답의 machines[] 는 position 순
        val locObj = c.firstLocation(uid)
        assertEquals(listOf("MAG 랫풀", "핀 랫풀"), locObj["machines"]!!.jsonArray.map { it.jsonObject["name"]!!.jsonPrimitive.content })

        // DELETE 204, 이후 404 / 목록에서 사라짐
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/$loc/machines/$aid") { auth(uid) }.status)
        assertEquals(HttpStatusCode.NotFound, c.delete("/v1/locations/$loc/machines/$aid") { auth(uid) }.status)
        assertEquals(HttpStatusCode.NotFound, c.patch("/v1/locations/$loc/machines/$aid") { auth(uid); jsonBody(); setBody("""{"note":"x"}""") }.status)
        assertEquals(1, c.firstLocation(uid)["machines"]!!.jsonArray.size)

        // 남의 장소
        val other = createUser()
        assertEquals(HttpStatusCode.NotFound, c.post("/v1/locations/$loc/machines") { auth(other); jsonBody(); setBody("""{"name":"X"}""") }.status)
        // 옛 앱 PUT(machines 통째): 보낸 id 갱신, 새 id 추가, 빠진 기구 삭제
        val bid = b["id"]!!.jsonPrimitive.content
        val put = c.put("/v1/locations/$loc") {
            auth(uid); jsonBody()
            setBody("""{"name":"짐박스","machines":[{"id":"$bid","name":"핀 랫풀 2","exerciseIds":["$ex1","$ex2"]},{"name":"새 기구"}]}""")
        }
        assertEquals(HttpStatusCode.OK, put.status, put.bodyAsText())
        val ms = put.jobj()["machines"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("핀 랫풀 2", "새 기구"), ms.map { it["name"]!!.jsonPrimitive.content })
        assertEquals(bid, ms[0]["id"]!!.jsonPrimitive.content)
        assertEquals(setOf(ex1, ex2), ms[0].ids("exerciseIds"))
        // 이름 맞바꾸기도 된다
        val swap = c.put("/v1/locations/$loc") {
            auth(uid); jsonBody()
            setBody("""{"name":"짐박스","machines":[{"id":"$bid","name":"새 기구"},{"id":"${ms[1]["id"]!!.jsonPrimitive.content}","name":"핀 랫풀 2"}]}""")
        }
        assertEquals(HttpStatusCode.OK, swap.status, swap.bodyAsText())
        // 다른 사용자의 기구 id 를 보내면 409
        val oLoc = c.newLocation(other, "남의 곳")
        val oMid = c.newMachine(other, oLoc, """{"name":"남의 기구"}""")["id"]!!.jsonPrimitive.content
        val steal = c.put("/v1/locations/$loc") { auth(uid); jsonBody(); setBody("""{"name":"짐박스","machines":[{"id":"$oMid","name":"훔치기"}]}""") }
        assertEquals(HttpStatusCode.Conflict, steal.status, steal.bodyAsText())
        // 장소 삭제 때 기구도 같이 소프트 삭제
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/$loc") { auth(uid) }.status)
    }

    @Test
    fun weight_steps_pick_lowest_position_then_last_machine() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid, "MACHINE").toString()
        val loc = c.newLocation(uid)
        val m1 = c.newMachine(uid, loc, """{"name":"1번","exerciseIds":["$ex"],"weightSteps":$steps5}""")["id"]!!.jsonPrimitive.content
        val m2 = c.newMachine(uid, loc, """{"name":"2번","exerciseIds":["$ex"],"weightSteps":$steps10}""")["id"]!!.jsonPrimitive.content
        val m3 = c.newMachine(uid, loc, """{"name":"3번(단계 없음)","exerciseIds":["$ex"]}""")["id"]!!.jsonPrimitive.content
        c.get("/v1/me/settings") { auth(uid) } // 설정 행 만들기
        transaction {
            UserSettingsTable.update({ UserSettingsTable.userId eq uid }) { it[currentLocationId] = UUID.fromString(loc) }
            val (steps, src) = effectiveWeightSteps(uid, emptyMap(), emptySet())
            assertEquals(5.0, steps.getValue(ex).step)
            assertEquals("LOCATION_MACHINE", src.getValue(ex).kind)
            assertEquals(m1, src.getValue(ex).machineId)
        }
        transaction {
            UserSettingsTable.update({ UserSettingsTable.userId eq uid }) { it[lastMachine] = """{"$loc":{"$ex":"$m2"}}""" }
            val (steps, src) = effectiveWeightSteps(uid, emptyMap(), emptySet())
            assertEquals(10.0, steps.getValue(ex).step)
            assertEquals(m2, src.getValue(ex).machineId)
        }
        // last_machine 이 가리키는 기구에 단계가 없으면 다른 기구 것을 빌리지 않는다
        transaction {
            UserSettingsTable.update({ UserSettingsTable.userId eq uid }) { it[lastMachine] = """{"$loc":{"$ex":"$m3"}}""" }
            val (steps3, src3) = effectiveWeightSteps(uid, emptyMap(), emptySet())
            assertEquals(null, steps3[ex])
            assertEquals(null, src3[ex])
        }
    }

    @Test
    fun put_session_keeps_location_and_machine_unless_key_present() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid, "MACHINE")
        val loc = c.newLocation(uid)
        val mid = c.newMachine(uid, loc, """{"name":"MAG 랫풀","exerciseIds":["$ex"]}""")["id"]!!.jsonPrimitive.content
        val sid = newId(); val se = newId()
        fun body(locPart: String, exPart: String) =
            """{"id":"$sid","startedAt":"2026-11-26T10:00:00Z","endedAt":"2026-11-26T11:00:00Z","tz":"Asia/Seoul"$locPart,"exercises":[{"id":"$se","exerciseId":"$ex","position":0$exPart,"sets":[]}]}"""

        // 값: machineName 이 없으면 기구 이름으로 채움
        val r1 = c.putSession(uid, sid, body(""","locationId":"$loc"""", ""","machineId":"$mid""""))
        assertEquals(HttpStatusCode.OK, r1.status, r1.bodyAsText())
        val s1 = r1.jobj()
        assertEquals(loc, s1["locationId"]!!.jsonPrimitive.content)
        val e1 = s1["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(mid, e1["machineId"]!!.jsonPrimitive.content)
        assertEquals("MAG 랫풀", e1["machineName"]!!.jsonPrimitive.content)

        // 옛 APK: 키 없음 -> 유지
        val r2 = c.putSession(uid, sid, body("", ""))
        assertEquals(HttpStatusCode.OK, r2.status, r2.bodyAsText())
        val s2 = c.getSession(uid, sid).jobj()
        assertEquals(loc, s2["locationId"]!!.jsonPrimitive.content)
        val e2 = s2["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(mid, e2["machineId"]!!.jsonPrimitive.content)
        assertEquals("MAG 랫풀", e2["machineName"]!!.jsonPrimitive.content)

        // 기구가 지워져도 기록의 이름·id 는 남고, 지워진 기구 id 로 다시 저장해도 된다
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/$loc/machines/$mid") { auth(uid) }.status)
        assertEquals(HttpStatusCode.OK, c.putSession(uid, sid, body("", ""","machineId":"$mid"""")).status)

        // machineName 만 따로 바꾸기
        val r3 = c.putSession(uid, sid, body("", ""","machineName":"내 이름""""))
        val e3 = r3.jobj()["exercises"]!!.jsonArray[0].jsonObject
        assertEquals("내 이름", e3["machineName"]!!.jsonPrimitive.content)
        assertEquals(mid, e3["machineId"]!!.jsonPrimitive.content)

        // 명시 null -> 지움(응답에서 생략)
        val r4 = c.putSession(uid, sid, body(""","locationId":null""", ""","machineId":null,"machineName":null"""))
        assertEquals(HttpStatusCode.OK, r4.status, r4.bodyAsText())
        val s4 = c.getSession(uid, sid).jobj()
        assertNull(s4["locationId"])
        val e4 = s4["exercises"]!!.jsonArray[0].jsonObject
        assertNull(e4["machineId"]); assertNull(e4["machineName"])

        // 남의 기구·남의 장소는 400 + 필드 경로
        val other = createUser()
        val oLoc = c.newLocation(other, "남의 곳")
        val oMid = c.newMachine(other, oLoc, """{"name":"남의 기구"}""")["id"]!!.jsonPrimitive.content
        val bad1 = c.putSession(uid, sid, body("", ""","machineId":"$oMid""""))
        assertEquals(HttpStatusCode.BadRequest, bad1.status)
        assertEquals("exercises[0].machineId", bad1.jobj().errField())
        val bad2 = c.putSession(uid, sid, body(""","locationId":"$oLoc"""", ""))
        assertEquals(HttpStatusCode.BadRequest, bad2.status)
        assertEquals("locationId", bad2.jobj().errField())
        // 새 종목 행을 만들 때 키가 없으면 null
        val se2 = newId()
        val r5 = c.putSession(
            uid, sid,
            """{"id":"$sid","startedAt":"2026-11-26T10:00:00Z","tz":"Asia/Seoul","exercises":[{"id":"$se2","exerciseId":"$ex","position":0,"sets":[]}]}""",
        )
        assertNull(r5.jobj()["exercises"]!!.jsonArray[0].jsonObject["machineId"])
    }

    @Test
    fun sync_push_keeps_absent_clears_null_validates_and_pull_returns_fields() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid, "MACHINE")
        val loc = c.newLocation(uid)
        val mid = c.newMachine(uid, loc, """{"name":"기구A","exerciseIds":["$ex"]}""")["id"]!!.jsonPrimitive.content
        val sid = newId(); val se = newId()
        fun sCh(at: String, extra: String) =
            change("workout_session", sid, "UPSERT", at, payload = """{"startedAt":"2026-11-26T09:00:00Z","tz":"Asia/Seoul"$extra}""")
        fun eCh(at: String, extra: String) =
            change("session_exercise", se, "UPSERT", at, parentId = sid, payload = """{"exerciseId":"$ex","position":0$extra}""")
        fun JsonObject.statuses() = this["results"]!!.jsonArray.map { it.jsonObject["status"]!!.jsonPrimitive.content }

        var res = c.push(uid, sCh("2026-11-26T10:00:00Z", ""","locationId":"$loc""""), eCh("2026-11-26T10:00:00Z", ""","machineId":"$mid"""")).obj()
        assertEquals(listOf("applied", "applied"), res.statuses())
        // 옛 모양(키 없음) -> 유지
        res = c.push(uid, sCh("2026-11-26T10:01:00Z", ""","note":"n""""), eCh("2026-11-26T10:01:00Z", ""","note":"m"""")).obj()
        assertEquals(listOf("applied", "applied"), res.statuses())
        val s = c.getSession(uid, sid).obj()
        assertEquals(loc, s["locationId"]!!.jsonPrimitive.content)
        val e = s["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(mid, e["machineId"]!!.jsonPrimitive.content)
        assertEquals("기구A", e["machineName"]!!.jsonPrimitive.content)

        // pull 에 선택 필드
        val pulled = c.pull(uid, 0).obj()["changes"]!!.jsonArray.map { it.jsonObject }
        val sp = pulled.first { it["entity"]!!.jsonPrimitive.content == "workout_session" }["payload"]!!.jsonObject
        assertEquals(loc, sp["locationId"]!!.jsonPrimitive.content)
        val ep = pulled.first { it["entity"]!!.jsonPrimitive.content == "session_exercise" }["payload"]!!.jsonObject
        assertEquals(mid, ep["machineId"]!!.jsonPrimitive.content)
        assertEquals("기구A", ep["machineName"]!!.jsonPrimitive.content)

        // 남의 기구·장소 -> rejected(VALIDATION_FAILED), 값은 그대로
        val other = createUser()
        val oLoc = c.newLocation(other, "남의 곳")
        val oMid = c.newMachine(other, oLoc, """{"name":"남의 기구"}""")["id"]!!.jsonPrimitive.content
        res = c.push(uid, eCh("2026-11-26T10:02:00Z", ""","machineId":"$oMid""""), sCh("2026-11-26T10:02:00Z", ""","locationId":"$oLoc"""")).obj()
        assertEquals(listOf("rejected", "rejected"), res.statuses())
        assertEquals(listOf("VALIDATION_FAILED", "VALIDATION_FAILED"), res["results"]!!.jsonArray.map { it.jsonObject["code"]!!.jsonPrimitive.content })

        // 명시 null -> 지움
        res = c.push(uid, sCh("2026-11-26T10:03:00Z", ""","locationId":null"""), eCh("2026-11-26T10:03:00Z", ""","machineId":null,"machineName":null""")).obj()
        assertEquals(listOf("applied", "applied"), res.statuses())
        val s2 = c.getSession(uid, sid).obj()
        assertNull(s2["locationId"])
        assertNull(s2["exercises"]!!.jsonArray[0].jsonObject["machineId"])
        assertNull(s2["exercises"]!!.jsonArray[0].jsonObject["machineName"])
    }
}
