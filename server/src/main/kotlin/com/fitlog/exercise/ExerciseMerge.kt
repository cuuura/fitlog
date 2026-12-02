@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.exercise

import com.fitlog.analysis.AnalysisGoalsTable
import com.fitlog.core.ApiException
import com.fitlog.core.AppJson
import com.fitlog.core.ChangeSeq
import com.fitlog.core.ErrorCode
import com.fitlog.core.ExerciseAliases
import com.fitlog.core.ExerciseMergeItems
import com.fitlog.core.ExerciseMerges
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachineExercises
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramAccessories
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.ChangeKind
import com.fitlog.program.history.recordInstanceChange
import com.fitlog.program.history.writeProgram
import com.fitlog.program.schema.ProgramValidator
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.less
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.batchInsert
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.insertIgnore
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.Instant
import java.util.UUID

/*
 * contracts/v1.2/gym-machine-stage5-merge.md: 종목 합치기(장부 + 한 트랜잭션) 와 30일 되돌리기.
 *
 * 장부(exercise_merge_item)의 한 줄 = (entity, row_id, col, old_value, new_value).
 *  - 값이 바뀐 칸: col 은 컬럼명 또는 "컬럼:/JSON포인터"(MergeJson.kt). 되돌릴 때 지금 값이 new_value 와 같을 때만 old_value 로 되돌린다.
 *  - 행의 존재(col "row", gym_machine_exercise): old true/new null = 지움, old null/new true = 만듦.
 *  - 행 통째(col "*"): analysis_goal 지움(old=행 JSON), gym_machine 만듦(new=행 JSON).
 */

private const val UNDO_DAYS = 30L
private const val PENDING_DAYS = 7L

// ---------------------------------------------------------------- DTO

@Serializable
data class MergeMachineInput(val locationId: UUID? = null, val machineId: UUID? = null, val name: String? = null)

@Serializable
data class MergeBody(val intoExerciseId: UUID, val machine: MergeMachineInput? = null)

@Serializable
data class MergeCounts(
    val sessions: Int = 0, val sets: Int = 0, val oneRms: Int = 0, val programs: Int = 0, val scheduled: Int = 0, val machines: Int = 0,
)

@Serializable
data class MergeWarning(val code: String, val message: String, val count: Int? = null)

@Serializable
data class MergePreview(val counts: MergeCounts, val warnings: List<MergeWarning>)

@Serializable
data class MergeExerciseRef(val id: UUID, val name: String)

@Serializable
data class MergeMachineOut(val id: UUID? = null, val name: String, val locationId: UUID? = null, val locationName: String? = null)

@Serializable
data class ExerciseMerge(
    val id: UUID,
    val from: MergeExerciseRef,
    val into: MergeExerciseRef,
    val machine: MergeMachineOut? = null,
    val counts: MergeCounts,
    /** PENDING | DONE | UNDONE | REJECTED | EXPIRED */
    val status: String,
    /** APP | AI */
    val source: String,
    val reason: String? = null,
    val clientName: String? = null,
    val createdAt: Instant,
    val decidedAt: Instant? = null,
    val doneAt: Instant? = null,
    val undoneAt: Instant? = null,
    val undoUntil: Instant? = null,
    /** undo 응답에만: 합친 뒤 다시 바뀌어 건너뛴 행 수 */
    val skipped: Int? = null,
)

val MERGE_STATUSES = setOf("PENDING", "DONE", "UNDONE", "REJECTED", "EXPIRED")

// ---------------------------------------------------------------- 기구 지정(내부)

/** 합칠 때 붙일 기구. machineId 가 있으면 그 기구, 아니면 locationId 장소에서 name 으로 찾거나 만든다 */
internal data class MergeSpec(val locationId: UUID?, val machineId: UUID?, val name: String?)

private class MachineTarget(val id: UUID, val name: String)

private class PreviewDone(val value: MergePreview) : RuntimeException(null, null, false, false)

private class LedgerItem(val entity: String, val rowId: String, val col: String, val old: JsonElement?, val new: JsonElement?)

private fun js(v: Any?): JsonElement? = when (v) {
    null -> null
    is UUID -> JsonPrimitive(v.toString())
    is Instant -> JsonPrimitive(Times.format(v))
    is BigDecimal -> JsonPrimitive(v.toPlainString())
    is Number -> JsonPrimitive(v)
    is Boolean -> JsonPrimitive(v)
    else -> JsonPrimitive(v.toString())
}

private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
private fun JsonElement?.uuid(): UUID? = text()?.let { runCatching { UUID.fromString(it) }.getOrNull() }

private fun sameVal(a: JsonElement?, b: JsonElement?): Boolean {
    val x = a.norm()
    val y = b.norm()
    if (x == null || y == null) return x == y
    if (x is JsonPrimitive && y is JsonPrimitive) {
        if (x.isString && y.isString) return x.content.equals(y.content, ignoreCase = true)
        val nx = x.content.toBigDecimalOrNull()
        val ny = y.content.toBigDecimalOrNull()
        if (nx != null && ny != null) return nx.compareTo(ny) == 0
    }
    return x == y
}

// ---------------------------------------------------------------- 검증·조회

private fun Transaction.exRow(id: UUID): ResultRow? = Exercises.selectAll().where { Exercises.id eq id }.singleOrNull()

/** 합칠 수 있는 (원본, 대상) 쌍인지 검사하고 행을 돌려준다 */
private fun Transaction.loadPair(uid: UUID, fromId: UUID, intoId: UUID): Pair<ResultRow, ResultRow> {
    val from = exRow(fromId) ?: notFound("exercise not found")
    if (from[Exercises.ownerId] == null) validation("built-in exercises cannot be merged (only your own exercises)", "fromExerciseId")
    if (from[Exercises.ownerId] != uid || from[Exercises.deletedAt] != null) notFound("exercise not found")
    if (fromId == intoId) validation("intoExerciseId must differ from the source exercise", "intoExerciseId")
    val into = exRow(intoId)
    if (into == null || into[Exercises.deletedAt] != null || (into[Exercises.ownerId] != null && into[Exercises.ownerId] != uid)) {
        notFound("target exercise not found")
    }
    val ft = from[Exercises.type]
    val tt = into[Exercises.type]
    if (ft != tt && ft != "MACHINE" && tt != "MACHINE") {
        throw ApiException(ErrorCode.TYPE_MISMATCH, "exercise types differ ($ft vs $tt); only same type or MACHINE can be merged", "intoExerciseId")
    }
    return from to into
}

