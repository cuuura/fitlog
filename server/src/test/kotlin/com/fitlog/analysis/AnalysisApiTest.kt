package com.fitlog.analysis

import com.fitlog.core.ChangeSeq
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.records.Big3
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** contracts/v1.5/analysis.md 라우트 테스트: 인증·모양·검증·목표 CRUD·시드 데이터 */
class AnalysisApiTest {
    private val seoul = ZoneId.of("Asia/Seoul")

    private class S(
        val w: String? = null, val reps: Int = 5, val rpe: String? = null, val tReps: Int? = null, val tW: String? = null,
        val warmup: Boolean = false, val setType: String = "NORMAL",
    )

    private class E(val id: UUID, val sets: List<S>)

    /** 세션 하나를 DB 에 직접 만든다(RPE·목표·컨디션·인스턴스 포함) */
    private fun seed(
        uid: UUID, startedAt: Instant, vararg ex: E, instance: UUID? = null, planSeq: Int? = null, readiness: Int? = null,
    ): UUID {
        val sid = Ids.newId()
        transaction {
            WorkoutSessions.insert {
                it[id] = sid
                it[userId] = uid
                it[WorkoutSessions.startedAt] = startedAt
                it[endedAt] = startedAt.plusSeconds(3600)
                it[tz] = "Asia/Seoul"
                it[sourceCol] = "APP"
                it[createdAt] = Times.now()
                it[updatedAt] = Times.now()
                it[serverSeq] = ChangeSeq.next
                it[programInstanceId] = instance
                it[WorkoutSessions.planSeq] = planSeq
                if (readiness != null) {
                    it[readinessSleep] = readiness.toShort()
                    it[readinessEnergy] = readiness.toShort()
                    it[readinessSoreness] = readiness.toShort()
                }
            }
            ex.forEachIndexed { ei, e ->
                val seId = Ids.newId()
                SessionExercises.insert {
                    it[id] = seId
                    it[sessionId] = sid
                    it[exerciseId] = e.id
                    it[position] = ei
                    it[updatedAt] = Times.now()
                    it[serverSeq] = ChangeSeq.next
                }
                e.sets.forEachIndexed { si, st ->
                    WorkoutSets.insert {
                        it[id] = Ids.newId()
                        it[sessionExerciseId] = seId
                        it[position] = si
                        it[isWarmup] = st.warmup
                        it[weightKg] = st.w?.let(::BigDecimal)
                        it[reps] = st.reps
                        it[rpe] = st.rpe?.let(::BigDecimal)
                        it[targetReps] = st.tReps
                        it[targetWeightKg] = st.tW?.let(::BigDecimal)
                        it[setType] = st.setType
                        it[completedAt] = startedAt.plusSeconds(600L + si)
                        it[updatedAt] = Times.now()
                        it[serverSeq] = ChangeSeq.next
                    }
                }
            }
        }
        return sid
    }

    private fun ago(days: Long, hours: Long = 0): Instant = Instant.now().minus(days, ChronoUnit.DAYS).minus(hours, ChronoUnit.HOURS)

    private suspend fun HttpClient.getJson(uid: UUID, path: String): JsonObject {
        val res = get(path) { auth(uid) }
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        return res.json()
    }

    private suspend fun HttpClient.putGoal(uid: UUID, body: String): HttpResponse = put("/v1/analysis/goals") { auth(uid); jsonBody(); setBody(body) }

    private val paths = listOf(
        "/v1/analysis/dashboard", "/v1/analysis/plateau", "/v1/analysis/balance", "/v1/analysis/intensity", "/v1/analysis/program-review",
        "/v1/analysis/goals", "/v1/analysis/goal-forecast", "/v1/analysis/success-patterns", "/v1/analysis/muscle-fatigue",
    )

