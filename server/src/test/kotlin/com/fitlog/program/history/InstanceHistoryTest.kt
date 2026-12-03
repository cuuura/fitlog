package com.fitlog.program.history

import com.fitlog.core.AppJson
import com.fitlog.core.ProgramInstanceChanges
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.WorkoutSessions
import com.fitlog.engine.ProgramDefinition
import com.fitlog.program.instance.arrOf
import com.fitlog.program.instance.fakeTest
import com.fitlog.program.instance.getInstance
import com.fitlog.program.instance.insertProgram
import com.fitlog.program.instance.linkedSessionJson
import com.fitlog.program.instance.objOf
import com.fitlog.program.instance.patchInstance
import com.fitlog.program.instance.startInstance
import com.fitlog.program.instance.testDefinition
import com.fitlog.program.instance.withToday
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import io.ktor.client.request.patch
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** contracts/v1.2/program-history.md 1-4·3절 (인스턴스 쪽): 변경 이력, 되돌리기, stale */
class InstanceHistoryTest {
    private val now = "2026-11-10T03:00:00Z"

    private class World(val uid: UUID, val squat: UUID, val bench: UUID, val programId: UUID, val def: ProgramDefinition)

    private fun world(): World {
        val uid = createUser()
        val squat = insertExercise(null, "BARBELL")
        val bench = insertExercise(uid, "DUMBBELL")
        val def = testDefinition(squat, bench)
        return World(uid, squat, bench, insertProgram(uid, def), def)
    }

    private fun json(def: ProgramDefinition) = AppJson.encodeToString(ProgramDefinition.serializer(), def)

    private suspend fun HttpClient.changes(uid: UUID, id: String): JsonArray =
        get("/v1/program-instances/$id/changes") { auth(uid) }.also { assertEquals(HttpStatusCode.OK, it.status) }.arrOf()

    private suspend fun HttpClient.revert(uid: UUID, id: String, changeId: String): HttpResponse =
        post("/v1/program-instances/$id/changes/$changeId/revert") { auth(uid); jsonBody(); setBody("{}") }

    private suspend fun HttpClient.putDefinition(uid: UUID, id: String, def: ProgramDefinition): HttpResponse =
        put("/v1/program-instances/$id/definition") { auth(uid); jsonBody(); setBody("""{"definition":${json(def)}}""") }

    private fun JsonArray.ofKind(kind: String) = filter { it.jsonObject.str("kind") == kind }.map { it.jsonObject }

    private fun sessionCount(instanceId: String) = transaction {
        WorkoutSessions.selectAll().where { WorkoutSessions.programInstanceId eq UUID.fromString(instanceId) }.count()
    }

