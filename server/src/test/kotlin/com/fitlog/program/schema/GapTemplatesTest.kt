package com.fitlog.program.schema

import com.fitlog.engine.EngineTestUtil.E
import com.fitlog.engine.EngineTestUtil.performed
import com.fitlog.engine.EngineTestUtil.step
import com.fitlog.engine.Load
import com.fitlog.engine.Needs
import com.fitlog.engine.PerformedExercise
import com.fitlog.engine.PerformedSet
import com.fitlog.engine.PlannedDay
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEvent
import com.fitlog.engine.Rule
import com.fitlog.program.catalog.ProgramTemplates
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/templates-filters.md 1절: 4-4-8 RPE 전신, 5/3/1 SST, Rippler T3 총 반복. 엔진 골든(DB 없음) */
class GapTemplatesTest {
    private val seedIds: Set<String> by lazy {
        val text = javaClass.getResourceAsStream("/db/SEED_EXERCISES.md")!!.readBytes().toString(Charsets.UTF_8)
        Regex("`(019b76da-4000-7000-8000-[0-9a-f]{12})`").findAll(text).map { it.groupValues[1] }.toSet()
    }
    private val resolver: ExerciseResolver = { ref ->
        val id = ref.id
        if (id != null && id in seedIds) ResolveResult.Found(id) else ResolveResult.Failed("unknown exercise $id")
    }

    private fun load(key: String): ProgramDefinition {
        val r = ProgramValidator.validate(ProgramTemplates.readJson(key), resolver)
        assertTrue(r is ValidationResult.Valid, "$key: ${(r as? ValidationResult.Invalid)?.errors}")
        return (r as ValidationResult.Valid).definition
    }

    private fun ex(day: PlannedDay, key: String, nth: Int = 0): PlannedExercise = day.exercises.filter { it.key == key }[nth]

    // ------------------------------------------------------------ Ivysaur 4-4-8 (PRG-19)

    private val iv = load("rpe-fullbody-3day")
    private val e1 = mapOf("squat" to 140.0, "bench" to 100.0, "deadlift" to 180.0, "ohp" to 60.0)

    @Test
    fun rpe_fullbody_needs_only_four_e1rm_values_and_has_display_fields() {
        assertEquals(setOf("squat", "bench", "deadlift", "ohp"), E.requiredE1rm(iv))
        assertTrue(E.requiredInputs(iv).filterValues { it == Needs.TM }.isEmpty())
        assertEquals("POWERBUILDING", iv.category)
        assertEquals("INTERMEDIATE", iv.level)
        assertEquals(listOf("Ivysaur 4-4-8", "4-4-8"), iv.aka)
        assertNotNull(iv.rules)
        assertEquals(2, iv.cycleWeeks)
        assertEquals(listOf("D1", "D2", "D3"), iv.days.map { it.key })
        assertTrue(iv.progression.keys.none { it in e1.keys }, "RPE-only lifts must have no progression rule")
    }

    @Test
    fun rpe_fullbody_alternates_four_rep_and_eight_rep_weeks_with_rpe_weights() {
        val s0 = E.initialState(iv, emptyMap(), mapOf("row" to 60.0, "pulldown" to 50.0), e1)
        val plan = E.plan(iv, s0, 6)
        val a = ex(plan[0], "bench") // A주 벤치(RPE 8 x3 + RPE 9 x1, 4회)
        assertEquals(listOf(4, 4, 4, 4), a.sets.map { it.targetReps })
        assertEquals(listOf(8.0, 8.0, 8.0, 9.0), a.sets.map { it.targetRpe })
        assertEquals(listOf(82.5, 82.5, 82.5, 87.5), a.sets.map { it.targetWeightKg }) // e1RM 100 x 0.837 / 0.863
        val b = ex(plan[3], "bench") // B주 같은 요일(8회)
        assertEquals(listOf(8, 8, 8, 8), b.sets.map { it.targetReps })
        assertEquals(listOf(75.0, 75.0, 75.0, 75.0), b.sets.map { it.targetWeightKg }) // 0.739 / 0.762
        assertEquals(listOf(1, 1, 1, 2, 2, 2), plan.map { it.week })
        // 가벼운 3일차는 RPE 7
        val light = ex(plan[2], "bench")
        assertEquals(List(3) { 7.0 }, light.sets.map { it.targetRpe })
        assertTrue(light.sets.all { it.targetWeightKg!! < 82.5 })
        // 보조는 첫 운동에서 무게를 정하는 범위 세트가 아니라 시작 값이 있으면 그 무게
        assertEquals(List(3) { 60.0 }, ex(plan[0], "row").sets.map { it.targetWeightKg })
        assertEquals(8, ex(plan[0], "row").sets.first().targetReps)
        assertEquals(12, ex(plan[0], "row").sets.first().targetRepsMax)
        // 데드리프트는 주 1번 2세트
        assertEquals(2, ex(plan[1], "deadlift").sets.size)
    }

