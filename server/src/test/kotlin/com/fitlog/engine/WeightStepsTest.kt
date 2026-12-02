package com.fitlog.engine

import com.fitlog.engine.EngineTestUtil.E
import com.fitlog.engine.EngineTestUtil.lift
import com.fitlog.engine.EngineTestUtil.spec
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/** contracts/v1.2/prescription-guard.md 1절: 종목별 중량 단계 (순수 함수 + 엔진 적용) */
class WeightStepsTest {
    private fun step(step: Double, min: Double? = null, max: Double? = null, unit: String = "KG") =
        WeightStepProfile(unit = unit, mode = StepMode.STEP, step = step, min = min, max = max)

    private val legCurl = WeightStepProfile(
        unit = "KG", mode = StepMode.SEGMENTS,
        segments = listOf(StepSegment(15.0, 50.0, 5.0), StepSegment(60.0, 170.0, 10.0)),
    )

    @Test
    fun step_mode_floors_to_multiples_and_respects_min_and_max() {
        val p = step(5.0, min = 15.0, max = 100.0)
        assertEquals(50.0, p.floorValidKg(52.5))
        assertEquals(50.0, p.floorValidKg(54.9))
        assertEquals(55.0, p.floorValidKg(55.0))
        // 허용 오차 0.01kg
        assertEquals(55.0, p.floorValidKg(54.995))
        // min 아래는 min, max 위는 max
        assertEquals(15.0, p.floorValidKg(3.0))
        assertEquals(100.0, p.floorValidKg(140.0))
        // min 이 없으면 step 의 배수(가장 가벼운 값은 step)
        assertEquals(5.0, step(5.0).floorValidKg(2.0))
        assertEquals(10.0, step(5.0).floorValidKg(12.4))
        assertEquals(listOf(15.0, 20.0, 25.0), p.previewValues(3))
        assertEquals(listOf(5.0, 10.0), step(5.0).previewValues(2))
    }

    @Test
    fun segments_mode_lying_leg_curl() {
        assertEquals(50.0, legCurl.floorValidKg(57.0))
        assertEquals(60.0, legCurl.floorValidKg(60.0))
        assertEquals(60.0, legCurl.floorValidKg(69.9))
        assertEquals(70.0, legCurl.floorValidKg(70.0))
        assertEquals(170.0, legCurl.floorValidKg(300.0))
        assertEquals(15.0, legCurl.floorValidKg(10.0))
        assertEquals(listOf(15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 60.0, 70.0), legCurl.previewValues(10))
    }

    @Test
    fun list_mode_dumbbells() {
        val p = WeightStepProfile(unit = "KG", mode = StepMode.LIST, values = listOf(14.0, 10.0, 12.0))
        assertEquals(12.0, p.floorValidKg(13.6))
        assertEquals(10.0, p.floorValidKg(8.0))
        assertEquals(14.0, p.floorValidKg(99.0))
        assertEquals(listOf(10.0, 12.0, 14.0), p.previewValues(10))
    }

    @Test
    fun lb_profile_floors_in_lb_and_returns_kg() {
        val p = step(5.0, min = 30.0, max = 230.0, unit = "LB")
        // 59kg = 130.07lb -> 130lb = 58.97kg
        assertEquals(58.97, p.floorValidKg(59.0))
        assertEquals(WeightUnits.toKg(30.0).let { Math.round(it * 100) / 100.0 }, p.floorValidKg(1.0))
        assertEquals(WeightUnits.toKg(230.0).let { Math.round(it * 100) / 100.0 }, p.floorValidKg(500.0))
        assertEquals(listOf(30.0, 35.0), p.previewValues(2))
    }

