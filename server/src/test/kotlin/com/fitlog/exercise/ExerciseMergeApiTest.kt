package com.fitlog.exercise

import com.fitlog.analysis.AnalysisGoalsTable
import com.fitlog.core.ChangeSeq
import com.fitlog.core.ExerciseAliases
import com.fitlog.core.ExerciseMerges
import com.fitlog.core.Exercises
import com.fitlog.core.GymMachineExercises
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramRevisions
import com.fitlog.core.Programs
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.session.arr
import com.fitlog.session.change
import com.fitlog.session.exJson
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.pull
import com.fitlog.session.push
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.LocalDate
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage5-merge.md 7절 서버 행 */
class ExerciseMergeApiTest {
    private fun mkEx(owner: UUID?, type: String, name: String): UUID {
        val id = Ids.newId()
        transaction {
            Exercises.insert {
                it[Exercises.id] = id; it[ownerId] = owner; it[nameKo] = name; it[Exercises.type] = type
                it[primaryMuscle] = "LATS"; it[secondaryMuscles] = emptyList()
                it[createdAt] = Times.now(); it[updatedAt] = Times.now(); it[serverSeq] = ChangeSeq.next
            }
        }
        return id
    }

    private class Seed(
        val uid: UUID, val from: UUID, val into: UUID, val other: UUID, val sessionIds: List<String>, val machineId: UUID, val locId: String,
        val programId: UUID, val instanceId: UUID, val scheduledId: UUID, val oneRmIds: List<UUID>, val goalId: UUID,
    )

    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content

