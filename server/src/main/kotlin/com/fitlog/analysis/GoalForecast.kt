package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.records.Big3
import com.fitlog.stats.mondayOf
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.util.UUID
import kotlin.math.abs

/*
 * v1.5 분석 6~7절: 목표 예측. 주별 값 시리즈(순수) → 선형 회귀 → 예측일과 낙관·보수 범위.
 * DB 입출력은 AnalysisGoals.kt.
 */

internal const val GOAL_REGRESSION_WEEKS = 8
internal const val GOAL_MIN_POINTS = 4
internal const val GOAL_HORIZON_WEEKS = 104.0
internal const val GOAL_MIN_REL_SLOPE = 0.001
internal const val GOAL_CARRY_WEEKS = 3
internal const val GOAL_CURRENT_WEEKS = 4
internal const val GOAL_DELOAD_LOOKBACK_WEEKS = 4

@Serializable
data class ForecastPoint(val weekStart: String, val valueKg: Double? = null, val excluded: Boolean = false)

@Serializable
data class GoalForecast(
    val key: String,
    val type: String,
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID? = null,
    val nameKo: String? = null,
    val targetKg: Double,
    val startKg: Double? = null,
    val currentKg: Double? = null,
    val status: String,
    val reason: String? = null,
    val sampleWeeks: Int,
    val slopeKgPerWeek: Double? = null,
    val slopeStdErrKgPerWeek: Double? = null,
    val predictedDate: String? = null,
    val optimisticDate: String? = null,
    val pessimisticDate: String? = null,
    val series: List<ForecastPoint>,
)

/** 예측 대상(저장된 목표에서 온 값) */
internal class GoalSpec(
    val key: String,
    val type: String,
    val exerciseId: UUID?,
    val nameKo: String?,
    val targetKg: Double,
    val startKg: Double?,
)

/** 3대 종목별 주별 최고 e1RM(오래된 주부터 [weeks] 개). 없는 주는 앞 값을 최대 3주 이어 쓴다 */
internal fun carriedLiftSeries(sets: List<ASetRow>, today: LocalDate, weeks: Int, formula: E1rmFormula): List<List<Double?>> {
    val weekly = weeklyBestE1rm(sets, formula)
    // 이어 쓰기용으로 3주 더 앞에서 시작한다
    val long = weekStarts(today, weeks + GOAL_CARRY_WEEKS)
    return Big3.lifts.map { (_, id) ->
        var last: Double? = null
        var age = 0
        long.map { w ->
            val v = weekly[id]?.get(w)
            if (v != null) { last = v; age = 0; v } else if (last != null && ++age <= GOAL_CARRY_WEEKS) last else null
        }.takeLast(weeks)
    }
}

/** 3대 e1RM 합 주별 시리즈: 세 종목이 모두 값이 있는 주만 값 */
internal fun big3Series(sets: List<ASetRow>, today: LocalDate, weeks: Int, formula: E1rmFormula): List<Double?> {
    val lifts = carriedLiftSeries(sets, today, weeks, formula)
    return (0 until weeks).map { i -> if (lifts.all { it[i] != null }) lifts.sumOf { it[i]!! } else null }
}

/** 주별 값 시리즈(오래된 주부터 [GOAL_REGRESSION_WEEKS] + 1 개, 마지막 = 현재 주). 값 없는 주는 null */
internal fun goalSeries(
    spec: GoalSpec, sets: List<ASetRow>, bodyWeights: List<Pair<LocalDate, Double>>, today: LocalDate, formula: E1rmFormula,
): List<Double?> {
    val ws = weekStarts(today, GOAL_REGRESSION_WEEKS + 1)
    return when (spec.type) {
        "EXERCISE" -> {
            val weekly = weeklyBestE1rm(sets, formula)[spec.exerciseId].orEmpty()
            ws.map { weekly[it] }
        }
        "BIG3_TOTAL" -> big3Series(sets, today, ws.size, formula)
        else -> {
            val byWeek = bodyWeights.groupBy { mondayOf(it.first) }
            ws.map { w -> byWeek[w]?.map { it.second }?.average() }
        }
    }
}

private fun dateAfter(today: LocalDate, weeks: Double): String = today.plusDays(Math.round(weeks * 7.0)).toString()

