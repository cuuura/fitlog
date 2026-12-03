package com.fitlog.mcp

import com.fitlog.core.SessionExercises
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.oauth.Connected
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/session-edit.md 4절: MCP edit_sessions */
class McpSessionEditTest {
    private val squatEx = "019b76da-4000-7000-8000-000000000001"
    private val sl = """"program":{"templateKey":"stronglifts-5x5"},"startDate":"2026-11-02","tz":"Asia/Seoul""""
    private val others = """"bench":60,"row":50,"ohp":40,"deadlift":120"""

    private class Ctx(val c: HttpClient, val conn: Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private class Made(val id: String, val seId: String, val setIds: List<String>)

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.status() = sc().str("status")

    private suspend fun Ctx.gym(name: String, machines: List<String>): Pair<String, Map<String, String>> {
        val ms = machines.joinToString(",") { """{"name":"$it","kind":"PIN"}""" }
        val r = call("save_location", """{"name":"$name","machines":[$ms]}""")
        assertFalse(r.isError(), r.toString())
        val loc = r.sc()["location"]!!.jsonObject
        return loc.str("id") to loc.arr("machines").associate { it.str("name") to it.str("id") }
    }

    /** REST PUT 으로 세션 하나(종목 하나) 만들기 */
    private suspend fun Ctx.make(
        startedAt: String, exerciseId: String = squatEx, weights: List<Double> = listOf(100.0, 60.0), reps: Int = 5,
        locationId: String? = null, machineId: String? = null, note: String? = "원래 메모", link: String = "", liftKey: String? = null,
    ): Made {
        val id = UUID.randomUUID().toString()
        val seId = UUID.randomUUID().toString()
        val setIds = weights.map { UUID.randomUUID().toString() }
        val sets = weights.mapIndexed { i, w ->
            """{"id":"${setIds[i]}","position":$i,"weightKg":$w,"reps":$reps,"completedAt":"$startedAt","plannedSetKey":"A.0.$i"}"""
        }.joinToString(",")
        val loc = locationId?.let { ""","locationId":"$it"""" } ?: ""
        val mac = machineId?.let { ""","machineId":"$it"""" } ?: ""
        val lk = liftKey?.let { ""","liftKey":"$it"""" } ?: ""
        val n = note?.let { ""","note":"$it"""" } ?: ""
        val r = c.put("/v1/sessions/$id") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","startedAt":"$startedAt","endedAt":"${java.time.Instant.parse(startedAt).plusSeconds(3600)}","tz":"Asia/Seoul"$n$loc$link,"exercises":[{"id":"$seId","exerciseId":"$exerciseId","position":0$mac$lk,"sets":[$sets]}]}""")
        }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return Made(id, seId, setIds)
    }

    private suspend fun Ctx.session(id: String) = call("get_session", """{"id":"$id"}""").sc()["session"]!!.jsonObject
    private fun seqOf(id: String) = transaction { WorkoutSessions.selectAll().where { WorkoutSessions.id eq UUID.fromString(id) }.single()[WorkoutSessions.serverSeq] }
    private fun exSeqOf(id: String) = transaction { SessionExercises.selectAll().where { SessionExercises.id eq UUID.fromString(id) }.single()[SessionExercises.serverSeq] }
    private fun setSeqOf(id: String) = transaction { WorkoutSets.selectAll().where { WorkoutSets.id eq UUID.fromString(id) }.single()[WorkoutSets.serverSeq] }

    @Test
    fun location_change_keeps_ids_time_note_and_bumps_sync_seq() = a2Test {
        val ctx = plainClient().ctx()
        val (a, _) = ctx.gym("베네핏", listOf("핀 A"))
        val (b, _) = ctx.gym("다른 곳", listOf("핀 X"))
        val s = ctx.make("2026-11-10T01:00:00Z", locationId = a)
        val before = ctx.session(s.id)
        val seq0 = seqOf(s.id)
        val setSeq0 = setSeqOf(s.setIds[0])
        val r = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","locationId":"$b"}]}""")
        assertFalse(r.isError(), r.toString())
        assertEquals("APPLIED", r.status())
        val ch = r.sc().arr("changes")
        assertEquals(1, ch.size)
        assertEquals("locationId", ch[0].str("field"))
        assertEquals(a, ch[0].str("before")); assertEquals(b, ch[0].str("after"))
        assertEquals(1, r.sc()["counts"]!!.jsonObject["sessions"]!!.jsonPrimitive.content.toInt())
        val after = ctx.session(s.id)
        assertEquals(b, after.str("locationId"))
        for (k in listOf("id", "startedAt", "endedAt", "tz", "note")) assertEquals(before.str(k), after.str(k), k)
        assertEquals(before["exercises"]!!.jsonArray[0].jsonObject.str("id"), after["exercises"]!!.jsonArray[0].jsonObject.str("id"))
        assertEquals(s.setIds, after["exercises"]!!.jsonArray[0].jsonObject.arr("sets").map { it.str("id") })
        assertTrue(seqOf(s.id) > seq0)
        assertEquals(setSeq0, setSeqOf(s.setIds[0])) // 안 바뀐 행은 그대로
        // 동기화 pull 로 앱이 새 장소를 본다
        val pulled = ctx.c.get("/v1/sync/pull?since=${seq0}") { auth(ctx.uid) }.bodyAsText()
        assertTrue(pulled.contains(s.id) && pulled.contains(b), pulled)
        // null 이면 장소를 지운다
        val clr = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","locationId":null}]}""")
        assertEquals("APPLIED", clr.status())
        assertNull(ctx.session(s.id)["locationId"])
    }

    @Test
    fun machine_change_snapshots_name_and_ratio_and_rejects_other_location() = a2Test {
        val ctx = plainClient().ctx()
        val mk = ctx.c.post("/v1/exercises") {
            auth(ctx.uid); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","nameKo":"에디트 머신 랫풀","type":"MACHINE","primaryMuscle":"LATS","secondaryMuscles":[]}""")
        }
        val latEx = Json.parseToJsonElement(mk.bodyAsText()).jsonObject.str("id")
        val (a, ms) = ctx.gym("베네핏", listOf("핀 A", "핀 B"))
        val (_, oms) = ctx.gym("다른 곳", listOf("핀 X"))
        val s = ctx.make("2026-11-10T01:00:00Z", exerciseId = latEx, locationId = a, machineId = ms.getValue("핀 A"))
        val ex0 = exSeqOf(s.seId)
        val r = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","exercises":[{"sessionExerciseId":"${s.seId}","machineId":"${ms.getValue("핀 B")}"}]}]}""")
        assertEquals("APPLIED", r.status(), r.toString())
        val ch = r.sc().arr("changes").single()
        assertEquals("machineId", ch.str("field"))
        assertEquals("핀 B", ch["after"]!!.jsonObject.str("name"))
        val ex = ctx.session(s.id)["exercises"]!!.jsonArray[0].jsonObject
        assertEquals(ms.getValue("핀 B"), ex.str("machineId"))
        assertEquals("핀 B", ex.str("machineName"))
        assertEquals(1.0, ex["machineRatio"]!!.jsonPrimitive.double) // 기준 기구가 없으면 NONE 1.0 (log_session 과 같은 규칙)
        assertTrue(exSeqOf(s.seId) > ex0)
        // 다른 장소의 기구는 INVALID, 아무것도 안 바뀐다
        val bad = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","exercises":[{"sessionExerciseId":"${s.seId}","machineId":"${oms.getValue("핀 X")}"}]}]}""")
        assertTrue(bad.isError(), bad.toString())
        assertEquals("INVALID", bad.status())
        assertTrue(bad.sc().arr("errors")[0].str("path").contains("machineId"))
        assertEquals("핀 B", ctx.session(s.id)["exercises"]!!.jsonArray[0].jsonObject.str("machineName"))
        // 모르는 기구
        assertTrue(ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","exercises":[{"sessionExerciseId":"${s.seId}","machineId":"${UUID.randomUUID()}"}]}]}""").isError())
        // 장소 없는 세션: 기구의 장소가 세션 장소가 된다(diff 에도 표시)
        val s2 = ctx.make("2026-11-11T01:00:00Z", exerciseId = latEx)
        val r2 = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s2.id}","exercises":[{"sessionExerciseId":"${s2.seId}","machineId":"${ms.getValue("핀 A")}"}]}]}""")
        assertEquals("APPLIED", r2.status())
        assertEquals(setOf("locationId", "machineId"), r2.sc().arr("changes").map { it.str("field") }.toSet())
        assertEquals(a, ctx.session(s2.id).str("locationId"))
        // null 이면 기구 이름·비율까지 지운다
        assertEquals("APPLIED", ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s2.id}","exercises":[{"sessionExerciseId":"${s2.seId}","machineId":null}]}]}""").status())
        val cleared = ctx.session(s2.id)["exercises"]!!.jsonArray[0].jsonObject
        assertNull(cleared["machineId"]); assertNull(cleared["machineName"]); assertNull(cleared["machineRatio"])
    }

    @Test
    fun set_weight_correction_keeps_set_ids_and_records_follow() = a2Test {
        val ctx = plainClient().ctx()
        val s = ctx.make("2026-11-10T01:00:00Z", weights = listOf(100.0, 60.0))
        fun best(r: JsonObject) = r.sc()["records"]!!.jsonObject["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.double
        val rec0 = ctx.call("get_exercise_records", """{"exerciseId":"$squatEx"}""")
        assertEquals(100.0, best(rec0))
        val e1rm0 = rec0.sc()["records"]!!.jsonObject["bestE1rm"]!!.jsonObject["e1rmKg"]!!.jsonPrimitive.double
        val r = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[{"setId":"${s.setIds[0]}","weightKg":102.5,"reps":6,"rpe":8.5,"note":"정정"}]}]}""")
        assertEquals("APPLIED", r.status(), r.toString())
        assertEquals(setOf("weightKg", "reps", "rpe", "note"), r.sc().arr("changes").map { it.str("field") }.toSet())
        assertEquals(1, r.sc()["counts"]!!.jsonObject["sets"]!!.jsonPrimitive.content.toInt())
        val sets = ctx.session(s.id)["exercises"]!!.jsonArray[0].jsonObject.arr("sets")
        assertEquals(s.setIds, sets.map { it.str("id") })
        assertEquals(102.5, sets[0]["weightKg"]!!.jsonPrimitive.double)
        assertEquals(6, sets[0]["reps"]!!.jsonPrimitive.content.toInt())
        assertNotNull(sets[0]["completedAt"]) // 시각 보존
        assertEquals("A.0.0", sets[0].str("plannedSetKey"))
        assertEquals(60.0, sets[1]["weightKg"]!!.jsonPrimitive.double) // 다른 세트는 그대로
        val rec1 = ctx.call("get_exercise_records", """{"exerciseId":"$squatEx"}""")
        assertEquals(102.5, best(rec1))
        assertTrue(rec1.sc()["records"]!!.jsonObject["bestE1rm"]!!.jsonObject["e1rmKg"]!!.jsonPrimitive.double > e1rm0)
        // 검증: 음수 무게, 완료 세트의 필수 reps 지움, 모르는 세트 → INVALID, 아무것도 안 바뀐다
        for (bad in listOf(
            """{"setId":"${s.setIds[1]}","weightKg":-5}""", """{"setId":"${s.setIds[1]}","reps":null}""", """{"setId":"${UUID.randomUUID()}","reps":3}""",
            """{"setId":"${s.setIds[1]}","rpe":11}""", """{"setId":"${s.setIds[1]}","isWarmup":null}""",
        )) {
            val x = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[$bad]}]}""")
            assertTrue(x.isError() && x.status() == "INVALID", bad + x)
        }
        assertEquals(60.0, ctx.session(s.id)["exercises"]!!.jsonArray[0].jsonObject.arr("sets")[1]["weightKg"]!!.jsonPrimitive.double)
        // 한 곳이라도 틀리면 앞의 정상 수정도 적용 안 됨
        val mixed = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[{"setId":"${s.setIds[1]}","weightKg":70},{"setId":"${s.setIds[0]}","reps":-1}]}]}""")
        assertEquals("INVALID", mixed.status())
        assertEquals(60.0, ctx.session(s.id)["exercises"]!!.jsonArray[0].jsonObject.arr("sets")[1]["weightKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun bulk_nine_sessions_location_and_machine_per_exercise() = a2Test {
        val ctx = plainClient().ctx()
        val (a, ms) = ctx.gym("베네핏", listOf("핀 A"))
        val ids = (1..9).map { ctx.make("2026-10-${10 + it}T01:00:00Z") }
        val body = """{"bulk":{"sessionIds":[${ids.joinToString(",") { "\"${it.id}\"" }}],"locationId":"$a","machines":[{"exerciseId":"$squatEx","machineId":"${ms.getValue("핀 A")}"}]}}"""
        val r = ctx.call("edit_sessions", body)
        assertEquals("APPLIED", r.status(), r.toString())
        assertEquals(18, r.sc().arr("changes").size)
        val c = r.sc()["counts"]!!.jsonObject
        assertEquals(9, c["sessions"]!!.jsonPrimitive.content.toInt()); assertEquals(9, c["exercises"]!!.jsonPrimitive.content.toInt())
        ids.forEach {
            val s = ctx.session(it.id)
            assertEquals(a, s.str("locationId"))
            assertEquals("핀 A", s["exercises"]!!.jsonArray[0].jsonObject.str("machineName"))
            assertEquals("원래 메모", s.str("note"))
        }
        // 다시 보내면 변경 없음 + 사유
        val again = ctx.call("edit_sessions", body)
        assertEquals("NO_CHANGE", again.status())
        assertEquals(9, again.sc().arr("noChangeReasons").size)
        // 목록·상세에서 edit_sessions 에 필요한 id 들이 보인다
        val list = ctx.call("list_sessions", "{}").sc().arr("sessions")
        assertTrue(list.all { it.str("locationId") == a })
        // bulk 와 edits 를 함께: bulk 먼저, edits 나중
        val mixed = ctx.call("edit_sessions", """{"bulk":{"sessionIds":["${ids[0].id}"],"locationId":null},"edits":[{"sessionId":"${ids[0].id}","locationId":"$a"}]}""")
        assertEquals("NO_CHANGE", mixed.status())
        // 입력 검증
        assertTrue(ctx.call("edit_sessions", "{}").isError())
        assertTrue(ctx.call("edit_sessions", """{"bulk":{"sessionIds":[]}}""").isError())
    }

    @Test
    fun dry_run_changes_nothing_and_same_values_report_no_change() = a2Test {
        val ctx = plainClient().ctx()
        val (a, _) = ctx.gym("베네핏", listOf("핀 A"))
        val s = ctx.make("2026-11-10T01:00:00Z")
        val seq0 = seqOf(s.id); val set0 = setSeqOf(s.setIds[0])
        val body = """{"edits":[{"sessionId":"${s.id}","locationId":"$a","sets":[{"setId":"${s.setIds[0]}","weightKg":105}]}]}"""
        val dry = ctx.call("edit_sessions", body.dropLast(1) + ""","dryRun":true}""")
        assertEquals("DRY_RUN", dry.status(), dry.toString())
        assertEquals(2, dry.sc().arr("changes").size)
        assertNull(ctx.session(s.id)["locationId"])
        assertEquals(seq0, seqOf(s.id)); assertEquals(set0, setSeqOf(s.setIds[0]))
        assertEquals("APPLIED", ctx.call("edit_sessions", body).status())
        // 같은 값
        val same = ctx.call("edit_sessions", body)
        assertEquals("NO_CHANGE", same.status())
        assertEquals(0, same.sc().arr("changes").size)
        assertTrue(same.sc().arr("noChangeReasons")[0].str("reason").isNotBlank())
        assertTrue(same.sc()["recalculated"]!!.jsonObject.str("note").contains("다시 계산"))
    }

    @Test
    fun other_users_and_deleted_sessions_are_invalid() = a2Test {
        val c = plainClient()
        val mine = c.ctx()
        val theirs = c.ctx()
        val s = theirs.make("2026-11-10T01:00:00Z")
        val x = mine.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[{"setId":"${s.setIds[0]}","weightKg":1}]}]}""")
        assertTrue(x.isError()); assertEquals("INVALID", x.status())
        assertEquals(100.0, theirs.session(s.id)["exercises"]!!.jsonArray[0].jsonObject.arr("sets")[0]["weightKg"]!!.jsonPrimitive.double)
        // 남의 장소로도 못 옮긴다
        val (theirLoc, _) = theirs.gym("남의 헬스장", emptyList())
        val own = mine.make("2026-11-10T02:00:00Z")
        assertTrue(mine.call("edit_sessions", """{"edits":[{"sessionId":"${own.id}","locationId":"$theirLoc"}]}""").isError())
        // 삭제된 세션
        assertEquals(HttpStatusCode.NoContent, mine.c.delete("/v1/sessions/${own.id}") { auth(mine.uid) }.status)
        val d = mine.call("edit_sessions", """{"edits":[{"sessionId":"${own.id}","locationId":null}]}""")
        assertTrue(d.isError()); assertEquals("INVALID", d.status())
    }

    @Test
    fun program_linked_session_weight_correction_is_replayed_into_the_plan() = a2Test {
        val ctx = plainClient().ctx()
        val started = ctx.call("start_program", """{$sl,"working":{"squat":57,$others}}""")
        assertFalse(started.isError(), started.toString())
        val iid = started.sc().str("instanceId")
        suspend fun nextSquat(): Double = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""").sc().arr("plan")[0].arr("exercises")
            .first { it["exerciseId"]?.jsonPrimitive?.content == squatEx }.arr("sets").first { !it["isWarmup"]!!.jsonPrimitive.boolean }["targetWeightKg"]!!.jsonPrimitive.double
        val first = nextSquat()
        val link = ""","programInstanceId":"$iid","planSeq":1,"planDayKey":"A""""
        val s = ctx.make("2026-11-02T01:00:00Z", weights = listOf(first, first, first, first, first), link = link, liftKey = "squat")
        val afterLog = nextSquat()
        assertTrue(afterLog > first, "성공 기록 뒤 증량: $first -> $afterLog")
        // 반복을 잘못 적었다(5 → 3)고 정정하면 증량이 사라진다: 프로그램 진행이 replay 로 다시 계산
        val r = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[${s.setIds.joinToString(",") { """{"setId":"$it","reps":3}""" }}]}]}""")
        assertEquals("APPLIED", r.status(), r.toString())
        assertEquals(listOf(iid), r.sc()["recalculated"]!!.jsonObject["programInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        val corrected = nextSquat()
        assertTrue(corrected < afterLog, "정정 뒤 계획이 다시 계산돼야 함: $afterLog -> $corrected")
        // 프로그램 연결은 그대로
        val sess = ctx.session(s.id)
        assertEquals(iid, sess.str("programInstanceId")); assertEquals("1", sess.str("planSeq")); assertEquals("A", sess.str("planDayKey"))
        // 무게만 바꿔도 같은 경로로 재계산되고 연결·id 는 보존
        val w = ctx.call("edit_sessions", """{"edits":[{"sessionId":"${s.id}","sets":[{"setId":"${s.setIds[0]}","weightKg":${first + 5}}]}]}""")
        assertEquals("APPLIED", w.status())
        assertEquals(iid, ctx.session(s.id).str("programInstanceId"))
    }

    @Test
    fun import_bundle_resend_of_existing_session_explains_why_nothing_changed() = a2Test {
        val ctx = plainClient().ctx()
        val (_, _) = ctx.gym("베네핏", listOf("핀 A"))
        val sid = UUID.randomUUID()
        fun bundle(loc: String?) = """{"bundle":{"schemaVersion":1,"sessions":[{"id":"$sid","startedAt":"2026-11-01T10:00:00+09:00","endedAt":"2026-11-01T11:00:00+09:00","tz":"Asia/Seoul",""" +
            (loc?.let { """"location":{"name":"$it"},""" } ?: "") +
            """"exercises":[{"exercise":{"id":"$squatEx"},"sets":[{"weightKg":100,"reps":5}]}]}]}}"""
        val first = ctx.call("import_bundle", bundle(null))
        assertEquals("SAVED", first.status(), first.toString())
        assertTrue(first.sc()["created"]!!.jsonPrimitive.boolean)
        val again = ctx.call("import_bundle", bundle("베네핏"))
        assertEquals("SAVED", again.status(), again.toString())
        assertFalse(again.sc()["created"]!!.jsonPrimitive.boolean)
        assertTrue(again.sc().str("noChangeReason").contains("edit_sessions"), again.toString())
        assertNotNull(again.sc()["counts"])
        assertTrue(again["content"]!!.jsonArray[0].jsonObject.str("text").contains("edit_sessions"))
        assertNull(ctx.session(sid.toString())["locationId"]) // import 는 기존 세션을 고치지 않는다
        // 완전히 같은 묶음 재전송은 기존 사유
        val same = ctx.call("import_bundle", bundle(null))
        assertFalse(same.sc()["created"]!!.jsonPrimitive.boolean)
        assertTrue(same.sc().str("noChangeReason").isNotBlank())
    }
}
