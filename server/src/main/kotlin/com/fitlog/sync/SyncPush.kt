package com.fitlog.sync

import com.fitlog.body.BodyMeasurement
import com.fitlog.body.checkMeasurement
import com.fitlog.body.softDeleteMeasurementRow
import com.fitlog.body.upsertMeasurementRow
import com.fitlog.core.ApiException
import com.fitlog.core.AppJson
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.ChangeSeq
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.OneRmMeasurements
import com.fitlog.records.normalizeOneRm
import com.fitlog.records.softDeleteOneRmRow
import com.fitlog.records.upsertOneRmRow
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.SessionExercises
import com.fitlog.scheduled.ScheduledWorkout
import com.fitlog.scheduled.softDeleteScheduledRow
import com.fitlog.scheduled.upsertScheduledRow
import com.fitlog.scheduled.checkScheduledWorkout
import com.fitlog.session.scheduledExists
import com.fitlog.session.scheduledLinkTaken
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.forbidden
import com.fitlog.core.lockUser
import com.fitlog.core.validation
import com.fitlog.exercise.ExerciseInput
import com.fitlog.exercise.WEIGHT_MEANINGS
import com.fitlog.exercise.validated
import com.fitlog.session.WorkoutSet
import com.fitlog.session.checkProgramLink
import com.fitlog.session.checkSet
import com.fitlog.session.checkSupersetGroup
import com.fitlog.session.sessionInstanceId
import com.fitlog.engine.ProgramCalculator
import com.fitlog.program.instance.replayInstances
import com.fitlog.session.checkTz
import com.fitlog.session.exerciseRefs
import com.fitlog.session.softDeleteSession
import com.fitlog.session.softDeleteSessionExercise
import com.fitlog.session.softDeleteSet
import com.fitlog.session.upsertSessionExerciseRow
import com.fitlog.session.upsertSessionRow
import com.fitlog.session.upsertSetRow
import com.fitlog.account.Patch
import com.fitlog.session.requireOwnLocationAny
import com.fitlog.location.rememberLastMachines
import com.fitlog.session.ExerciseColumnPatch
import com.fitlog.session.resolveMachineColumns
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import org.slf4j.LoggerFactory
import java.time.Instant
import java.util.UUID

private val log = LoggerFactory.getLogger("com.fitlog.sync")

internal const val MAX_PUSH = 200

private fun parentMissing(msg: String): Nothing = throw ApiException(ErrorCode.PARENT_MISSING, msg)

private fun applied(c: Change, exerciseId: UUID? = null) = ChangeResult(c.id, "applied", exerciseId = exerciseId)

private fun rejected(c: Change, code: String) = ChangeResult(c.id, "rejected", code)

private fun Transaction.conflict(c: Change) =
    ChangeResult(c.id, "conflict", server = buildChanges(c.entity, listOf(c.id)).singleOrNull())

private inline fun <reified T> decodePayload(c: Change, extra: Map<String, JsonElement> = emptyMap()): T {
    val p = c.payload ?: validation("payload is required for UPSERT", "payload")
    return try {
        AppJson.decodeFromJsonElement<T>(JsonObject(p + extra))
    } catch (e: ApiException) {
        throw e
    } catch (e: IllegalArgumentException) { // SerializationException 포함
        validation(e.message ?: "invalid payload", "payload")
    }
}

/** 한 번의 push: 사용자 락 한 번, 변경마다 savepoint 로 독립 처리 */
internal fun Transaction.push(userId: UUID, changes: List<Change>, engine: ProgramCalculator): List<ChangeResult> {
    lockUser(userId)
    // 프로그램 인스턴스에 연결된 세션(또는 그 하위)이 바뀐 변경이 있으면, 전체를 처리한 뒤 인스턴스별로 한 번 replay 한다
    val affected = LinkedHashSet<UUID>()
    // 기구 2단계 1-1절: 세션·세션 종목이 저장된 세션들(마지막 기구 기억 갱신 대상)
    val touchedSessions = LinkedHashSet<UUID>()
    val results = changes.map { c ->
        val before = linkedInstanceOf(c)
        exec("SAVEPOINT change_sp")
        try {
            val r = applyChange(userId, c)
            exec("RELEASE SAVEPOINT change_sp")
            before?.let(affected::add)
            linkedInstanceOf(c)?.let(affected::add)
            if (c.op == "UPSERT" && (c.entity == "workout_session" || c.entity == "session_exercise") && r.status == "applied") {
                (if (c.entity == "workout_session") c.id else c.parentId)?.let(touchedSessions::add)
            }
            r
        } catch (e: ApiException) {
            exec("ROLLBACK TO SAVEPOINT change_sp")
            rejected(c, e.code.name)
        } catch (e: Exception) {
            log.error("sync change failed: ${c.entity} ${c.id}", e)
            exec("ROLLBACK TO SAVEPOINT change_sp")
            rejected(c, "SERVER_ERROR")
        }
    }
    if (affected.isNotEmpty()) {
        // replay 실패가 이미 적용된 변경을 막지 않도록 savepoint 로 감싼다(캐시는 다음 replay 때 바로잡힌다)
        exec("SAVEPOINT replay_sp")
        try {
            replayInstances(engine, userId, affected)
            exec("RELEASE SAVEPOINT replay_sp")
        } catch (e: Exception) {
            log.error("program replay failed after sync push: $affected", e)
            exec("ROLLBACK TO SAVEPOINT replay_sp")
        }
    }
    if (touchedSessions.isNotEmpty()) {
        exec("SAVEPOINT last_machine_sp")
        try {
            rememberLastMachines(userId, touchedSessions)
            exec("RELEASE SAVEPOINT last_machine_sp")
        } catch (e: Exception) {
            log.error("last machine update failed after sync push", e)
            exec("ROLLBACK TO SAVEPOINT last_machine_sp")
        }
    }
    return results
}

