package com.fitlog.program.instance

import com.fitlog.program.history.keepInstanceWeekdays
import com.fitlog.core.ApiException
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.ErrorDetail
import com.fitlog.core.ProgramAdjustments
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.program.history.applyProgramUpdate
import com.fitlog.core.ProgramPlanDates
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Needs
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramState
import com.fitlog.engine.Rule
import com.fitlog.program.catalog.ExerciseIndex
import com.fitlog.program.history.definitionJson
import com.fitlog.program.history.definitionRevisionFor
import com.fitlog.program.history.recordInstanceChange
import kotlinx.serialization.json.put
import com.fitlog.program.schema.ProgramValidator
import com.fitlog.program.schema.orThrow
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greater
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.math.min

/** v1.2 edit.md 3·4절 정의 검증(POST /v1/programs 와 같은 검증기). DB 읽기는 자체 트랜잭션 */
suspend fun validateDefinition(uid: UUID, definition: JsonElement): ProgramDefinition =
    ProgramValidator.validate(definition, ExerciseIndex.load(uid).resolver).orThrow()

private fun swapJson(liftKey: String, exerciseId: String?, def: ProgramDefinition): JsonObject = kotlinx.serialization.json.buildJsonObject {
    put("liftKey", liftKey)
    put("exerciseId", exerciseId?.let { kotlinx.serialization.json.JsonPrimitive(it) } ?: kotlinx.serialization.json.JsonNull)
    put("definition", AppJson.encodeToJsonElement(ProgramDefinition.serializer(), def))
}

private val DAY_ORDER_SERIALIZER = MapSerializer(String.serializer(), ListSerializer(Int.serializer()))

/** 계획 종목의 정의 인덱스: 첫 세트 plannedSetKey "<dayKey>.<종목 인덱스>.<세트>" 의 가운데 값 */
private fun exerciseIndexOf(e: PlannedExercise): Int? =
    e.sets.firstOrNull()?.plannedSetKey?.substringBeforeLast('.', "")?.substringAfterLast('.', "")?.toIntOrNull()

/** 운동 순서 기억(9.5절): order 순서로 정렬. order 에 없거나 인덱스를 못 읽는 종목은 원래 순서대로 뒤에 둔다 */
internal fun applyDayOrder(exercises: List<PlannedExercise>, order: List<Int>?): List<PlannedExercise> {
    if (order.isNullOrEmpty()) return exercises
    val rank = order.withIndex().associate { (pos, idx) -> idx to pos }
    return exercises.withIndex().sortedWith(
        compareBy({ rank[exerciseIndexOf(it.value)] ?: Int.MAX_VALUE }, { it.index }),
    ).map { it.value }
}

internal fun Transaction.putDayOrder(uid: UUID, id: UUID, body: DayOrderRequest): DayOrderResponse {
    lockUser(uid)
    val ctx = InstanceCtx(ownInstance(uid, id))
    val day = ctx.definition.days.firstOrNull { it.key == body.dayKey } ?: validation("unknown dayKey", "dayKey")
    val n = day.exercises.size
    val next = ctx.dayOrder.toMutableMap()
    val identity = body.order == (0 until n).toList()
    if (body.order.isEmpty() || identity) {
        next.remove(body.dayKey)
    } else {
        if (body.order.sorted() != (0 until n).toList()) validation("order must be a permutation of 0..${n - 1}", "order")
        next[body.dayKey] = body.order
    }
    ProgramInstances.update({ ProgramInstances.id eq id }) {
        it[dayOrder] = AppJson.encodeToString(DAY_ORDER_SERIALIZER, next)
        it[updatedAt] = Times.now()
    }
    return DayOrderResponse(next)
}

private fun Rule?.kind() = (this ?: Rule.NoRule)::class

/**
 * 키별 연속·단계·보류 값 필드. 상태 JSON 을 이름으로 다뤄, 엔진에 새 필드가 생겨도(A1: successStreak·periodResult)
 * 목록에 있으면 함께 비워진다.
 */
private val PER_KEY_FIELDS = listOf("stage", "failStreak", "successStreak", "periodResult", "pendingTmDelta", "ladderIndex", "ladderTarget", "durationAdd")

private fun clearKeys(state: ProgramState, keys: Set<String>): ProgramState {
    if (keys.isEmpty()) return state
    val json = AppJson.encodeToJsonElement(ProgramState.serializer(), state) as JsonObject
    val cleaned = JsonObject(
        json.mapValues { (name, v) -> if (name in PER_KEY_FIELDS && v is JsonObject) JsonObject(v.filterKeys { it !in keys }) else v },
    )
    return AppJson.decodeFromJsonElement(ProgramState.serializer(), cleaned)
}