/**
 * [series] 는 goalSeries 와 같은 길이(마지막 = 현재 주), [deloadWeeks] 는 회귀에서 뺄 주(운동 목표만).
 * 회귀는 현재 주를 뺀 끝난 8주만 쓴다.
 */
internal fun forecastGoal(spec: GoalSpec, series: List<Double?>, deloadWeeks: Set<LocalDate>, today: LocalDate): GoalForecast {
    val ws = weekStarts(today, GOAL_REGRESSION_WEEKS + 1)
    val completed = ws.dropLast(1)
    val excluded = if (spec.type == "BODY_WEIGHT") emptySet() else deloadWeeks
    val points = ws.mapIndexed { i, w -> ForecastPoint(w.toString(), series[i]?.let(::r2), excluded = w in excluded && i < ws.lastIndex) }
    val current: Double? = if (spec.type == "BODY_WEIGHT") series.lastOrNull { it != null }
    else series.takeLast(GOAL_CURRENT_WEEKS).filterNotNull().maxOrNull()

    fun base(status: String, reason: String? = null, n: Int = 0) = GoalForecast(
        key = spec.key, type = spec.type, exerciseId = spec.exerciseId, nameKo = spec.nameKo, targetKg = r2(spec.targetKg),
        startKg = spec.startKg?.let(::r2), currentKg = current?.let(::r2), status = status, reason = reason, sampleWeeks = n, series = points,
    )

    if (current == null) return base("NO_TREND", "INSUFFICIENT_DATA")
    // 방향: 근력 목표는 항상 위(이미 넘었으면 REACHED), 체중 목표만 설정 시점 값(startKg) 대비 아래일 수 있다
    val up = spec.type != "BODY_WEIGHT" || spec.startKg == null || spec.targetKg >= spec.startKg
    val reached = if (up) current >= spec.targetKg else current <= spec.targetKg
    val xs = ArrayList<Double>()
    val ys = ArrayList<Double>()
    completed.forEachIndexed { i, w -> if (w !in excluded) series[i]?.let { xs += i.toDouble(); ys += it } }
    if (reached) return base("REACHED", null, ys.size)
    if (ys.size < GOAL_MIN_POINTS) return base("NO_TREND", "INSUFFICIENT_DATA", ys.size)
    val fit = fitLine(xs, ys) ?: return base("NO_TREND", "INSUFFICIENT_DATA", ys.size)
    val dir = if (up) 1.0 else -1.0
    val minSlope = abs(current) * GOAL_MIN_REL_SLOPE
    val se = fit.slopeStdErr ?: 0.0
    fun weeksTo(slope: Double): Double? =
        if (dir * slope < minSlope) null else ((spec.targetKg - current) / slope).takeIf { it > 0 && it <= GOAL_HORIZON_WEEKS }

    if (dir * fit.slope < minSlope) return base("NO_TREND", "FLAT_OR_WRONG_DIRECTION", ys.size).copy(slopeKgPerWeek = r2(fit.slope), slopeStdErrKgPerWeek = r2(se))
    val mid = weeksTo(fit.slope) ?: return base("NO_TREND", "HORIZON_EXCEEDED", ys.size).copy(slopeKgPerWeek = r2(fit.slope), slopeStdErrKgPerWeek = r2(se))
    val fast = weeksTo(fit.slope + dir * se)
    val slow = weeksTo(fit.slope - dir * se)
    return base("ON_TRACK", null, ys.size).copy(
        slopeKgPerWeek = r2(fit.slope), slopeStdErrKgPerWeek = r2(se),
        predictedDate = dateAfter(today, mid),
        optimisticDate = fast?.let { dateAfter(today, it) },
        pessimisticDate = slow?.let { dateAfter(today, it) },
    )
}

/** 전 종목 합산 세트로 본 디로드 주(월요일 집합). 회귀 창 + 앞 기준 주를 덮도록 넉넉히 계산 */
internal fun deloadWeekSet(sets: List<ASetRow>, today: LocalDate, formula: E1rmFormula): Set<LocalDate> {
    val weeks = GOAL_REGRESSION_WEEKS + 1 + GOAL_DELOAD_LOOKBACK_WEEKS
    return intensityWeeks(sets, today, weeks, formula).filter { it.deload }.map { LocalDate.parse(it.weekStart) }.toSet()
}
