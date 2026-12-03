package com.fitlog.importing

import com.fitlog.body.BodyExt
import com.fitlog.body.BodyRanges
import com.fitlog.body.BODY_EXT_KEYS
import com.fitlog.body.putBodyExt
import com.fitlog.body.withExt
import com.fitlog.account.patchExerciseUnits
import com.fitlog.body.BodyMeasurement
import com.fitlog.body.softDeleteMeasurementRow
import com.fitlog.body.upsertMeasurementRow
import com.fitlog.records.softDeleteOneRmRow
import com.fitlog.records.upsertOneRmRow
import com.fitlog.core.AppJson
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachineExercises
import com.fitlog.core.GymMachines
import com.fitlog.account.Patch
import com.fitlog.session.ExerciseColumnPatch
import com.fitlog.session.SessionColumnPatch
import org.jetbrains.exposed.sql.insertIgnore
import org.jetbrains.exposed.sql.select
import com.fitlog.core.Ids
import com.fitlog.core.ImportBatches
import com.fitlog.core.ImportItems
import com.fitlog.core.ProgramInstances
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.writeProgram
import com.fitlog.core.Programs
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.engine.PlannedDay
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.ProgramState
import com.fitlog.program.history.ChangeKind
import com.fitlog.program.history.recordInstanceChange
import com.fitlog.program.history.startValuesJson
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.replayInstances
import com.fitlog.session.Session
import com.fitlog.session.SessionExercise
import com.fitlog.session.WorkoutSet
import com.fitlog.scheduled.softDeleteScheduledRow
import com.fitlog.scheduled.upsertScheduledRow
import com.fitlog.session.putSession
import com.fitlog.session.sessionInstanceId
import com.fitlog.session.softDeleteSession
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.batchInsert
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.time.Duration
import java.util.UUID

/** import.md 파이프라인: 검증 → 이름 해석 → 충돌 탐지 → (해결됨) 한 트랜잭션 저장 */
object ImportPipeline : Importer {
    /** 테스트용: 저장 단계("exercises", "programs", "instances", "sessions", "bodies", "scheduled")가 끝날 때마다 불린다. 던지면 전체가 롤백된다 */
    @Volatile
    internal var afterPhase: ((String) -> Unit)? = null

    override suspend fun preview(ctx: ImportContext, req: ImportRequest): ImportPreview =
        dbQuery { Analyzer(ctx, req).run().preview() }

    override suspend fun import(ctx: ImportContext, req: ImportRequest): ImportOutcome = dbQuery {
        lockUser(ctx.userId)
        val a = Analyzer(ctx, req).run()
        val out: ImportOutcome =
            if (a.unresolved.isNotEmpty()) ImportOutcome.NeedsResolution(a.preview()) else persist(ctx, a)
        if (out is ImportOutcome.Saved && out.created) ctx.afterSave?.invoke(this, out)
        out
    }
}

/** program-history.md 0절: 가져오기 채널이 MCP 면 AI, 앱이면 USER */
private fun importActor(ctx: ImportContext): ChangeActor =
    if (ctx.channel == ImportChannel.MCP) ChangeActor.ai(ctx.clientName) else ChangeActor.USER

private class Item(val entity: String, val id: UUID, val action: String, val label: String?)

