package com.fitlog.engine

import kotlin.test.Test
import kotlin.test.assertEquals

class StartWeightsTest {
    private fun def(
        sets: List<SetSpec>, workingPercent: Double? = null, startPercent: Double? = null, tmPercent: Double = 0.9,
        extra: List<DayExercise> = emptyList(),
    ) = ProgramDefinition(
        schemaVersion = 1, name = "t", tmPercent = tmPercent, workingPercent = workingPercent,
        lifts = mapOf("bench" to Lift(ExerciseRef(id = "b"), startPercent = startPercent), "row" to Lift(ExerciseRef(id = "r"))),
        days = listOf(Day("A", "A", null, listOf(DayExercise("bench", sets = sets)) + extra)),
    )

    private fun w(value: Double = 1.0) = Load.Working(value)

    @Test
    fun lift_start_percent_wins_over_everything() {
        val d = def(listOf(SetSpec(reps = 5, load = w())), workingPercent = 0.7, startPercent = 0.65)
        assertEquals(0.65, startPercent(d, "bench", Needs.WORKING))
        assertEquals(0.65, startPercent(d, "bench", Needs.TM))
        assertEquals(0.65, startPercent(d, "bench", Needs.E1RM))
    }

    @Test
    fun tm_and_e1rm_and_explicit_working() {
        val d = def(listOf(SetSpec(reps = 5, load = w())), workingPercent = 0.7, tmPercent = 0.85)
        assertEquals(0.85, startPercent(d, "bench", Needs.TM))
        assertEquals(1.0, startPercent(d, "bench", Needs.E1RM))
        assertEquals(0.7, startPercent(d, "bench", Needs.WORKING))
    }

    @Test
    fun back_calculation_top_set_reps_range_and_rir() {
        val d = def(listOf(SetSpec(reps = 6, repsMax = 8, rir = 3, load = w())))
        assertEquals(1 / (1 + 11 / 30.0), startPercent(d, "bench", Needs.WORKING), 1e-9) // 0.732
    }

    @Test
    fun back_calculation_default_rir_2_for_5x5() {
        val d = def(listOf(SetSpec(count = 5, reps = 5, load = w())))
        assertEquals(0.8108, startPercent(d, "bench", Needs.WORKING), 0.0005)
    }

    @Test
    fun back_calculation_clamps_to_half_and_ninety_percent() {
        assertEquals(0.9, startPercent(def(listOf(SetSpec(reps = 1, rir = 0, load = w(0.5)))), "bench", Needs.WORKING)) // 1/(1+1/30)/0.5 > 0.9
        assertEquals(0.5, startPercent(def(listOf(SetSpec(reps = 20, rir = 5, load = w(1.2)))), "bench", Needs.WORKING)) // 0.455 -> 0.5
    }

    @Test
    fun back_calculation_takes_minimum_across_sets_including_back_off() {
        val d = def(listOf(
            SetSpec(reps = 6, repsMax = 8, rir = 3, load = w(1.0)),
            SetSpec(count = 3, reps = 8, repsMax = 10, load = w(0.857)), // 0.833
            SetSpec(reps = 10, warmup = true, load = w(0.5)),
            SetSpec(reps = 15, drop = true, load = w(0.5)),
        ))
        assertEquals(0.7317, startPercent(d, "bench", Needs.WORKING), 0.0005)
    }

    @Test
    fun amrap_uses_reps_not_repsMax_and_weekly_first_week_applies() {
        val d = def(listOf(SetSpec(reps = 5, repsMax = 10, amrap = true, rir = 0, load = w(), weekly = listOf(WeeklyOverride(reps = 3, value = 0.9)))))
        // week 1: reps 3, rir 0, value 0.9 → 1/(1+3/30)/0.9 = 1.01 → 0.9
        assertEquals(0.9, startPercent(d, "bench", Needs.WORKING))
    }

    @Test
    fun no_matching_sets_falls_back_to_point_eight() {
        val d = def(listOf(SetSpec(reps = 5, load = Load.PercentTm(0.8))))
        assertEquals(0.8, startPercent(d, "bench", Needs.WORKING))
        assertEquals(0.8, startPercent(d, "row", Needs.WORKING))
    }

    @Test
    fun only_sets_of_the_same_state_key_count() {
        val d = def(
            listOf(SetSpec(reps = 5, rir = 2, load = w())),
            extra = listOf(DayExercise("row", sets = listOf(SetSpec(reps = 12, rir = 3, load = w())))),
        )
        assertEquals(1 / (1 + 7 / 30.0), startPercent(d, "bench", Needs.WORKING), 1e-9)
        assertEquals(1 / (1 + 15 / 30.0), startPercent(d, "row", Needs.WORKING), 1e-9)
    }

    @Test
    fun max_kg_for_reps() {
        assertEquals(104.0, maxKgForReps(104.0, 1))
        assertEquals(104.0, maxKgForReps(104.0, 0))
        assertEquals(104 / (1 + 8 / 30.0), maxKgForReps(104.0, 8), 1e-9)
    }

    @Test
    fun explicit_percent_is_capped_by_what_the_reps_allow() {
        // AI 가 workingPercent 1.0 을 적은 사례: 6~8회로는 불가능(한계 0.789) → 무시하고 자동 계산(여유 2회) 1/(1+10/30) = 0.75
        val top = SetSpec(reps = 6, repsMax = 8, load = w())
        assertEquals(0.75, startPercent(def(listOf(top), workingPercent = 1.0), "bench", Needs.WORKING), 0.001)
        // 세트에 rir 이 있으면 그 값으로: 1/(1+11/30) = 0.732
        assertEquals(0.732, startPercent(def(listOf(top.copy(rir = 3)), workingPercent = 1.0), "bench", Needs.WORKING), 0.001)
        // 종목 startPercent 도 같은 규칙. 한계 아래 값은 그대로
        assertEquals(0.75, startPercent(def(listOf(top), startPercent = 0.95), "bench", Needs.WORKING), 0.001)
        assertEquals(0.7, startPercent(def(listOf(top), workingPercent = 0.7), "bench", Needs.WORKING), 0.001)
        assertEquals(0.78, startPercent(def(listOf(top), workingPercent = 0.78), "bench", Needs.WORKING), 0.001)
    }

    @Test
    fun program_warnings_for_impossible_percent_and_rir_only_in_description() {
        val top = SetSpec(reps = 6, repsMax = 8, load = w())
        val bad = def(listOf(top), workingPercent = 1.0).copy(description = "1~3주기 목표 RIR 3→2")
        val w = programWarnings(bad)
        assertEquals(listOf("/workingPercent", "/description"), w.map { it.path })
        // 고친 정의: 비율을 비우고 세트에 rir
        assertEquals(emptyList(), programWarnings(def(listOf(top.copy(rir = 3))).copy(description = "목표 RIR 3")))
        assertEquals(listOf("/lifts/bench/startPercent"), programWarnings(def(listOf(top), startPercent = 0.95)).map { it.path })
    }
}
