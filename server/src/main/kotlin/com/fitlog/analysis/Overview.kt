package com.fitlog.analysis

import com.fitlog.core.AppJson
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.Exercises
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramSkips
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.dbQuery
import com.fitlog.engine.OnEndType
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.SimScenario
import com.fitlog.exercise.WM_ASSISTED
import com.fitlog.exercise.effectiveWeightMeanings
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.PLAN_MAX_COUNT
import com.fitlog.program.instance.computeFatigue
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.planRows
import com.fitlog.program.instance.plannedWorkouts
import com.fitlog.program.instance.totalWeeksOf
import com.fitlog.recommend.WEEKLY_SET_TARGETS
import com.fitlog.records.Big3
import com.fitlog.records.CurrentOneRm
import com.fitlog.records.currentOneRm
import com.fitlog.records.latestBodyweightKg
import com.fitlog.records.wideE1rm
import com.fitlog.scheduled.ScheduledItem
import com.fitlog.stats.mondayOf
import com.fitlog.stats.zoneOf
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.builtins.ListSerializer
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt

/* v1.5 분석 개편(contracts/v1.5/analysis-overview.md): overview 의 DB 읽기와 조립. 계산 규칙은 OverviewCalc.kt */

/**
 * 피로 신호(computeFatigue)는 lockUser 를 잡으므로 동기화를 막지 않게 별도 짧은 트랜잭션으로 먼저 읽는다.
 * [includeBody] 가 false 면 몸 칸은 NOT_SHARED 이고 점수 계산의 체중도 쓰지 않는다
 */
internal suspend fun analysisOverview(uid: UUID, tzArg: String?, weeks: Int, includeBody: Boolean): Overview {
    val instanceId = dbQuery { representativeInstance(uid)?.get(ProgramInstances.id) }
    val fatigueDeload = instanceId != null && try {
        dbQuery { computeFatigue(uid, instanceId, null).recommendDeload }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }
    return dbQuery { buildOverview(analysisCtx(uid, tzArg), weeks, includeBody, fatigueDeload) }
}

