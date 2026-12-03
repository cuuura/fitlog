package com.fitlog.session

import com.fitlog.account.Patch
import com.fitlog.core.ApiException
import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachines
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.lockUser
import com.fitlog.engine.ProgramCalculator
import com.fitlog.location.ratioBook
import com.fitlog.location.rememberLastMachines
import com.fitlog.program.instance.replayInstances
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

/*
 * contracts/v1.2/session-edit.md: 이미 저장된 세션의 장소·기구·세트 값을 제자리에서 고친다(MCP edit_sessions 가 쓰고, REST 도 재사용할 수 있다).
 * 세션·세션 종목·세트 id, 시각, 메모, 프로그램 연결은 그대로 두고 바뀐 행만 UPDATE(updated_at·server_seq 갱신 → 동기화 pull 로 앱에 반영).
 */

internal class ExerciseEdit(val sessionExerciseId: UUID, val machine: Patch<UUID>, val note: Patch<String>)

internal class SetEdit(
    val setId: UUID,
    val weightKg: Patch<Double> = Patch.absent(), val addedWeightKg: Patch<Double> = Patch.absent(),
    val reps: Patch<Int> = Patch.absent(), val rpe: Patch<Double> = Patch.absent(), val rir: Patch<Int> = Patch.absent(),
    val isWarmup: Patch<Boolean> = Patch.absent(), val note: Patch<String> = Patch.absent(),
)

internal class SessionEditOp(val sessionId: UUID, val location: Patch<UUID>, val exercises: List<ExerciseEdit>, val sets: List<SetEdit>)

internal class BulkEdit(val sessionIds: List<UUID>, val location: Patch<UUID>, val machines: List<Pair<UUID, UUID?>>)

internal class SessionEditRequest(val dryRun: Boolean, val edits: List<SessionEditOp>, val bulk: BulkEdit?)

internal class EditChange(
    val sessionId: UUID, val startedAt: Instant, val field: String, val sessionExerciseId: UUID? = null, val setId: UUID? = null,
    val exercise: String? = null, val before: JsonElement, val after: JsonElement,
)

internal class EditError(val path: String, val message: String)

internal class SessionEditResult(
    val status: String,
    val changes: List<EditChange>,
    val sessions: Int, val exercises: Int, val sets: Int,
    val noChangeReasons: List<Pair<UUID, String>>,
    val programInstanceIds: List<UUID>,
    val errors: List<EditError>,
    val warnings: List<Pair<UUID, String>>,
)

private class H<T>(val orig: T, var cur: T)

private class ExState(
    val id: UUID, val exerciseId: UUID, val exerciseName: String, val type: String,
    val note: H<String?>, val machineId: H<UUID?>, val machineName: H<String?>, val machineRatio: H<Double?>,
)

private class SetState(val seId: UUID, val orig: WorkoutSet, var cur: WorkoutSet)

private class SessState(
    val id: UUID, val startedAt: Instant, val programInstanceId: UUID?, val location: H<UUID?>,
    val exercises: LinkedHashMap<UUID, ExState>, val sets: LinkedHashMap<UUID, SetState>,
) {
    val notes = mutableListOf<String>()
    var touched = false
}

private fun jv(x: Any?): JsonElement = when (x) {
    null -> JsonNull
    is JsonElement -> x
    is Boolean -> JsonPrimitive(x)
    is Number -> JsonPrimitive(x)
    else -> JsonPrimitive(x.toString())
}

private fun bd(v: Double): BigDecimal = BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP)