/**
 * 4절 + 9.5절: 진행 중 인스턴스의 정의를 바꾼다(다음 회차부터).
 * 호출자는 dbQuery 안에서 부른다. 새 초기 상태 = 지금 상태 + 정의 변화 보정 + 본문 값.
 */
internal fun Transaction.replaceInstanceDefinition(
    engine: ProgramCalculator, uid: UUID, id: UUID, newDef: ProgramDefinition,
    tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double> = emptyMap(),
    /** 종목이 바뀐 슬롯 키: 이전 종목의 working·연속 기록을 비운다(본문 working 이 있으면 그 값) */
    resetKeys: Set<String> = emptySet(),
    /** program-history.md 0절: 변경 주체(이력용) */
    actor: com.fitlog.program.history.ChangeActor = com.fitlog.program.history.ChangeActor.USER,
    /** 이력 종류. SWAP·되돌리기처럼 호출자가 따로 남기면 null (program-history.md 3절) */
    recordKind: String? = com.fitlog.program.history.ChangeKind.DEFINITION,
    /** false 면 요일 다시 얹기를 하지 않는다(되돌리기처럼 저장된 정의를 그대로 복원할 때) */
    keepWeekdays: Boolean = true,
): Instance {
    lockUser(uid)
    val row = ownInstance(uid, id)
    // 최신 정의 적용이면 이 진행에서 따로 정한 요일은 지킨다(instance-weekdays.md 4절)
    @Suppress("NAME_SHADOWING")
    val newDef = if (keepWeekdays) keepInstanceWeekdays(row, InstanceCtx(row).definition, newDef, keepMissing = actor.kind == com.fitlog.program.history.ChangeActor.Kind.AI) else newDef
    (tm.entries + working.entries + e1rm.entries).forEach { (k, v) ->
        if (!v.isFinite() || v < 0 || v > 9999.99) validation("weight must be between 0 and 9999.99", "tm.$k")
    }
    val cur = replayInstance(engine, row) // 최신 상태(FIXED_DATE 자동 건너뛰기 포함)
    val ctx = InstanceCtx(loadInstanceRow(uid, id)!!)
    val s = cur.state
    val n = s.seq
    val unfinished = WorkoutSessions.selectAll().where {
        (WorkoutSessions.programInstanceId eq id) and (WorkoutSessions.planSeq eq (n + 1)) and
            WorkoutSessions.endedAt.isNull() and WorkoutSessions.deletedAt.isNull()
    }.any()
    if (unfinished) conflict("진행 중인 회차를 끝내거나 지운 뒤 바꾸세요")

    val oldDef = ctx.definition
    if (ctx.policy == com.fitlog.engine.SkipPolicy.FIXED_DATE) requireWeekdays(newDef, "definition")
    val tmNew = s.tm + tm
    val workingNew = s.working.filterKeys { it !in resetKeys || it in working } + working
    val e1rmNew = s.e1rm + e1rm
    val missing = ArrayList<ErrorDetail>()
    val optional = engine.optionalInputs(newDef)
    engine.requiredInputs(newDef).forEach { (key, need) ->
        if (key in optional) return@forEach
        when (need) {
            Needs.TM -> if (key !in tmNew) missing += ErrorDetail("/tm/$key", "tm.$key is required")
            Needs.WORKING -> if (key !in workingNew) missing += ErrorDetail("/working/$key", "working.$key is required")
            Needs.E1RM -> {}
        }
    }
    engine.requiredE1rm(newDef).forEach { key ->
        if (key !in e1rmNew) missing += ErrorDetail("/e1rm/$key", "e1rm.$key is required")
    }
    if (missing.isNotEmpty()) {
        throw ApiException(ErrorCode.VALIDATION_FAILED, "missing inputs: " + missing.joinToString { it.path }, details = missing)
    }

    val oldNextKey = oldDef.days.getOrNull(s.nextDayIndex)?.key
    val newPhases = newDef.phases
    val phase = if (newPhases != null) s.phase.coerceIn(0, newPhases.lastIndex) else 0
    // 단계가 있으면 그 단계의 날 안에서 이어 가고(못 찾으면 단계의 첫 날), 주는 단계 주 수를 넘지 않게
    val nextIndex = (if (newPhases != null) {
        val phaseDays = newPhases[phase].days
        newDef.days.indexOfFirst { it.key == oldNextKey && it.key in phaseDays }.takeIf { it >= 0 }
            ?: newDef.days.indexOfFirst { it.key == phaseDays.first() }
    } else newDef.days.indexOfFirst { it.key == oldNextKey }.takeIf { it >= 0 })
        ?: min(s.nextDayIndex, newDef.days.size - 1).coerceAtLeast(0)
    val week = when {
        newPhases != null -> if (s.week > newPhases[phase].weeks) 1 else s.week
        newDef.cycleWeeks != null && s.week > newDef.cycleWeeks!! -> 1
        else -> s.week
    }
    val changedKeys = (oldDef.progression.keys + newDef.progression.keys)
        .filter { oldDef.progression[it].kind() != newDef.progression[it].kind() }.toSet()
    val base = clearKeys(s, changedKeys + resetKeys)
    val initial = base.copy(tm = tmNew, working = workingNew, e1rm = e1rmNew, nextDayIndex = nextIndex, week = week, phase = phase)
    val stateJson = AppJson.encodeToString(ProgramState.serializer(), initial)

    // 지금까지의 조정은 새 초기 상태에 이미 들어 있다
    ProgramAdjustments.deleteWhere { (instanceId eq id) and (afterSeq lessEq n) }
    // 1-4: 새 정의가 프로그램 현재 정의와 같으면 현재 revision, 아니면 null(인스턴스만 고친 것)
    val newRevision = definitionRevisionFor(row[ProgramInstances.programId], newDef)
    val newDefText = AppJson.encodeToString(newDef)
    if (recordKind != null) {
        recordInstanceChange(
            id, uid, recordKind, actor,
            definitionJson(row[ProgramInstances.definition], row[ProgramInstances.definitionRevision]),
            definitionJson(newDefText, newRevision),
        )
    }
    ProgramInstances.update({ ProgramInstances.id eq id }) {
        it[definition] = newDefText
        it[definitionRevision] = newRevision
        it[initialState] = stateJson
        it[state] = stateJson
        it[stateSeq] = n
        it[baseSeq] = n
        it[baseDate] = cur.lastEventDate
        it[dayOrder] = "{}"
        it[updatedAt] = Times.now()
    }
    replayInstance(engine, loadInstanceRow(uid, id)!!)
    return instanceView(engine, loadInstanceRow(uid, id)!!, withDefinition = true)
}