    @Test
    fun rpe_fullbody_logged_top_set_updates_e1rm_and_next_weight() {
        val s0 = E.initialState(iv, emptyMap(), mapOf("row" to 60.0, "pulldown" to 50.0), e1)
        val day = E.plan(iv, s0, 1).single()
        val ev = performed(day, weightFor = { _, set, _ -> set.targetWeightKg }).let { base ->
            // 벤치 첫 세트를 90 x 4 @ RPE 8 로 기록 -> 기준 1RM = 90 / 0.837 = 107.5(0.5 단위 반올림)
            ProgramEvent.Completed(
                base.planSeq,
                base.exercises.map { pe ->
                    if (pe.liftKey != "bench") pe
                    else PerformedExercise(pe.liftKey, pe.accessory, pe.sets.mapIndexed { i, s ->
                        if (i == 0) PerformedSet(s.plannedSetKey, 4, 90.0, false, "NORMAL", 8.0) else s
                    })
                },
            )
        }
        val s1 = E.apply(iv, s0, ev)
        assertEquals(107.5, s1.e1rm["bench"])
        assertEquals(180.0, s1.e1rm["deadlift"]) // 그날 하지 않은 종목은 그대로
        val nextWeek = ex(E.plan(iv, s1, 3)[1], "bench", 0) // D1 다음 D2, 그 다음 D3(RPE 7 x4회)
        assertEquals(7.0, nextWeek.sets.first().targetRpe)
        assertEquals(87.5, nextWeek.sets.first().targetWeightKg) // 107.5 x 0.811 = 87.2 -> 87.5
    }

    @Test
    fun rpe_fullbody_cycle_returns_to_week_one_after_two_weeks() {
        var s = E.initialState(iv, emptyMap(), mapOf("row" to 60.0, "pulldown" to 50.0), e1)
        repeat(6) { s = step(iv, s) }
        assertEquals(1, s.week)
        assertEquals(2, s.cycle)
    }

    // ------------------------------------------------------------ 5/3/1 SST (PRG-20)

    private val sst = load("wendler-531-sst")

    @Test
    fun sst_has_three_shared_slots_with_total_reps_and_main_tm_inputs_only() {
        assertEquals("wendler-531", sst.family)
        assertEquals("SST", sst.variantLabel)
        assertEquals(listOf("5/3/1 SST", "5/3/1 Simplest Strength Template"), sst.aka)
        assertEquals(4, sst.cycleWeeks)
        assertEquals(setOf("push", "pull", "legcore"), sst.lifts.filterValues { it.slot != null }.keys)
        val mustGive = E.requiredInputs(sst).keys - E.optionalInputs(sst)
        assertEquals(setOf("squat", "bench", "deadlift", "ohp"), mustGive) // 슬롯은 시작 값을 비워 둘 수 있다
        assertTrue(mustGive.all { E.requiredInputs(sst)[it] == Needs.TM })
        assertTrue(E.optionalInputs(sst).containsAll(listOf("push", "pull", "legcore")))
        for (d in sst.days) {
            assertEquals(4, d.exercises.size, d.key)
            val slots = d.exercises.filter { sst.lifts[it.lift]?.slot != null }
            assertEquals(listOf("push", "pull", "legcore"), slots.map { it.lift })
            assertTrue(slots.all { it.accessory && it.sets.single().totalReps?.min == 50 && it.sets.single().totalReps?.max == 100 })
        }
        assertTrue(sst.progression.filterKeys { it in setOf("push", "pull", "legcore") }.values.all { it is Rule.Double })
    }

