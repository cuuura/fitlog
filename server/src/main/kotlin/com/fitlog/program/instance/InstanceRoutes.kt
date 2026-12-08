package com.fitlog.program.instance

import com.fitlog.trainer.assignedByOf
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.ProgramAccessories
import com.fitlog.core.ProgramAdjustments
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramSkips
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.listInstanceChanges
import com.fitlog.program.history.revertInstanceChange
import com.fitlog.program.history.ChangeKind
import com.fitlog.program.history.adjustValuesJson
import com.fitlog.program.history.recordInstanceChange
import com.fitlog.program.history.startValuesJson
import com.fitlog.program.history.statusJson
import com.fitlog.program.history.programRevisionInfo
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.ChangeSeq
import com.fitlog.core.dbQuery
import com.fitlog.core.clearMemo
import com.fitlog.core.lockUser
import com.fitlog.core.memoized
import com.fitlog.core.readMemo
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.EngineSettings
import com.fitlog.engine.OnEnd
import com.fitlog.engine.OnEndType
import com.fitlog.engine.Needs
import com.fitlog.engine.PlannedDay
import com.fitlog.engine.PlannedExercise
import com.fitlog.location.locationCheck
import com.fitlog.location.machineContext
import com.fitlog.engine.PlannedSet
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramState
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.SimEvent
import com.fitlog.engine.SimScenario
import com.fitlog.engine.SimulatedDay
import com.fitlog.engine.SkipPolicy
import com.fitlog.engine.simulate
import com.fitlog.program.Durations
import com.fitlog.session.checkTz
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import org.jetbrains.exposed.sql.Op
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.notInList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.util.UUID

private val STATUSES = setOf("ACTIVE", "PAUSED", "FINISHED")

internal fun conflict(msg: String, field: String? = null): Nothing = throw ApiException(ErrorCode.CONFLICT, msg, field)

private fun parseSkipPolicy(s: String, field: String = "skipPolicy"): SkipPolicy =
    runCatching { SkipPolicy.valueOf(s) }.getOrNull() ?: validation("$field must be SHIFT or FIXED_DATE", field)

internal fun requireWeekdays(def: ProgramDefinition, field: String = "skipPolicy") {
    val bad = def.days.indexOfFirst { weekdayOf(it.weekday) == null }
    if (bad >= 0) validation("FIXED_DATE requires weekday on every day (days[$bad] has none)", field)
}

private fun ProgramState.toView() = InstanceState(tm, working, stage, failStreak, week, cycle, seq, e1rm)

/** 정의만으로 정해지는 전체 주 수: phases 의 주 합계 또는 durationWeeks. 끝이 없으면 null */
internal fun totalWeeksOf(def: ProgramDefinition): Int? = def.phases?.sumOf { it.weeks } ?: def.durationWeeks

internal fun phaseInfoOf(def: ProgramDefinition, state: ProgramState): PhaseInfo? {
    val phases = def.phases ?: return null
    val i = state.phase.coerceIn(0, phases.lastIndex)
    val ph = phases[i]
    return PhaseInfo(i, ph.key, ph.name, state.week.coerceAtMost(ph.weeks), ph.weeks, phases.size)
}

/** 엔진 계획 한 회차 + 예정일(FIXED_DATE 계산값 또는 옮긴 날짜) + 옮김 여부와 원래 날짜(FIXED_DATE 만) */
internal data class PlanRow(
    val day: PlannedDay, val scheduled: LocalDate?, val moved: Boolean = false, val originalDate: LocalDate? = null,
    /** 시나리오 미리보기(precision-stage3.md 3절): 첫 회차가 아니면 true, 그 회차 뒤 엔진 변화 요약 */
    val projected: Boolean = false, val events: List<SimEvent> = emptyList(),
)

/**
 * 인스턴스·DB 없이 계산하는 계획. FIXED_DATE 예정일은 첫 회차가 anchor 다음 날(없으면 startDate 당일)부터
 * 그 날 weekday 를 찾고, 다음 회차는 앞 예정일 다음 날부터 찾는다.
 * SHIFT 는 예정일이 없지만, 아직 한 회차도 반영 안 됐고(state.seq == 0) startDate 가 [today] 보다 미래면
 * 첫 회차(i == 0)만 startDate(그 날에 요일이 있으면 startDate 부터 그 요일의 첫 날)로 잡는다. [today] 가 null 이면 이 규칙을 쓰지 않는다.
 */
internal fun planRows(
    engine: ProgramCalculator, def: ProgramDefinition, policy: SkipPolicy, startDate: LocalDate,
    state: ProgramState, count: Int, anchor: LocalDate?, settings: EngineSettings,
    dayOrder: Map<String, List<Int>> = emptyMap(),
    overrides: Map<Int, LocalDate> = emptyMap(),
    today: LocalDate? = null,
    scenario: SimScenario = SimScenario.HOLD, failEvery: Int? = null,
): List<PlanRow> {
    val futureStart = policy == SkipPolicy.SHIFT && state.seq == 0 && today != null && startDate.isAfter(today)
    var prev: LocalDate? = null
    val sim: List<SimulatedDay> = if (scenario == SimScenario.HOLD) engine.plan(def, state, count, settings).map { SimulatedDay(it, false, emptyList()) }
    else ProgramEngine.simulate(def, state, scenario, count, settings, failEvery)
    return sim.mapIndexed { i, sd ->
        val p = sd.day
        val scheduled = if (policy == SkipPolicy.FIXED_DATE) {
            weekdayOf(def.days.getOrNull(p.dayIndex)?.weekday)?.let { wd ->
                val from = if (i == 0) (anchor?.plusDays(1) ?: startDate) else prev!!.plusDays(1)
                nextOnOrAfter(from, wd).also { prev = it }
            }
        } else if (futureStart && i == 0) {
            // 미래 시작일: 첫 회차 날에 요일이 있으면 시작일부터 그 요일의 첫 날(2026-12-05 사용자 결정), 없으면 시작일
            weekdayOf(def.days.getOrNull(p.dayIndex)?.weekday)?.let { nextOnOrAfter(startDate, it) } ?: startDate
        } else null
        // 옮긴 날짜(plan-move.md)는 계산값을 대신한다. 뒤 회차의 계산(prev)은 옮기기 전 날짜 기준 그대로
        val moved = overrides[p.planSeq]
        PlanRow(
            if (dayOrder[p.dayKey].isNullOrEmpty()) p else p.copy(exercises = applyDayOrder(p.exercises, dayOrder[p.dayKey])),
            moved ?: scheduled, moved != null, if (moved != null) scheduled else null,
            sd.projected, sd.events,
        )
    }
}

