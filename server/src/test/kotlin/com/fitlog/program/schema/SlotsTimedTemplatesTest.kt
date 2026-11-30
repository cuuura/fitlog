package com.fitlog.program.schema

import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.Rule
import com.fitlog.program.catalog.ProgramTemplates
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** contracts/v1.2/slots-timed.md 3·4절 템플릿: 맨몸 사다리, 슈퍼세트·드롭 세트를 실제로 쓰는 보디빌딩 2종 */
class SlotsTimedTemplatesTest {
    private val seedIds: Set<String> by lazy {
        val text = javaClass.getResourceAsStream("/db/SEED_EXERCISES.md")!!.readBytes().toString(Charsets.UTF_8)
        Regex("`(019b76da-4000-7000-8000-[0-9a-f]{12})`").findAll(text).map { it.groupValues[1] }.toSet()
    }
    private val resolver: ExerciseResolver = { ref ->
        val id = ref.id
        if (id != null && id in seedIds) ResolveResult.Found(id) else ResolveResult.Failed("unknown exercise $id")
    }

    private fun def(key: String) = (ProgramValidator.validate(ProgramTemplates.readJson(key), resolver) as ValidationResult.Valid).definition

    @Test
    fun bodyweight_ladder_template_uses_ladders_timed_sets_a_slot_and_total_reps_without_start_values() {
        val d = def("bodyweight-ladder-3day")
        assertEquals("BODYWEIGHT", d.category)
        assertEquals(listOf("push", "row", "squat"), d.lifts.filterValues { it.ladder != null }.keys.toList())
        assertTrue(d.lifts.values.filter { it.ladder != null }.all { it.ladder!!.size == 3 && it.ladder!!.all { id -> id in seedIds } })
        assertTrue(d.progression.filterValues { it is Rule.Ladder }.keys.containsAll(listOf("push", "row", "squat")))
        val sets = d.days.single().exercises.flatMap { it.sets }
        assertTrue(sets.any { it.durationSec != null })
        assertTrue(sets.any { it.totalReps != null })
        assertEquals("코어", d.lifts["core"]!!.slot!!.label)
        assertTrue(d.days.single().exercises.any { it.superset != null })
        // 시작 값이 필요 없다(맨몸·시간·총 반복·슬롯)
        assertTrue(ProgramEngine.requiredInputs(d).isEmpty())
    }

    @Test
    fun two_bodybuilding_templates_really_use_superset_and_drop_sets() {
        val arnold = def("chest-back-superset-3split")
        assertEquals("BODYBUILDING", arnold.category)
        val paired = arnold.days.flatMap { it.exercises }.filter { it.superset != null }.groupBy { it.superset }
        assertTrue(paired.isNotEmpty() && paired.values.all { it.size == 2 }, "supersets must pair exactly two exercises")
        val bro = def("bro-split-5day-drop")
        assertEquals("BODYBUILDING", bro.category)
        val drops = bro.days.flatMap { it.exercises }.flatMap { it.sets }.filter { it.drop }
        assertTrue(drops.size >= 4)
        // 드롭 세트는 작업 세트보다 가벼운 하중
        assertTrue(drops.all { (it.load as com.fitlog.engine.Load.Working).value < 1.0 })
    }
}
