package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.records.Big3
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.5/analysis-overview.md 순수 계산(OverviewCalc.kt)과 analysis.md 수정 규칙. 오늘 = 2026-12-29(화) */
class OverviewCalcTest {
    private val today = LocalDate.of(2026, 12, 29)
    private val monday = LocalDate.of(2026, 12, 28)
    private val formula = E1rmFormula.EPLEY
    private val ex = UUID(1, 1)

    private fun set(
        date: LocalDate, w: Double? = 100.0, reps: Int? = 5, exercise: UUID = ex, duration: Int? = null,
        assisted: Boolean = false, targetReps: Int? = null, targetWeight: Double? = null,
    ) = ASetRow(
        sessionId = UUID.nameUUIDFromBytes("$date/$exercise".toByteArray()), date = date,
        at = date.atTime(10, 0).toInstant(ZoneOffset.UTC), exerciseId = exercise, type = "BARBELL", primary = "CHEST",
        secondary = emptyList(), weightKg = w, reps = reps, durationSec = duration, rpe = null,
        targetReps = targetReps, targetWeightKg = targetWeight, assisted = assisted,
    )

    /** 주 1회, 마지막이 어제 */
    private fun weekly(vararg kg: Double) = kg.mapIndexed { i, w -> set(today.minusDays(1).minusWeeks((kg.size - 1 - i).toLong()), w) }

    private fun progress(sets: List<ASetRow>, light: Set<LocalDate> = emptySet()) = exerciseProgress(ex, "종목", sets, light, 80.0)!!

    // ------------------------------------------------------------ 종목 상태

    @Test
    fun exercise_status_uses_the_two_to_three_session_rule_without_warnings() {
        assertEquals("NEW", progress(weekly(100.0)).status)
        assertNull(progress(weekly(100.0)).baseline)
        assertEquals("UP", progress(weekly(100.0, 101.0)).status)
        assertEquals("SAME", progress(weekly(100.0, 98.0)).status)
        val down = progress(weekly(100.0, 100.0, 90.0))
        assertEquals("DOWN", down.status)
        assertNull(down.stalledWeeks)
        assertEquals("FIRST", progress(weekly(100.0, 101.0)).baselineKind)
    }

    @Test
    fun exercise_with_four_sessions_can_be_stalled_or_down_and_counts_weeks_from_the_best() {
        val stalled = progress(weekly(100.0, 100.0, 100.0, 100.0, 100.0))
        assertEquals("STALLED", stalled.status)
        assertEquals(4, stalled.stalledWeeks)
        assertEquals("WEEKS_AGO", stalled.baselineKind)
        assertEquals(today.minusDays(1).minusWeeks(3).toString(), stalled.baseline!!.date)
        assertEquals(0.0, stalled.deltaKg)
        assertEquals("UP", progress(weekly(100.0, 100.0, 100.0, 100.0, 105.0)).status)
        assertEquals("DOWN", progress(weekly(110.0, 90.0, 90.0, 90.0)).status)
        // 최고를 처음 낸 지 3주가 안 되면 정체가 아니다
        val twoWeeks = progress(listOf(15L, 8L, 4L, 1L).map { set(today.minusDays(it), 100.0) })
        assertEquals("SAME", twoWeeks.status)
        assertNull(twoWeeks.stalledWeeks)
        val short = (0..3).map { set(today.minusDays(3L - it), 100.0) }
        assertEquals("SAME", progress(short).status)
    }

    @Test
    fun light_week_sessions_are_left_out_of_the_comparison() {
        val sets = weekly(100.0, 101.0, 102.0, 70.0)
        val lightWeek = setOf(com.fitlog.stats.mondayOf(today.minusDays(1)))
        // 가벼운 주를 빼면 3개 → 남은 세션끼리 비교(하락 아님)
        assertEquals("UP", progress(sets, lightWeek).status)
        assertEquals("DOWN", progress(weekly(100.0, 101.0, 102.0, 70.0, 70.0, 70.0)).status)
    }