/** 끝나지 않은 세션에 원본 종목이 있나 */
private fun Transaction.inProgressCount(uid: UUID, fromId: UUID): Int =
    SessionExercises.join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
        .select(SessionExercises.id).where {
            (WorkoutSessions.userId eq uid) and WorkoutSessions.endedAt.isNull() and WorkoutSessions.deletedAt.isNull() and
                SessionExercises.deletedAt.isNull() and (SessionExercises.exerciseId eq fromId)
        }.count().toInt()

private fun Transaction.myMachine(uid: UUID, id: UUID): ResultRow? =
    GymMachines.selectAll().where { (GymMachines.id eq id) and (GymMachines.userId eq uid) and GymMachines.deletedAt.isNull() }.singleOrNull()

// ---------------------------------------------------------------- 합치기 본체

private class MergeRun(
    val uid: UUID, val mergeId: UUID, val from: ResultRow, val into: ResultRow, val spec: MergeSpec?, val now: Instant,
) {
    val fromId: UUID = from[Exercises.id]
    val intoId: UUID = into[Exercises.id]
    val fromS = fromId.toString()
    val intoS = intoId.toString()
    val items = ArrayList<LedgerItem>()
    val warnings = ArrayList<MergeWarning>()
    var sessions = 0
    var sets = 0
    var oneRms = 0
    var scheduled = 0
    val programIds = LinkedHashSet<UUID>()
    val machineIds = LinkedHashSet<UUID>()
    var machine: MachineTarget? = null

    fun add(entity: String, rowId: Any, col: String, old: Any?, new: Any?) {
        items += LedgerItem(entity, rowId.toString(), col, if (old is JsonElement) old.norm() else js(old), if (new is JsonElement) new.norm() else js(new))
    }
}

