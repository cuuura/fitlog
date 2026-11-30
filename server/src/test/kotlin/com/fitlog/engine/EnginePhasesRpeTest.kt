package com.fitlog.engine

import com.fitlog.core.AppJson
import com.fitlog.engine.EngineTestUtil.E
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/phases-rpe.md 6절 엔진 항목: 단계·기간·끝 동작·RPE 하중 */
class EnginePhasesRpeTest {
    private val squatId = "019b76da-4000-7000-8000-000000000001"
    private val benchId = "019b76da-4000-7000-8000-000000000003"

    private fun parse(json: String): ProgramDefinition = AppJson.decodeFromString(json)

    private fun day(key: String, lift: String = "squat", sets: String = """{"count":3,"reps":5,"load":{"type":"PERCENT_TM","value":0.8}}""") =
        """{"key":"$key","name":"$key","exercises":[{"lift":"$lift","sets":[$sets]}]}"""

    /** A·B 는 근비대(2주), B·C 는 근력(1주). 단계 끝마다 CYCLE 증량 2.5 */
    private fun phased(onEnd: String = "", cycle: String = "CYCLE") = parse(
        """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,
          "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
          "progression":{"squat":{"type":"$cycle","incrementKg":2.5}},
          "days":[${day("A")},${day("B")},${day("C")}],
          "phases":[{"key":"hyp","name":"근비대","weeks":2,"days":["A","B"]},{"key":"str","name":"근력","weeks":1,"days":["B","C"]}]
          ${if (onEnd.isEmpty()) "" else ",\"onEnd\":$onEnd"}}""",
    )

    private fun start(p: ProgramDefinition, tm: Double = 100.0) = E.initialState(p, mapOf("squat" to tm), emptyMap())

    private fun step(p: ProgramDefinition, s: ProgramState): ProgramState {
        val d = E.plan(p, s, 1).single()
        return E.apply(p, s, EngineTestUtil.performed(d))
    }

    private fun walk(p: ProgramDefinition, s0: ProgramState, n: Int): List<ProgramState> {
        val out = ArrayList<ProgramState>()
        var s = s0
        repeat(n) { s = step(p, s); out += s }
        return out
    }

    // ------------------------------------------------------------ 단계

    @Test
    fun phases_walk_days_in_phase_order_and_reset_week_on_phase_change() {
        val p = phased()
        val s0 = start(p)
        val keys = ArrayList<String>()
        var s = s0
        val seen = ArrayList<Triple<String, Int, Int>>()
        repeat(7) {
            val d = E.plan(p, s, 1).single()
            keys += d.dayKey
            seen += Triple(d.phaseKey!!, d.week, d.cycle)
            s = step(p, s)
        }
        assertEquals(listOf("A", "B", "A", "B", "B", "C", "A"), keys)
        // 근비대 1주차 2회, 2주차 2회, 근력 1주차 2회, 다시 1단계(cycle 2)
        assertEquals(listOf("hyp" to 1, "hyp" to 1, "hyp" to 2, "hyp" to 2, "str" to 1, "str" to 1, "hyp" to 1), seen.map { it.first to it.second })
        assertEquals(2, seen.last().third)
    }

    @Test
    fun phases_plan_carries_phase_name_and_state_phase_index() {
        val p = phased()
        val plan = E.plan(p, start(p), 6)
        assertEquals("근비대", plan.first().phaseName)
        assertEquals("str", plan[4].phaseKey)
        val after = walk(p, start(p), 4).last()
        assertEquals(1, after.phase)
        assertEquals(1, after.week)
        assertEquals(2, after.weeksDone)
    }

    @Test
    fun phase_end_runs_cycle_end_once_per_phase() {
        val p = phased()
        val states = walk(p, start(p), 8)
        // 1단계(4회) 끝에 +2.5, 2단계(2회) 끝에 +2.5, 한 바퀴를 돌고 다시 1단계로
        assertEquals(100.0, states[2].tm["squat"])
        assertEquals(102.5, states[3].tm["squat"])
        assertEquals(102.5, states[4].tm["squat"])
        assertEquals(105.0, states[5].tm["squat"])
    }

