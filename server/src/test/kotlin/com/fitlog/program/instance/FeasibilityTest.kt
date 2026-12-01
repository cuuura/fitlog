package com.fitlog.program.instance

import com.fitlog.engine.EngineSettings
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedSet
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/start-from-1rm.md 2절: 순수 함수 annotateFeasibility·floorToPlate */
class FeasibilityTest {
    private val ex = "019b76da-4000-7000-8000-000000000001"

    private fun set(w: Double?, reps: Int, warmup: Boolean = false, duration: Int? = null) =
        PlannedSet("k", reps, w, isAmrap = false, isWarmup = warmup, targetDurationSec = duration)

    private fun exercise(vararg sets: PlannedSet, id: String? = ex) = PlannedExercise("squat", id, false, sets.toList())

    @Test
    fun floors_to_min_plate_step_and_lb_grid() {
        assertEquals(87.5, floorToPlate(89.14, 2.5, lb = false))
        assertEquals(89.0, floorToPlate(89.14, 1.0, lb = false))
        // lb 종목: 196.5lb → 195lb(2.5lb 격자) = 88.45kg
        assertEquals(88.45, floorToPlate(89.14, 2.5, lb = true))
        assertEquals(0.0, floorToPlate(1.0, 2.5, lb = false))
    }

    @Test
    fun marks_only_working_sets_above_one_rm_limit() {
        // 1RM 104kg, 5회: 한계 89.14kg, 허용 ×1.025 = 91.4kg
        val e = exercise(
            set(104.0, 5), set(91.0, 5), set(92.5, 5), set(200.0, 5, warmup = true), set(null, 5), set(150.0, 0, duration = 30),
        )
        val out = annotateFeasibility(listOf(e), mapOf(ex to 104.0), EngineSettings()).single().sets
        assertEquals(true, out[0].tooHeavy)
        assertEquals(87.5, out[0].maxKgForReps)
        assertNull(out[1].tooHeavy) // 91.0 <= 91.4
        assertNull(out[1].maxKgForReps)
        assertEquals(true, out[2].tooHeavy) // 92.5 > 91.4
        assertNull(out[3].tooHeavy) // 워밍업
        assertNull(out[4].tooHeavy) // 무게 없음
        assertNull(out[5].tooHeavy) // 시간 세트
    }

    @Test
    fun unknown_one_rm_or_missing_exercise_leaves_sets_unchanged() {
        val e = exercise(set(500.0, 5))
        assertEquals(listOf(e), annotateFeasibility(listOf(e), emptyMap(), EngineSettings()))
        assertEquals(listOf(e), annotateFeasibility(listOf(e), mapOf("other" to 100.0), EngineSettings()))
        val slot = exercise(set(500.0, 5), id = null)
        assertEquals(listOf(slot), annotateFeasibility(listOf(slot), mapOf(ex to 100.0), EngineSettings()))
    }

    @Test
    fun lb_exercise_uses_lb_grid_for_max() {
        val e = exercise(set(104.0, 5))
        val out = annotateFeasibility(listOf(e), mapOf(ex to 104.0), EngineSettings(lbExerciseIds = setOf(ex))).single().sets.single()
        assertTrue(out.tooHeavy == true)
        assertEquals(88.45, out.maxKgForReps)
    }
}