private fun Transaction.runMerge(r: MergeRun) {
    val uid = r.uid
    // ---- 기구(지정했다면): 먼저 정한다. 옮긴 기록에 붙이고, 대상 종목과 연결한다
    r.spec?.let { spec ->
        val m: MachineTarget = if (spec.machineId != null) {
            val row = myMachine(uid, spec.machineId) ?: validation("unknown machine", "machine.machineId")
            MachineTarget(spec.machineId, row[GymMachines.name])
        } else {
            val name = spec.name?.trim().orEmpty()
            if (name.isEmpty() || name.length > 40) validation("machine.name must be 1..40 characters", "machine.name")
            val locId = spec.locationId ?: validation("machine.locationId is required with name", "machine.locationId")
            GymLocations.selectAll().where { (GymLocations.id eq locId) and (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull() }
                .singleOrNull() ?: validation("unknown location", "machine.locationId")
            val existing = GymMachines.selectAll().where { (GymMachines.locationId eq locId) and GymMachines.deletedAt.isNull() }
                .firstOrNull { it[GymMachines.name].trim().equals(name, ignoreCase = true) }
            if (existing != null) MachineTarget(existing[GymMachines.id], existing[GymMachines.name]) else {
                val mid = Ids.newId()
                val pos = (GymMachines.select(GymMachines.position).where { (GymMachines.locationId eq locId) and GymMachines.deletedAt.isNull() }
                    .maxOfOrNull { it[GymMachines.position] } ?: -1) + 1
                GymMachines.insert {
                    it[id] = mid
                    it[userId] = uid
                    it[locationId] = locId
                    it[GymMachines.name] = name
                    it[position] = pos
                    it[createdAt] = r.now
                    it[updatedAt] = r.now
                }
                GymLocations.update({ GymLocations.id eq locId }) { it[updatedAt] = r.now }
                r.add("gym_machine", mid, "*", null, buildJsonObject { put("id", mid.toString()); put("locationId", locId.toString()); put("name", name) })
                MachineTarget(mid, name)
            }
        }
        r.machine = m
        r.machineIds += m.id
        val linked = GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq m.id) and (GymMachineExercises.exerciseId eq r.intoId) }.any()
        if (!linked) {
            GymMachineExercises.insert { it[machineId] = m.id; it[exerciseId] = r.intoId }
            GymMachines.update({ GymMachines.id eq m.id }) { it[updatedAt] = r.now }
            r.add("gym_machine_exercise", "${m.id}:${r.intoId}", "row", null, true)
        }
    }
    val mach = r.machine

    // ---- 1. session_exercise (지워진 줄 포함. 살아 있는 줄만 세어 counts 에 넣는다)
    val seRows = SessionExercises.join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
        .selectAll().where { (WorkoutSessions.userId eq uid) and (SessionExercises.exerciseId eq r.fromId) }.toList()
    val liveSe = seRows.filter { it[SessionExercises.deletedAt] == null && it[WorkoutSessions.deletedAt] == null }
    r.sessions = liveSe.map { it[SessionExercises.sessionId] }.distinct().size
    if (liveSe.isNotEmpty()) {
        r.sets = WorkoutSets.selectAll().where { (WorkoutSets.sessionExerciseId inList liveSe.map { it[SessionExercises.id] }) and WorkoutSets.deletedAt.isNull() }.count().toInt()
        val overlap = SessionExercises.selectAll().where {
            (SessionExercises.sessionId inList liveSe.map { it[SessionExercises.sessionId] }.distinct()) and
                (SessionExercises.exerciseId eq r.intoId) and SessionExercises.deletedAt.isNull()
        }.map { it[SessionExercises.sessionId] }.distinct().size
        if (overlap > 0) r.warnings += MergeWarning("SESSION_OVERLAP", "대상 종목 기록이 같은 세션에 이미 있는 세션이 ${overlap}개 있어요", overlap)
    }
    for (row in seRows) {
        val id = row[SessionExercises.id]
        val setMachine = mach != null && row[SessionExercises.machineId] == null
        SessionExercises.update({ SessionExercises.id eq id }) {
            it[exerciseId] = r.intoId
            if (setMachine) { it[machineId] = mach!!.id; it[machineName] = mach.name }
            it[updatedAt] = r.now
            it[serverSeq] = ChangeSeq.next
        }
        r.add("session_exercise", id, "exercise_id", r.fromId, r.intoId)
        if (setMachine) {
            r.add("session_exercise", id, "machine_id", null, mach!!.id)
            r.add("session_exercise", id, "machine_name", row[SessionExercises.machineName], mach.name)
        }
    }

    // ---- 2. one_rm_measurement
    val oneRows = OneRmMeasurements.selectAll().where { (OneRmMeasurements.userId eq uid) and (OneRmMeasurements.exerciseId eq r.fromId) }.toList()
    r.oneRms = oneRows.count { it[OneRmMeasurements.deletedAt] == null }
    for (row in oneRows) {
        val id = row[OneRmMeasurements.id]
        val setMachine = mach != null && row[OneRmMeasurements.machineId] == null
        OneRmMeasurements.update({ OneRmMeasurements.id eq id }) {
            it[exerciseId] = r.intoId
            if (setMachine) it[machineId] = mach!!.id
            it[updatedAt] = r.now
            it[serverSeq] = ChangeSeq.next
        }
        r.add("one_rm_measurement", id, "exercise_id", r.fromId, r.intoId)
        if (setMachine) r.add("one_rm_measurement", id, "machine_id", null, mach!!.id)
    }

    // ---- 3. gym_machine_exercise
    val links = GymMachineExercises.join(GymMachines, JoinType.INNER, GymMachineExercises.machineId, GymMachines.id)
        .select(GymMachineExercises.machineId).where { (GymMachines.userId eq uid) and (GymMachineExercises.exerciseId eq r.fromId) }
        .map { it[GymMachineExercises.machineId] }
    for (mid in links) {
        r.machineIds += mid
        GymMachineExercises.deleteWhere { (GymMachineExercises.machineId eq mid) and (GymMachineExercises.exerciseId eq r.fromId) }
        r.add("gym_machine_exercise", "$mid:${r.fromId}", "row", true, null)
        val has = GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq mid) and (GymMachineExercises.exerciseId eq r.intoId) }.any()
        if (!has) {
            GymMachineExercises.insert { it[machineId] = mid; it[exerciseId] = r.intoId }
            r.add("gym_machine_exercise", "$mid:${r.intoId}", "row", null, true)
        }
        GymMachines.update({ GymMachines.id eq mid }) { it[updatedAt] = r.now }
    }

    // ---- 4. 프로그램 정의(lifts.*.exercise.id)와 진행 중 인스턴스 정의
    mergePrograms(r)

    // ---- program_accessory (인스턴스 보조 종목)
    val acc = ProgramAccessories.join(ProgramInstances, JoinType.INNER, ProgramAccessories.instanceId, ProgramInstances.id)
        .select(ProgramAccessories.id).where { (ProgramInstances.userId eq uid) and (ProgramAccessories.exerciseId eq r.fromId) }
        .map { it[ProgramAccessories.id] }
    for (id in acc) {
        ProgramAccessories.update({ ProgramAccessories.id eq id }) { it[exerciseId] = r.intoId; it[updatedAt] = r.now }
        r.add("program_accessory", id, "exercise_id", r.fromId, r.intoId)
    }

    // ---- 5. scheduled_workout.items[].exerciseId
    for (row in ScheduledWorkouts.selectAll().where { (ScheduledWorkouts.userId eq uid) and ScheduledWorkouts.deletedAt.isNull() }.toList()) {
        val doc = AppJson.parseToJsonElement(row[ScheduledWorkouts.items])
        val arr = doc as? JsonArray ?: continue
        var next: JsonElement = doc
        var changed = false
        arr.forEachIndexed { i, it ->
            if (sameId((it as? JsonObject)?.get("exerciseId"), r.fromS)) {
                next = next.setAt(listOf(i.toString(), "exerciseId"), JsonPrimitive(r.intoS))
                r.add("scheduled_workout", row[ScheduledWorkouts.id], "items:" + pointerOf(i, "exerciseId"), r.fromS, r.intoS)
                changed = true
            }
        }
        if (changed) {
            r.scheduled++
            ScheduledWorkouts.update({ ScheduledWorkouts.id eq row[ScheduledWorkouts.id] }) {
                it[items] = next.toString()
                it[updatedAt] = r.now
                it[serverSeq] = ChangeSeq.next
            }
        }
    }

    // ---- 6. user_settings 맵
    mergeSettings(r)

    // ---- 7. analysis_goal, inference_base_exercise_id
    for (g in AnalysisGoalsTable.selectAll().where { (AnalysisGoalsTable.userId eq uid) and (AnalysisGoalsTable.exerciseId eq r.fromId) }.toList()) {
        val gid = g[AnalysisGoalsTable.id]
        val clash = AnalysisGoalsTable.selectAll().where {
            (AnalysisGoalsTable.userId eq uid) and (AnalysisGoalsTable.type eq g[AnalysisGoalsTable.type]) and (AnalysisGoalsTable.exerciseId eq r.intoId)
        }.any()
        if (clash) { // 대상에 같은 목표가 이미 있으면 대상 유지, 원본 목표는 장부에만 남기고 지운다
            r.add("analysis_goal", gid, "*", buildJsonObject {
                put("id", gid.toString()); put("type", g[AnalysisGoalsTable.type]); put("exerciseId", r.fromS)
                put("targetKg", g[AnalysisGoalsTable.targetKg].toPlainString())
                g[AnalysisGoalsTable.startKg]?.let { put("startKg", it.toPlainString()) }
            }, null)
            AnalysisGoalsTable.deleteWhere { AnalysisGoalsTable.id eq gid }
        } else {
            AnalysisGoalsTable.update({ AnalysisGoalsTable.id eq gid }) { it[exerciseId] = r.intoId; it[updatedAt] = r.now }
            r.add("analysis_goal", gid, "exercise_id", r.fromId, r.intoId)
        }
    }
    for (e in Exercises.selectAll().where { (Exercises.ownerId eq uid) and (Exercises.inferenceBaseExerciseId eq r.fromId) }.toList()) {
        val eid = e[Exercises.id]
        if (eid == r.intoId) { // 대상이 원본을 기준으로 유추하던 경우: 자기 자신을 가리키게 되므로 유추 설정을 비운다
            r.add("exercise", eid, "inference_base_exercise_id", r.fromId, null)
            r.add("exercise", eid, "inference_ratio", e[Exercises.inferenceRatio], null)
            Exercises.update({ Exercises.id eq eid }) {
                it[inferenceBaseExerciseId] = null; it[inferenceRatio] = null
                it[updatedAt] = r.now; it[serverSeq] = ChangeSeq.next
            }
        } else {
            Exercises.update({ Exercises.id eq eid }) { it[inferenceBaseExerciseId] = r.intoId; it[updatedAt] = r.now; it[serverSeq] = ChangeSeq.next }
            r.add("exercise", eid, "inference_base_exercise_id", r.fromId, r.intoId)
        }
    }

    // ---- 원본 종목 숨김 + 별칭
    Exercises.update({ Exercises.id eq r.fromId }) {
        it[mergedIntoId] = r.intoId
        it[deletedAt] = r.now
        it[updatedAt] = r.now
        it[serverSeq] = ChangeSeq.next
    }
    r.add("exercise", r.fromId, "merged_into_id", null, r.intoId)
    r.add("exercise", r.fromId, "deleted_at", null, r.now)
    val names = listOfNotNull(r.from[Exercises.nameKo], r.from[Exercises.nameEn]).map { it.trim() }.filter { it.isNotEmpty() }.distinct()
    for (n in names) {
        ExerciseAliases.insertIgnore {
            it[exerciseId] = r.intoId; it[userId] = uid; it[name] = n; it[mergeId] = r.mergeId
        }
    }
}

