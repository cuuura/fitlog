package com.fitlog.program.instance

import com.fitlog.core.ProgramSkips
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals

/** contracts/v1.2/instance-weekdays.md 1절: PATCH /program-instances/{id} 의 weekdays */
class InstanceWeekdaysTest {
    private class World(val uid: UUID, val programId: UUID)

    private fun world(withWeekdays: Boolean = true): World {
        val uid = createUser()
        val squat = insertExercise(null, "BARBELL")
        val bench = insertExercise(uid, "DUMBBELL")
        return World(uid, insertProgram(uid, testDefinition(squat, bench, withWeekdays)))
    }

    private suspend fun HttpClient.patchInstance(uid: UUID, id: String, body: String): HttpResponse =
        patch("/v1/program-instances/$id") { auth(uid); jsonBody(); setBody(body) }

    private fun errField(r: JsonObject) = r["error"]!!.jsonObject.str("field")

    private fun autoSkips(id: String) = transaction {
        ProgramSkips.selectAll().where { (ProgramSkips.instanceId eq UUID.fromString(id)) and (ProgramSkips.auto eq true) }.count()
    }

    private fun weekdaysOf(o: JsonObject) = o["definition"]!!.jsonObject["days"]!!.jsonArray.map { it.jsonObject.str("weekday") }

    private val monday = "2026-11-02T03:00:00Z"

