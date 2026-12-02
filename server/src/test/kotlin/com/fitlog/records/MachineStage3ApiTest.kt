package com.fitlog.records

import com.fitlog.session.arr
import com.fitlog.session.change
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
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage3.md 1절(서버)과 4절 서버 행 */
class MachineStage3ApiTest {
    private class Gym(val loc: String, val machines: Map<String, String>)

    private suspend fun HttpClient.gym(uid: UUID, name: String, ex: UUID, vararg machines: String): Gym {
        val ms = machines.joinToString(",") { """{"name":"$it","exerciseIds":["$ex"]}""" }
        val r = post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"$name","machines":[$ms]}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val o = r.obj()
        return Gym(o["id"]!!.jsonPrimitive.content, o["machines"]!!.jsonArray.associate { it.jsonObject["name"]!!.jsonPrimitive.content to it.jsonObject["id"]!!.jsonPrimitive.content })
    }

    /** 한 종목 줄 JSON: machine 이 null 이면 키 자체를 안 넣는다(옛 앱) */
    private fun ex(exerciseId: UUID, machine: String?, vararg sets: Pair<Int, Int>, position: Int = 0): String {
        val ss = sets.mapIndexed { i, (w, r) ->
            """{"id":"${newId()}","position":$i,"isWarmup":false,"weightKg":$w,"reps":$r,"completedAt":"2026-11-24T10:05:00Z"}"""
        }
        val m = machine?.let { ""","machineId":"$it"""" } ?: ""
        return """{"id":"${newId()}","exerciseId":"$exerciseId","position":$position$m,"sets":[${ss.joinToString(",")}]}"""
    }

    private suspend fun HttpClient.session(uid: UUID, startedAt: String, vararg exercises: String): String {
        val id = newId()
        val done = startedAt.replace("T10:00", "T10:05")
        val body = """{"id":"$id","startedAt":"$startedAt","endedAt":"${startedAt.replace("T10", "T11")}","tz":"Asia/Seoul","exercises":[${exercises.joinToString(",") { it.replace("2026-11-24T10:05:00Z", done) }}]}"""
        val r = putSession(uid, id, body)
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return id
    }

    private suspend fun HttpClient.records(uid: UUID, ex: UUID, q: String = ""): JsonObject {
        val r = get("/v1/exercises/$ex/records$q") { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return r.obj()
    }

    private suspend fun HttpClient.progress(uid: UUID, ex: UUID, q: String = ""): JsonArray {
        val r = get("/v1/exercises/$ex/progress?from=2020-01-01T00:00:00Z&to=2030-01-01T00:00:00Z$q") { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return r.obj()["points"]!!.jsonArray
    }

    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]!!.jsonPrimitive.content.toDouble()

    @Test
    fun records_machines_filter_none_and_current_one_rm_unchanged() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG", "해머")
        val mag = g.machines.getValue("MAG"); val ham = g.machines.getValue("해머")
        c.session(uid, "2026-11-10T10:00:00Z", ex(lat, null, 50 to 10))              // 기구 없는 옛 기록
        c.session(uid, "2026-11-17T10:00:00Z", ex(lat, mag, 60 to 8))
        c.session(uid, "2026-11-24T10:00:00Z", ex(lat, ham, 75 to 8))
        val all = c.records(uid, lat)
        val machines = all["machines"]!!.jsonArray.map { it.jsonObject }
        assertEquals(3, machines.size)
        assertEquals(listOf("해머", "MAG", "기구 미지정"), machines.map { it.s("machineName") }, "lastAt 최근 순")
        val byName = machines.associateBy { it.s("machineName") }
        assertEquals(60.0, byName.getValue("MAG")["bestWeight"]!!.jsonObject.d("weightKg"))
        assertEquals(75.0, byName.getValue("해머")["bestWeight"]!!.jsonObject.d("weightKg"))
        assertEquals("짐박스", byName.getValue("MAG").s("locationName"))
        assertEquals(1, byName.getValue("MAG")["sessionCount"]!!.jsonPrimitive.content.toInt())
        assertNull(byName.getValue("기구 미지정")["machineId"])
        assertNull(byName.getValue("기구 미지정")["locationName"])
        assertNotNull(byName.getValue("MAG")["bestE1rm"])
        assertEquals(75.0, all["bestWeight"]!!.jsonObject.d("weightKg"))
        assertEquals(ham, all["bestWeight"]!!.jsonObject.s("machineId"))
        assertEquals("해머", all["bestWeight"]!!.jsonObject.s("machineName"))

        val magOnly = c.records(uid, lat, "?machineId=$mag")
        assertEquals(60.0, magOnly["bestWeight"]!!.jsonObject.d("weightKg"))
        assertEquals(60.0, magOnly["byReps"]!!.jsonArray.single().jsonObject["point"]!!.jsonObject.d("weightKg"))
        assertEquals(3, magOnly["machines"]!!.jsonArray.size, "machines 는 쿼리와 무관")
        val none = c.records(uid, lat, "?machineId=none")
        assertEquals(50.0, none["bestWeight"]!!.jsonObject.d("weightKg"))
        assertNull(none["bestWeight"]!!.jsonObject["machineId"])
        // 기구 기록이 하나도 없는 기구 id: 빈 결과
        val empty = c.records(uid, lat, "?machineId=${UUID.randomUUID()}")
        assertNull(empty["bestWeight"]); assertEquals(0, empty["byReps"]!!.jsonArray.size)
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/exercises/$lat/records?machineId=zzz") { auth(uid) }.status)

        // currentOneRm 은 기구와 무관(필터를 줘도, 1RM 에 기구를 붙여도 같다)
        val before = all["currentOneRm"]
        assertEquals(before, magOnly["currentOneRm"])
        val r = c.post("/v1/exercises/$lat/one-rm") { auth(uid); jsonBody(); setBody("""{"id":"${newId()}","weightKg":120,"measuredAt":"2026-11-25T00:00:00Z","machineId":"$mag"}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val after = c.records(uid, lat)
        assertEquals(120.0, after["currentOneRm"]!!.jsonObject.d("oneRmKg"))
        assertEquals("MEASURED", after["currentOneRm"]!!.jsonObject.s("source"))
        assertEquals("MAG", after["latestMeasured"]!!.jsonObject.s("machineName"))
    }

    @Test
    fun progress_points_per_session_and_machine_with_pr_per_machine() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG", "해머")
        val mag = g.machines.getValue("MAG"); val ham = g.machines.getValue("해머")
        // 한 세션에서 두 기구(남은 세트만 분리)
        c.session(uid, "2026-11-03T10:00:00Z", ex(lat, ham, 75 to 8, position = 0), ex(lat, mag, 55 to 8, position = 1))
        // 해머 75 다음 MAG 62: MAG 62 는 PR(같은 기구 기준), 해머 70 은 PR 아님
        c.session(uid, "2026-11-10T10:00:00Z", ex(lat, mag, 62 to 8))
        c.session(uid, "2026-11-17T10:00:00Z", ex(lat, ham, 70 to 8))
        val pts = c.progress(uid, lat).map { it.jsonObject }
        assertEquals(4, pts.size)
        assertEquals(listOf("해머", "MAG", "MAG", "해머"), pts.map { it.s("machineName") })
        assertEquals(pts[0].s("sessionId"), pts[1].s("sessionId"), "같은 세션 점 두 개")
        assertEquals(listOf(true, true, true, false), pts.map { it["isWeightPr"]!!.jsonPrimitive.content.toBoolean() })
        assertEquals(listOf(true, true, true, false), pts.map { it["isE1rmPr"]!!.jsonPrimitive.content.toBoolean() })
        // 필터
        val magPts = c.progress(uid, lat, "&machineId=$mag").map { it.jsonObject }
        assertEquals(listOf(55.0, 62.0), magPts.map { it.d("topWeightKg") })
        assertTrue(magPts.all { it.s("machineId") == mag })
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/exercises/$lat/progress?machineId=nope") { auth(uid) }.status)
    }

    @Test
    fun big3_without_machines_keeps_old_points_and_pr() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val sq = insertExercise(null, "BARBELL")
        c.session(uid, "2026-11-03T10:00:00Z", ex(sq, null, 100 to 5))
        c.session(uid, "2026-11-10T10:00:00Z", ex(sq, null, 90 to 5, 105 to 3))
        c.session(uid, "2026-11-17T10:00:00Z", ex(sq, null, 102 to 5))
        val pts = c.progress(uid, sq).map { it.jsonObject }
        assertEquals(3, pts.size, "세션당 점 하나")
        assertTrue(pts.all { it["machineId"] == null && it["machineName"] == null })
        assertEquals(listOf(true, true, false), pts.map { it["isWeightPr"]!!.jsonPrimitive.content.toBoolean() })
        val recs = c.records(uid, sq)
        assertEquals(1, recs["machines"]!!.jsonArray.size)
        assertEquals("기구 미지정", recs["machines"]!!.jsonArray[0].jsonObject.s("machineName"))
        assertEquals(105.0, recs["bestWeight"]!!.jsonObject.d("weightKg"))
    }

    @Test
    fun summary_pr_count_is_per_machine() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG", "해머")
        c.session(uid, "2026-11-23T10:00:00Z", ex(lat, g.machines.getValue("해머"), 75 to 8))
        c.session(uid, "2026-11-25T10:00:00Z", ex(lat, g.machines.getValue("MAG"), 62 to 8))
        val s = c.get("/v1/stats/summary?period=WEEK&date=2026-11-25&tz=Asia/Seoul") { auth(uid) }.obj()
        // 기구 묶음이 다르면 각각 첫 기록이 PR: 해머 75, MAG 62 → 2 (예전 규칙이면 1)
        assertEquals(2, s["prCount"]!!.jsonPrimitive.content.toInt())
    }

    @Test
    fun comparison_prefers_same_machine_else_flags_machine_differs() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG", "해머")
        val mag = g.machines.getValue("MAG"); val ham = g.machines.getValue("해머")
        val a = c.session(uid, "2026-11-03T10:00:00Z", ex(lat, mag, 60 to 8))
        val b = c.session(uid, "2026-11-10T10:00:00Z", ex(lat, ham, 75 to 8))
        val d = c.session(uid, "2026-11-17T10:00:00Z", ex(lat, mag, 62 to 8))
        // 지난번이 다른 기구: b(해머)의 직전은 a(MAG)뿐
        val cb = c.get("/v1/sessions/$b/comparison") { auth(uid) }.obj()["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(a, cb["previous"]!!.jsonObject.s("sessionId"))
        assertEquals(true, cb["machineDiffers"]!!.jsonPrimitive.content.toBoolean())
        assertEquals("MAG", cb.s("previousMachineName"))
        assertNull(cb["bestWeight"], "해머의 이전 기록 없음(PR 기준도 같은 기구)")
        // d(MAG): 직전 세션은 b(해머)지만 같은 기구 a 를 우선
        val cd = c.get("/v1/sessions/$d/comparison") { auth(uid) }.obj()["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(a, cd["previous"]!!.jsonObject.s("sessionId"))
        assertNull(cd["machineDiffers"]); assertNull(cd["previousMachineName"])
        assertEquals(60.0, cd["bestWeight"]!!.jsonObject.d("weightKg"))
        // 기구 없는 종목은 지금과 같다
        val sq = insertExercise(null, "BARBELL")
        val x = c.session(uid, "2026-11-20T10:00:00Z", ex(sq, null, 100 to 5))
        val y = c.session(uid, "2026-11-27T10:00:00Z", ex(sq, null, 105 to 5))
        val cy = c.get("/v1/sessions/$y/comparison") { auth(uid) }.obj()["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(x, cy["previous"]!!.jsonObject.s("sessionId"))
        assertNull(cy["machineDiffers"])
    }

    @Test
    fun one_rm_machine_post_preserve_clear_validate_and_deleted_machine() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG")
        val og = c.gym(other, "남의짐", lat, "남의기구")
        val mag = g.machines.getValue("MAG")
        val id = newId()
        fun body(extra: String, w: Int = 100) = """{"id":"$id","weightKg":$w,"measuredAt":"2026-11-25T00:00:00Z"$extra}"""
        suspend fun post(b: String) = c.post("/v1/exercises/$lat/one-rm") { auth(uid); jsonBody(); setBody(b) }
        suspend fun list() = c.get("/v1/exercises/$lat/one-rm") { auth(uid) }.arr()[0].jsonObject

        var r = post(body(""","machineId":"$mag""""))
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        assertEquals(mag, r.obj().s("machineId")); assertEquals("MAG", r.obj().s("machineName"))
        // 옛 앱 재전송(키 없음): 유지
        r = post(body("", 101))
        assertEquals(mag, r.obj().s("machineId"))
        assertEquals(101.0, r.obj().d("weightKg"))
        // 남의 기구·모르는 기구: 400 machineId
        for (bad in listOf(og.machines.getValue("남의기구"), UUID.randomUUID().toString())) {
            r = post(body(""","machineId":"$bad""""))
            assertEquals(HttpStatusCode.BadRequest, r.status, r.bodyAsText())
            assertEquals("machineId", r.obj()["error"]!!.jsonObject.s("field"))
        }
        assertEquals(mag, list().s("machineId"), "실패한 요청은 값을 바꾸지 않는다")
        // 삭제된 기구도 허용·이름 표시
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/${g.loc}") { auth(uid) }.status)
        r = post(body(""","machineId":"$mag"""", 102))
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        assertEquals("MAG", list().s("machineName"))
        // null: 지움
        r = post(body(""","machineId":null""", 103))
        assertNull(r.obj()["machineId"]); assertNull(r.obj()["machineName"])
        assertNull(list()["machineId"])
    }

    @Test
    fun one_rm_machine_sync_push_pull_preserve_and_clear() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG")
        val mag = g.machines.getValue("MAG")
        val id = newId()
        fun ch(at: String, extra: String, w: Int) =
            change("one_rm_measurement", id, "UPSERT", at, payload = """{"exerciseId":"$lat","weightKg":$w,"measuredAt":"2026-11-25T00:00:00Z"$extra}""")
        suspend fun pulled(): JsonObject = c.pull(uid, 0).obj()["changes"]!!.jsonArray.map { it.jsonObject }
            .last { it.s("entity") == "one_rm_measurement" && it.s("id") == id }["payload"]!!.jsonObject

        var r = c.push(uid, ch("2026-11-25T10:00:00Z", ""","machineId":"$mag"""", 100))
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        assertEquals(mag, pulled().s("machineId")); assertEquals("MAG", pulled().s("machineName"))
        // 옛 앱 push(키 없음): 유지
        c.push(uid, ch("2026-11-25T10:05:00Z", "", 101))
        assertEquals(mag, pulled().s("machineId")); assertEquals(101.0, pulled().d("weightKg"))
        // 모르는 기구: 400 payload.machineId
        r = c.push(uid, ch("2026-11-25T10:06:00Z", ""","machineId":"${UUID.randomUUID()}"""", 102))
        assertTrue(r.bodyAsText().contains("rejected") && r.bodyAsText().contains("VALIDATION_FAILED"), r.bodyAsText())
        assertEquals(mag, pulled().s("machineId"))
        // null: 지움
        c.push(uid, ch("2026-11-25T10:10:00Z", ""","machineId":null""", 103))
        assertNull(pulled()["machineId"])
    }

    @Test
    fun export_json_and_csv_carry_one_rm_machine() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lat = insertExercise(null, "MACHINE")
        val g = c.gym(uid, "짐박스", lat, "MAG")
        val mag = g.machines.getValue("MAG")
        c.post("/v1/exercises/$lat/one-rm") { auth(uid); jsonBody(); setBody("""{"id":"${newId()}","weightKg":100,"measuredAt":"2026-11-25T00:00:00Z","machineId":"$mag"}""") }
        c.post("/v1/exercises/$lat/one-rm") { auth(uid); jsonBody(); setBody("""{"id":"${newId()}","weightKg":90,"measuredAt":"2026-11-26T00:00:00Z"}""") }
        val j = c.get("/v1/export.json") { auth(uid) }.obj()["oneRmMeasurements"]!!.jsonArray.map { it.jsonObject }
        val m = j[0]["machine"]!!.jsonObject
        assertEquals(mag, m.s("id")); assertEquals("MAG", m.s("name"))
        assertNull(j[1]["machine"])
        val csv = c.get("/v1/export.csv?kind=one_rm") { auth(uid) }.bodyAsText().removePrefix("﻿").trim().lines()
        assertTrue(csv[0].endsWith(",note,machine"), csv[0])
        assertTrue(csv[1].endsWith(",MAG"), csv[1])
        assertFalse(csv[2].endsWith("MAG"))
    }
}