/** 대표 프로그램: ACTIVE 중 최근 세션 → 시작일 → 만든 시각이 늦은 것 */
private fun Transaction.representativeInstance(uid: UUID): ResultRow? {
    val rows = ProgramInstances.selectAll().where {
        (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull() and (ProgramInstances.status eq "ACTIVE")
    }.toList()
    if (rows.size <= 1) return rows.firstOrNull()
    val lastSession = WorkoutSessions.select(WorkoutSessions.programInstanceId, WorkoutSessions.startedAt).where {
        (WorkoutSessions.programInstanceId inList rows.map { it[ProgramInstances.id] }) and WorkoutSessions.deletedAt.isNull() and
            WorkoutSessions.planSeq.isNotNull()
    }.map { it[WorkoutSessions.programInstanceId]!! to it[WorkoutSessions.startedAt] }
        .groupBy({ it.first }, { it.second }).mapValues { (_, l) -> l.max() }
    return rows.sortedWith(
        compareByDescending<ResultRow> { lastSession[it[ProgramInstances.id]] ?: java.time.Instant.MIN }
            .thenByDescending { it[ProgramInstances.startDate] }
            .thenByDescending { it[ProgramInstances.createdAt] }
            .thenBy { it[ProgramInstances.id].toString() },
    ).first()
}

/** 대표 프로그램과 그 계획 */
private class Rep(
    val info: OvProgram,
    /** 달력 주 → 프로그램 주차 */
    val label: WeekLabel,
    val decision: DecisionProgram,
    val definition: ProgramDefinition,
    /** 앞으로의 계획(세션이 있는 회차 제외) */
    val plan: List<PlanDayRow>,
    /** 같은 회차의 ALL_SUCCESS 시뮬레이션(근력 예상용) */
    val simulated: List<PlanDayRow>,
    /** 계획이 프로그램 끝까지 닿는가(마지막 주도 온전한 주) */
    val planEnds: Boolean,
)

private fun uuidOf(s: String?): UUID? = s?.let { runCatching { UUID.fromString(it) }.getOrNull() }

private fun planExerciseOf(e: PlannedExercise) = PlanExercise(
    uuidOf(e.exerciseId),
    e.sets.filter { !it.isWarmup }.map { PlanSet(it.targetReps, it.targetWeightKg, planSpare(it.targetRir, it.targetRpe)) },
    e.accessory,
)

private fun Transaction.loadRep(ctx: AnalysisCtx, row: ResultRow): Rep {
    val ic = InstanceCtx(row)
    val def = ic.definition
    val today = ctx.today
    val curMonday = mondayOf(today)

    class Sess(val planSeq: Int, val date: LocalDate, val ended: Boolean)
    val sessions = WorkoutSessions.selectAll().where {
        (WorkoutSessions.programInstanceId eq ic.id) and WorkoutSessions.deletedAt.isNull() and WorkoutSessions.planSeq.isNotNull()
    }.map {
        Sess(it[WorkoutSessions.planSeq]!!, it[WorkoutSessions.startedAt].atZone(zoneOf(it[WorkoutSessions.tz])).toLocalDate(), it[WorkoutSessions.endedAt] != null)
    }
    val skips = ProgramSkips.selectAll().where { ProgramSkips.instanceId eq ic.id }
        .map { it[ProgramSkips.planSeq] to it[ProgramSkips.skippedOn] }
    val done = sessions.filter { it.ended }
    val completed = done.map { it.planSeq }.toSet()

    val totalWeeks = totalWeeksOf(def)?.takeIf { it > 0 }
    val endType = def.onEnd?.type ?: if (def.phases != null) OnEndType.REPEAT else OnEndType.FINISH
    val repeats = totalWeeks != null && endType == OnEndType.REPEAT
    // 다음 회차가 속한 프로그램 주(기간이 없으면 1: 첫 운동 주부터 달력으로 센다)
    val nextWeek = when {
        totalWeeks == null -> 1
        repeats -> ic.state.weeksDone % totalWeeks + 1
        else -> minOf(ic.state.weeksDone + 1, totalWeeks)
    }

    // 끝난 주의 실제 평균 세션 수(시작 주부터 지난주까지)
    val startMonday = mondayOf(ic.startDate)
    val finishedCount = ChronoUnit.WEEKS.between(startMonday, curMonday).toInt().coerceAtLeast(0)
    val actual = if (finishedCount == 0) 0.0 else done.count { it.date >= startMonday && it.date < curMonday }.toDouble() / finishedCount
    var daysPerWeek = daysPerWeekOf(def).roundToInt().coerceIn(1, 7)
    if (finishedCount >= 2 && actual.roundToInt() > daysPerWeek) daysPerWeek = actual.roundToInt().coerceAtMost(7)

    val weeksToPlan = if (totalWeeks != null) totalWeeks - nextWeek + 1 else max(5, (def.cycleWeeks ?: 0) + 2)
    val count = (weeksToPlan * daysPerWeek).coerceIn(1, PLAN_MAX_COUNT)
    // 지난 예정일이 오늘에 몰리지 않게 어제 이후부터. 미래 시작일은 앞당기지 않는다
    val anchor = (done.map { it.date } + skips.map { it.second } + listOfNotNull(ic.baseDate, today.minusDays(1), ic.startDate.minusDays(1))).max()
    val planned = try {
        plannedWorkouts(ProgramEngine, ic, ic.state, count, anchor, feasibility = false)
    } catch (e: Exception) {
        emptyList()
    }
    // 단계마다 주당 날 수가 달라 회차 수로는 못 맞춘다: 다음 바퀴는 버린다
    val workouts = if (def.phases == null) planned else planned.takeWhile { it.cycle == planned.first().cycle }
    val cycleCut = workouts.size < planned.size
    // 날짜가 없는 회차는 직전 회차에서 7 ÷ 주당 횟수 일 뒤
    var exact: Double? = null
    val dates = LinkedHashMap<Int, LocalDate>()
    for (w in workouts) {
        val known = (w.scheduledDate ?: w.expectedDate)?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
        val at = known?.toEpochDay()?.toDouble() ?: exact?.plus(7.0 / daysPerWeek) ?: maxOf(today, ic.startDate).toEpochDay().toDouble()
        exact = at
        dates[w.planSeq] = known ?: LocalDate.ofEpochDay(at.toLong())
    }
    val firstSession = sessions.minOfOrNull { it.date }
    val nextMonday = dates.values.firstOrNull()?.let { maxOf(mondayOf(it), curMonday) } ?: curMonday
    val label = WeekLabel(
        base = if (totalWeeks == null && firstSession != null) mondayOf(firstSession) else nextMonday, baseNo = nextWeek,
        totalWeeks = totalWeeks, repeats = repeats, from = mondayOf(firstSession ?: ic.startDate),
    )
    val weekNo = when {
        today < ic.startDate -> 0
        else -> label.of(curMonday) ?: if (firstSession == null) 0 else 1
    }
    val info = OvProgram(
        instanceId = ic.id, name = def.name, startDate = ic.startDate.toString(), weekNo = weekNo, totalWeeks = totalWeeks,
        repeats = repeats, completed = completed.size, daysPerWeek = daysPerWeek, endsSoon = totalWeeks != null && weekNo == totalWeeks,
    )

    val daysIn = (ChronoUnit.DAYS.between(ic.startDate, today) + 1).coerceAtLeast(1)
    val attendance = attendanceOf(daysPerWeekOf(def), daysIn, completed, skips.map { it.first }.toSet())
    val decision = DecisionProgram(
        daysPerWeek = daysPerWeek, completed = completed.size, endsSoon = info.endsSoon,
        planned = attendance.planned, attendanceRate = attendance.rate,
        daysSinceStart = ChronoUnit.DAYS.between(ic.startDate, today), actualPerWeek = actual,
    )

    val used = sessions.map { it.planSeq }.toSet()
    val plan = workouts.filter { it.planSeq !in used }.map { w ->
        PlanDayRow(
            w.planSeq, dates.getValue(w.planSeq),
            w.exercises.map(::planExerciseOf),
        )
    }
    val simulated = if (plan.isEmpty()) emptyList() else try {
        planRows(
            ProgramEngine, def, ic.policy, ic.startDate, ic.state, count, anchor, engineSettings(ic.userId, def), ic.dayOrder,
            scenario = SimScenario.ALL_SUCCESS,
        ).filter { it.day.planSeq in dates && it.day.planSeq !in used }.map { r ->
            PlanDayRow(
                r.day.planSeq, dates.getValue(r.day.planSeq),
                r.day.exercises.map(::planExerciseOf),
            )
        }
    } catch (e: Exception) {
        emptyList()
    }
    // 마지막 계획 주도 온전한 주인가: 다음 바퀴를 버렸거나 끝이 있는 프로그램이 끝까지 계획된 경우
    val planEnds = cycleCut || totalWeeks != null && !repeats && workouts.isNotEmpty() &&
        runCatching { ProgramEngine.plan(def, ic.state, count + 1).size <= count }.getOrDefault(false)
    return Rep(info, label, decision, def, plan, simulated, planEnds)
}

/** 이번 주 오늘~일요일의 남은 예정 운동(세션이 없는 것) */
private fun Transaction.scheduledThisWeek(ctx: AnalysisCtx): List<PlanDayRow> {
    val rows = ScheduledWorkouts.selectAll().where {
        (ScheduledWorkouts.userId eq ctx.uid) and ScheduledWorkouts.deletedAt.isNull() and ScheduledWorkouts.skippedAt.isNull() and
            (ScheduledWorkouts.plannedDate greaterEq ctx.today) and (ScheduledWorkouts.plannedDate lessEq mondayOf(ctx.today).plusDays(6))
    }.toList()
    if (rows.isEmpty()) return emptyList()
    val done = WorkoutSessions.selectAll().where {
        (WorkoutSessions.scheduledWorkoutId inList rows.map { it[ScheduledWorkouts.id] }) and WorkoutSessions.deletedAt.isNull()
    }.mapNotNull { it[WorkoutSessions.scheduledWorkoutId] }.toSet()
    return rows.filter { it[ScheduledWorkouts.id] !in done }.map { r ->
        val items = runCatching { AppJson.decodeFromString(ListSerializer(ScheduledItem.serializer()), r[ScheduledWorkouts.items]) }
            .getOrDefault(emptyList())
        PlanDayRow(
            0, r[ScheduledWorkouts.plannedDate],
            items.map { i ->
                PlanExercise(i.exerciseId, i.sets.filter { !it.isWarmup }.map { PlanSet(it.targetReps ?: 0, it.targetWeightKg, planSpare(it.targetRir, it.targetRpe)) })
            },
        )
    }
}

/** 종목 정보(이름·근육·유추 비율). 계획에만 있는 종목까지 한 번에 읽는다 */
private class ExInfo(val nameKo: String, val primary: String, val secondary: List<String>, val inferenceBase: UUID?, val ratio: Double?)

private fun ResultRow.exInfo() = ExInfo(
    this[Exercises.nameKo], this[Exercises.primaryMuscle], this[Exercises.secondaryMuscles],
    this[Exercises.inferenceBaseExerciseId], this[Exercises.inferenceRatio]?.toDouble(),
)

private fun Transaction.exerciseInfos(uid: UUID, ids: Collection<UUID>): Map<UUID, ExInfo> =
    Exercises.selectAll().where {
        // 3대를 유추 기준으로 하는 보이는 종목도 함께(계획의 PLAN 추정에 쓴다)
        (Exercises.id inList (ids.toSet() + Big3.lifts.map { it.second }).toList()) or
            ((Exercises.inferenceBaseExerciseId inList Big3.lifts.map { it.second }) and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid)))
    }.associate { it[Exercises.id] to it.exInfo() }

