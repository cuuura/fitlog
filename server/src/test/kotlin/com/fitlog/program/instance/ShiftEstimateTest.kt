package com.fitlog.program.instance

import com.fitlog.engine.Day
import com.fitlog.engine.DayExercise
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Lift
import com.fitlog.engine.Load
import com.fitlog.engine.Phase
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.SetSpec
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.jsonClient
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.jsonObject
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ShiftEstimateTest {
    private val ex = listOf(DayExercise("lat", sets = listOf(SetSpec(count = 1, reps = 8, load = Load.Working()))))

    private fun def(keys: List<String>, weekdays: List<String?>? = null, phases: List<Phase>? = null) = ProgramDefinition(
        schemaVersion = 1, name = "T",
        lifts = mapOf("lat" to Lift(ExerciseRef(id = "x"))),
        days = keys.mapIndexed { i, k -> Day(k, k, weekdays?.get(i), ex) },
        phases = phases,
    )

    private val eightKeys = listOf("A1", "B1", "A2", "B2", "A1D", "B1D", "A2D", "B2D")
    private val phased = listOf(Phase("build", "Build", 3, eightKeys.take(4)), Phase("recover", "Recover", 1, eightKeys.drop(4)))
    private val monday = LocalDate.parse("2026-12-07")

    private fun d(s: String) = LocalDate.parse(s)

    @Test
    fun eight_keys_two_phases_without_weekdays_is_four_per_week_not_daily() {
        val definition = def(eightKeys, phases = phased)
        val rows = (0 until 8).map { ShiftRowInput(it, if (it < 4) "build" else "recover") }
        val dates = estimateShiftDates(definition, rows, monday)
        assertEquals(listOf("2026-12-07", "2026-12-08", "2026-12-10", "2026-12-12", "2026-12-14", "2026-12-15", "2026-12-17", "2026-12-19").map(::d), dates)
        val steps = dates.zipWithNext { a, b -> b.toEpochDay() - a.toEpochDay() }
        assertTrue(steps.all { it in 1..2 })
        assertTrue(steps.windowed(2).none { it == listOf(1L, 1L) })
    }

    @Test
    fun last_workout_counts_as_slot_zero_so_no_three_days_in_a_row() {
        // 2026-12-07(월)에 운동, 오늘 12-08(화), 요일 없는 주 4회: 화·목·토·월(월·화·수처럼 연달아 잡지 않음)
        val definition = def(listOf("A", "B", "C", "D"))
        val rows = (1 until 5).map { ShiftRowInput(it % 4, null) }
        assertEquals(listOf("2026-12-08", "2026-12-10", "2026-12-12", "2026-12-14").map(::d), estimateShiftDates(definition, rows, d("2026-12-08"), lastDone = monday))
        // 오래전에 마지막 운동이면 오늘부터
        val late = estimateShiftDates(definition, rows, d("2026-12-20"), lastDone = monday)
        assertEquals(d("2026-12-20"), late.first())
        // 요일이 있으면 그대로 화·목·금·월
        val wd = def(listOf("A", "B", "C", "D"), listOf("MON", "TUE", "THU", "FRI"))
        assertEquals(listOf("2026-12-08", "2026-12-10", "2026-12-11", "2026-12-14").map(::d), estimateShiftDates(wd, rows, d("2026-12-08"), lastDone = monday))
    }

    @Test
    fun weekdays_pick_the_next_matching_day() {
        val definition = def(listOf("A", "B", "C", "D"), listOf("MON", "TUE", "THU", "FRI"))
        val rows = (0 until 6).map { ShiftRowInput(it % 4, null) }
        assertEquals(listOf("2026-12-07", "2026-12-08", "2026-12-10", "2026-12-11", "2026-12-14", "2026-12-15").map(::d), estimateShiftDates(definition, rows, monday))
    }

    @Test
    fun moved_row_keeps_its_date_and_next_row_follows_it() {
        val definition = def(listOf("A", "B", "C", "D"), listOf("MON", "TUE", "THU", "FRI"))
        val rows = listOf(ShiftRowInput(0, null), ShiftRowInput(1, null, d("2026-12-12")), ShiftRowInput(2, null), ShiftRowInput(3, null))
        assertEquals(listOf("2026-12-07", "2026-12-12", "2026-12-17", "2026-12-18").map(::d), estimateShiftDates(definition, rows, monday))
        val plain = def(listOf("A", "B"))
        val r2 = listOf(ShiftRowInput(0, null, d("2026-12-20")), ShiftRowInput(1, null), ShiftRowInput(0, null))
        assertEquals(listOf("2026-12-20", "2026-12-23", "2026-12-27").map(::d), estimateShiftDates(plain, r2, monday))
    }

    @Test
    fun from_is_respected() {
        val from = d("2026-12-09")
        val definition = def(listOf("A", "B"), listOf("MON", "TUE"))
        val dates = estimateShiftDates(definition, listOf(ShiftRowInput(0, null), ShiftRowInput(1, null)), from)
        assertEquals(listOf("2026-12-14", "2026-12-15").map(::d), dates)
        val plain = estimateShiftDates(def(listOf("A", "B", "C")), (0 until 3).map { ShiftRowInput(it, null) }, from)
        assertEquals(from, plain.first())
        assertTrue(plain.all { !it.isBefore(from) })
        val past = estimateShiftDates(def(listOf("A", "B")), listOf(ShiftRowInput(0, null, d("2026-12-01")), ShiftRowInput(1, null)), from)
        assertEquals(d("2026-12-01"), past[0])
        assertEquals(from, past[1])
    }
}

/** SHIFT 계획 응답의 expectedDate(contracts/v1.2/instance-weekdays.md 8절) */
class ShiftExpectedDateApiTest {
    private val monday = "2026-11-02T03:00:00Z"

    @Test
    fun plan_rows_of_shift_instance_carry_expected_dates_and_fixed_date_does_not() = fakeTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val pid = insertProgram(uid, testDefinition(insertExercise(null, "BARBELL"), insertExercise(uid, "DUMBBELL"), withWeekdays = false))
        val shift = newId()
        val fixedProgram = insertProgram(uid, testDefinition(insertExercise(null, "BARBELL"), insertExercise(uid, "DUMBBELL"), withWeekdays = true))
        val fixed = newId()
        withToday(monday) {
            assertEquals(HttpStatusCode.Created, c.startInstance(uid, shift, pid).status)
            val plan = c.planOf(uid, shift, 4).arrOf().map { it.jsonObject }
            // 주 2회(날 키 2개)라 0·3·7·10일째. count 가 달라도 같은 회차는 같은 날짜
            assertEquals(listOf("2026-11-02", "2026-11-05", "2026-11-09", "2026-11-12"), plan.map { it.str("expectedDate") })
            assertEquals(listOf("2026-11-02", "2026-11-05"), c.planOf(uid, shift, 2).arrOf().map { it.jsonObject.str("expectedDate") })
            assertEquals(HttpStatusCode.Created, c.startInstance(uid, fixed, fixedProgram, skipPolicy = "FIXED_DATE").status)
            c.planOf(uid, fixed, 2).arrOf().forEach { assertNull(it.jsonObject["expectedDate"]) }
        }
    }
}