    @Test
    fun baseline_skips_light_weeks_when_there_is_another_candidate() {
        val sets = weekly(100.0, 101.0, 60.0, 102.0, 103.0, 104.0)
        // 마지막보다 3주 앞선 주(60)가 가벼운 주면 그 앞 주를 기준으로 삼는다
        assertEquals(60.0, progress(sets).baseline!!.weightKg)
        val light = setOf(com.fitlog.stats.mondayOf(sets[2].date))
        assertEquals(101.0, progress(sets, light).baseline!!.weightKg)
    }

    @Test
    fun exercises_named_by_the_decision_come_first_then_warnings_with_main_lifts_first() {
        fun item(n: Long, status: String, weeks: Int? = null, id: UUID = UUID(9, n)) =
            OvExercise(id, "종목$n", "NORMAL", 5, status, last = OvSetPoint("2026-12-28"), stalledWeeks = weeks)
        val list = listOf(
            item(1, "NEW"), item(2, "SAME"), item(3, "UP"), item(4, "STALLED", 9), item(5, "DOWN", 3),
            item(6, "STALLED", 3, Big3.SQUAT), item(7, "STALLED", 5),
        )
        val order = listOf("종목5", "종목6", "종목4", "종목7", "종목3", "종목2", "종목1")
        assertEquals(order, sortExercises(list, emptyMap()).map { it.nameKo })
        val named = sortExercises(list, emptyMap(), setOf(UUID(9, 2), UUID(9, 7)))
        assertEquals(listOf("종목7", "종목2", "종목5", "종목6"), named.take(4).map { it.nameKo })
    }

    @Test
    fun exercise_meaning_covers_assisted_bodyweight_and_duration() {
        val assisted = progress(listOf(set(today.minusDays(30), 40.0, assisted = true), set(today.minusDays(1), 30.0, assisted = true)))
        assertEquals("ASSISTED", assisted.meaning)
        assertEquals("UP", assisted.status)
        assertEquals(-10.0, assisted.deltaKg)
        val body = progress(listOf(set(today.minusDays(30), null, 8), set(today.minusDays(1), null, 10)))
        assertEquals("BODYWEIGHT", body.meaning)
        assertEquals(2, body.deltaReps)
        assertNull(body.last.weightKg)
        val time = progress(listOf(set(today.minusDays(30), null, null, duration = 60), set(today.minusDays(1), null, null, duration = 90)))
        assertEquals("DURATION", time.meaning)
        assertEquals(30, time.deltaSec)
        assertEquals("UP", time.status)
        assertNull(exerciseProgress(ex, "x", emptyList(), emptySet(), 80.0))
    }

    // ------------------------------------------------------------ 흐름

    @Test
    fun light_weeks_need_four_samples_and_are_judged_separately_for_past_and_future() {
        fun w(n: Long) = monday.minusWeeks(n)
        val done = mapOf(w(5) to 30, w(4) to 30, w(3) to 10, w(2) to 30, w(1) to 30)
        assertEquals(setOf(w(3)), pastLightWeeks(done, monday))
        assertEquals(2, weeksSinceLight(done, setOf(w(3)), monday))
        assertTrue(pastLightWeeks(done.filterKeys { it >= w(3) }, monday).isEmpty())

        val days = (0..5).map { PlanDayRow(it + 1, monday.plusWeeks(it.toLong()), listOf(PlanExercise(ex, List(if (it == 4) 4 else 20) { PlanSet(5, 100.0) }))) }
        // 반복형(끝 미포함)은 마지막 계획 주를 뺀다
        assertEquals((1L..4L).map { monday.plusWeeks(it) }, intactPlanWeeks(days, monday, includeLast = false))
        assertEquals(5, intactPlanWeeks(days, monday, includeLast = true).size)
        val planned = days.associate { it.date to it.setCount }
        assertEquals(setOf(monday.plusWeeks(4)), futureLightWeeks(intactPlanWeeks(days, monday, false), planned))
        assertTrue(futureLightWeeks(intactPlanWeeks(days.take(4), monday, false), planned).isEmpty())
    }