/** 계획 세트의 부위 크레딧(주동근 1, 보조근 0.5) */
private fun planCredits(days: List<PlanDayRow>, info: Map<UUID, ExInfo>): Map<String, Double> {
    val out = HashMap<String, Double>()
    for (d in days) for (e in d.exercises) {
        val x = e.exerciseId?.let { info[it] } ?: continue
        val n = e.sets.size.toDouble()
        out.merge(x.primary, n, Double::plus)
        for (m in x.secondary.distinct()) if (m != x.primary) out.merge(m, n * SECONDARY_COEF, Double::plus)
    }
    return out
}

// ---------------------------------------------------------------- 회복주

/** 주요 종목: 대표 프로그램에서 보조가 아닌 종목(정의와 계획), 프로그램이 없으면 3대·오버헤드 프레스 */
private fun mainExercises(rep: Rep?): Set<UUID> {
    if (rep == null) return MAIN_LIFTS
    val def = rep.definition
    val fromDef = def.days.flatMap { d -> d.exercises.filter { !it.accessory }.mapNotNull { uuidOf(def.lifts[it.lift]?.exercise?.id) } }
    val fromPlan = rep.plan.flatMap { d -> d.exercises.filter { !it.accessory }.mapNotNull { it.exerciseId } }
    return (fromDef + fromPlan).toSet()
}

