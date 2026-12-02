package com.fitlog.stats

import com.fitlog.core.BodyMeasurements
import com.fitlog.core.Exercises
import com.fitlog.core.SessionExercises
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.ProgramEngine
import com.fitlog.records.userFormula
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.less
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.time.DateTimeException
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeParseException
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt

/*
 * v1.1 분석 집계 (contracts/v1.1/analysis.md 1절): 주간 부위별 볼륨, 기간 요약, 칼로리 추정.
 * 대상 세트 = 삭제·워밍업 아님 + 끝낸(completedAt) 세트 + reps > 0 또는 duration > 0.
 */

// ---------------------------------------------------------------- DTO

@Serializable
data class MuscleVolume(val muscle: String, val sets: Double, val volumeKg: Double)

@Serializable
data class WeekVolume(val weekStart: String, val muscles: List<MuscleVolume>, val totalSets: Double, val totalVolumeKg: Double,
    /** 그 주에 대상 세트가 하나 이상 있는 세션 수(기록 탭 요약용, 선택 필드) */
    val sessions: Int = 0,
)

@Serializable
data class WeeklyVolume(val weeks: List<WeekVolume>)

@Serializable
data class OneRmChange(
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val fromKg: Double,
    val toKg: Double,
)

@Serializable
data class BodyweightChange(val fromKg: Double, val toKg: Double)

@Serializable
data class PreviousSummary(val sessions: Int, val volumeKg: Double, val caloriesKcal: Int? = null)

@Serializable
data class PeriodSummary(
    val from: String,
    val to: String,
    val sessions: Int,
    val totalSets: Int,
    val volumeKg: Double,
    val durationMin: Int,
    val caloriesKcal: Int? = null,
    val prCount: Int,
    val oneRmChanges: List<OneRmChange>,
    val bodyweight: BodyweightChange? = null,
    val previous: PreviousSummary,
)

// ---------------------------------------------------------------- 내부 모델·순수 함수

internal class ASession(val id: UUID, val startedAt: Instant, val endedAt: Instant?, val tz: String)

internal class ASet(
    val sessionId: UUID,
    val exerciseId: UUID,
    val type: String,
    val primary: String,
    val secondary: List<String>,
    val weightKg: Double?,
    val addedKg: Double?,
    val reps: Int?,
    val durationSec: Int?,
)

internal const val DEFAULT_ZONE = "Asia/Seoul"
internal const val CALORIE_MAX_HOURS = 4L
internal const val MET_STRENGTH = 5.0
internal const val MET_CARDIO = 7.0
internal const val SECONDARY_CREDIT = 0.5

internal fun zoneOf(tz: String?): ZoneId =
    try { if (tz.isNullOrBlank()) ZoneId.of(DEFAULT_ZONE) else ZoneId.of(tz) } catch (e: DateTimeException) { ZoneId.of("UTC") }

internal fun mondayOf(d: LocalDate): LocalDate = d.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))

internal fun localDate(s: ASession): LocalDate = s.startedAt.atZone(zoneOf(s.tz)).toLocalDate()

/** 세션 날짜 기준 가장 가까운 이전 체중, 없으면 가장 최근 체중, 기록이 없으면 null */
internal class BodyWeights(private val points: List<Pair<Instant, Double>>) {
    private val sorted = points.sortedBy { it.first }
    fun at(t: Instant): Double? = sorted.lastOrNull { !it.first.isAfter(t) }?.second ?: sorted.lastOrNull()?.second
}

/** 기록할 만한 세트인가 (이미 끝낸·삭제 아님·워밍업 아님으로 읽은 세트 중) */
internal fun ASet.counts(): Boolean = (reps ?: 0) > 0 || (durationSec ?: 0) > 0

/** 볼륨(kg×횟수). 맨몸은 체중+추가 무게(체중 없으면 추가 무게만), 나머지는 기록 무게 */
internal fun ASet.volumeKg(bodyKg: Double?): Double {
    val r = reps ?: return 0.0
    if (r <= 0) return 0.0
    val w = if (type == "BODYWEIGHT") (bodyKg ?: 0.0) + (addedKg ?: weightKg ?: 0.0) else (weightKg ?: 0.0)
    return if (w > 0.0) w * r else 0.0
}

