package com.fitlog.engine

import com.fitlog.engine.EngineTestUtil.E
import com.fitlog.engine.EngineTestUtil.lift
import com.fitlog.engine.EngineTestUtil.spec
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/plate-loadout.md 1절(계산기)·2절(엔진 모든 경로) + 공통 벡터 파일 */
class PlateLoadoutTest {
    private val root = Json.parseToJsonElement(File("../contracts/v1.2/plate-loadout-vectors.json").readText()).jsonObject

    private fun specOf(o: JsonObject) = PlateSpec(
        o["plates"]!!.jsonArray.map { p -> PlateItem(p.jsonObject["kg"]!!.jsonPrimitive.double, p.jsonObject["pairs"]?.jsonPrimitive?.int) },
        PlateBasis.valueOf(o["basis"]!!.jsonPrimitive.content),
        o["emptyKg"]!!.jsonPrimitive.double,
    )

    private fun JsonElement.kgs(): List<Double>? = if (this is JsonNull) null else jsonArray.map { it.jsonPrimitive.double }

    @Test
    fun shared_vectors() {
        val cases = root["cases"]!!.jsonArray
        assertTrue(cases.size >= 15)
        for (c in cases) {
            val o = c.jsonObject
            val name = o["name"]!!.jsonPrimitive.content
            val calc = PlateLoadout.of(specOf(o))
            val t = o["target"]!!.jsonPrimitive.double
            assertEquals(o["floor"]!!.jsonPrimitive.double, calc.floor(t), "floor: $name")
            assertEquals(o["ceil"]!!.jsonPrimitive.double, calc.ceil(t), "ceil: $name")
            assertEquals(o["perSide"]!!.kgs(), calc.combo(calc.floor(t)), "perSide: $name")
        }
        for (c in root["combos"]!!.jsonArray) {
            val o = c.jsonObject
            assertEquals(o["perSide"]!!.kgs(), PlateLoadout.of(specOf(o)).combo(o["weight"]!!.jsonPrimitive.double), o.toString())
        }
    }

    private val std = listOf(PlateItem(2.5), PlateItem(5.0), PlateItem(10.0), PlateItem(20.0))

    @Test
    fun contract_regressions_per_side() {
        val c = PlateLoadout.of(PlateSpec(std, PlateBasis.PER_SIDE))
        assertEquals(75.0, c.floor(77.5)); assertEquals(65.0, c.floor(67.5))
        assertEquals(40.0, c.floor(42.5)); assertEquals(155.0, c.floor(157.5)); assertEquals(80.0, c.floor(80.0))
        assertNull(c.combo(77.5))
        assertEquals(listOf(20.0, 10.0, 5.0, 2.5), c.combo(75.0))
    }

    @Test
    fun values_are_symmetric_ascending_and_grid_exact() {
        val v = PlateLoadout.of(PlateSpec(std, PlateBasis.PER_SIDE)).values()
        assertEquals(0.0, v.first())
        assertEquals(v.sorted(), v)
        assertTrue(v.all { Math.abs(it * 100 - Math.rint(it * 100)) < 1e-9 && (it / 5.0) == Math.rint(it / 5.0) })
        // 한쪽 300kg 까지(양쪽 600)
        assertTrue(v.last() <= 600.0)
        // TOTAL 은 빈 무게가 기본값
        assertEquals(20.0, PlateLoadout.of(PlateSpec(std, PlateBasis.TOTAL, 20.0)).values().first())
    }

    @Test
    fun floor_is_never_above_and_ceil_never_below_for_every_target() {
        val c = PlateLoadout.of(PlateSpec(std, PlateBasis.PER_SIDE))
        var x = 5.0
        while (x <= 250.0) {
            assertTrue(c.floor(x) <= x + 1e-9, "floor $x"); assertTrue(c.ceil(x) >= x - 1e-9, "ceil $x")
            assertNotNull(c.combo(c.floor(x)), "floor $x must be constructible"); assertNotNull(c.combo(c.ceil(x)))
            x += 0.25
        }
    }

    @Test
    fun missing_pairs_means_enough_and_limited_pairs_cap_the_maximum() {
        val limited = PlateLoadout.of(PlateSpec(listOf(PlateItem(20.0, 1), PlateItem(10.0, 1)), PlateBasis.PER_SIDE))
        assertEquals(60.0, limited.values().last()) // (20+10)*2
        assertEquals(60.0, limited.floor(200.0))
        // 최대 장 수 20(20kg 20장 = 한쪽 400kg 은 300kg 한도에서 잘린다)
        assertEquals(600.0, PlateLoadout.of(PlateSpec(listOf(PlateItem(20.0)), PlateBasis.PER_SIDE)).values().last())
    }

