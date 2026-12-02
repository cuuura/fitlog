package com.fitlog.engine

import com.fitlog.engine.EngineTestUtil.E
import com.fitlog.engine.EngineTestUtil.lift
import com.fitlog.engine.EngineTestUtil.spec
import kotlin.test.Test
import kotlin.test.assertEquals

/** contracts/v1.2/precision-stage3.md 1절(보조 반전·올림)·4절(requireRir·stepUp): 엔진 순수 함수 */
class PrecisionStage3EngineTest {
    private fun def(rule: Rule, defaultRir: Int? = null, rounding: Double = 2.5) = ProgramDefinition(
        schemaVersion = 1, name = "t", roundingKg = rounding, defaultRir = defaultRir,
        lifts = mapOf("pull" to lift("ex")),
        progression = mapOf("pull" to rule),
        days = listOf(Day("A", "A", null, listOf(DayExercise("pull", sets = listOf(spec(8, Load.Working(), count = 3)))))),
    )

    private val assisted = EngineSettings(assistedExerciseIds = setOf("ex"))

    private fun segments() = WeightStepProfile(
        unit = "KG", mode = StepMode.SEGMENTS,
        segments = listOf(StepSegment(15.0, 50.0, 5.0), StepSegment(60.0, 170.0, 10.0)),
    )

    private fun state(p: ProgramDefinition, working: Double, s: EngineSettings) = E.initialState(p, emptyMap(), mapOf("pull" to working), s)

    private fun fail(p: ProgramDefinition, s: ProgramState, settings: EngineSettings) =
        EngineTestUtil.step(p, s, settings) { _, set, i -> if (i == 0) set.targetReps - 1 else set.targetReps }

    @Test
    fun assisted_linear_success_subtracts() {
        val p = def(Rule.Linear(2.5))
        val next = EngineTestUtil.step(p, state(p, 30.0, assisted), assisted)
        assertEquals(27.5, next.working["pull"])
        // 보통 종목은 그대로 증가
        val normal = EngineTestUtil.step(p, state(p, 30.0, EngineSettings()))
        assertEquals(32.5, normal.working["pull"])
        // 0 아래로는 내려가지 않는다
        assertEquals(0.0, EngineTestUtil.step(p, state(p, 2.0, assisted), assisted).working["pull"])
    }

    @Test
    fun assisted_deload_increases_assistance() {
        val p = def(Rule.Linear(2.5, failuresBeforeDeload = 1, deloadPercent = 0.1))
        val next = fail(p, state(p, 30.0, assisted), assisted)
        assertEquals(33.0, next.working["pull"])
        val normal = fail(p, state(p, 30.0, EngineSettings()), EngineSettings())
        assertEquals(27.0, normal.working["pull"])
    }

    @Test
    fun assisted_rounds_up_with_step_profile_and_without() {
        val p = def(Rule.Linear(2.5))
        val step5 = WeightStepProfile(unit = "KG", mode = StepMode.STEP, step = 5.0)
        val withProfile = assisted.copy(weightSteps = mapOf("ex" to step5))
        val day = E.plan(p, state(p, 27.5, withProfile), 1, withProfile).single()
        val set = day.exercises.single().sets.first()
        assertEquals(30.0, set.targetWeightKg)
        assertEquals(27.5, set.rawWeightKg)
        // 보통 종목은 내림(25)
        val normalSettings = EngineSettings(weightSteps = mapOf("ex" to step5))
        assertEquals(25.0, E.plan(p, state(p, 27.5, normalSettings), 1, normalSettings).single().exercises.single().sets.first().targetWeightKg)
        // 프로필이 없으면 원판 단위 올림: 1.25 단위 프로그램에서 26.0 → 보조는 26.25, 보통은 가까운 값 26.25 이므로 27.4 로 확인
        val p125 = def(Rule.Linear(1.25), rounding = 2.5)
        val up = E.plan(p125, state(p125, 26.0, assisted), 1, assisted).single().exercises.single().sets.first().targetWeightKg
        assertEquals(27.5, up) // 26.0 → 2.5 배수 올림
        val near = E.plan(p125, state(p125, 26.0, EngineSettings()), 1).single().exercises.single().sets.first().targetWeightKg
        assertEquals(25.0, near) // 가까운 값
    }