/** 계획 + 인스턴스 보조운동 + (FIXED_DATE) 예정일. 호출자는 state 가 최신이라고 보장한다 */
internal fun Transaction.plannedWorkouts(
    engine: ProgramCalculator, ctx: InstanceCtx, state: ProgramState, count: Int, anchor: LocalDate?,
    feasibility: Boolean = true,
    /** 기구 2단계: 주면 현재 장소 대신 이 장소로 기구·단계를 계산한다(설정은 안 바꿈) */
    locationId: UUID? = null,
): List<PlannedWorkout> {
    val settings = engineSettings(ctx.userId, ctx.definition, locationId)
    val machines = machineContext(ctx.userId, locationId)
    val rows = planRows(engine, ctx.definition, ctx.policy, ctx.startDate, state, count, anchor, settings, ctx.dayOrder, planDateOverrides(ctx.id), InstanceClock.today(ctx.tz))
    if (rows.isEmpty()) return emptyList()
    val accessories = memoized(Pair("accessories", ctx.id)) {
        ProgramAccessories.selectAll()
            .where { (ProgramAccessories.instanceId eq ctx.id) and ProgramAccessories.deletedAt.isNull() }
            .orderBy(ProgramAccessories.position to SortOrder.ASC, ProgramAccessories.id to SortOrder.ASC)
            .toList()
    }.groupBy { it[ProgramAccessories.dayKey] }
    val expected: List<LocalDate>? = if (ctx.policy == SkipPolicy.SHIFT) {
        val lastStarted = memoized(Pair("last_workout", ctx.id)) {
            WorkoutSessions.select(WorkoutSessions.startedAt)
                .where { (WorkoutSessions.programInstanceId eq ctx.id) and WorkoutSessions.deletedAt.isNull() and WorkoutSessions.planSeq.isNotNull() }
                .orderBy(WorkoutSessions.startedAt to SortOrder.DESC).limit(1).firstOrNull()
                ?.get(WorkoutSessions.startedAt)
        }
        val lastWorkout = lastStarted?.atZone(java.time.ZoneId.of(ctx.tz))?.toLocalDate()
        val from = listOfNotNull(InstanceClock.today(ctx.tz), lastWorkout?.plusDays(1), ctx.startDate).max()
        estimateShiftDates(ctx.definition, rows.map { ShiftRowInput(it.day.dayIndex, it.day.phaseKey, it.scheduled) }, from, lastWorkout)
    } else null
    val built = rows.mapIndexed { idx, (p, scheduled, moved, original) ->
        val acc = accessories[p.dayKey].orEmpty().map { a ->
            val aid = a[ProgramAccessories.id]
            val w = a[ProgramAccessories.weightKg]?.toDouble()
            PlannedExercise(
                key = "acc:$aid",
                exerciseId = a[ProgramAccessories.exerciseId].toString(),
                accessory = true,
                sets = (0 until a[ProgramAccessories.sets]).map { j ->
                    PlannedSet("acc:$aid.$j", a[ProgramAccessories.reps], w, isAmrap = false, isWarmup = false)
                },
            )
        }
        val exercises = p.exercises + acc
        PlannedWorkout(
            instanceId = ctx.id, planSeq = p.planSeq, dayIndex = p.dayIndex, dayKey = p.dayKey, dayName = p.dayName,
            week = p.week, cycle = p.cycle, scheduledDate = scheduled?.toString(), confirmed = p.confirmed,
            moved = moved, originalDate = original?.toString(), expectedDate = expected?.get(idx)?.toString(),
            weekday = ctx.definition.days.getOrNull(p.dayIndex)?.weekday,
            exercises = exercises, estimatedMinutes = Durations.estimateMinutes(exercises),
            phaseKey = p.phaseKey, phaseName = p.phaseName,
        )
    }
    // 1RM 은 이 요청의 계획 전체에서 종목마다 한 번만 읽는다(contracts/v1.2/start-from-1rm.md 2절)
    val oneRms = if (feasibility) oneRmsFor(ctx.userId, settings, built.flatMap { it.exercises }) else emptyMap()
    // 불가능 처방 검사는 기준 기구 무게(엔진 무게)로 먼저 하고, 그 뒤에 기구 비율을 적용한다(gym-machine-stage4-ratio.md 3-1)
    return built.map { w ->
        val checked = if (oneRms.isEmpty()) w.exercises else annotateFeasibility(w.exercises, oneRms, settings)
        w.copy(exercises = annotatePlates(annotateMachines(checked, machines, settings), settings))
    }
}