private fun Transaction.mergePrograms(r: MergeRun) {
    val uid = r.uid
    val actor = ChangeActor.SYSTEM.withReason("종목 합치기")
    val revisions = HashMap<UUID, Pair<Int, Int>>() // programId → (이전, 이후) revision
    for (p in Programs.selectAll().where { (Programs.ownerId eq uid) and Programs.deletedAt.isNull() }.toList()) {
        val doc = AppJson.parseToJsonElement(p[Programs.definition])
        val hits = liftHits(doc, r.fromS)
        if (hits.isEmpty()) continue
        var next: JsonElement = doc
        for (k in hits) {
            val path = listOf("lifts", k, "exercise", "id")
            next = next.setAt(path, JsonPrimitive(r.intoS))
            r.add("program", p[Programs.id], "definition:" + pointerOf(*path.toTypedArray()), r.fromS, r.intoS)
        }
        val w = writeProgram(p[Programs.id], uid, p[Programs.name], next.toString(), actor)
        if (w.changed) revisions[p[Programs.id]] = (w.revision - 1) to w.revision
        r.programIds += p[Programs.id]
    }
    var activeInstances = 0
    for (inst in ProgramInstances.selectAll().where { (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull() }.toList()) {
        val doc = AppJson.parseToJsonElement(inst[ProgramInstances.definition])
        val hits = liftHits(doc, r.fromS)
        if (hits.isEmpty()) continue
        var next: JsonElement = doc
        val id = inst[ProgramInstances.id]
        for (k in hits) {
            val path = listOf("lifts", k, "exercise", "id")
            next = next.setAt(path, JsonPrimitive(r.intoS))
            r.add("program_instance", id, "definition:" + pointerOf(*path.toTypedArray()), r.fromS, r.intoS)
        }
        val rev = revisions[inst[ProgramInstances.programId]]
        val oldRev = inst[ProgramInstances.definitionRevision]
        ProgramInstances.update({ ProgramInstances.id eq id }) {
            it[definition] = next.toString()
            if (rev != null && oldRev == rev.first) it[definitionRevision] = rev.second
            it[updatedAt] = r.now
        }
        if (rev != null && oldRev == rev.first) r.add("program_instance", id, "definition_revision", rev.first, rev.second)
        recordInstanceChange(
            id, uid, ChangeKind.DEFINITION, actor,
            buildJsonObject { put("exerciseIds", hits.joinToString(",") { "$it=${r.fromS}" }) },
            buildJsonObject { put("exerciseIds", hits.joinToString(",") { "$it=${r.intoS}" }) },
        )
        r.programIds += inst[ProgramInstances.programId]
        if (inst[ProgramInstances.status] != "FINISHED") activeInstances++
    }
    if (activeInstances > 0) r.warnings += MergeWarning("ACTIVE_PROGRAMS", "진행 중인 프로그램 ${activeInstances}개의 종목도 바뀌어요", activeInstances)
}

private fun liftHits(doc: JsonElement, id: String): List<String> {
    val lifts = (doc as? JsonObject)?.get("lifts") as? JsonObject ?: return emptyList()
    return lifts.filter { (_, v) -> sameId(((v as? JsonObject)?.get("exercise") as? JsonObject)?.get("id"), id) }.keys.toList()
}

private val SETTINGS_FLAT = listOf("exercise_units", "exercise_weight_steps", "exercise_weight_meanings")

private fun Transaction.mergeSettings(r: MergeRun) {
    val row = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq r.uid }.singleOrNull() ?: return
    val cols = mapOf(
        "exercise_units" to row[UserSettingsTable.exerciseUnits],
        "exercise_weight_steps" to row[UserSettingsTable.exerciseWeightSteps],
        "exercise_weight_meanings" to row[UserSettingsTable.exerciseWeightMeanings],
        "last_machine" to row[UserSettingsTable.lastMachine],
    )
    val out = HashMap<String, JsonElement>()
    for ((col, text) in cols) {
        var doc: JsonElement = AppJson.parseToJsonElement(text)
        var changed = false
        fun moveKey(prefix: List<String>) {
            val owner = (if (prefix.isEmpty()) doc else doc.getAt(prefix)) as? JsonObject ?: return
            val v = owner[r.fromS] ?: return
            val target = owner[r.intoS]
            doc = doc.setAt(prefix + r.fromS, null)
            r.add("user_settings", r.uid, "$col:" + pointerOf(*(prefix + r.fromS).toTypedArray()), v, null)
            if (target == null || target is JsonNull) { // 대상에 이미 값이 있으면 대상 유지, 원본 값은 장부에만
                doc = doc.setAt(prefix + r.intoS, v)
                r.add("user_settings", r.uid, "$col:" + pointerOf(*(prefix + r.intoS).toTypedArray()), null, v)
            }
            changed = true
        }
        if (col in SETTINGS_FLAT) moveKey(emptyList())
        else (doc as? JsonObject)?.keys?.toList()?.forEach { loc -> moveKey(listOf(loc)) } // last_machine: 장소 → 종목 → 기구
        if (changed) out[col] = doc
    }
    if (out.isEmpty()) return
    UserSettingsTable.update({ UserSettingsTable.userId eq r.uid }) {
        out["exercise_units"]?.let { v -> it[exerciseUnits] = v.toString() }
        out["exercise_weight_steps"]?.let { v -> it[exerciseWeightSteps] = v.toString() }
        out["exercise_weight_meanings"]?.let { v -> it[exerciseWeightMeanings] = v.toString() }
        out["last_machine"]?.let { v -> it[lastMachine] = v.toString() }
        it[updatedAt] = r.now
    }
}

