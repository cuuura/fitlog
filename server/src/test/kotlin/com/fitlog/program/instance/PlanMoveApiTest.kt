package com.fitlog.program.instance

import com.fitlog.core.ProgramPlanDates
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.5/plan-move.md: 프로그램 회차 날짜 옮기기 */
class PlanMoveApiTest {
    private class World(val uid: UUID, val programId: UUID)

    private fun world(): World {
        val uid = createUser()
        val squat = insertExercise(null, "BARBELL")
        val bench = insertExercise(uid, "DUMBBELL")
        return World(uid, insertProgram(uid, testDefinition(squat, bench)))
    }

    private suspend fun HttpClient.moveDate(uid: UUID, id: String, planSeq: Int, date: String): HttpResponse =
        put("/v1/program-instances/$id/plan/$planSeq/date") { auth(uid); jsonBody(); setBody("""{"date":"$date"}""") }

    private suspend fun HttpClient.clearDate(uid: UUID, id: String, planSeq: Int): HttpResponse =
        delete("/v1/program-instances/$id/plan/$planSeq/date") { auth(uid) }

    private suspend fun HttpClient.moveMany(uid: UUID, id: String, body: String): HttpResponse =
        put("/v1/program-instances/$id/plan/dates") { auth(uid); jsonBody(); setBody(body) }

    private suspend fun HttpClient.clearAllDates(uid: UUID, id: String): HttpResponse =
        delete("/v1/program-instances/$id/plan/dates") { auth(uid) }

    private suspend fun HttpResponse.rows() = arrOf().map { it.jsonObject }

    private fun JsonObject.date() = str("scheduledDate")
    private fun JsonObject.moved() = this["moved"]!!.jsonPrimitive.content.toBoolean()

    private val monday = "2026-11-02T03:00:00Z" // 월요일 낮(서울)

    @Test
    fun move_fixed_date_row_sets_date_marks_moved_and_keeps_other_rows() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            val before = c.planOf(w.uid, id, 3).rows()
            assertEquals(listOf("2026-11-02", "2026-11-05", "2026-11-09"), before.map { it.date() })
            assertEquals(listOf(false, false, false), before.map { it.moved() })

            val res = c.moveDate(w.uid, id, 2, "2026-11-07")
            assertEquals(HttpStatusCode.OK, res.status)
            val one = res.objOf()
            assertEquals("2026-11-07", one.date())
            assertTrue(one.moved())
            assertEquals("2026-11-05", one.str("originalDate"))
            assertEquals(2, one["planSeq"]!!.jsonPrimitive.content.toInt())

            val after = c.planOf(w.uid, id, 3).rows()
            // 뒤 회차는 옮기기 전 날짜 기준 그대로(다음 월요일)
            assertEquals(listOf("2026-11-02", "2026-11-07", "2026-11-09"), after.map { it.date() })
            assertEquals(listOf(false, true, false), after.map { it.moved() })
            assertNull(after[0].jsonObject["originalDate"])

            // 같은 회차를 다시 옮기면 덮어쓴다
            assertEquals("2026-11-08", c.moveDate(w.uid, id, 2, "2026-11-08").objOf().date())
            assertEquals(1, transaction { ProgramPlanDates.selectAll().where { ProgramPlanDates.instanceId eq UUID.fromString(id) }.count() }.toInt())

