package com.fitlog.records

import com.fitlog.core.Exercises
import com.fitlog.core.Times
import com.fitlog.session.exJson
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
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
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** contracts/v1.2/start-weight-inference.md 1~3절: 형제·역방향 유추와 기준 종목 후보 */
class InferenceApiTest {
    private fun builtin(xx: String) = UUID.fromString("019b76da-4000-7000-8000-0000000000$xx")

    private val squat = Big3.SQUAT
    private val bench = Big3.BENCH
    private val dbRearDeltFly = builtin("18")
    private val legPress = builtin("25")
    private val latPulldown = builtin("28")
    private val cableRow = builtin("29")
    private val chestPress = builtin("2b")
    private val facePull = builtin("2e")
    private val reversePecDeck = builtin("34")

    private fun ago(days: Long) = Instant.now().minus(days, ChronoUnit.DAYS).truncatedTo(ChronoUnit.SECONDS).toString()

    private suspend fun HttpClient.oneRm(uid: UUID, ex: UUID, w: String, daysAgo: Long = 1) {
        val r = post("/v1/exercises/$ex/one-rm") {
            auth(uid); jsonBody(); setBody("""{"id":"${newId()}","weightKg":$w,"measuredAt":"${ago(daysAgo)}"}""")
        }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
    }

    private suspend fun HttpClient.doneSession(uid: UUID, ex: UUID, w: String, reps: String, daysAgo: Long) {
        val sid = newId()
        val at = ago(daysAgo)
        val set = setJson(position = 0, weightKg = w, reps = reps, completed = false, extra = """"completedAt":"$at"""")
        val res = putSession(uid, sid, sessionJson(id = sid, startedAt = at, endedAt = at, exercises = listOf(exJson(exerciseId = ex, sets = listOf(set)))))
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
    }

    private suspend fun HttpClient.current(uid: UUID, ex: UUID): JsonObject? =
        Json.parseToJsonElement(get("/v1/exercises/$ex/records") { auth(uid) }.bodyAsText()).jsonObject["currentOneRm"]?.jsonObject

    private suspend fun HttpClient.candidates(uid: UUID, ex: UUID): List<JsonObject> {
        val r = get("/v1/exercises/$ex/inference-candidates") { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return Json.parseToJsonElement(r.bodyAsText()).jsonArray.map { it.jsonObject }
    }

    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]!!.jsonPrimitive.double

    private fun assertInferred(cur: JsonObject?, kg: Double, from: UUID, ratio: Double) {
        assertEquals("INFERRED", cur!!.s("source"))
        assertEquals("LOW", cur.s("confidence"))
        assertEquals(from.toString(), cur.s("inferredFrom"))
        assertEquals(ratio, cur.d("inferenceRatio"))
        assertEquals(kg, cur.d("oneRmKg"))
    }

    @Test
    fun migration_fills_ratios_for_built_in_exercises() = fitlogTest {
        startApplication()
        transaction {
            val rows = Exercises.selectAll().where { Exercises.ownerId.isNull() and Exercises.inferenceBaseExerciseId.isNotNull() }
                .associate { it[Exercises.id] to (it[Exercises.inferenceBaseExerciseId] to it[Exercises.inferenceRatio]!!.toDouble()) }
            assertEquals(54, rows.size)
            assertEquals(bench to 0.75, rows[latPulldown])
            assertEquals(squat to 1.5, rows[legPress])
            assertEquals(bench to 0.3, rows[facePull])
            assertNull(rows[builtin("39")])
            assertNull(rows[builtin("3b")])
        }
    }

    @Test
    fun sibling_inference_is_replaced_by_the_base_value_when_present() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertNull(c.current(uid, facePull))
        c.doneSession(uid, latPulldown, "50", "5", 3)
        val pulldown = c.current(uid, latPulldown)!!.d("oneRmKg")
        val expected = Math.round(pulldown * 0.4 * 100) / 100.0
        assertInferred(c.current(uid, facePull), expected, latPulldown, 0.4)
        c.oneRm(uid, bench, "100")
        assertInferred(c.current(uid, facePull), 30.0, bench, 0.3)
    }

