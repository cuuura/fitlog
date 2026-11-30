package com.fitlog.engine

import com.fitlog.core.AppJson
import com.fitlog.engine.EngineTestUtil.E
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/slots-timed.md 5절 엔진 항목: 슬롯 미선택 계획·총 반복·시간 세트·LADDER */
class EngineSlotsTimedTest {
    private val rowId = "019b76da-4000-7000-8000-000000000015"
    private val pushA = "019b76da-4000-7000-8000-00000000004e"
    private val pushB = "019b76da-4000-7000-8000-00000000003f"
    private val pushC = "019b76da-4000-7000-8000-00000000004f"
    private val plankId = "019b76da-4000-7000-8000-000000000054"

    private fun parse(json: String): ProgramDefinition = AppJson.decodeFromString(json)

    private fun program(lifts: String, progression: String, sets: Map<String, String>, extra: String = ""): ProgramDefinition = parse(
        """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,
          "lifts":{$lifts},"progression":{$progression},
          "days":[{"key":"A","name":"A","exercises":[${sets.entries.joinToString(",") { """{"lift":"${it.key}","sets":[${it.value}]}""" }}]}]$extra}""",
    )

    /** 계획대로 수행. 시간 세트는 durationSec 로, 나머지는 reps 로. [value] 로 세트별 값을 바꾼다 */
    private fun perform(day: PlannedDay, value: (PlannedExercise, PlannedSet) -> Int? = { _, s -> s.targetDurationSec ?: s.targetReps }): ProgramEvent.Completed =
        ProgramEvent.Completed(
            day.planSeq,
            day.exercises.map { ex ->
                PerformedExercise(
                    ex.key, ex.accessory,
                    ex.sets.map { s ->
                        val v = value(ex, s)
                        if (s.targetDurationSec != null) PerformedSet(s.plannedSetKey, 0, s.targetWeightKg, s.isWarmup, durationSec = v)
                        else PerformedSet(s.plannedSetKey, v, s.targetWeightKg, s.isWarmup)
                    },
                )
            },
        )

    private fun step(p: ProgramDefinition, s: ProgramState, value: (PlannedExercise, PlannedSet) -> Int? = { _, set -> set.targetDurationSec ?: set.targetReps }): ProgramState =
        E.apply(p, s, perform(E.plan(p, s, 1).single(), value))

    // ------------------------------------------------------------ 슬롯

    private val slotLifts = """"pull1":{"slot":{"label":"당기기","muscles":["BACK","LATS"],"type":["DUMBBELL","MACHINE"]}}"""
    private val slotSets = """{"count":3,"reps":8,"repsMax":12,"load":{"type":"WORKING"}}"""

    @Test
    fun unchosen_slot_plan_omits_exercise_id_and_carries_slot() {
        val p = program(slotLifts, """"pull1":{"type":"DOUBLE","incrementKg":2.5}""", mapOf("pull1" to slotSets))
        // 시작 무게를 비워도 시작된다(슬롯은 항상 첫 운동에서 정함)
        assertTrue("pull1" in E.optionalInputs(p))
        val s = E.initialState(p, emptyMap(), emptyMap())
        val ex = E.plan(p, s, 1).single().exercises.single()
        assertNull(ex.exerciseId)
        assertEquals("당기기", ex.slot!!.label)
        assertEquals(listOf("BACK", "LATS"), ex.slot!!.muscles)
        assertEquals(3, ex.sets.size)
        assertNull(ex.sets[0].targetWeightKg)
        assertNull(ex.ladder)
        // JSON: exerciseId 는 생략된다
        val json = AppJson.encodeToString(PlannedExercise.serializer(), ex)
        assertTrue("exerciseId" !in json && "\"slot\"" in json, json)
    }

    @Test
    fun chosen_slot_keeps_slot_and_sets_first_session_weight() {
        val lifts = """"pull1":{"exercise":{"id":"$rowId"},"slot":{"label":"당기기","muscles":["LATS"]}}"""
        val p = program(lifts, """"pull1":{"type":"DOUBLE","incrementKg":2.5}""", mapOf("pull1" to slotSets))
        val s0 = E.initialState(p, emptyMap(), emptyMap())
        val ex = E.plan(p, s0, 1).single().exercises.single()
        assertEquals(rowId, ex.exerciseId)
        assertEquals("당기기", ex.slot!!.label)
        // 첫 운동에서 기록한 무게(최소)가 working 이 된다
        val day = E.plan(p, s0, 1).single()
        val ev = ProgramEvent.Completed(day.planSeq, listOf(PerformedExercise("pull1", false, day.exercises[0].sets.map { PerformedSet(it.plannedSetKey, 12, 20.0, false) })))
        val s1 = E.apply(p, s0, ev)
        assertEquals(22.5, s1.working["pull1"]) // 상한(12회) 달성이라 20 -> 22.5
    }

    // ------------------------------------------------------------ 총 반복

    private val totalSets = """{"totalReps":{"min":50,"max":100},"load":{"type":"BODYWEIGHT"}}"""

