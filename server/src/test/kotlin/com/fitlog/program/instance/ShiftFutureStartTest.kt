package com.fitlog.program.instance

import com.fitlog.engine.ProgramState
import com.fitlog.engine.SkipPolicy
import com.fitlog.engine.EngineSettings
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.jsonClient
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.time.LocalDate
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** SHIFT 인스턴스를 미래 startDate 로 시작하면 첫 회차만 그날로 잡힌다 (contracts/v1.5/plan-move.md 2절) */
class ShiftFutureStartTest {
    private val engine = FakeCalculator()
    private val def = testDefinition(UUID.randomUUID(), UUID.randomUUID())
    private val today = LocalDate.parse("2026-12-01")
    private val future = LocalDate.parse("2026-12-07")

    private fun rows(
        start: LocalDate, today: LocalDate? = this.today, seq: Int = 0,
        policy: SkipPolicy = SkipPolicy.SHIFT, overrides: Map<Int, LocalDate> = emptyMap(),
    ) = planRows(
        engine, def, policy, start, ProgramState(working = mapOf("squat" to 100.0), tm = mapOf("bench" to 80.0), seq = seq),
        3, null, EngineSettings(), overrides = overrides, today = today,
    )

    @Test
    fun shift_future_start_gives_only_first_row_the_start_date() {
        assertEquals(listOf(future, null, null), rows(future).map { it.scheduled })
    }

    @Test
    fun shift_future_start_moves_first_row_to_first_day_weekday() {
        // 첫 날이 월요일인 정의를 토요일(12-05, 오늘 12-01)에 시작하면 첫 회차는 12-07(월) (instance-weekdays.md 10절)
        assertEquals(listOf(LocalDate.parse("2026-12-07"), null, null), rows(LocalDate.parse("2026-12-05")).map { it.scheduled })
    }

    @Test
    fun shift_future_start_without_weekday_keeps_start_date() {
        val noWd = def.copy(days = def.days.map { it.copy(weekday = null) })
        val sat = LocalDate.parse("2026-12-05")
        val r = planRows(
            engine, noWd, SkipPolicy.SHIFT, sat, ProgramState(working = mapOf("squat" to 100.0), tm = mapOf("bench" to 80.0)),
            3, null, EngineSettings(), today = today,
        )
        assertEquals(listOf(sat, null, null), r.map { it.scheduled })
    }

    @Test
    fun shift_start_today_or_past_or_unknown_today_stays_null() {
        assertEquals(listOf(null, null, null), rows(today).map { it.scheduled })
        assertEquals(listOf(null, null, null), rows(today.minusDays(3)).map { it.scheduled })
        assertEquals(listOf(null, null, null), rows(future, today = null).map { it.scheduled })
    }

    @Test
    fun shift_after_one_workout_is_null_even_if_start_is_future() {
        assertEquals(listOf(null, null, null), rows(future, seq = 1).map { it.scheduled })
    }

    @Test
    fun plan_date_override_wins_over_future_start() {
        val moved = LocalDate.parse("2026-12-09")
        val r = rows(future, overrides = mapOf(1 to moved))
        assertEquals(moved, r[0].scheduled)
        assertEquals(true, r[0].moved)
        assertNull(r[1].scheduled)
    }

    @Test
    fun fixed_date_is_unchanged_by_today() {
        val r = rows(future, policy = SkipPolicy.FIXED_DATE)
        assertEquals(listOf("2026-12-07", "2026-12-10", "2026-12-14"), r.map { it.scheduled.toString() })
    }

    @Test
    fun api_shift_future_start_reports_start_date_as_next_scheduled_date_until_it_arrives() = fakeTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val pid = insertProgram(uid, testDefinition(insertExercise(null, "BARBELL"), insertExercise(uid, "DUMBBELL")))
        val id = newId()
        withToday("2026-12-01T00:00:00Z") {
            val started = c.startInstance(uid, id, pid, startDate = "2026-12-07", tz = "UTC")
            assertEquals(HttpStatusCode.Created, started.status)
            assertEquals("2026-12-07", started.objOf()["next"]!!.jsonObject.str("scheduledDate"))
            val plan = c.planOf(uid, id, 3).arrOf().map { it.jsonObject.str("scheduledDate") }
            assertEquals(listOf("2026-12-07", null, null), plan)
        }
        withToday("2026-12-07T01:00:00Z") {
            assertNull(c.getInstance(uid, id).objOf()["next"]!!.jsonObject.str("scheduledDate"))
        }
    }
}