internal fun estimateCalories(session: ASession, sets: List<ASet>, bodyKg: Double?): Int? {
    val end = session.endedAt ?: return null
    val kg = bodyKg ?: return null
    val sec = Duration.between(session.startedAt, end).seconds.coerceIn(0L, CALORIE_MAX_HOURS * 3600)
    if (sec <= 0L) return null
    val cardioSec = sets.filter { it.type == "CARDIO" }.sumOf { (it.durationSec ?: 0).toLong() }
    val met = if (cardioSec * 2 >= sec) MET_CARDIO else MET_STRENGTH
    return (met * kg * sec / 3600.0).roundToInt()
}

/** 근육별 세트 수: 주동근 1, 보조근 0.5 */
internal fun muscleSets(sets: List<ASet>): Map<String, Double> {
    val m = HashMap<String, Double>()
    for (s in sets) {
        if (!s.counts()) continue
        m.merge(s.primary, 1.0, Double::plus)
        for (sm in s.secondary.distinct()) if (sm != s.primary) m.merge(sm, SECONDARY_CREDIT, Double::plus)
    }
    return m
}

private fun r2(d: Double) = Math.round(d * 100.0) / 100.0

/** 보조(ASSISTED) 종목 세트는 볼륨 합계에서 뺀다(무게 칸을 비운 사본: 세트 수·근육 수는 그대로, precision-stage3.md 1-2). 현재 트랜잭션에서 */
internal fun List<ASet>.withoutAssistedVolume(uid: UUID): List<ASet> {
    val assisted = com.fitlog.exercise.assistedAmongNow(uid, map { it.exerciseId }.distinct())
    if (assisted.isEmpty()) return this
    return map {
        if (it.exerciseId !in assisted) it
        else ASet(it.sessionId, it.exerciseId, it.type, it.primary, it.secondary, null, null, it.reps, it.durationSec)
    }
}

internal fun weeklyVolume(
    sessions: List<ASession>, sets: List<ASet>, bw: BodyWeights, currentMonday: LocalDate, weeks: Int,
): WeeklyVolume {
    val byId = sessions.associateBy { it.id }
    val first = currentMonday.minusWeeks((weeks - 1).toLong())
    val bucket = HashMap<LocalDate, MutableList<ASet>>()
    for (s in sets) {
        val ses = byId[s.sessionId] ?: continue
        val wk = mondayOf(localDate(ses))
        if (wk < first || wk > currentMonday) continue
        bucket.getOrPut(wk) { ArrayList() } += s
    }
    val out = (0 until weeks).map { i ->
        val wk = first.plusWeeks(i.toLong())
        val ws = bucket[wk].orEmpty().filter { it.counts() }
        val sets0 = muscleSets(ws)
        val vol = HashMap<String, Double>()
        var total = 0.0
        for (s in ws) {
            val v = s.volumeKg(bw.at(byId.getValue(s.sessionId).startedAt))
            vol.merge(s.primary, v, Double::plus)
            total += v
        }
        val muscles = sets0.entries
            .map { MuscleVolume(it.key, it.value, r2(vol[it.key] ?: 0.0)) }
            .sortedWith(compareByDescending<MuscleVolume> { it.sets }.thenBy { it.muscle })
        WeekVolume(wk.toString(), muscles, ws.size.toDouble(), r2(total), ws.map { it.sessionId }.toSet().size)
    }
    return WeeklyVolume(out)
}

// ---------------------------------------------------------------- DB 읽기