    @Test
    fun ceil_valid_kg_modes() {
        val step = WeightStepProfile(unit = "KG", mode = StepMode.STEP, step = 5.0, min = 15.0, max = 100.0)
        assertEquals(30.0, step.ceilValidKg(27.5))
        assertEquals(30.0, step.ceilValidKg(30.0))
        assertEquals(15.0, step.ceilValidKg(3.0))
        assertEquals(100.0, step.ceilValidKg(140.0))
        assertEquals(60.0, segments().ceilValidKg(51.0))
        assertEquals(50.0, segments().ceilValidKg(50.0))
        assertEquals(170.0, segments().ceilValidKg(300.0))
        val list = WeightStepProfile(unit = "KG", mode = StepMode.LIST, values = listOf(10.0, 12.0, 14.0))
        assertEquals(12.0, list.ceilValidKg(10.5))
        assertEquals(14.0, list.ceilValidKg(99.0))
        // lb 격자
        val lb = WeightStepProfile(unit = "LB", mode = StepMode.STEP, step = 5.0)
        assertEquals(58.97, lb.ceilValidKg(58.0)) // 130lb
    }

    @Test
    fun step_kg_moves_over_segment_boundary_both_ways() {
        assertEquals(60.0, segments().stepKg(50.0, 1, up = true))
        assertEquals(70.0, segments().stepKg(50.0, 2, up = true))
        assertEquals(50.0, segments().stepKg(60.0, 1, up = false))
        assertEquals(170.0, segments().stepKg(170.0, 3, up = true))
        assertEquals(15.0, segments().stepKg(15.0, 1, up = false))
    }

    @Test
    fun step_up_one_with_segments_goes_50_to_60() {
        val p = def(Rule.Linear(2.5, stepUp = 1))
        val s = EngineSettings(weightSteps = mapOf("ex" to segments()))
        val next = EngineTestUtil.step(p, state(p, 50.0, s), s)
        assertEquals(60.0, next.working["pull"])
        assertEquals(60.0, E.plan(p, next, 1, s).single().exercises.single().sets.first().targetWeightKg)
        // 프로필이 없으면 incrementKg
        assertEquals(52.5, EngineTestUtil.step(p, state(p, 50.0, EngineSettings())).working["pull"])
        // 보조 종목은 아래로
        val both = s.copy(assistedExerciseIds = setOf("ex"))
        assertEquals(50.0, EngineTestUtil.step(p, state(p, 60.0, both), both).working["pull"])
        // DOUBLE·CUSTOM(ADD_KG)도 같다
        val d = def(Rule.Double(2.5, stepUp = 1))
        assertEquals(60.0, EngineTestUtil.step(d, state(d, 50.0, s), s).working["pull"])
        val c = def(Rule.Custom(success = CustomSuccess(amount = 2.5, stepUp = 1)))
        assertEquals(60.0, EngineTestUtil.step(c, state(c, 50.0, s), s).working["pull"])
    }

    private fun custom(requireRir: Boolean) =
        def(Rule.Custom(success = CustomSuccess(amount = 2.5, requireRir = requireRir)), defaultRir = 2)

    private fun doneWithRpe(p: ProgramDefinition, s: ProgramState, rpe: Double?): ProgramState {
        val day = E.plan(p, s, 1).single()
        val ev = ProgramEvent.Completed(
            day.planSeq,
            day.exercises.map { ex ->
                PerformedExercise(ex.key, ex.accessory, ex.sets.map { PerformedSet(it.plannedSetKey, it.targetReps, it.targetWeightKg, it.isWarmup, rpe = rpe) })
            },
        )
        return E.apply(p, s, ev)
    }

    @Test
    fun require_rir_holds_when_logged_rir_below_target_and_ignores_missing_rir() {
        val p = custom(requireRir = true)
        val s0 = state(p, 50.0, EngineSettings())
        // 기록 RIR 1(RPE 9) < 목표 2: 성공 아님 → 유지
        assertEquals(50.0, doneWithRpe(p, s0, 9.0).working["pull"])
        // 기록 RIR 2(RPE 8) = 목표 2: 성공
        assertEquals(52.5, doneWithRpe(p, s0, 8.0).working["pull"])
        // RIR 을 안 적으면 횟수로만 판정: 성공
        assertEquals(52.5, doneWithRpe(p, s0, null).working["pull"])
        // requireRir 이 꺼져 있으면 RIR 과 무관
        val off = custom(requireRir = false)
        assertEquals(52.5, doneWithRpe(off, state(off, 50.0, EngineSettings()), 9.0).working["pull"])
    }

    @Test
    fun assisted_custom_failure_methods_invert() {
        val p = def(Rule.Custom(failure = CustomFailure(afterConsecutive = 1, method = FailureMethod.SUBTRACT_KG, amount = 5.0)))
        assertEquals(35.0, fail(p, state(p, 30.0, assisted), assisted).working["pull"])
        val m = def(Rule.Custom(failure = CustomFailure(afterConsecutive = 1, method = FailureMethod.MULTIPLY, amount = 0.9)))
        assertEquals(33.0, fail(m, state(m, 30.0, assisted), assisted).working["pull"])
    }
}