private fun MergeRun.counts() = MergeCounts(sessions, sets, oneRms, programIds.size, scheduled, machineIds.size)

private fun Transaction.mergeSpecJson(spec: MergeSpec?): JsonObject? = spec?.let {
    buildJsonObject {
        it.machineId?.let { v -> put("machineId", v.toString()) }
        it.locationId?.let { v -> put("locationId", v.toString()) }
        it.name?.let { v -> put("name", v) }
    }
}

private fun specFrom(counts: JsonObject?): MergeSpec? {
    val m = counts?.get("machineSpec") as? JsonObject ?: return null
    return MergeSpec(m["locationId"].uuid(), m["machineId"].uuid(), m["name"].text())
}

internal fun MergeMachineInput.toSpec(): MergeSpec {
    if (machineId == null && name.isNullOrBlank()) validation("machine needs machineId or name", "machine")
    return MergeSpec(locationId, machineId, name?.trim())
}

/** 미리보기: 실제로 합쳐 본 뒤 되돌려(롤백) counts·warnings 만 돌려준다. 합치기와 항상 같은 숫자가 나온다 */
internal suspend fun previewMerge(uid: UUID, fromId: UUID, intoId: UUID, spec: MergeSpec?): MergePreview {
    try {
        com.fitlog.core.dbQuery {
            lockUser(uid)
            val (from, into) = loadPair(uid, fromId, intoId)
            val run = MergeRun(uid, Ids.newId(), from, into, spec, Times.now())
            val busy = inProgressCount(uid, fromId)
            runMerge(run)
            val w = run.warnings.toMutableList()
            if (busy > 0) w += MergeWarning("SESSION_IN_PROGRESS", "운동 중인 세션에 이 종목이 있어 지금은 합칠 수 없어요", busy)
            throw PreviewDone(MergePreview(run.counts(), w))
        }
    } catch (e: PreviewDone) {
        return e.value
    }
    error("unreachable")
}

private fun Transaction.insertLedger(mergeId: UUID, items: List<LedgerItem>) {
    if (items.isEmpty()) return
    var seq = 0
    ExerciseMergeItems.batchInsert(items, shouldReturnGeneratedValues = false) {
        this[ExerciseMergeItems.mergeId] = mergeId
        this[ExerciseMergeItems.seq] = seq++
        this[ExerciseMergeItems.entity] = it.entity
        this[ExerciseMergeItems.rowId] = it.rowId
        this[ExerciseMergeItems.col] = it.col
        this[ExerciseMergeItems.oldValue] = it.old?.toString()
        this[ExerciseMergeItems.newValue] = it.new?.toString()
    }
}

/** 한 트랜잭션 안에서 합치고 장부를 쓴다. [mergeId] 의 행이 있으면(PENDING) 갱신, 없으면 만든다 */
internal fun Transaction.doMerge(
    uid: UUID, fromId: UUID, intoId: UUID, spec: MergeSpec?, source: String,
    existing: ResultRow? = null, connectionId: UUID? = null, clientName: String? = null, reason: String? = null,
): UUID {
    lockUser(uid)
    val (from, into) = loadPair(uid, fromId, intoId)
    if (inProgressCount(uid, fromId) > 0) throw ApiException(ErrorCode.SESSION_IN_PROGRESS, "an exercise is in progress in an unfinished session", "fromExerciseId")
    val now = Times.now()
    val mergeId = existing?.get(ExerciseMerges.id) ?: Ids.newId()
    val run = MergeRun(uid, mergeId, from, into, spec, now)
    runMerge(run)
    val counts = AppJson.encodeToJsonElement(MergeCounts.serializer(), run.counts()).toString()
    if (existing == null) {
        ExerciseMerges.insert {
            it[id] = mergeId
            it[userId] = uid
            it[fromExerciseId] = fromId
            it[intoExerciseId] = intoId
            it[machineId] = run.machine?.id
            it[sourceCol] = source
            it[status] = "DONE"
            it[ExerciseMerges.counts] = counts
            it[ExerciseMerges.connectionId] = connectionId
            it[ExerciseMerges.clientName] = clientName
            it[ExerciseMerges.reason] = reason
            it[createdAt] = now
            it[decidedAt] = now
            it[doneAt] = now
            it[undoUntil] = now.plusSeconds(UNDO_DAYS * 24 * 3600)
        }
    } else {
        ExerciseMerges.update({ ExerciseMerges.id eq mergeId }) {
            it[machineId] = run.machine?.id
            it[status] = "DONE"
            it[ExerciseMerges.counts] = counts
            it[decidedAt] = now
            it[doneAt] = now
            it[undoUntil] = now.plusSeconds(UNDO_DAYS * 24 * 3600)
        }
    }
    insertLedger(mergeId, run.items)
    return mergeId
}

// ---------------------------------------------------------------- 되돌리기

private class UndoCtx(val uid: UUID, val now: Instant) {
    val skippedRows = LinkedHashSet<String>()
    fun skip(i: LedgerItem) { skippedRows += "${i.entity}:${i.rowId}" }
}