/** 주 → 주요 종목 → 최고 e1RM(여유 횟수 없는 무게 × 횟수). 기록과 남은 계획 중 큰 값, 보조(ASSISTED) 제외 */
private fun weeklyMainBest(ctx: AnalysisCtx, upcoming: List<PlanDayRow>, main: Set<UUID>, assisted: Set<UUID>): Map<LocalDate, Map<UUID, Double>> {
    val out = HashMap<LocalDate, HashMap<UUID, Double>>()
    fun add(date: LocalDate, id: UUID, v: Double) { out.getOrPut(mondayOf(date)) { HashMap() }.merge(id, v, ::maxOf) }
    for (s in ctx.sets) if (s.exerciseId in main && s.date <= ctx.today) s.wideE1rmOf(ctx.formula)?.let { add(s.date, s.exerciseId, it) }
    for (d in upcoming) for (e in d.exercises) {
        val id = e.exerciseId ?: continue
        if (id !in main || id in assisted) continue
        for (set in e.sets) wideE1rm(ctx.formula, set.weightKg, set.reps)?.let { add(d.date, id, it) }
    }
    return out
}

// ---------------------------------------------------------------- 근력

private fun Transaction.measurementBasis(ctx: AnalysisCtx, exerciseId: UUID, c: CurrentOneRm): OvBasis {
    val date = c.measuredAt!!.atZone(ctx.zone).toLocalDate().toString()
    if (c.source == "CALCULATED") {
        val row = OneRmMeasurements.selectAll().where {
            (OneRmMeasurements.userId eq ctx.uid) and (OneRmMeasurements.exerciseId eq exerciseId) and
                OneRmMeasurements.deletedAt.isNull() and (OneRmMeasurements.method eq "CALCULATED")
        }.orderBy(OneRmMeasurements.measuredAt to SortOrder.DESC, OneRmMeasurements.createdAt to SortOrder.DESC).limit(1).singleOrNull()
        val w = row?.get(OneRmMeasurements.sourceWeightKg)?.toDouble()
        val reps = row?.get(OneRmMeasurements.reps)
        if (w != null && reps != null) return OvBasis(weightKg = r2(w), reps = reps, date = date)
    }
    return OvBasis(weightKg = r2(c.oneRmKg), reps = 1, date = date)
}