/**
 * 인스턴스 응답. FIXED_DATE 는 조회 때마다 replay(지난 예정일 자동 건너뛰기 포함)로 최신 상태를 만들고,
 * SHIFT 는 저장된 state 캐시를 쓴다. 호출자는 lockUser 를 먼저 호출한다.
 */
internal fun Transaction.instanceView(engine: ProgramCalculator, row: ResultRow, withNext: Boolean = true, withDefinition: Boolean = false): Instance {
    var r = row
    var state: ProgramState
    var anchor: LocalDate? = null
    if (r[ProgramInstances.skipPolicy] == "FIXED_DATE") {
        val res = replayInstance(engine, r)
        clearMemo() // replay 는 쓴다(상태·자동 건너뛰기·종료 처리): 읽기 메모를 믿지 않는다
        state = res.state
        anchor = res.lastEventDate
        r = loadInstanceRow(r[ProgramInstances.userId], r[ProgramInstances.id])!!
    } else {
        state = AppJson.decodeFromString(r[ProgramInstances.state])
    }
    val ctx = InstanceCtx(r)
    val rev = programRevisionInfo(r)
    val next = if (withNext) plannedWorkouts(engine, ctx, state, 1, anchor).firstOrNull() else null
    return Instance(
        id = ctx.id, programId = r[ProgramInstances.programId], name = ctx.definition.name, status = ctx.status,
        skipPolicy = ctx.policy.name, startDate = ctx.startDate.toString(), state = state.toView(), next = next,
        dayOrder = ctx.dayOrder,
        weekdays = ctx.definition.days.mapNotNull { d -> d.weekday?.let { d.key to it } }.toMap(),
        definition = if (withDefinition) AppJson.parseToJsonElement(r[ProgramInstances.definition]) else null,
        phase = phaseInfoOf(ctx.definition, state), weeksDone = state.weeksDone, totalWeeks = totalWeeksOf(ctx.definition),
        finishedAt = ctx.finishedAt?.toString(), previousInstanceId = r[ProgramInstances.previousInstanceId],
        nextInstanceId = memoized(Pair("next_instance", ctx.id)) {
            ProgramInstances.select(ProgramInstances.id)
                .where { (ProgramInstances.previousInstanceId eq ctx.id) and ProgramInstances.deletedAt.isNull() }.limit(1)
                .firstOrNull()?.get(ProgramInstances.id)
        },
        nextError = r[ProgramInstances.nextError],
        result = if (ctx.status == "FINISHED" && ctx.finishedAt != null) finishedResult(ctx, state, r) else null,
        assignedBy = assignedByOf(r[ProgramInstances.assignedBy]),
        definitionRevision = if (rev != null) r[ProgramInstances.definitionRevision] else null,
        programRevision = rev?.revision,
        stale = rev?.stale ?: false,
        sameProgramActive = if (ctx.status == "FINISHED") emptyList() else memoized(Pair("same_program_active", ctx.id)) {
            ProgramInstances.select(ProgramInstances.id)
                .where {
                    (ProgramInstances.userId eq r[ProgramInstances.userId]) and (ProgramInstances.programId eq r[ProgramInstances.programId]) and
                        (ProgramInstances.id neq ctx.id) and ProgramInstances.deletedAt.isNull() and
                        (ProgramInstances.status inList listOf("ACTIVE", "PAUSED"))
                }
                .orderBy(ProgramInstances.createdAt to SortOrder.ASC, ProgramInstances.id to SortOrder.ASC)
                .map { it[ProgramInstances.id].toString() }
        },
    )
}

/**
 * 프로그램 조회 범위: 기본 템플릿 + uid 소유. extraOwner 가 있으면 그 사용자(트레이너 본인) 프로그램도 읽을 수 있다
 * (트레이너가 회원 기준으로 시작 화면을 계산할 때, 아직 배정 전인 트레이너의 프로그램을 원본으로 쓴다).
 */
internal fun visiblePrograms(uid: UUID, extraOwner: UUID? = null): Op<Boolean> {
    val base = Programs.ownerId.isNull() or (Programs.ownerId eq uid)
    return if (extraOwner == null) base else base or (Programs.ownerId eq extraOwner)
}

internal fun Transaction.ownInstance(userId: UUID, id: UUID): ResultRow =
    loadInstanceRow(userId, id) ?: notFound("program instance not found")

internal fun Transaction.visibleExercise(userId: UUID, id: UUID): Boolean =
    Exercises.selectAll().where {
        (Exercises.id eq id) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq userId))
    }.any()

/**
 * 시작 때 바꾸기(phases-rpe.md 2절): durationWeeks(1~104, phases 있는 정의엔 400)와 onEnd 를 정의 사본에 넣는다.
 * onEnd 는 끝이 있는 정의(phases 또는 durationWeeks)에만, NEXT_PROGRAM 은 내가 볼 수 있는 프로그램만 가리킬 수 있다.
 */