private fun Transaction.readSimple(i: LedgerItem): JsonElement? = when (i.entity) {
    "session_exercise" -> SessionExercises.selectAll().where { SessionExercises.id eq UUID.fromString(i.rowId) }.singleOrNull()?.let {
        when (i.col) { "exercise_id" -> js(it[SessionExercises.exerciseId]); "machine_id" -> js(it[SessionExercises.machineId]); else -> js(it[SessionExercises.machineName]) }
    }
    "one_rm_measurement" -> OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq UUID.fromString(i.rowId) }.singleOrNull()?.let {
        if (i.col == "exercise_id") js(it[OneRmMeasurements.exerciseId]) else js(it[OneRmMeasurements.machineId])
    }
    "program_accessory" -> ProgramAccessories.selectAll().where { ProgramAccessories.id eq UUID.fromString(i.rowId) }.singleOrNull()?.let { js(it[ProgramAccessories.exerciseId]) }
    "analysis_goal" -> AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.id eq UUID.fromString(i.rowId) }.singleOrNull()?.let { js(it[AnalysisGoalsTable.exerciseId]) }
    "exercise" -> exRow(UUID.fromString(i.rowId))?.let {
        when (i.col) {
            "inference_base_exercise_id" -> js(it[Exercises.inferenceBaseExerciseId])
            "inference_ratio" -> js(it[Exercises.inferenceRatio])
            "merged_into_id" -> js(it[Exercises.mergedIntoId])
            else -> js(it[Exercises.deletedAt])
        }
    }
    "program_instance" -> ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(i.rowId) }.singleOrNull()?.let { js(it[ProgramInstances.definitionRevision]) }
    else -> null
}

/** 행이 아직 있나(없으면 되돌릴 수 없다) */
private fun Transaction.rowExists(i: LedgerItem): Boolean = when (i.entity) {
    "session_exercise" -> SessionExercises.selectAll().where { SessionExercises.id eq UUID.fromString(i.rowId) }.any()
    "one_rm_measurement" -> OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq UUID.fromString(i.rowId) }.any()
    "program_accessory" -> ProgramAccessories.selectAll().where { ProgramAccessories.id eq UUID.fromString(i.rowId) }.any()
    "analysis_goal" -> AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.id eq UUID.fromString(i.rowId) }.any()
    else -> true
}

private fun Transaction.writeSimple(i: LedgerItem, v: JsonElement?, ctx: UndoCtx) {
    val id = UUID.fromString(i.rowId)
    when (i.entity) {
        "session_exercise" -> SessionExercises.update({ SessionExercises.id eq id }) {
            when (i.col) { "exercise_id" -> it[exerciseId] = v.uuid()!!; "machine_id" -> it[machineId] = v.uuid(); else -> it[machineName] = v.text() }
            it[updatedAt] = ctx.now; it[serverSeq] = ChangeSeq.next
        }
        "one_rm_measurement" -> OneRmMeasurements.update({ OneRmMeasurements.id eq id }) {
            if (i.col == "exercise_id") it[exerciseId] = v.uuid()!! else it[machineId] = v.uuid()
            it[updatedAt] = ctx.now; it[serverSeq] = ChangeSeq.next
        }
        "program_accessory" -> ProgramAccessories.update({ ProgramAccessories.id eq id }) { it[exerciseId] = v.uuid()!!; it[updatedAt] = ctx.now }
        "analysis_goal" -> AnalysisGoalsTable.update({ AnalysisGoalsTable.id eq id }) { it[exerciseId] = v.uuid(); it[updatedAt] = ctx.now }
        "exercise" -> Exercises.update({ Exercises.id eq id }) {
            when (i.col) {
                "inference_base_exercise_id" -> it[inferenceBaseExerciseId] = v.uuid()
                "inference_ratio" -> it[inferenceRatio] = v.text()?.toBigDecimalOrNull()
                "merged_into_id" -> it[mergedIntoId] = v.uuid()
                else -> it[deletedAt] = v.text()?.let { s -> Times.parse(s, "deleted_at") }
            }
            it[updatedAt] = ctx.now; it[serverSeq] = ChangeSeq.next
        }
        "program_instance" -> ProgramInstances.update({ ProgramInstances.id eq id }) { it[definitionRevision] = v.text()?.toIntOrNull() }
    }
}

private val DOC_ENTITIES = setOf("program", "program_instance", "scheduled_workout", "user_settings")

private fun Transaction.readDoc(entity: String, rowId: String, column: String): JsonElement? = when (entity) {
    "program" -> Programs.selectAll().where { Programs.id eq UUID.fromString(rowId) }.singleOrNull()?.let { AppJson.parseToJsonElement(it[Programs.definition]) }
    "program_instance" -> ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(rowId) }.singleOrNull()?.let { AppJson.parseToJsonElement(it[ProgramInstances.definition]) }
    "scheduled_workout" -> ScheduledWorkouts.selectAll().where { ScheduledWorkouts.id eq UUID.fromString(rowId) }.singleOrNull()?.let { AppJson.parseToJsonElement(it[ScheduledWorkouts.items]) }
    else -> UserSettingsTable.selectAll().where { UserSettingsTable.userId eq UUID.fromString(rowId) }.singleOrNull()?.let {
        AppJson.parseToJsonElement(
            when (column) {
                "exercise_units" -> it[UserSettingsTable.exerciseUnits]
                "exercise_weight_steps" -> it[UserSettingsTable.exerciseWeightSteps]
                "exercise_weight_meanings" -> it[UserSettingsTable.exerciseWeightMeanings]
                else -> it[UserSettingsTable.lastMachine]
            },
        )
    }
}

private fun Transaction.writeDoc(entity: String, rowId: String, column: String, doc: JsonElement, ctx: UndoCtx) {
    val id = runCatching { UUID.fromString(rowId) }.getOrNull() ?: return
    val s = doc.toString()
    when (entity) {
        "program" -> {
            val p = Programs.selectAll().where { Programs.id eq id }.singleOrNull() ?: return
            writeProgram(id, ctx.uid, p[Programs.name], s, ChangeActor.SYSTEM.withReason("종목 합치기 되돌리기"))
        }
        "program_instance" -> {
            ProgramInstances.update({ ProgramInstances.id eq id }) { it[definition] = s; it[updatedAt] = ctx.now }
            recordInstanceChange(
                id, ctx.uid, ChangeKind.DEFINITION, ChangeActor.SYSTEM.withReason("종목 합치기 되돌리기"),
                buildJsonObject { put("undoMerge", true) }, buildJsonObject { put("undoMerge", true) },
            )
        }
        "scheduled_workout" -> ScheduledWorkouts.update({ ScheduledWorkouts.id eq id }) { it[items] = s; it[updatedAt] = ctx.now; it[serverSeq] = ChangeSeq.next }
        else -> UserSettingsTable.update({ UserSettingsTable.userId eq id }) {
            when (column) {
                "exercise_units" -> it[exerciseUnits] = s
                "exercise_weight_steps" -> it[exerciseWeightSteps] = s
                "exercise_weight_meanings" -> it[exerciseWeightMeanings] = s
                else -> it[lastMachine] = s
            }
            it[updatedAt] = ctx.now
        }
    }
}