/** 호출자는 이 함수를 dbQuery 트랜잭션 안에서 부른다. 검증 실패가 하나라도 있으면 아무것도 쓰지 않고 INVALID */
internal fun Transaction.editSessions(userId: UUID, req: SessionEditRequest, engine: ProgramCalculator): SessionEditResult {
    if (!req.dryRun) lockUser(userId)
    val errors = mutableListOf<EditError>()
    val states = LinkedHashMap<UUID, SessState>()
    val machineCache = HashMap<UUID, ResultRow?>()

    fun liveMachine(id: UUID): ResultRow? = machineCache.getOrPut(id) {
        GymMachines.selectAll().where { (GymMachines.id eq id) and (GymMachines.userId eq userId) and GymMachines.deletedAt.isNull() }.singleOrNull()
    }

    fun load(sessionId: UUID, path: String): SessState? {
        states[sessionId]?.let { return it }
        val s = WorkoutSessions.selectAll().where {
            (WorkoutSessions.id eq sessionId) and (WorkoutSessions.userId eq userId) and WorkoutSessions.deletedAt.isNull()
        }.singleOrNull()
        if (s == null) { errors += EditError(path, "session not found"); return null }
        val ses = SessionExercises.selectAll().where { (SessionExercises.sessionId eq sessionId) and SessionExercises.deletedAt.isNull() }
            .orderBy(SessionExercises.position to SortOrder.ASC, SessionExercises.id to SortOrder.ASC).toList()
        val exIds = ses.map { it[SessionExercises.exerciseId] }.distinct()
        val exRows = if (exIds.isEmpty()) emptyMap() else Exercises.selectAll().where { Exercises.id inList exIds }.associateBy { it[Exercises.id] }
        val exMap = LinkedHashMap<UUID, ExState>()
        for (r in ses) {
            val er = exRows[r[SessionExercises.exerciseId]]
            val ratio = r[SessionExercises.machineRatio]?.toDouble()
            exMap[r[SessionExercises.id]] = ExState(
                r[SessionExercises.id], r[SessionExercises.exerciseId], er?.get(Exercises.nameKo) ?: "", er?.get(Exercises.type) ?: "",
                H(r[SessionExercises.note], r[SessionExercises.note]),
                H(r[SessionExercises.machineId], r[SessionExercises.machineId]),
                H(r[SessionExercises.machineName], r[SessionExercises.machineName]),
                H(ratio, ratio),
            )
        }
        val setMap = LinkedHashMap<UUID, SetState>()
        if (exMap.isNotEmpty()) {
            WorkoutSets.selectAll().where { (WorkoutSets.sessionExerciseId inList exMap.keys.toList()) and WorkoutSets.deletedAt.isNull() }
                .orderBy(WorkoutSets.position to SortOrder.ASC, WorkoutSets.id to SortOrder.ASC)
                .forEach { setMap[it[WorkoutSets.id]] = SetState(it[WorkoutSets.sessionExerciseId], it.toWorkoutSet(), it.toWorkoutSet()) }
        }
        val loc = s[WorkoutSessions.locationId]
        val st = SessState(sessionId, s[WorkoutSessions.startedAt], s[WorkoutSessions.programInstanceId], H(loc, loc), exMap, setMap)
        states[sessionId] = st
        return st
    }

    fun setLocation(st: SessState, loc: UUID?, path: String) {
        if (loc != null) {
            val ok = GymLocations.selectAll().where { (GymLocations.id eq loc) and (GymLocations.userId eq userId) and GymLocations.deletedAt.isNull() }.any()
            if (!ok) { errors += EditError(path, "unknown location"); return }
        }
        st.location.cur = loc
    }

    fun setMachine(st: SessState, ex: ExState, machineId: UUID?, path: String) {
        if (machineId == null) {
            ex.machineId.cur = null; ex.machineName.cur = null; ex.machineRatio.cur = null
            return
        }
        val m = liveMachine(machineId)
        if (m == null) { errors += EditError(path, "unknown machine"); return }
        val mLoc = m[GymMachines.locationId]
        val cur = st.location.cur
        if (cur == null) st.location.cur = mLoc
        else if (cur != mLoc) { errors += EditError(path, "machine belongs to a different location than the session"); return }
        ex.machineId.cur = machineId
        ex.machineName.cur = m[GymMachines.name]
    }

    fun applySet(st: SessState, ss: SetState, e: SetEdit, path: String) {
        val type = st.exercises[ss.seId]?.type?.takeIf { it.isNotEmpty() }
        var w = ss.cur
        if (e.weightKg.present) w = w.copy(weightKg = e.weightKg.value)
        if (e.addedWeightKg.present) w = w.copy(addedWeightKg = e.addedWeightKg.value)
        if (e.reps.present) w = w.copy(reps = e.reps.value)
        if (e.rpe.present) w = w.copy(rpe = e.rpe.value)
        if (e.rir.present) w = w.copy(rir = e.rir.value)
        if (e.isWarmup.present) {
            val v = e.isWarmup.value
            if (v == null) { errors += EditError("$path.isWarmup", "isWarmup cannot be null"); return }
            w = w.copy(isWarmup = v)
        }
        if (e.note.present) w = w.copy(note = e.note.value)
        try {
            ss.cur = checkSet(w, type, path)
        } catch (ex: ApiException) {
            errors += EditError(ex.field ?: path, ex.message)
        }
    }

    // ---- bulk 먼저, edits 나중에 메모리에서 적용. 검증 실패는 모아 둔다
    req.bulk?.let { b ->
        b.sessionIds.forEachIndexed { i, sid ->
            val st = load(sid, "bulk.sessionIds[$i]") ?: return@forEachIndexed
            st.touched = true
            if (b.location.present) setLocation(st, b.location.value, "bulk.locationId")
            b.machines.forEachIndexed { j, (exerciseId, machineId) ->
                val targets = st.exercises.values.filter { it.exerciseId == exerciseId }
                if (targets.isEmpty()) st.notes += "이 세션에는 종목 $exerciseId 이(가) 없어 기구를 바꾸지 않았습니다"
                targets.forEach { setMachine(st, it, machineId, "bulk.machines[$j].machineId") }
            }
        }
    }
    req.edits.forEachIndexed { i, op ->
        val st = load(op.sessionId, "edits[$i].sessionId") ?: return@forEachIndexed
        st.touched = true
        if (op.location.present) setLocation(st, op.location.value, "edits[$i].locationId")
        op.exercises.forEachIndexed { j, e ->
            val ex = st.exercises[e.sessionExerciseId]
            if (ex == null) {
                errors += EditError("edits[$i].exercises[$j].sessionExerciseId", "session exercise not found in this session")
                return@forEachIndexed
            }
            if (e.machine.present) setMachine(st, ex, e.machine.value, "edits[$i].exercises[$j].machineId")
            if (e.note.present) ex.note.cur = e.note.value
        }
        op.sets.forEachIndexed { j, e ->
            val ss = st.sets[e.setId]
            if (ss == null) { errors += EditError("edits[$i].sets[$j].setId", "set not found in this session"); return@forEachIndexed }
            applySet(st, ss, e, "edits[$i].sets[$j]")
        }
    }

    if (errors.isNotEmpty()) {
        return SessionEditResult("INVALID", emptyList(), 0, 0, 0, emptyList(), emptyList(), errors, emptyList())
    }

    // ---- 기구 비율 스냅샷: log_session 과 같은 규칙(ratioBook, 그 세션 기록은 제외). 기구가 바뀐 종목만 새로 계산
    for (st in states.values) for (ex in st.exercises.values) {
        val mid = ex.machineId.cur
        if (mid != null && mid != ex.machineId.orig) {
            val r = ratioBook(userId, listOf(ex.exerciseId.toString()), listOf(mid), excludeSessionId = st.id).ratio(ex.exerciseId.toString(), mid)
            ex.machineRatio.cur = r?.let { bd(it.value).toDouble() }
        }
    }

    // ---- diff
    val changes = mutableListOf<EditChange>()
    val noChange = mutableListOf<Pair<UUID, String>>()
    val warnings = mutableListOf<Pair<UUID, String>>()
    val changedSessions = LinkedHashSet<UUID>()
    val changedExercises = LinkedHashSet<UUID>()
    val changedSets = LinkedHashSet<UUID>()
    val replaySet = LinkedHashSet<UUID>()
    fun machineJson(id: UUID?, name: String?, ratio: Double?): JsonElement =
        if (id == null) JsonNull else buildJsonObject { put("id", id.toString()); put("name", jv(name)); put("ratio", jv(ratio)) }

    for (st in states.values.filter { it.touched }) {
        val before = changes.size
        val locChanged = st.location.cur != st.location.orig
        if (locChanged) {
            changes += EditChange(st.id, st.startedAt, "locationId", before = jv(st.location.orig?.toString()), after = jv(st.location.cur?.toString()))
            changedSessions += st.id
        }
        for (ex in st.exercises.values) {
            if (ex.machineId.cur != ex.machineId.orig || ex.machineName.cur != ex.machineName.orig || ex.machineRatio.cur != ex.machineRatio.orig) {
                changes += EditChange(
                    st.id, st.startedAt, "machineId", sessionExerciseId = ex.id, exercise = ex.exerciseName,
                    before = machineJson(ex.machineId.orig, ex.machineName.orig, ex.machineRatio.orig),
                    after = machineJson(ex.machineId.cur, ex.machineName.cur, ex.machineRatio.cur),
                )
                changedExercises += ex.id
            }
            if (ex.note.cur != ex.note.orig) {
                changes += EditChange(st.id, st.startedAt, "note", sessionExerciseId = ex.id, exercise = ex.exerciseName, before = jv(ex.note.orig), after = jv(ex.note.cur))
                changedExercises += ex.id
            }
        }
        for ((sid, ss) in st.sets) {
            val exName = st.exercises[ss.seId]?.exerciseName
            fun diff(field: String, a: Any?, b: Any?) {
                if (a == b) return
                changes += EditChange(st.id, st.startedAt, field, sessionExerciseId = ss.seId, setId = sid, exercise = exName, before = jv(a), after = jv(b))
                changedSets += sid
            }
            diff("weightKg", ss.orig.weightKg, ss.cur.weightKg)
            diff("addedWeightKg", ss.orig.addedWeightKg, ss.cur.addedWeightKg)
            diff("reps", ss.orig.reps, ss.cur.reps)
            diff("rpe", ss.orig.rpe, ss.cur.rpe)
            diff("rir", ss.orig.rir, ss.cur.rir)
            diff("isWarmup", ss.orig.isWarmup, ss.cur.isWarmup)
            diff("note", ss.orig.note, ss.cur.note)
        }
        if (changes.size == before) {
            noChange += st.id to (listOf("보낸 값이 지금 값과 같아 바뀐 것이 없습니다") + st.notes).joinToString(". ")
            continue
        }
        st.programInstanceId?.let { replaySet += it }
        // 장소를 바꿨는데 안 건드린 종목의 기구가 다른 장소 것이면 알려 준다
        val locNow = st.location.cur
        val strayIds = st.exercises.values.filter { it.machineId.cur != null && it.machineId.cur == it.machineId.orig }.mapNotNull { it.machineId.cur }.distinct()
        if (locChanged && locNow != null && strayIds.isNotEmpty()) {
            val rows = GymMachines.selectAll().where { GymMachines.id inList strayIds }.associateBy { it[GymMachines.id] }
            strayIds.filter { rows[it]?.get(GymMachines.locationId) != locNow }.forEach {
                warnings += st.id to "기구 ${rows[it]?.get(GymMachines.name) ?: it} 은(는) 바꾼 장소의 기구가 아닙니다. 필요하면 machineId 도 고치세요"
            }
        }
    }

    val status = when {
        changes.isEmpty() -> "NO_CHANGE"
        req.dryRun -> "DRY_RUN"
        else -> "APPLIED"
    }
    if (status == "APPLIED") {
        val now = Times.now()
        for (st in states.values) {
            if (st.id in changedSessions) {
                WorkoutSessions.update({ WorkoutSessions.id eq st.id }) {
                    it[locationId] = st.location.cur
                    it[updatedAt] = now
                    it[serverSeq] = ChangeSeq.next
                }
            }
            for (ex in st.exercises.values.filter { it.id in changedExercises }) {
                SessionExercises.update({ SessionExercises.id eq ex.id }) {
                    it[machineId] = ex.machineId.cur
                    it[machineName] = ex.machineName.cur
                    it[machineRatio] = ex.machineRatio.cur?.let(::bd)
                    it[note] = ex.note.cur
                    it[updatedAt] = now
                    it[serverSeq] = ChangeSeq.next
                }
            }
            for ((sid, ss) in st.sets) if (sid in changedSets) upsertSetRow(ss.seId, ss.cur, now)
        }
        val touchedIds = states.values.filter { s -> s.id in changedSessions || s.exercises.values.any { it.id in changedExercises } }.map { it.id }
        rememberLastMachines(userId, touchedIds)
        if (replaySet.isNotEmpty()) replayInstances(engine, userId, replaySet)
    }
    val sessionCount = changes.map { it.sessionId }.distinct().size
    return SessionEditResult(status, changes, sessionCount, changedExercises.size, changedSets.size, noChange, replaySet.toList(), emptyList(), warnings)
}