    @Test
    fun flow_is_trimmed_to_sixteen_weeks_keeping_at_most_eight_past() {
        val long = (-20L..20L).map { monday.plusWeeks(it) }
        val t = trimFlowWeeks(long, monday)
        assertEquals(16, t.size)
        assertEquals(monday.minusWeeks(8), t.first())
    }

    @Test
    fun unjudged_weeks_bridge_a_run_of_light_weeks() {
        fun w(n: Long) = monday.plusWeeks(n)
        // 피킹: 지난 주·이번 주·다음 주가 적고 온전한 계획 주는 4주 미만
        val done = mapOf(w(-5) to 30, w(-4) to 30, w(-3) to 30, w(-2) to 30, w(-1) to 10, w(0) to 4)
        val planned = mapOf(w(0) to 6, w(1) to 10)
        val bridge = bridgeWeeks(listOf(w(1)), planned, done, monday)
        assertEquals(setOf(w(0), w(1)), bridge)
        assertTrue(withoutLongRuns(pastLightWeeks(done, monday), bridge).isEmpty())
        // 온전한 계획 주가 4주 이상이면 그 경계를 쓰고, 앞으로의 주는 판정 대상이라 다리에 넣지 않는다
        val intact = (1L..4L).map { w(it) }
        assertEquals(setOf(w(0)), bridgeWeeks(intact, intact.associateWith { 20 } + (w(0) to 6), done, monday))
        assertTrue(bridgeWeeks(listOf(w(1)), planned, emptyMap(), monday).isEmpty())
    }

    @Test
    fun back_and_lats_count_as_one_group() {
        assertEquals(1.0, backGroupCredit("BACK", listOf("LATS")))
        assertEquals(1.0, backGroupCredit("LATS", emptyList()))
        assertEquals(0.5, backGroupCredit("HAMSTRINGS", listOf("BACK", "LATS")))
        assertEquals(0.0, backGroupCredit("CHEST", listOf("TRICEPS")))
    }

    private fun weeksOf(vararg kg: Double, ids: List<UUID> = listOf(Big3.SQUAT, Big3.BENCH)) =
        kg.mapIndexed { i, v -> monday.plusWeeks(i.toLong()) to ids.associateWith { v } }.toMap()

    private fun intensity(best: Map<LocalDate, Map<UUID, Double>>, needed: Int = 2) =
        intensityLightWeeks(best.keys.toList(), best, needed)

    @Test
    fun volume_drops_of_three_or_more_weeks_are_a_phase_not_a_recovery_week() {
        fun w(n: Long) = monday.plusWeeks(n)
        assertEquals(setOf(w(1), w(2)), withoutLongRuns(setOf(w(1), w(2))))
        assertTrue(withoutLongRuns(setOf(w(9), w(10), w(11), w(12))).isEmpty())
        assertEquals(setOf(w(1)), withoutLongRuns(setOf(w(1), w(5), w(6), w(7))))
        // 판정하지 않는 이번 주도 이어짐에는 센다
        assertTrue(withoutLongRuns(setOf(w(-1), w(1)), bridge = setOf(w(0))).isEmpty())
    }

    @Test
    fun intensity_rule_catches_a_deload_that_keeps_the_set_count() {
        assertEquals(setOf(monday.plusWeeks(3)), intensity(weeksOf(100.0, 100.0, 100.0, 70.0, 100.0)))
        // 선형 증량과 10% 디로드는 회복주가 아니다
        assertTrue(intensity(weeksOf(100.0, 102.5, 105.0, 107.5, 110.0)).isEmpty())
        assertTrue(intensity(weeksOf(100.0, 100.0, 100.0, 90.0)).isEmpty())
        // 종목 1개뿐인 주는 판정하지 않는다(주요 종목이 1개뿐이면 판정)
        val one = weeksOf(100.0, 100.0, 100.0, 70.0, ids = listOf(Big3.SQUAT))
        assertTrue(intensity(one).isEmpty())
        assertEquals(setOf(monday.plusWeeks(3)), intensity(one, needed = 1))
        // 3주 이상 이어지면 회복주가 아니다(앞의 회복주는 견주지 않는다)
        assertTrue(intensity(weeksOf(100.0, 100.0, 100.0, 70.0, 70.0, 70.0, 70.0)).isEmpty())
    }