/** 4절 종목 교체: lifts[liftKey].exercise 만 바꾼 정의로 교체 */
internal fun Transaction.swapInstanceLift(
    engine: ProgramCalculator, uid: UUID, id: UUID, body: SwapLift,
    actor: com.fitlog.program.history.ChangeActor = com.fitlog.program.history.ChangeActor.USER,
): Instance {
    lockUser(uid)
    val ctx = InstanceCtx(ownInstance(uid, id))
    val lift = ctx.definition.lifts[body.liftKey] ?: validation("unknown liftKey", "liftKey")
    if (!visibleExercise(uid, body.exerciseId)) notFound("exercise not found")
    if (lift.ladder != null) validation("a ladder lift steps up by its own rule and cannot be swapped", "liftKey")
    // 슬롯이면 같은 검사: 주동근이 muscles 안(type 필터가 있으면 그 안)
    val isSlot = lift.slot != null
    if (isSlot) requireSlotExercise(uid, body.liftKey, lift, body.exerciseId, "exerciseId")
    val changed = isSlot && lift.exercise.id != body.exerciseId.toString()
    val oldDef = ctx.definition
    val newDef = ctx.definition.copy(
        lifts = ctx.definition.lifts + (body.liftKey to lift.copy(exercise = ExerciseRef(id = body.exerciseId.toString()))),
    )
    // SWAP 한 줄만 남긴다(DEFINITION 은 따로 남기지 않음)
    val before = swapJson(body.liftKey, lift.exercise.id, oldDef)
    val out = replaceInstanceDefinition(
        engine, uid, id, newDef,
        tm = body.tm?.let { mapOf(body.liftKey to it) } ?: emptyMap(),
        working = body.working?.let { mapOf(body.liftKey to it) } ?: emptyMap(),
        e1rm = body.e1rm?.let { mapOf(body.liftKey to it) } ?: emptyMap(),
        resetKeys = if (changed) setOf(body.liftKey) else emptySet(),
        actor = actor, recordKind = null,
    )
    recordInstanceChange(id, uid, com.fitlog.program.history.ChangeKind.SWAP, actor, before, swapJson(body.liftKey, body.exerciseId.toString(), newDef))
    return out
}

/**
 * contracts/v1.2/instance-weekdays.md 1절: 정의 사본의 요일만 바뀐 [newDef] 를 저장한다(호출자가 applyWeekdays 로 만든다).
 * 무게·필수 입력 검사와 '진행 중 회차 → 충돌' 규칙은 쓰지 않는다(요일 값만 바뀐다). 정의가 실제로 바뀌었으면
 * DEFINITION 이력 한 건(되돌리기 가능), 아직 안 한 회차의 옮긴 날짜(plan-move)는 지운다.
 * [anchorToday]: FIXED_DATE 가 되는 경우 예정일 기준일을 어제 이상으로 올려, 요일을 바꾼 것 때문에 지난 날짜가 새로 자동 건너뜀이 되지 않게 한다.
 */