internal fun loadSessionsBetween(uid: UUID, from: Instant, to: Instant): List<ASession> =
    WorkoutSessions.selectAll().where {
        (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and
            (WorkoutSessions.startedAt greaterEq from) and (WorkoutSessions.startedAt less to)
    }.map { ASession(it[WorkoutSessions.id], it[WorkoutSessions.startedAt], it[WorkoutSessions.endedAt], it[WorkoutSessions.tz]) }

internal fun loadSessionsByIds(uid: UUID, ids: Collection<UUID>): List<ASession> {
    if (ids.isEmpty()) return emptyList()
    return WorkoutSessions.selectAll().where {
        (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and (WorkoutSessions.id inList ids.toList())
    }.map { ASession(it[WorkoutSessions.id], it[WorkoutSessions.startedAt], it[WorkoutSessions.endedAt], it[WorkoutSessions.tz]) }
}

/** 세션들의 대상 세트(삭제·워밍업 제외, 끝낸 세트, reps>0 또는 duration>0) */
internal fun loadAnalysisSets(sessionIds: Collection<UUID>): List<ASet> {
    if (sessionIds.isEmpty()) return emptyList()
    val join = WorkoutSets
        .join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
        .join(Exercises, JoinType.INNER, SessionExercises.exerciseId, Exercises.id)
    return sessionIds.toList().chunked(500).flatMap { chunk ->
        join.selectAll().where {
            (SessionExercises.sessionId inList chunk) and SessionExercises.deletedAt.isNull() and WorkoutSets.deletedAt.isNull() and
                (WorkoutSets.isWarmup eq false) and WorkoutSets.completedAt.isNotNull()
        }.map {
            ASet(
                sessionId = it[SessionExercises.sessionId],
                exerciseId = it[SessionExercises.exerciseId],
                type = it[Exercises.type],
                primary = it[Exercises.primaryMuscle],
                secondary = it[Exercises.secondaryMuscles],
                weightKg = it[WorkoutSets.weightKg]?.toDouble(),
                addedKg = it[WorkoutSets.addedWeightKg]?.toDouble(),
                reps = it[WorkoutSets.reps],
                durationSec = it[WorkoutSets.durationSec],
            )
        }.filter { it.counts() }
    }
}

internal fun loadBodyWeights(uid: UUID): BodyWeights =
    BodyWeights(
        BodyMeasurements.selectAll().where {
            (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull() and BodyMeasurements.weightKg.isNotNull()
        }.map { it[BodyMeasurements.measuredAt] to it[BodyMeasurements.weightKg]!!.toDouble() },
    )

/** 사용자 기준 시간대: 요청 tz > 가장 최근 세션 tz > Asia/Seoul */
internal fun anchorZone(uid: UUID, tzArg: String?): ZoneId {
    if (!tzArg.isNullOrBlank()) {
        return try { ZoneId.of(tzArg) } catch (e: DateTimeException) { validation("tz must be an IANA time zone", "tz") }
    }
    val latest = WorkoutSessions.selectAll().where { (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() }
        .orderBy(WorkoutSessions.startedAt to SortOrder.DESC).limit(1).singleOrNull()?.get(WorkoutSessions.tz)
    return zoneOf(latest)
}

/** 세션별 칼로리 추정(kcal). 계산할 수 없으면 값이 null */
fun sessionCalories(uid: UUID, sessionIds: Collection<UUID>): Map<UUID, Int?> {
    if (sessionIds.isEmpty()) return emptyMap()
    val sessions = loadSessionsByIds(uid, sessionIds)
    val sets = loadAnalysisSets(sessions.map { it.id }).groupBy { it.sessionId }
    val bw = loadBodyWeights(uid)
    return sessions.associate { it.id to estimateCalories(it, sets[it.id].orEmpty(), bw.at(it.startedAt)) }
}

// ---------------------------------------------------------------- 주간 부위별 볼륨

const val WEEKLY_VOLUME_DEFAULT_WEEKS = 8
const val WEEKLY_VOLUME_MAX_WEEKS = 52

/** STA-5. 트랜잭션 안에서 호출한다 */
fun statsWeeklyVolume(uid: UUID, weeksArg: Int?, tzArg: String? = null): WeeklyVolume {
    val weeks = weeksArg ?: WEEKLY_VOLUME_DEFAULT_WEEKS
    if (weeks !in 1..WEEKLY_VOLUME_MAX_WEEKS) validation("weeks must be between 1 and $WEEKLY_VOLUME_MAX_WEEKS", "weeks")
    val zone = anchorZone(uid, tzArg)
    val monday = mondayOf(LocalDate.now(zone))
    val first = monday.minusWeeks((weeks - 1).toLong())
    // 세션마다 자기 tz 로 날짜를 정하므로 시간대 차이(±14시간)를 넉넉히 덮고 아래에서 날짜로 다시 거른다
    val sessions = loadSessionsBetween(
        uid,
        first.atStartOfDay(zone).toInstant().minus(2, ChronoUnit.DAYS),
        monday.plusWeeks(1).atStartOfDay(zone).toInstant().plus(2, ChronoUnit.DAYS),
    )
    return weeklyVolume(sessions, loadAnalysisSets(sessions.map { it.id }).withoutAssistedVolume(uid), loadBodyWeights(uid), monday, weeks)
}

// ---------------------------------------------------------------- 기간 요약

private class Totals(val sessions: Int, val sets: Int, val volumeKg: Double, val durationMin: Int, val calories: Int?)

private fun totalsOf(sessions: List<ASession>, sets: List<ASet>, bw: BodyWeights): Totals {
    val bySession = sets.groupBy { it.sessionId }
    var vol = 0.0
    var setCount = 0
    var minutes = 0L
    var kcal = 0
    var anyKcal = false
    for (s in sessions) {
        val ss = bySession[s.id].orEmpty()
        val b = bw.at(s.startedAt)
        setCount += ss.size
        vol += ss.sumOf { it.volumeKg(b) }
        s.endedAt?.let { minutes += Duration.between(s.startedAt, it).toMinutes().coerceIn(0L, CALORIE_MAX_HOURS * 60) }
        estimateCalories(s, ss, b)?.let { kcal += it; anyKcal = true }
    }
    return Totals(sessions.size, setCount, r2(vol), minutes.toInt(), if (anyKcal) kcal else null)
}

private fun periodBounds(period: String, date: LocalDate): Pair<LocalDate, LocalDate> = when (period) {
    "WEEK" -> mondayOf(date).let { it to it.plusDays(6) }
    else -> date.withDayOfMonth(1).let { it to it.plusMonths(1).minusDays(1) }
}

private fun sessionsInRange(uid: UUID, from: LocalDate, to: LocalDate, zone: ZoneId): List<ASession> =
    loadSessionsBetween(
        uid,
        from.atStartOfDay(zone).toInstant().minus(2, ChronoUnit.DAYS),
        to.plusDays(1).atStartOfDay(zone).toInstant().plus(2, ChronoUnit.DAYS),
    ).filter { localDate(it) in from..to }

/**
 * 기간 안 세션에서 나온 PR 수: 종목·기구 묶음(machine_id, null 끼리 한 묶음)마다 세션 단위로 최고 무게 또는 e1RM 이
 * 그때까지 같은 묶음의 최고를 넘으면 1 (STA-4 isWeightPr/isE1rmPr 와 같은 기준, gym-machine-stage3.md 1-4)
 */
private fun countPrs(uid: UUID, periodSessions: List<ASession>, formula: E1rmFormula): Int {
    val inPeriod = periodSessions.map { it.id }.toSet()
    if (inPeriod.isEmpty()) return 0
    val last = periodSessions.maxOf { it.startedAt }
    val exIds = loadAnalysisSets(inPeriod).filter { it.reps != null }.map { it.exerciseId }.distinct()
    var prs = 0
    // 보조(ASSISTED) 종목: 더 낮은 보조 무게가 PR, e1RM PR 은 없다(precision-stage3.md 1-2)
    val assistedIds = com.fitlog.exercise.assistedAmongNow(uid, exIds)
    for ((exMachine, rows) in loadStatSets(uid, exIds, until = last).groupBy { it.set.exerciseId to it.set.machineId }) {
        val assisted = exMachine.first in assistedIds
        var maxW = if (assisted) Double.POSITIVE_INFINITY else Double.NEGATIVE_INFINITY
        var maxE = Double.NEGATIVE_INFINITY
        for ((key, group) in rows.groupBy { it.key() }.toSortedMap(sessionOrder)) {
            val sets = group.map { it.set }
            val top = if (assisted) sets.minOf { it.weightKg } else sets.maxOf { it.weightKg }
            val e1 = if (assisted) null else sets.mapNotNull { ProgramEngine.estimateOneRm(formula, it.weightKg, it.reps) }.maxOrNull()
            val weightBetter = if (assisted) top < maxW else top > maxW
            if (key.second in inPeriod && (weightBetter || (e1 != null && e1 > maxE))) prs++
            if (weightBetter) maxW = top
            if (e1 != null && e1 > maxE) maxE = e1
        }
    }
    return prs
}

private fun oneRmChanges(uid: UUID, periodSessions: List<ASession>, from: LocalDate, zone: ZoneId, formula: E1rmFormula): List<OneRmChange> {
    val inPeriod = periodSessions.map { it.id }.toSet()
    if (inPeriod.isEmpty()) return emptyList()
    val start = from.atStartOfDay(zone).toInstant()
    val last = periodSessions.maxOf { it.startedAt }
    val exIds = loadAnalysisSets(inPeriod).filter { it.reps != null }.map { it.exerciseId }.distinct()
    val all = loadStatSets(uid, exIds, until = last)
    val names = Exercises.selectAll().where { Exercises.id inList exIds }.associate { it[Exercises.id] to it[Exercises.nameKo] }
    fun best(rows: List<StatSet>) = rows.mapNotNull { ProgramEngine.estimateOneRm(formula, it.set.weightKg, it.set.reps) }.maxOrNull()
    val changes = ArrayList<OneRmChange>()
    for ((exId, rows) in all.groupBy { it.set.exerciseId }) {
        val now = best(rows.filter { it.set.sessionId in inPeriod }) ?: continue
        val before = best(rows.filter { it.startedAt < start && it.startedAt >= start.minus(90, ChronoUnit.DAYS) }) ?: continue
        if (r2(now) == r2(before)) continue
        changes += OneRmChange(exId, names[exId] ?: "", r2(before), r2(now))
    }
    return changes.sortedWith(compareByDescending<OneRmChange> { abs(it.toKg - it.fromKg) }.thenBy { it.nameKo }).take(10)
}

/** STA-7. 트랜잭션 안에서 호출한다 */
fun statsSummary(uid: UUID, periodArg: String?, dateArg: String?, tzArg: String? = null): PeriodSummary {
    val period = periodArg ?: "WEEK"
    if (period != "WEEK" && period != "MONTH") validation("period must be WEEK or MONTH", "period")
    val zone = anchorZone(uid, tzArg)
    val date = if (dateArg.isNullOrBlank()) LocalDate.now(zone) else try {
        LocalDate.parse(dateArg.trim())
    } catch (e: DateTimeParseException) {
        validation("date must be yyyy-MM-dd", "date")
    }
    val (from, to) = periodBounds(period, date)
    val (pFrom, pTo) = periodBounds(period, from.minusDays(1))

    val bw = loadBodyWeights(uid)
    val formula = userFormula(uid)
    val sessions = sessionsInRange(uid, from, to, zone)
    val totals = totalsOf(sessions, loadAnalysisSets(sessions.map { it.id }).withoutAssistedVolume(uid), bw)
    val prev = sessionsInRange(uid, pFrom, pTo, zone)
    val prevTotals = totalsOf(prev, loadAnalysisSets(prev.map { it.id }).withoutAssistedVolume(uid), bw)

    val startI = from.atStartOfDay(zone).toInstant()
    val endI = to.plusDays(1).atStartOfDay(zone).toInstant()
    val weights = BodyMeasurements.selectAll().where {
        (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull() and BodyMeasurements.weightKg.isNotNull() and
            (BodyMeasurements.measuredAt greaterEq startI) and (BodyMeasurements.measuredAt less endI)
    }.orderBy(BodyMeasurements.measuredAt to SortOrder.ASC).map { it[BodyMeasurements.weightKg]!!.toDouble() }

    return PeriodSummary(
        from = from.toString(),
        to = to.toString(),
        sessions = totals.sessions,
        totalSets = totals.sets,
        volumeKg = totals.volumeKg,
        durationMin = totals.durationMin,
        caloriesKcal = totals.calories,
        prCount = countPrs(uid, sessions, formula),
        oneRmChanges = oneRmChanges(uid, sessions, from, zone, formula),
        bodyweight = if (weights.isEmpty()) null else BodyweightChange(weights.first(), weights.last()),
        previous = PreviousSummary(prevTotals.sessions, prevTotals.volumeKg, prevTotals.calories),
    )
}