    @Test
    fun sst_plan_shows_unchosen_slots_with_total_reps_and_drops_them_in_deload_week() {
        val s0 = E.initialState(sst, mapOf("squat" to 100.0, "bench" to 80.0, "deadlift" to 120.0, "ohp" to 50.0), emptyMap())
        val plan = E.plan(sst, s0, 16)
        val w1 = plan.first { it.week == 1 }
        val push = ex(w1, "push")
        assertNull(push.exerciseId)
        assertEquals("밀기", push.slot!!.label)
        assertEquals(1, push.sets.size)
        assertEquals(50, push.sets.single().totalReps!!.min)
        assertEquals(100, push.sets.single().totalReps!!.max)
        assertEquals(listOf("squat", "push", "pull", "legcore"), w1.exercises.map { it.key })
        for (d in plan.filter { it.week == 4 }) assertEquals(1, d.exercises.size, "deload week keeps main only")
        assertEquals(16, plan.size)
    }

    @Test
    fun sst_cycle_end_adds_tm_like_the_other_531_variants() {
        var s = E.initialState(sst, mapOf("squat" to 100.0, "bench" to 80.0, "deadlift" to 120.0, "ohp" to 50.0), emptyMap())
        repeat(16) { s = step(sst, s) }
        assertEquals(2, s.cycle)
        assertEquals(105.0, s.tm["squat"])
        assertEquals(82.5, s.tm["bench"])
    }

    // ------------------------------------------------------------ Rippler T3 총 반복 (PRG-21)

    private val rp = load("rippler-12week")
    private val rpTm = mapOf(
        "bench" to 100.0, "bench_t2" to 80.0, "squat" to 140.0, "squat_t2" to 110.0,
        "ohp" to 60.0, "ohp_t2" to 40.0, "deadlift" to 180.0, "deadlift_t2" to 140.0,
    )

    @Test
    fun rippler_t3_uses_block_total_reps_and_stops_in_the_last_two_weeks() {
        val plan = E.plan(rp, E.initialState(rp, rpTm, emptyMap()), 48)
        fun t3(week: Int) = plan.first { it.week == week }.exercises.filter { it.key in setOf("pulldown", "pushdown") }
        val expected = mapOf(1 to (50 to 60), 3 to (50 to 60), 4 to (40 to 48), 6 to (40 to 48), 7 to (30 to 36), 9 to (30 to 36), 10 to (20 to 24))
        for ((w, mm) in expected) {
            val xs = t3(w)
            assertEquals(2, xs.size, "week $w")
            for (x in xs) {
                assertEquals(1, x.sets.size, "week $w ${x.key}")
                assertEquals(mm.first, x.sets.single().totalReps!!.min, "week $w")
                assertEquals(mm.second, x.sets.single().totalReps!!.max, "week $w")
            }
        }
        assertTrue(t3(11).isEmpty() && t3(12).isEmpty())
    }

    @Test
    fun rippler_t3_reaching_total_max_raises_the_weight() {
        val s0 = E.initialState(rp, rpTm, emptyMap())
        val day = E.plan(rp, s0, 1).single()
        val ev = performed(day, repsFor = { x, set, _ -> if (x.key == "pulldown") 60 else set.targetReps },
            weightFor = { x, set, _ -> if (x.key == "pulldown") 30.0 else set.targetWeightKg })
        assertEquals(32.5, E.apply(rp, s0, ev).working["pulldown"]) // 합계 60 = 상한 -> +2.5
        val low = performed(day, repsFor = { x, set, _ -> if (x.key == "pulldown") 52 else set.targetReps },
            weightFor = { x, set, _ -> if (x.key == "pulldown") 30.0 else set.targetWeightKg })
        assertEquals(30.0, E.apply(rp, s0, low).working["pulldown"]) // 목표(50)는 넘었지만 상한 미달 -> 유지
    }

    @Test
    fun rippler_still_runs_a_full_cycle_with_new_t3() {
        var s = E.initialState(rp, rpTm, emptyMap())
        repeat(48) { s = step(rp, s) }
        assertEquals(2, s.cycle)
        assertEquals(102.5, s.tm["bench"])
    }

    @Test
    fun load_types_of_new_templates_are_as_designed() {
        val loads = iv.days.flatMap { it.exercises }.flatMap { it.sets }.map { it.load }
        assertTrue(loads.any { it is Load.Rpe })
    }
}
