package com.fitlog.engine

import com.fitlog.engine.EngineTestUtil.E
import com.fitlog.engine.EngineTestUtil.lift
import com.fitlog.engine.EngineTestUtil.performed
import com.fitlog.engine.EngineTestUtil.spec
import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals

/** contracts/v1.2/weight-unit.md 2~3절 */
class WeightUnitTest {
    private val lbSettings = EngineSettings(lbExerciseIds = setOf("sq"))

    private fun lbOf(kg: Double): Double = BigDecimal(kg / WeightUnits.LB_KG).setScale(1, RoundingMode.HALF_UP).toDouble()

    private fun def(rule: Rule, roundingKg: Double? = null, load: Load = Load.Working()) = ProgramDefinition(
        schemaVersion = 1, name = "t", roundingKg = roundingKg,
        lifts = mapOf("squat" to lift("sq")),
        progression = mapOf("squat" to rule),
        days = listOf(Day("A", "A", null, listOf(DayExercise("squat", sets = listOf(spec(5, load, count = 1)))))),
    )

    private fun firstWeight(p: ProgramDefinition, s: ProgramState, settings: EngineSettings = lbSettings): Double =
        E.plan(p, s, 1, settings).single().exercises.single().sets.single().targetWeightKg!!

    @Test
    fun effective_step_uses_explicit_roundingKg_when_present() {
        assertEquals(1.0, WeightUnits.effectiveStepKg(def(Rule.Linear(2.5), roundingKg = 1.0)))
    }

    @Test
    fun effective_step_is_derived_from_smallest_positive_increment() {
        assertEquals(2.5, WeightUnits.effectiveStepKg(def(Rule.Linear(2.5))))
        assertEquals(5.0, WeightUnits.effectiveStepKg(def(Rule.Linear(5.0))))
        assertEquals(1.25, WeightUnits.effectiveStepKg(def(Rule.Linear(1.25))))
        assertEquals(1.0, WeightUnits.effectiveStepKg(def(Rule.Linear(1.0))))
        assertEquals(0.5, WeightUnits.effectiveStepKg(def(Rule.Linear(0.5))))
        assertEquals(2.5, WeightUnits.effectiveStepKg(def(Rule.Linear(3.0))))
        assertEquals(5.0, WeightUnits.effectiveStepKg(def(Rule.Linear(7.5))))
        assertEquals(2.5, WeightUnits.effectiveStepKg(def(Rule.NoRule)))
        val table = Rule.AmrapTable(listOf(TableRow(1, 2, 0.0), TableRow(3, 5, 2.5), TableRow(6, null, 5.0)))
        assertEquals(2.5, WeightUnits.effectiveStepKg(def(table)))
        val custom = Rule.Custom(steps = listOf(CustomStep(1, 3, 1.25), CustomStep(4, null, 2.5)))
        assertEquals(1.25, WeightUnits.effectiveStepKg(def(custom)))
    }

    @Test
    fun lbFriendly_table() {
        fun lb(kg: Double) = WeightUnits.toLb(WeightUnits.lbFriendly(kg))
        assertEquals(5.0, lb(2.5), 1e-9)
        assertEquals(10.0, lb(5.0), 1e-9)
        assertEquals(2.5, lb(1.25), 1e-9)
        assertEquals(2.0, lb(1.0), 1e-9)
        assertEquals(1.0, lb(0.5), 1e-9)
        assertEquals(45.0, lb(20.0), 1e-9)
        assertEquals(22.5, lb(10.0), 1e-9)
        assertEquals(0.0, WeightUnits.lbFriendly(0.0))
    }

    @Test
    fun lbFriendly_treats_1_13kg_as_2_5lb() {
        // 사용자가 2.5lb 로 입력해 저장한 1.13kg(약 2.491lb)은 2lb 가 아니라 2.5lb
        assertEquals(2.5, WeightUnits.toLb(WeightUnits.lbFriendly(1.13)), 1e-9)
    }

    @Test
    fun kg_user_plan_is_unchanged() {
        val p = def(Rule.Linear(2.5), roundingKg = 2.5)
        val s = E.initialState(p, emptyMap(), mapOf("squat" to 61.0))
        assertEquals(60.0, firstWeight(p, s, EngineSettings()))
    }