    @Test
    fun total_reps_plans_one_set_and_judges_the_sum_of_all_logged_sets() {
        val lifts = """"pull1":{"exercise":{"id":"$rowId"}}"""
        val p = program(lifts, """"pull1":{"type":"DOUBLE","incrementKg":2.5}""", mapOf("pull1" to totalSets))
        val s0 = E.initialState(p, emptyMap(), mapOf("pull1" to 20.0))
        val set = E.plan(p, s0, 1).single().exercises.single().sets.single()
        assertEquals(50, set.targetReps)
        assertEquals(TotalReps(50, 100), set.totalReps)
        assertNull(set.targetRepsMax)
        fun session(counts: List<Int>): ProgramEvent.Completed {
            val day = E.plan(p, s0, 1).single()
            return ProgramEvent.Completed(
                day.planSeq,
                listOf(PerformedExercise("pull1", false, counts.mapIndexed { i, c -> PerformedSet(if (i == 0) day.exercises[0].sets[0].plannedSetKey else null, c, 0.0, false) })),
            )
        }
        // 합계 100 이상(상한) -> 증량, 합계 50~99 -> 유지, 합계 50 미만 -> 실패
        assertEquals(22.5, E.apply(p, s0, session(listOf(40, 35, 25))).working["pull1"])
        val hold = E.apply(p, s0, session(listOf(30, 25)))
        assertEquals(20.0, hold.working["pull1"])
        assertTrue(hold.failStreak["pull1"] in listOf(null, 0))
        assertEquals(1, E.apply(p, s0, session(listOf(20, 15))).failStreak["pull1"])
    }

    // ------------------------------------------------------------ 시간 세트

    private val plankSets = """{"count":3,"durationSec":30,"load":{"type":"NONE"}}"""

    @Test
    fun timed_set_plans_target_duration_and_zero_reps() {
        val p = program(""""plank":{"exercise":{"id":"$plankId"}}""", """"plank":{"type":"LINEAR","incrementKg":0,"incrementSec":5}""", mapOf("plank" to plankSets))
        val s0 = E.initialState(p, emptyMap(), emptyMap())
        val set = E.plan(p, s0, 1).single().exercises.single().sets.first()
        assertEquals(30, set.targetDurationSec)
        assertEquals(0, set.targetReps)
        assertNull(set.targetDurationMaxSec)
    }

    @Test
    fun linear_timed_adds_seconds_when_all_sets_reach_target_and_deloads_seconds_on_repeated_failure() {
        val p = program(""""plank":{"exercise":{"id":"$plankId"}}""", """"plank":{"type":"LINEAR","incrementKg":0,"incrementSec":5,"failuresBeforeDeload":2,"deloadPercent":0.2}""", mapOf("plank" to plankSets))
        var s = E.initialState(p, emptyMap(), emptyMap())
        s = step(p, s)
        assertEquals(5, s.durationAdd["plank"])
        assertEquals(35, E.plan(p, s, 1).single().exercises.single().sets.first().targetDurationSec)
        s = step(p, s)
        assertEquals(10, s.durationAdd["plank"])
        // 한 세트라도 목표 초 미달이면 실패. 2번 이어지면 누적 증가분 20% 감량(10 -> 8)
        val miss: (PlannedExercise, PlannedSet) -> Int? = { _, set -> if (set.plannedSetKey.endsWith(".2")) 10 else set.targetDurationSec }
        s = step(p, s, miss)
        assertEquals(1, s.failStreak["plank"])
        assertEquals(10, s.durationAdd["plank"])
        s = step(p, s, miss)
        assertEquals(8, s.durationAdd["plank"])
        assertEquals(0, s.failStreak["plank"])
    }

    @Test
    fun double_timed_uses_max_seconds_as_range_top() {
        val sets = """{"count":2,"durationSec":20,"durationMaxSec":40,"load":{"type":"NONE"}}"""
        val p = program(""""hold":{"exercise":{"id":"$plankId"}}""", """"hold":{"type":"DOUBLE","incrementKg":0,"incrementSec":10}""", mapOf("hold" to sets))
        var s = E.initialState(p, emptyMap(), emptyMap())
        val set = E.plan(p, s, 1).single().exercises.single().sets.first()
        assertEquals(20, set.targetDurationSec)
        assertEquals(40, set.targetDurationMaxSec)
        // 목표(20)는 채웠지만 상한(40) 미달 -> 유지
        s = step(p, s)
        assertNull(s.durationAdd["hold"])
        // 모든 세트가 상한 이상 -> +10초(범위 양 끝)
        s = step(p, s) { _, set -> set.targetDurationMaxSec }
        assertEquals(10, s.durationAdd["hold"])
        val next = E.plan(p, s, 1).single().exercises.single().sets.first()
        assertEquals(30, next.targetDurationSec)
        assertEquals(50, next.targetDurationMaxSec)
        // 하한 미달 -> 실패로 센다
        s = step(p, s) { _, _ -> 5 }
        assertEquals(1, s.failStreak["hold"])
    }