    @Test
    fun start_records_start_change_and_revisions() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val inst = withToday(now) { c.getInstance(w.uid, id).objOf() }
        assertEquals(1, inst["definitionRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(1, inst["programRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(false, inst["stale"]!!.jsonPrimitive.content.toBoolean())
        val list = c.changes(w.uid, id)
        assertEquals(1, list.size)
        val start = list[0].jsonObject
        assertEquals("START", start.str("kind"))
        assertEquals("USER", start.str("actor"))
        assertTrue(start["before"] == null || start["before"] is JsonNull)
        assertEquals(100.0, start["after"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        // 시작 줄은 되돌릴 수 없다
        assertEquals(HttpStatusCode.BadRequest, c.revert(w.uid, id, start.str("id")!!).status)
    }

    @Test
    fun stale_is_true_when_the_program_changed_after_start() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        // 프로그램 행을 직접 바꾼다(정의 + revision 2)
        transaction {
            Programs.update({ Programs.id eq w.programId }) {
                it[definition] = json(w.def.copy(name = "원본이 바뀜"))
                it[revision] = 2
            }
        }
        val inst = withToday(now) { c.getInstance(w.uid, id).objOf() }
        assertEquals(1, inst["definitionRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(2, inst["programRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(true, inst["stale"]!!.jsonPrimitive.content.toBoolean())
        // 목록에도 같은 필드
        val listed = withToday(now) { c.get("/v1/program-instances") { auth(w.uid) }.arrOf() }[0].jsonObject
        assertEquals(true, listed["stale"]!!.jsonPrimitive.content.toBoolean())
        // 인스턴스 정의를 원본 정의로 교체하면 현재 revision 으로 맞춰지고 stale 이 풀린다
        val res = withToday(now) { c.putDefinition(w.uid, id, w.def.copy(name = "원본이 바뀜")) }
        assertEquals(HttpStatusCode.OK, res.status)
        val after = res.objOf()
        assertEquals(2, after["definitionRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(false, after["stale"]!!.jsonPrimitive.content.toBoolean())
    }

    /** instance-weekdays.md 4절: 요일만 바꾼 진행은 '원본이 바뀜'이 아니고, 최신 정의를 적용해도 이 진행의 요일은 남는다 */
    @Test
    fun weekday_change_is_not_stale_and_applying_latest_definition_keeps_instance_weekdays() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId, skipPolicy = "FIXED_DATE") }
        val patched = withToday(now) {
            c.patch("/v1/program-instances/$id") { auth(w.uid); jsonBody(); setBody("""{"weekdays":{"A":"TUE","B":"FRI"}}""") }
        }
        assertEquals(HttpStatusCode.OK, patched.status)
        val p = patched.objOf()
        assertEquals(1, p["definitionRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(false, p["stale"]!!.jsonPrimitive.content.toBoolean())

        // 원본이 바뀐다(요일은 원본 그대로 MON·THU)
        val changed = w.def.copy(name = "원본이 바뀜")
        transaction {
            Programs.update({ Programs.id eq w.programId }) {
                it[definition] = json(changed)
                it[revision] = 2
            }
        }
        assertEquals(true, withToday(now) { c.getInstance(w.uid, id).objOf() }["stale"]!!.jsonPrimitive.content.toBoolean())
        // 최신 정의 적용(원본 정의 그대로 보냄): 요일 고정이 깨지지 않고 이 진행의 요일이 남는다
        val res = withToday(now) { c.putDefinition(w.uid, id, changed) }
        assertEquals(HttpStatusCode.OK, res.status)
        val after = res.objOf()
        assertEquals("원본이 바뀜", after["name"]!!.jsonPrimitive.content)
        assertEquals("TUE", after["weekdays"]!!.jsonObject["A"]!!.jsonPrimitive.content)
        assertEquals("FRI", after["weekdays"]!!.jsonObject["B"]!!.jsonPrimitive.content)
        assertEquals(2, after["definitionRevision"]!!.jsonPrimitive.content.toInt())
        assertEquals(false, after["stale"]!!.jsonPrimitive.content.toBoolean())
    }

    @Test
    fun instance_only_definition_edit_leaves_definition_revision_null_and_stale() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val res = withToday(now) { c.putDefinition(w.uid, id, w.def.copy(name = "이 진행만")) }
        assertEquals(HttpStatusCode.OK, res.status)
        val inst = res.objOf()
        assertTrue(inst["definitionRevision"] == null || inst["definitionRevision"] is JsonNull)
        assertEquals(true, inst["stale"]!!.jsonPrimitive.content.toBoolean())
    }

    @Test
    fun adjust_revert_restores_previous_values_and_keeps_completed_sessions() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val s1 = newId()
        withToday(now) { c.putSession(w.uid, s1, linkedSessionJson(s1, id, 1, w.squat, startedAt = "2026-11-02T01:00:00Z")) }
        // 가짜 엔진은 5회를 채우면 +2.5 → 102.5
        val beforeAdjust = withToday(now) { c.getInstance(w.uid, id).objOf() }
        val prev = beforeAdjust["state"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble()
        assertEquals(102.5, prev)
        assertEquals(HttpStatusCode.OK, withToday(now) { c.patchInstance(w.uid, id, """{"adjust":{"working":{"squat":130}}}""") }.status)
        val adjust = c.changes(w.uid, id).ofKind("ADJUST").single()
        assertEquals(prev, adjust["before"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        assertEquals(130.0, adjust["after"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        val sessionsBefore = sessionCount(id)
        val res = withToday(now) { c.revert(w.uid, id, adjust.str("id")!!) }
        assertEquals(HttpStatusCode.OK, res.status)
        val body = res.objOf()
        assertTrue(body.str("message")!!.contains("증량"))
        assertEquals(prev, body["instance"]!!.jsonObject["state"]!!.jsonObject["working"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        assertEquals(sessionsBefore, sessionCount(id)) // 완료 세션 그대로
        assertEquals(1L, sessionCount(id))
        val list = c.changes(w.uid, id)
        val revertRow = list.ofKind("REVERT").single()
        assertEquals(body.str("revertChangeId"), revertRow.str("id"))
        assertEquals(revertRow.str("id"), list.ofKind("ADJUST").single().str("revertedBy"))
        // REVERT 줄과 이미 되돌린 줄은 되돌릴 수 없다
        assertEquals(HttpStatusCode.BadRequest, c.revert(w.uid, id, revertRow.str("id")!!).status)
        assertEquals(HttpStatusCode.BadRequest, c.revert(w.uid, id, adjust.str("id")!!).status)
    }

    @Test
    fun definition_revert_sets_reverted_by_and_second_revert_is_400_and_keeps_sessions() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val s1 = newId()
        withToday(now) { c.putSession(w.uid, s1, linkedSessionJson(s1, id, 1, w.squat, startedAt = "2026-11-02T01:00:00Z")) }
        assertEquals(HttpStatusCode.OK, withToday(now) { c.putDefinition(w.uid, id, w.def.copy(name = "바꾼 정의")) }.status)
        val change = c.changes(w.uid, id).ofKind("DEFINITION").single()
        assertEquals("바꾼 정의", change["after"]!!.jsonObject["definition"]!!.jsonObject.str("name"))
        assertEquals(w.def.name, change["before"]!!.jsonObject["definition"]!!.jsonObject.str("name"))
        val res = withToday(now) { c.revert(w.uid, id, change.str("id")!!) }
        assertEquals(HttpStatusCode.OK, res.status)
        assertEquals(w.def.name, res.objOf()["instance"]!!.jsonObject["definition"]!!.jsonObject.str("name"))
        val list = c.changes(w.uid, id)
        assertNotNull(list.ofKind("DEFINITION").single().str("revertedBy"))
        assertEquals(1, list.ofKind("REVERT").size)
        // 되돌리기는 DEFINITION 줄을 더 만들지 않는다
        assertEquals(1, list.ofKind("DEFINITION").size)
        assertEquals(HttpStatusCode.BadRequest, withToday(now) { c.revert(w.uid, id, change.str("id")!!) }.status)
        assertEquals(1L, sessionCount(id))
        assertEquals(1, transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(id) }.single()[ProgramInstances.baseSeq] })
    }

    @Test
    fun status_change_is_recorded_and_reverted() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        assertEquals(HttpStatusCode.OK, withToday(now) { c.patchInstance(w.uid, id, """{"status":"PAUSED"}""") }.status)
        // 같은 값으로 PATCH 하면 줄이 늘지 않는다
        assertEquals(HttpStatusCode.OK, withToday(now) { c.patchInstance(w.uid, id, """{"status":"PAUSED"}""") }.status)
        val change = c.changes(w.uid, id).ofKind("STATUS").single()
        assertEquals("ACTIVE", change["before"]!!.jsonObject.str("status"))
        assertEquals("PAUSED", change["after"]!!.jsonObject.str("status"))
        val res = withToday(now) { c.revert(w.uid, id, change.str("id")!!) }
        assertEquals(HttpStatusCode.OK, res.status)
        assertEquals("ACTIVE", res.objOf()["instance"]!!.jsonObject.str("status"))
    }

    @Test
    fun swap_records_only_swap_not_definition() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        val other = insertExercise(w.uid, "BARBELL")
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val res = withToday(now) {
            c.post("/v1/program-instances/$id/swap") { auth(w.uid); jsonBody(); setBody("""{"liftKey":"squat","exerciseId":"$other"}""") }
        }
        assertEquals(HttpStatusCode.OK, res.status)
        val list = c.changes(w.uid, id)
        assertEquals(0, list.ofKind("DEFINITION").size)
        val swap = list.ofKind("SWAP").single()
        assertEquals(w.squat.toString(), swap["before"]!!.jsonObject.str("exerciseId"))
        assertEquals(other.toString(), swap["after"]!!.jsonObject.str("exerciseId"))
        // 되돌리면 이전 종목
        val back = withToday(now) { c.revert(w.uid, id, swap.str("id")!!) }
        assertEquals(HttpStatusCode.OK, back.status)
        assertEquals(
            w.squat.toString(),
            back.objOf()["instance"]!!.jsonObject["definition"]!!.jsonObject["lifts"]!!.jsonObject["squat"]!!.jsonObject["exercise"]!!.jsonObject.str("id"),
        )
    }

    @Test
    fun failed_replace_leaves_no_change_row() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        // 끝나지 않은 다음 회차 세션이 있으면 교체가 409 로 막힌다 → 이력도 남지 않아야 한다
        val s = newId()
        withToday(now) { c.putSession(w.uid, s, linkedSessionJson(s, id, 1, w.squat, ended = false, startedAt = "2026-11-02T01:00:00Z")) }
        val res = withToday(now) { c.putDefinition(w.uid, id, w.def.copy(name = "막힐 변경")) }
        assertEquals(HttpStatusCode.Conflict, res.status)
        assertEquals(0, c.changes(w.uid, id).ofKind("DEFINITION").size)
    }

    @Test
    fun other_users_cannot_read_changes() = fakeTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        withToday(now) { c.startInstance(w.uid, id, w.programId) }
        val stranger = createUser()
        assertEquals(HttpStatusCode.NotFound, c.get("/v1/program-instances/$id/changes") { auth(stranger) }.status)
        val n = transaction { ProgramInstanceChanges.selectAll().where { ProgramInstanceChanges.userId eq stranger }.count() }
        assertEquals(0L, n)
    }
}
