package com.fitlog.program.schema

import com.fitlog.core.ErrorDetail
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Load
import com.fitlog.engine.OnEndType
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** contracts/v1.2/phases-rpe.md 6절 검증 항목 */
class PhasesRpeValidatorTest {
    private val squatId = "019b76da-4000-7000-8000-000000000001"
    private val resolver: ExerciseResolver = { ref: ExerciseRef ->
        val id = ref.id
        if (id == squatId) ResolveResult.Found(id) else ResolveResult.Failed("unknown $id")
    }

    private fun result(s: String) = ProgramValidator.validate(Json.parseToJsonElement(s), resolver)
    private fun errors(s: String): List<ErrorDetail> = assertIs<ValidationResult.Invalid>(result(s), "expected invalid").errors
    private fun valid(s: String) = assertIs<ValidationResult.Valid>(result(s), "expected valid").definition

    private val sets = """[{"count":3,"reps":5,"load":{"type":"PERCENT_TM","value":0.8}}]"""
    private fun days(vararg keys: String) =
        keys.joinToString(",", "[", "]") { """{"key":"$it","name":"$it","exercises":[{"lift":"squat","sets":$sets}]}""" }

    private fun program(extra: String, days: String = days("A", "B")) =
        """{"schemaVersion":1,"name":"P","lifts":{"squat":{"exercise":{"id":"$squatId"}}},$extra"days":$days}"""

    private val phases = """"phases":[{"key":"hyp","name":"근비대","weeks":2,"days":["A","B"]},{"key":"str","name":"근력","weeks":1,"days":["B"]}]"""

    @Test
    fun valid_phases_definition_is_parsed() {
        val d = valid(program("$phases,"))
        assertEquals(2, d.phases!!.size)
        assertEquals(listOf("A", "B"), d.phases!![0].days)
        assertEquals(null, d.onEnd)
    }

    @Test
    fun phases_with_cycle_weeks_is_rejected() {
        assertTrue(errors(program("$phases,\"cycleWeeks\":4,")).any { it.path == "/cycleWeeks" })
    }

    @Test
    fun phases_with_duration_weeks_is_rejected() {
        assertTrue(errors(program("$phases,\"durationWeeks\":12,")).any { it.path == "/durationWeeks" })
    }

    @Test
    fun phase_with_unknown_day_key_is_rejected() {
        val p = """"phases":[{"key":"hyp","name":"n","weeks":2,"days":["A","Z"]}]"""
        assertTrue(errors(program("$p,")).any { it.path == "/phases/0/days/1" })
    }

    @Test
    fun phase_shape_errors_are_reported() {
        assertTrue(errors(program(""""phases":[{"key":"a","name":"n","weeks":0,"days":["A"]}],""")).any { it.path == "/phases/0/weeks" })
        assertTrue(errors(program(""""phases":[{"key":"a","name":"n","weeks":1,"days":["A","A"]}],""")).any { it.path == "/phases/0/days" })
        assertTrue(errors(program(""""phases":[{"key":"a","name":"n","weeks":1,"days":["A"]},{"key":"a","name":"m","weeks":1,"days":["B"]}],""")).any { it.path == "/phases/1/key" })
        assertTrue(errors(program(""""phases":[],""")).any { it.path == "/phases" })
    }

    @Test
    fun duration_weeks_range_and_on_end_forms() {
        assertEquals(12, valid(program(""""durationWeeks":12,""")).durationWeeks)
        assertTrue(errors(program(""""durationWeeks":0,""")).any { it.path == "/durationWeeks" })
        assertTrue(errors(program(""""durationWeeks":105,""")).any { it.path == "/durationWeeks" })
        val finish = valid(program(""""durationWeeks":4,"onEnd":{"type":"FINISH"},"""))
        assertEquals(OnEndType.FINISH, finish.onEnd!!.type)
        val next = valid(program(""""durationWeeks":4,"onEnd":{"type":"NEXT_PROGRAM","programId":"019b76da-5000-7000-8000-000000000001","carryTm":false},"""))
        assertEquals(false, next.onEnd!!.carryTm)
        assertEquals("019b76da-5000-7000-8000-000000000001", next.onEnd!!.programId)
    }

