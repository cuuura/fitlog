package com.fitlog.program.schema

import com.fitlog.core.ErrorDetail
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Rule
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/slots-timed.md 5절: 슬롯·시간 세트·총 반복·사다리 검증 */
class SlotsTimedValidatorTest {
    private val rowId = "019b76da-4000-7000-8000-000000000015"
    private val a = "019b76da-4000-7000-8000-00000000004e"
    private val b = "019b76da-4000-7000-8000-00000000003f"
    private val c = "019b76da-4000-7000-8000-00000000004f"
    private val names = mapOf("무릎푸시업" to a, "푸시업" to b)

    private val resolver: ExerciseResolver = { ref: ExerciseRef ->
        val id = ref.id
        val name = ref.name
        when {
            id != null && id in setOf(rowId, a, b, c) -> ResolveResult.Found(id)
            id != null -> ResolveResult.Failed("exercise '$id' does not exist")
            name != null && names[ProgramValidator.normalizeName(name)] != null -> ResolveResult.Found(names[ProgramValidator.normalizeName(name)]!!)
            else -> ResolveResult.Failed("no exercise named '$name'")
        }
    }

    private fun errors(json: String): List<ErrorDetail> {
        val r = ProgramValidator.validate(Json.parseToJsonElement(json), resolver)
        assertIs<ValidationResult.Invalid>(r, "expected invalid but was $r")
        return r.errors
    }

    private fun valid(json: String) = (ProgramValidator.validate(Json.parseToJsonElement(json), resolver) as? ValidationResult.Valid
        ?: error("expected valid: " + ProgramValidator.validate(Json.parseToJsonElement(json), resolver))).definition

    private fun prog(lifts: String, progression: String, sets: String, lift: String = lifts.substringAfter('"').substringBefore('"')) =
        """{"schemaVersion":1,"name":"P","lifts":{$lifts},"progression":{$progression},
           "days":[{"key":"A","name":"A","exercises":[{"lift":"$lift","sets":[$sets]}]}]}"""

    private val slot = """"pull1":{"slot":{"label":"당기기","muscles":["BACK","LATS"],"type":["DUMBBELL","MACHINE"]}}"""
    private val working = """{"count":3,"reps":8,"repsMax":12,"load":{"type":"WORKING"}}"""

    // ------------------------------------------------------------ 슬롯

    @Test
    fun slot_lift_is_valid_without_an_exercise_and_keeps_the_slot() {
        val d = valid(prog(slot, """"pull1":{"type":"DOUBLE","incrementKg":2.5}""", working))
        val lift = d.lifts["pull1"]!!
        assertEquals(ExerciseRef(), lift.exercise)
        assertEquals("당기기", lift.slot!!.label)
        assertEquals(listOf("DUMBBELL", "MACHINE"), lift.slot!!.type)
    }

    @Test
    fun slot_and_chosen_exercise_together_are_valid_for_instance_copies() {
        val lifts = """"pull1":{"exercise":{"id":"$rowId"},"slot":{"label":"당기기","muscles":["LATS"]}}"""
        val d = valid(prog(lifts, """"pull1":{"type":"NONE"}""", working))
        assertEquals(rowId, d.lifts["pull1"]!!.exercise.id)
        assertNotNull(d.lifts["pull1"]!!.slot)
    }

    @Test
    fun slot_validation_errors() {
        // 알 수 없는 근육·type
        val bad = errors(prog(""""pull1":{"slot":{"label":"x","muscles":["ARM"],"type":["CABLE"]}}""", "", working)).map { it.path }
        assertTrue("/lifts/pull1/slot/muscles/0" in bad && "/lifts/pull1/slot/type/0" in bad, bad.toString())
        // muscles 필수, 빈 배열 불가
        assertTrue(errors(prog(""""pull1":{"slot":{"label":"x"}}""", "", working)).any { it.path == "/lifts/pull1/slot" })
        assertTrue(errors(prog(""""pull1":{"slot":{"label":"x","muscles":[]}}""", "", working)).any { it.path == "/lifts/pull1/slot/muscles" })
        // 아무 것도 없으면 exercise 필수 에러
        assertTrue(errors(prog(""""pull1":{}""", "", working)).any { it.path == "/lifts/pull1" })
        // slot + ladder
        val both = """"pull1":{"slot":{"label":"x","muscles":["LATS"]},"ladder":["$a","$b"]}"""
        assertTrue(errors(prog(both, "", working)).any { it.path == "/lifts/pull1" })
    }