    // ---- 엔진 모든 경로(워밍업·메인·백오프·TM%·RPE·증량)가 같은 프로필을 지난다 ----

    private fun profile(basis: PlateBasis, empty: Double = 0.0) = WeightStepProfile(
        unit = "KG", mode = StepMode.LIST, values = PlateLoadout.of(PlateSpec(std, basis, empty)).values().filter { it > 0.0 },
    )

    private fun def(rule: Rule = Rule.Linear(2.5)) = ProgramDefinition(
        schemaVersion = 1, name = "t", roundingKg = 2.5,
        lifts = mapOf("pull" to lift("ex")),
        progression = mapOf("pull" to rule),
        days = listOf(
            Day(
                "A", "A", null,
                listOf(
                    DayExercise(
                        "pull",
                        sets = listOf(
                            spec(5, Load.Working(0.5), warmup = true), spec(5, Load.Working(0.7), warmup = true),
                            spec(5, Load.Working(), count = 3), spec(8, Load.Working(0.85), count = 2),
                        ),
                    ),
                ),
            ),
        ),
    )

    @Test
    fun every_planned_set_is_constructible_across_warmup_main_backoff_and_increase() {
        val p = def(Rule.Linear(2.5, stepUp = 1))
        val calc = PlateLoadout.of(PlateSpec(std, PlateBasis.PER_SIDE))
        val ok = calc.values().toSet()
        val s = EngineSettings(weightSteps = mapOf("ex" to profile(PlateBasis.PER_SIDE)))
        var st = E.initialState(p, emptyMap(), mapOf("pull" to 77.5), s)
        repeat(4) {
            val day = E.plan(p, st, 1, s).single()
            val sets = day.exercises.single().sets
            sets.forEach { assertTrue(it.targetWeightKg in ok, "weight ${it.targetWeightKg} must be constructible") }
            // 메인 77.5 → 75, raw 77.5 를 남긴다(첫 회차)
            if (it == 0) {
                assertEquals(75.0, sets[2].targetWeightKg); assertEquals(77.5, sets[2].rawWeightKg)
                assertEquals(35.0, sets[0].targetWeightKg) // 워밍업 50%: 38.75 → 35
            }
            st = E.apply(p, st, EngineTestUtil.performed(day), s)
            st.working["pull"]!!.let { w -> assertTrue(w in ok, "progressed working $w") }
        }
    }

    @Test
    fun tm_percent_and_rpe_paths_use_the_profile() {
        val s = EngineSettings(weightSteps = mapOf("ex" to profile(PlateBasis.PER_SIDE)))
        val ok = PlateLoadout.of(PlateSpec(std, PlateBasis.PER_SIDE)).values().toSet()
        val tmDef = ProgramDefinition(
            schemaVersion = 1, name = "t", roundingKg = 2.5,
            lifts = mapOf("pull" to lift("ex")),
            progression = mapOf("pull" to Rule.Linear(2.5)),
            days = listOf(Day("A", "A", null, listOf(DayExercise("pull", sets = listOf(spec(5, Load.PercentTm(0.775), count = 2)))))),
        )
        val st = E.initialState(tmDef, mapOf("pull" to 100.0), emptyMap(), s)
        val set = E.plan(tmDef, st, 1, s).single().exercises.single().sets.first()
        assertEquals(75.0, set.targetWeightKg); assertEquals(77.5, set.rawWeightKg)
        assertTrue(set.targetWeightKg in ok)
    }

    @Test
    fun assisted_ceils_to_constructible_value() {
        val p = def()
        val s = EngineSettings(weightSteps = mapOf("ex" to profile(PlateBasis.PER_SIDE)), assistedExerciseIds = setOf("ex"))
        val st = E.initialState(p, emptyMap(), mapOf("pull" to 77.5), s)
        val set = E.plan(p, st, 1, s).single().exercises.single().sets[2]
        assertEquals(80.0, set.targetWeightKg); assertEquals(77.5, set.rawWeightKg)
    }

    @Test
    fun barbell_total_with_bar_does_not_drop_below_bar() {
        val prof = profile(PlateBasis.TOTAL, 20.0)
        assertEquals(75.0, prof.floorValidKg(77.5))
        assertEquals(60.0, prof.floorValidKg(62.5))
        assertEquals(20.0, prof.floorValidKg(5.0))
    }

    @Test
    fun step_source_label_for_plates() {
        val src = StepSource("LOCATION_PLATES", "l", "짐", detail = "2.5·5·10·20")
        assertEquals("원판 기준 · 2.5·5·10·20", src.label())
    }
}