    // ------------------------------------------------------------ 근력 예상

    @Test
    fun plan_estimate_prefers_the_lift_itself_and_then_the_closest_ratio() {
        val near = UUID(2, 2)
        val far = UUID(3, 3)
        val children = mapOf(near to 0.9, far to 0.35, UUID(4, 4) to 0.1)
        fun day(id: UUID, w: Double) = PlanDayRow(1, today, listOf(PlanExercise(id, listOf(PlanSet(8, w, 2.0)))))
        val own = planEstimate(listOf(day(near, 60.0), day(Big3.BENCH, 60.0)), Big3.BENCH, children, formula)!!
        assertEquals(Big3.BENCH, own.exerciseId)
        assertEquals(80.0, own.kg) // 60 × (1 + 10/30)
        val child = planEstimate(listOf(day(far, 30.0), day(near, 45.0)), Big3.BENCH, children, formula)!!
        assertEquals(near, child.exerciseId)
        assertEquals(66.67, child.kg) // 45 × 4/3 ÷ 0.9
        assertNull(planEstimate(listOf(day(UUID(4, 4), 30.0)), Big3.BENCH, children, formula))
        // 여유 포함 횟수는 20회까지
        assertEquals(planE1rm(formula, PlanSet(20, 30.0, 0.0)), planE1rm(formula, PlanSet(19, 30.0, 5.0)))
    }

    @Test
    fun trend_forecast_needs_four_weeks_and_caps_the_weekly_change() {
        assertNull(trendForecast(listOf(100.0, 101.0, 102.0, null), 102.0, "SAME", today))
        val f = trendForecast(listOf(100.0, 110.0, 120.0, 130.0), 130.0, "UP", today)!!
        assertEquals("TREND", f.kind)
        assertEquals(135.2, f.kg) // 주당 1%(1.3kg) × 4
        assertEquals(today.plusWeeks(4).toString(), f.date)
        assertEquals(130.0, trendForecast(listOf(100.0, 110.0, 120.0, 130.0), 130.0, "STALLED", today)!!.kg)
        // 상태 칩과 어긋나는 방향으로는 예상하지 않는다
        val falling = listOf(130.0, 120.0, 110.0, 100.0)
        assertEquals(100.0, trendForecast(falling, 100.0, "UP", today)!!.kg)
        assertEquals(96.0, trendForecast(falling, 100.0, "DOWN", today)!!.kg)
        assertEquals(130.0, trendForecast(falling.reversed(), 130.0, "DOWN", today)!!.kg)
    }

    @Test
    fun plan_forecast_needs_separate_windows_and_growth_and_is_capped() {
        fun days(last: Double) = (0..7).map {
            PlanDayRow(it + 1, monday.plusDays(1).plusWeeks(it.toLong()), listOf(PlanExercise(ex, listOf(PlanSet(5, if (it >= 6) last else 100.0)))))
        }
        val f = planForecast(days(150.0), listOf(ex), 2, 100.0, false, today, formula)!!
        assertEquals(107.0, f.kg) // 마지막 계획 주까지 7주 → 7% 상한
        assertEquals(monday.plusWeeks(7).plusDays(6).toString(), f.date)
        assertEquals(101.65, f.lowKg)
        assertNull(planForecast(days(100.0), listOf(ex), 2, 100.0, false, today, formula))
        assertNull(planForecast(days(150.0).take(3), listOf(ex), 2, 100.0, false, today, formula))
    }

    // ------------------------------------------------------------ 몸

    private fun body(daysAgo: Long, kg: Double?, fat: Double? = null) = BodyPoint(today.minusDays(daysAgo), kg, fat, null, null)

