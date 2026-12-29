package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.records.Big3
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.5/analysis.md 순수 계산 단위 테스트 (DB 없음). 오늘 = 2026-11-30(월) */
class AnalysisPureTest {
    private val today = LocalDate.of(2026, 11, 30)
    private val zone = ZoneId.of("UTC")
    private val formula = E1rmFormula.EPLEY
    private val bench = UUID.fromString("00000000-0000-0000-0000-0000000000b1")
    private val squat = UUID.fromString("00000000-0000-0000-0000-0000000000a1")
    private val name: (UUID) -> String = { if (it == bench) "벤치" else if (it == squat) "스쿼트" else "기타" }

    private fun row(
        date: LocalDate, ex: UUID = bench, w: Double? = 100.0, reps: Int? = 5, rpe: Double? = null, primary: String = "CHEST",
        secondary: List<String> = emptyList(), session: UUID = UUID.nameUUIDFromBytes("$date/$ex".toByteArray()),
        at: Instant = date.atTime(10, 0).atZone(zone).toInstant(), type: String = "BARBELL", setType: String = "NORMAL",
        targetReps: Int? = null, targetWeight: Double? = null, readiness: Double? = null, instance: UUID? = null,
    ) = ASetRow(
        sessionId = session, date = date, at = at, exerciseId = ex, type = type, primary = primary, secondary = secondary,
        weightKg = w, reps = reps, durationSec = null, rpe = rpe, setType = setType, targetReps = targetReps,
        targetWeightKg = targetWeight, readiness = readiness, instanceId = instance,
    )

    private val weeks9 = weekStarts(today, 9) // 2026-10-05 .. 2026-11-30

    // ------------------------------------------------------------ 공용 함수

    @Test
    fun week_starts_are_mondays_oldest_first_and_include_the_current_week() {
        val ws = weekStarts(LocalDate.of(2026, 12, 3), 3)
        assertEquals(listOf("2026-11-16", "2026-11-23", "2026-11-30"), ws.map { it.toString() })
    }

    @Test
    fun line_fit_recovers_slope_and_has_zero_error_for_a_perfect_line() {
        val fit = fitLine(listOf(0.0, 1.0, 2.0, 3.0), listOf(10.0, 12.0, 14.0, 16.0))!!
        assertEquals(2.0, fit.slope, 1e-9)
        assertEquals(0.0, fit.slopeStdErr!!, 1e-9)
        assertNull(fitLine(listOf(1.0), listOf(5.0)))
        assertNull(fitLine(listOf(1.0, 1.0), listOf(5.0, 6.0)))
        assertNull(fitLine(listOf(0.0, 1.0), listOf(5.0, 6.0))!!.slopeStdErr)
    }

    @Test
    fun e1rm_history_is_cumulative_max_up_to_and_including_the_date() {
        val d1 = LocalDate.of(2026, 11, 1)
        val d2 = LocalDate.of(2026, 11, 10)
        val h = E1rmHistory(listOf(row(d1, w = 100.0, reps = 1), row(d2, w = 90.0, reps = 1), row(d2, w = 110.0, reps = 1)), formula)
        assertNull(h.bestAsOf(bench, d1.minusDays(1)))
        assertEquals(100.0, h.bestAsOf(bench, d1)!!)
        assertEquals(100.0, h.bestAsOf(bench, d2.minusDays(1))!!)
        assertEquals(110.0, h.bestAsOf(bench, d2)!!)
        assertNull(h.bestAsOf(squat, d2))
    }

    @Test
    fun e1rm_ignores_sets_without_weight_or_with_more_than_ten_reps() {
        assertNull(row(today, w = null).e1rm(formula))
        assertNull(row(today, w = 0.0).e1rm(formula))
        assertNull(row(today, w = 50.0, reps = 11).e1rm(formula))
        assertEquals(116.67, r2(row(today, w = 100.0, reps = 5).e1rm(formula)!!))
    }

    // ------------------------------------------------------------ 정체 구간

    /** 끝난 주 7개(10/12~11/23)에 주 1회씩 무게를 넣는다. 값이 null 이면 그 주는 쉼 */
    private fun weeklyBench(weights: List<Double?>): List<ASetRow> {
        val completed = weekStarts(today, 8).dropLast(1) // 7주
        return completed.zip(weights).mapNotNull { (w, kg) -> kg?.let { row(w.plusDays(1), w = it, reps = 1) } }
    }