private fun Transaction.undoItems(uid: UUID, mergeId: UUID, now: Instant): Int {
    val ctx = UndoCtx(uid, now)
    val items = ExerciseMergeItems.selectAll().where { ExerciseMergeItems.mergeId eq mergeId }.orderBy(ExerciseMergeItems.seq to org.jetbrains.exposed.sql.SortOrder.DESC)
        .map {
            LedgerItem(
                it[ExerciseMergeItems.entity], it[ExerciseMergeItems.rowId], it[ExerciseMergeItems.col],
                it[ExerciseMergeItems.oldValue]?.let(AppJson::parseToJsonElement).norm(), it[ExerciseMergeItems.newValue]?.let(AppJson::parseToJsonElement).norm(),
            )
        }
    // 문서(JSON) 항목은 (entity,row,column)별로 모아 한 번에 쓴다
    val docGroups = LinkedHashMap<Triple<String, String, String>, MutableList<LedgerItem>>()
    for (i in items) {
        if (i.entity in DOC_ENTITIES && i.col.contains(":/")) {
            docGroups.getOrPut(Triple(i.entity, i.rowId, i.col.substringBefore(":"))) { ArrayList() } += i
            continue
        }
        when {
            i.col == "row" && i.entity == "gym_machine_exercise" -> {
                val (m, e) = i.rowId.split(":").map(UUID::fromString)
                val exists = GymMachineExercises.selectAll().where { (GymMachineExercises.machineId eq m) and (GymMachineExercises.exerciseId eq e) }.any()
                if (i.new == null && i.old != null) { // 합치기가 지운 연결을 되살린다
                    if (!exists && GymMachines.selectAll().where { GymMachines.id eq m }.any()) GymMachineExercises.insert { it[machineId] = m; it[exerciseId] = e }
                } else if (exists) GymMachineExercises.deleteWhere { (GymMachineExercises.machineId eq m) and (GymMachineExercises.exerciseId eq e) }
                GymMachines.update({ GymMachines.id eq m }) { it[updatedAt] = now }
            }
            i.entity == "analysis_goal" && i.col == "*" -> {
                val o = i.old as? JsonObject ?: continue
                val gid = o["id"].uuid() ?: continue
                if (!AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.id eq gid }.any()) {
                    AnalysisGoalsTable.insert {
                        it[id] = gid; it[userId] = uid; it[type] = o["type"].text()!!; it[exerciseId] = o["exerciseId"].uuid()
                        it[targetKg] = o["targetKg"].text()!!.toBigDecimal(); it[startKg] = o["startKg"].text()?.toBigDecimal()
                        it[createdAt] = now; it[updatedAt] = now
                    }
                }
            }
            i.entity == "gym_machine" && i.col == "*" -> {
                val mid = UUID.fromString(i.rowId)
                val used = SessionExercises.selectAll().where { (SessionExercises.machineId eq mid) and SessionExercises.deletedAt.isNull() }.any() ||
                    OneRmMeasurements.selectAll().where { (OneRmMeasurements.machineId eq mid) and OneRmMeasurements.deletedAt.isNull() }.any()
                if (!used) GymMachines.update({ (GymMachines.id eq mid) and GymMachines.deletedAt.isNull() }) { it[deletedAt] = now; it[updatedAt] = now }
            }
            else -> {
                if (!rowExists(i)) { ctx.skip(i); continue }
                if (sameVal(readSimple(i), i.new)) writeSimple(i, i.old, ctx) else ctx.skip(i)
            }
        }
    }
    for ((key, group) in docGroups) {
        val (entity, rowId, column) = key
        var doc = readDoc(entity, rowId, column)
        if (doc == null) { group.forEach(ctx::skip); continue }
        var changed = false
        for (i in group) {
            val path = parsePointer(i.col.substringAfter(":"))
            if (sameVal(doc!!.getAt(path), i.new)) { doc = doc!!.setAt(path, i.old); changed = true } else ctx.skip(i)
        }
        if (changed) writeDoc(entity, rowId, column, doc!!, ctx)
    }
    return ctx.skippedRows.size
}

internal fun Transaction.doUndo(uid: UUID, mergeRow: ResultRow): Int {
    lockUser(uid)
    val now = Times.now()
    val mergeId = mergeRow[ExerciseMerges.id]
    val skipped = undoItems(uid, mergeId, now)
    ExerciseAliases.deleteWhere { ExerciseAliases.mergeId eq mergeId }
    ExerciseMerges.update({ ExerciseMerges.id eq mergeId }) { it[status] = "UNDONE"; it[undoneAt] = now }
    return skipped
}

// ---------------------------------------------------------------- 조회·DTO

internal fun Transaction.expirePendingMerges(uid: UUID) {
    val cutoff = Times.now().minusSeconds(PENDING_DAYS * 24 * 3600)
    ExerciseMerges.update({ (ExerciseMerges.userId eq uid) and (ExerciseMerges.status eq "PENDING") and (ExerciseMerges.createdAt less cutoff) }) {
        it[status] = "EXPIRED"; it[decidedAt] = Times.now()
    }
    // 30일이 지난 장부 줄은 정리한다(합치기 행은 남김)
    exec(
        "DELETE FROM exercise_merge_item WHERE merge_id IN (SELECT id FROM exercise_merge WHERE user_id = '$uid' AND undo_until IS NOT NULL AND undo_until < now())",
    )
}