    @Test
    fun slot_lift_rules_loads_and_start_options_are_restricted() {
        // 규칙은 DOUBLE·NONE·CUSTOM(WORKING) 만
        assertTrue(errors(prog(slot, """"pull1":{"type":"LINEAR","incrementKg":2.5}""", working)).any { it.path == "/progression/pull1" })
        assertTrue(errors(prog(slot, """"pull1":{"type":"CUSTOM","target":"TM","success":{"amount":2.5}}""", working)).any { it.path == "/progression/pull1" })
        valid(prog(slot, """"pull1":{"type":"CUSTOM","target":"WORKING","success":{"when":"RANGE_TOP","amount":2.5}}""", working))
        // PERCENT_TM·RPE 하중 불가
        val pct = errors(prog(slot, "", """{"count":3,"reps":5,"load":{"type":"PERCENT_TM","value":0.7}}"""))
        assertTrue(pct.any { it.path == "/days/0/exercises/0/sets/0/load" })
        val rpe = errors(prog(slot, "", """{"count":3,"reps":5,"load":{"type":"RPE","rpe":8}}"""))
        assertTrue(rpe.any { it.path == "/days/0/exercises/0/sets/0/load" })
        // tmFrom·derive·fromFirstSession 불가
        val ffs = errors(prog(""""pull1":{"slot":{"label":"x","muscles":["LATS"]},"fromFirstSession":true}""", "", working))
        assertTrue(ffs.any { it.path == "/lifts/pull1/fromFirstSession" })
    }

    // ------------------------------------------------------------ 총 반복

    @Test
    fun total_reps_is_valid_without_reps_and_validates_range() {
        val d = valid(prog(slot, "", """{"totalReps":{"min":50,"max":100},"load":{"type":"BODYWEIGHT"}}"""))
        assertEquals(50, d.days[0].exercises[0].sets[0].totalReps!!.min)
        assertEquals(100, d.days[0].exercises[0].sets[0].totalReps!!.max)
        val badRange = errors(prog(slot, "", """{"totalReps":{"min":50,"max":40},"load":{"type":"BODYWEIGHT"}}"""))
        assertTrue(badRange.any { it.path.endsWith("/totalReps/max") })
        val withWarm = errors(prog(slot, "", """{"totalReps":{"min":50},"warmup":true,"load":{"type":"BODYWEIGHT"}}"""))
        assertTrue(withWarm.any { it.path.endsWith("/totalReps") })
        assertTrue(errors(prog(slot, "", """{"totalReps":{"min":0},"load":{"type":"BODYWEIGHT"}}""")).any { it.path.endsWith("/totalReps/min") })
    }

    // ------------------------------------------------------------ 시간 세트

    private val plank = """"plank":{"exercise":{"id":"$rowId"}}"""

