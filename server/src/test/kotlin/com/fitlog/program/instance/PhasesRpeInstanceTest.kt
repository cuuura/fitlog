package com.fitlog.program.instance

import com.fitlog.core.AppJson
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.engine.ProgramDefinition
import com.fitlog.session.change
import com.fitlog.session.deleteSession
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.push
import com.fitlog.session.putSession
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/phases-rpe.md 2·3·6절 서버 항목(실제 엔진) */
class PhasesRpeInstanceTest {
    private class World(val uid: UUID, val squat: UUID)

    private fun world(): World {
        val uid = createUser()
        return World(uid, insertExercise(uid, "BARBELL"))
    }

    private fun program(w: World, extra: String, sets: String = """{"count":1,"reps":5,"load":{"type":"WORKING"}}""", name: String = "P",
                        rule: String = """"progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},""", days: String? = null): UUID {
        val def = AppJson.decodeFromString<ProgramDefinition>(
            """{"schemaVersion":1,"name":"$name","roundingKg":2.5,"barKg":0,
              "lifts":{"squat":{"exercise":{"id":"${w.squat}"}}},$rule$extra
              "days":${days ?: """[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[$sets]}]}]"""}}""",
        )
        return insertProgram(w.uid, def)
    }

    private suspend fun HttpClient.start(uid: UUID, id: String, programId: UUID, extra: String = "", values: String = """"working":{"squat":100}""") =
        post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","programId":"$programId","startDate":"2026-11-02","tz":"Asia/Seoul",$values$extra}""")
        }

    private fun errField(r: JsonObject) = r["error"]!!.jsonObject.str("field")

    private fun rowOf(id: String) = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(id) }.single() }

    private fun followUps(id: String) = transaction { ProgramInstances.selectAll().where { ProgramInstances.previousInstanceId eq UUID.fromString(id) }.toList() }

    // ------------------------------------------------------------ 끝 동작

    @Test
    fun duration_weeks_at_start_finishes_the_instance_after_the_last_session() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = program(w, "")
        val id = newId()
        val started = c.start(w.uid, id, pid, ""","durationWeeks":1,"onEnd":{"type":"FINISH"}""")
        assertEquals(HttpStatusCode.Created, started.status)
        val o = started.objOf()
        assertEquals(1, o["totalWeeks"]!!.jsonPrimitive.content.toInt())
        assertEquals(0, o["weeksDone"]!!.jsonPrimitive.content.toInt())
        assertNull(o["phase"])
        assertEquals("ACTIVE", o.str("status"))

        val sid = newId()
        assertEquals(HttpStatusCode.OK, c.putSession(w.uid, sid, linkedSessionJson(sid, id, 1, w.squat, reps = 5, sets = 1)).status)
        val after = c.getInstance(w.uid, id).objOf()
        assertEquals("FINISHED", after.str("status"))
        assertNotNull(after.str("finishedAt"))
        assertNull(after["next"])
        assertEquals(1, after["weeksDone"]!!.jsonPrimitive.content.toInt())
        assertTrue(c.planOf(w.uid, id, 3).arrOf().isEmpty())
        // 사용자 정의 사본에 반영됐지만 템플릿(프로그램 행)은 그대로
        val stored = transaction { Programs.selectAll().where { Programs.id eq rowOf(id)[ProgramInstances.programId] }.single()[Programs.definition] }
        assertTrue(!stored.contains("durationWeeks"))
    }

    @Test
    fun next_program_starts_followup_with_carried_values_and_is_idempotent() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val target = program(w, "", name = "Next")
        val pid = program(w, "")
        val id = newId()
        val body = ""","durationWeeks":1,"onEnd":{"type":"NEXT_PROGRAM","programId":"$target"}"""
        assertEquals(HttpStatusCode.Created, c.start(w.uid, id, pid, body).status)

        val sid = newId()
        c.putSession(w.uid, sid, linkedSessionJson(sid, id, 1, w.squat, reps = 5, sets = 1, startedAt = "2026-11-03T01:00:00Z"))
        val done = c.getInstance(w.uid, id).objOf()
        assertEquals("FINISHED", done.str("status"))
        val nextId = done.str("nextInstanceId")
        assertNotNull(nextId)
        assertNull(done.str("nextError"))
        val follow = c.getInstance(w.uid, nextId).objOf()
        assertEquals("ACTIVE", follow.str("status"))
        assertEquals(id, follow.str("previousInstanceId"))
        // 시작일 = 마지막 회차 다음 날(Asia/Seoul 기준 11-03 → 11-04)
        assertEquals("2026-11-04", follow.str("startDate"))
        assertEquals(target.toString(), follow.str("programId"))
        // 끝난 인스턴스의 working(100 → 102.5)이 같은 종목 키로 넘어갔다
        assertEquals(102.5, follow.workingOf("squat"))
        assertEquals("SHIFT", follow.str("skipPolicy"))

        // 재생을 다시 해도(같은 세션 다시 저장, 조회) 두 번 만들지 않는다
        c.putSession(w.uid, sid, linkedSessionJson(sid, id, 1, w.squat, reps = 5, sets = 1, startedAt = "2026-11-03T01:00:00Z"))
        c.getInstance(w.uid, id)
        assertEquals(1, followUps(id).size)
        assertEquals(nextId, c.getInstance(w.uid, id).objOf().str("nextInstanceId"))
    }

    @Test
    fun next_program_with_carry_tm_false_uses_suggestions_and_reports_missing_values() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val target = program(w, "", name = "Next")
        val pid = program(w, "")
        val id = newId()
        c.start(w.uid, id, pid, ""","durationWeeks":1,"onEnd":{"type":"NEXT_PROGRAM","programId":"$target","carryTm":false}""")
        val sid = newId()
        c.putSession(w.uid, sid, linkedSessionJson(sid, id, 1, w.squat, reps = 5, sets = 1))
        val done = c.getInstance(w.uid, id).objOf()
        // 이어받지 않고, 방금 한 세트(무게 100 × 5회 → 추정 1RM)로 시작 제안을 채우지 못하면 nextError(제안은 90일 기록 기준이라 채워질 수도 있다)
        assertEquals("FINISHED", done.str("status"))
        val nextId = done.str("nextInstanceId")
        if (nextId == null) assertNotNull(done.str("nextError")) else assertNull(done.str("nextError"))
    }

    @Test
    fun next_program_without_a_target_finishes_and_reports_next_error() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val target = program(w, "", name = "Next")
        val pid = program(w, "")
        val id = newId()
        c.start(w.uid, id, pid, ""","durationWeeks":1,"onEnd":{"type":"NEXT_PROGRAM","programId":"$target"}""")
        // 시작 뒤에 대상 프로그램이 지워졌다
        transaction { Programs.update({ Programs.id eq target }) { it[deletedAt] = Times.now() } }
        val sid = newId()
        c.putSession(w.uid, sid, linkedSessionJson(sid, id, 1, w.squat, reps = 5, sets = 1))
        val done = c.getInstance(w.uid, id).objOf()
        assertEquals("FINISHED", done.str("status"))
        assertNull(done.str("nextInstanceId"))
        assertNotNull(done.str("nextError"))
        assertEquals(0, followUps(id).size)
    }

    @Test
    fun finishing_through_sync_push_and_reopening_when_the_session_is_deleted() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val target = program(w, "", name = "Next")
        val pid = program(w, "")
        val id = newId()
        c.start(w.uid, id, pid, ""","durationWeeks":1,"onEnd":{"type":"NEXT_PROGRAM","programId":"$target"}""")
        val sid = newId()
        val se = newId()
        val set0 = newId()
        val at = { n: Int -> "2026-11-02T03:00:%02dZ".format(n) }
        val res = c.push(
            w.uid,
            change("workout_session", sid, at = at(1), payload = """{"startedAt":"2026-11-02T01:00:00Z","tz":"Asia/Seoul","programInstanceId":"$id","planSeq":1,"planDayKey":"A","endedAt":"2026-11-02T02:00:00Z"}"""),
            change("session_exercise", se, at = at(2), parentId = sid, payload = """{"exerciseId":"${w.squat}","position":0,"liftKey":"squat","accessory":false}"""),
            change("workout_set", set0, at = at(3), parentId = se, payload = """{"position":0,"weightKg":100,"reps":5,"completedAt":"2026-11-02T01:10:00Z","plannedSetKey":"A.0.0","targetReps":5,"targetWeightKg":100,"isAmrap":false}"""),
        )
        assertEquals(HttpStatusCode.OK, res.status)
        var inst = c.getInstance(w.uid, id).objOf()
        assertEquals("FINISHED", inst.str("status"))
        assertEquals(1, followUps(id).size)

        // 세션을 지우면 끝이 취소돼 다시 진행 중이 되고, 이미 만든 이어진 인스턴스는 그대로(다시 끝나도 늘지 않는다)
        c.deleteSession(w.uid, sid)
        inst = c.getInstance(w.uid, id).objOf()
        assertEquals("ACTIVE", inst.str("status"))
        assertNull(inst.str("finishedAt"))
        assertEquals(1, followUps(id).size)
        val sid2 = newId()
        c.putSession(w.uid, sid2, linkedSessionJson(sid2, id, 1, w.squat, reps = 5, sets = 1))
        assertEquals("FINISHED", c.getInstance(w.uid, id).objOf().str("status"))
        assertEquals(1, followUps(id).size)
    }

    @Test
    fun start_validates_duration_weeks_and_on_end() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val plain = program(w, "")
        val phased = program(w, """"phases":[{"key":"p","name":"하나","weeks":2,"days":["A"]}],""")
        assertEquals("durationWeeks", errField(c.start(w.uid, newId(), plain, ""","durationWeeks":0""").objOf()))
        assertEquals("durationWeeks", errField(c.start(w.uid, newId(), plain, ""","durationWeeks":105""").objOf()))
        assertEquals("durationWeeks", errField(c.start(w.uid, newId(), phased, ""","durationWeeks":8""").objOf()))
        assertEquals("onEnd", errField(c.start(w.uid, newId(), plain, ""","onEnd":{"type":"FINISH"}""").objOf()))
        assertEquals("onEnd.programId", errField(c.start(w.uid, newId(), plain, ""","durationWeeks":4,"onEnd":{"type":"NEXT_PROGRAM","programId":"${newId()}"}""").objOf()))
        // phases 가 있는 정의에는 onEnd 만 바꿀 수 있다
        val ok = c.start(w.uid, newId(), phased, ""","onEnd":{"type":"FINISH"}""")
        assertEquals(HttpStatusCode.Created, ok.status)
        // 미리 계산도 같은 검증
        val pv = c.post("/v1/programs/$plain/preview") { auth(w.uid); jsonBody(); setBody("""{"working":{"squat":100},"durationWeeks":0}""") }
        assertEquals("durationWeeks", errField(pv.objOf()))
        val pv2 = c.post("/v1/programs/$plain/preview") { auth(w.uid); jsonBody(); setBody("""{"working":{"squat":100},"durationWeeks":2,"onEnd":{"type":"REPEAT"},"count":2}""") }
        assertEquals(HttpStatusCode.OK, pv2.status)
    }

    // ------------------------------------------------------------ 단계

    /** 단계마다 날 키가 다른 4주 16회 프로그램: 다른 단계끼리는 같은 요일을 써도 된다(instance-weekdays.md 1절 보강) */
    @Test
    fun phases_may_share_weekdays_across_phases_and_fixed_dates_follow_phase_changes() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val keys = listOf("A1", "B1", "A2", "B2", "A1D", "B1D", "A2D", "B2D")
        val pid = program(
            w, """"phases":[{"key":"build","name":"Build","weeks":3,"days":["A1","B1","A2","B2"]},{"key":"recover","name":"Recover","weeks":1,"days":["A1D","B1D","A2D","B2D"]}],""",
            rule = "",
            days = keys.joinToString(",", "[", "]") { """{"key":"$it","name":"$it","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":{"type":"WORKING"}}]}]}""" },
        )
        val wd = """"weekdays":{"A1":"MON","B1":"TUE","A2":"THU","B2":"FRI","A1D":"MON","B1D":"TUE","A2D":"THU","B2D":"FRI"}"""
        val pv = c.post("/v1/programs/$pid/preview") {
            auth(w.uid); jsonBody()
            setBody("""{"startDate":"2026-12-07","tz":"Asia/Seoul","skipPolicy":"FIXED_DATE","working":{"squat":100},"count":4,$wd}""")
        }
        assertEquals(HttpStatusCode.OK, pv.status)
        val rows = pv.objOf()["workouts"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("2026-12-07", "2026-12-08", "2026-12-10", "2026-12-11"), rows.map { it.str("scheduledDate") })

        // 같은 단계 안에서 겹치면 그대로 400
        val dup = c.post("/v1/programs/$pid/preview") {
            auth(w.uid); jsonBody()
            setBody("""{"working":{"squat":100},"weekdays":{"A1":"MON","B1":"MON","A2":"THU","B2":"FRI","A1D":"MON","B1D":"TUE","A2D":"THU","B2D":"FRI"}}""")
        }
        assertEquals(HttpStatusCode.BadRequest, dup.status)
        assertEquals("weekdays", errField(dup.objOf()))

        // 시작(SHIFT, 요일 없이) → 진행 중 인스턴스의 일정만 바꾼다: 무게·진행 상태는 그대로
        val id = newId()
        assertEquals(HttpStatusCode.Created, c.start(w.uid, id, pid).status)
        val before = c.getInstance(w.uid, id).objOf()["state"]
        val patched = c.patch("/v1/program-instances/$id") { auth(w.uid); jsonBody(); setBody("""{"skipPolicy":"FIXED_DATE",$wd}""") }
        assertEquals(HttpStatusCode.OK, patched.status)
        val after = patched.objOf()
        assertEquals("FIXED_DATE", after.str("skipPolicy"))
        assertEquals(before, after["state"])
        assertEquals("FRI", after["weekdays"]!!.jsonObject.str("B2D"))
    }

    @Test
    fun phased_instance_exposes_phase_totals_and_plan_phase_names() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = program(
            w, """"phases":[{"key":"hyp","name":"근비대","weeks":2,"days":["A","B"]},{"key":"str","name":"근력","weeks":1,"days":["B"]}],""",
            rule = "",
            days = """[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":{"type":"WORKING"}}]}]},
                       {"key":"B","name":"B","exercises":[{"lift":"squat","sets":[{"count":1,"reps":3,"load":{"type":"WORKING"}}]}]}]""",
        )
        val pv = c.post("/v1/programs/$pid/preview") { auth(w.uid); jsonBody(); setBody("""{"working":{"squat":100},"count":3}""") }
        val pvw = pv.objOf()["workouts"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("hyp", "hyp", "hyp"), pvw.map { it.str("phaseKey") })
        assertEquals("근비대", pvw[0].str("phaseName"))

        val id = newId()
        val o = c.start(w.uid, id, pid).objOf()
        val phase = o["phase"]!!.jsonObject
        assertEquals(0, phase["index"]!!.jsonPrimitive.content.toInt())
        assertEquals("hyp", phase.str("key"))
        assertEquals("근비대", phase.str("name"))
        assertEquals(1, phase["week"]!!.jsonPrimitive.content.toInt())
        assertEquals(2, phase["weeks"]!!.jsonPrimitive.content.toInt())
        assertEquals(2, phase["count"]!!.jsonPrimitive.content.toInt())
        assertEquals(3, o["totalWeeks"]!!.jsonPrimitive.content.toInt())
        assertEquals("hyp", o["next"]!!.jsonObject.str("phaseKey"))

        // 두 번째 단계로 넘어가면 phase 가 바뀐다(4회 = 근비대 2주)
        var seq = 1
        repeat(4) {
            val sid = newId()
            val plan = c.planOf(w.uid, id, 1).arrOf().single().jsonObject
            val day = plan.str("dayKey")!!
            c.putSession(w.uid, sid, linkedSessionJson(sid, id, seq, w.squat, dayKey = day, reps = if (day == "A") 5 else 3, sets = 1, startedAt = "2026-11-0${seq + 1}T01:00:00Z"))
            seq++
        }
        val after = c.getInstance(w.uid, id).objOf()
        assertEquals("str", after["phase"]!!.jsonObject.str("key"))
        assertEquals(2, after["weeksDone"]!!.jsonPrimitive.content.toInt())
        assertEquals("str", c.planOf(w.uid, id, 1).arrOf().single().jsonObject.str("phaseKey"))

        // 프로그램 목록(ProgramSummary)에 전체 주 수와 단계 수
        val list = c.get("/v1/programs") { auth(w.uid) }.arrOf().map { it.jsonObject }
        val mine = list.first { it.str("id") == pid.toString() }
        assertEquals(3, mine["totalWeeks"]!!.jsonPrimitive.content.toInt())
        assertEquals(2, mine["phaseCount"]!!.jsonPrimitive.content.toInt())
    }

    // ------------------------------------------------------------ RPE

    private fun rpeProgram(w: World) = program(
        w, "",
        sets = """{"count":1,"reps":5,"load":{"type":"RPE","rpe":8}},{"count":3,"reps":5,"load":{"type":"RPE","rpe":7}}""",
        rule = "",
    )

    private fun topSetSession(sid: String, instanceId: String, exerciseId: UUID, weight: Double, reps: Int, rpe: Double?): String {
        val rpeJson = if (rpe != null) ""","rpe":$rpe""" else ""
        val sets = (0..3).joinToString(",") { i ->
            val wgt = if (i == 0) weight else 90.0
            val r = if (i == 0) reps else 5
            val rp = if (i == 0) rpeJson else ""
            """{"id":"${newId()}","position":$i,"weightKg":$wgt,"reps":$r,"completedAt":"2026-11-02T01:10:00Z","plannedSetKey":"A.0.$i","targetReps":5,"isAmrap":false$rp}"""
        }
        return """{"id":"$sid","startedAt":"2026-11-02T01:00:00Z","tz":"Asia/Seoul","programInstanceId":"$instanceId","planSeq":1,"planDayKey":"A","endedAt":"2026-11-02T02:00:00Z",
          "exercises":[{"id":"${newId()}","exerciseId":"$exerciseId","position":0,"liftKey":"squat","accessory":false,"sets":[$sets]}]}"""
    }

    @Test
    fun rpe_program_requires_e1rm_previews_target_rpe_and_updates_e1rm_from_the_top_set() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = rpeProgram(w)
        // e1rm 이 없으면 400
        assertEquals("e1rm.squat", errField(c.start(w.uid, newId(), pid, "", values = """"working":{}""").objOf()))
        val pv = c.post("/v1/programs/$pid/preview") { auth(w.uid); jsonBody(); setBody("""{"e1rm":{"squat":140}}""") }
        assertEquals(HttpStatusCode.OK, pv.status)
        val pvo = pv.objOf()
        assertEquals(140.0, pvo["inputs"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        val sets = pvo["workouts"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray.map { it.jsonObject }
        assertEquals(8.0, sets[0]["targetRpe"]!!.jsonPrimitive.content.toDouble())
        assertEquals(7.0, sets[1]["targetRpe"]!!.jsonPrimitive.content.toDouble())
        assertEquals(112.5, sets[0]["targetWeightKg"]!!.jsonPrimitive.content.toDouble())

        val id = newId()
        val o = c.start(w.uid, id, pid, "", values = """"e1rm":{"squat":140}""").objOf()
        assertEquals(140.0, o["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())

        // 탑 세트 112.5kg × 5회가 RPE 9 → 112.5 / 0.837 = 134.4 → 134.5, 다음 탑 세트 134.5 × 0.811 = 109.1 → 110
        val sid = newId()
        assertEquals(HttpStatusCode.OK, c.putSession(w.uid, sid, topSetSession(sid, id, w.squat, 112.5, 5, 9.0)).status)
        val after = c.getInstance(w.uid, id).objOf()
        assertEquals(134.5, after["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        val nextTop = after["next"]!!.jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(110.0, nextTop["targetWeightKg"]!!.jsonPrimitive.content.toDouble())

        // 기록 RPE 가 없으면 목표 RPE(8) 로: 112.5 / 0.811 = 138.7 → 138.5, 세션을 다시 저장해도 같은 결과(재생)
        c.putSession(w.uid, sid, topSetSession(sid, id, w.squat, 112.5, 5, null))
        assertEquals(138.5, c.getInstance(w.uid, id).objOf()["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())

        // 조정: PATCH adjust.e1rm
        val patched = c.patchInstance(w.uid, id, """{"adjust":{"e1rm":{"squat":150}}}""")
        assertEquals(HttpStatusCode.OK, patched.status)
        assertEquals(150.0, patched.objOf()["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        assertEquals("adjust.e1rm.bench", errField(c.patchInstance(w.uid, id, """{"adjust":{"e1rm":{"bench":100}}}""").objOf()))
    }

    @Test
    fun suggest_lists_e1rm_needs_for_rpe_programs() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = rpeProgram(w)
        val items = c.get("/v1/programs/$pid/suggest") { auth(w.uid) }.arrOf().map { it.jsonObject }
        assertEquals(listOf("squat"), items.map { it.str("key") })
        assertEquals("E1RM", items.single().str("needs"))
    }

    @Test
    fun definition_replace_accepts_e1rm_for_new_rpe_keys() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val plain = program(w, "")
        val rpe = rpeProgram(w)
        val id = newId()
        c.start(w.uid, id, plain)
        val def = AppJson.parseToJsonElement(transaction { Programs.selectAll().where { Programs.id eq rpe }.single()[Programs.definition] })
        val bad = c.put("/v1/program-instances/$id/definition") { auth(w.uid); jsonBody(); setBody("""{"definition":$def}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        val ok = c.put("/v1/program-instances/$id/definition") { auth(w.uid); jsonBody(); setBody("""{"definition":$def,"e1rm":{"squat":140}}""") }
        assertEquals(HttpStatusCode.OK, ok.status)
        assertEquals(140.0, ok.objOf()["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
    }

    // ------------------------------------------------------------ 가져오기(startPrograms)·새 템플릿

    @Test
    fun import_start_programs_takes_e1rm_duration_and_on_end_and_asks_for_missing_e1rm() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val iid = newId()
        fun imp(extra: String, resolutions: String = "") = kotlinx.coroutines.runBlocking {
            c.post("/v1/imports") {
                auth(uid); jsonBody()
                setBody("""{"bundle":{"schemaVersion":1,"startPrograms":[{"id":"$iid","program":{"templateKey":"rpe-upper-lower-4day"},"startDate":"2026-11-02"$extra}]}$resolutions}""")
            }
        }
        // e1rm 이 없으면 INSTANCE_NEEDS_VALUE 와 e1rm 키 제안
        val none = imp("")
        assertEquals(HttpStatusCode.Conflict, none.status)
        val conflict = none.objOf()["conflicts"]!!.jsonArray.single().jsonObject
        assertEquals(setOf("squat", "bench", "deadlift", "ohp"), conflict["suggested"]!!.jsonObject["e1rm"]!!.jsonObject.keys)
        // 보조의 시작 무게는 첫 운동에서 정하는 키라 e1rm 만 주면 된다
        val e1rm = ""","e1rm":{"squat":140,"bench":100,"deadlift":180,"ohp":60},"durationWeeks":8,"onEnd":{"type":"FINISH"}"""
        assertEquals(HttpStatusCode.Created, imp(e1rm).status)
        val inst = c.getInstance(uid, iid).objOf()
        assertEquals(8, inst["totalWeeks"]!!.jsonPrimitive.content.toInt())
        assertEquals(140.0, inst["state"]!!.jsonObject["e1rm"]!!.jsonObject["squat"]!!.jsonPrimitive.content.toDouble())
        val top = inst["next"]!!.jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(8.0, top["targetRpe"]!!.jsonPrimitive.content.toDouble())
    }

    @Test
    fun import_rejects_duration_weeks_on_a_phased_template() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val r = c.post("/v1/imports") {
            auth(uid); jsonBody()
            setBody("""{"bundle":{"schemaVersion":1,"startPrograms":[{"program":{"templateKey":"block-periodization-12week"},"startDate":"2026-11-02","durationWeeks":6}]}}""")
        }
        assertEquals(HttpStatusCode.BadRequest, r.status)
    }

    @Test
    fun new_templates_are_listed_with_totals_and_requirements() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val list = c.get("/v1/programs?source=TEMPLATE") { auth(uid) }.arrOf().map { it.jsonObject }
        val block = list.first { it.str("templateKey") == "block-periodization-12week" }
        assertEquals("019b76da-5000-7000-8000-000000000015", block.str("id"))
        assertEquals(12, block["totalWeeks"]!!.jsonPrimitive.content.toInt())
        assertEquals(4, block["phaseCount"]!!.jsonPrimitive.content.toInt())
        val rpe = list.first { it.str("templateKey") == "rpe-upper-lower-4day" }
        assertEquals("019b76da-5000-7000-8000-000000000016", rpe.str("id"))
        assertNull(rpe["totalWeeks"])
        // 블록 주기화: TM 4개만 필요하다(보조는 첫 운동에서 정함)
        val items = c.get("/v1/programs/${block.str("id")}/suggest") { auth(uid) }.arrOf().map { it.jsonObject }
        assertEquals(setOf("squat", "bench", "deadlift", "ohp"), items.filter { it["optional"] == null }.map { it.str("key") }.toSet())
    }
}
