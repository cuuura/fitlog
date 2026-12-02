package com.fitlog.program.history

import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramRevisions
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/program-history.md 1·2절 REST: revision·스냅샷·baseline·expectedRevision·changes·applyToInstances·restore */
class ProgramHistoryApiTest {
    private val squatId = "019b76da-4000-7000-8000-000000000001"

    private fun def(name: String = "History Program", reps: Int = 5, description: String = "d") = """
        {"schemaVersion":1,"name":"$name","description":"$description",
         "lifts":{"squat":{"exercise":{"id":"$squatId"}}},
         "progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},
         "days":[{"key":"A","name":"Day A","exercises":[{"lift":"squat","sets":[{"count":5,"reps":$reps,"load":{"type":"WORKING"}}]}]}]}
    """.trimIndent()

    private fun parse(s: String) = Json.parseToJsonElement(s).jsonObject
    private suspend fun HttpResponse.obj(expect: HttpStatusCode = HttpStatusCode.OK): JsonObject {
        val text = bodyAsText()
        assertEquals(expect, status, text)
        return parse(text)
    }

    private suspend fun HttpClient.create(uid: UUID, id: UUID, definition: String) =
        post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$id","definition":$definition}""") }

    private suspend fun HttpClient.putProgram(uid: UUID, id: UUID, body: String) =
        put("/v1/programs/$id") { auth(uid); jsonBody(); setBody(body) }

    private suspend fun HttpClient.start(uid: UUID, programId: UUID): UUID {
        val id = Ids.newId()
        val res = post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","programId":"$programId","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":60}}""")
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
        return id
    }

    private fun repsOf(defText: String) =
        parse(defText)["days"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject["reps"]!!.jsonPrimitive.int

    private fun snapshots(programId: UUID) = transaction {
        ProgramRevisions.selectAll().where { ProgramRevisions.programId eq programId }.orderBy(ProgramRevisions.revision, SortOrder.ASC).toList()
    }

    @Test
    fun create_is_revision_1_and_identical_put_is_a_noop() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        val created = c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        assertEquals(1, created["revision"]!!.jsonPrimitive.int)
        assertEquals(listOf(1), snapshots(pid).map { it[ProgramRevisions.revision] })
        assertEquals("USER", snapshots(pid)[0][ProgramRevisions.actor])
        assertNull(snapshots(pid)[0][ProgramRevisions.actorLabel])

        val first = c.putProgram(uid, pid, """{"definition":${def(description = "changed")}}""").obj()
        assertEquals(2, first["revision"]!!.jsonPrimitive.int)
        assertTrue(first["changed"]!!.jsonPrimitive.boolean)
        val again = c.putProgram(uid, pid, """{"definition":${def(description = "changed")}}""").obj()
        assertEquals(2, again["revision"]!!.jsonPrimitive.int)
        assertFalse(again["changed"]!!.jsonPrimitive.boolean)
        assertTrue(again["changes"]!!.jsonArray.isEmpty())
        assertEquals(listOf(1, 2), snapshots(pid).map { it[ProgramRevisions.revision] })
        // 같은 내용 POST 재전송도 그대로
        c.create(uid, pid, def(description = "changed")).obj(HttpStatusCode.Created)
        assertEquals(2, c.get("/v1/programs/$pid") { auth(uid) }.obj()["revision"]!!.jsonPrimitive.int)
        assertEquals(2, snapshots(pid).size)
    }

    @Test
    fun first_change_of_pre_v22_program_leaves_baseline_snapshot() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        // V22 이전 프로그램: 행만 있고 스냅샷 없음
        c.create(uid, pid, def("Legacy")).obj(HttpStatusCode.Created)
        transaction { ProgramRevisions.deleteWhere { ProgramRevisions.programId eq pid } }
        assertEquals(0, snapshots(pid).size)
        // 같은 내용 PUT 은 baseline 도 남기지 않는다
        assertFalse(c.putProgram(uid, pid, """{"definition":${def("Legacy")}}""").obj()["changed"]!!.jsonPrimitive.boolean)
        assertEquals(0, snapshots(pid).size)

        val res = c.putProgram(uid, pid, """{"definition":${def("Legacy", reps = 8)}}""").obj()
        assertEquals(2, res["revision"]!!.jsonPrimitive.int)
        val rows = snapshots(pid)
        assertEquals(listOf(1, 2), rows.map { it[ProgramRevisions.revision] })
        assertEquals("SYSTEM", rows[0][ProgramRevisions.actor])
        assertEquals("baseline", rows[0][ProgramRevisions.reason])
        assertEquals(5, parse(rows[0][ProgramRevisions.definition])["days"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject["reps"]!!.jsonPrimitive.int)
        assertEquals("USER", rows[1][ProgramRevisions.actor])
        // 기록 조회: 최신 먼저, 단건에는 definition
        val list = c.get("/v1/programs/$pid/revisions") { auth(uid) }.bodyAsText().let { Json.parseToJsonElement(it).jsonArray }
        assertEquals(listOf(2, 1), list.map { it.jsonObject["revision"]!!.jsonPrimitive.int })
        assertNull(list[0].jsonObject["definition"])
        assertEquals("baseline", list[1].jsonObject["reason"]!!.jsonPrimitive.content)
        val one = c.get("/v1/programs/$pid/revisions/1") { auth(uid) }.obj()
        assertEquals("Legacy", one["name"]!!.jsonPrimitive.content)
        assertTrue(one["definition"] is JsonObject)
        c.get("/v1/programs/$pid/revisions/9") { auth(uid) }.also { assertEquals(HttpStatusCode.NotFound, it.status) }
    }

    @Test
    fun wrong_expected_revision_is_409_and_saves_nothing() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        val res = c.putProgram(uid, pid, """{"expectedRevision":5,"definition":${def(description = "x")}}""")
        assertEquals(HttpStatusCode.Conflict, res.status, res.bodyAsText())
        val err = parse(res.bodyAsText())["error"]!!.jsonObject
        assertEquals("CONFLICT", err["code"]!!.jsonPrimitive.content)
        assertTrue(err["message"]!!.jsonPrimitive.content.contains("current revision is 1"))
        assertEquals("d", transaction { Programs.selectAll().where { Programs.id eq pid }.single()[Programs.definition] }.let { parse(it)["description"]!!.jsonPrimitive.content })
        assertEquals(1, snapshots(pid).size)
        // 맞는 값이면 저장
        val ok = c.putProgram(uid, pid, """{"expectedRevision":1,"definition":${def(description = "x")}}""").obj()
        assertEquals(2, ok["revision"]!!.jsonPrimitive.int)
        // 잘못된 모양은 400
        assertEquals(HttpStatusCode.BadRequest, c.putProgram(uid, pid, """{"expectedRevision":"a","definition":${def()}}""").status)
    }

    @Test
    fun put_returns_changes_with_paths_before_and_after() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        val res = c.putProgram(uid, pid, """{"definition":${def(name = "Renamed", reps = 8)}}""").obj()
        val changes = res["changes"]!!.jsonArray.map { it.jsonObject }.associateBy { it["path"]!!.jsonPrimitive.content }
        assertEquals(JsonPrimitive("History Program"), changes["/name"]!!["before"])
        assertEquals(JsonPrimitive("Renamed"), changes["/name"]!!["after"])
        assertEquals(JsonPrimitive(5), changes["/days/0/exercises/0/sets/0/reps"]!!["before"])
        assertEquals(JsonPrimitive(8), changes["/days/0/exercises/0/sets/0/reps"]!!["after"])
        assertNull(res["changesTruncated"]?.takeIf { it.jsonPrimitive.boolean })
        assertTrue(res["activeInstanceIds"]!!.jsonArray.isEmpty())
        assertNull(res["appliedInstanceIds"])
        assertEquals("Renamed", res["name"]!!.jsonPrimitive.content)
    }

    @Test
    fun apply_to_instances_replaces_definition_and_tracks_definition_revision() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        val i1 = c.start(uid, pid)
        val i2 = c.start(uid, pid)
        fun instRow(id: UUID) = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq id }.single() }

        // 프로그램만 수정: 인스턴스는 그대로(definitionRevision 은 바뀌지 않는다)
        val only = c.putProgram(uid, pid, """{"definition":${def(reps = 6)}}""").obj()
        assertEquals(setOf(i1.toString(), i2.toString()), only["activeInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet())
        assertNull(only["appliedInstanceIds"])
        assertEquals(5, repsOf(instRow(i1)[ProgramInstances.definition]))
        assertTrue((instRow(i1)[ProgramInstances.definitionRevision] ?: 0) < 2)

        // 지정한 인스턴스 하나에만
        val one = c.putProgram(uid, pid, """{"applyToInstances":["$i1"],"definition":${def(reps = 8)}}""").obj()
        assertEquals(3, one["revision"]!!.jsonPrimitive.int)
        assertEquals(listOf(i1.toString()), one["appliedInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(8, repsOf(instRow(i1)[ProgramInstances.definition]))
        assertEquals(3, instRow(i1)[ProgramInstances.definitionRevision])
        assertEquals(5, repsOf(instRow(i2)[ProgramInstances.definition]))

        // true 는 ACTIVE·PAUSED 전부
        val all = c.putProgram(uid, pid, """{"applyToInstances":true,"definition":${def(reps = 10)}}""").obj()
        assertEquals(4, all["revision"]!!.jsonPrimitive.int)
        assertEquals(setOf(i1.toString(), i2.toString()), all["appliedInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet())
        for (i in listOf(i1, i2)) {
            assertEquals(10, repsOf(instRow(i)[ProgramInstances.definition]))
            assertEquals(4, instRow(i)[ProgramInstances.definitionRevision])
        }
    }

    @Test
    fun apply_to_instances_rejects_foreign_instance_and_rolls_back_program() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        val other = Ids.newId()
        c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        c.create(uid, other, def("Other")).obj(HttpStatusCode.Created)
        val foreign = c.start(uid, other)
        val res = c.putProgram(uid, pid, """{"applyToInstances":["$foreign"],"definition":${def(reps = 9)}}""")
        assertEquals(HttpStatusCode.BadRequest, res.status, res.bodyAsText())
        // 프로그램 수정도 되돌려진다
        assertEquals(1, c.get("/v1/programs/$pid") { auth(uid) }.obj()["revision"]!!.jsonPrimitive.int)
        assertEquals(1, snapshots(pid).size)
        assertEquals(HttpStatusCode.BadRequest, c.putProgram(uid, pid, """{"applyToInstances":"yes","definition":${def()}}""").status)
    }

    @Test
    fun restore_creates_a_new_revision_with_restored_from_and_keeps_history() = fitlogTest {
        startApplication()
        val uid = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        c.create(uid, pid, def(reps = 5)).obj(HttpStatusCode.Created)
        c.putProgram(uid, pid, """{"definition":${def(reps = 8)}}""").obj()
        val i1 = c.start(uid, pid)

        val res = c.post("/v1/programs/$pid/revisions/1/restore") { auth(uid); jsonBody(); setBody("""{"applyToInstances":true}""") }.obj()
        assertEquals(3, res["revision"]!!.jsonPrimitive.int)
        assertTrue(res["changed"]!!.jsonPrimitive.boolean)
        assertEquals(listOf(i1.toString()), res["appliedInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        val rows = snapshots(pid)
        assertEquals(listOf(1, 2, 3), rows.map { it[ProgramRevisions.revision] })
        assertEquals(1, rows[2][ProgramRevisions.restoredFrom])
        assertEquals("restore", rows[2][ProgramRevisions.reason])
        assertEquals(parse(rows[0][ProgramRevisions.definition]), parse(rows[2][ProgramRevisions.definition]))
        val inst = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq i1 }.single() }
        assertEquals(5, repsOf(inst[ProgramInstances.definition]))
        assertEquals(3, inst[ProgramInstances.definitionRevision])
        val list = Json.parseToJsonElement(c.get("/v1/programs/$pid/revisions") { auth(uid) }.bodyAsText()).jsonArray
        assertEquals(1, list[0].jsonObject["restoredFrom"]!!.jsonPrimitive.int)

        // 본문 없이도 호출 가능하고, 틀린 expectedRevision 은 409
        val stale = c.post("/v1/programs/$pid/revisions/2/restore") { auth(uid); jsonBody(); setBody("""{"expectedRevision":1}""") }
        assertEquals(HttpStatusCode.Conflict, stale.status)
        assertEquals(3, snapshots(pid).size)
        val noBody = c.post("/v1/programs/$pid/revisions/2/restore") { auth(uid) }.obj()
        assertEquals(4, noBody["revision"]!!.jsonPrimitive.int)
        assertEquals(HttpStatusCode.NotFound, c.post("/v1/programs/$pid/revisions/99/restore") { auth(uid); jsonBody(); setBody("{}") }.status)
    }

    @Test
    fun history_is_owner_only_templates_have_none_and_soft_delete_keeps_revision() = fitlogTest {
        startApplication()
        val uid = createUser()
        val other = createUser()
        val c = jsonClient()
        val pid = Ids.newId()
        c.create(uid, pid, def()).obj(HttpStatusCode.Created)
        assertEquals(HttpStatusCode.NotFound, c.get("/v1/programs/$pid/revisions") { auth(other) }.status)
        assertEquals(HttpStatusCode.NotFound, c.get("/v1/programs/$pid/revisions/1") { auth(other) }.status)
        assertEquals(HttpStatusCode.NotFound, c.post("/v1/programs/$pid/revisions/1/restore") { auth(other); jsonBody(); setBody("{}") }.status)
        val tpl = ProgramTemplates.idOf("stronglifts-5x5")
        assertEquals(HttpStatusCode.NotFound, c.get("/v1/programs/$tpl/revisions") { auth(uid) }.status)
        assertEquals(0, snapshots(tpl).size)
        assertEquals(1, c.get("/v1/programs/$tpl") { auth(uid) }.obj()["revision"]!!.jsonPrimitive.int)

        c.delete("/v1/programs/$pid") { auth(uid) }
        assertEquals(1, snapshots(pid).size)
        assertEquals(1, transaction { Programs.selectAll().where { Programs.id eq pid }.single()[Programs.revision] })
        // 지운 프로그램은 되돌릴 수 없다, 기록 조회는 된다
        assertEquals(HttpStatusCode.NotFound, c.post("/v1/programs/$pid/revisions/1/restore") { auth(uid); jsonBody(); setBody("{}") }.status)
        assertEquals(1, Json.parseToJsonElement(c.get("/v1/programs/$pid/revisions") { auth(uid) }.bodyAsText()).jsonArray.size)
    }
}