    @Test
    fun weekly_override_is_picked_by_week_inside_the_phase() {
        val p = parse(
            """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,
              "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
              "days":[${day("A", sets = """{"count":1,"reps":5,"load":{"type":"PERCENT_TM","value":0.5},"weekly":[{"value":0.6},{"value":0.7}]}""")}],
              "phases":[{"key":"p1","name":"하나","weeks":2,"days":["A"]},{"key":"p2","name":"둘","weeks":2,"days":["A"]}]}""",
        )
        val weights = E.plan(p, start(p), 4).map { it.exercises.single().sets.single().targetWeightKg }
        // 단계가 바뀌면 weekly 도 1주차부터 다시: 60, 70, 60, 70
        assertEquals(listOf(60.0, 70.0, 60.0, 70.0), weights)
    }

    @Test
    fun finish_on_end_marks_finished_and_plan_is_empty() {
        val p = phased("""{"type":"FINISH"}""")
        val states = walk(p, start(p), 6)
        assertTrue(states.last().finished)
        assertFalse(states[4].finished)
        assertEquals(6, states.last().seq)
        assertTrue(E.plan(p, states.last(), 3).isEmpty())
        // 끝난 뒤의 이벤트는 상태를 바꾸지 않는다
        val after = E.apply(p, states.last(), ProgramEvent.Skipped(7, SkipPolicy.FIXED_DATE))
        assertEquals(states.last(), after)
    }

    @Test
    fun repeat_default_restarts_phase_zero_and_bumps_cycle() {
        val p = phased()
        val s = walk(p, start(p), 6).last()
        assertEquals(0, s.phase)
        assertEquals(1, s.week)
        assertEquals(2, s.cycle)
        assertEquals(3, s.weeksDone)
        assertFalse(s.finished)
        assertEquals(0, s.nextDayIndex)
    }

    @Test
    fun plan_stops_at_the_end_of_a_finishing_program() {
        val p = phased("""{"type":"FINISH"}""")
        assertEquals(6, E.plan(p, start(p), 10).size)
    }

    @Test
    fun duration_weeks_finish_after_n_weeks_without_phases() {
        val p = parse(
            """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,"durationWeeks":2,
              "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
              "progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},
              "days":[${day("A", sets = """{"count":3,"reps":5,"load":{"type":"WORKING"}}""")},${day("B", sets = """{"count":3,"reps":5,"load":{"type":"WORKING"}}""")}]}""",
        )
        val s0 = E.initialState(p, emptyMap(), mapOf("squat" to 60.0))
        val states = walk(p, s0, 4)
        assertFalse(states[2].finished)
        assertTrue(states[3].finished)
        assertEquals(2, states[3].weeksDone)
        assertEquals(70.0, states[3].working["squat"])
    }

    @Test
    fun duration_weeks_repeat_keeps_going_and_weeks_done_grows() {
        val p = parse(
            """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,"durationWeeks":1,"onEnd":{"type":"REPEAT"},
              "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
              "days":[${day("A")}]}""",
        )
        val states = walk(p, start(p), 3)
        assertFalse(states.last().finished)
        assertEquals(3, states.last().weeksDone)
        assertEquals(4, states.last().cycle)
    }

    @Test
    fun definition_without_new_fields_serializes_without_them() {
        val p = phased()
        val plain = parse("""{"schemaVersion":1,"name":"P","lifts":{"squat":{"exercise":{"id":"$squatId"}}},"days":[${day("A")}]}""")
        val json = AppJson.encodeToString(ProgramDefinition.serializer(), plain)
        assertFalse(json.contains("phases") || json.contains("durationWeeks") || json.contains("onEnd"))
        val state = AppJson.encodeToString(ProgramState.serializer(), E.initialState(plain, mapOf("squat" to 100.0), emptyMap()))
        assertFalse(state.contains("e1rm") || state.contains("phase") || state.contains("finished"))
        assertTrue(E.plan(p, start(p), 1).single().phaseKey == "hyp")
    }