internal fun applyEnd(uid: UUID, def: ProgramDefinition, durationWeeks: Int?, onEnd: OnEnd?): ProgramDefinition {
    if (durationWeeks == null && onEnd == null) return def
    if (durationWeeks != null) {
        if (durationWeeks !in 1..104) validation("durationWeeks must be between 1 and 104", "durationWeeks")
        if (def.phases != null) validation("durationWeeks cannot be used with a program that has phases", "durationWeeks")
    }
    val out = def.copy(durationWeeks = durationWeeks ?: def.durationWeeks, onEnd = onEnd ?: def.onEnd)
    if (onEnd != null) {
        if (out.phases == null && out.durationWeeks == null) validation("onEnd requires phases or durationWeeks", "onEnd")
        if (onEnd.type == OnEndType.NEXT_PROGRAM) {
            val target = onEnd.programId?.let { runCatching { UUID.fromString(it) }.getOrNull() }
                ?: validation("onEnd.programId must be a UUID", "onEnd.programId")
            val visible = Programs.selectAll().where {
                (Programs.id eq target) and Programs.deletedAt.isNull() and (Programs.ownerId.isNull() or (Programs.ownerId eq uid))
            }.any()
            if (!visible) validation("unknown program", "onEnd.programId")
        } else if (onEnd.programId != null) validation("programId is only for NEXT_PROGRAM", "onEnd.programId")
    }
    return out
}

/** 시작·미리 계산이 같이 쓰는 검증 결과 */
private class StartPrep(
    val program: ResultRow, val def: ProgramDefinition, val definitionText: String, val policy: SkipPolicy,
    val initial: ProgramState,
)

/** 시작과 preview 의 공용 검증(DB 쓰기 없음). 프로그램 조회·weekdays 적용·FIXED_DATE 요일·무게 범위·필수 입력·초기 상태 */
private fun Transaction.prepareStart(
    engine: ProgramCalculator, uid: UUID, programId: UUID, policy: SkipPolicy,
    tm: Map<String, Double>, working: Map<String, Double>, weekdays: Map<String, String>,
    e1rm: Map<String, Double> = emptyMap(), durationWeeks: Int? = null, onEnd: OnEnd? = null,
    slotChoices: Map<String, UUID> = emptyMap(), extraProgramOwner: UUID? = null,
): StartPrep {
    val program = Programs.selectAll().where {
        (Programs.id eq programId) and Programs.deletedAt.isNull() and visiblePrograms(uid, extraProgramOwner)
    }.singleOrNull() ?: validation("unknown program", "programId")
    val stored: ProgramDefinition = try {
        AppJson.decodeFromString(program[Programs.definition])
    } catch (e: IllegalArgumentException) {
        throw IllegalStateException("stored program definition is invalid: ${program[Programs.id]}", e)
    }
    val withWeekdays = try {
        applyWeekdays(stored, weekdays)
    } catch (e: WeekdayException) {
        validation(e.message ?: "invalid weekdays", e.field)
    }.let { d -> if (weekdays.isEmpty()) inheritWeekdays(uid, programId, d) else d }
    val def = applySlotChoices(uid, applyEnd(uid, withWeekdays, durationWeeks, onEnd), slotChoices)
    val defText = if (def == stored) program[Programs.definition] else AppJson.encodeToString(ProgramDefinition.serializer(), def)
    if (policy == SkipPolicy.FIXED_DATE) requireWeekdays(def)

    (tm.entries + working.entries + e1rm.entries).forEach { (k, v) ->
        if (!v.isFinite() || v < 0 || v > 9999.99) validation("weight must be between 0 and 9999.99", "tm.$k")
    }
    val optionalKeys = engine.optionalInputs(def)
    engine.requiredInputs(def).forEach { (key, need) ->
        if (key in optionalKeys) return@forEach
        when (need) {
            Needs.TM -> if (key !in tm) validation("tm.$key is required", "tm.$key")
            Needs.WORKING -> if (key !in working) validation("working.$key is required", "working.$key")
            Needs.E1RM -> {}
        }
    }
    engine.requiredE1rm(def).forEach { key -> if (key !in e1rm) validation("e1rm.$key is required", "e1rm.$key") }
    val initial = try {
        engine.initialState(def, tm, working, e1rm, engineSettings(uid, def))
    } catch (e: IllegalArgumentException) {
        validation(e.message ?: "invalid initial values", "tm")
    }
    return StartPrep(program, def, defText, policy, initial)
}

/** scenario 문자열(없으면 HOLD)과 failEvery(FAIL_EVERY 일 때 2~6) 검증 */
internal fun parseScenario(raw: String?, failEvery: Int?): SimScenario {
    val sc = if (raw == null) SimScenario.HOLD else SimScenario.entries.firstOrNull { it.name == raw.uppercase() }
        ?: validation("scenario must be HOLD, ALL_SUCCESS, ALL_FAIL or FAIL_EVERY", "scenario")
    if (sc == SimScenario.FAIL_EVERY && (failEvery == null || failEvery !in 2..6)) validation("failEvery must be between 2 and 6", "failEvery")
    return sc
}

private fun parseStartDate(s: String): LocalDate = try {
    LocalDate.parse(s)
} catch (e: DateTimeParseException) {
    validation("startDate must be yyyy-MM-dd", "startDate")
}

/** [assignedBy] 가 있으면 트레이너 배정(v2.0)으로 기록한다. uid 는 회원 */
/**
 * instance-weekdays.md 6절: 요일 없는 프로그램을 요일 없이 다시 시작하면, 같은 프로그램의 가장 최근 진행에서 정한 요일을 이어받는다
 * (AI 가 진행을 새로 만들면서 사용자가 정해 둔 요일이 사라지는 것을 막는다). 날 키가 같은 날만, 규칙에 어긋나면 이어받지 않는다.
 */