    @Test
    fun sibling_choice_prefers_muscle_then_type_then_recent_date() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        // 주동근·종류가 같은 형제가 없으면 최근 값(추정은 근거 세트 날짜)
        c.oneRm(uid, latPulldown, "60", 20)
        c.doneSession(uid, cableRow, "50", "5", 5)
        assertEquals(cableRow.toString(), c.current(uid, facePull)!!.s("inferredFrom"))
        // 주동근이 같으면 더 오래돼도 이긴다(종류는 다름)
        c.oneRm(uid, dbRearDeltFly, "9", 60)
        assertInferred(c.current(uid, facePull), 30.0, dbRearDeltFly, 3.333)
        // 주동근이 같은 것끼리는 종류가 같은 쪽
        c.oneRm(uid, reversePecDeck, "35", 90)
        assertInferred(c.current(uid, facePull), 30.0, reversePecDeck, 0.857)
    }

    @Test
    fun base_lift_is_inferred_in_reverse_from_its_variations() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.oneRm(uid, latPulldown, "60")
        assertInferred(c.current(uid, bench), 80.0, latPulldown, 1.333)
        c.oneRm(uid, chestPress, "90", 30)
        assertInferred(c.current(uid, bench), 100.0, chestPress, 1.111)
        assertNull(c.current(uid, squat))
        c.oneRm(uid, legPress, "150")
        assertInferred(c.current(uid, squat), 100.0, legPress, 0.667)
        // 근력 요약은 유추를 쓰지 않는다
        val summary = Json.parseToJsonElement(c.get("/v1/me/strength-summary") { auth(uid) }.bodyAsText()).jsonObject
        assertNull(summary["lifts"]!!.jsonArray[1].jsonObject["oneRmKg"])
    }

    @Test
    fun assisted_exercises_are_neither_source_nor_target_and_custom_exercises_are_not_inferred() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.oneRm(uid, latPulldown, "60")
        val custom = insertExercise(uid, "BARBELL")
        assertNull(c.current(uid, custom))
        val put = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"exerciseWeightMeanings":{"$latPulldown":"ASSISTED"}}""") }
        assertEquals(HttpStatusCode.OK, put.status, put.bodyAsText())
        assertNull(c.current(uid, facePull))
        assertNull(c.current(uid, bench))
        assertNull(c.current(uid, latPulldown))
        assertEquals(emptyList(), c.candidates(uid, facePull))
        c.oneRm(uid, bench, "100")
        assertNull(c.current(uid, latPulldown))
    }

    @Test
    fun candidates_list_own_values_with_suggested_ratios_in_order() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(emptyList(), c.candidates(uid, facePull))
        val custom = insertExercise(uid, "BARBELL")
        val deleted = insertExercise(uid, "BARBELL")
        c.oneRm(uid, facePull, "30") // 대상 자신은 빠진다
        c.oneRm(uid, squat, "140")
        c.oneRm(uid, custom, "50")
        c.oneRm(uid, deleted, "70")
        c.oneRm(uid, bench, "100")
        c.doneSession(uid, latPulldown, "60", "5", 3)
        c.oneRm(uid, reversePecDeck, "35")
        transaction { Exercises.update({ Exercises.id eq deleted }) { it[deletedAt] = Times.now() } }

        val list = c.candidates(uid, facePull)
        // 비율 있는 것 먼저(주동근 같은 것 → 무게 큰 순), 그다음 비율 없는 것
        assertEquals(listOf(reversePecDeck, bench, latPulldown, squat, custom).map { it.toString() }, list.map { it.s("exerciseId") })
        assertEquals(0.857, list[0].d("suggestedRatio")) // 같은 기준
        assertEquals(0.3, list[1].d("suggestedRatio")) // 이 종목이 대상의 기준
        assertEquals(0.4, list[2].d("suggestedRatio"))
        assertEquals("ESTIMATED", list[2].s("oneRmSource"))
        assertEquals("MEASURED", list[1].s("oneRmSource"))
        assertEquals(100.0, list[1].d("oneRmKg"))
        assertNull(list[3]["suggestedRatio"])
        assertNull(list[4]["suggestedRatio"])

        // 대상이 이 종목의 기준이면 1/rS. 유추 값(벤치 외)은 후보가 아니다
        val forBench = c.candidates(uid, bench).associateBy { it.s("exerciseId") }
        assertEquals(1.333, forBench.getValue(latPulldown.toString()).d("suggestedRatio"))
        assertEquals(setOf(facePull, squat, custom, latPulldown, reversePecDeck).map { it.toString() }.toSet(), forBench.keys)
    }

    @Test
    fun ratios_more_than_four_times_apart_are_not_used_automatically() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val lateralRaise = builtin("17") // 0.100, 랫 풀다운(0.750)과 7.5배 차이
        c.oneRm(uid, lateralRaise, "10")
        assertNull(c.current(uid, latPulldown))
        assertNull(c.current(uid, bench)) // 1 / 0.100 = 10배
        // 직접 고르는 후보에는 나오지만 비율 제안은 없다
        val cand = c.candidates(uid, latPulldown).single()
        assertEquals(lateralRaise.toString(), cand.s("exerciseId"))
        assertNull(cand["suggestedRatio"])
    }

    @Test
    fun high_rep_only_logs_still_give_a_low_confidence_estimate() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        // 2026-12-28 신고: 한 적 있는 운동인데 1RM 추천이 안 뜸. 12회·15회 세트만 있는 종목(10회 초과는 엔진 추정 대상이 아님)
        c.doneSession(uid, facePull, "20", "15", 5)
        val cur = c.current(uid, facePull)!!
        assertEquals("ESTIMATED", cur.s("source"))
        assertEquals("LOW", cur.s("confidence"))
        assertEquals(30.0, cur.d("oneRmKg")) // Epley 20 × (1 + 15/30)
        // 10회 이하 세트가 생기면 그쪽이 우선
        c.doneSession(uid, facePull, "22.5", "8", 2)
        assertEquals(28.5, c.current(uid, facePull)!!.d("oneRmKg"))
    }

    @Test
    fun logs_older_than_ninety_days_still_give_a_low_confidence_estimate() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.doneSession(uid, latPulldown, "50", "5", 200)
        c.doneSession(uid, latPulldown, "60", "5", 400) // 마지막으로 한 날 기준 90일 밖이라 쓰지 않는다
        val cur = c.current(uid, latPulldown)!!
        assertEquals("ESTIMATED", cur.s("source"))
        assertEquals("LOW", cur.s("confidence"))
        assertEquals(58.33, cur.d("oneRmKg"))
        assertEquals(200.0, cur.d("ageDays"))
    }

    @Test
    fun candidates_require_a_visible_target() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val theirs = insertExercise(createUser(), "BARBELL")
        for (id in listOf(theirs.toString(), newId())) {
            assertEquals(HttpStatusCode.NotFound, c.get("/v1/exercises/$id/inference-candidates") { auth(uid) }.status)
        }
        assertEquals(HttpStatusCode.Unauthorized, c.get("/v1/exercises/$bench/inference-candidates").status)
    }
}