    // ------------------------------------------------------------ RPE

    @Test
    fun rpe_table_values() {
        // 5회 @ RPE 8 = pct10(7)
        assertEquals(0.811, RpeTable.pct(5, 8.0), 1e-9)
        assertEquals(1.0, RpeTable.pct(1, 10.0), 1e-9)
        // 0.5 칸은 이웃 평균: 5회 @ 7.5 = (pct10(7)+pct10(8))/2
        assertEquals((0.811 + 0.786) / 2, RpeTable.pct(5, 7.5), 1e-9)
        // 12 초과는 1/(1+r/30)
        assertEquals(1.0 / (1 + 14 / 30.0), RpeTable.pct10(14.0), 1e-9)
        assertEquals(0.680, RpeTable.pct10(12.0), 1e-9)
    }

    private fun rpeProgram(load: String = """{"type":"RPE","rpe":8}""", extraSets: String = "", rule: String = "") = parse(
        """{"schemaVersion":1,"name":"R","roundingKg":2.5,"barKg":0,
          "lifts":{"squat":{"exercise":{"id":"$squatId"}},"bench":{"exercise":{"id":"$benchId"}}},
          ${if (rule.isEmpty()) "" else "\"progression\":{\"squat\":$rule},"}
          "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":$load}$extraSets]}]}]}""",
    )

    @Test
    fun rpe_load_weight_is_e1rm_times_table_rounded_and_target_rpe_is_planned() {
        val p = rpeProgram()
        assertEquals(mapOf("squat" to Needs.E1RM), E.requiredInputs(p))
        assertEquals(setOf("squat"), E.requiredE1rm(p))
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val set = E.plan(p, s, 1).single().exercises.single().sets.single()
        // 140 × 0.811 = 113.54 → 가장 가까운 2.5 배수 112.5
        assertEquals(112.5, set.targetWeightKg)
        assertEquals(8.0, set.targetRpe)
    }

    @Test
    fun rir_converts_to_rpe_and_other_loads_have_no_target_rpe() {
        val p = rpeProgram(load = """{"type":"RPE","rir":3}""", extraSets = """,{"count":1,"reps":5,"load":{"type":"FIXED","kg":50}}""")
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val sets = E.plan(p, s, 1).single().exercises.single().sets
        assertEquals(7.0, sets[0].targetRpe)
        // 140 × pct10(8) = 110.04 → 110
        assertEquals(110.0, sets[0].targetWeightKg)
        assertNull(sets[1].targetRpe)
    }

    @Test
    fun missing_e1rm_is_rejected_by_initial_state() {
        val p = rpeProgram()
        val e = runCatching { E.initialState(p, emptyMap(), emptyMap()) }.exceptionOrNull()
        assertTrue(e is IllegalArgumentException && e.message!!.contains("squat"))
    }

    @Test
    fun key_with_other_loads_needs_both_tm_and_e1rm() {
        val p = rpeProgram(extraSets = """,{"count":1,"reps":3,"load":{"type":"PERCENT_TM","value":0.9}}""")
        assertEquals(mapOf("squat" to Needs.TM), E.requiredInputs(p))
        assertEquals(setOf("squat"), E.requiredE1rm(p))
    }

    private fun doRpe(p: ProgramDefinition, s: ProgramState, reps: Int?, weight: Double?, rpe: Double?): ProgramState {
        val d = E.plan(p, s, 1).single()
        val sets = d.exercises.single().sets.mapIndexed { i, ps ->
            if (i == 0) PerformedSet(ps.plannedSetKey, reps, weight, rpe = rpe) else PerformedSet(ps.plannedSetKey, ps.targetReps, ps.targetWeightKg)
        }
        return E.apply(p, s, ProgramEvent.Completed(d.planSeq, listOf(PerformedExercise("squat", false, sets))))
    }