private fun Transaction.persist(ctx: ImportContext, a: Analyzer): ImportOutcome.Saved {
    val uid = ctx.userId
    val p = a.plan
    if (p.isEmpty()) {
        // 바뀌는 것이 없다: 같은 묶음을 다시 보낸 경우. 되돌리지 않은 같은 묶음이 있으면 그것을 돌려준다
        val prev = ImportBatches.selectAll()
            .where { (ImportBatches.userId eq uid) and (ImportBatches.bundleHash eq a.hash) and ImportBatches.revertedAt.isNull() }
            .orderBy(ImportBatches.createdAt to SortOrder.DESC, ImportBatches.id to SortOrder.DESC).limit(1).firstOrNull()
        val batch = prev?.toImportBatch() ?: ImportBatch(
            id = detId(uid, a.hash, "/empty"), createdAt = Times.now(), channel = ctx.channel.name,
            clientName = ctx.clientName, note = a.bundle.note, summary = emptyMap(),
        )
        return ImportOutcome.Saved(batch, false, counts = a.preview().counts, sameBundle = prev != null)
    }

    val hook = ImportPipeline.afterPhase
    val now = Times.now()
    val batchId = Ids.newId()
    val src = if (ctx.channel == ImportChannel.MCP) "AI_MCP" else "AI_JSON"
    ImportBatches.insert {
        it[id] = batchId
        it[userId] = uid
        it[channel] = ctx.channel.name
        it[clientName] = ctx.clientName
        it[aiConnectionId] = ctx.aiConnectionId
        it[note] = a.bundle.note
        it[bundleHash] = a.hash
        it[summary] = "{}"
        it[createdAt] = now
    }
    val items = mutableListOf<Item>()
    val affected = mutableSetOf<UUID>()

    // ---- 종목
    for (w in p.exercises) {
        val n = Exercises.update({ (Exercises.id eq w.id) and (Exercises.ownerId eq uid) }) {
            it[nameKo] = w.nameKo
            it[nameEn] = w.nameEn
            it[type] = w.type
            it[primaryMuscle] = w.primaryMuscle
            it[secondaryMuscles] = w.secondary
            w.weightMeaning?.let { m -> it[weightMeaning] = m }
            it[deletedAt] = null
            it[updatedAt] = now
            it[serverSeq] = ChangeSeq.next
            it[importBatchId] = batchId
            it[sourceCol] = src
        }
        if (n == 0) Exercises.insert {
            it[id] = w.id
            it[ownerId] = uid
            it[nameKo] = w.nameKo
            it[nameEn] = w.nameEn
            it[type] = w.type
            it[primaryMuscle] = w.primaryMuscle
            it[secondaryMuscles] = w.secondary
            it[weightMeaning] = w.weightMeaning
            it[createdAt] = now
            it[updatedAt] = now
            it[serverSeq] = ChangeSeq.next
            it[importBatchId] = batchId
            it[sourceCol] = src
        }
        items += Item("exercise", w.id, "CREATED", w.nameKo)
    }
    hook?.invoke("exercises")

    // ---- 장소(내보내기 파일의 새 장소, 장소 확장 묶음 1). 되돌리기는 장소를 소프트 삭제한다(기구도 함께)
    for (l in p.locations) {
        val pl = l.place
        GymLocations.insert {
            it[id] = l.id
            it[userId] = uid
            it[name] = l.input.name
            it[isDefault] = false
            it[barKg] = java.math.BigDecimal.valueOf(l.input.barKg)
            it[plates] = AppJson.encodeToString(com.fitlog.location.platesSer, l.input.plates)
            it[dumbbells] = AppJson.encodeToString(com.fitlog.location.dumbbellsSer, l.input.dumbbells)
            it[equipment] = l.input.equipment
            it[dumbbellsStatus] = if (l.input.dumbbells.isEmpty()) "UNKNOWN" else "COMPLETE"
            it[platesStatus] = if (l.input.plates.isEmpty()) "UNKNOWN" else "COMPLETE"
            it[address] = pl.address
            it[lat] = pl.lat?.let { v -> java.math.BigDecimal.valueOf(v).setScale(6, java.math.RoundingMode.HALF_UP) }
            it[lng] = pl.lng?.let { v -> java.math.BigDecimal.valueOf(v).setScale(6, java.math.RoundingMode.HALF_UP) }
            it[placeProvider] = pl.provider
            it[placeId] = pl.placeId
            it[createdAt] = now
            it[updatedAt] = now
        }
        items += Item("gym_location", l.id, "CREATED", l.input.name)
    }

    // ---- 기구(기구 2단계: CREATE_MACHINE · USE_EXISTING_WITH_MACHINE, 장소 확장 묶음 1의 새 장소 기구)
    for (m in p.machines) {
        val pos = (GymMachines.select(GymMachines.position).where { (GymMachines.locationId eq m.locationId) and GymMachines.deletedAt.isNull() }
            .maxOfOrNull { it[GymMachines.position] } ?: -1) + 1
        GymMachines.insert {
            it[id] = m.id
            it[userId] = uid
            it[locationId] = m.locationId
            it[name] = m.name
            it[kind] = m.kind
            it[weightSteps] = m.weightSteps?.let { w -> AppJson.encodeToString(com.fitlog.engine.WeightStepProfile.serializer(), w) }
            it[emptyWeightKg] = m.emptyWeightKg?.let { v -> java.math.BigDecimal.valueOf(v).setScale(2, java.math.RoundingMode.HALF_UP) }
            it[loadBasis] = m.loadBasis
            it[GymMachines.note] = m.note
            it[GymMachines.sourceCol] = "IMPORT"
            it[position] = pos
            it[createdAt] = now
            it[updatedAt] = now
        }
        GymMachineExercises.batchInsert(m.exerciseIds.toList(), shouldReturnGeneratedValues = false) {
            this[GymMachineExercises.machineId] = m.id
            this[GymMachineExercises.exerciseId] = it
        }
        GymLocations.update({ GymLocations.id eq m.locationId }) { it[updatedAt] = now }
        // import_item 의 entity 검사 제약(V8)에 기구가 없어 항목은 남기지 않는다: 가져오기 되돌리기는 기구를 지우지 않는다
    }
    for (l in p.machineLinks) {
        GymMachineExercises.insertIgnore {
            it[machineId] = l.machineId
            it[exerciseId] = l.exerciseId
        }
        GymMachines.update({ GymMachines.id eq l.machineId }) { it[updatedAt] = now }
    }

    // ---- 프로그램
    for (o in p.replacedPrograms) {
        Programs.update({ (Programs.id eq o.id) and (Programs.ownerId eq uid) }) {
            it[deletedAt] = now
            it[updatedAt] = now
        }
        items += Item("program", o.id, "REPLACED_OLD", o.label)
    }
    for (w in p.programs) {
        val text = AppJson.encodeToString(ProgramDefinition.serializer(), w.def)
        writeProgram(
            w.id, uid, w.name, text, importActor(ctx),
            applyOnSame = true,
            onInsert = {
                it[Programs.sourceCol] = src
                it[Programs.createdAt] = now
                it[Programs.updatedAt] = now
                it[Programs.importBatchId] = batchId
            },
            onUpdate = {
                it[Programs.sourceCol] = src
                it[Programs.updatedAt] = now
                it[Programs.deletedAt] = null
                it[Programs.importBatchId] = batchId
            },
        )
        items += Item("program", w.id, "CREATED", w.name)
    }
    hook?.invoke("programs")

    // ---- 인스턴스 시작
    // 프로그램 저장 직후의 revision(없으면 null)
    fun revisionOf(programId: UUID): Int? = Programs.selectAll().where { Programs.id eq programId }.singleOrNull()?.get(Programs.revision)
    for (w in p.instances) {
        val defText = AppJson.encodeToString(ProgramDefinition.serializer(), w.def)
        val stateText = AppJson.encodeToString(ProgramState.serializer(), w.initial)
        val defRev = revisionOf(w.programId)
        val n = ProgramInstances.update({ (ProgramInstances.id eq w.id) and (ProgramInstances.userId eq uid) }) {
            it[programId] = w.programId
            it[definition] = defText
            it[status] = "ACTIVE"
            it[skipPolicy] = w.policy
            it[startDate] = w.startDate
            it[tz] = w.tz
            it[initialState] = stateText
            it[state] = stateText
            it[stateSeq] = w.initial.seq
            it[updatedAt] = now
            it[deletedAt] = null
            it[definitionRevision] = defRev
            it[importBatchId] = batchId
        }
        if (n == 0) ProgramInstances.insert {
            it[id] = w.id
            it[userId] = uid
            it[programId] = w.programId
            it[definition] = defText
            it[status] = "ACTIVE"
            it[skipPolicy] = w.policy
            it[startDate] = w.startDate
            it[tz] = w.tz
            it[initialState] = stateText
            it[startState] = stateText
            it[state] = stateText
            it[stateSeq] = w.initial.seq
            it[createdAt] = now
            it[updatedAt] = now
            it[definitionRevision] = defRev
            it[importBatchId] = batchId
        }
        // program-history.md 3절: START 이력(주체: MCP 채널이면 AI, 앱이면 USER). 같은 id 재시작이면 새 START 한 줄
        recordInstanceChange(
            w.id, uid, ChangeKind.START,
            if (ctx.channel == ImportChannel.MCP) ChangeActor.ai(ctx.clientName) else ChangeActor.USER,
            null, startValuesJson(w.initial.tm, w.initial.working, w.initial.e1rm),
        )
        affected += w.id
        items += Item("program_instance", w.id, "CREATED", w.label)
    }
    hook?.invoke("instances")

    // ---- 예정 운동
    for (o in p.replacedScheduled) {
        softDeleteScheduledRow(uid, o.id, now)
        items += Item("scheduled_workout", o.id, "REPLACED_OLD", o.label)
    }
    for (w in p.scheduled) {
        upsertScheduledRow(uid, w.workout, now, src, batchId)
        ScheduledWorkouts.update({ (ScheduledWorkouts.id eq w.id) and (ScheduledWorkouts.userId eq uid) }) { it[importBatchId] = batchId }
        items += Item("scheduled_workout", w.id, "CREATED", w.label)
    }
    hook?.invoke("scheduled")

    // ---- 세션
    for (o in p.replacedSessions) {
        sessionInstanceId(o.id)?.let { affected += it }
        softDeleteSession(o.id, now)
        items += Item("workout_session", o.id, "REPLACED_OLD", o.label)
    }
    val plans = HashMap<UUID, List<PlannedDay>>()
    fun dayFor(ws: WSession): PlannedDay? {
        val link = ws.link ?: return null
        val seq = ws.planSeq ?: return null
        val list = plans.getOrPut(link.id) {
            val maxOffset = p.sessions.filter { it.link?.id == link.id }.maxOf { (it.planSeq ?: 0) - link.startSeq }.coerceAtLeast(1)
            ProgramEngine.plan(link.def, link.baseState, maxOffset, engineSettings(uid, link.def))
        }
        return list.getOrNull(seq - link.startSeq - 1)
    }
    val resolved = mutableListOf<kotlinx.serialization.json.JsonObject>()
    for (ws in p.sessions) {
        val day = dayFor(ws)
        val used = mutableSetOf<Int>()
        var k = 0
        val exs = ws.exercises.map { e ->
            val pi = day?.exercises?.indices?.firstOrNull { it !in used && day.exercises[it].exerciseId.equals(e.exerciseId.toString(), ignoreCase = true) }
            if (pi != null) used += pi
            val pe = pi?.let { day!!.exercises[it] }
            SessionExercise(
                id = e.id, exerciseId = e.exerciseId, position = e.position, note = e.note,
                sets = e.sets.mapIndexed { si, s ->
                    k++
                    val ps = pe?.sets?.getOrNull(si)
                    val doneAt = ws.startedAt.plus(Duration.ofMinutes(3L * k)).let { if (it.isAfter(ws.endedAt)) ws.endedAt else it }
                    WorkoutSet(
                        id = s.id, position = s.position, isWarmup = s.isWarmup, weightKg = s.weightKg, addedWeightKg = s.addedWeightKg,
                        reps = s.reps, durationSec = s.durationSec, distanceM = s.distanceM, rpe = s.rpe, rir = s.rir, restSec = s.restSec,
                        note = s.note, completedAt = doneAt,
                        plannedSetKey = ps?.plannedSetKey, targetReps = ps?.targetReps, targetWeightKg = ps?.targetWeightKg,
                        isAmrap = ps?.isAmrap ?: false, setType = s.setType,
                    )
                },
                liftKey = pe?.key, accessory = pe?.accessory ?: false, supersetGroup = e.supersetGroup,
                machineId = e.machineId, machineName = e.machineName,
            )
        }
        val body = Session(
            id = ws.id, startedAt = ws.startedAt, endedAt = ws.endedAt, tz = ws.tz, note = ws.note, exercises = exs,
            programInstanceId = ws.link?.id, planSeq = if (ws.link != null) ws.planSeq else null, planDayKey = day?.dayKey, readiness = ws.readiness,
        )
        // 기구 2단계: 키가 있는 칸만 쓴다(없으면 기존 값 유지)
        val columns = SessionColumnPatch(
            if (ws.locationSet) Patch(true, ws.locationId)
            else if (!ws.replace && ws.defaultLocationId != null) Patch(true, ws.defaultLocationId)
            else Patch.absent(),
            ws.exercises.associate { e ->
                e.id to if (e.machineSet) ExerciseColumnPatch(Patch(true, e.machineId), Patch(true, e.machineName)) else ExerciseColumnPatch.KEEP
            },
        )
        putSession(uid, ws.id, body, ProgramEngine, columns)
        ws.exercises.forEach { e -> e.resolved?.let(resolved::add) }
        WorkoutSessions.update({ WorkoutSessions.id eq ws.id }) {
            it[sourceCol] = src
            it[importBatchId] = batchId
            it[serverSeq] = ChangeSeq.next
            it[scheduledWorkoutId] = ws.scheduledId
        }
        ws.link?.id?.let { affected += it }
        items += Item("workout_session", ws.id, "CREATED", ws.label)
    }
    hook?.invoke("sessions")

    // ---- 체중
    for (o in p.replacedBodies) {
        softDeleteMeasurementRow(o.id, now)
        items += Item("body_measurement", o.id, "REPLACED_OLD", o.label)
    }
    for (w in p.bodies) {
        upsertMeasurementRow(uid, BodyMeasurement(w.id, w.measuredAt, w.weightKg, src, null, w.bodyFatPct, w.skeletalMuscleKg).withExt(w.ext), now)
        BodyMeasurements.update({ BodyMeasurements.id eq w.id }) { it[importBatchId] = batchId }
        items += Item("body_measurement", w.id, "CREATED", w.label)
    }
    hook?.invoke("bodies")

    // ---- 1RM 기록
    for (o in p.replacedOneRms) {
        softDeleteOneRmRow(o.id, now)
        items += Item("one_rm_measurement", o.id, "REPLACED_OLD", o.label)
    }
    for (w in p.oneRms) {
        upsertOneRmRow(uid, w.row, now, batchId)
        w.resolved?.let(resolved::add)
        items += Item("one_rm_measurement", w.id, "CREATED", w.label)
    }
    hook?.invoke("oneRms")

    // ---- 종목별 단위(설정). 같은 트랜잭션이라 가져오기가 실패하면 함께 롤백된다. 되돌리기(revert)는 이 값을 건드리지 않는다
    if (p.unitPatch.isNotEmpty()) {
        patchExerciseUnits(uid, p.unitPatch.entries.associate { (id, u) -> id.toString() to (if (u == "KG") null else u) })
    }

    replayInstances(ProgramEngine, uid, affected)

    ImportItems.batchInsert(items) { i ->
        this[ImportItems.id] = Ids.newId()
        this[ImportItems.batchId] = batchId
        this[ImportItems.entity] = i.entity
        this[ImportItems.entityId] = i.id
        this[ImportItems.action] = i.action
        this[ImportItems.label] = i.label
    }
    val summary = linkedMapOf<String, Int>()
    fun put(k: String, n: Int) { if (n > 0) summary[k] = n }
    put("exercises", p.exercises.size)
    put("programs", p.programs.size)
    put("programInstances", p.instances.size)
    put("sessions", p.sessions.size)
    put("bodyMeasurements", p.bodies.size)
    put("oneRmMeasurements", p.oneRms.size)
    put("exerciseUnits", p.unitPatch.size)
    put("locations", p.locations.size)
    put("machines", p.machines.size)
    put("scheduledWorkouts", p.scheduled.size)
    put(
        "replaced",
        p.replacedPrograms.size + p.replacedSessions.size + p.replacedBodies.size + p.replacedScheduled.size + p.replacedOneRms.size +
            p.exercises.count { it.replace } + p.programs.count { it.replace } + p.sessions.count { it.replace } + p.bodies.count { it.replace } +
            p.scheduled.count { it.replace } + p.oneRms.count { it.replace },
    )
    ImportBatches.update({ ImportBatches.id eq batchId }) { it[ImportBatches.summary] = AppJson.encodeToString(summary) }
    val row = ImportBatches.selectAll().where { ImportBatches.id eq batchId }.single()
    return ImportOutcome.Saved(row.toImportBatch(), true, resolved)
}
