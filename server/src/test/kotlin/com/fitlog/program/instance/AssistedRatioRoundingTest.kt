package com.fitlog.program.instance

import com.fitlog.engine.EngineSettings
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedSet
import com.fitlog.engine.StepMode
import com.fitlog.engine.WeightStepProfile
import com.fitlog.location.Machine
import com.fitlog.location.MachineContext
import com.fitlog.location.RatioBook
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** annotateMachines 의 비율 환산 반올림: 일반 종목은 내림, ASSISTED(보조) 종목은 올림(보조를 내리면 강도가 오른다) */
class AssistedRatioRoundingTest {
    private val ex = "ex-assist"
    private val mid = UUID.randomUUID()

    private fun run(base: Double, ratio: Double, profile: WeightStepProfile?, assisted: Boolean): PlannedSet {
        val m = Machine(id = mid.toString(), name = "해머", exerciseIds = listOf(ex), weightSteps = profile)
        val book = RatioBook(emptySet(), mapOf(mid to ratio), emptyMap(), emptyMap(), mapOf(mid to "해머"))
        val ctx = MachineContext(UUID.randomUUID(), "짐", "[]", mapOf(ex to listOf(m)), emptyMap(), book)
        val settings = EngineSettings(assistedExerciseIds = if (assisted) setOf(ex) else emptySet())
        val e = PlannedExercise("k", ex, false, listOf(PlannedSet("k.0", 5, base, isAmrap = false, isWarmup = false)))
        return annotateMachines(listOf(e), ctx, settings).single().sets.single()
    }

    private val step5 = WeightStepProfile(mode = StepMode.STEP, step = 5.0)

    @Test
    fun step_profile_floors_normal_and_ceils_assisted() {
        val n = run(47.5, 1.2, step5, assisted = false)
        assertEquals(55.0, n.targetWeightKg); assertEquals(57.0, n.rawWeightKg); assertEquals(47.5, n.baseWeightKg)
        val a = run(47.5, 1.2, step5, assisted = true)
        assertEquals(60.0, a.targetWeightKg); assertEquals(57.0, a.rawWeightKg)
        assertEquals("LOCATION_MACHINE", a.stepSource)
    }

    @Test
    fun default_step_floors_normal_and_ceils_assisted() {
        // 46 × 1.13 = 51.98, 기본 단계 2.5
        assertEquals(50.0, run(46.0, 1.13, null, assisted = false).targetWeightKg)
        val a = run(46.0, 1.13, null, assisted = true)
        assertEquals(52.5, a.targetWeightKg); assertEquals(51.98, a.rawWeightKg); assertNull(a.stepSource)
    }

    @Test
    fun exact_multiples_do_not_move_for_either() {
        assertEquals(60.0, run(50.0, 1.2, step5, assisted = true).targetWeightKg)
        assertEquals(60.0, run(50.0, 1.2, step5, assisted = false).targetWeightKg)
        assertEquals(60.0, run(50.0, 1.2, null, assisted = true).targetWeightKg)
    }
}