internal fun Transaction.storeInstanceWeekdays(
    engine: ProgramCalculator, uid: UUID, id: UUID, newDef: ProgramDefinition, anchorToday: Boolean,
    actor: com.fitlog.program.history.ChangeActor = com.fitlog.program.history.ChangeActor.USER,
) {
    val before = ownInstance(uid, id)
    val seq = replayInstance(engine, before).state.seq // 아직 안 한 회차 = planSeq > seq
    val row = loadInstanceRow(uid, id)!!
    val ctx = InstanceCtx(row)
    val changed = newDef != ctx.definition
    if (changed) {
        val newRevision = definitionRevisionFor(row[ProgramInstances.programId], newDef)
        val newDefText = AppJson.encodeToString(newDef)
        recordInstanceChange(
            id, uid, com.fitlog.program.history.ChangeKind.DEFINITION, actor,
            definitionJson(row[ProgramInstances.definition], row[ProgramInstances.definitionRevision]),
            definitionJson(newDefText, newRevision),
        )
        clearPlanDatesAfter(id, seq)
        ProgramInstances.update({ ProgramInstances.id eq id }) {
            it[definition] = newDefText
            it[definitionRevision] = newRevision
            it[updatedAt] = Times.now()
        }
    }
    if (anchorToday) {
        // 예정일 기준일(마지막 반영일 또는 교체 시점)이 어제보다 앞이면 어제로 올린다. 시작일이 미래면 그대로
        val yesterday = InstanceClock.today(ctx.tz).minusDays(1)
        val last = loadReplayData(ctx).lastDate() ?: ctx.startDate.minusDays(1)
        if (yesterday.isAfter(last)) {
            ProgramInstances.update({ ProgramInstances.id eq id }) { it[baseDate] = yesterday }
        }
    }
}

private fun Transaction.clearPlanDatesAfter(id: UUID, seq: Int) {
    ProgramPlanDates.deleteWhere { (ProgramPlanDates.instanceId eq id) and (ProgramPlanDates.planSeq greater seq) }
}

/** 요일을 새로 정할 때 아직 안 한 회차의 옮긴 날짜(plan-move)를 지운다(정의 교체와 함께 요일을 줄 때) */
internal fun Transaction.clearUpcomingPlanDates(engine: ProgramCalculator, uid: UUID, id: UUID) {
    val seq = replayInstance(engine, ownInstance(uid, id)).state.seq
    clearPlanDatesAfter(id, seq)
}

/**
 * contracts/v1.2/instance-weekdays.md 7절: 이 진행의 요일을 원본 프로그램의 기본 요일로도 저장한다(새 revision).
 * 내 프로그램이 아니거나(기본 템플릿·지운 것) 원본의 날 키·요일 규칙과 안 맞으면 저장하지 않고 false.
 * 요일만 바뀐 revision 이라, 이전 revision 을 따르던 진행은 '원본이 바뀜'이 되지 않게 새 revision 으로 옮긴다.
 */
internal fun Transaction.saveWeekdaysToProgram(
    engine: ProgramCalculator, uid: UUID, instanceId: UUID,
    actor: com.fitlog.program.history.ChangeActor = com.fitlog.program.history.ChangeActor.USER,
): Boolean {
    val row = ownInstance(uid, instanceId)
    val pid = row[ProgramInstances.programId]
    val p = Programs.selectAll().where { (Programs.id eq pid) and Programs.deletedAt.isNull() }.singleOrNull() ?: return false
    if (p[Programs.ownerId] != uid) return false
    val stored = runCatching { AppJson.decodeFromString<ProgramDefinition>(p[Programs.definition]) }.getOrNull() ?: return false
    val keys = stored.days.map { it.key }.toSet()
    val wanted = InstanceCtx(row).definition.days.mapNotNull { d -> d.weekday?.takeIf { d.key in keys }?.let { d.key to it } }.toMap()
    if (wanted.isEmpty()) return false
    val next = try { applyWeekdays(stored, wanted) } catch (e: WeekdayException) { return false }
    if (next == stored) return true
    val oldRev = p[Programs.revision]
    val res = applyProgramUpdate(engine, uid, pid, p[Programs.name], next, actor, null, null)
    ProgramInstances.update({ (ProgramInstances.programId eq pid) and (ProgramInstances.definitionRevision eq oldRev) }) {
        it[definitionRevision] = res.revision
    }
    return true
}