/** 창의 주별 최고 e1RM. 1~10회 세트가 창에 하나도 없으면 11~20회까지 */
private fun weeklySeries(sets: List<ASetRow>, weeks: List<LocalDate>, today: LocalDate, ctx: AnalysisCtx): Map<LocalDate, Double> {
    val inWindow = sets.filter { it.date >= weeks.first() && it.date <= today }
    val narrow = inWindow.any { it.e1rm(ctx.formula) != null }
    val out = HashMap<LocalDate, Double>()
    for (s in inWindow) {
        val v = (if (narrow) s.e1rm(ctx.formula) else s.wideE1rmOf(ctx.formula)) ?: continue
        out.merge(mondayOf(s.date), v, ::maxOf)
    }
    return out
}

private fun Transaction.strengthOverview(
    ctx: AnalysisCtx, weeks: Int, rep: Rep?, info: Map<UUID, ExInfo>, assistedPlan: Set<UUID>,
    setsByExercise: Map<UUID, List<ASetRow>>, light: Set<LocalDate>, statusOf: (UUID) -> OvExercise?,
): OvStrength {
    val ws = weekStarts(ctx.today, weeks)
    val curMonday = ws.last()
    val lifts = Big3.lifts.map { (key, id) ->
        val name = info[id]?.nameKo ?: ""
        val cur = currentOneRm(ctx.uid, id, ctx.formula, ctx.now, allowInfer = true)
        val children = info.filter { (k, v) -> v.inferenceBase == id && v.ratio != null && k !in assistedPlan }.mapValues { it.value.ratio!! }
        val fromPlan = if (cur != null || rep == null) null else planEstimate(
            rep.plan.filter { it.date >= ctx.today && it.date <= ctx.today.plusDays(6) }, id,
            children, ctx.formula,
        )?.takeIf { it.exerciseId !in assistedPlan }
        val kg = cur?.oneRmKg ?: fromPlan?.kg
        val source = cur?.source ?: if (fromPlan != null) "PLAN" else "NONE"
        val estimated = source == "INFERRED" || source == "PLAN" || cur?.confidence == "LOW"
        val band = when {
            kg == null -> null
            source == "INFERRED" || source == "PLAN" -> 0.15
            cur?.confidence == "LOW" -> 0.10
            else -> null
        }
        val sourceId = if (source == "INFERRED") cur?.inferredFrom else null
        val basis: OvBasis? = when {
            cur?.basis != null -> OvBasis(weightKg = r2(cur.basis.weightKg), reps = cur.basis.reps, date = cur.basis.date)
            sourceId != null -> currentOneRm(ctx.uid, sourceId, ctx.formula, ctx.now, allowInfer = false)?.let { s ->
                val b = s.basis?.let { OvBasis(weightKg = r2(it.weightKg), reps = it.reps, date = it.date) } ?: measurementBasis(ctx, sourceId, s)
                b.copy(exerciseId = sourceId, nameKo = info[sourceId]?.nameKo ?: ctx.nameOf(sourceId), ratio = cur?.inferenceRatio)
            }
            fromPlan != null -> OvBasis(
                exerciseId = fromPlan.exerciseId, nameKo = info[fromPlan.exerciseId]?.nameKo,
                weightKg = r2(fromPlan.set.weightKg!!), reps = fromPlan.set.reps, date = fromPlan.date.toString(),
                ratio = if (fromPlan.exerciseId == id) null else r3(1.0 / fromPlan.ratio),
            )
            cur?.measuredAt != null -> measurementBasis(ctx, id, cur)
            else -> null
        }

        // 시리즈와 상태: 자기 기록, 유추면 원천 종목 × 비율
        val seriesId = sourceId ?: id
        val scale = if (sourceId != null) cur?.inferenceRatio ?: 1.0 else 1.0
        val series = if (kg == null || source == "PLAN") emptyList() else {
            val weekly = weeklySeries(setsByExercise[seriesId].orEmpty(), ws, ctx.today, ctx)
            ws.dropLast(1).mapNotNull { w -> weekly[w]?.let { OvPoint(w.toString(), r2(it * scale)) } } + OvPoint(curMonday.toString(), r2(kg))
        }
        val progress = if (kg == null || source == "PLAN") null else statusOf(seriesId)

        var forecast: OvForecast? = null
        if (kg != null) {
            if (source != "INFERRED" && source != "PLAN") {
                val trendWeeks = weekStarts(ctx.today, OV_TREND_WEEKS + 1)
                val weekly = weeklySeries(setsByExercise[id].orEmpty(), trendWeeks, ctx.today, ctx)
                // 가벼운 주는 회귀에서 뺀다(자리는 비워 두어 주 간격을 지킨다)
                val finished = trendWeeks.dropLast(1).map { if (it in light) null else weekly[it] }
                forecast = trendForecast(finished, kg, progress?.status ?: "NEW", ctx.today)
            }
            if (forecast == null && rep != null) {
                // 끝이 없는 프로그램은 4주 뒤까지만
                val days = if (rep.info.totalWeeks != null) rep.simulated else rep.simulated.filter { it.date <= ctx.today.plusWeeks(4) }
                val ids = listOfNotNull(id, sourceId, fromPlan?.exerciseId).distinct().filter { it !in assistedPlan }
                forecast = planForecast(days, ids, rep.definition.cycleWeeks?.takeIf { it > 0 } ?: 2, kg, estimated, ctx.today, ctx.formula)
            }
        }
        OvLift(
            key = key, exerciseId = id, nameKo = name, currentKg = kg?.let(::r2), source = source, estimated = estimated,
            lowKg = band?.let { r2(kg!! * (1 - it)) }, highKg = band?.let { r2(kg!! * (1 + it)) },
            basis = basis, status = progress?.status ?: "NEW", series = series, forecast = forecast,
        )
    }
    val all = lifts.all { it.currentKg != null }
    val total = if (all) r2(lifts.sumOf { it.currentKg!! }) else null
    val ranged = all && lifts.any { it.lowKg != null }
    val own = all && lifts.all { it.source != "INFERRED" && it.source != "PLAN" && it.series.size >= 2 }
    val forecasts = lifts.mapNotNull { it.forecast }
    val sameForecast = forecasts.size == 3 && forecasts.map { it.kind to it.date }.distinct().size == 1
    return OvStrength(
        totalKg = total,
        lowKg = if (ranged) r2(lifts.sumOf { it.lowKg ?: it.currentKg!! }) else null,
        highKg = if (ranged) r2(lifts.sumOf { it.highKg ?: it.currentKg!! }) else null,
        estimated = lifts.any { it.estimated },
        deltaKg = if (own) r2(lifts.sumOf { it.series.last().kg - it.series.first().kg }) else null,
        forecastTotalKg = if (total != null && sameForecast) r2(forecasts.sumOf { it.kg }) else null,
        forecastDate = if (total != null && sameForecast) forecasts.first().date else null,
        lifts = lifts,
    )
}