internal fun Transaction.inheritWeekdays(uid: UUID, programId: UUID, def: ProgramDefinition): ProgramDefinition {
    if (def.days.any { it.weekday != null }) return def
    val keys = def.days.map { it.key }.toSet()
    val prev = ProgramInstances.selectAll().where { (ProgramInstances.userId eq uid) and (ProgramInstances.programId eq programId) }
        .orderBy(ProgramInstances.createdAt, SortOrder.DESC).limit(5)
        .firstNotNullOfOrNull { r ->
            runCatching { AppJson.decodeFromString<ProgramDefinition>(r[ProgramInstances.definition]) }.getOrNull()
                ?.days?.mapNotNull { d -> d.weekday?.takeIf { d.key in keys }?.let { d.key to it } }?.toMap()?.takeIf { it.isNotEmpty() }
        } ?: return def
    return try { applyWeekdays(def, prev) } catch (e: WeekdayException) { def }
}

internal fun Transaction.startInstance(
    engine: ProgramCalculator, uid: UUID, body: StartInstance, assignedBy: UUID? = null,
    actor: ChangeActor = ChangeActor.USER,
): Instance {
    lockUser(uid)
    val existing = ProgramInstances.selectAll().where { ProgramInstances.id eq body.id }.singleOrNull()
    if (existing != null) {
        if (existing[ProgramInstances.userId] != uid || existing[ProgramInstances.deletedAt] != null) conflict("id already in use", "id")
        return instanceView(engine, existing) // 같은 id 재전송은 만들어진 그대로(멱등)
    }
    val startDate = parseStartDate(body.startDate)
    checkTz(body.tz)
    val policy = body.skipPolicy?.let { parseSkipPolicy(it) } ?: SkipPolicy.SHIFT
    val prep = prepareStart(engine, uid, body.programId, policy, body.tm, body.working, body.weekdays, body.e1rm, body.durationWeeks, body.onEnd, body.slotChoices)
    val initial = prep.initial
    val stateJson = AppJson.encodeToString(ProgramState.serializer(), initial)
    val now = Times.now()
    ProgramInstances.insert {
        it[id] = body.id
        it[userId] = uid
        it[programId] = body.programId
        it[definition] = prep.definitionText
        it[status] = "ACTIVE"
        it[skipPolicy] = policy.name
        it[ProgramInstances.startDate] = startDate
        it[tz] = body.tz
        it[initialState] = stateJson
        it[startState] = stateJson
        it[state] = stateJson
        it[stateSeq] = initial.seq
        it[createdAt] = now
        it[updatedAt] = now
        it[ProgramInstances.assignedBy] = assignedBy
        it[definitionRevision] = prep.program[Programs.revision]
    }
    recordInstanceChange(body.id, uid, ChangeKind.START, actor, null, startValuesJson(initial.tm, initial.working, initial.e1rm))
    return instanceView(engine, loadInstanceRow(uid, body.id)!!)
}

/** 시작 전 미리 계산. 저장하지 않는다(lockUser 도 하지 않음) */
internal fun Transaction.previewStart(
    engine: ProgramCalculator, uid: UUID, programId: UUID, body: PreviewRequest, extraProgramOwner: UUID? = null,
): PreviewResult {
    val visible = Programs.selectAll().where {
        (Programs.id eq programId) and Programs.deletedAt.isNull() and visiblePrograms(uid, extraProgramOwner)
    }.any()
    if (!visible) notFound("program not found")
    val tz = body.tz ?: "UTC"
    checkTz(tz)
    val startDate = body.startDate?.let(::parseStartDate) ?: InstanceClock.today(tz)
    val policy = body.skipPolicy?.let { parseSkipPolicy(it) } ?: SkipPolicy.SHIFT
    if (body.count !in 1..4) validation("count must be between 1 and 4", "count")
    val prep = prepareStart(engine, uid, programId, policy, body.tm, body.working, body.weekdays, body.e1rm, body.durationWeeks, body.onEnd, body.slotChoices, extraProgramOwner)
    val locId = body.locationId?.let { Ids.parse(it, "locationId") }
    val settings = engineSettings(uid, prep.def, locId)
    val machines = machineContext(uid, locId)
    val scenario = parseScenario(body.scenario, body.failEvery)
    val rows = planRows(engine, prep.def, policy, startDate, prep.initial, body.count, null, settings, today = InstanceClock.today(tz), scenario = scenario, failEvery = body.failEvery)
    val oneRms = oneRmsFor(uid, settings, rows.flatMap { it.day.exercises })
    val workouts = rows.map { (p0, scheduled, _, _, projected, events) ->
        val p = p0.copy(exercises = annotatePlates(annotateMachines(annotateFeasibility(p0.exercises, oneRms, settings), machines, settings), settings))
        PreviewWorkout(
            planSeq = p.planSeq, dayIndex = p.dayIndex, dayKey = p.dayKey, dayName = p.dayName, week = p.week, cycle = p.cycle,
            scheduledDate = scheduled?.toString(), confirmed = p.confirmed,
            estimatedMinutes = Durations.estimateMinutes(p.exercises), exercises = p.exercises,
            phaseKey = p.phaseKey, phaseName = p.phaseName,
            projected = if (projected) true else null, events = events.takeIf { it.isNotEmpty() },
        )
    }
    val tm = prep.initial.tm
    val working = prep.initial.working
    val derived = tm.keys.filter { it !in body.tm } + working.keys.filter { it !in body.working }
    return PreviewResult(workouts, PreviewInputs(tm, working, prep.initial.e1rm), derived.distinct(), locationCheck(uid, prep.def, locId))
}

/** adjust 로 바꿀 수 있는 키: 종류(tm·working·e1rm) → 상태에 있는 키 + 프로그램이 요구하는 키 */
internal fun adjustableKeys(engine: ProgramCalculator, def: ProgramDefinition, state: ProgramState): Map<String, Set<String>> {
    val needs = engine.requiredInputs(def)
    return mapOf(
        "tm" to (state.tm.keys + needs.filterValues { it == Needs.TM }.keys),
        "working" to (state.working.keys + needs.filterValues { it == Needs.WORKING }.keys),
        "e1rm" to (state.e1rm.keys + engine.requiredE1rm(def)),
    )
}

