package com.fitlog.program.instance

import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals

/** contracts/v1.2/weight-unit.md 3절: 설정 단위가 LB 인 사용자의 계획은 lb 원판 기준 */
class WeightUnitApiTest {
    private suspend fun HttpClient.firstWeight(uid: UUID, programId: UUID): Double {
        val r = post("/v1/programs/$programId/preview") {
            auth(uid); jsonBody()
            setBody("""{"startDate":"2026-11-02","tz":"Asia/Seoul","skipPolicy":"SHIFT","tm":{"bench":80},"working":{"squat":61.23},"count":1}""")
        }
        assertEquals(HttpStatusCode.OK, r.status)
        val o = Json.parseToJsonElement(r.bodyAsText()).jsonObject
        val ex = o["workouts"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject
        return ex["sets"]!!.jsonArray[0].jsonObject["targetWeightKg"]!!.jsonPrimitive.content.toDouble()
    }

    @Test
    fun lb_user_gets_lb_friendly_planned_weight_and_kg_user_does_not() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val squat = com.fitlog.session.insertExercise(null, "BARBELL")
        val bench = com.fitlog.session.insertExercise(null, "DUMBBELL")
        val programId = insertProgram(null, testDefinition(squat, bench, false))
        val kgUser = createUser()
        val lbUser = createUser()
        assertEquals(HttpStatusCode.OK, c.put("/v1/me/settings") { auth(lbUser); jsonBody(); setBody("""{"exerciseUnits":{"$squat":"LB"}}""") }.status)
        // 61.23kg 는 약 135lb: lb 사용자는 그대로 61.23kg(135lb), kg 사용자는 2.5kg 배수 60kg
        assertEquals(61.23, c.firstWeight(lbUser, programId), 1e-9)
        assertEquals(60.0, c.firstWeight(kgUser, programId), 1e-9)
    }

    private suspend fun HttpClient.units(uid: UUID, body: String): Pair<HttpStatusCode, Map<String, String>> {
        val r = put("/v1/me/settings") { auth(uid); jsonBody(); setBody(body) }
        if (r.status != HttpStatusCode.OK) return r.status to emptyMap()
        val o = Json.parseToJsonElement(r.bodyAsText()).jsonObject["exerciseUnits"]!!.jsonObject
        return r.status to o.mapValues { it.value.jsonPrimitive.content }
    }

    @Test
    fun exercise_units_merge_patch() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val a = UUID.randomUUID().toString()
        val b = UUID.randomUUID().toString()
        assertEquals(emptyMap(), c.units(uid, """{"defaultRestSec":90}""").second)
        assertEquals(mapOf(a to "LB"), c.units(uid, """{"exerciseUnits":{"$a":"LB"}}""").second)
        assertEquals(mapOf(a to "LB", b to "KG"), c.units(uid, """{"exerciseUnits":{"$b":"KG"}}""").second)
        assertEquals(mapOf(a to "KG", b to "KG"), c.units(uid, """{"exerciseUnits":{"$a":"KG"}}""").second)
        assertEquals(mapOf(b to "KG"), c.units(uid, """{"exerciseUnits":{"$a":null}}""").second)
        assertEquals(HttpStatusCode.BadRequest, c.units(uid, """{"exerciseUnits":{"$a":"STONE"}}""").first)
        assertEquals(HttpStatusCode.BadRequest, c.units(uid, """{"exerciseUnits":{"not-a-uuid":"LB"}}""").first)
        assertEquals(mapOf(b to "KG"), c.units(uid, """{}""").second)
    }

    @Test
    fun min_plate_step_setting_roundtrip_and_validation() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        fun get() = Json.parseToJsonElement(kotlinx.coroutines.runBlocking { c.get("/v1/me/settings") { auth(uid) }.bodyAsText() }).jsonObject
        assertEquals(null, get()["minPlateStepKg"]?.takeIf { it !is kotlinx.serialization.json.JsonNull })
        for (v in listOf("0.5", "1", "1.25", "2.5", "5")) {
            val r = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"minPlateStepKg":$v}""") }
            assertEquals(HttpStatusCode.OK, r.status)
            assertEquals(v.toDouble(), Json.parseToJsonElement(r.bodyAsText()).jsonObject["minPlateStepKg"]!!.jsonPrimitive.content.toDouble())
            assertEquals(v.toDouble(), get()["minPlateStepKg"]!!.jsonPrimitive.content.toDouble())
        }
        for (v in listOf("3", "0", "-1", "10", "\"2.5\"")) {
            val r = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"minPlateStepKg":$v}""") }
            assertEquals(HttpStatusCode.BadRequest, r.status, v)
            assertEquals(true, r.bodyAsText().contains("VALIDATION_FAILED"))
        }
        // null 은 기본(2.5)으로 되돌림, 다른 필드 변경은 값을 건드리지 않음
        c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"minPlateStepKg":1}""") }
        c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"defaultRestSec":60}""") }
        assertEquals(1.0, get()["minPlateStepKg"]!!.jsonPrimitive.content.toDouble())
        c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"minPlateStepKg":null}""") }
        assertEquals(null, get()["minPlateStepKg"]?.takeIf { it !is kotlinx.serialization.json.JsonNull })
    }

    @Test
    fun running_instance_plan_follows_user_min_plate_step() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val squat = com.fitlog.session.insertExercise(null, "BARBELL")
        val bench = com.fitlog.session.insertExercise(null, "DUMBBELL")
        val def = testDefinition(squat, bench, false).copy(roundingKg = 1.0)
        val programId = insertProgram(null, def)
        val u = createUser()
        // 기본(2.5): working 61.23 → 2.5 배수(60.0), roundingKg 1 이어도 올림 단위는 사용자 최소 원판
        assertEquals(60.0, c.firstWeight(u, programId), 1e-9)
        // 최소 0.5 로 바꾸면 프로그램 단위(1)가 쓰여 61.0 (이미 시작된 인스턴스도 계산 시점에 따라감)
        assertEquals(HttpStatusCode.OK, c.put("/v1/me/settings") { auth(u); jsonBody(); setBody("""{"minPlateStepKg":0.5}""") }.status)
        assertEquals(61.0, c.firstWeight(u, programId), 1e-9)
    }
}