            // 되돌리기
            assertEquals(HttpStatusCode.NoContent, c.clearDate(w.uid, id, 2).status)
            val reset = c.planOf(w.uid, id, 3).rows()
            assertEquals(listOf("2026-11-02", "2026-11-05", "2026-11-09"), reset.map { it.date() })
            assertFalse(reset[1].moved())
            // 없는 것을 되돌려도 204
            assertEquals(HttpStatusCode.NoContent, c.clearDate(w.uid, id, 2).status)
        }
    }

    @Test
    fun move_shift_row_gets_a_date_while_others_stay_undated() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId)
            assertNull(c.planOf(w.uid, id, 3).rows()[1].date())
            val moved = c.moveDate(w.uid, id, 2, "2026-11-20").objOf()
            assertEquals("2026-11-20", moved.date())
            assertTrue(moved.moved())
            assertNull(moved["originalDate"]) // SHIFT 는 원래 날짜가 없다
            val rows = c.planOf(w.uid, id, 3).rows()
            assertNull(rows[0].date())
            assertEquals("2026-11-20", rows[1].date())
            assertNull(rows[2].date())
        }
    }

    @Test
    fun move_validates_date_range_row_state_and_ownership() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val other = createUser()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            // 오늘은 허용, 어제는 400, 오늘+365 허용, +366 400, 형식 오류 400
            assertEquals(HttpStatusCode.OK, c.moveDate(w.uid, id, 1, "2026-11-02").status)
            val past = c.moveDate(w.uid, id, 1, "2026-11-01")
            assertEquals(HttpStatusCode.BadRequest, past.status)
            assertEquals("date", past.objOf()["error"]!!.jsonObject.str("field"))
            assertEquals(HttpStatusCode.OK, c.moveDate(w.uid, id, 1, "2027-11-02").status)
            assertEquals(HttpStatusCode.BadRequest, c.moveDate(w.uid, id, 1, "2027-11-03").status)
            assertEquals(HttpStatusCode.BadRequest, c.moveDate(w.uid, id, 1, "11/05").status)
            assertEquals(HttpStatusCode.BadRequest, c.moveDate(w.uid, id, 1, "2026-02-30").status)
            assertEquals(HttpStatusCode.BadRequest, c.moveDate(w.uid, id, 0, "2026-11-05").status)
            // 계획 밖 회차(84 다음)는 404
            assertEquals(HttpStatusCode.NotFound, c.moveDate(w.uid, id, 500, "2026-11-05").status)
            // 남의 인스턴스 404
            assertEquals(HttpStatusCode.NotFound, c.moveDate(other, id, 1, "2026-11-05").status)
            assertEquals(HttpStatusCode.NotFound, c.clearDate(other, id, 1).status)
            assertEquals(HttpStatusCode.NotFound, c.moveMany(other, id, """{"moves":[{"planSeq":1,"date":"2026-11-05"}]}""").status)
            assertEquals(HttpStatusCode.NotFound, c.clearAllDates(other, id).status)

            // 이미 건너뛴 회차는 409
            assertEquals(HttpStatusCode.OK, c.skipInstance(w.uid, id, 1).status)
            assertEquals(HttpStatusCode.Conflict, c.moveDate(w.uid, id, 1, "2026-11-10").status)
            assertEquals(HttpStatusCode.OK, c.moveDate(w.uid, id, 2, "2026-11-10").status)

            // 끝난 인스턴스는 409
            assertEquals(HttpStatusCode.OK, c.patchInstance(w.uid, id, """{"status":"FINISHED"}""").status)
            assertEquals(HttpStatusCode.Conflict, c.moveDate(w.uid, id, 3, "2026-11-10").status)
        }
    }

    @Test
    fun moved_date_is_used_by_instance_next_and_fixed_date_auto_skip() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            c.moveDate(w.uid, id, 1, "2026-11-09")
            val inst = c.getInstance(w.uid, id).objOf()
            assertEquals("2026-11-09", inst["next"]!!.jsonObject.date())
            assertTrue(inst["next"]!!.jsonObject.moved())
        }
        // 원래 예정일(11-02)이 지났지만 옮긴 날(11-09)이 아직이라 자동 건너뛰기가 일어나지 않는다
        withToday("2026-11-06T03:00:00Z") {
            val inst = c.getInstance(w.uid, id).objOf()
            assertEquals(0, inst.seq())
            assertEquals("2026-11-09", inst["next"]!!.jsonObject.date())
        }
        // 옮긴 날도 지나면 건너뛴 것으로 본다
        withToday("2026-11-10T03:00:00Z") {
            val inst = c.getInstance(w.uid, id).objOf()
            assertEquals(1, inst.seq())
            assertEquals(2, inst.nextSeq())
        }
    }

    @Test
    fun bulk_move_is_all_or_nothing_and_clear_all_resets() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            val ok = c.moveMany(w.uid, id, """{"moves":[{"planSeq":2,"date":"2026-11-06"},{"planSeq":3,"date":"2026-11-10"}]}""")
            assertEquals(HttpStatusCode.OK, ok.status)
            assertEquals(listOf("2026-11-06", "2026-11-10"), ok.rows().map { it.date() })
            assertEquals(listOf(true, true), ok.rows().map { it.moved() })

            // 하나라도 틀리면 아무것도 바뀌지 않는다
            val bad = c.moveMany(w.uid, id, """{"moves":[{"planSeq":1,"date":"2026-11-03"},{"planSeq":2,"date":"2026-10-01"}]}""")
            assertEquals(HttpStatusCode.BadRequest, bad.status)
            assertEquals("2026-11-02", c.planOf(w.uid, id, 1).rows().single().date())
            assertEquals(HttpStatusCode.BadRequest, c.moveMany(w.uid, id, """{"moves":[]}""").status)
            assertEquals(
                HttpStatusCode.BadRequest,
                c.moveMany(w.uid, id, """{"moves":[{"planSeq":2,"date":"2026-11-06"},{"planSeq":2,"date":"2026-11-07"}]}""").status,
            )

            assertEquals(HttpStatusCode.NoContent, c.clearAllDates(w.uid, id).status)
            assertEquals(listOf("2026-11-02", "2026-11-05", "2026-11-09"), c.planOf(w.uid, id, 3).rows().map { it.date() })
            assertEquals(0, transaction { ProgramPlanDates.selectAll().where { ProgramPlanDates.instanceId eq UUID.fromString(id) }.count() }.toInt())
        }
    }

    @Test
    fun moves_are_removed_with_the_instance() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId)
            c.moveDate(w.uid, id, 2, "2026-11-20")
            assertEquals(HttpStatusCode.NoContent, c.deleteInstance(w.uid, id).status)
            assertEquals(0, transaction { ProgramPlanDates.selectAll().where { ProgramPlanDates.instanceId eq UUID.fromString(id) }.count() }.toInt())
        }
    }

    @Test
    fun plan_of_84_rows_applies_overrides() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            c.moveDate(w.uid, id, 40, "2026-12-30")
            val rows = c.planOf(w.uid, id, 84).rows()
            assertEquals(84, rows.size)
            assertEquals("2026-12-30", rows[39].date())
        }
    }
}