    private fun status(vararg p: BodyPoint) = bodyOverview(p.toList(), monday.minusWeeks(11), today)

    @Test
    fun body_status_follows_the_order_of_the_contract() {
        assertEquals("NO_DATA", status().status)
        assertEquals("SINGLE", status(body(1, 90.0)).status)
        assertEquals("SINGLE", status(body(3, 91.0), body(1, 90.0)).status)
        val fast = status(body(15, 90.0), body(1, 86.0))
        assertEquals("FAST_LOSS", fast.status)
        assertEquals("WEIGHT_DOWN", status(body(35, 90.0), body(1, 89.0)).status)
        assertEquals("WEIGHT_UP", status(body(35, 89.0), body(1, 90.0)).status)
        assertEquals("STABLE", status(body(35, 90.0), body(1, 90.2)).status)
        assertEquals("LOSING_MOSTLY_FAT", status(body(35, 92.0, 26.0), body(1, 91.0, 25.0)).status)
        assertEquals("LOSING_LEAN", status(body(35, 92.0, 25.0), body(1, 91.0, 25.0)).status)
        assertEquals("GAINING_MOSTLY_LEAN", status(body(35, 90.0, 20.0), body(1, 91.0, 20.0)).status)
        assertEquals("GAINING_FAT", status(body(35, 90.0, 20.0), body(1, 91.0, 21.0)).status)
        // 체지방률만 잰 날은 3일 안의 체중을 쓴다. 창 밖의 값만 있으면 그 하나
        val c = status(body(36, 92.0), body(35, null, 26.0), body(1, 91.0, 25.0)).composition!!
        assertEquals(92.0, c.from.weightKg)
        val old = status(body(200, 80.0))
        assertEquals(80.0, old.weightKg)
        assertEquals(1, old.series.size)
    }

    // ------------------------------------------------------------ 판단

    private fun input(
        program: DecisionProgram? = program(), targets: List<TargetStat> = listOf(TargetStat(ex, "컬", 30, 30)),
        exercises: List<OvExercise> = emptyList(), typical: Map<String, Double> = JUDGED_MUSCLES.associateWith { 12.0 },
        finishedWeeks: Int = 8, fatigue: Boolean = false, since: Int = 2, lightSoon: Boolean = false, next: Int? = null,
        lightNow: Boolean = false,
    ) = DecisionInput(true, program, finishedWeeks, fatigue, since, lightSoon, next, targets, exercises, "PLAN", typical, null, lightNow)

    private fun program(completed: Int = 20, rate: Double = 1.0, ends: Boolean = false, planned: Int = 20) =
        DecisionProgram(4, completed, ends, planned, rate, 40, 2.4)

    private fun OvDecision.item(key: String) = items.single { it.key == key }

    private fun stuck(id: UUID, weeks: Int) = OvExercise(id, "정체", "NORMAL", 5, "STALLED", last = OvSetPoint("2026-12-28"), stalledWeeks = weeks)

    @Test
    fun decision_is_keep_going_when_nothing_needs_to_change() {
        val d = decide(input(exercises = listOf(stuck(ex, 2))))
        assertEquals("KEEP_GOING", d.headline)
        assertEquals(0, d.changes)
        assertNull(d.sessionsToJudge)
        assertEquals(listOf("DELOAD", "INTENSITY", "EXERCISE", "VOLUME", "DAYS"), d.items.map { it.key })
        assertEquals("NOT_NEEDED", d.item("DELOAD").reason)
        assertEquals("SUCCESS_HIGH", d.item("INTENSITY").reason)
        assertEquals("NONE_STUCK", d.item("EXERCISE").reason)
        assertEquals("IN_RANGE", d.item("VOLUME").reason)
        assertEquals("ATTENDANCE_OK", d.item("DAYS").reason)
    }