    @Test
    fun plateau_classifies_rising_stalled_and_falling_by_four_week_slope() {
        val up = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 102.0, 104.0, 106.0)), name, today, 8, formula).exercises.single()
        assertEquals("RISING", up.status)
        assertTrue(up.slopePctPerWeek > 0.5)
        val flat = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 100.0, 100.0, 100.0)), name, today, 8, formula).exercises.single()
        assertEquals("STALLED", flat.status)
        assertTrue(kotlin.math.abs(flat.slopePctPerWeek) < 1e-9)
        val down = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 98.0, 96.0, 94.0)), name, today, 8, formula).exercises.single()
        assertEquals("FALLING", down.status)
    }

    @Test
    fun plateau_boundary_of_half_percent_per_week_is_inclusive() {
        // 4주 기울기 정확히 +0.5%/주: 평균 100.75 → 0.5037.. 대신 기울기 kg/평균 로 직접 맞춘다
        val w = listOf(null, null, null, 100.0, 100.5, 101.0, 101.5)
        val r = plateauAnalysis(weeklyBench(w), name, today, 8, formula)
        // 세션 4개(값 있는 주 4개)이고 기울기 0.5kg/주 ÷ 평균 100.75 = 0.496% → STALLED
        assertEquals("STALLED", r.exercises.single().status)
        val w2 = listOf(null, null, null, 100.0, 100.51, 101.02, 101.53)
        assertEquals("RISING", plateauAnalysis(weeklyBench(w2), name, today, 8, formula).exercises.single().status)
    }

    @Test
    fun plateau_requires_four_sessions_and_two_recent_weekly_points() {
        assertTrue(plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, null, null, null, null)), name, today, 8, formula).exercises.isEmpty())
        assertTrue(plateauAnalysis(emptyList(), name, today, 8, formula).exercises.isEmpty())
        // 세션 4개지만 최근 4개 끝난 주에는 값이 1개
        assertTrue(plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, null, null, null)), name, today, 8, formula).exercises.isEmpty())
        // 경계: 정확히 4세션 + 최근 4주 중 2주
        assertEquals(1, plateauAnalysis(weeklyBench(listOf(100.0, 100.0, null, null, 100.0, 100.0, null)), name, today, 8, formula).exercises.size)
    }

    @Test
    fun plateau_counts_stalled_weeks_since_the_best_week_and_marks_current_week_partial() {
        val r = plateauAnalysis(weeklyBench(listOf(100.0, 104.0, 100.0, 100.0, 100.0, 100.0, 100.0)), name, today, 8, formula).exercises.single()
        // 최고 = 10/19 주(둘째), 마지막 끝난 주 = 11/23 → 5주
        assertEquals("2026-10-19", r.bestWeekStart)
        assertEquals(5, r.stalledWeeks)
        assertEquals(8, r.series.size)
        assertTrue(r.series.last().partial)
        assertNull(r.series.last().e1rmKg)
        assertFalse(r.series.first().partial)
        // 최고가 마지막 끝난 주면 0
        val last = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 100.0, 100.0, 105.0)), name, today, 8, formula).exercises.single()
        assertEquals(0, last.stalledWeeks)
    }

    @Test
    fun plateau_ties_pick_the_earliest_best_week() {
        val r = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 100.0, 100.0, 100.0)), name, today, 8, formula).exercises.single()
        assertEquals("2026-10-12", r.bestWeekStart)
        assertEquals(6, r.stalledWeeks)
    }

    @Test
    fun plateau_causes_flag_fewer_sets_higher_rpe_and_lower_frequency() {
        val completed = weekStarts(today, 8).dropLast(1) // 7주: 앞 1주는 무시, 6주 = previous 3 + recent 3
        val sets = ArrayList<ASetRow>()
        completed.drop(1).forEachIndexed { i, w ->
            val prev = i < 3
            // previous: 주 2세션 × 3세트 RPE 8, recent: 주 1세션 × 2세트 RPE 9
            val sessions = if (prev) listOf(1L, 3L) else listOf(1L)
            val n = if (prev) 3 else 2
            for (d in sessions) repeat(n) { sets += row(w.plusDays(d), w = 100.0, reps = 1, rpe = if (prev) 8.0 else 9.0) }
        }
        val ex = plateauAnalysis(sets, name, today, 8, formula).exercises.single()
        assertEquals("STALLED", ex.status)
        val c = ex.causes!!
        assertEquals(6.0, c.previous.weeklySets)
        assertEquals(2.0, c.recent.weeklySets)
        assertEquals(-4.0, c.delta.weeklySets)
        assertEquals(1.0, c.delta.avgRpe)
        assertEquals(-1.0, c.delta.sessionsPerWeek)
        assertEquals(listOf("SETS_DOWN", "RPE_UP", "FREQUENCY_DOWN"), c.codes)
    }

    @Test
    fun plateau_without_clear_cause_and_rising_has_no_cause_codes() {
        val flat = plateauAnalysis(weeklyBench(List(7) { 100.0 }), name, today, 8, formula).exercises.single()
        assertEquals(listOf("NO_CLEAR_CAUSE"), flat.causes!!.codes)
        val up = plateauAnalysis(weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 102.0, 104.0, 106.0)), name, today, 8, formula).exercises.single()
        assertTrue(up.causes!!.codes.isEmpty())
    }

    @Test
    fun plateau_sorts_falling_before_stalled_before_rising() {
        val sets = weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 102.0, 104.0, 106.0)).map { it } +
            weeklyBench(List(7) { 100.0 }).map { row(it.date, ex = squat, w = it.weightKg, reps = 1, primary = "QUADS") } +
            weeklyBench(listOf(100.0, 100.0, 100.0, 100.0, 98.0, 96.0, 94.0)).map { row(it.date, ex = UUID(0, 9), w = it.weightKg, reps = 1) }
        val r = plateauAnalysis(sets, name, today, 8, formula).exercises
        assertEquals(listOf("FALLING", "STALLED", "RISING"), r.map { it.status })
    }

    // ------------------------------------------------------------ 균형

    private fun sets(n: Int, primary: String, secondary: List<String> = emptyList()) =
        List(n) { row(today.minusDays(2), primary = primary, secondary = secondary, session = UUID(0, it.toLong() + primary.hashCode())) }

    @Test
    fun balance_push_pull_uses_primary_one_and_secondary_half_credit() {
        // 가슴 주동 10세트(삼두·어깨 보조 0.5) = push 10 + 5 + 5 = 20, 등 주동 10 + 광배 보조 5 + 이두 보조 5 = pull 20
        val data = sets(10, "CHEST", listOf("TRICEPS", "SHOULDERS")) + sets(10, "BACK", listOf("LATS", "BICEPS"))
        val pp = balanceRatios(data, null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals(20.0, pp.base)
        assertEquals(20.0, pp.other)
        assertEquals(1.0, pp.value)
        assertEquals("IN", pp.status)
        assertTrue(pp.lackingMuscles.isEmpty())
    }

    @Test
    fun balance_flags_low_and_high_with_lacking_muscles() {
        val low = balanceRatios(sets(16, "CHEST") + sets(8, "BACK"), null, null, null)
        val pp = low.first { it.key == "PUSH_PULL" }
        assertEquals(0.5, pp.value)
        assertEquals("LOW", pp.status)
        assertEquals(PULL_MUSCLES, pp.lackingMuscles)
        assertEquals("LOW", low.first { it.key == "CHEST_BACK" }.status)
        assertEquals(listOf("BACK", "LATS"), low.first { it.key == "CHEST_BACK" }.lackingMuscles)
        val high = balanceRatios(sets(8, "CHEST") + sets(16, "BACK"), null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals("HIGH", high.status)
        assertEquals(PUSH_MUSCLES, high.lackingMuscles)
    }

    @Test
    fun balance_range_boundaries_are_inclusive_and_small_samples_are_no_data() {
        val edge = balanceRatios(sets(10, "CHEST") + sets(10, "BACK") + sets(2, "BACK"), null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals(1.2, edge.value)
        assertEquals("IN", edge.status)
        val tiny = balanceRatios(sets(2, "CHEST") + sets(1, "BACK"), null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals("NO_DATA", tiny.status)
        assertNull(tiny.value)
        assertTrue(balanceRatios(emptyList(), null, null, null).take(4).all { it.status == "NO_DATA" })
    }

    @Test
    fun balance_with_no_push_sets_is_high_with_null_value_and_no_pull_is_low_zero() {
        val noPush = balanceRatios(sets(20, "BACK"), null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals("HIGH", noPush.status)
        assertNull(noPush.value)
        val noPull = balanceRatios(sets(20, "CHEST"), null, null, null).first { it.key == "PUSH_PULL" }
        assertEquals("LOW", noPull.status)
        assertEquals(0.0, noPull.value)
    }

    @Test
    fun balance_strength_ratios_use_squat_bench_deadlift_e1rm() {
        val r = balanceRatios(emptyList(), squat = 160.0, bench = 110.0, deadlift = 190.0)
        val sd = r.first { it.key == "SQUAT_DEADLIFT" }
        assertEquals(0.842, sd.value)
        assertEquals("IN", sd.status)
        val bs = r.first { it.key == "BENCH_SQUAT" }
        assertEquals(0.688, bs.value)
        assertEquals("IN", bs.status)
        val low = balanceRatios(emptyList(), squat = 100.0, bench = 60.0, deadlift = 190.0)
        assertEquals("LOW", low.first { it.key == "SQUAT_DEADLIFT" }.status)
        assertEquals("LOW", low.first { it.key == "BENCH_SQUAT" }.status)
        assertEquals("NO_DATA", balanceRatios(emptyList(), 100.0, null, null).first { it.key == "BENCH_SQUAT" }.status)
        assertEquals("NO_DATA", balanceRatios(emptyList(), null, null, null).first { it.key == "SQUAT_DEADLIFT" }.status)
    }

    // ------------------------------------------------------------ 강도 분포

    @Test
    fun intensity_buckets_use_cumulative_best_e1rm_with_lower_edge_inclusive() {
        val d = LocalDate.of(2026, 11, 3) // 월 11/2 주
        // 1회 세트라 e1RM = 무게: 같은 날 최고 100 → 50·60·70·80·90·100 %
        val data = listOf(100.0, 50.0, 60.0, 70.0, 80.0, 90.0).map { row(d, w = it, reps = 1) }
        val week = intensityWeeks(data, today, 5, formula).first { it.weekStart == "2026-11-02" }
        assertEquals(listOf(1, 1, 1, 1, 2), week.buckets)
        assertEquals(6, week.total)
        assertEquals(3, week.heavySets)
        assertEquals(0.333, week.heavyShare)
    }

    @Test
    fun intensity_uses_best_as_of_date_so_early_sets_are_not_judged_by_later_prs() {
        val early = LocalDate.of(2026, 11, 2)
        val later = LocalDate.of(2026, 11, 20)
        val data = listOf(row(early, w = 80.0, reps = 1), row(later, w = 100.0, reps = 1))
        val w = intensityWeeks(data, today, 5, formula)
        // 11/2 주: 80 ÷ 80 = 100% → 90%+, 11/16 주: 100 ÷ 100 → 90%+
        assertEquals(1, w.first { it.weekStart == "2026-11-02" }.buckets[4])
        assertEquals(1, w.first { it.weekStart == "2026-11-16" }.buckets[4])
    }

    @Test
    fun intensity_skips_warmups_missing_weight_and_exercises_without_e1rm_but_keeps_high_rep_sets() {
        val d = LocalDate.of(2026, 11, 24)
        val data = listOf(
            row(d, w = 100.0, reps = 1),
            row(d, w = null, reps = 10),
            row(d, w = 0.0, reps = 10),
            row(d, w = 40.0, reps = 15), // e1RM 계산 불가지만 구간에는 들어감: 40% → <60
            row(d, ex = squat, w = 40.0, reps = 15, primary = "QUADS"), // 종목 e1RM 없음 → 건너뜀
        )
        val w = intensityWeeks(data, today, 4, formula).first { it.weekStart == "2026-11-23" }
        assertEquals(listOf(1, 0, 0, 0, 1), w.buckets)
        assertEquals(2, w.total)
    }

    @Test
    fun intensity_returns_empty_weeks_with_zero_counts_and_marks_the_current_week_partial() {
        val w = intensityWeeks(emptyList(), today, 6, formula)
        assertEquals(6, w.size)
        assertTrue(w.all { it.total == 0 && it.heavyShare == null && !it.deload })
        assertTrue(w.last().partial)
        assertFalse(w.first().partial)
        assertEquals("2026-11-30", w.last().weekStart)
    }

    @Test
    fun deload_detection_needs_baseline_two_weeks_and_a_third_of_heavy_sets() {
        // 앞 4주 heavy 10, 이번 주 3 → 10/3 = 3.33 이하 → 디로드
        val r = detectDeload(listOf(40, 40, 40, 40, 20), listOf(10, 10, 10, 10, 3), lastIsCurrent = false)
        assertEquals(true to 10.0, r[4])
        // 4면 3.33 초과 → 아님
        assertFalse(detectDeload(listOf(40, 40, 40, 40, 20), listOf(10, 10, 10, 10, 4), false)[4].first)
        // 기준 평균 6 미만이면 아님
        assertFalse(detectDeload(listOf(20, 20, 20, 20, 5), listOf(5, 5, 5, 5, 0), false)[4].first)
        // 쉰 주(세트 0)는 디로드가 아님, 앞 주가 1개뿐이면 판정 안 함
        assertFalse(detectDeload(listOf(40, 40, 40, 40, 0), listOf(10, 10, 10, 10, 0), false)[4].first)
        assertFalse(detectDeload(listOf(40, 20), listOf(10, 2), false)[1].first)
        // 현재 주는 항상 false
        assertFalse(detectDeload(listOf(40, 40, 40, 40, 20), listOf(10, 10, 10, 10, 3), lastIsCurrent = true)[4].first)
    }

    // ------------------------------------------------------------ 목표 예측

    private fun spec(type: String = "EXERCISE", target: Double = 110.0, start: Double? = 100.0) =
        GoalSpec(if (type == "EXERCISE") "EXERCISE:$bench" else type, type, if (type == "EXERCISE") bench else null, "벤치", target, start)

    @Test
    fun forecast_linear_series_predicts_a_date_and_orders_optimistic_before_pessimistic() {
        // 끝난 8주: 100 + 0.5*i + 잡음. 마지막(현재 주) 값 = 104.5 (현재 값)
        val noise = listOf(0.3, -0.4, 0.2, -0.3, 0.4, -0.2, 0.1, -0.1)
        val series = (0 until 8).map { 100.0 + 0.5 * it + noise[it] } + listOf(104.0)
        val f = forecastGoal(spec(), series, emptySet(), today)
        assertEquals("ON_TRACK", f.status)
        assertEquals(8, f.sampleWeeks)
        assertEquals(104.0, f.currentKg!!, 1e-9)
        assertTrue(f.slopeKgPerWeek!! in 0.4..0.7)
        val pred = LocalDate.parse(f.predictedDate)
        val fast = LocalDate.parse(f.optimisticDate)
        assertTrue(fast < pred)
        val slow = f.pessimisticDate?.let { LocalDate.parse(it) }
        assertTrue(slow == null || slow > pred)
        assertTrue(pred > today)
    }

    @Test
    fun forecast_excludes_deload_weeks_from_the_regression() {
        val ws = weekStarts(today, 9)
        val clean = (0 until 9).map { 100.0 + it }
        val withDip = clean.toMutableList().also { it[4] = 80.0 } // 디로드 주의 낮은 값
        val noExclude = forecastGoal(spec(), withDip, emptySet(), today)
        val excluded = forecastGoal(spec(), withDip, setOf(ws[4]), today)
        assertEquals(1.0, excluded.slopeKgPerWeek!!, 1e-9)
        assertEquals(7, excluded.sampleWeeks)
        assertTrue(excluded.series[4].excluded)
        assertTrue(noExclude.slopeKgPerWeek!! < 1.0)
        assertFalse(noExclude.series[4].excluded)
    }

    @Test
    fun forecast_statuses_reached_no_trend_and_missing_data() {
        val up = (0 until 9).map { 100.0 + it }
        assertEquals("REACHED", forecastGoal(spec(target = 105.0), up, emptySet(), today).status)
        assertNull(forecastGoal(spec(target = 105.0), up, emptySet(), today).predictedDate)
        val flat = List(9) { 100.0 }
        val nt = forecastGoal(spec(), flat, emptySet(), today)
        assertEquals("NO_TREND", nt.status)
        assertEquals("FLAT_OR_WRONG_DIRECTION", nt.reason)
        assertNull(nt.predictedDate)
        val wrong = (0 until 9).map { 100.0 - it }
        assertEquals("FLAT_OR_WRONG_DIRECTION", forecastGoal(spec(start = 90.0, target = 110.0), wrong, emptySet(), today).reason)
        val sparse = listOf(null, null, 100.0, null, 101.0, 102.0, null, null, 103.0)
        val sp = forecastGoal(spec(), sparse, emptySet(), today)
        assertEquals("NO_TREND", sp.status)
        assertEquals("INSUFFICIENT_DATA", sp.reason)
        assertEquals(3, sp.sampleWeeks)
        val none = forecastGoal(spec(), List(9) { null }, emptySet(), today)
        assertEquals("INSUFFICIENT_DATA", none.reason)
        assertNull(none.currentKg)
    }

    @Test
    fun forecast_beyond_two_years_is_horizon_exceeded() {
        val slow = (0 until 9).map { 100.0 + 0.2 * it } // 주 0.2kg → 목표 140 까지 약 190주
        val f = forecastGoal(spec(target = 140.0), slow, emptySet(), today)
        assertEquals("NO_TREND", f.status)
        assertEquals("HORIZON_EXCEEDED", f.reason)
    }

    @Test
    fun forecast_body_weight_goal_goes_down_and_ignores_deload_exclusion() {
        val ws = weekStarts(today, 9)
        val series = (0 until 9).map { 80.0 - 0.4 * it }
        val f = forecastGoal(spec("BODY_WEIGHT", target = 75.2, start = 80.0), series, setOf(ws[2]), today)
        assertEquals("ON_TRACK", f.status)
        assertEquals(8, f.sampleWeeks)
        assertFalse(f.series[2].excluded)
        assertEquals(-0.4, f.slopeKgPerWeek!!, 1e-9)
        // 현재 76.8 → 75.2: (75.2 − 76.8) ÷ −0.4 = 4주
        assertEquals(today.plusDays(28).toString(), f.predictedDate)
        assertEquals("REACHED", forecastGoal(spec("BODY_WEIGHT", target = 78.0, start = 80.0), series, emptySet(), today).status)
    }

    @Test
    fun goal_series_for_big3_carries_values_three_weeks_and_needs_all_three_lifts() {
        val ws = weekStarts(today, 9)
        val lifts = Big3.lifts.map { it.second }
        val sets = ArrayList<ASetRow>()
        // 스쿼트·벤치·데드를 첫 주에만 100/80/120 (e1RM = 무게, reps 1)
        listOf(100.0, 80.0, 120.0).forEachIndexed { i, kg -> sets += row(ws[0].plusDays(1), ex = lifts[i], w = kg, reps = 1) }
        val s = goalSeries(GoalSpec("BIG3_TOTAL", "BIG3_TOTAL", null, null, 400.0, null), sets, emptyList(), today, formula)
        assertEquals(9, s.size)
        assertEquals(300.0, s[0])
        assertEquals(300.0, s[3]) // 3주 이어 쓰기
        assertNull(s[4])
        val partial = goalSeries(GoalSpec("BIG3_TOTAL", "BIG3_TOTAL", null, null, 400.0, null), sets.take(2), emptyList(), today, formula)
        assertTrue(partial.all { it == null })
    }

    @Test
    fun goal_series_for_body_weight_is_weekly_mean() {
        val ws = weekStarts(today, 9)
        val s = goalSeries(
            GoalSpec("BODY_WEIGHT", "BODY_WEIGHT", null, null, 75.0, null),
            emptyList(), listOf(ws[8] to 80.0, ws[8].plusDays(2) to 81.0, ws[7] to 79.0), today, formula,
        )
        assertEquals(80.5, s[8])
        assertEquals(79.0, s[7])
        assertNull(s[0])
    }

    // ------------------------------------------------------------ 성공 패턴

    @Test
    fun success_requires_reps_at_target_and_weight_within_tolerance() {
        assertTrue(row(today, w = 100.0, reps = 5, targetReps = 5, targetWeight = 100.0).succeeded())
        assertTrue(row(today, w = 99.995, reps = 6, targetReps = 5, targetWeight = 100.0).succeeded())
        assertFalse(row(today, w = 100.0, reps = 4, targetReps = 5, targetWeight = 100.0).succeeded())
        assertFalse(row(today, w = 99.0, reps = 5, targetReps = 5, targetWeight = 100.0).succeeded())
        assertTrue(row(today, w = null, reps = 8, targetReps = 5, targetWeight = null).succeeded())
        assertFalse(row(today, w = null, reps = 8, targetReps = 5, targetWeight = 20.0).succeeded())
        assertFalse(row(today, targetReps = null).hasTarget())
        assertFalse(row(today, targetReps = 5, setType = "DROP").hasTarget())
    }

    @Test
    fun success_patterns_without_targets_has_zero_overall_and_empty_lists() {
        val p = successPatterns(listOf(row(today.minusDays(3))), name, today, 26)
        assertEquals(0, p.overall.sets)
        assertNull(p.overall.rate)
        assertTrue(p.exercises.isEmpty() && p.weekdayExercise.isEmpty() && p.restDays.isEmpty() && p.readiness.isEmpty())
        assertEquals(0, successPatterns(emptyList(), name, today, 4).overall.sets)
    }

    @Test
    fun success_patterns_cells_need_five_sets_and_use_iso_weekdays() {
        // 2026-11-28 = 토(6). 벤치 5세트 중 4 성공, 스쿼트 4세트(표본 부족)
        val sat = LocalDate.of(2026, 11, 28)
        val data = (0 until 5).map { row(sat, reps = if (it == 0) 3 else 5, targetReps = 5, session = UUID(1, 1)) } +
            (0 until 4).map { row(sat, ex = squat, primary = "QUADS", targetReps = 5, session = UUID(1, 1)) }
        val p = successPatterns(data, name, today, 26)
        assertEquals(9, p.overall.sets)
        assertEquals(8, p.overall.successes)
        val cell = p.weekdayExercise.single()
        assertEquals(6, cell.weekday)
        assertEquals(bench, cell.exerciseId)
        assertEquals(0.8, cell.rate)
        assertEquals(listOf("벤치", "스쿼트"), p.exercises.map { it.nameKo })
    }

    @Test
    fun success_patterns_rest_day_buckets_use_previous_session_date_even_outside_the_window() {
        // 이력: 2026-01-01 (창 밖) 세션, 이후 매 3일 쉬는 세션 없음. 창은 4주(11/2~)
        val old = LocalDate.of(2026, 10, 30) // 창 밖(창 시작 11/2), 직전 세션 역할
        val data = ArrayList<ASetRow>()
        data += row(old, targetReps = 5, session = UUID(2, 0))
        // 11/1 쉰 날 1일(10/30 → 11/1 사이 하루 쉼)은 창 밖. 창 안: 11/2(0일 쉼), 11/4(1일), 11/8(3일 → 2PLUS)
        fun day(d: LocalDate, n: Int, ok: Boolean) = repeat(n) { data += row(d, reps = if (ok) 5 else 1, targetReps = 5, session = UUID(3, d.toEpochDay())) }
        day(LocalDate.of(2026, 11, 1), 1, true)
        day(LocalDate.of(2026, 11, 2), 10, true)   // 직전 11/1 → 0일
        day(LocalDate.of(2026, 11, 4), 10, false)  // 직전 11/2 → 1일
        day(LocalDate.of(2026, 11, 9), 12, true)   // 직전 11/4 → 4일 → 2PLUS
        val p = successPatterns(data, name, today, 5) // 창 시작 11/2
        assertEquals(listOf("0", "1", "2PLUS"), p.restDays.map { it.bucket })
        assertEquals(1.0, p.restDays[0].rate)
        assertEquals(0.0, p.restDays[1].rate)
        assertEquals(12, p.restDays[2].sets)
    }

    @Test
    fun success_patterns_omit_buckets_under_ten_sets_and_bucket_readiness() {
        val data = ArrayList<ASetRow>()
        data += row(today.minusDays(10), targetReps = 5, session = UUID(4, 0)) // 첫 세션은 쉰 날 계산 불가
        repeat(9) { data += row(today.minusDays(8), targetReps = 5, readiness = 2.0, session = UUID(4, 1)) } // 9개: 제외
        repeat(10) { data += row(today.minusDays(6), targetReps = 5, reps = if (it < 3) 1 else 5, readiness = 4.67, session = UUID(4, 2)) }
        val p = successPatterns(data, name, today, 8)
        assertEquals(listOf("HIGH"), p.readiness.map { it.bucket })
        assertEquals(0.7, p.readiness.single().rate)
        assertEquals("LOW", readinessBucket(2.49))
        assertEquals("MID", readinessBucket(2.5))
        assertEquals("MID", readinessBucket(3.49))
        assertEquals("HIGH", readinessBucket(3.5))
    }

    // ------------------------------------------------------------ 부위 피로도

    private val now = Instant.parse("2026-11-30T03:00:00Z")

    private fun fatigueSet(at: Instant, rpe: Double? = 8.0, primary: String = "CHEST", secondary: List<String> = emptyList(), type: String = "BARBELL", w: Double? = 80.0, ex: UUID = bench) =
        row(at.atZone(zone).toLocalDate(), ex = ex, w = w, reps = 5, rpe = rpe, primary = primary, secondary = secondary, at = at, type = type, session = UUID(5, at.epochSecond))

    @Test
    fun halflife_depends_on_muscle_size() {
        assertEquals(48.0, halfLifeHours("QUADS"))
        assertEquals(36.0, halfLifeHours("SHOULDERS"))
        assertEquals(24.0, halfLifeHours("BICEPS"))
        assertEquals(36.0, halfLifeHours("UNKNOWN_CODE"))
    }

    @Test
    fun one_rpe8_set_gives_low_score_because_of_the_reference_floor() {
        val m = buildFatigueModel(listOf(fatigueSet(now.minusSeconds(3600))), formula, now, zone)
        val c = m.items().single { it.muscle == "CHEST" }
        // 0.8 × 0.5^(1/48) = 0.7888 → 0.7888 ÷ 4 = 19.7 → 20
        assertEquals(20, c.score)
        assertEquals(4.0, c.referenceLoad)
        assertEquals(0, c.hoursToRecovered)
        assertEquals(14, c.series.size)
        assertEquals(20, c.series.last().score)
    }

    @Test
    fun secondary_muscles_get_half_load_and_decay_by_their_own_halflife() {
        val at = now.minusSeconds(48 * 3600)
        val m = buildFatigueModel(listOf(fatigueSet(at, rpe = 10.0, secondary = listOf("TRICEPS", "CHEST"))), formula, now, zone)
        val items = m.items().associateBy { it.muscle }
        assertEquals(0.5, items.getValue("CHEST").rawLoad, 0.01)               // 1.0 × 0.5^(48/48)
        assertEquals(0.5 * Math.pow(0.5, 48.0 / 36.0), items.getValue("TRICEPS").rawLoad, 0.01) // 0.5 × 0.5^(48/36)
        assertEquals(2, items.size) // 주동근과 같은 보조 코드는 중복으로 세지 않음
    }

    @Test
    fun heavy_session_caps_at_100_and_reports_recovery_hours() {
        val at = now.minusSeconds(60)
        val sets = List(10) { fatigueSet(at, rpe = 10.0) }
        val c = buildFatigueModel(sets, formula, now, zone).items().single()
        assertEquals(100, c.score)
        // raw ≈ 10 → 29.5% × 4.0 = 1.18 까지: 48 × log2(10 ÷ 1.18) ≈ 148시간
        assertTrue(c.hoursToRecovered in 146..150, "hours=${c.hoursToRecovered}")
    }

    @Test
    fun intensity_falls_back_to_percent_e1rm_then_default_and_cardio_is_excluded() {
        val h = E1rmHistory(listOf(row(today, w = 100.0, reps = 1)), formula)
        assertEquals(0.5, setIntensity(row(today, w = 50.0, reps = 5, rpe = null), h))
        assertEquals(0.8, setIntensity(row(today, w = 50.0, rpe = 8.0), h))
        assertEquals(0.3, setIntensity(row(today, w = 10.0, rpe = null), h)) // 0.3 으로 자름
        assertEquals(FATIGUE_DEFAULT_INTENSITY, setIntensity(row(today, ex = squat, w = null, rpe = null), h))
        assertTrue(buildFatigueModel(listOf(fatigueSet(now.minusSeconds(60), type = "CARDIO", primary = "CARDIO")), formula, now, zone).items().isEmpty())
        assertTrue(buildFatigueModel(listOf(fatigueSet(now.minusSeconds(60), primary = "FULL_BODY")), formula, now, zone).items().isEmpty())
    }

    @Test
    fun no_sets_means_no_muscles_and_no_conflicts() {
        val m = buildFatigueModel(emptyList(), formula, now, zone)
        assertTrue(m.items().isEmpty())
        assertEquals(0, m.score("CHEST", now))
        assertTrue(conflictMuscles(m, listOf("CHEST"), today.plusDays(1)).isEmpty())
        assertNull(m.topAverage(3))
    }

    @Test
    fun reference_is_p90_of_training_day_peaks_when_enough_days_else_floor() {
        // 40일 전부터 이틀 간격 12일: 하루 10세트 RPE 10 → 일 최고 ≈ 10
        val sets = ArrayList<ASetRow>()
        for (i in 0 until 12) {
            val at = now.minusSeconds((40L - 3L * i) * 24 * 3600 - 7200)
            repeat(10) { sets += fatigueSet(at, rpe = 10.0) }
        }
        val c = buildFatigueModel(sets, formula, now, zone).items().singleOrNull()
        // 마지막 세션이 4일 전 → 14일 안에 있어 목록에 있다
        assertNotNull(c)
        // 일 최고 부하에는 앞선 훈련 이월분이 쌓여 10 보다 크다(정상 상태 ≈ 15.5)
        assertTrue(c.referenceLoad > 14.5 && c.referenceLoad < 15.6, "ref=${c.referenceLoad}")
        // 훈련일이 3일뿐이면 바닥 4.0
        val few = (0 until 3).flatMap { i -> List(10) { fatigueSet(now.minusSeconds((10L - 2L * i) * 24 * 3600), rpe = 10.0) } }
        assertEquals(4.0, buildFatigueModel(few, formula, now, zone).items().single().referenceLoad)
    }

    @Test
    fun conflicts_predict_decayed_score_at_the_planned_noon_and_filter_below_50() {
        val at = now.minusSeconds(60)
        val sets = List(10) { fatigueSet(at, rpe = 10.0) } + List(1) { fatigueSet(at, rpe = 8.0, primary = "BICEPS") }
        val m = buildFatigueModel(sets, formula, now, zone)
        val tomorrow = today.plusDays(1)
        val c = conflictMuscles(m, listOf("CHEST", "BICEPS", "QUADS", "CHEST"), tomorrow)
        assertEquals(listOf("CHEST"), c.map { it.muscle }) // 이두는 낮고, 대퇴사두는 부하 없음
        assertEquals(100, c.single().predictedScore)
        // 충분히 지난 뒤(10일 후)에는 회복
        assertTrue(conflictMuscles(m, listOf("CHEST"), today.plusDays(10)).isEmpty())
        // 예정 시각: 날짜의 정오, 오늘이고 정오가 지났으면 지금
        assertEquals(Instant.parse("2026-11-30T12:00:00Z"), plannedInstant(today, now, zone))
        val late = Instant.parse("2026-11-30T15:00:00Z")
        assertEquals(late, plannedInstant(today, late, zone))
        assertEquals(Instant.parse("2026-12-01T12:00:00Z"), plannedInstant(tomorrow, now, zone))
    }

    @Test
    fun score_uses_rounding_and_series_has_peak_per_day() {
        val d3 = now.minusSeconds(3L * 24 * 3600)
        val m = buildFatigueModel(List(5) { fatigueSet(d3, rpe = 10.0) }, formula, now, zone)
        val series = m.items().single().series
        assertEquals(14, series.size)
        assertEquals("2026-11-17", series.first().date)
        assertEquals("2026-11-30", series.last().date)
        // 3일 전(11/27) 일 최고 = 5.0 ÷ 4.0 → 100(상한), 오늘은 5 × 0.5^(3/1·) 감쇠
        assertEquals(100, series.first { it.date == "2026-11-27" }.score)
        assertTrue(series.last().score < 100)
        assertEquals(0, series.first().score)
    }

    // ------------------------------------------------------------ 프로그램 회고

    private fun input(
        status: String = "FINISHED", start: String = "2026-09-01", finished: String? = "2026-10-12", dpw: Double = 4.0,
        done: Set<Int> = emptySet(), skipped: Set<Int> = emptySet(), last: String? = null, id: UUID = UUID(7, 7),
    ) = ProgramInput(id, UUID(8, 8), "프로그램", status, LocalDate.parse(start), finished?.let { LocalDate.parse(it) }, dpw, done, skipped, last?.let { LocalDate.parse(it) })

    @Test
    fun review_attendance_uses_expected_sessions_and_caps_at_one() {
        // 9/1 ~ 10/12 = 42일 = 6주 → planned 24
        val r = reviewProgram(input(done = (1..18).toSet(), skipped = setOf(19, 20)), emptyList(), today, formula, zone, name)
        assertEquals(6, r.weeks)
        assertEquals(Attendance(18, 2, 24, 0.75), r.attendance)
        assertEquals("2026-10-12", r.endDate)
        // 건너뛴 회차가 완료와 겹치면 skipped 에서 뺀다, 비율은 1 을 넘지 않는다
        val over = reviewProgram(input(done = (1..30).toSet(), skipped = setOf(1)), emptyList(), today, formula, zone, name)
        assertEquals(0, over.attendance.skipped)
        assertEquals(1.0, over.attendance.rate)
        assertNull(reviewProgram(input(dpw = 0.0), emptyList(), today, formula, zone, name).attendance.rate)
    }

    @Test
    fun review_end_reference_depends_on_status() {
        val active = reviewProgram(input(status = "ACTIVE", start = "2026-11-02", finished = null), emptyList(), today, formula, zone, name)
        assertEquals(5, active.weeks) // 11/2 ~ 11/30 = 29일 → 5주
        assertNull(active.endDate)
        val paused = reviewProgram(input(status = "PAUSED", start = "2026-11-02", finished = null, last = "2026-11-10"), emptyList(), today, formula, zone, name)
        assertEquals(2, paused.weeks) // 9일 → 2주
        assertEquals(1, reviewProgram(input(status = "PAUSED", start = "2026-11-02", finished = null), emptyList(), today, formula, zone, name).weeks)
    }

    @Test
    fun review_set_success_and_most_failed_exercise_need_six_target_sets() {
        val id = UUID(7, 7)
        val ohp = UUID(9, 1)
        val sets = List(6) { row(LocalDate.of(2026, 9, 10), ex = ohp, targetReps = 5, reps = if (it < 2) 3 else 5, instance = id, session = UUID(10, it.toLong())) } +
            List(6) { row(LocalDate.of(2026, 9, 11), targetReps = 5, reps = 5, instance = id, session = UUID(11, it.toLong())) } +
            List(5) { row(LocalDate.of(2026, 9, 12), ex = squat, primary = "QUADS", targetReps = 5, reps = 1, instance = id, session = UUID(12, it.toLong())) } +
            List(4) { row(LocalDate.of(2026, 9, 13), targetReps = 5, reps = 1, instance = UUID(1, 1), session = UUID(13, it.toLong())) } // 다른 인스턴스
        val r = reviewProgram(input(), sets, today, formula, zone, name)
        assertEquals(17, r.setSuccess.sets)
        assertEquals(10, r.setSuccess.successes)
        assertEquals(0.588, r.setSuccess.rate)
        // 스쿼트는 5세트(표본 부족), 벤치는 100% → 오버헤드(기타)만 후보
        val f = r.mostFailedExercise!!
        assertEquals(ohp, f.exerciseId)
        assertEquals(6, f.sets)
        assertEquals(0.667, f.successRate)
    }

    @Test
    fun review_big3_totals_and_gain_per_week_need_all_three_lifts_and_four_weeks() {
        val lifts = Big3.lifts.map { it.second }
        val id = UUID(7, 7)
        val s = ArrayList<ASetRow>()
        fun at(date: String, kg: List<Double>) = kg.forEachIndexed { i, v -> s += row(LocalDate.parse(date), ex = lifts[i], w = v, reps = 1, instance = id, session = UUID(20, (date + i).hashCode().toLong())) }
        at("2026-09-02", listOf(100.0, 80.0, 120.0)) // 시작 창 [8/11, 9/7]
        at("2026-10-10", listOf(110.0, 85.0, 130.0)) // 끝 창 [9/15, 10/12]
        val r = reviewProgram(input(id = id), s, today, formula, zone, name)
        assertEquals(300.0, r.big3.startKg)
        assertEquals(325.0, r.big3.endKg)
        assertEquals(4.17, r.big3.gainPerWeekKg) // 25 ÷ 6주
        // 한 종목이 없으면 합계 없음
        val missing = reviewProgram(input(id = id), s.filter { it.exerciseId != lifts[2] }, today, formula, zone, name)
        assertNull(missing.big3.startKg)
        assertNull(missing.big3.gainPerWeekKg)
        // 28일 미만이면 gain 없음
        val shortRun = reviewProgram(input(id = id, finished = "2026-09-20"), s, today, formula, zone, name)
        assertNull(shortRun.big3.gainPerWeekKg)
    }

    @Test
    fun review_end_fatigue_averages_the_fatigue_built_up_before_each_of_the_last_three_sessions() {
        val id = UUID(7, 7)
        fun session(n: Int, hour: Int) = List(10) {
            row(LocalDate.of(2026, 10, 10), rpe = 10.0, at = Instant.parse("2026-10-10T0$hour:00:00Z"), instance = id, session = UUID(30, n.toLong()))
        }
        // 첫 세션 하나뿐이면 시작 직전에는 쌓인 것이 없다
        assertEquals(EndFatigue(0, "LOW"), reviewProgram(input(id = id), session(1, 1), today, formula, zone, name).endFatigue)
        // 1시간 간격 네 번: 마지막 세 번의 직전(앞에 1·2·3 세션 분량, 모두 기준 부하를 넘어 100점)
        val sets = (1..4).flatMap { session(it, it) }
        val r = reviewProgram(input(id = id), sets, today, formula, zone, name)
        assertEquals(EndFatigue(100, "HIGH"), r.endFatigue)
        assertNull(reviewProgram(input(id = id), emptyList(), today, formula, zone, name).endFatigue)
        assertEquals("LOW", fatigueLevel(29))
        assertEquals("MODERATE", fatigueLevel(30))
        assertEquals("HIGH", fatigueLevel(50))
    }

    @Test
    fun review_highlights_pick_best_gain_most_consistent_and_failed_exercise() {
        fun item(id: UUID, weeks: Int, rate: Double?, gain: Double?) = ProgramReviewItem(
            id, UUID(0, 0), "p", "FINISHED", "2026-01-01", null, weeks, Attendance(1, 0, 1, rate), SuccessTotal(0, 0), Big3Change(null, null, gain),
        )
        val a = item(UUID(1, 1), 10, 0.9, 2.0)
        val b = item(UUID(2, 2), 10, 0.95, 3.5)
        val short = item(UUID(3, 3), 2, 1.0, 9.0)
        val h = reviewHighlights(listOf(a, b, short), emptyList(), name)
        assertEquals(UUID(2, 2), h.bestGain!!.instanceId)
        assertEquals(UUID(2, 2), h.mostConsistent!!.instanceId)
        assertNull(h.mostFailedExercise)
        assertNull(reviewHighlights(emptyList(), emptyList(), name).bestGain)
    }

    // ------------------------------------------------------------ 단위

    @Test
    fun values_are_kg_regardless_of_display_units() {
        // 135lb = 61.23kg 저장값 그대로 e1RM·강도를 계산한다(lb 변환은 앱)
        val kg = 61.23
        assertEquals(r2(kg * (1 + 5.0 / 30)), r2(row(today, w = kg, reps = 5).e1rm(formula)!!))
    }
}