    // ------------------------------------------------------------ 사다리

    private fun ladderProgram(upper: Int = 10, reset: Int = 6, after: Int = 2) = program(
        """"push":{"ladder":["$pushA","$pushB","$pushC"]}""",
        """"push":{"type":"LADDER","upperReps":$upper,"afterConsecutive":$after,"resetReps":$reset}""",
        mapOf("push" to """{"count":2,"reps":8,"load":{"type":"BODYWEIGHT"}}"""),
    )

    @Test
    fun ladder_plans_current_step_exercise_and_position() {
        val p = ladderProgram()
        val s = E.initialState(p, emptyMap(), emptyMap())
        val ex = E.plan(p, s, 1).single().exercises.single()
        assertEquals(pushA, ex.exerciseId)
        assertEquals(LadderInfo(0, 3), ex.ladder)
        assertEquals(8, ex.sets.first().targetReps)
        // 상태 직렬화: 기본값(0단계·빈 맵)은 생략
        val json = AppJson.encodeToString(ProgramState.serializer(), s)
        assertTrue("ladder" !in json && "durationAdd" !in json, json)
    }

    @Test
    fun ladder_target_grows_within_step_then_steps_up_after_consecutive_and_resets() {
        val p = ladderProgram(upper = 10, reset = 6, after = 2)
        var s = E.initialState(p, emptyMap(), emptyMap())
        val targets = ArrayList<Int>()
        // 8 -> 9 -> 10(상한 도달). 도달 회차부터 상한 이상이라 성공 연속이 센다
        repeat(3) { targets += E.plan(p, s, 1).single().exercises.single().sets.first().targetReps; s = step(p, s) }
        assertEquals(listOf(8, 9, 10), targets)
        assertEquals(0, s.ladderIndex["push"] ?: 0)
        // 두 번째 상한 회차 뒤 다음 단계로, 목표는 resetReps
        assertEquals(10, E.plan(p, s, 1).single().exercises.single().sets.first().targetReps)
        s = step(p, s)
        assertEquals(1, s.ladderIndex["push"])
        val ex = E.plan(p, s, 1).single().exercises.single()
        assertEquals(pushB, ex.exerciseId)
        assertEquals(LadderInfo(1, 3), ex.ladder)
        assertEquals(6, ex.sets.first().targetReps)
    }

    @Test
    fun ladder_streak_breaks_when_a_set_is_below_upper_and_last_step_stays() {
        val p = ladderProgram(upper = 8, reset = 5, after = 2)
        var s = E.initialState(p, emptyMap(), emptyMap())
        // 상한 8 이상(첫 회차 목표 8): 성공 1, 한 세트 미달이면 연속이 끊긴다
        s = step(p, s)
        assertEquals(1, s.successStreak["push"])
        s = step(p, s) { _, set -> if (set.plannedSetKey.endsWith(".1")) 5 else 8 }
        assertEquals(0, s.successStreak["push"])
        assertEquals(0, s.ladderIndex["push"] ?: 0)
        // 두 번 연속 성공 -> 1단계, 다시 두 번 -> 2단계(마지막)
        repeat(2) { s = step(p, s) }
        assertEquals(1, s.ladderIndex["push"])
        repeat(2) { s = step(p, s) { _, _ -> 8 } }
        assertEquals(2, s.ladderIndex["push"])
        // 마지막 단계에서 계속 채워도 그대로
        repeat(4) { s = step(p, s) { _, _ -> 20 } }
        assertEquals(2, s.ladderIndex["push"])
        assertEquals(pushC, E.plan(p, s, 1).single().exercises.single().exerciseId)
    }

    @Test
    fun ladder_with_timed_sets_uses_seconds() {
        val p = program(
            """"hold":{"ladder":["$plankId","$pushB"]}""",
            """"hold":{"type":"LADDER","upperSec":40,"resetSec":20,"afterConsecutive":1,"incrementSec":10}""",
            mapOf("hold" to """{"count":2,"durationSec":30,"load":{"type":"NONE"}}"""),
        )
        var s = E.initialState(p, emptyMap(), emptyMap())
        assertEquals(30, E.plan(p, s, 1).single().exercises.single().sets.first().targetDurationSec)
        s = step(p, s)
        assertEquals(40, E.plan(p, s, 1).single().exercises.single().sets.first().targetDurationSec)
        s = step(p, s)
        assertEquals(1, s.ladderIndex["hold"])
        val set = E.plan(p, s, 1).single().exercises.single().sets.first()
        assertEquals(20, set.targetDurationSec)
        assertEquals(pushB, E.plan(p, s, 1).single().exercises.single().exerciseId)
    }

    @Test
    fun existing_state_json_is_unchanged_without_new_fields() {
        val s = ProgramState(tm = mapOf("squat" to 100.0))
        val json = AppJson.encodeToString(ProgramState.serializer(), s)
        assertTrue("ladder" !in json && "durationAdd" !in json, json)
    }
}