/** 쓸 수 없는 키 400 메시지: 쓸 수 있는 키 목록과, 다른 종류로 쓸 수 있는 키면 그 안내 */
internal fun unknownKeyMessage(kind: String, key: String, usable: Map<String, Set<String>>): String {
    val other = usable.entries.firstOrNull { it.key != kind && key in it.value }?.key
    val list = usable.getValue(kind).joinToString(", ").ifEmpty { "none" }
    return "unknown $kind key '$key'" + (if (other != null) " (this key is a $other key: pass it in $other)" else "") +
        "; usable $kind keys: $list"
}

internal fun Transaction.patchInstance(
    engine: ProgramCalculator, uid: UUID, id: UUID, body: PatchInstance, actor: ChangeActor = ChangeActor.USER,
): Instance {
    lockUser(uid)
    var row = ownInstance(uid, id)
    val status = body.status?.also { if (it !in STATUSES) validation("status must be ACTIVE, PAUSED or FINISHED", "status") }
    val policy = body.skipPolicy?.let { parseSkipPolicy(it) }
    val ctx = InstanceCtx(row)
    // 요일 먼저 적용 → 정책 검사(contracts/v1.2/instance-weekdays.md 1절)
    val newDef = try {
        applyWeekdays(ctx.definition, body.weekdays)
    } catch (e: WeekdayException) {
        validation(e.message ?: "invalid weekdays", e.field)
    }
    if (policy == SkipPolicy.FIXED_DATE) requireWeekdays(newDef)
    val adjust = body.adjust
    if (adjust != null) {
        if (adjust.tm.isEmpty() && adjust.working.isEmpty() && adjust.e1rm.isEmpty()) validation("adjust must have tm, working or e1rm values", "adjust")
        // 상태에 이미 있는 키 + 프로그램이 요구하는 키(첫 운동에서 정하기로 비워 둔 WORKING 등)를 바꿀 수 있다
        val usable = adjustableKeys(engine, ctx.definition, ctx.state)
        fun check(kind: String, values: Map<String, Double>) = values.forEach { (k, v) ->
            if (k !in usable.getValue(kind)) validation(unknownKeyMessage(kind, k, usable), "adjust.$kind.$k")
            if (!v.isFinite() || v < 0 || v > 9999.99) validation("weight must be between 0 and 9999.99", "adjust.$kind.$k")
        }
        check("e1rm", adjust.e1rm)
        check("tm", adjust.tm)
        check("working", adjust.working)
    }
    var needsReplay = false
    if (body.weekdays.isNotEmpty()) {
        storeInstanceWeekdays(engine, uid, id, newDef, anchorToday = (policy ?: ctx.policy) == SkipPolicy.FIXED_DATE, actor = actor)
        row = loadInstanceRow(uid, id)!!
        needsReplay = true
    }
    if (body.saveWeekdaysToProgram) {
        saveWeekdaysToProgram(engine, uid, id, actor)
        row = loadInstanceRow(uid, id)!!
        needsReplay = true
    }
    if (status != null || policy != null) {
        row = loadInstanceRow(uid, id)!!
        val nextStatus = status ?: row[ProgramInstances.status]
        val nextPolicy = policy?.name ?: row[ProgramInstances.skipPolicy]
        if (nextStatus != row[ProgramInstances.status] || nextPolicy != row[ProgramInstances.skipPolicy]) {
            recordInstanceChange(
                id, uid, ChangeKind.STATUS, actor,
                statusJson(row[ProgramInstances.status], row[ProgramInstances.skipPolicy]), statusJson(nextStatus, nextPolicy),
            )
        }
        ProgramInstances.update({ ProgramInstances.id eq id }) {
            status?.let { s -> it[ProgramInstances.status] = s }
            policy?.let { p -> it[skipPolicy] = p.name }
            it[updatedAt] = Times.now()
        }
        needsReplay = true
    }
    if (adjust != null) {
        // 현재 회차 수 뒤에 적용한다(조정 뒤에 쌓이는 회차는 조정된 값에서 이어진다)
        val replayed = replayInstance(engine, loadInstanceRow(uid, id)!!).state
        val seq = replayed.seq
        // 되돌리기용: 바꾸는 키의 조정 전 값(replay 한 현재 상태). 상태에 없던 키는 뺀다
        recordInstanceChange(
            id, uid, ChangeKind.ADJUST, actor,
            adjustValuesJson(adjust.tm.keys.associateWith { replayed.tm[it] }, adjust.working.keys.associateWith { replayed.working[it] }, adjust.e1rm.keys.associateWith { replayed.e1rm[it] }),
            adjustValuesJson(adjust.tm, adjust.working, adjust.e1rm),
        )
        ProgramAdjustments.insert {
            it[ProgramAdjustments.id] = Ids.newId()
            it[instanceId] = id
            it[afterSeq] = seq
            it[tm] = AppJson.encodeToString(adjust.tm)
            it[working] = AppJson.encodeToString(adjust.working)
            it[e1rm] = AppJson.encodeToString(adjust.e1rm)
            it[createdAt] = Times.now()
        }
        needsReplay = true
    }
    row = loadInstanceRow(uid, id)!!
    if (needsReplay) replayInstance(engine, row)
    return instanceView(engine, loadInstanceRow(uid, id)!!)
}