    @Test
    fun lb_stronglifts_progression_gives_clean_lb_numbers() {
        // 증량 2.5kg 는 5lb. 시작 135lb(61.23kg) 다음 140, 145 lb
        val p = def(Rule.Linear(2.5))
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 61.23), lbSettings)
        val shown = ArrayList<Double>()
        repeat(3) {
            val day = E.plan(p, s, 1, lbSettings).single()
            shown += lbOf(day.exercises.single().sets.single().targetWeightKg!!)
            s = E.apply(p, s, performed(day), lbSettings)
        }
        assertEquals(listOf(135.0, 140.0, 145.0), shown)
    }

    @Test
    fun lb_plan_rounds_in_lb_space_and_bar_minimum_is_45lb() {
        val p = def(Rule.Linear(2.5))
        // 100kg 는 220.46lb 이므로 220lb, 소수 둘째 자리 kg
        val w = firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 100.0)))
        assertEquals(220.0, lbOf(w))
        assertEquals(w, BigDecimal(w).setScale(2, RoundingMode.HALF_UP).toDouble())
        val bar = EngineSettings(barbellExerciseIds = setOf("sq"), lbExerciseIds = setOf("sq"))
        val b = firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 10.0)), bar)
        assertEquals(45.0, lbOf(b))
    }

    @Test
    fun lb_deload_stays_on_lb_grid() {
        // 3회 연속 실패 후 10% 감량: 61.23 x 0.9 = 55.11kg 는 약 121.5lb, 5lb 단위로 120lb
        val p = def(Rule.Linear(2.5))
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 61.23), lbSettings)
        repeat(3) {
            val day = E.plan(p, s, 1, lbSettings).single()
            s = E.apply(p, s, performed(day, repsFor = { _, _, _ -> 3 }), lbSettings)
        }
        assertEquals(120.0, lbOf(firstWeight(p, s)))
    }

    @Test
    fun lb_fixed_load_uses_lb_friendly_value() {
        // 10kg 는 22.5lb
        val p = def(Rule.NoRule, load = Load.Fixed(10.0))
        val s = E.initialState(p, emptyMap(), emptyMap(), lbSettings)
        assertEquals(22.5, lbOf(firstWeight(p, s)))
    }

    @Test
    fun absent_roundingKg_stays_absent_in_json() {
        val text = com.fitlog.core.AppJson.encodeToString(ProgramDefinition.serializer(), def(Rule.Linear(2.5)))
        assertEquals(false, text.contains("roundingKg"))
    }

    @Test
    fun mixed_units_per_lift_in_one_program() {
        // squat(KG, 2.5kg 증량) 과 bench(LB, 2.5kg 증량 = 5lb) 가 한 프로그램에 섞임
        val p = ProgramDefinition(
            schemaVersion = 1, name = "mix",
            lifts = mapOf("squat" to lift("sq"), "bench" to lift("bn")),
            progression = mapOf("squat" to Rule.Linear(2.5), "bench" to Rule.Linear(2.5)),
            days = listOf(Day("A", "A", null, listOf(
                DayExercise("squat", sets = listOf(spec(5, Load.Working()))),
                DayExercise("bench", sets = listOf(spec(5, Load.Working()))),
            ))),
        )
        val settings = EngineSettings(lbExerciseIds = setOf("bn"))
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 100.0, "bench" to 61.23), settings)
        val seen = ArrayList<Pair<Double, Double>>()
        repeat(2) {
            val day = E.plan(p, s, 1, settings).single()
            val w = day.exercises.map { it.sets.single().targetWeightKg!! }
            seen += lbOf(w[1]) to w[0]
            s = E.apply(p, s, performed(day), settings)
        }
        assertEquals(listOf(135.0 to 100.0, 140.0 to 102.5), seen)
    }

    // ---- 사용자 가장 작은 원판 단위 (contracts/v1.2/weight-unit.md 2절)

    private fun isMultiple(x: Double, step: Double) = abs(x / step - Math.rint(x / step)) < 1e-9

    @Test
    fun user_min_step_raises_program_step_of_one_kg() {
        // 프로그램 roundingKg 1, 사용자 최소 2.5: 모든 계획 무게가 2.5 배수
        val p = def(Rule.Linear(1.0), roundingKg = 1.0, load = Load.Working())
        val st = EngineSettings(minStepKg = 2.5)
        // 104 → 가장 가까운 2.5 배수 105 (104/2.5=41.6 → 42)
        assertEquals(105.0, firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 104.0), st), st))
        // 89 → 90 (35.6 → 36)
        assertEquals(90.0, firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 89.0), st), st))
        // 104 × 0.85 = 88.4 → 87.5 (35.36 → 35)
        val pct = def(Rule.Linear(1.0), roundingKg = 1.0, load = Load.PercentTm(0.85))
        assertEquals(87.5, firstWeight(pct, E.initialState(pct, mapOf("squat" to 104.0), emptyMap(), st), st))
        // 진행 후에도 계속 2.5 배수
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 104.0), st)
        repeat(5) {
            val day = E.plan(p, s, 1, st).single()
            assertEquals(true, isMultiple(day.exercises.single().sets.single().targetWeightKg!!, 2.5))
            s = E.apply(p, s, performed(day), st)
        }
    }

    @Test
    fun user_min_step_never_lowers_program_step() {
        // 프로그램 5, 사용자 2.5 → 5 유지
        val p = def(Rule.Linear(5.0), roundingKg = 5.0)
        val st = EngineSettings(minStepKg = 2.5)
        assertEquals(105.0, firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 104.0), st), st))
    }

    @Test
    fun user_min_step_1_25_keeps_1_25_step_behaviour() {
        val p = def(Rule.Linear(1.25))
        val st = EngineSettings(minStepKg = 1.25)
        assertEquals(103.75, firstWeight(p, E.initialState(p, emptyMap(), mapOf("squat" to 103.8), st), st))
        assertEquals(1.25, WeightUnits.effectiveStepKg(p, 1.25))
        assertEquals(2.5, WeightUnits.effectiveStepKg(p, 2.5))
    }

    @Test
    fun lb_exercise_with_min_step_rounds_to_multiples_of_5lb() {
        val p = def(Rule.Linear(1.0), roundingKg = 1.0)
        val st = EngineSettings(lbExerciseIds = setOf("sq"), minStepKg = 2.5)
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 104.0), st)
        repeat(4) {
            val day = E.plan(p, s, 1, st).single()
            val lb = WeightUnits.toLb(day.exercises.single().sets.single().targetWeightKg!!)
            assertEquals(true, abs(lb / 5.0 - Math.rint(lb / 5.0)) < 0.01, "lb=$lb")
            s = E.apply(p, s, performed(day), st)
        }
    }
}