    @Test
    fun patch_weekdays_changes_definition_and_next_date() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            val r = c.patchInstance(w.uid, id, """{"weekdays":{"A":"TUE","B":"FRI"}}""")
            assertEquals(HttpStatusCode.OK, r.status)
            val o = r.objOf()
            assertEquals("2026-11-03", o["next"]!!.jsonObject.str("scheduledDate"))
            assertEquals("TUE", o["weekdays"]!!.jsonObject.str("A"))
            val got = c.get("/v1/program-instances/$id") { auth(w.uid) }.objOf()
            assertEquals(listOf<String?>("TUE", "FRI"), weekdaysOf(got))
            // 이미 지난 월요일(11-02)이 새로 자동 건너뜀이 되면 안 된다
            assertEquals(0, autoSkips(id))
            val plan = c.planOf(w.uid, id, 2).arrOf().map { it.jsonObject }
            assertEquals(listOf("2026-11-03", "2026-11-06"), plan.map { it.str("scheduledDate") })
            assertEquals(listOf("TUE", "FRI"), plan.map { it.str("weekday") })
            // 원본 프로그램은 그대로
            val prog = c.get("/v1/programs/${w.programId}") { auth(w.uid) }.objOf()
            assertEquals(listOf<String?>("MON", "THU"), weekdaysOf(prog))
        }
    }

    @Test
    fun patch_weekdays_validation() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId)
            val dup = c.patchInstance(w.uid, id, """{"weekdays":{"A":"THU"}}""")
            assertEquals(HttpStatusCode.BadRequest, dup.status)
            assertEquals("weekdays", errField(dup.objOf()))
            val unknown = c.patchInstance(w.uid, id, """{"weekdays":{"Z":"MON"}}""")
            assertEquals(HttpStatusCode.BadRequest, unknown.status)
            assertEquals("weekdays.Z", errField(unknown.objOf()))
            val bad = c.patchInstance(w.uid, id, """{"weekdays":{"A":"MONDAY"}}""")
            assertEquals("weekdays.A", errField(bad.objOf()))
            // 서로 바꾸기는 가능
            assertEquals(HttpStatusCode.OK, c.patchInstance(w.uid, id, """{"weekdays":{"A":"THU","B":"MON"}}""").status)
        }
    }

    @Test
    fun weekdays_and_fixed_date_in_one_patch_on_weekdayless_program_creates_no_auto_skips() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world(withWeekdays = false)
        val id = newId()
        // 시작일은 한 달 전: 요일을 정하면서 FIXED_DATE 로 바꿔도 과거 날짜가 자동 건너뜀으로 쌓이면 안 된다
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, startDate = "2026-10-01")
            assertEquals(HttpStatusCode.BadRequest, c.patchInstance(w.uid, id, """{"skipPolicy":"FIXED_DATE"}""").status)
            assertEquals(HttpStatusCode.BadRequest, c.patchInstance(w.uid, id, """{"skipPolicy":"FIXED_DATE","weekdays":{"A":"WED"}}""").status)
            val r = c.patchInstance(w.uid, id, """{"skipPolicy":"FIXED_DATE","weekdays":{"A":"WED","B":"SAT"}}""")
            assertEquals(HttpStatusCode.OK, r.status)
            val o = r.objOf()
            assertEquals("FIXED_DATE", o.str("skipPolicy"))
            // 오늘 월요일(11-02): 다음 수요일 11-04
            assertEquals("2026-11-04", o["next"]!!.jsonObject.str("scheduledDate"))
            assertEquals(0, autoSkips(id))
        }
    }

    @Test
    fun changing_weekdays_does_not_auto_skip_a_day_that_is_now_in_the_past() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        // 시작 11-03(화) FIXED_DATE: A 는 월요일이라 다음 11-09. 오늘 11-04(수)
        withToday("2026-11-04T03:00:00Z") {
            c.startInstance(w.uid, id, w.programId, startDate = "2026-11-03", skipPolicy = "FIXED_DATE")
            assertEquals(0, autoSkips(id))
            // A 를 화요일로 바꾸면 11-03 은 이미 지났다: 자동 건너뜀 없이 다음 화요일 11-10
            val r = c.patchInstance(w.uid, id, """{"weekdays":{"A":"TUE"}}""")
            assertEquals(HttpStatusCode.OK, r.status)
            assertEquals("2026-11-10", r.objOf()["next"]!!.jsonObject.str("scheduledDate"))
            assertEquals(0, autoSkips(id))
        }
    }

    @Test
    fun changing_weekdays_clears_moved_dates_of_upcoming_sessions() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE")
            assertEquals(HttpStatusCode.OK, c.put("/v1/program-instances/$id/plan/2/date") { auth(w.uid); jsonBody(); setBody("""{"date":"2026-11-07"}""") }.status)
            assertEquals("true", c.planOf(w.uid, id, 2).arrOf()[1].jsonObject["moved"].toString())
            c.patchInstance(w.uid, id, """{"weekdays":{"B":"FRI"}}""")
            val plan = c.planOf(w.uid, id, 2).arrOf().map { it.jsonObject }
            assertEquals(listOf("false", "false"), plan.map { it["moved"].toString() })
            assertEquals("2026-11-06", plan[1].str("scheduledDate"))
        }
    }

    @Test
    fun weekdays_change_leaves_history_entry_and_can_be_restored() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId)
            // 요일 + 정책: DEFINITION 한 건 + STATUS 한 건
            assertEquals(HttpStatusCode.OK, c.patchInstance(w.uid, id, """{"skipPolicy":"FIXED_DATE","weekdays":{"A":"TUE","B":"FRI"}}""").status)
            val list = c.get("/v1/program-instances/$id/changes") { auth(w.uid) }.arrOf().map { it.jsonObject }
            assertEquals(1, list.count { it.str("kind") == "DEFINITION" })
            assertEquals(1, list.count { it.str("kind") == "STATUS" })
            // 같은 요일로 다시 보내면 정의가 안 바뀌므로 새 이력 없음
            c.patchInstance(w.uid, id, """{"weekdays":{"A":"TUE"}}""")
            val again = c.get("/v1/program-instances/$id/changes") { auth(w.uid) }.arrOf().map { it.jsonObject }
            assertEquals(1, again.count { it.str("kind") == "DEFINITION" })
            // 되돌리기
            val change = again.first { it.str("kind") == "DEFINITION" }.str("id")
            val rv = c.post("/v1/program-instances/$id/changes/$change/revert") { auth(w.uid); jsonBody(); setBody("{}") }
            assertEquals(HttpStatusCode.OK, rv.status)
            val got = c.get("/v1/program-instances/$id") { auth(w.uid) }.objOf()
            assertEquals(listOf<String?>("MON", "THU"), weekdaysOf(got))
        }
    }

    @Test
    fun policy_only_patch_records_no_definition_change() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(monday) {
            c.startInstance(w.uid, id, w.programId)
            assertEquals(HttpStatusCode.OK, c.patchInstance(w.uid, id, """{"skipPolicy":"FIXED_DATE"}""").status)
            val list = c.get("/v1/program-instances/$id/changes") { auth(w.uid) }.arrOf().map { it.jsonObject }
            assertEquals(0, list.count { it.str("kind") == "DEFINITION" })
        }
    }
}