// ---------------------------------------------------------------- 몸

private fun Transaction.loadBodyPoints(ctx: AnalysisCtx): List<BodyPoint> =
    BodyMeasurements.selectAll().where {
        (BodyMeasurements.userId eq ctx.uid) and BodyMeasurements.deletedAt.isNull() and
            (BodyMeasurements.measuredAt greaterEq ctx.now.minus(HISTORY_DAYS, ChronoUnit.DAYS))
    }.orderBy(BodyMeasurements.measuredAt to SortOrder.ASC).map {
        BodyPoint(
            it[BodyMeasurements.measuredAt].atZone(ctx.zone).toLocalDate(),
            it[BodyMeasurements.weightKg]?.toDouble()?.takeIf { w -> w > 0.0 },
            it[BodyMeasurements.bodyFatPct]?.toDouble(),
            it[BodyMeasurements.bodyFatMassKg]?.toDouble(),
            it[BodyMeasurements.leanBodyMassKg]?.toDouble(),
        )
    }

// ---------------------------------------------------------------- 조립

private fun Transaction.buildOverview(ctx: AnalysisCtx, weeks: Int, includeBody: Boolean, fatigueDeload: Boolean): Overview {
    val today = ctx.today
    val curMonday = mondayOf(today)
    // 오늘 이후 날짜의 세트(시간대가 다른 세션)는 이번 주 계산에서 그대로 둔다
    val rep = representativeInstance(ctx.uid)?.let { loadRep(ctx, it) }
    val plan = rep?.plan.orEmpty()
    val scheduled = scheduledThisWeek(ctx)
    val upcoming = plan.filter { it.date >= today } + scheduled

    val planIds = (upcoming + rep?.simulated.orEmpty()).flatMap { d -> d.exercises.mapNotNull { it.exerciseId } }.toSet()
    val info = exerciseInfos(ctx.uid, planIds + ctx.sets.map { it.exerciseId })
    val assistedPlan = effectiveWeightMeanings(ctx.uid, info.keys).filterValues { it == WM_ASSISTED }.keys

    // ---- 흐름
    val doneByWeek = ctx.sets.groupingBy { mondayOf(it.date) }.eachCount()
    val plannedByWeek = HashMap<LocalDate, Int>()
    for (d in upcoming) plannedByWeek.merge(mondayOf(d.date), d.setCount, Int::plus)
    val intact = intactPlanWeeks(plan, curMonday, rep?.planEnds == true)
    // 양 규칙. 판정하지 않는 주도 양이 적으면 앞뒤 주의 이어짐에는 센다(피킹 중간)
    val bridge = bridgeWeeks(intact, plannedByWeek, doneByWeek, curMonday)
    val volumeLight = withoutLongRuns(pastLightWeeks(doneByWeek, curMonday) + futureLightWeeks(intact, plannedByWeek), bridge)
    // 강도 규칙: 지난 26주, 이번 주, 계획이 있는 앞으로의 주
    val main = mainExercises(rep)
    val judged = (OV_LIGHT_LOOKBACK_WEEKS downTo 0).map { curMonday.minusWeeks(it.toLong()) } +
        upcoming.map { mondayOf(it.date) }.filter { it > curMonday }
    val light = volumeLight + intensityLightWeeks(
        judged, weeklyMainBest(ctx, upcoming, main, assistedPlan), if (main.size == 1) 1 else 2, volumeLight,
    )
    val pastLight = light.filter { it < curMonday }.toSet()
    // 이번 주를 포함한 앞으로의 회복주
    val aheadLight = light.filter { it >= curMonday }.toSet()

    fun weekNoOf(week: LocalDate): Int? = rep?.label?.of(week)
    val flowWeeks: List<LocalDate> = if (rep == null) weekStarts(today, minOf(weeks, 12)) else {
        val from = minOf(rep.label.from, curMonday)
        val last = if (rep.info.totalWeeks == null) curMonday.plusWeeks(4)
        else plan.maxOfOrNull { it.date }?.let(::mondayOf) ?: curMonday
        trimFlowWeeks(generateSequence(from) { it.plusWeeks(1) }.takeWhile { it <= maxOf(last, curMonday) }.toList(), curMonday)
    }
    val since = weeksSinceLight(doneByWeek, pastLight, curMonday)
    val nextLight = aheadLight.minOrNull()?.let(::weekNoOf)
    val flow = OvFlow(
        weeks = flowWeeks.map { w ->
            OvFlowWeek(
                w.toString(), weekNoOf(w), doneByWeek[w] ?: 0, plannedByWeek[w] ?: 0, w == curMonday,
                w in light,
            )
        },
        currentDone = doneByWeek[curMonday] ?: 0,
        currentPlanned = plannedByWeek[curMonday] ?: 0,
        weeksSinceLight = since,
        nextLightWeekNo = nextLight,
    )

    // ---- 종목별 진척
    val bodyKg = (if (includeBody) latestBodyweightKg(ctx.uid) else null) ?: OV_DEFAULT_BODY_KG
    val windowStart = weekStarts(today, max(weeks, 8)).first()
    val windowSets = ctx.sets.filter { it.date >= windowStart && it.date <= today && it.type != "CARDIO" }.groupBy { it.exerciseId }
    val progress = windowSets.mapNotNull { (id, list) -> exerciseProgress(id, ctx.nameOf(id), list, pastLight, bodyKg) }
    val progressById = progress.associateBy { it.exerciseId }
    val recentFrom = today.minusDays(27)
    val recentCounts = ctx.sets.filter { it.date >= recentFrom }.groupingBy { it.exerciseId }.eachCount()
    // 판단은 정렬 전 목록으로 하고, 결과에 나온 종목을 앞에 둔다
    val unsorted = sortExercises(progress, recentCounts)

    val setsByExercise = ctx.sets.groupBy { it.exerciseId }
    val strength = strengthOverview(ctx, weeks, rep, info, assistedPlan, setsByExercise, pastLight) { progressById[it] }

    // ---- 부위
    val doneCredits = muscleCredits(ctx.sets.filter { it.date >= curMonday && it.date <= today })
    val plannedCredits = planCredits(upcoming.filter { mondayOf(it.date) == curMonday }, info)
    val peak = intact.filter { it <= curMonday.plusWeeks(3) && (plannedByWeek[it] ?: 0) > 0 }.maxByOrNull { plannedByWeek.getValue(it) }
    val planTypical = peak?.let { w -> planCredits(plan.filter { mondayOf(it.date) == w }, info) }
    val recordWeeks = (1..4L).map { curMonday.minusWeeks(it) }.filter { (doneByWeek[it] ?: 0) > 0 }
    val recordTypical = if (recordWeeks.isEmpty()) null else {
        muscleCredits(ctx.sets.filter { mondayOf(it.date) in recordWeeks }).mapValues { it.value / recordWeeks.size }
    }
    val basis = if (planTypical != null) "PLAN" else if (recordTypical != null) "RECENT" else "NONE"
    val typical = if (basis == "NONE") emptyMap() else WEEKLY_SET_TARGETS.keys.associateWith {
        max(planTypical?.get(it) ?: 0.0, recordTypical?.get(it) ?: 0.0)
    }
    // 등은 광배와 한 부위로도 센다(BACK 행과 판단)
    fun backDone(sets: List<ASetRow>) = sets.sumOf { backGroupCredit(it.primary, it.secondary) }
    fun backPlanned(days: List<PlanDayRow>) = days.sumOf { d ->
        d.exercises.sumOf { e -> (info[e.exerciseId]?.let { backGroupCredit(it.primary, it.secondary) } ?: 0.0) * e.sets.size }
    }
    val groupDone = backDone(ctx.sets.filter { it.date >= curMonday && it.date <= today })
    val groupPlanned = backPlanned(upcoming.filter { mondayOf(it.date) == curMonday })
    val groupTypical = max(
        peak?.let { w -> backPlanned(plan.filter { mondayOf(it.date) == w }) } ?: 0.0,
        if (recordWeeks.isEmpty()) 0.0 else backDone(ctx.sets.filter { mondayOf(it.date) in recordWeeks }) / recordWeeks.size,
    )
    val muscles = WEEKLY_SET_TARGETS.map { (m, target) ->
        val back = m == "BACK"
        OvMuscle(
            m, r2(doneCredits[m] ?: 0.0), r2(plannedCredits[m] ?: 0.0), target, typical[m]?.let(::r2),
            groupDone = if (back) r2(groupDone) else null, groupPlanned = if (back) r2(groupPlanned) else null,
        )
    }

    // ---- 판단
    val targetPool = ctx.sets.filter {
        it.date >= recentFrom && it.date <= today && it.hasTarget() && (rep == null || it.instanceId == rep.info.instanceId)
    }
    val targets = targetPool.groupBy { it.exerciseId }.map { (id, l) -> TargetStat(id, ctx.nameOf(id), l.size, l.count { it.succeeded() }) }
        .sortedBy { it.nameKo }
    val recentSessions = if (rep != null || recordWeeks.isEmpty()) null else
        ctx.sets.filter { mondayOf(it.date) in recordWeeks }.map { it.sessionId }.distinct().size.toDouble() / recordWeeks.size
    val decision = decide(
        DecisionInput(
            hasRecords = ctx.sets.isNotEmpty(), program = rep?.decision,
            finishedWeeks = doneByWeek.keys.count { it < curMonday }, fatigueDeload = fatigueDeload,
            weeksSinceLight = since, lightSoon = aheadLight.any { it <= curMonday.plusWeeks(3) }, nextLightWeekNo = nextLight,
            lightNow = aheadLight.any { it <= curMonday.plusWeeks(1) },
            targets = targets, exercises = unsorted, musclesBasis = basis,
            typical = if (basis == "NONE") typical else typical + ("BACK" to groupTypical), recentPerWeek = recentSessions,
        ),
    )

    val named = decision.items.filter { it.key == "EXERCISE" || it.key == "INTENSITY" }.mapNotNull { it.exerciseId }.toSet()
    val exercises = sortExercises(progress, recentCounts, named)

    val body = if (!includeBody) OvBody("NOT_SHARED", series = emptyList())
    else bodyOverview(loadBodyPoints(ctx), weekStarts(today, weeks).first(), today)

    return Overview(
        weeks = weeks, generatedAt = ctx.now, today = today.toString(), program = rep?.info, decision = decision,
        strength = strength, exercises = exercises.take(OV_EXERCISE_MAX), muscles = muscles, musclesBasis = basis, body = body, flow = flow,
    )
}