/** 이 변경이 속한 세션이 지금 연결된 인스턴스(변경 적용 전·후에 각각 부른다). 해당 없으면 null */
private fun Transaction.linkedInstanceOf(c: Change): UUID? {
    val sessionId: UUID = when (c.entity) {
        "workout_session" -> c.id
        "session_exercise" ->
            SessionExercises.selectAll().where { SessionExercises.id eq c.id }.singleOrNull()?.get(SessionExercises.sessionId)
                ?: c.parentId
        "workout_set" -> {
            val seId = WorkoutSets.selectAll().where { WorkoutSets.id eq c.id }.singleOrNull()?.get(WorkoutSets.sessionExerciseId)
                ?: c.parentId
            seId?.let { id -> SessionExercises.selectAll().where { SessionExercises.id eq id }.singleOrNull()?.get(SessionExercises.sessionId) }
        }
        else -> null
    } ?: return null
    return sessionInstanceId(sessionId)
}

private fun Transaction.applyChange(userId: UUID, c: Change): ChangeResult {
    if (c.entity !in ENTITIES) validation("unknown entity ${c.entity}", "entity")
    if (c.op != "UPSERT" && c.op != "DELETE") validation("op must be UPSERT or DELETE", "op")
    // 서버 시계 정밀도(ms)에 맞춘다. 같은 변경을 다시 보내도 같은 값이 된다
    val at = Instant.ofEpochMilli(c.clientUpdatedAt.toEpochMilli())
    return when (c.entity) {
        "workout_session" -> applySession(userId, c, at)
        "session_exercise" -> applySessionExercise(userId, c, at)
        "workout_set" -> applySet(userId, c, at)
        "body_measurement" -> applyBody(userId, c, at)
        "scheduled_workout" -> applyScheduled(userId, c, at)
        "one_rm_measurement" -> applyOneRm(userId, c, at)
        else -> applyExercise(userId, c, at)
    }
}