    @Test
    fun e1rm_updates_from_top_set_using_logged_rpe() {
        val p = rpeProgram()
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        // 120kg × 5회가 RPE 9 였다 → 120 / pct10(6)=0.837 = 143.37 → 143.5
        assertEquals(143.5, doRpe(p, s, 5, 120.0, 9.0).e1rm["squat"])
    }

    @Test
    fun e1rm_update_falls_back_to_target_rpe_and_skips_zero_or_over_twelve_reps() {
        val p = rpeProgram()
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        // 기록 RPE 없음 → 목표 RPE 8: 115 / 0.811 = 141.8 → 142.0
        assertEquals(142.0, doRpe(p, s, 5, 115.0, null).e1rm["squat"])
        assertEquals(140.0, doRpe(p, s, 0, 115.0, 9.0).e1rm["squat"])
        assertEquals(140.0, doRpe(p, s, 13, 60.0, 9.0).e1rm["squat"])
    }

    @Test
    fun e1rm_update_uses_rir_converted_by_the_caller_and_first_recorded_set() {
        val p = rpeProgram(extraSets = """,{"count":3,"reps":5,"load":{"type":"RPE","rpe":7}}""")
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val d = E.plan(p, s, 1).single()
        val planned = d.exercises.single().sets
        // 탑 세트는 기록이 없고(무게·횟수 없음) 첫 백오프 세트만 기록: 그 세트가 탑 세트가 된다
        val performed = planned.drop(1).mapIndexed { i, ps ->
            PerformedSet(ps.plannedSetKey, 5, 105.0, rpe = if (i == 0) 10.0 - 3 else null)
        }
        val next = E.apply(p, s, ProgramEvent.Completed(d.planSeq, listOf(PerformedExercise("squat", false, performed))))
        // 105 / pct10(5+3 = 8)=0.786 = 133.6 → 133.5
        assertEquals(133.5, next.e1rm["squat"])
    }

    @Test
    fun rpe_sets_are_excluded_from_success_and_failure_judgement() {
        val p = parse(
            """{"schemaVersion":1,"name":"R","roundingKg":2.5,"barKg":0,
              "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
              "progression":{"squat":{"type":"LINEAR","incrementKg":2.5,"failuresBeforeDeload":1}},
              "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[
                {"count":1,"reps":5,"load":{"type":"RPE","rpe":8}},{"count":3,"reps":5,"load":{"type":"WORKING"}}]}]}]}""",
        )
        val s = E.initialState(p, emptyMap(), mapOf("squat" to 100.0), mapOf("squat" to 140.0))
        val d = E.plan(p, s, 1).single()
        // RPE 세트는 0회로 실패처럼 기록해도, 나머지 작업 세트를 채웠으면 성공으로 판정
        val sets = d.exercises.single().sets.mapIndexed { i, ps -> PerformedSet(ps.plannedSetKey, if (i == 0) 0 else ps.targetReps, ps.targetWeightKg) }
        val next = E.apply(p, s, ProgramEvent.Completed(d.planSeq, listOf(PerformedExercise("squat", false, sets))))
        assertEquals(102.5, next.working["squat"])
        assertEquals(0, next.failStreak["squat"] ?: 0)
    }

    @Test
    fun plan_over_several_sessions_keeps_e1rm_stable() {
        val p = rpeProgram(extraSets = """,{"count":3,"reps":5,"load":{"type":"RPE","rpe":7}}""")
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val plan = E.plan(p, s, 4)
        assertEquals(1, plan.map { it.exercises.single().sets.first().targetWeightKg }.toSet().size)
    }

    @Test
    fun adjusted_event_can_set_e1rm() {
        val p = rpeProgram()
        val s = E.initialState(p, emptyMap(), emptyMap(), mapOf("squat" to 140.0))
        val next = E.apply(p, s, ProgramEvent.Adjusted(emptyMap(), emptyMap(), mapOf("squat" to 150.0)))
        assertEquals(150.0, next.e1rm["squat"])
    }
}