private fun Transaction.skipInstance(engine: ProgramCalculator, uid: UUID, id: UUID, planSeq: Int): Instance {
    lockUser(uid)
    val row = ownInstance(uid, id)
    if (row[ProgramInstances.status] == "FINISHED") conflict("instance is finished")
    val res = replayInstance(engine, row) // 최신 상태(FIXED_DATE 자동 건너뛰기 포함)로 확인
    if (planSeq != res.state.seq + 1) conflict("planSeq must be ${res.state.seq + 1}", "planSeq")
    val tz = row[ProgramInstances.tz]
    ProgramSkips.insert {
        it[ProgramSkips.id] = Ids.newId()
        it[instanceId] = id
        it[ProgramSkips.planSeq] = planSeq
        it[dayIndex] = res.state.nextDayIndex
        it[skippedOn] = InstanceClock.today(tz)
        it[auto] = false
        it[createdAt] = Times.now()
    }
    replayInstance(engine, loadInstanceRow(uid, id)!!)
    return instanceView(engine, loadInstanceRow(uid, id)!!)
}

internal fun Transaction.deleteInstance(uid: UUID, id: UUID) {
    lockUser(uid)
    val row = ProgramInstances.selectAll().where { ProgramInstances.id eq id }.singleOrNull() ?: return
    if (row[ProgramInstances.userId] != uid) notFound("program instance not found")
    // 하드 삭제. 연결된 세션은 남기고 연결만 끊는다(FK SET NULL 과 같은 결과지만, 앱이 pull 로 알 수 있게 server_seq 도 올린다)
    WorkoutSessions.update({ WorkoutSessions.programInstanceId eq id }) {
        it[programInstanceId] = null
        it[serverSeq] = ChangeSeq.next
    }
    ProgramInstances.deleteWhere { ProgramInstances.id eq id }
}

internal fun Transaction.accessories(id: UUID): List<Accessory> =
    ProgramAccessories.selectAll()
        .where { (ProgramAccessories.instanceId eq id) and ProgramAccessories.deletedAt.isNull() }
        .orderBy(ProgramAccessories.dayKey to SortOrder.ASC, ProgramAccessories.position to SortOrder.ASC, ProgramAccessories.id to SortOrder.ASC)
        .map {
            Accessory(
                it[ProgramAccessories.id], it[ProgramAccessories.dayKey], it[ProgramAccessories.exerciseId],
                it[ProgramAccessories.position], it[ProgramAccessories.sets], it[ProgramAccessories.reps],
                it[ProgramAccessories.weightKg]?.toDouble(),
            )
        }

private fun Transaction.replaceAccessories(uid: UUID, id: UUID, body: List<Accessory>): List<Accessory> {
    lockUser(uid)
    val ctx = InstanceCtx(ownInstance(uid, id))
    val dayKeys = ctx.definition.days.map { it.key }.toSet()
    val seen = HashSet<UUID>()
    body.forEachIndexed { i, a ->
        val p = "[$i]"
        if (!seen.add(a.id)) validation("duplicate id", "$p.id")
        if (a.dayKey !in dayKeys) validation("unknown dayKey", "$p.dayKey")
        if (a.position < 0) validation("position must be >= 0", "$p.position")
        if (a.sets !in 1..20) validation("sets must be 1..20", "$p.sets")
        if (a.reps !in 0..100) validation("reps must be 0..100", "$p.reps")
        a.weightKg?.let { if (!it.isFinite() || it < 0 || it > 9999.99) validation("weightKg must be between 0 and 9999.99", "$p.weightKg") }
        if (!visibleExercise(uid, a.exerciseId)) validation("unknown exercise", "$p.exerciseId")
        val other = ProgramAccessories.selectAll()
            .where { (ProgramAccessories.id eq a.id) and (ProgramAccessories.instanceId neq id) }.any()
        if (other) validation("id is used by another instance", "$p.id")
    }
    val now = Times.now()
    body.forEach { a ->
        val w = a.weightKg?.let { BigDecimal.valueOf(it).setScale(2, java.math.RoundingMode.HALF_UP) }
        val n = ProgramAccessories.update({ ProgramAccessories.id eq a.id }) {
            it[dayKey] = a.dayKey
            it[exerciseId] = a.exerciseId
            it[position] = a.position
            it[sets] = a.sets
            it[reps] = a.reps
            it[weightKg] = w
            it[updatedAt] = now
            it[deletedAt] = null
        }
        if (n == 0) ProgramAccessories.insert {
            it[ProgramAccessories.id] = a.id
            it[instanceId] = id
            it[dayKey] = a.dayKey
            it[exerciseId] = a.exerciseId
            it[position] = a.position
            it[sets] = a.sets
            it[reps] = a.reps
            it[weightKg] = w
            it[updatedAt] = now
        }
    }
    ProgramAccessories.update({
        (ProgramAccessories.instanceId eq id) and ProgramAccessories.deletedAt.isNull() and
            (if (seen.isEmpty()) org.jetbrains.exposed.sql.Op.TRUE else ProgramAccessories.id notInList seen)
    }) {
        it[deletedAt] = now
        it[updatedAt] = now
    }
    return accessories(id)
}