    @Test
    fun decision_puts_changes_first_and_holds_volume_while_recovering() {
        val low = JUDGED_MUSCLES.associateWith { 12.0 } + mapOf("HAMSTRINGS" to 3.0, "BICEPS" to 2.0, "CHEST" to 6.0)
        val add = decide(input(typical = low))
        assertEquals("VOLUME", add.items.first().key)
        assertEquals(listOf("HAMSTRINGS", "CHEST"), add.item("VOLUME").muscles)
        assertEquals(4, add.item("VOLUME").sets)
        assertEquals("ADJUST", add.headline)
        val held = decide(input(typical = low, fatigue = true))
        assertEquals("FATIGUE_SIGNALS", held.item("DELOAD").reason)
        assertEquals("HOLD_FOR_RECOVERY", held.item("VOLUME").reason)
        assertEquals("REDUCE", decide(input(program = program(rate = 0.5))).item("DAYS").action)
        assertEquals(2, decide(input(program = program(rate = 0.5))).item("DAYS").days)
        assertEquals("ABOVE_RANGE", decide(input(typical = JUDGED_MUSCLES.associateWith { 24.0 })).item("VOLUME").reason)
        // 등은 BACK 키로 합쳐 센 값을 받는다(LATS 키는 보지 않는다)
        val back = JUDGED_MUSCLES.associateWith { 12.0 } + mapOf("BACK" to 9.0, "LATS" to 1.0)
        assertEquals("IN_RANGE", decide(input(typical = back)).item("VOLUME").reason)
    }

    @Test
    fun decision_intensity_exercise_and_deload_rules() {
        assertEquals("NEED_SETS", decide(input(targets = listOf(TargetStat(ex, "a", 12, 12)))).item("INTENSITY").reason)
        assertEquals(8, decide(input(targets = listOf(TargetStat(ex, "a", 12, 12)))).item("INTENSITY").count)
        assertEquals("SUCCESS_LOW", decide(input(targets = listOf(TargetStat(ex, "a", 30, 20)))).item("INTENSITY").reason)
        val lift = listOf(TargetStat(Big3.SQUAT, "스쿼트", 10, 6), TargetStat(ex, "a", 30, 30))
        assertEquals("LIFT_SUCCESS_LOW", decide(input(targets = lift)).item("INTENSITY").reason)
        assertEquals("CHANGE_REPS", decide(input(exercises = listOf(stuck(Big3.SQUAT, 3)))).item("INTENSITY").action)
        assertEquals("STALLED", decide(input(exercises = listOf(stuck(ex, 4)))).item("EXERCISE").reason)
        val acc = listOf(TargetStat(ex, "a", 6, 3), TargetStat(Big3.SQUAT, "s", 40, 40))
        assertEquals("REPLACE", decide(input(targets = acc)).item("EXERCISE").action)
        assertEquals("NEED_SESSIONS", decide(input()).item("EXERCISE").reason)
        assertEquals("NEED_WEEKS", decide(input(finishedWeeks = 1, fatigue = true)).item("DELOAD").reason)
        assertEquals("WEEKS_WITHOUT_LIGHT", decide(input(since = 6)).item("DELOAD").reason)
        assertEquals("PLANNED_WEEK", decide(input(since = 6, lightSoon = true, next = 8)).item("DELOAD").reason)
        // 이번 주·다음 주가 회복주면 피로 신호보다 앞선다
        val now = decide(input(since = 6, fatigue = true, lightSoon = true, next = 8, lightNow = true)).item("DELOAD")
        assertEquals("KEEP" to "PLANNED_WEEK", now.action to now.reason)
        assertEquals(8, now.week)
    }

