package com.fitlog.program.instance

import com.fitlog.core.AppJson
import com.fitlog.records.currentOneRm
import com.fitlog.core.Ids
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.lockUser
import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.Needs
import com.fitlog.engine.startPercent
import com.fitlog.engine.OnEndType
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.ProgramState
import com.fitlog.engine.SkipPolicy
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.ChangeKind
import com.fitlog.program.history.recordInstanceChange
import com.fitlog.program.history.startValuesJson
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Duration
import java.time.LocalDate
import java.util.UUID

/*
 * 프로그램 끝 처리 (contracts/v1.2/phases-rpe.md 2절).
 * 회차를 반영하는 서버 경로(동기화 push·세션 저장·건너뛰기·가져오기 …)는 모두 lockUser 를 잡은 채 replayInstance 를 부르므로,
 * 끝 처리는 replayInstance 끝에서 같은 트랜잭션으로 한다. 멱등: 한 번 끝난(finished_at 이 있는) 인스턴스는 다시 만들지 않고,
 * 이어진 인스턴스는 previous_instance_id(유니크)로도 막는다.
 */

/** 상태가 끝났으면 인스턴스를 FINISHED 로 바꾸고(NEXT_PROGRAM 이면 이어서 시작), 끝나지 않게 바뀌었으면 되돌린다 */
internal fun Transaction.settleEnd(engine: ProgramCalculator, ctx: InstanceCtx, state: ProgramState, lastDate: LocalDate?) {
    if (!state.finished) {
        // 기록을 지워 끝이 취소됐다: 우리가 끝낸 것(finished_at 있음)만 되돌린다. 이미 이어서 만든 인스턴스는 그대로 둔다
        if (ctx.finishedAt != null) {
            ProgramInstances.update({ ProgramInstances.id eq ctx.id }) {
                if (ctx.status == "FINISHED") it[status] = "ACTIVE"
                it[finishedAt] = null
                it[nextError] = null
            }
        }
        return
    }
    if (ctx.finishedAt != null) return
    var error: String? = null
    val onEnd = ctx.definition.onEnd
    if (onEnd?.type == OnEndType.NEXT_PROGRAM) {
        lockUser(ctx.userId)
        val already = ProgramInstances.selectAll().where { ProgramInstances.previousInstanceId eq ctx.id }.any()
        if (!already) error = startNext(engine, ctx, state, lastDate)
    }
    ProgramInstances.update({ ProgramInstances.id eq ctx.id }) {
        it[status] = "FINISHED"
        it[finishedAt] = Times.now()
        it[nextError] = error
        it[updatedAt] = Times.now()
    }
}

/** 대상 프로그램으로 새 인스턴스를 만든다. 못 만들면 사유(nextError)를 돌려준다 */
private fun Transaction.startNext(engine: ProgramCalculator, ctx: InstanceCtx, state: ProgramState, lastDate: LocalDate?): String? {
    val onEnd = ctx.definition.onEnd!!
    val targetId = runCatching { UUID.fromString(onEnd.programId) }.getOrNull() ?: return "이어갈 프로그램을 찾을 수 없어요"
    val program = Programs.selectAll().where {
        (Programs.id eq targetId) and Programs.deletedAt.isNull() and (Programs.ownerId.isNull() or (Programs.ownerId eq ctx.userId))
    }.singleOrNull() ?: return "이어갈 프로그램을 찾을 수 없어요"
    val def: ProgramDefinition = runCatching { AppJson.decodeFromString<ProgramDefinition>(program[Programs.definition]) }.getOrNull()
        ?: return "이어갈 프로그램을 읽을 수 없어요"

    val needs = engine.requiredInputs(def)
    val optional = engine.optionalInputs(def)
    val e1rmKeys = engine.requiredE1rm(def)
    val tm = LinkedHashMap<String, Double>()
    val working = LinkedHashMap<String, Double>()
    val e1rm = LinkedHashMap<String, Double>()
    if (onEnd.carryTm) carryValues(ctx.definition, state, def, needs, e1rmKeys, tm, working, e1rm)
    fun missingTmWorking() = needs.filter { (k, n) -> k !in optional && ((n == Needs.TM && k !in tm) || (n == Needs.WORKING && k !in working)) }
    fun missingE1rm() = e1rmKeys.filter { it !in e1rm }
    // 못 이어받은 키는 시작 제안(PRG-14)으로 채운다
    val m1 = missingTmWorking()
    val m2 = missingE1rm()
    if (m1.isNotEmpty() || m2.isNotEmpty()) {
        val sugg = suggestStartValues(ctx.userId, def, m1.map { it.key to it.value } + m2.map { it to Needs.E1RM })
        for ((k, n) in m1) sugg[k to n]?.let { if (n == Needs.TM) tm.putIfAbsent(k, it) else working.putIfAbsent(k, it) }
        for (k in m2) sugg[k to Needs.E1RM]?.let { e1rm.putIfAbsent(k, it) }
    }
    val still = missingTmWorking().keys + missingE1rm()
    if (still.isNotEmpty()) return "시작 값을 채우지 못했어요: ${still.joinToString(", ")}"
    val initial = try {
        engine.initialState(def, tm, working, e1rm, engineSettings(ctx.userId, def))
    } catch (e: IllegalArgumentException) {
        return "시작 값을 채우지 못했어요: ${e.message}"
    }
    val tz = ctx.tz
    val start = (lastDate ?: InstanceClock.today(tz)).plusDays(1)
    val stateText = AppJson.encodeToString(ProgramState.serializer(), initial)
    val now = Times.now()
    val newId = Ids.newId()
    // instance-weekdays.md 6절: 원본에 요일이 없으면 같은 프로그램 직전 진행의 요일을 이어받는다
    val inherited = inheritWeekdays(ctx.userId, targetId, def)
    val defText = if (inherited == def) program[Programs.definition] else AppJson.encodeToString(ProgramDefinition.serializer(), inherited)
    ProgramInstances.insert {
        it[id] = newId
        it[userId] = ctx.userId
        it[programId] = targetId
        it[definition] = defText
        it[status] = "ACTIVE"
        it[skipPolicy] = SkipPolicy.SHIFT.name
        it[startDate] = start
        it[ProgramInstances.tz] = tz
        it[initialState] = stateText
        it[startState] = stateText
        it[ProgramInstances.state] = stateText
        it[stateSeq] = initial.seq
        it[previousInstanceId] = ctx.id
        it[definitionRevision] = program[Programs.revision]
        it[createdAt] = now
        it[updatedAt] = now
    }
    // program-history.md 3절: 자동 이어가기도 START 이력(주체 SYSTEM)
    recordInstanceChange(newId, ctx.userId, ChangeKind.START, ChangeActor.SYSTEM, null, startValuesJson(initial.tm, initial.working, initial.e1rm))
    return null
}