/** A3 소유 (v0.2). 경로는 /v1 아래 상대 경로로 등록한다 */
fun Route.instanceRoutes(config: AppConfig) {
    post("/programs/{id}/preview") {
        val uid = call.userId
        val programId = Ids.parse(call.parameters["id"])
        val body = call.receive<PreviewRequest>()
        call.respond(dbQuery { previewStart(config.engine, uid, programId, body) })
    }

    route("/program-instances") {
        get {
            val uid = call.userId
            val status = call.request.queryParameters["status"]?.also {
                if (it !in STATUSES) validation("status must be ACTIVE, PAUSED or FINISHED", "status")
            }
            val list = dbQuery {
                readMemo {
                    fun load() = ProgramInstances.selectAll()
                        .where {
                            val base = (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull()
                            if (status != null) base and (ProgramInstances.status eq status) else base
                        }
                        .orderBy(ProgramInstances.createdAt to SortOrder.DESC, ProgramInstances.id to SortOrder.DESC)
                        .toList()
                    var rows = load()
                    // FIXED_DATE 조회는 replay 로 state·자동 건너뛰기를 쓴다 → 그때만 잠그고 다시 읽는다. SHIFT 만이면 순수 읽기라 잠그지 않는다
                    if (rows.any { it[ProgramInstances.skipPolicy] == "FIXED_DATE" }) { lockUser(uid); clearMemo(); rows = load() }
                    prefetchInstanceViews(uid, rows)
                    rows.map { instanceView(config.engine, it) }
                }
            }
            call.respond(list)
        }

        post {
            val uid = call.userId
            val body = call.receive<StartInstance>()
            call.respond(HttpStatusCode.Created, dbQuery { startInstance(config.engine, uid, body) })
        }

        route("/{id}") {
            get {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                call.respond(dbQuery {
                    readMemo {
                        var row = ownInstance(uid, id)
                        if (row[ProgramInstances.skipPolicy] == "FIXED_DATE") { lockUser(uid); clearMemo(); row = ownInstance(uid, id) }
                        instanceView(config.engine, row, withDefinition = true)
                    }
                })
            }

            patch {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<PatchInstance>()
                call.respond(dbQuery { patchInstance(config.engine, uid, id, body) })
            }

            delete {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                dbQuery { deleteInstance(uid, id) }
                call.respond(HttpStatusCode.NoContent)
            }

            get("/plan") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val count = call.request.queryParameters["count"]?.let {
                    it.toIntOrNull()?.takeIf { n -> n in 1..PLAN_MAX_COUNT } ?: validation("count must be between 1 and $PLAN_MAX_COUNT", "count")
                } ?: 3
                val locationId = call.request.queryParameters["locationId"]?.let { Ids.parse(it, "locationId") }
                val plan = dbQuery {
                    readMemo {
                        // SHIFT 는 순수 읽기(저장된 state 를 읽기만 함)라 잠그지 않는다. FIXED_DATE 는 planBase 의 replay 가 쓰므로 잠근 뒤 읽는다
                        var row = ownInstance(uid, id)
                        if (row[ProgramInstances.skipPolicy] == "FIXED_DATE") { lockUser(uid); clearMemo(); row = ownInstance(uid, id) }
                        val b = planBase(config.engine, uid, id, row)
                        plannedWorkouts(config.engine, b.ctx, b.state, count, b.anchor, locationId = locationId)
                    }
                }
                call.respond(plan)
            }

            planMoveRoutes(config)

            // program-history.md 3절: 변경 이력과 되돌리기
            get("/changes") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val limit = call.request.queryParameters["limit"]?.let {
                    it.toIntOrNull()?.takeIf { n -> n in 1..100 } ?: validation("limit must be between 1 and 100", "limit")
                } ?: 100
                call.respond(dbQuery { listInstanceChanges(uid, id, limit) })
            }

            post("/changes/{changeId}/revert") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val changeId = Ids.parse(call.parameters["changeId"], "changeId")
                call.respond(dbQuery {
                    val r = revertInstanceChange(config.engine, uid, id, changeId, ChangeActor.USER)
                    InstanceRevertResponse(instanceView(config.engine, ownInstance(uid, id), withDefinition = true), r.revertChangeId, r.message)
                })
            }

            get("/fatigue") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val q = call.request.queryParameters
                val readiness = parseReadinessQuery(q["sleep"], q["energy"], q["soreness"])
                call.respond(dbQuery { computeFatigue(uid, id, readiness) })
            }

            post("/deload-today") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<DeloadRequest>()
                if (body.planSeq < 1) validation("planSeq must be >= 1", "planSeq")
                val workout = dbQuery { deloadToday(config.engine, uid, id, body.planSeq, body.accept) }
                if (workout == null) call.respond(HttpStatusCode.NoContent) else call.respond(DeloadResponse(workout))
            }

            put("/definition") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<ReplaceDefinition>()
                val def = validateDefinition(uid, body.definition)
                call.respond(dbQuery { replaceInstanceDefinition(config.engine, uid, id, def, body.tm, body.working, body.e1rm) })
            }

            slotCandidatesRoute()

            post("/swap") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<SwapLift>()
                call.respond(dbQuery { swapInstanceLift(config.engine, uid, id, body) })
            }

            put("/day-order") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<DayOrderRequest>()
                call.respond(dbQuery { putDayOrder(uid, id, body) })
            }

            post("/skip") {
                val uid = call.userId
                val id = Ids.parse(call.parameters["id"])
                val body = call.receive<SkipRequest>()
                call.respond(dbQuery { skipInstance(config.engine, uid, id, body.planSeq) })
            }

            route("/accessories") {
                get {
                    val uid = call.userId
                    val id = Ids.parse(call.parameters["id"])
                    call.respond(dbQuery { ownInstance(uid, id); accessories(id) })
                }
                put {
                    val uid = call.userId
                    val id = Ids.parse(call.parameters["id"])
                    val body = call.receive<List<Accessory>>()
                    call.respond(dbQuery { replaceAccessories(uid, id, body) })
                }
            }
        }
    }
}