    @Test
    fun timed_set_needs_no_reps_and_checks_range() {
        val d = valid(prog(plank, """"plank":{"type":"LINEAR","incrementKg":0,"incrementSec":10}""", """{"count":3,"durationSec":30,"load":{"type":"NONE"}}"""))
        val set = d.days[0].exercises[0].sets[0]
        assertEquals(30, set.durationSec)
        assertEquals(0, set.reps)
        assertEquals(10, (d.progression["plank"] as Rule.Linear).incrementSec)
        // reps 도 durationSec 도 없으면 에러
        assertTrue(errors(prog(plank, "", """{"count":3,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/sets/0") && it.message.contains("reps") })
        // 범위
        for (bad in listOf("0", "3601")) {
            assertTrue(errors(prog(plank, "", """{"durationSec":$bad,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/durationSec") }, bad)
        }
        assertTrue(errors(prog(plank, "", """{"durationSec":30,"durationMaxSec":20,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/durationMaxSec") })
        assertTrue(errors(prog(plank, "", """{"durationMaxSec":20,"reps":1,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/durationMaxSec") })
        // amrap·repsMax·RPE 하중과 같이 못 씀
        assertTrue(errors(prog(plank, "", """{"durationSec":30,"amrap":true,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/durationSec") })
        assertTrue(errors(prog(plank, "", """{"durationSec":30,"repsMax":5,"reps":1,"load":{"type":"NONE"}}""")).any { it.path.endsWith("/durationSec") })
        assertTrue(errors(prog(plank, "", """{"durationSec":30,"load":{"type":"RPE","rpe":8}}""")).any { it.path.endsWith("/load") })
    }

    @Test
    fun timed_lift_rule_restrictions() {
        val timed = """{"count":3,"durationSec":30,"load":{"type":"NONE"}}"""
        valid(prog(plank, """"plank":{"type":"DOUBLE","incrementKg":0}""", """{"count":3,"durationSec":20,"durationMaxSec":40,"load":{"type":"NONE"}}"""))
        assertTrue(errors(prog(plank, """"plank":{"type":"CYCLE","incrementKg":2.5}""", timed)).any { it.path == "/progression/plank" })
        assertTrue(errors(prog(plank, """"plank":{"type":"LINEAR","incrementKg":0}""", "$timed,{\"count\":3,\"reps\":8,\"load\":{\"type\":\"NONE\"}}")).any { it.path == "/progression/plank" })
    }

    // ------------------------------------------------------------ 사다리

    private val ladder = """"push":{"ladder":["$a","$b","$c"]}"""
    private val reps = """{"count":3,"reps":8,"load":{"type":"BODYWEIGHT"}}"""
    private val ladderRule = """"push":{"type":"LADDER","upperReps":15,"afterConsecutive":2,"resetReps":8}"""

    @Test
    fun ladder_lift_is_valid_and_exercise_defaults_to_the_first_step() {
        val d = valid(prog(ladder, ladderRule, reps))
        assertEquals(listOf(a, b, c), d.lifts["push"]!!.ladder)
        assertEquals(a, d.lifts["push"]!!.exercise.id)
        val r = d.progression["push"] as Rule.Ladder
        assertEquals(15, r.upperReps)
        assertEquals(2, r.afterConsecutive)
        assertEquals(8, r.resetReps)
        assertNull(r.upperSec)
    }

    @Test
    fun ladder_accepts_names_and_rejects_bad_lengths_and_missing_rule() {
        val named = valid(prog(""""push":{"ladder":["무릎 푸시업","푸시업"]}""", ladderRule, reps))
        assertEquals(listOf(a, b), named.lifts["push"]!!.ladder)
        assertTrue(errors(prog(""""push":{"ladder":["$a"]}""", ladderRule, reps)).any { it.path == "/lifts/push/ladder" })
        val nine = (1..9).joinToString(",") { "\"$a$it\"" }
        assertTrue(errors(prog(""""push":{"ladder":[$nine]}""", ladderRule, reps)).any { it.path == "/lifts/push/ladder" })
        assertTrue(errors(prog(""""push":{"ladder":["$a","$a"]}""", ladderRule, reps)).any { it.path == "/lifts/push/ladder" })
        assertTrue(errors(prog(""""push":{"ladder":["없는종목","$a"]}""", ladderRule, reps)).any { it.path == "/lifts/push/ladder/0" })
        // 사다리 lift 에 LADDER 규칙이 없으면 400, LADDER 규칙은 사다리 lift 에만
        assertTrue(errors(prog(ladder, "", reps)).any { it.path == "/progression" })
        assertTrue(errors(prog(""""push":{"exercise":{"id":"$a"}}""", ladderRule, reps)).any { it.path == "/progression/push" })
        assertTrue(errors(prog(ladder, """"push":{"type":"LINEAR","incrementKg":2.5}""", reps)).any { it.path == "/progression/push" })
    }

    @Test
    fun ladder_rule_parameters_follow_the_set_kind() {
        // 시간 세트는 upperSec·resetSec 필요
        val timed = """{"count":2,"durationSec":30,"load":{"type":"NONE"}}"""
        assertTrue(errors(prog(ladder, ladderRule, timed)).any { it.path == "/progression/push" })
        valid(prog(ladder, """"push":{"type":"LADDER","upperSec":60,"resetSec":30}""", timed))
        // 횟수 세트에 upperSec 만 있으면 에러
        assertTrue(errors(prog(ladder, """"push":{"type":"LADDER","upperSec":60,"resetSec":30}""", reps)).any { it.path == "/progression/push" })
        // reset 이 upper 보다 크면 에러
        assertTrue(errors(prog(ladder, """"push":{"type":"LADDER","upperReps":10,"resetReps":12}""", reps)).any { it.path == "/progression/push/resetReps" })
    }
}