private fun Transaction.applySession(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = WorkoutSessions.selectAll().where { WorkoutSessions.id eq c.id }.singleOrNull()
    if (row != null) {
        if (row[WorkoutSessions.userId] != userId) forbidden()
        if (row[WorkoutSessions.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteSession(c.id, at)
        return applied(c)
    }
    val p = decodePayload<SessionPayload>(c)
    checkTz(p.tz, "payload.tz")
    if (p.endedAt != null && p.endedAt < p.startedAt) validation("endedAt must be >= startedAt", "payload.endedAt")
    // 같은 (인스턴스, planSeq) 에 이미 다른 살아있는 세션이 있으면 거절하지 않고 연결만 끊어 저장한다(데이터 유실 방지)
    var link = Triple(p.programInstanceId, p.planSeq, p.planDayKey)
    try {
        checkProgramLink(userId, c.id, p.programInstanceId, p.planSeq, "payload.")
    } catch (e: ApiException) {
        if (e.code != ErrorCode.CONFLICT) throw e
        link = Triple(null, null, null)
    }
    // 예정 운동 연결: 없는 예정이면 PARENT_MISSING, 이미 다른 살아있는 세션이 연결돼 있으면 연결만 끊고 저장
    com.fitlog.session.checkReadiness(p.readiness, "payload.readiness")
    var scheduledId = p.scheduledWorkoutId
    if (scheduledId != null) {
        if (!scheduledExists(userId, scheduledId)) parentMissing("scheduled workout not found")
        if (scheduledLinkTaken(c.id, scheduledId)) scheduledId = null
    }
    // v1.2 기구 1단계: 키가 없으면 유지(옛 앱), null 이면 지움, 값이면 내 장소인지 확인
    val locationPatch = Patch("locationId" in (c.payload?.keys ?: emptySet()), p.locationId)
    p.locationId?.takeIf { locationPatch.present }?.let { requireOwnLocationAny(userId, it, "payload.locationId") }
    upsertSessionRow(userId, c.id, p.startedAt, p.endedAt, p.tz, p.note, at, link.first, link.second, link.third, scheduledId, p.readiness, locationPatch)
    return applied(c)
}

private fun Transaction.sessionOwner(sessionId: UUID): ResultRow? =
    WorkoutSessions.selectAll().where { WorkoutSessions.id eq sessionId }.singleOrNull()

private fun Transaction.applySessionExercise(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = SessionExercises.selectAll().where { SessionExercises.id eq c.id }.singleOrNull()
    if (row != null) {
        val owner = sessionOwner(row[SessionExercises.sessionId])?.get(WorkoutSessions.userId)
        if (owner != userId) forbidden()
        if (row[SessionExercises.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteSessionExercise(c.id, at)
        return applied(c)
    }
    val p = decodePayload<SessionExercisePayload>(c)
    val parentId = c.parentId ?: validation("parentId (sessionId) is required", "parentId")
    val parent = sessionOwner(parentId) ?: parentMissing("session not found")
    if (parent[WorkoutSessions.userId] != userId) forbidden()
    if (parent[WorkoutSessions.deletedAt] != null) parentMissing("session deleted")
    if (p.position < 0) validation("position must be >= 0", "payload.position")
    checkSupersetGroup(p.supersetGroup, "payload.supersetGroup")
    // 종목 합치기(stage5): 옛(원본) 종목 id 로 온 기록은 대상 종목 id 로 바꿔 저장한다
    val exerciseId = com.fitlog.exercise.resolveMergedIdIn(this, p.exerciseId)
    val ref = exerciseRefs(listOf(exerciseId))[exerciseId] ?: parentMissing("exercise not found")
    if (ref.ownerId != null && ref.ownerId != userId) validation("unknown exercise", "payload.exerciseId")
    val keys = c.payload?.keys ?: emptySet()
    val cols = resolveMachineColumns(
        userId, ExerciseColumnPatch(Patch("machineId" in keys, p.machineId), Patch("machineName" in keys, p.machineName), Patch("machineRatio" in keys, p.machineRatio)),
        "payload.machineId", "payload.machineName", "payload.machineRatio",
    )
    upsertSessionExerciseRow(c.id, parentId, exerciseId, p.position, p.note, at, p.liftKey, p.accessory, p.supersetGroup, cols.machineId, cols.machineName, cols.machineRatio)
    return applied(c, exerciseId.takeIf { it != p.exerciseId })
}

private fun Transaction.applySet(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = WorkoutSets.selectAll().where { WorkoutSets.id eq c.id }.singleOrNull()
    if (row != null) {
        val se = SessionExercises.selectAll().where { SessionExercises.id eq row[WorkoutSets.sessionExerciseId] }.singleOrNull()
        val owner = se?.let { sessionOwner(it[SessionExercises.sessionId])?.get(WorkoutSessions.userId) }
        if (owner != userId) forbidden()
        if (row[WorkoutSets.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteSet(c.id, at)
        return applied(c)
    }
    val parentId = c.parentId ?: validation("parentId (sessionExerciseId) is required", "parentId")
    val se = SessionExercises.selectAll().where { SessionExercises.id eq parentId }.singleOrNull()
        ?: parentMissing("session exercise not found")
    val session = sessionOwner(se[SessionExercises.sessionId]) ?: parentMissing("session not found")
    if (session[WorkoutSessions.userId] != userId) forbidden()
    if (se[SessionExercises.deletedAt] != null || session[WorkoutSessions.deletedAt] != null) parentMissing("parent deleted")
    val set = decodePayload<WorkoutSet>(c, mapOf("id" to JsonPrimitive(c.id.toString())))
    val type = exerciseRefs(listOf(se[SessionExercises.exerciseId]))[se[SessionExercises.exerciseId]]?.type
    upsertSetRow(parentId, checkSet(set, type, ""), at)
    return applied(c)
}

private fun Transaction.applyBody(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = BodyMeasurements.selectAll().where { BodyMeasurements.id eq c.id }.singleOrNull()
    if (row != null) {
        if (row[BodyMeasurements.userId] != userId) forbidden()
        if (row[BodyMeasurements.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteMeasurementRow(c.id, at)
        return applied(c)
    }
    val p = decodePayload<BodyPayload>(c)
    val m = checkMeasurement(
        BodyMeasurement(
            c.id, p.measuredAt, p.weightKg, p.source, null, p.bodyFatPct, p.skeletalMuscleKg,
            p.bodyFatMassKg, p.leanBodyMassKg, p.totalBodyWaterKg, p.proteinKg, p.mineralKg, p.boneMassKg,
            p.visceralFatLevel, p.bmrKcal, p.inbodyScore, p.externalKey,
        ),
    )
    // v2.0: 옛 앱은 확장 키를 보내지 않으므로 키가 없는 확장 항목은 기존 값을 지우지 않는다
    upsertMeasurementRow(userId, m, at, com.fitlog.body.BODY_EXT_KEYS - (c.payload?.keys ?: emptySet()))
    return applied(c)
}

private fun Transaction.applyOneRm(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq c.id }.singleOrNull()
    if (row != null) {
        if (row[OneRmMeasurements.userId] != userId) forbidden()
        if (row[OneRmMeasurements.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteOneRmRow(c.id, at)
        return applied(c)
    }
    val p = decodePayload<OneRmPayload>(c)
    val exerciseId = com.fitlog.exercise.resolveMergedIdIn(this, p.exerciseId)
    val r = normalizeOneRm(
        c.id, exerciseId, p.weightKg, p.measuredAt, p.method, p.reps, p.sourceWeightKg, p.note, prefix = "payload.",
        machineId = Patch("machineId" in (c.payload?.keys ?: emptySet()), p.machineId),
    )
    // 없는 종목은 PARENT_MISSING, 다른 사용자의 종목은 FORBIDDEN
    val ex = exerciseRefs(listOf(exerciseId))[exerciseId] ?: parentMissing("exercise not found")
    if (ex.ownerId != null && ex.ownerId != userId) forbidden()
    upsertOneRmRow(userId, r, at, machineField = "payload.machineId")
    return applied(c, exerciseId.takeIf { it != p.exerciseId })
}

private fun Transaction.applyScheduled(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = ScheduledWorkouts.selectAll().where { ScheduledWorkouts.id eq c.id }.singleOrNull()
    if (row != null) {
        if (row[ScheduledWorkouts.userId] != userId) forbidden()
        if (row[ScheduledWorkouts.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) softDeleteScheduledRow(userId, c.id, at)
        return applied(c)
    }
    val w = decodePayload<ScheduledWorkout>(c, mapOf("id" to JsonPrimitive(c.id.toString())))
        .copy(status = null, sessionId = null)
    checkScheduledWorkout(userId, w, "payload")
    upsertScheduledRow(userId, w, at, source = row?.get(ScheduledWorkouts.sourceCol) ?: "APP", importBatchId = row?.get(ScheduledWorkouts.importBatchId))
    return applied(c)
}

private fun Transaction.applyExercise(userId: UUID, c: Change, at: Instant): ChangeResult {
    val row = Exercises.selectAll().where { Exercises.id eq c.id }.singleOrNull()
    if (row != null) {
        if (row[Exercises.ownerId] != userId) forbidden() // 기본 종목(null)·남의 종목
        if (row[Exercises.updatedAt] > at) return conflict(c)
    }
    if (c.op == "DELETE") {
        if (row != null) {
            Exercises.update({ Exercises.id eq c.id }) {
                it[deletedAt] = at
                it[updatedAt] = at
                it[serverSeq] = ChangeSeq.next
            }
        }
        return applied(c)
    }
    val raw = decodePayload<ExercisePayload>(c)
    val p = ExerciseInput(c.id, raw.nameKo, raw.nameEn, raw.type, raw.primaryMuscle, raw.secondaryMuscles, raw.equipment, raw.weightMeaning)
        .validated("payload.")
    val n = Exercises.update({ Exercises.id eq c.id }) {
        it[nameKo] = p.nameKo
        it[nameEn] = p.nameEn
        it[type] = p.type
        it[primaryMuscle] = p.primaryMuscle
        it[secondaryMuscles] = p.secondaryMuscles
        p.equipment?.let { eq -> it[equipment] = eq }
        p.weightMeaning?.let { m -> it[weightMeaning] = m.takeIf { v -> v in WEIGHT_MEANINGS } }
        it[updatedAt] = at
        it[deletedAt] = null
        it[serverSeq] = ChangeSeq.next
    }
    if (n == 0) Exercises.insert {
        it[id] = c.id
        it[ownerId] = userId
        it[nameKo] = p.nameKo
        it[nameEn] = p.nameEn
        it[type] = p.type
        it[primaryMuscle] = p.primaryMuscle
        it[secondaryMuscles] = p.secondaryMuscles
        it[equipment] = p.equipment.orEmpty()
        it[weightMeaning] = p.weightMeaning?.takeIf { m -> m in WEIGHT_MEANINGS }
        it[createdAt] = at
        it[updatedAt] = at
        it[serverSeq] = ChangeSeq.next
    }
    return applied(c)
}
