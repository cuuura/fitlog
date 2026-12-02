package com.fitlog.engine

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** contracts/v1.2/prescription-guard.md 3-2·4절: rir 우선순위, e1rm 공식 역함수, percentSource */
class PrescriptionRirTest {
    private fun w(value: Double = 1.0) = Load.Working(value)

    private fun def(
        spec: SetSpec, liftRir: Int? = null, defaultRir: Int? = null, workingPercent: Double? = null, startPercent: Double? = null,
    ) = ProgramDefinition(
        schemaVersion = 1, name = "t", workingPercent = workingPercent, defaultRir = defaultRir,
        lifts = mapOf("bench" to Lift(ExerciseRef(id = "b"), startPercent = startPercent, rir = liftRir)),
        days = listOf(Day("A", "A", null, listOf(DayExercise("bench", sets = listOf(spec))))),
    )

    private val eight = SetSpec(reps = 8, load = w())

    private fun pct(d: ProgramDefinition, f: E1rmFormula = E1rmFormula.EPLEY) = startPercent(d, "bench", Needs.WORKING, f)

    @Test
    fun rir_precedence_set_then_lift_then_program_then_default_two() {
        // 8회 + rir r → 1/(1+(8+r)/30)
        fun expect(r: Int) = 1 / (1 + (8 + r) / 30.0)
        assertEquals(expect(2), pct(def(eight)), 1e-9)
        assertEquals(expect(4), pct(def(eight, defaultRir = 4)), 1e-9)
        assertEquals(expect(3), pct(def(eight, liftRir = 3, defaultRir = 4)), 1e-9)
        assertEquals(expect(1), pct(def(eight.copy(rir = 1), liftRir = 3, defaultRir = 4)), 1e-9)
        val info = startPercentInfo(def(eight, liftRir = 3, defaultRir = 4), "bench", Needs.WORKING)
        assertEquals(RirSource.LIFT, info.rirSource)
        assertEquals(3, info.rir)
        assertEquals(8, info.reps)
        assertEquals(RirSource.PROGRAM, startPercentInfo(def(eight, defaultRir = 4), "bench", Needs.WORKING).rirSource)
        assertEquals(RirSource.DEFAULT, startPercentInfo(def(eight), "bench", Needs.WORKING).rirSource)
        assertEquals(RirSource.SET, startPercentInfo(def(eight.copy(rir = 1)), "bench", Needs.WORKING).rirSource)
    }

    @Test
    fun brzycki_and_lombardi_use_their_own_inverse() {
        assertEquals(1.0, repsFraction(E1rmFormula.EPLEY, 1))
        assertEquals(1.0, repsFraction(E1rmFormula.BRZYCKI, 0))
        assertEquals(1 / (1 + 10 / 30.0), repsFraction(E1rmFormula.EPLEY, 10), 1e-9)
        assertEquals(27 / 36.0, repsFraction(E1rmFormula.BRZYCKI, 10), 1e-9)
        assertEquals(1 / (1 + 40 / 30.0), repsFraction(E1rmFormula.BRZYCKI, 40), 1e-9) // r >= 37 은 EPLEY
        assertEquals(Math.pow(10.0, -0.1), repsFraction(E1rmFormula.LOMBARDI, 10), 1e-9)
        // 6회 + 기본 rir 2 = 8 → BRZYCKI 29/36, EPLEY 1/(1+8/30)
        val six = SetSpec(reps = 6, load = w())
        assertEquals(29 / 36.0, pct(def(six), E1rmFormula.BRZYCKI), 1e-9)
        assertEquals(1 / (1 + 8 / 30.0), pct(def(six), E1rmFormula.EPLEY), 1e-9)
        assertEquals(104 * 29 / 36.0, maxKgForReps(104.0, 8, E1rmFormula.BRZYCKI), 1e-9)
        assertEquals(104 / (1 + 8 / 30.0), maxKgForReps(104.0, 8), 1e-9)
    }

    @Test
    fun percent_source_reports_capped_and_explicit_values() {
        val top = SetSpec(reps = 6, repsMax = 8, load = w())
        assertEquals(PercentSource.CAPPED_TO_REPS_RIR, startPercentInfo(def(top, workingPercent = 1.0), "bench", Needs.WORKING).source)
        assertEquals(PercentSource.PROGRAM_WORKING_PERCENT, startPercentInfo(def(top, workingPercent = 0.7), "bench", Needs.WORKING).source)
        assertEquals(PercentSource.LIFT_START_PERCENT, startPercentInfo(def(top, startPercent = 0.7), "bench", Needs.WORKING).source)
        assertEquals(PercentSource.REPS_RIR, startPercentInfo(def(top), "bench", Needs.WORKING).source)
        assertEquals(PercentSource.TM_PERCENT, startPercentInfo(def(top), "bench", Needs.TM).source)
        assertEquals(PercentSource.E1RM, startPercentInfo(def(top), "bench", Needs.E1RM).source)
        assertNull(startPercentInfo(def(top, workingPercent = 0.7), "bench", Needs.WORKING).reps)
    }

    @Test
    fun planned_target_rir_falls_back_to_lift_then_program_but_not_for_warmups() {
        val sets = listOf(eight.copy(warmup = true), eight, eight.copy(rir = 1))
        val d = def(eight, defaultRir = 4).let { it.copy(days = listOf(Day("A", "A", null, listOf(DayExercise("bench", sets = sets))))) }
        val s0 = ProgramEngine.initialState(d, emptyMap(), mapOf("bench" to 80.0))
        fun rirs(p: ProgramDefinition) = ProgramEngine.plan(p, s0, 1).single().exercises.single().sets.map { it.targetRir }
        assertEquals(listOf(null, 4, 1), rirs(d))
        assertEquals(listOf(null, 3, 1), rirs(d.copy(lifts = mapOf("bench" to d.lifts["bench"]!!.copy(rir = 3)))))
        assertEquals(listOf(null, null, 1), rirs(d.copy(defaultRir = null)))
    }
}