    /** 원본 기록 [n]세션·세션당 3세트, 1RM 2, 프로그램 1(+인스턴스), 예정 1, 설정 맵, 목표, 기구 연결 */
    private suspend fun HttpClient.seed(sessionsN: Int = 23): Seed {
        val uid = createUser()
        val from = mkEx(uid, "MACHINE", "MAG 그립 랫풀다운")
        val into = mkEx(null, "MACHINE", "랫풀다운-${UUID.randomUUID().toString().take(6)}")
        val other = mkEx(uid, "MACHINE", "다른 종목")
        val ids = (1..sessionsN).map { d ->
            val sid = newId()
            val day = "2026-10-%02d".format(d.coerceAtMost(28)) // 날짜는 겹쳐도 상관없다
            val body = sessionJson(
                id = sid, startedAt = "${day}T10:00:00Z", endedAt = "${day}T11:00:00Z",
                exercises = listOf(exJson(exerciseId = from, sets = listOf(setJson(), setJson(position = 1), setJson(position = 2)))),
            )
            assertEquals(HttpStatusCode.OK, putSession(uid, sid, body).status)
            sid
        }
        val loc = post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"짐박스","machines":[{"name":"기존 기구","exerciseIds":["$from"]}]}""") }
        assertEquals(HttpStatusCode.Created, loc.status, loc.bodyAsText())
        val locJson = obj(loc.bodyAsText())
        val machineId = UUID.fromString(locJson["machines"]!!.jsonArray[0].jsonObject.s("id"))
        val prog = Ids.newId(); val inst = Ids.newId(); val sch = Ids.newId(); val goal = Ids.newId()
        val ones = listOf(Ids.newId(), Ids.newId())
        val defJson = """{"name":"p","lifts":{"squat":{"exercise":{"id":"$from"}},"row":{"exercise":{"id":"$other"}}}}"""
        transaction {
            Programs.insert {
                it[id] = prog; it[ownerId] = uid; it[name] = "내 프로그램"; it[definition] = defJson; it[sourceCol] = "USER"
                it[createdAt] = Times.now(); it[updatedAt] = Times.now()
            }
            ProgramInstances.insert {
                it[id] = inst; it[userId] = uid; it[programId] = prog; it[definition] = defJson; it[status] = "ACTIVE"; it[skipPolicy] = "SHIFT"
                it[startDate] = LocalDate.of(2026, 10, 1); it[tz] = "Asia/Seoul"; it[initialState] = "{}"; it[state] = "{}"; it[stateSeq] = 0
                it[createdAt] = Times.now(); it[updatedAt] = Times.now()
            }
            ScheduledWorkouts.insert {
                it[id] = sch; it[userId] = uid; it[plannedDate] = LocalDate.of(2026, 12, 20); it[title] = "예정"
                it[items] = """[{"exerciseId":"$from","sets":[]},{"exerciseId":"$other","sets":[]}]"""; it[sourceCol] = "APP"
                it[createdAt] = Times.now(); it[updatedAt] = Times.now(); it[serverSeq] = ChangeSeq.next
            }
            ones.forEachIndexed { i, oid ->
                OneRmMeasurements.insert {
                    it[id] = oid; it[userId] = uid; it[exerciseId] = from; it[weightKg] = BigDecimal("100.00").add(BigDecimal(i))
                    it[measuredAt] = Times.now(); it[createdAt] = Times.now(); it[updatedAt] = Times.now(); it[serverSeq] = ChangeSeq.next
                }
            }
            AnalysisGoalsTable.insert {
                it[id] = goal; it[userId] = uid; it[type] = "EXERCISE"; it[exerciseId] = from; it[targetKg] = BigDecimal("120.00")
                it[createdAt] = Times.now(); it[updatedAt] = Times.now()
            }
            UserSettingsTable.insert {
                it[userId] = uid; it[weightUnit] = "KG"; it[defaultRestSec] = 120; it[keepScreenOn] = true; it[rpeInputEnabled] = true
                it[exerciseUnits] = """{"$from":"LB"}"""
                it[exerciseWeightSteps] = """{"$from":{"mode":"STEP","step":5},"$into":{"mode":"STEP","step":2}}"""
                it[lastMachine] = """{"${locJson.s("id")}":{"$from":"$machineId"}}"""
                it[updatedAt] = Times.now()
            }
        }
        return Seed(uid, from, into, other, ids, machineId, locJson.s("id"), prog, inst, sch, ones, goal)
    }

    private suspend fun HttpClient.merge(sd: Seed, machine: String? = null): io.ktor.client.statement.HttpResponse =
        post("/v1/exercises/${sd.from}/merge") {
            auth(sd.uid); jsonBody()
            setBody("""{"intoExerciseId":"${sd.into}"${machine?.let { ""","machine":$it""" } ?: ""}}""")
        }

    private fun exerciseIdsOf(sd: Seed) = transaction {
        seOf(sd).map { it[SessionExercises.exerciseId] }
    }

    private fun seOf(sd: Seed) = SessionExercises.selectAll().where { SessionExercises.sessionId inList sd.sessionIds.map(UUID::fromString) }

    @Test
    fun merge_moves_everything_and_undo_restores() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val sd = c.seed()
        // 미리보기는 DB 를 바꾸지 않는다
        val pv = c.post("/v1/exercises/${sd.from}/merge/preview") { auth(sd.uid); jsonBody(); setBody("""{"intoExerciseId":"${sd.into}"}""") }
        assertEquals(HttpStatusCode.OK, pv.status, pv.bodyAsText())
        val pvc = obj(pv.bodyAsText())["counts"]!!.jsonObject
        assertEquals(23, pvc["sessions"]!!.jsonPrimitive.int)
        assertEquals(69, pvc["sets"]!!.jsonPrimitive.int)
        assertTrue(exerciseIdsOf(sd).all { it == sd.from })
        assertNull(transaction { Exercises.selectAll().where { Exercises.id eq sd.from }.single()[Exercises.mergedIntoId] })
        assertEquals(0, transaction { ExerciseMerges.selectAll().where { ExerciseMerges.userId eq sd.uid }.count() }.toInt())

        val r = c.merge(sd)
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val m = obj(r.bodyAsText())
        assertEquals("DONE", m.s("status"))
        assertEquals(sd.from.toString(), m["from"]!!.jsonObject.s("id"))
        assertEquals(sd.into.toString(), m["into"]!!.jsonObject.s("id"))
        val cn = m["counts"]!!.jsonObject
        assertEquals(listOf(23, 69, 2, 1, 1, 1), listOf("sessions", "sets", "oneRms", "programs", "scheduled", "machines").map { cn[it]!!.jsonPrimitive.int })
        assertNotNull(m["undoUntil"])
        val mid = UUID.fromString(m.s("id"))

        // 전부 대상 id, 원본 숨김, 별칭
        assertTrue(exerciseIdsOf(sd).all { it == sd.into })
        transaction {
            val f = Exercises.selectAll().where { Exercises.id eq sd.from }.single()
            assertEquals(sd.into, f[Exercises.mergedIntoId]); assertNotNull(f[Exercises.deletedAt])
            assertTrue(ExerciseAliases.selectAll().where { (ExerciseAliases.exerciseId eq sd.into) and (ExerciseAliases.name eq "MAG 그립 랫풀다운") }.any())
            assertTrue(OneRmMeasurements.selectAll().where { OneRmMeasurements.userId eq sd.uid }.all { it[OneRmMeasurements.exerciseId] == sd.into })
            val def = Programs.selectAll().where { Programs.id eq sd.programId }.single()
            assertTrue(def[Programs.definition].contains(sd.into.toString()) && !def[Programs.definition].contains(sd.from.toString()))
            assertTrue(def[Programs.definition].contains(sd.other.toString()))
            val rev = ProgramRevisions.selectAll().where { ProgramRevisions.programId eq sd.programId }.maxByOrNull { it[ProgramRevisions.revision] }!!
            assertEquals("SYSTEM", rev[ProgramRevisions.actor]); assertEquals("종목 합치기", rev[ProgramRevisions.reason])
            assertTrue(ProgramInstances.selectAll().where { ProgramInstances.id eq sd.instanceId }.single()[ProgramInstances.definition].contains(sd.into.toString()))
            val sch = ScheduledWorkouts.selectAll().where { ScheduledWorkouts.id eq sd.scheduledId }.single()[ScheduledWorkouts.items]
            assertTrue(sch.contains(sd.into.toString()) && !sch.contains(sd.from.toString()))
            assertEquals(sd.into, AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.id eq sd.goalId }.single()[AnalysisGoalsTable.exerciseId])
            assertTrue(GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq sd.machineId) and (GymMachineExercises.exerciseId eq sd.into) }.any())
            assertFalse(GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq sd.machineId) and (GymMachineExercises.exerciseId eq sd.from) }.any())
            // 설정 맵: 원본 키 → 대상 키(대상 값 있으면 대상 유지)
            val st = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq sd.uid }.single()
            val units = obj(st[UserSettingsTable.exerciseUnits]); assertEquals("LB", units.s("${sd.into}")); assertNull(units["${sd.from}"])
            val steps = obj(st[UserSettingsTable.exerciseWeightSteps]); assertEquals(2, steps["${sd.into}"]!!.jsonObject["step"]!!.jsonPrimitive.int); assertNull(steps["${sd.from}"])
            val lm = obj(st[UserSettingsTable.lastMachine])[sd.locId]!!.jsonObject; assertEquals(sd.machineId.toString(), lm.s("${sd.into}")); assertNull(lm["${sd.from}"])
        }
        // 목록
        val list = c.get("/v1/exercise-merges?status=DONE") { auth(sd.uid) }.arr()
        assertEquals(1, list.size)

        // 되돌리기
        val u = c.post("/v1/exercise-merges/$mid/undo") { auth(sd.uid) }
        assertEquals(HttpStatusCode.OK, u.status, u.bodyAsText())
        val uo = obj(u.bodyAsText())
        assertEquals("UNDONE", uo.s("status")); assertEquals(0, uo["skipped"]!!.jsonPrimitive.int)
        assertTrue(exerciseIdsOf(sd).all { it == sd.from })
        transaction {
            val f = Exercises.selectAll().where { Exercises.id eq sd.from }.single()
            assertNull(f[Exercises.mergedIntoId]); assertNull(f[Exercises.deletedAt])
            assertFalse(ExerciseAliases.selectAll().where { ExerciseAliases.userId eq sd.uid }.any())
            assertTrue(OneRmMeasurements.selectAll().where { OneRmMeasurements.userId eq sd.uid }.all { it[OneRmMeasurements.exerciseId] == sd.from })
            assertTrue(Programs.selectAll().where { Programs.id eq sd.programId }.single()[Programs.definition].contains(sd.from.toString()))
            assertTrue(ProgramInstances.selectAll().where { ProgramInstances.id eq sd.instanceId }.single()[ProgramInstances.definition].contains(sd.from.toString()))
            assertTrue(ScheduledWorkouts.selectAll().where { ScheduledWorkouts.id eq sd.scheduledId }.single()[ScheduledWorkouts.items].contains(sd.from.toString()))
            assertEquals(sd.from, AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.id eq sd.goalId }.single()[AnalysisGoalsTable.exerciseId])
            assertTrue(GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq sd.machineId) and (GymMachineExercises.exerciseId eq sd.from) }.any())
            assertFalse(GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq sd.machineId) and (GymMachineExercises.exerciseId eq sd.into) }.any())
            val st = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq sd.uid }.single()
            assertEquals("LB", obj(st[UserSettingsTable.exerciseUnits]).s("${sd.from}")); assertNull(obj(st[UserSettingsTable.exerciseUnits])["${sd.into}"])
            assertEquals(5, obj(st[UserSettingsTable.exerciseWeightSteps])["${sd.from}"]!!.jsonObject["step"]!!.jsonPrimitive.int)
            assertEquals(2, obj(st[UserSettingsTable.exerciseWeightSteps])["${sd.into}"]!!.jsonObject["step"]!!.jsonPrimitive.int)
            assertEquals(sd.machineId.toString(), obj(st[UserSettingsTable.lastMachine])[sd.locId]!!.jsonObject.s("${sd.from}"))
        }
        // 이미 되돌린 것은 다시 못 되돌림
        assertEquals(HttpStatusCode.Conflict, c.post("/v1/exercise-merges/$mid/undo") { auth(sd.uid) }.status)
    }

    @Test
    fun machine_name_creates_machine_and_links() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val sd = c.seed(2)
        val r = c.merge(sd, """{"locationId":"${sd.locId}","name":"MAG 그립 머신"}""")
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val m = obj(r.bodyAsText())
        val mach = m["machine"]!!.jsonObject
        assertEquals("MAG 그립 머신", mach.s("name"))
        val mid = UUID.fromString(mach.s("id"))
        transaction {
            assertTrue(GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq mid) and (GymMachineExercises.exerciseId eq sd.into) }.any())
            val rows = seOf(sd).toList()
            assertTrue(rows.all { it[SessionExercises.machineId] == mid && it[SessionExercises.machineName] == "MAG 그립 머신" })
        }
        // 되돌리면 기록이 없는 만든 기구는 소프트 삭제
        val u = c.post("/v1/exercise-merges/${m.s("id")}/undo") { auth(sd.uid) }
        assertEquals(HttpStatusCode.OK, u.status, u.bodyAsText())
        transaction {
            assertNotNull(GymMachines.selectAll().where { GymMachines.id eq mid }.single()[GymMachines.deletedAt])
            assertTrue(seOf(sd).all { it[SessionExercises.machineId] == null })
        }
    }

    @Test
    fun rules_builtin_source_type_mismatch_and_in_progress() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val builtin = mkEx(null, "MACHINE", "기본 종목")
        val mine = mkEx(uid, "MACHINE", "내 종목")
        val barbell = mkEx(uid, "BARBELL", "내 바벨")
        val dumbbell = mkEx(null, "DUMBBELL", "기본 덤벨")
        suspend fun post0(from: UUID, into: UUID) = c.post("/v1/exercises/$from/merge") { auth(uid); jsonBody(); setBody("""{"intoExerciseId":"$into"}""") }
        assertEquals(HttpStatusCode.BadRequest, post0(builtin, mine).status)
        assertEquals(HttpStatusCode.BadRequest, post0(mine, mine).status)
        val tm = post0(barbell, dumbbell)
        assertEquals(HttpStatusCode.BadRequest, tm.status); assertEquals("TYPE_MISMATCH", obj(tm.bodyAsText())["error"]!!.jsonObject.s("code"))
        // MACHINE 이면 다른 종류여도 허용
        val ok = mkEx(uid, "MACHINE", "머신 원본")
        assertEquals(HttpStatusCode.OK, post0(ok, dumbbell).status)
        // 운동 중(끝나지 않은 세션)
        val sid = newId()
        assertEquals(HttpStatusCode.OK, c.putSession(uid, sid, sessionJson(id = sid, endedAt = null, exercises = listOf(exJson(exerciseId = mine, sets = listOf(setJson()))))).status)
        val busy = post0(mine, builtin)
        assertEquals(HttpStatusCode.Conflict, busy.status); assertEquals("SESSION_IN_PROGRESS", obj(busy.bodyAsText())["error"]!!.jsonObject.s("code"))
    }

    @Test
    fun undo_skips_rows_changed_after_merge_and_expires_after_30_days() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val sd = c.seed(3)
        val m = obj(c.merge(sd).bodyAsText())
        val other = mkEx(sd.uid, "MACHINE", "제3 종목")
        // 합친 뒤 세션 하나의 종목을 직접 바꿈
        val changed = transaction {
            val row = seOf(sd).first()
            SessionExercises.update({ SessionExercises.id eq row[SessionExercises.id] }) { it[exerciseId] = other }
            row[SessionExercises.id]
        }
        val u = c.post("/v1/exercise-merges/${m.s("id")}/undo") { auth(sd.uid) }
        assertEquals(HttpStatusCode.OK, u.status, u.bodyAsText())
        assertEquals(1, obj(u.bodyAsText())["skipped"]!!.jsonPrimitive.int)
        transaction {
            val rows = seOf(sd).toList()
            assertEquals(other, rows.single { it[SessionExercises.id] == changed }[SessionExercises.exerciseId])
            assertTrue(rows.filter { it[SessionExercises.id] != changed }.all { it[SessionExercises.exerciseId] == sd.from })
        }
        // 31일
        val sd2 = c.seed(1)
        val m2 = obj(c.merge(sd2).bodyAsText())
        transaction { ExerciseMerges.update({ ExerciseMerges.id eq UUID.fromString(m2.s("id")) }) { it[undoUntil] = Times.now().minusSeconds(24 * 3600) } }
        val gone = c.post("/v1/exercise-merges/${m2.s("id")}/undo") { auth(sd2.uid) }
        assertEquals(HttpStatusCode.Gone, gone.status, gone.bodyAsText())
    }

    @Test
    fun sync_push_with_old_id_is_remapped_and_pull_has_mergedIntoId() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val sd = c.seed(1)
        val since = obj(c.pull(sd.uid, 0).bodyAsText())["nextSince"]!!.jsonPrimitive.content.toLong()
        assertEquals(HttpStatusCode.OK, c.merge(sd).status)
        val pl = obj(c.pull(sd.uid, since).bodyAsText())["changes"]!!.jsonArray.map { it.jsonObject }
        val ex = pl.single { it.s("entity") == "exercise" && it.s("id") == sd.from.toString() }
        assertEquals("DELETE", ex.s("op"))
        assertEquals(sd.into.toString(), ex["payload"]!!.jsonObject.s("mergedIntoId"))
        assertTrue(pl.any { it.s("entity") == "session_exercise" && it["payload"]!!.jsonObject.s("exerciseId") == sd.into.toString() })
        // 오프라인 폰: 옛 종목 id 로 세션 종목·1RM 을 push
        val sid = newId(); val seId = newId(); val oneId = newId()
        val at = "2026-12-01T00:00:00Z"
        val res = obj(
            c.push(
                sd.uid,
                change("workout_session", sid, at = at, payload = """{"startedAt":"2026-11-30T10:00:00Z","endedAt":"2026-11-30T11:00:00Z","tz":"Asia/Seoul"}"""),
                change("session_exercise", seId, at = at, parentId = sid, payload = """{"exerciseId":"${sd.from}","position":0}"""),
                change("one_rm_measurement", oneId, at = at, payload = """{"exerciseId":"${sd.from}","weightKg":130,"measuredAt":"2026-11-30T10:00:00Z"}"""),
            ).bodyAsText(),
        )["results"]!!.jsonArray.map { it.jsonObject }
        assertTrue(res.all { it.s("status") == "applied" }, res.toString())
        assertEquals(sd.into.toString(), res[1].s("exerciseId")); assertEquals(sd.into.toString(), res[2].s("exerciseId"))
        transaction {
            assertEquals(sd.into, SessionExercises.selectAll().where { SessionExercises.id eq UUID.fromString(seId) }.single()[SessionExercises.exerciseId])
            assertEquals(sd.into, OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq UUID.fromString(oneId) }.single()[OneRmMeasurements.exerciseId])
        }
    }

    @Test
    fun setting_maps_keep_target_value_and_search_finds_alias() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val sd = c.seed(1)
        assertEquals(HttpStatusCode.OK, c.merge(sd).status)
        val found = c.get("/v1/exercises?q=MAG") { auth(sd.uid) }.arr().map { it.jsonObject.s("id") }
        assertTrue(sd.into.toString() in found)
        assertFalse(sd.from.toString() in c.get("/v1/exercises") { auth(sd.uid) }.arr().map { it.jsonObject.s("id") })
        // 승인 대기 중이 아닌 요청 승인은 409
        val id = obj(c.get("/v1/exercise-merges") { auth(sd.uid) }.bodyAsText().let { "{\"a\":$it}" })["a"]!!.jsonArray[0].jsonObject.s("id")
        assertEquals(HttpStatusCode.Conflict, c.post("/v1/exercise-merges/$id/approve") { auth(sd.uid) }.status)
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/exercise-merges?status=BAD") { auth(sd.uid) }.status)
    }
}
