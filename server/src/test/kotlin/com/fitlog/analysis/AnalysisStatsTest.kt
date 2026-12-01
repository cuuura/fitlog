package com.fitlog.analysis

import com.fitlog.stats.ASession
import com.fitlog.stats.ASet
import com.fitlog.stats.BodyWeights
import com.fitlog.stats.estimateCalories
import com.fitlog.stats.mondayOf
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AnalysisStatsTest {
    private val seoul = ZoneId.of("Asia/Seoul")

    private suspend fun HttpClient.weekly(uid: UUID, weeks: Int = 3): HttpResponse =
        get("/v1/stats/weekly-volume?weeks=$weeks&tz=Asia/Seoul") { auth(uid) }

    private suspend fun HttpClient.summary(uid: UUID, query: String): HttpResponse =
        get("/v1/stats/summary?tz=Asia/Seoul&$query") { auth(uid) }

    private fun currentMonday(): LocalDate = mondayOf(LocalDate.now(seoul))
    private fun JsonObject.week(i: Int) = this["weeks"]!!.jsonArray[i].jsonObject
    private fun JsonObject.muscle(name: String) = this["muscles"]!!.jsonArray.map { it.jsonObject }.firstOrNull { it["muscle"]!!.jsonPrimitive.content == name }

    // ------------------------------------------------------------ 주간 볼륨

    @Test
    fun weekly_volume_week_boundary_follows_session_tz() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val chest = seedExercise(uid, "CHEST")
        val monday = currentMonday()
        val mondaySeoulStart = monday.atStartOfDay(seoul).toInstant()
        // 월요일 00:30 (서울) = 일요일 15:30Z. 세션 tz 가 서울이면 이번 주, UTC 면 지난 주
        seedSession(uid, mondaySeoulStart.plusSeconds(1800), AExSeed(chest, listOf(w("100", 5))), tz = "Asia/Seoul")
        seedSession(uid, mondaySeoulStart.plusSeconds(1800), AExSeed(chest, listOf(w("50", 10), w("50", 10))), tz = "UTC")
        // 월요일 00:00 직전(서울) = 지난 주 일요일
        seedSession(uid, mondaySeoulStart.minusSeconds(1800), AExSeed(chest, listOf(w("20", 5))), tz = "Asia/Seoul")

        val body = c.weekly(uid, 3).json()
        val weeks = body["weeks"]!!.jsonArray
        assertEquals(3, weeks.size)
        assertEquals(monday.minusWeeks(2).toString(), body.week(0)["weekStart"]!!.jsonPrimitive.content)
        assertEquals(monday.toString(), body.week(2)["weekStart"]!!.jsonPrimitive.content)
        val thisWeek = body.week(2)
        assertEquals(1.0, thisWeek["totalSets"]!!.jsonPrimitive.double)
        assertEquals(500.0, thisWeek["totalVolumeKg"]!!.jsonPrimitive.double)
        val lastWeek = body.week(1)
        assertEquals(3.0, lastWeek["totalSets"]!!.jsonPrimitive.double)
        assertEquals(1000.0 + 100.0, lastWeek["totalVolumeKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun weekly_volume_counts_secondary_muscles_as_half_and_volume_on_primary_only() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bench = seedExercise(uid, "CHEST", listOf("TRICEPS", "SHOULDERS"))
        val monday = currentMonday().atStartOfDay(seoul).toInstant()
        seedSession(uid, monday.plusSeconds(7200), AExSeed(bench, listOf(w("100", 5), w("100", 5), w("60", 10))))
        val wk = c.weekly(uid, 1).json().week(0)
        val chest = wk.muscle("CHEST")!!
        assertEquals(3.0, chest["sets"]!!.jsonPrimitive.double)
        assertEquals(1600.0, chest["volumeKg"]!!.jsonPrimitive.double)
        val triceps = wk.muscle("TRICEPS")!!
        assertEquals(1.5, triceps["sets"]!!.jsonPrimitive.double)
        assertEquals(0.0, triceps["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(1.5, wk.muscle("SHOULDERS")!!["sets"]!!.jsonPrimitive.double)
        assertEquals(3.0, wk["totalSets"]!!.jsonPrimitive.double)
        assertEquals(1600.0, wk["totalVolumeKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun weekly_volume_bodyweight_uses_body_weight_plus_added_and_dumbbell_uses_recorded_weight() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val pull = seedExercise(uid, "LATS", type = "BODYWEIGHT")
        val db = seedExercise(uid, "BICEPS", type = "DUMBBELL")
        val monday = currentMonday().atStartOfDay(seoul).toInstant()
        seedBodyWeight(uid, monday.minusSeconds(86400L * 3), "80")
        seedSession(
            uid, monday.plusSeconds(3600),
            AExSeed(pull, listOf(ASetSeed(added = "10", reps = 5), ASetSeed(reps = 10))),
            AExSeed(db, listOf(w("20", 10))),
        )
        val wk = c.weekly(uid, 1).json().week(0)
        assertEquals(90.0 * 5 + 80.0 * 10, wk.muscle("LATS")!!["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(200.0, wk.muscle("BICEPS")!!["volumeKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun weekly_volume_bodyweight_without_body_weight_uses_added_weight_only() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val dips = seedExercise(uid, "TRICEPS", type = "BODYWEIGHT")
        val monday = currentMonday().atStartOfDay(seoul).toInstant()
        seedSession(uid, monday.plusSeconds(3600), AExSeed(dips, listOf(ASetSeed(added = "20", reps = 5), ASetSeed(reps = 12))))
        val wk = c.weekly(uid, 1).json().week(0)
        val tri = wk.muscle("TRICEPS")!!
        assertEquals(2.0, tri["sets"]!!.jsonPrimitive.double)
        assertEquals(100.0, tri["volumeKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun weekly_volume_includes_empty_weeks_as_zero_and_excludes_warmup_deleted_incomplete_and_other_users() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val ex = seedExercise(uid, "QUADS")
        val otherEx = seedExercise(other, "QUADS")
        val monday = currentMonday().atStartOfDay(seoul).toInstant()
        val t = monday.minusSeconds(86400L * 7).plusSeconds(3600) // 지난 주
        seedSession(
            uid, t,
            AExSeed(
                ex,
                listOf(
                    w("100", 5),
                    ASetSeed(weight = "100", reps = 5, setType = "DROP"),
                    ASetSeed(weight = "40", reps = 10, warmup = true),
                    ASetSeed(weight = "100", reps = 5, deleted = true),
                    ASetSeed(weight = "100", reps = 5, completed = false),
                    ASetSeed(weight = "100", reps = 0),
                ),
            ),
        )
        seedSession(uid, t, AExSeed(ex, listOf(w("200", 5))), deleted = true)
        seedSession(other, t, AExSeed(otherEx, listOf(w("300", 5))))

        val body = c.weekly(uid, 3).json()
        val last = body.week(1)
        assertEquals(2.0, last["totalSets"]!!.jsonPrimitive.double)
        assertEquals(1000.0, last["totalVolumeKg"]!!.jsonPrimitive.double)
        assertEquals(1, last["sessions"]!!.jsonPrimitive.int)
        for (i in listOf(0, 2)) {
            assertEquals(0, body.week(i)["sessions"]!!.jsonPrimitive.int)
            assertEquals(0.0, body.week(i)["totalSets"]!!.jsonPrimitive.double)
            assertEquals(0.0, body.week(i)["totalVolumeKg"]!!.jsonPrimitive.double)
            assertTrue(body.week(i)["muscles"]!!.jsonArray.isEmpty())
        }
    }

    @Test
    fun weekly_volume_rejects_weeks_out_of_range() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.BadRequest, c.weekly(uid, 0).status)
        assertEquals(HttpStatusCode.BadRequest, c.weekly(uid, 53).status)
        assertEquals(52, c.weekly(uid, 52).json()["weeks"]!!.jsonArray.size)
        assertEquals(26, c.weekly(uid, 26).json()["weeks"]!!.jsonArray.size)
        assertEquals(8, c.get("/v1/stats/weekly-volume") { auth(uid) }.json()["weeks"]!!.jsonArray.size)
    }

    // ------------------------------------------------------------ 요약

    // 2026-03-02(월) ~ 03-08(일), 이전 주 02-23 ~ 03-01
    private fun seoulAt(date: String, hour: Int = 10): Instant = LocalDate.parse(date).atTime(hour, 0).atZone(seoul).toInstant()

    @Test
    fun summary_totals_and_previous_period_comparison() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val squat = seedExercise(uid, "QUADS")
        seedBodyWeight(uid, seoulAt("2026-02-20"), "80")
        seedSession(uid, seoulAt("2026-03-02"), AExSeed(squat, listOf(w("100", 5), w("100", 5))))               // 1000kg, 2세트, 60분
        seedSession(uid, seoulAt("2026-03-08", 22), AExSeed(squat, listOf(w("110", 5))))                          // 일요일 밤(서울) 550kg
        seedSession(uid, seoulAt("2026-03-09", 1), AExSeed(squat, listOf(w("500", 5))))                           // 다음 주
        seedSession(uid, seoulAt("2026-02-24"), AExSeed(squat, listOf(w("90", 10))))                              // 이전 주 900kg

        val s = c.summary(uid, "period=WEEK&date=2026-03-04").json()
        assertEquals("2026-03-02", s["from"]!!.jsonPrimitive.content)
        assertEquals("2026-03-08", s["to"]!!.jsonPrimitive.content)
        assertEquals(2, s["sessions"]!!.jsonPrimitive.int)
        assertEquals(3, s["totalSets"]!!.jsonPrimitive.int)
        assertEquals(1550.0, s["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(120, s["durationMin"]!!.jsonPrimitive.int)
        assertEquals(800, s["caloriesKcal"]!!.jsonPrimitive.int) // 5.0 x 80kg x 1h x 2
        val prev = s["previous"]!!.jsonObject
        assertEquals(1, prev["sessions"]!!.jsonPrimitive.int)
        assertEquals(900.0, prev["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(400, prev["caloriesKcal"]!!.jsonPrimitive.int)
        assertNull(s["bodyweight"])
    }

    @Test
    fun summary_month_period_uses_calendar_month_and_previous_month() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = seedExercise(uid, "CHEST")
        seedSession(uid, seoulAt("2026-03-01"), AExSeed(ex, listOf(w("100", 1))))
        seedSession(uid, seoulAt("2026-03-31", 23), AExSeed(ex, listOf(w("100", 2))))
        seedSession(uid, seoulAt("2026-02-28"), AExSeed(ex, listOf(w("100", 3))))
        seedSession(uid, seoulAt("2026-04-01", 0), AExSeed(ex, listOf(w("100", 4))))
        val s = c.summary(uid, "period=MONTH&date=2026-03-15").json()
        assertEquals("2026-03-01", s["from"]!!.jsonPrimitive.content)
        assertEquals("2026-03-31", s["to"]!!.jsonPrimitive.content)
        assertEquals(2, s["sessions"]!!.jsonPrimitive.int)
        assertEquals(300.0, s["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(1, s["previous"]!!.jsonObject["sessions"]!!.jsonPrimitive.int)
        assertEquals(300.0, s["previous"]!!.jsonObject["volumeKg"]!!.jsonPrimitive.double)
        assertNull(s["caloriesKcal"]) // 체중 기록이 없으면 칼로리를 계산하지 않는다
    }

    @Test
    fun summary_one_rm_changes_compare_best_e1rm_with_prior_90_days() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val squat = seedExercise(uid, "QUADS", name = "변화 스쿼트")
        val bench = seedExercise(uid, "CHEST", name = "변화 벤치")
        val newOnly = seedExercise(uid, "BACK")
        val same = seedExercise(uid, "SHOULDERS")
        val old = seedExercise(uid, "LATS")
        seedSession(uid, seoulAt("2026-02-10"), AExSeed(squat, listOf(w("100", 5))), AExSeed(same, listOf(w("50", 5))), AExSeed(bench, listOf(w("60", 5))))
        seedSession(uid, seoulAt("2025-10-01"), AExSeed(old, listOf(w("100", 5)))) // 90일 밖
        seedSession(
            uid, seoulAt("2026-03-03"),
            AExSeed(squat, listOf(w("110", 5), w("100", 5))), AExSeed(newOnly, listOf(w("80", 5))),
            AExSeed(same, listOf(w("50", 5))), AExSeed(bench, listOf(w("61", 5))), AExSeed(old, listOf(w("120", 5))),
        )
        val s = c.summary(uid, "period=WEEK&date=2026-03-03").json()
        val changes = s["oneRmChanges"]!!.jsonArray.map { it.jsonObject }
        // Epley: w x (1 + reps/30). 둘 다 있고 값이 다른 종목만, 변화량 큰 순
        assertEquals(listOf("변화 스쿼트", "변화 벤치"), changes.map { it["nameKo"]!!.jsonPrimitive.content })
        assertEquals(116.67, changes[0]["fromKg"]!!.jsonPrimitive.double, 0.01)
        assertEquals(128.33, changes[0]["toKg"]!!.jsonPrimitive.double, 0.01)
        assertEquals(squat.toString(), changes[0]["exerciseId"]!!.jsonPrimitive.content)
    }

    @Test
    fun summary_pr_count_counts_sessions_in_period_that_beat_previous_best() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = seedExercise(uid, "QUADS")
        seedSession(uid, seoulAt("2026-02-01"), AExSeed(ex, listOf(w("100", 5))))
        seedSession(uid, seoulAt("2026-03-02"), AExSeed(ex, listOf(w("100", 5))))   // 같은 값: PR 아님
        seedSession(uid, seoulAt("2026-03-04"), AExSeed(ex, listOf(w("105", 5))))   // PR
        seedSession(uid, seoulAt("2026-03-06"), AExSeed(ex, listOf(w("105", 5))))   // PR 아님
        val s = c.summary(uid, "period=WEEK&date=2026-03-04").json()
        assertEquals(1, s["prCount"]!!.jsonPrimitive.int)
    }

    @Test
    fun summary_bodyweight_first_and_last_in_period_or_null() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        seedBodyWeight(uid, seoulAt("2026-02-27"), "81.0")
        seedBodyWeight(uid, seoulAt("2026-03-02", 8), "80.2")
        seedBodyWeight(uid, seoulAt("2026-03-05", 8), "79.9")
        seedBodyWeight(uid, seoulAt("2026-03-07", 8), "79.6")
        seedBodyWeight(uid, seoulAt("2026-03-10", 8), "70.0")
        val bw = c.summary(uid, "period=WEEK&date=2026-03-04").json()["bodyweight"]!!.jsonObject
        assertEquals(80.2, bw["fromKg"]!!.jsonPrimitive.double)
        assertEquals(79.6, bw["toKg"]!!.jsonPrimitive.double)
        assertNull(c.summary(uid, "period=WEEK&date=2026-04-15").json()["bodyweight"])
    }

    @Test
    fun summary_validates_period_and_date_and_defaults_to_current_week() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.BadRequest, c.summary(uid, "period=YEAR").status)
        assertEquals(HttpStatusCode.BadRequest, c.summary(uid, "period=WEEK&date=2026-13-40").status)
        val s = c.get("/v1/stats/summary?tz=Asia/Seoul") { auth(uid) }.json()
        assertEquals(currentMonday().toString(), s["from"]!!.jsonPrimitive.content)
        assertEquals(0, s["sessions"]!!.jsonPrimitive.int)
        assertEquals(0, s["previous"]!!.jsonObject["sessions"]!!.jsonPrimitive.int)
    }

    // ------------------------------------------------------------ 칼로리

    @Test
    fun session_calories_strength_cardio_cap_and_missing_inputs() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val noWeight = createUser()
        val squat = seedExercise(uid, "QUADS")
        val run = seedExercise(uid, "CARDIO", type = "CARDIO")
        val t = seoulAt("2026-03-03")
        seedBodyWeight(uid, seoulAt("2026-03-01"), "80")

        val strength = seedSession(uid, t, AExSeed(squat, listOf(w("100", 5))))
        // 세션 1시간 중 러닝 30분(1800초) = 절반 -> MET 7.0
        val cardio = seedSession(uid, t.plusSeconds(7200), AExSeed(run, listOf(ASetSeed(duration = 1800))))
        val cardioShort = seedSession(uid, t.plusSeconds(14400), AExSeed(run, listOf(ASetSeed(duration = 1799))))
        val capped = seedSession(uid, t.plusSeconds(21600), AExSeed(squat, listOf(w("100", 5))), endedAt = t.plusSeconds(21600 + 5 * 3600))
        val open = seedSession(uid, t.plusSeconds(28800), AExSeed(squat, listOf(w("100", 5))), endedAt = null)
        val nw = seedSession(noWeight, t, AExSeed(seedExercise(noWeight, "QUADS"), listOf(w("100", 5))))

        suspend fun detail(id: UUID, who: UUID = uid) = c.get("/v1/sessions/$id") { auth(who) }.json()
        assertEquals(400, detail(strength)["caloriesKcal"]!!.jsonPrimitive.int)
        assertEquals("true", detail(strength)["caloriesEstimated"]!!.jsonPrimitive.content)
        assertEquals(560, detail(cardio)["caloriesKcal"]!!.jsonPrimitive.int)
        assertEquals(400, detail(cardioShort)["caloriesKcal"]!!.jsonPrimitive.int)
        assertEquals(1600, detail(capped)["caloriesKcal"]!!.jsonPrimitive.int) // 최대 4시간
        assertNull(detail(open)["caloriesKcal"])
        assertNull(detail(open)["caloriesEstimated"])
        assertNull(detail(nw, noWeight)["caloriesKcal"])

        val list = c.get("/v1/sessions?limit=50") { auth(uid) }.jsonList().map { it.jsonObject }.associateBy { it["id"]!!.jsonPrimitive.content }
        assertEquals(400, list.getValue(strength.toString())["caloriesKcal"]!!.jsonPrimitive.int)
        assertEquals(560, list.getValue(cardio.toString())["caloriesKcal"]!!.jsonPrimitive.int)
        assertNull(list.getValue(open.toString())["caloriesKcal"])
        assertNotNull(list.getValue(strength.toString())["caloriesEstimated"])
    }

    @Test
    fun calories_use_nearest_earlier_body_weight_else_latest() {
        val bw = BodyWeights(listOf(Instant.parse("2026-01-10T00:00:00Z") to 70.0, Instant.parse("2026-02-10T00:00:00Z") to 80.0))
        fun session(start: String) = ASession(UUID.randomUUID(), Instant.parse(start), Instant.parse(start).plusSeconds(3600), "UTC")
        val set = ASet(UUID.randomUUID(), UUID.randomUUID(), "BARBELL", "CHEST", emptyList(), 100.0, null, 5, null)
        fun kcal(start: String): Int? { val s = session(start); return estimateCalories(s, listOf(set), bw.at(s.startedAt)) }
        assertEquals(350, kcal("2026-01-20T00:00:00Z")) // 70kg
        assertEquals(400, kcal("2026-03-01T00:00:00Z")) // 80kg
        assertEquals(400, kcal("2025-12-01T00:00:00Z")) // 이전 체중이 없으면 최신(80kg)
        assertNull(estimateCalories(session("2026-03-01T00:00:00Z"), listOf(set), null))
    }
}