/** 같은 종목 id 를 쓰는 키끼리 끝난 인스턴스의 상태 값을 대상 키로 넘긴다 */
private fun carryValues(
    from: ProgramDefinition, state: ProgramState, to: ProgramDefinition, needs: Map<String, Needs>, e1rmKeys: Set<String>,
    tm: MutableMap<String, Double>, working: MutableMap<String, Double>, e1rm: MutableMap<String, Double>,
) {
    fun stateKey(def: ProgramDefinition, lift: String): String {
        var key = lift
        var guard = 0
        while (guard++ < 8) key = def.lifts[key]?.tmFrom ?: break
        return key
    }
    val byExercise = from.lifts.entries.groupBy({ it.value.exercise.id }, { stateKey(from, it.key) })
    for ((key, lift) in to.lifts) {
        val sources = byExercise[lift.exercise.id].orEmpty()
        val tk = stateKey(to, key)
        if (tk != key) continue // 다른 키의 TM 을 공유하는 키는 그 키가 받는다
        if (needs[key] == Needs.TM) sources.firstNotNullOfOrNull { state.tm[it] }?.let { tm.putIfAbsent(key, it) }
        if (needs[key] == Needs.WORKING) sources.firstNotNullOfOrNull { state.working[it] }?.let { working.putIfAbsent(key, it) }
        if (key in e1rmKeys) sources.firstNotNullOfOrNull { state.e1rm[it] }?.let { e1rm.putIfAbsent(key, it) }
    }
}

/**
 * 시작 제안(PRG-14): 키마다 그 종목의 현재 1RM(측정값, 없으면 최근 90일 기록의 추정값)에 TM·작업 비율을 곱한 값.
 * E1RM 키는 1RM 그대로. 결과 키 = (상태 키, 종류). ImportAnalyzer.suggestValues 와 같은 규칙이다.
 */
internal fun Transaction.suggestStartValues(uid: UUID, def: ProgramDefinition, needs: Collection<Pair<String, Needs>>): Map<Pair<String, Needs>, Double> {
    val formula = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.e1rmFormula)?.let { runCatching { E1rmFormula.valueOf(it) }.getOrNull() } ?: E1rmFormula.EPLEY
    val out = LinkedHashMap<Pair<String, Needs>, Double>()
    for ((key, need) in needs) {
        val exId = def.lifts[key]?.exercise?.id?.let { runCatching { UUID.fromString(it) }.getOrNull() } ?: continue
        val oneRm = currentOneRm(uid, exId, formula)?.oneRmKg ?: continue
        val pct = startPercent(def, key, need, formula)
        out[key to need] = BigDecimal.valueOf(oneRm).multiply(BigDecimal.valueOf(pct)).setScale(2, RoundingMode.HALF_UP).toDouble()
    }
    return out
}

/**
 * 끝난 인스턴스의 결과(contracts/v1.2/sync-targets.md 3절): 종목별 시작 값 -> 끝 값, 완료 회차 수.
 * 시작 값은 start_state(V14, 정의 교체와 무관), 없으면 initial_state. 키 순서는 정의의 lifts 순서.
 */
internal fun Transaction.finishedResult(ctx: InstanceCtx, end: ProgramState, row: ResultRow): InstanceResult {
    val start: ProgramState = (row[ProgramInstances.startState] ?: row[ProgramInstances.initialState])
        .let { runCatching { AppJson.decodeFromString<ProgramState>(it) }.getOrNull() } ?: ctx.initial
    val lifts = ArrayList<LiftResult>()
    for ((key, lift) in ctx.definition.lifts) {
        val exId = lift.ladder?.getOrNull(end.ladderIndex[key] ?: 0) ?: lift.exercise.id
        end.tm[key]?.let { lifts += LiftResult(key, exId, "TM", start.tm[key], it) }
        end.e1rm[key]?.let { lifts += LiftResult(key, exId, "E1RM", start.e1rm[key], it) }
        if (key !in end.tm) end.working[key]?.let { lifts += LiftResult(key, exId, "WORKING", start.working[key], it) }
    }
    val done = WorkoutSessions.select(WorkoutSessions.planSeq).where {
        (WorkoutSessions.programInstanceId eq ctx.id) and WorkoutSessions.endedAt.isNotNull() and
            WorkoutSessions.deletedAt.isNull() and WorkoutSessions.planSeq.isNotNull()
    }.withDistinct().count().toInt()
    return InstanceResult(done, lifts)
}