    @Test
    fun on_end_errors() {
        assertTrue(errors(program(""""onEnd":{"type":"FINISH"},""")).any { it.path == "/onEnd" }) // 끝이 없는 정의
        assertTrue(errors(program(""""durationWeeks":4,"onEnd":{"type":"NEXT_PROGRAM"},""")).any { it.path == "/onEnd" })
        assertTrue(errors(program(""""durationWeeks":4,"onEnd":{"type":"REPEAT","programId":"019b76da-5000-7000-8000-000000000001"},""")).any { it.path == "/onEnd/programId" })
        assertTrue(errors(program(""""durationWeeks":4,"onEnd":{"type":"NEXT_PROGRAM","programId":"nope"},""")).any { it.path == "/onEnd/programId" })
        assertTrue(errors(program(""""durationWeeks":4,"onEnd":{"type":"STOP"},""")).any { it.path == "/onEnd/type" })
    }

    @Test
    fun custom_cycle_end_is_allowed_with_phases() {
        val custom = """{"type":"CUSTOM","target":"TM","applyAt":"CYCLE_END","success":{"when":"ALL_SETS","method":"ADD_KG","amount":2.5}}"""
        val p = """{"schemaVersion":1,"name":"P","lifts":{"squat":{"exercise":{"id":"$squatId"}}},"progression":{"squat":$custom},
            "days":${days("A")},$phases2}""".replace("\n", " ")
        valid(p)
    }

    private val phases2 = """"phases":[{"key":"p","name":"n","weeks":2,"days":["A"]}]"""

    // ---- RPE

    private fun rpeProgram(load: String, progression: String = "", extra: String = "") =
        """{"schemaVersion":1,"name":"P","lifts":{"squat":{"exercise":{"id":"$squatId"}}}$progression,
          "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":$load}$extra]}]}]}"""

    @Test
    fun rpe_load_accepts_rpe_or_rir() {
        val d = valid(rpeProgram("""{"type":"RPE","rpe":8,"of":"squat"}"""))
        assertEquals(Load.Rpe(8.0, null, "squat"), d.days[0].exercises[0].sets[0].load)
        val r = valid(rpeProgram("""{"type":"RPE","rir":3}"""))
        assertEquals(7.0, (r.days[0].exercises[0].sets[0].load as Load.Rpe).targetRpe())
        valid(rpeProgram("""{"type":"RPE","rpe":7.5}"""))
    }

    @Test
    fun rpe_load_range_and_exclusivity_errors() {
        assertTrue(errors(rpeProgram("""{"type":"RPE","rpe":5.5}""")).any { it.path == "/days/0/exercises/0/sets/0/load/rpe" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rpe":10.5}""")).any { it.path == "/days/0/exercises/0/sets/0/load/rpe" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rpe":8.25}""")).any { it.path == "/days/0/exercises/0/sets/0/load/rpe" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rir":5}""")).any { it.path == "/days/0/exercises/0/sets/0/load/rir" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rir":-1}""")).any { it.path == "/days/0/exercises/0/sets/0/load/rir" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rpe":8,"rir":2}""")).any { it.path == "/days/0/exercises/0/sets/0/load" })
        assertTrue(errors(rpeProgram("""{"type":"RPE"}""")).any { it.path == "/days/0/exercises/0/sets/0/load" })
        assertTrue(errors(rpeProgram("""{"type":"RPE","rpe":8,"of":"nope"}""")).any { it.path == "/days/0/exercises/0/sets/0/load/of" })
    }

    @Test
    fun rpe_only_lift_cannot_have_a_progression_rule() {
        val e = errors(rpeProgram("""{"type":"RPE","rpe":8}""", ""","progression":{"squat":{"type":"LINEAR","incrementKg":2.5}}"""))
        assertTrue(e.any { it.path == "/progression/squat" })
        // NONE 은 괜찮다
        valid(rpeProgram("""{"type":"RPE","rpe":8}""", ""","progression":{"squat":{"type":"NONE"}}"""))
    }

    @Test
    fun lift_mixing_rpe_and_other_loads_may_have_a_rule() {
        valid(rpeProgram("""{"type":"RPE","rpe":8}""", ""","progression":{"squat":{"type":"LINEAR","incrementKg":2.5}}""", """,{"count":3,"reps":5,"load":{"type":"WORKING"}}"""))
    }

    @Test
    fun rpe_load_with_zero_reps_is_rejected() {
        val p = """{"schemaVersion":1,"name":"P","lifts":{"squat":{"exercise":{"id":"$squatId"}}},
          "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"reps":0,"load":{"type":"RPE","rpe":8}}]}]}]}"""
        assertTrue(errors(p).any { it.path == "/days/0/exercises/0/sets/0/reps" })
    }
}