internal fun Transaction.mergeDtos(rows: List<ResultRow>, skipped: Map<UUID, Int> = emptyMap()): List<ExerciseMerge> {
    if (rows.isEmpty()) return emptyList()
    val exIds = rows.flatMap { listOf(it[ExerciseMerges.fromExerciseId], it[ExerciseMerges.intoExerciseId]) }.distinct()
    val names = Exercises.select(Exercises.id, Exercises.nameKo).where { Exercises.id inList exIds }.associate { it[Exercises.id] to it[Exercises.nameKo] }
    val mids = rows.mapNotNull { it[ExerciseMerges.machineId] }.distinct()
    val machines = if (mids.isEmpty()) emptyMap() else GymMachines.selectAll().where { GymMachines.id inList mids }.associateBy { it[GymMachines.id] }
    val locIds = (machines.values.map { it[GymMachines.locationId] } + rows.mapNotNull { specFrom(parseObj(it[ExerciseMerges.counts]))?.locationId }).distinct()
    val locNames = if (locIds.isEmpty()) emptyMap() else GymLocations.select(GymLocations.id, GymLocations.name).where { GymLocations.id inList locIds }.associate { it[GymLocations.id] to it[GymLocations.name] }
    return rows.map { r ->
        val countsObj = parseObj(r[ExerciseMerges.counts])
        val counts = runCatching { AppJson.decodeFromJsonElement(MergeCounts.serializer(), countsObj ?: JsonObject(emptyMap())) }.getOrDefault(MergeCounts())
        val mid = r[ExerciseMerges.machineId]
        val spec = specFrom(countsObj)
        val machine = when {
            mid != null -> machines[mid]?.let { MergeMachineOut(mid, it[GymMachines.name], it[GymMachines.locationId], locNames[it[GymMachines.locationId]]) }
            spec?.name != null -> MergeMachineOut(null, spec.name, spec.locationId, spec.locationId?.let(locNames::get))
            else -> null
        }
        ExerciseMerge(
            id = r[ExerciseMerges.id],
            from = MergeExerciseRef(r[ExerciseMerges.fromExerciseId], names[r[ExerciseMerges.fromExerciseId]] ?: ""),
            into = MergeExerciseRef(r[ExerciseMerges.intoExerciseId], names[r[ExerciseMerges.intoExerciseId]] ?: ""),
            machine = machine, counts = counts, status = r[ExerciseMerges.status], source = r[ExerciseMerges.sourceCol],
            reason = r[ExerciseMerges.reason], clientName = r[ExerciseMerges.clientName], createdAt = r[ExerciseMerges.createdAt],
            decidedAt = r[ExerciseMerges.decidedAt], doneAt = r[ExerciseMerges.doneAt], undoneAt = r[ExerciseMerges.undoneAt],
            undoUntil = r[ExerciseMerges.undoUntil], skipped = skipped[r[ExerciseMerges.id]],
        )
    }
}

private fun parseObj(s: String): JsonObject? = runCatching { AppJson.parseToJsonElement(s) as? JsonObject }.getOrNull()

internal fun Transaction.listMerges(uid: UUID, status: String?, limit: Int = 100): List<ExerciseMerge> {
    expirePendingMerges(uid)
    val rows = ExerciseMerges.selectAll().where {
        val base = ExerciseMerges.userId eq uid
        if (status != null) base and (ExerciseMerges.status eq status) else base
    }.orderBy(ExerciseMerges.createdAt to org.jetbrains.exposed.sql.SortOrder.DESC).limit(limit).toList()
    return mergeDtos(rows)
}

internal fun Transaction.ownMerge(uid: UUID, id: UUID): ResultRow =
    ExerciseMerges.selectAll().where { (ExerciseMerges.id eq id) and (ExerciseMerges.userId eq uid) }.singleOrNull() ?: notFound("merge not found")

/** AI 요청: PENDING 행만 만든다(DB 는 그대로). 같은 원본에 PENDING 이 있으면 그것을 돌려준다. (행, 새로 만들었나) */
internal fun Transaction.createMergeRequest(
    uid: UUID, fromId: UUID, intoId: UUID, spec: MergeSpec?, connectionId: UUID?, clientName: String?, reason: String?,
): Pair<ResultRow, Boolean> {
    lockUser(uid)
    expirePendingMerges(uid)
    loadPair(uid, fromId, intoId)
    val existing = ExerciseMerges.selectAll().where {
        (ExerciseMerges.userId eq uid) and (ExerciseMerges.fromExerciseId eq fromId) and (ExerciseMerges.status eq "PENDING")
    }.firstOrNull()
    if (existing != null) return existing to false
    // counts 는 미리보기와 같은 계산(실제로 합쳐 본 뒤 되돌림): 저장점으로 롤백한다
    exec("SAVEPOINT merge_preview")
    val preview = try {
        val (from, into) = loadPair(uid, fromId, intoId)
        val run = MergeRun(uid, Ids.newId(), from, into, spec, Times.now())
        runMerge(run)
        run.counts()
    } finally {
        exec("ROLLBACK TO SAVEPOINT merge_preview")
    }
    val id = Ids.newId()
    val countsJson = buildJsonObject {
        val c = AppJson.encodeToJsonElement(MergeCounts.serializer(), preview) as JsonObject
        c.forEach { (k, v) -> put(k, v) }
        mergeSpecJson(spec)?.let { put("machineSpec", it) }
    }
    ExerciseMerges.insert {
        it[ExerciseMerges.id] = id
        it[userId] = uid
        it[fromExerciseId] = fromId
        it[intoExerciseId] = intoId
        it[machineId] = spec?.machineId
        it[sourceCol] = "AI"
        it[status] = "PENDING"
        it[counts] = countsJson.toString()
        it[ExerciseMerges.connectionId] = connectionId
        it[ExerciseMerges.clientName] = clientName
        it[ExerciseMerges.reason] = reason
        it[createdAt] = Times.now()
    }
    return ownMerge(uid, id) to true
}

/** PENDING 요청 승인: 지금 합친다 */
internal fun Transaction.approveMerge(uid: UUID, row: ResultRow): UUID {
    val counts = parseObj(row[ExerciseMerges.counts])
    return doMerge(uid, row[ExerciseMerges.fromExerciseId], row[ExerciseMerges.intoExerciseId], specFrom(counts), "AI", existing = row)
}