    @Test
    fun validation_rejects_bad_profiles_with_field_path() {
        fun err(p: WeightStepProfile) = WeightStepProfile.validate(p, "x")?.first
        assertNull(err(legCurl))
        assertEquals("x.step", err(WeightStepProfile(mode = StepMode.STEP)))
        assertEquals("x.step", err(step(0.0)))
        assertEquals("x.min", err(step(5.0, min = 20.0, max = 10.0)))
        assertEquals("x.step", err(step(1001.0)))
        assertEquals("x.step", err(step(2.555)))
        assertEquals("x.segments", err(WeightStepProfile(mode = StepMode.SEGMENTS)))
        assertEquals("x.segments[1].from", err(legCurl.copy(segments = listOf(StepSegment(15.0, 50.0, 5.0), StepSegment(40.0, 90.0, 10.0)))))
        assertEquals("x.segments[0].to", err(legCurl.copy(segments = listOf(StepSegment(50.0, 50.0, 5.0)))))
        assertEquals("x.values", err(WeightStepProfile(mode = StepMode.LIST, values = emptyList())))
        assertEquals("x.values[0]", err(WeightStepProfile(mode = StepMode.LIST, values = listOf(-1.0))))
        assertEquals("x.unit", err(step(5.0, unit = "STONE")))
    }

    // ---------------------------------------------------------------- 엔진

    private fun def(load: Load = Load.Working(), warmup: Boolean = false) = ProgramDefinition(
        schemaVersion = 1, name = "t", roundingKg = 2.5,
        lifts = mapOf("squat" to lift("sq"), "bench" to lift("bn")),
        progression = mapOf("squat" to Rule.Linear(2.5), "bench" to Rule.Linear(2.5)),
        days = listOf(
            Day(
                "A", "A", null,
                listOf(
                    DayExercise("squat", sets = listOf(spec(5, Load.Working(0.5), count = 1, warmup = true), spec(5, load, count = 2))),
                    DayExercise("bench", sets = listOf(spec(5, load, count = 1))),
                ),
            ),
        ),
    )

    @Test
    fun engine_uses_profile_and_sets_rawWeightKg_only_for_profile_exercises() {
        val p = def()
        val settings = EngineSettings(weightSteps = mapOf("sq" to step(5.0, min = 15.0)))
        val state = E.initialState(p, emptyMap(), mapOf("squat" to 52.5, "bench" to 52.5), settings)
        val day = E.plan(p, state, 1, settings).single()
        val sq = day.exercises[0].sets
        // 워밍업 52.5×0.5=26.25 -> 25, 본세트 52.5 -> 50
        assertEquals(25.0, sq[0].targetWeightKg)
        assertEquals(26.25, sq[0].rawWeightKg)
        assertEquals(50.0, sq[1].targetWeightKg)
        assertEquals(52.5, sq[1].rawWeightKg)
        // 프로필 없는 종목은 지금과 같다(2.5 배수 반올림, raw 없음)
        val bn = day.exercises[1].sets.single()
        assertEquals(52.5, bn.targetWeightKg)
        assertNull(bn.rawWeightKg)
        // 프로필이 있어도 값이 그대로면 raw 는 없다
        val exact = E.plan(p, E.initialState(p, emptyMap(), mapOf("squat" to 55.0, "bench" to 50.0), settings), 1, settings).single()
        assertEquals(55.0, exact.exercises[0].sets[1].targetWeightKg)
        assertNull(exact.exercises[0].sets[1].rawWeightKg)
    }

    @Test
    fun engine_without_profiles_is_identical() {
        val p = def()
        val state = E.initialState(p, emptyMap(), mapOf("squat" to 52.5, "bench" to 52.5))
        assertEquals(E.plan(p, state, 3), E.plan(p, state, 3, EngineSettings(weightSteps = emptyMap())))
        assertNotNull(E.plan(p, state, 1).single().exercises[0].sets[1].targetWeightKg)
    }

    @Test
    fun engine_profile_overrides_bar_minimum() {
        val p = def(load = Load.Working(0.2))
        val settings = EngineSettings(barbellExerciseIds = setOf("sq"), weightSteps = mapOf("sq" to step(5.0, min = 5.0)))
        val state = E.initialState(p, emptyMap(), mapOf("squat" to 40.0, "bench" to 40.0), settings)
        // 40×0.2=8 -> 5 (바 20kg 하한 없음)
        assertEquals(5.0, E.plan(p, state, 1, settings).single().exercises[0].sets[1].targetWeightKg)
    }
}