    @Test
    fun every_analysis_endpoint_requires_authentication() = fitlogTest {
        startApplication()
        val c = jsonClient()
        for (p in paths) assertEquals(HttpStatusCode.Unauthorized, c.get(p).status, p)
        assertEquals(HttpStatusCode.Unauthorized, c.put("/v1/analysis/goals") { jsonBody(); setBody("""{"type":"BIG3_TOTAL","targetKg":400}""") }.status)
        assertEquals(HttpStatusCode.Unauthorized, c.delete("/v1/analysis/goals?type=BIG3_TOTAL").status)
    }

    @Test
    fun empty_user_gets_well_formed_empty_responses() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val d = c.getJson(uid, "/v1/analysis/dashboard")
        assertEquals(12, d["weeks"]!!.jsonPrimitive.int)
        assertEquals(
            listOf("STRENGTH_TREND", "PLATEAU", "GOAL_FORECAST", "MUSCLE_FATIGUE", "INTENSITY", "BALANCE", "BODY", "SUCCESS_PATTERNS", "PROGRAM_REVIEW"),
            d["tiles"]!!.jsonArray.map { it.jsonObject["key"]!!.jsonPrimitive.content },
        )
        assertEquals(
            listOf("STRENGTH", "STRENGTH", "STRENGTH", "RECOVERY", "RECOVERY", "BALANCE", "BALANCE", "HABIT", "HABIT"),
            d["tiles"]!!.jsonArray.map { it.jsonObject["group"]!!.jsonPrimitive.content },
        )
        assertTrue(d["tiles"]!!.jsonArray.all { !it.jsonObject["warn"]!!.jsonPrimitive.boolean })
        assertEquals(0, c.getJson(uid, "/v1/analysis/plateau")["exercises"]!!.jsonArray.size)
        val b = c.getJson(uid, "/v1/analysis/balance")
        assertEquals(6, b["ratios"]!!.jsonArray.size)
        assertTrue(b["ratios"]!!.jsonArray.all { it.jsonObject["status"]!!.jsonPrimitive.content == "NO_DATA" })
        assertEquals(0, b["suggestions"]!!.jsonArray.size)
        val i = c.getJson(uid, "/v1/analysis/intensity")
        assertEquals(12, i["weeks"]!!.jsonArray.size)
        assertEquals(4, i["bucketEdges"]!!.jsonArray.size)
        assertEquals(0, c.getJson(uid, "/v1/analysis/program-review")["programs"]!!.jsonArray.size)
        assertEquals(0, c.getJson(uid, "/v1/analysis/goals")["goals"]!!.jsonArray.size)
        assertEquals(0, c.getJson(uid, "/v1/analysis/goal-forecast")["goals"]!!.jsonArray.size)
        val sp = c.getJson(uid, "/v1/analysis/success-patterns")
        assertEquals(0, sp["overall"]!!.jsonObject["sets"]!!.jsonPrimitive.int)
        val mf = c.getJson(uid, "/v1/analysis/muscle-fatigue")
        assertEquals(0, mf["muscles"]!!.jsonArray.size)
        assertEquals(0, mf["upcomingConflicts"]!!.jsonArray.size)
        assertEquals(48, mf["model"]!!.jsonObject["halfLifeHours"]!!.jsonObject["LARGE"]!!.jsonPrimitive.int)
    }

    @Test
    fun weeks_parameters_are_validated_per_endpoint() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bad = listOf(
            "/v1/analysis/dashboard?weeks=3", "/v1/analysis/dashboard?weeks=27", "/v1/analysis/plateau?weeks=7", "/v1/analysis/plateau?weeks=27",
            "/v1/analysis/balance?weeks=0", "/v1/analysis/balance?weeks=13", "/v1/analysis/intensity?weeks=3", "/v1/analysis/success-patterns?weeks=53",
            "/v1/analysis/success-patterns?weeks=abc", "/v1/analysis/program-review?limit=0", "/v1/analysis/program-review?limit=51",
        )
        for (p in bad) {
            val res = c.get(p) { auth(uid) }
            assertEquals(HttpStatusCode.BadRequest, res.status, p)
            assertEquals("VALIDATION_FAILED", res.json()["error"]!!.jsonObject["code"]!!.jsonPrimitive.content, p)
        }
        for (p in listOf("/v1/analysis/dashboard?weeks=4", "/v1/analysis/plateau?weeks=8", "/v1/analysis/balance?weeks=12", "/v1/analysis/success-patterns?weeks=52", "/v1/analysis/intensity?weeks=26")) {
            assertEquals(HttpStatusCode.OK, c.get(p) { auth(uid) }.status, p)
        }
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/analysis/plateau?tz=Mars/Base") { auth(uid) }.status)
    }

    // ------------------------------------------------------------ 목표

    @Test
    fun goal_crud_upsert_validation_and_isolation() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val bench = Big3.BENCH
        val res = c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$bench","targetKg":110}""")
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        val g = res.json()
        assertEquals("EXERCISE:$bench", g["key"]!!.jsonPrimitive.content)
        assertEquals(110.0, g["targetKg"]!!.jsonPrimitive.double)
        assertNotNull(g["nameKo"])
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"BIG3_TOTAL","targetKg":450}""").status)
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"BODY_WEIGHT","targetKg":75}""").status)
        // 같은 키는 덮어쓴다
        val again = c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$bench","targetKg":115}""").json()
        assertEquals(115.0, again["targetKg"]!!.jsonPrimitive.double)
        val list = c.getJson(uid, "/v1/analysis/goals")["goals"]!!.jsonArray
        assertEquals(listOf("EXERCISE:$bench", "BIG3_TOTAL", "BODY_WEIGHT"), list.map { it.jsonObject["key"]!!.jsonPrimitive.content })
        assertEquals(0, c.getJson(other, "/v1/analysis/goals")["goals"]!!.jsonArray.size)

        // 검증
        for (body in listOf(
            """{"type":"NOPE","targetKg":100}""",
            """{"type":"EXERCISE","targetKg":100}""",
            """{"type":"EXERCISE","exerciseId":"not-a-uuid","targetKg":100}""",
            """{"type":"BIG3_TOTAL","exerciseId":"$bench","targetKg":400}""",
            """{"type":"BIG3_TOTAL","targetKg":0}""",
            """{"type":"BIG3_TOTAL","targetKg":1501}""",
            """{"type":"BODY_WEIGHT","targetKg":10}""",
            """{"type":"BODY_WEIGHT","targetKg":401}""",
        )) assertEquals(HttpStatusCode.BadRequest, c.putGoal(uid, body).status, body)
        // 남의 종목, 없는 종목은 404
        val foreign = seedExercise(other, "CHEST")
        assertEquals(HttpStatusCode.NotFound, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$foreign","targetKg":100}""").status)
        assertEquals(HttpStatusCode.NotFound, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"${Ids.newId()}","targetKg":100}""").status)

        // 삭제
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/analysis/goals?type=EXERCISE&exerciseId=$bench") { auth(uid) }.status)
        assertEquals(HttpStatusCode.NotFound, c.delete("/v1/analysis/goals?type=EXERCISE&exerciseId=$bench") { auth(uid) }.status)
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/analysis/goals?type=BIG3_TOTAL") { auth(uid) }.status)
        assertEquals(HttpStatusCode.BadRequest, c.delete("/v1/analysis/goals") { auth(uid) }.status)
        assertEquals(listOf("BODY_WEIGHT"), c.getJson(uid, "/v1/analysis/goals")["goals"]!!.jsonArray.map { it.jsonObject["key"]!!.jsonPrimitive.content })
    }

    @Test
    fun goal_limit_is_twenty_per_user() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val first = seedExercise(uid, "CHEST")
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$first","targetKg":100}""").status)
        repeat(19) {
            val ex = seedExercise(uid, "CHEST")
            assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$ex","targetKg":100}""").status)
        }
        val extra = seedExercise(uid, "CHEST")
        assertEquals(HttpStatusCode.BadRequest, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$extra","targetKg":100}""").status)
        // 이미 있는 목표를 덮어쓰는 건 한도와 무관
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$first","targetKg":120}""").status)
    }

    @Test
    fun goals_are_deleted_with_the_account() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"BIG3_TOTAL","targetKg":450}""").status)
        assertEquals(1L, transaction { AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.userId eq uid }.count() })
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/me") { auth(uid) }.status)
        assertEquals(0L, transaction { AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.userId eq uid }.count() })
    }

    @Test
    fun goal_forecast_uses_weekly_e1rm_trend_and_start_kg_is_recorded() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bench = Big3.BENCH
        // 최근 8주(현재 주 제외): 주 1회 1렙 세트, 매주 +1kg (오래된 주 100 → 최근 107)
        for (i in 0 until 8) seed(uid, ago(7L * (8 - i) + 1), E(bench, listOf(S(w = "${100 + i}", reps = 1))))
        val g = c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$bench","targetKg":115}""").json()
        assertNotNull(g["startKg"])
        val f = c.getJson(uid, "/v1/analysis/goal-forecast")["goals"]!!.jsonArray.single().jsonObject
        assertEquals("ON_TRACK", f["status"]!!.jsonPrimitive.content)
        assertTrue(f["slopeKgPerWeek"]!!.jsonPrimitive.double in 0.8..1.2, f.toString())
        val predicted = LocalDate.parse(f["predictedDate"]!!.jsonPrimitive.content)
        assertTrue(predicted.isAfter(LocalDate.now(seoul)))
        assertEquals(9, f["series"]!!.jsonArray.size)
        // 목표를 이미 넘었으면 REACHED
        c.putGoal(uid, """{"type":"EXERCISE","exerciseId":"$bench","targetKg":100}""")
        assertEquals("REACHED", c.getJson(uid, "/v1/analysis/goal-forecast")["goals"]!!.jsonArray.single().jsonObject["status"]!!.jsonPrimitive.content)
    }

    @Test
    fun body_weight_goal_forecasts_downward_trend() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        for (i in 0 until 8) seedBodyWeight(uid, ago(7L * (8 - i) + 1), "${80.0 - 0.4 * i}")
        assertEquals(HttpStatusCode.OK, c.putGoal(uid, """{"type":"BODY_WEIGHT","targetKg":75}""").status)
        val f = c.getJson(uid, "/v1/analysis/goal-forecast")["goals"]!!.jsonArray.single().jsonObject
        assertEquals("BODY_WEIGHT", f["type"]!!.jsonPrimitive.content)
        assertEquals("ON_TRACK", f["status"]!!.jsonPrimitive.content)
        assertTrue(f["slopeKgPerWeek"]!!.jsonPrimitive.double < 0)
    }

    // ------------------------------------------------------------ 정체·강도·균형

    @Test
    fun plateau_reports_stalled_exercise_and_is_independent_of_display_units() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bench = Big3.BENCH
        // 끝난 7주 동안 같은 무게 (주 1회)
        for (i in 1..7) seed(uid, ago(7L * i + 1), E(bench, listOf(S(w = "100", reps = 1))))
        val before = c.getJson(uid, "/v1/analysis/plateau")["exercises"]!!.jsonArray.single().jsonObject
        assertEquals("STALLED", before["status"]!!.jsonPrimitive.content)
        assertEquals(bench.toString(), before["exerciseId"]!!.jsonPrimitive.content)
        assertEquals(8, before["series"]!!.jsonArray.size)
        // 종목 표시 단위를 LB 로 바꿔도 값은 kg 그대로
        val put = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"exerciseUnits":{"$bench":"LB"}}""") }
        assertEquals(HttpStatusCode.OK, put.status, put.bodyAsText())
        val after = c.getJson(uid, "/v1/analysis/plateau")["exercises"]!!.jsonArray.single().jsonObject
        assertEquals(before["bestE1rmKg"], after["bestE1rmKg"])
        assertEquals(100.0, after["bestE1rmKg"]!!.jsonPrimitive.double)
        val tile = c.getJson(uid, "/v1/analysis/dashboard")["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "PLATEAU" }.jsonObject
        assertTrue(tile["warn"]!!.jsonPrimitive.boolean)
        assertEquals(1, tile["count"]!!.jsonPrimitive.int)
        assertEquals("PLATEAU_FOUND", tile["reason"]!!.jsonPrimitive.content)
    }

    @Test
    fun intensity_buckets_sets_by_percent_of_best_e1rm_and_skips_warmups() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bench = Big3.BENCH
        seed(uid, ago(2), E(bench, listOf(S("100", 1), S("50", 1), S("60", 1), S("95", 1), S("30", 1, warmup = true), S(null, 5))))
        val weeks = c.getJson(uid, "/v1/analysis/intensity")["weeks"]!!.jsonArray
        val total = weeks.sumOf { it.jsonObject["total"]!!.jsonPrimitive.int }
        assertEquals(4, total) // 워밍업·무게 없는 세트 제외
        val buckets = (0..4).map { b -> weeks.sumOf { it.jsonObject["buckets"]!!.jsonArray[b].jsonPrimitive.int } }
        assertEquals(listOf(1, 1, 0, 0, 2), buckets)
        assertEquals(12, weeks.size)
    }

    @Test
    fun balance_flags_missing_pull_volume_and_suggests_pulling_accessories() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val chest = seedExercise(uid, "CHEST", listOf("TRICEPS"))
        seed(uid, ago(1), E(chest, List(16) { S("60", 8) }))
        val b = c.getJson(uid, "/v1/analysis/balance")
        val pp = b["ratios"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "PUSH_PULL" }.jsonObject
        assertEquals("LOW", pp["status"]!!.jsonPrimitive.content)
        assertEquals(0.0, pp["value"]!!.jsonPrimitive.double)
        assertEquals(1.0, pp["rangeMin"]!!.jsonPrimitive.double)
        val sug = b["suggestions"]!!.jsonArray
        assertTrue(sug.isNotEmpty())
        assertTrue(sug.all { it.jsonObject["muscle"]!!.jsonPrimitive.content in PULL_MUSCLES })
        assertTrue(sug.size <= 5)
        val tile = c.getJson(uid, "/v1/analysis/dashboard")["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "BALANCE" }.jsonObject
        assertTrue(tile["warn"]!!.jsonPrimitive.boolean)
    }

    // ------------------------------------------------------------ 성공 패턴, 프로그램 회고

    @Test
    fun success_patterns_group_by_rest_days_and_readiness() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = seedExercise(uid, "CHEST")
        // 첫 세션(기준) → 이틀 뒤(쉰 1일) 12세트 중 9 성공, 컨디션 4
        seed(uid, ago(10), E(ex, listOf(S("60", 5, tReps = 5, tW = "60"))))
        seed(uid, ago(8), E(ex, List(12) { S("60", if (it < 9) 5 else 3, tReps = 5, tW = "60") }), readiness = 4)
        val p = c.getJson(uid, "/v1/analysis/success-patterns")
        assertEquals(13, p["overall"]!!.jsonObject["sets"]!!.jsonPrimitive.int)
        assertEquals(10, p["overall"]!!.jsonObject["successes"]!!.jsonPrimitive.int)
        val rest = p["restDays"]!!.jsonArray.single().jsonObject
        assertEquals("1", rest["bucket"]!!.jsonPrimitive.content)
        assertEquals(12, rest["sets"]!!.jsonPrimitive.int)
        assertEquals(0.75, rest["rate"]!!.jsonPrimitive.double)
        assertEquals(listOf("HIGH"), p["readiness"]!!.jsonArray.map { it.jsonObject["bucket"]!!.jsonPrimitive.content })
        assertEquals(1, p["exercises"]!!.jsonArray.size)
        assertEquals(5, p["minSamples"]!!.jsonObject["cell"]!!.jsonPrimitive.int)
    }

    private suspend fun HttpClient.startStronglifts(uid: UUID): UUID {
        val id = Ids.newId()
        val res = post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$id","programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","startDate":"${LocalDate.now(seoul).minusDays(30)}","tz":"Asia/Seoul",""" +
                    """"tm":{},"working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
            )
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
        return id
    }

    @Test
    fun program_review_reports_attendance_success_and_most_failed_exercise() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val squat = Big3.SQUAT
        // 3회차 완료: 스쿼트 5×5 목표 100kg, 둘째 회차는 실패 세트 포함
        for (n in 1..3) {
            val sets = List(5) { i -> S("100", if (n == 2 && i >= 2) 3 else 5, tReps = 5, tW = "100") }
            seed(uid, ago(30L - 3 * n), E(squat, sets), instance = inst, planSeq = n)
        }
        val r = c.getJson(uid, "/v1/analysis/program-review")
        val p = r["programs"]!!.jsonArray.single().jsonObject
        assertEquals(inst.toString(), p["instanceId"]!!.jsonPrimitive.content)
        assertEquals("ACTIVE", p["status"]!!.jsonPrimitive.content)
        assertEquals(3, p["attendance"]!!.jsonObject["completed"]!!.jsonPrimitive.int)
        assertTrue(p["attendance"]!!.jsonObject["planned"]!!.jsonPrimitive.int >= 3)
        assertEquals(15, p["setSuccess"]!!.jsonObject["sets"]!!.jsonPrimitive.int)
        assertEquals(12, p["setSuccess"]!!.jsonObject["successes"]!!.jsonPrimitive.int)
        assertEquals(squat.toString(), p["mostFailedExercise"]!!.jsonObject["exerciseId"]!!.jsonPrimitive.content)
        assertEquals(0.8, p["mostFailedExercise"]!!.jsonObject["successRate"]!!.jsonPrimitive.double)
        assertNotNull(p["endFatigue"])
        assertTrue(p["weeks"]!!.jsonPrimitive.int >= 5)
        assertNotNull(r["highlights"]!!.jsonObject["mostFailedExercise"])
        val tile = c.getJson(uid, "/v1/analysis/dashboard")["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "PROGRAM_REVIEW" }.jsonObject
        assertEquals("ACTIVE", tile["status"]!!.jsonPrimitive.content)
        assertEquals(1, tile["count"]!!.jsonPrimitive.int)
    }

    // ------------------------------------------------------------ 부위 피로도 + 충돌

    private fun scheduled(uid: UUID, date: LocalDate, title: String, exercise: UUID, skipped: Boolean = false): UUID {
        val id = Ids.newId()
        transaction {
            ScheduledWorkouts.insert {
                it[ScheduledWorkouts.id] = id
                it[userId] = uid
                it[plannedDate] = date
                it[ScheduledWorkouts.title] = title
                it[items] = """[{"exerciseId":"$exercise","sets":[{"targetWeightKg":60,"targetReps":8}]}]"""
                it[skippedAt] = if (skipped) Times.now() else null
                it[sourceCol] = "APP"
                it[createdAt] = Times.now()
                it[updatedAt] = Times.now()
                it[serverSeq] = ChangeSeq.next
            }
        }
        return id
    }

    @Test
    fun muscle_fatigue_scores_recent_sets_and_flags_scheduled_conflicts() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val chest = seedExercise(uid, "CHEST", listOf("TRICEPS"))
        val legs = seedExercise(uid, "QUADS")
        // 방금 전 고강도 가슴 10세트
        seed(uid, ago(0, 1), E(chest, List(10) { S("80", 5, rpe = "10") }))
        val tomorrow = LocalDate.now(seoul).plusDays(1)
        val chestDay = scheduled(uid, tomorrow, "가슴 날", chest)
        scheduled(uid, tomorrow, "하체 날", legs)
        scheduled(uid, tomorrow, "건너뛴 가슴", chest, skipped = true)
        val f = c.getJson(uid, "/v1/analysis/muscle-fatigue")
        val chestItem = f["muscles"]!!.jsonArray.first { it.jsonObject["muscle"]!!.jsonPrimitive.content == "CHEST" }.jsonObject
        assertTrue(chestItem["score"]!!.jsonPrimitive.int >= 90)
        assertTrue(chestItem["hoursToRecovered"]!!.jsonPrimitive.int > 24)
        assertEquals(14, chestItem["series"]!!.jsonArray.size)
        assertTrue(f["muscles"]!!.jsonArray.any { it.jsonObject["muscle"]!!.jsonPrimitive.content == "TRICEPS" })
        val conflicts = f["upcomingConflicts"]!!.jsonArray
        val conflict = conflicts.single().jsonObject
        assertEquals("SCHEDULED", conflict["source"]!!.jsonPrimitive.content)
        assertEquals(chestDay.toString(), conflict["refId"]!!.jsonPrimitive.content)
        assertEquals(tomorrow.toString(), conflict["date"]!!.jsonPrimitive.content)
        assertEquals("CHEST", conflict["muscles"]!!.jsonArray.single().jsonObject["muscle"]!!.jsonPrimitive.content)
        assertTrue(conflict["muscles"]!!.jsonArray.single().jsonObject["predictedScore"]!!.jsonPrimitive.int >= 50)
        val tile = c.getJson(uid, "/v1/analysis/dashboard")["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "MUSCLE_FATIGUE" }.jsonObject
        assertTrue(tile["warn"]!!.jsonPrimitive.boolean)
        assertEquals("UPCOMING_CONFLICT", tile["reason"]!!.jsonPrimitive.content)
    }

    @Test
    fun scheduled_workout_that_already_has_a_session_is_not_a_conflict() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val chest = seedExercise(uid, "CHEST")
        seed(uid, ago(0, 1), E(chest, List(10) { S("80", 5, rpe = "10") }))
        val sw = scheduled(uid, LocalDate.now(seoul), "오늘 가슴", chest)
        val sid = seed(uid, ago(0, 1), E(chest, listOf(S("40", 5))))
        transaction { WorkoutSessions.update({ WorkoutSessions.id eq sid }) { it[scheduledWorkoutId] = sw } }
        assertEquals(0, c.getJson(uid, "/v1/analysis/muscle-fatigue")["upcomingConflicts"]!!.jsonArray.size)
    }

    @Test
    fun next_program_workout_conflicts_when_its_primary_muscle_is_fatigued() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        // 스트롱리프트 A 날은 스쿼트(대퇴사두)로 시작한다: 방금 스쿼트를 고강도로 했다고 가정
        seed(uid, ago(0, 1), E(Big3.SQUAT, List(10) { S("100", 5, rpe = "10") }))
        val f = c.getJson(uid, "/v1/analysis/muscle-fatigue")
        val conflict = f["upcomingConflicts"]!!.jsonArray.map { it.jsonObject }.firstOrNull { it["source"]!!.jsonPrimitive.content == "PROGRAM" }
        assertNotNull(conflict, f.toString())
        assertEquals(inst.toString(), conflict["refId"]!!.jsonPrimitive.content)
        assertTrue(conflict["dateEstimated"]!!.jsonPrimitive.boolean)
        assertTrue(conflict["muscles"]!!.jsonArray.any { it.jsonObject["muscle"]!!.jsonPrimitive.content == "QUADS" })
        assertNotNull(conflict["planSeq"])
        // 끝난(FINISHED) 인스턴스는 충돌 대상이 아니다
        transaction { ProgramInstances.update({ ProgramInstances.id eq inst }) { it[status] = "FINISHED" } }
        assertTrue(c.getJson(uid, "/v1/analysis/muscle-fatigue")["upcomingConflicts"]!!.jsonArray.none { it.jsonObject["source"]!!.jsonPrimitive.content == "PROGRAM" })
    }

    @Test
    fun dashboard_with_strength_data_has_series_of_requested_length() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        for (i in 0 until 6) {
            val at = ago(7L * (5 - i) + 1)
            seed(uid, at, E(Big3.SQUAT, listOf(S("${150 + i}", 1))), E(Big3.BENCH, listOf(S("${100 + i}", 1))), E(Big3.DEADLIFT, listOf(S("${180 + i}", 1))))
        }
        val d = c.getJson(uid, "/v1/analysis/dashboard?weeks=8")
        assertEquals(8, d["weeks"]!!.jsonPrimitive.int)
        val t = d["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "STRENGTH_TREND" }.jsonObject
        assertEquals(8, t["series"]!!.jsonArray.size)
        assertEquals("RISING", t["status"]!!.jsonPrimitive.content)
        assertEquals(3, t["items"]!!.jsonArray.size)
        assertEquals("KG", t["unit"]!!.jsonPrimitive.content)
        assertTrue(t["value"]!!.jsonPrimitive.double >= 435.0)
        assertTrue(t["delta"]!!.jsonPrimitive.double > 0)
        assertFalse(t["warn"]!!.jsonPrimitive.boolean)
        val body = d["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == "BODY" }.jsonObject
        assertEquals("NO_DATA", body["status"]!!.jsonPrimitive.content)
    }

    // ------------------------------------------------------------ 대시보드 경고 조건(analysis-overview.md 3절 2·4)

    private suspend fun HttpClient.tile(uid: UUID, key: String): JsonObject =
        getJson(uid, "/v1/analysis/dashboard")["tiles"]!!.jsonArray.first { it.jsonObject["key"]!!.jsonPrimitive.content == key }.jsonObject

    @Test
    fun weakest_cell_is_reported_only_when_it_is_clearly_below_the_overall_rate() = fitlogTest {
        startApplication()
        val c = jsonClient()
        suspend fun reason(failed: Int): String {
            val uid = createUser()
            val a = seedExercise(uid, "CHEST")
            val b = seedExercise(uid, "BACK")
            // A 는 모두 성공 20세트, B 는 20세트 중 [failed] 개 실패: 차이 = failed / 40
            seed(
                uid, ago(2),
                E(a, List(20) { S("60", 5, tReps = 5, tW = "60") }),
                E(b, List(20) { S("60", if (it < failed) 3 else 5, tReps = 5, tW = "60") }),
            )
            return c.tile(uid, "SUCCESS_PATTERNS")["reason"]!!.jsonPrimitive.content
        }
        assertEquals("OK", reason(0))
        assertEquals("OK", reason(1))
        assertEquals("WEAKEST_CELL", reason(2))
    }

    @Test
    fun a_program_started_today_does_not_warn_about_low_attendance() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        transaction { ProgramInstances.update({ ProgramInstances.id eq inst }) { it[startDate] = LocalDate.now(seoul).minusDays(13) } }
        assertEquals("OK", c.tile(uid, "PROGRAM_REVIEW")["reason"]!!.jsonPrimitive.content)
        transaction { ProgramInstances.update({ ProgramInstances.id eq inst }) { it[startDate] = LocalDate.now(seoul).minusDays(30) } }
        assertEquals("LOW_ATTENDANCE", c.tile(uid, "PROGRAM_REVIEW")["reason"]!!.jsonPrimitive.content)
    }
}
