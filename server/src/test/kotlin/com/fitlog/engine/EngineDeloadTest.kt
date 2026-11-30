package com.fitlog.engine

import com.fitlog.core.AppJson
import com.fitlog.engine.EngineTestUtil.E
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** contracts/v1.1/analysis.md 2절: ProgramEvent.Completed.deload 회차는 판정(성공·실패·연속·e1rm)을 하지 않고 날·주만 넘긴다 */
class EngineDeloadTest {
    private val squatId = "019b76da-4000-7000-8000-000000000001"

    private fun parse(json: String): ProgramDefinition = AppJson.decodeFromString(json)

    private fun linear() = parse(
        """{"schemaVersion":1,"name":"L","roundingKg":2.5,"barKg":0,
          "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
          "progression":{"squat":{"type":"LINEAR","incrementKg":2.5,"failuresBeforeDeload":3}},
          "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":3,"reps":5,"load":{"type":"WORKING","value":1.0}}]}]},
                  {"key":"B","name":"B","exercises":[{"lift":"squat","sets":[{"count":3,"reps":5,"load":{"type":"WORKING","value":1.0}}]}]}]}""",
    )

    private fun complete(p: ProgramDefinition, s: ProgramState, deload: Boolean, reps: Int?): ProgramState {
        val d = E.plan(p, s, 1).single()
        val ex = EngineTestUtil.performed(d, repsFor = { _, set, _ -> reps ?: set.targetReps })
        return E.apply(p, s, ex.copy(deload = deload))
    }

    @Test
    fun deload_completion_skips_success_progression_but_advances_day_and_seq() {
        val p = linear()
        val s = E.initialState(p, emptyMap(), mapOf("squat" to 100.0))
        val normal = complete(p, s, deload = false, reps = null)
        val deload = complete(p, s, deload = true, reps = null)
        assertEquals(102.5, normal.working["squat"])
        assertEquals(100.0, deload.working["squat"])
        assertEquals(normal.seq, deload.seq)
        assertEquals(normal.nextDayIndex, deload.nextDayIndex)
        assertEquals(1, deload.seq)
        assertEquals(1, deload.nextDayIndex)
        assertEquals(s.successStreak, deload.successStreak)
    }

    @Test
    fun deload_completion_does_not_count_failures_or_trigger_the_failure_deload() {
        val p = linear()
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 100.0))
        repeat(3) { s = complete(p, s, deload = true, reps = 2) }
        assertEquals(100.0, s.working["squat"])
        assertTrue((s.failStreak["squat"] ?: 0) == 0)
        assertEquals(3, s.seq)
        // 같은 실패를 판정하면 3번째에 디로드 규칙이 걸려 무게가 내려간다
        var t = E.initialState(p, emptyMap(), mapOf("squat" to 100.0))
        repeat(3) { t = complete(p, t, deload = false, reps = 2) }
        assertEquals(90.0, t.working["squat"])
    }

    @Test
    fun deload_completion_keeps_existing_fail_streak_untouched() {
        val p = linear()
        var s = E.initialState(p, emptyMap(), mapOf("squat" to 100.0))
        repeat(2) { s = complete(p, s, deload = false, reps = 2) }
        assertEquals(2, s.failStreak["squat"])
        val after = complete(p, s, deload = true, reps = 5)
        assertEquals(2, after.failStreak["squat"])
        assertEquals(s.working["squat"], after.working["squat"])
    }

    @Test
    fun deload_completion_skips_e1rm_update_of_rpe_loads() {
        val p = parse(
            """{"schemaVersion":1,"name":"R","roundingKg":2.5,"barKg":0,
              "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
              "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":{"type":"RPE","rpe":8}}]}]}]}""",
        )
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val d = E.plan(p, s, 1).single()
        val sets = d.exercises.single().sets.map { PerformedSet(it.plannedSetKey, 5, 120.0, rpe = 9.0) }
        val ev = ProgramEvent.Completed(d.planSeq, listOf(PerformedExercise("squat", false, sets)))
        assertEquals(143.5, E.apply(p, s, ev).e1rm["squat"])
        assertEquals(140.0, E.apply(p, s, ev.copy(deload = true)).e1rm["squat"])
    }
}