    @Test
    fun decision_headlines() {
        assertEquals("JUST_STARTED", decide(input(program = program(completed = 10))).headline)
        assertEquals(6, decide(input(program = program(completed = 10))).sessionsToJudge)
        assertEquals("FINISHING_KEEP", decide(input(program = program(ends = true), exercises = listOf(stuck(ex, 2)))).headline)
        assertEquals("FINISHING", decide(input(program = program(ends = true), fatigue = true)).headline)
        val none = decide(DecisionInput(false, null, 0, false, 0, false, null, emptyList(), emptyList(), "NONE", emptyMap(), null))
        assertEquals("NO_RECORD", none.headline)
        assertTrue(none.items.all { it.action == "WAIT" })
        assertNull(none.stats.setSuccessRate)
        val free = decide(input(program = null))
        assertEquals("NO_PROGRAM", free.headline)
        assertEquals("NEED_WEEKS", free.item("DAYS").reason)
        val sample = decide(input(program = program(planned = 4)))
        assertEquals("ATTENDANCE", sample.item("DAYS").reason)
        assertNull(sample.stats.attendanceRate)
        assertNotNull(sample.stats.setSuccessRate)
    }

    // ------------------------------------------------------------ analysis.md 수정 규칙

    @Test
    fun assisted_sets_have_no_e1rm_and_succeed_at_or_below_the_target_weight() {
        val s = set(today, 30.0, 8, assisted = true, targetReps = 8, targetWeight = 30.0)
        assertNull(s.e1rm(formula))
        assertNull(s.wideE1rmOf(formula))
        assertTrue(s.succeeded())
        assertTrue(set(today, 25.0, 8, assisted = true, targetReps = 8, targetWeight = 30.0).succeeded())
        assertTrue(!set(today, 35.0, 8, assisted = true, targetReps = 8, targetWeight = 30.0).succeeded())
    }

    @Test
    fun plateau_uses_wide_reps_only_when_heavy_sessions_are_too_few() {
        fun day(w: Long, reps: Int) = set(monday.minusWeeks(w).plusDays(1), 40.0, reps)
        val high = plateauAnalysis((1L..5L).map { day(it, 15) }, { "컬" }, today, 8, formula).exercises.single()
        assertEquals(true, high.wideReps)
        assertEquals(60.0, high.bestE1rmKg)
        assertNull(plateauAnalysis((1L..5L).map { day(it, 8) }, { "컬" }, today, 8, formula).exercises.single().wideReps)
    }

    @Test
    fun review_best_gain_is_marked_when_it_started_low() {
        fun item(n: Long, start: Double, gain: Double) = ProgramReviewItem(
            UUID(n, n), UUID(0, 0), "p", "FINISHED", "2026-01-01", null, 8, Attendance(1, 0, 1, 1.0), SuccessTotal(0, 0),
            Big3Change(start, start, gain),
        )
        assertEquals(true, reviewHighlights(listOf(item(1, 200.0, 5.0), item(2, 300.0, 1.0)), emptyList()) { "" }.bestGain!!.lowStart)
        assertNull(reviewHighlights(listOf(item(1, 280.0, 5.0), item(2, 300.0, 1.0)), emptyList()) { "" }.bestGain!!.lowStart)
    }

    @Test
    fun week_label_counts_from_next_plan_week() {
        val mon = LocalDate.parse("2026-12-28")
        // 이번 주를 일찍 끝내 다음 회차(2주차)가 다음 주: 이번 주는 1주차
        val early = WeekLabel(mon.plusWeeks(1), 2, 12, repeats = false, from = mon)
        assertEquals(listOf(1, 2, 12, null), listOf(0L, 1L, 11L, 12L).map { early.of(mon.plusWeeks(it)) })
        assertEquals(null, early.of(mon.minusWeeks(1)))
        // 반복 프로그램이 한 바퀴를 막 끝냄(다음 회차는 다음 주 1주차): 이번 주는 12주차
        val loop = WeekLabel(mon.plusWeeks(1), 1, 12, repeats = true, from = mon.minusWeeks(11))
        assertEquals(listOf(1, 12, 1), listOf(-11L, 0L, 1L).map { loop.of(mon.plusWeeks(it)) })
        // 기간 없음: 첫 운동 주부터 달력으로. 첫 운동이 다음 주면 이번 주는 번호 없음
        val open = WeekLabel(mon.plusWeeks(1), 1, null, repeats = false, from = mon)
        assertEquals(listOf(null, 1, 4), listOf(0L, 1L, 4L).map { open.of(mon.plusWeeks(it)) })
    }
}
