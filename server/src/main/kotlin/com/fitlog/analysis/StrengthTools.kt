package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.util.UUID

/*
 * v1.5 분석 2~4절: 정체 구간(plateau), 부위·근력 균형(balance), 강도 분포(intensity). 순수 함수.
 * 상수와 규칙은 contracts/v1.5/analysis.md 가 기준이다.
 */

// ================================================================ 정체 구간 (2절)

const val PLATEAU_DEFAULT_WEEKS = 8
const val PLATEAU_MIN_WEEKS = 8
const val PLATEAU_MAX_WEEKS = 26
internal const val PLATEAU_MIN_SESSIONS = 4
internal const val PLATEAU_SLOPE_WINDOW = 4
internal const val PLATEAU_RISING_PCT = 0.5
internal const val CAUSE_SPAN_WEEKS = 3
internal const val CAUSE_SETS_DROP = -0.20
internal const val CAUSE_RPE_RISE = 0.5
internal const val CAUSE_FREQ_DROP = -0.5

@Serializable
data class PlateauPoint(val weekStart: String, val e1rmKg: Double? = null, val partial: Boolean)

@Serializable
data class CauseStats(val weeklySets: Double, val avgRpe: Double? = null, val sessionsPerWeek: Double)

@Serializable
data class CauseDelta(val weeklySets: Double, val avgRpe: Double? = null, val sessionsPerWeek: Double)

@Serializable
data class PlateauCauses(val recent: CauseStats, val previous: CauseStats, val delta: CauseDelta, val codes: List<String>)

@Serializable
data class PlateauExercise(
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val sessions: Int,
    val series: List<PlateauPoint>,
    val bestE1rmKg: Double,
    val bestWeekStart: String,
    val slopePctPerWeek: Double,
    val slopeKgPerWeek: Double,
    val status: String,
    val stalledWeeks: Int,
    val causes: PlateauCauses? = null,
    /** 1~10회 세션이 4개 미만이라 11~20회까지 넣은 e1RM 으로 계산했으면 true, 아니면 생략 */
    val wideReps: Boolean? = null,
)

@Serializable
data class PlateauResult(val weeks: Int, val exercises: List<PlateauExercise>)

private fun causeStats(sets: List<ASetRow>, weeks: Int): CauseStats {
    val rpes = sets.mapNotNull { it.rpe }
    return CauseStats(
        weeklySets = r2(sets.size.toDouble() / weeks),
        avgRpe = if (rpes.isEmpty()) null else r2(rpes.average()),
        sessionsPerWeek = r2(sets.map { it.sessionId }.distinct().size.toDouble() / weeks),
    )
}

internal fun plateauAnalysis(
    sets: List<ASetRow>, nameOf: (UUID) -> String, today: LocalDate, weeksArg: Int, formula: E1rmFormula,
): PlateauResult {
    val ws = weekStarts(today, weeksArg)
    val completed = ws.dropLast(1)
    val inWindow = sets.filter { it.date >= ws.first() && it.date <= today }
    val out = ArrayList<PlateauExercise>()
    for ((exId, exSets) in inWindow.groupBy { it.exerciseId }) {
        var e1: (ASetRow) -> Double? = { it.e1rm(formula) }
        var valid = exSets.filter { e1(it) != null }
        var sessions = valid.map { it.sessionId }.distinct().size
        var wide = false
        if (sessions < PLATEAU_MIN_SESSIONS) {
            // 고반복 종목: 11~20회까지 넣어 다시 센다
            e1 = { it.wideE1rmOf(formula) }
            valid = exSets.filter { e1(it) != null }
            sessions = valid.map { it.sessionId }.distinct().size
            wide = true
        }
        if (sessions < PLATEAU_MIN_SESSIONS) continue
        val weekly = HashMap<LocalDate, Double>()
        for (s in valid) weekly.merge(com.fitlog.stats.mondayOf(s.date), e1(s)!!, ::maxOf)

        // 기울기: 최근 4개 끝난 주 중 값이 있는 주
        val last4 = completed.takeLast(PLATEAU_SLOPE_WINDOW)
        val xs = ArrayList<Double>()
        val ys = ArrayList<Double>()
        last4.forEachIndexed { i, w -> weekly[w]?.let { xs += i.toDouble(); ys += it } }
        if (ys.size < 2) continue
        val fit = fitLine(xs, ys) ?: continue
        val pct = fit.slope / ys.average() * 100.0
        val status = if (pct >= PLATEAU_RISING_PCT) "RISING" else if (pct <= -PLATEAU_RISING_PCT) "FALLING" else "STALLED"

        // 최고 주(가장 이른 주), 마지막 끝난 주까지 몇 주 지났는지
        val best = ws.filter { weekly.containsKey(it) }.maxWithOrNull(compareBy<LocalDate> { weekly[it]!! }.thenByDescending { it })!!
        val lastCompleted = completed.last()
        val stalled = if (best >= lastCompleted) 0 else java.time.temporal.ChronoUnit.WEEKS.between(best, lastCompleted).toInt()

        // 원인 후보: 마지막 3개 끝난 주 vs 그 앞 3개 끝난 주
        val recentWeeks = completed.takeLast(CAUSE_SPAN_WEEKS).toSet()
        val prevWeeks = completed.dropLast(CAUSE_SPAN_WEEKS).takeLast(CAUSE_SPAN_WEEKS).toSet()
        val recentSets = exSets.filter { it.counts() && com.fitlog.stats.mondayOf(it.date) in recentWeeks }
        val prevSets = exSets.filter { it.counts() && com.fitlog.stats.mondayOf(it.date) in prevWeeks }
        val causes = if (prevSets.isEmpty()) null else {
            val rc = causeStats(recentSets, CAUSE_SPAN_WEEKS)
            val pc = causeStats(prevSets, CAUSE_SPAN_WEEKS)
            val dRpe = if (rc.avgRpe != null && pc.avgRpe != null) r2(rc.avgRpe - pc.avgRpe) else null
            val delta = CauseDelta(r2(rc.weeklySets - pc.weeklySets), dRpe, r2(rc.sessionsPerWeek - pc.sessionsPerWeek))
            val codes = ArrayList<String>()
            if (status != "RISING") {
                if (pc.weeklySets > 0 && (rc.weeklySets - pc.weeklySets) / pc.weeklySets <= CAUSE_SETS_DROP + 1e-9) codes += "SETS_DOWN"
                if (dRpe != null && dRpe >= CAUSE_RPE_RISE - 1e-9) codes += "RPE_UP"
                if (delta.sessionsPerWeek <= CAUSE_FREQ_DROP + 1e-9) codes += "FREQUENCY_DOWN"
                if (codes.isEmpty()) codes += "NO_CLEAR_CAUSE"
            }
            PlateauCauses(rc, pc, delta, codes)
        }
        val current = ws.last()
        out += PlateauExercise(
            exerciseId = exId, nameKo = nameOf(exId), sessions = sessions,
            series = ws.map { PlateauPoint(it.toString(), weekly[it]?.let(::r2), it == current) },
            bestE1rmKg = r2(weekly[best]!!), bestWeekStart = best.toString(),
            slopePctPerWeek = r2(pct), slopeKgPerWeek = r2(fit.slope), status = status, stalledWeeks = stalled, causes = causes, wideReps = if (wide) true else null,
        )
    }
    val order = mapOf("FALLING" to 0, "STALLED" to 1, "RISING" to 2)
    return PlateauResult(
        weeksArg,
        out.sortedWith(compareBy<PlateauExercise> { order[it.status] }.thenByDescending { it.stalledWeeks }.thenBy { it.nameKo }),
    )
}

// ================================================================ 부위·근력 균형 (3절)

const val BALANCE_DEFAULT_WEEKS = 4
const val BALANCE_MAX_WEEKS = 12
/** SETS 비율 표본: base + other < max(8, 5 × weeks) 세트면 NO_DATA */
internal const val BALANCE_MIN_SETS = 8.0
internal const val BALANCE_MIN_SETS_PER_WEEK = 5.0

internal val PUSH_MUSCLES = listOf("CHEST", "SHOULDERS", "TRICEPS")
internal val PULL_MUSCLES = listOf("BACK", "LATS", "REAR_DELTS", "BICEPS")

@Serializable
data class BalanceRatio(
    val key: String,
    val kind: String,
    val base: Double? = null,
    val other: Double? = null,
    val value: Double? = null,
    val rangeMin: Double,
    val rangeMax: Double,
    val status: String,
    val lackingMuscles: List<String> = emptyList(),
)

private class SetRatioDef(val key: String, val base: List<String>, val other: List<String>, val min: Double, val max: Double)

private val SET_RATIOS = listOf(
    SetRatioDef("PUSH_PULL", PUSH_MUSCLES, PULL_MUSCLES, 1.0, 1.2),
    SetRatioDef("CHEST_BACK", listOf("CHEST"), listOf("BACK", "LATS"), 1.0, 1.3),
    SetRatioDef("QUADS_HAMSTRINGS", listOf("QUADS"), listOf("HAMSTRINGS"), 0.6, 1.0),
    SetRatioDef("FRONT_REAR_DELT", listOf("SHOULDERS"), listOf("REAR_DELTS"), 0.8, 1.2),
)

/** 근육별 세트 크레딧: 주동근 1, 보조근 0.5 */
internal fun muscleCredits(sets: List<ASetRow>): Map<String, Double> {
    val m = HashMap<String, Double>()
    for (s in sets) {
        if (!s.counts()) continue
        m.merge(s.primary, 1.0, Double::plus)
        for (sm in s.secondary.distinct()) if (sm != s.primary) m.merge(sm, SECONDARY_COEF, Double::plus)
    }
    return m
}

private fun judge(value: Double, min: Double, max: Double) = if (value < min) "LOW" else if (value > max) "HIGH" else "IN"

internal fun balanceRatios(
    windowSets: List<ASetRow>, squat: Double?, bench: Double?, deadlift: Double?, weeks: Int = BALANCE_DEFAULT_WEEKS,
): List<BalanceRatio> {
    val credits = muscleCredits(windowSets)
    val out = ArrayList<BalanceRatio>()
    for (d in SET_RATIOS) {
        val base = d.base.sumOf { credits[it] ?: 0.0 }
        val other = d.other.sumOf { credits[it] ?: 0.0 }
        if (base + other < maxOf(BALANCE_MIN_SETS, BALANCE_MIN_SETS_PER_WEEK * weeks)) {
            out += BalanceRatio(d.key, "SETS", r2(base), r2(other), null, d.min, d.max, "NO_DATA")
            continue
        }
        if (base <= 0.0) {
            out += BalanceRatio(d.key, "SETS", r2(base), r2(other), null, d.min, d.max, "HIGH", d.base)
            continue
        }
        val v = other / base
        val st = judge(v, d.min, d.max)
        val lacking = when (st) { "LOW" -> d.other; "HIGH" -> d.base; else -> emptyList() }
        out += BalanceRatio(d.key, "SETS", r2(base), r2(other), r3(v), d.min, d.max, st, lacking)
    }
    fun e1(key: String, base: Double?, other: Double?, min: Double, max: Double): BalanceRatio {
        if (base == null || other == null || base <= 0.0) return BalanceRatio(key, "E1RM", base?.let(::r2), other?.let(::r2), null, min, max, "NO_DATA")
        val v = other / base
        return BalanceRatio(key, "E1RM", r2(base), r2(other), r3(v), min, max, judge(v, min, max))
    }
    out += e1("SQUAT_DEADLIFT", deadlift, squat, 0.80, 0.90)
    out += e1("BENCH_SQUAT", squat, bench, 0.65, 0.75)
    return out
}

// ================================================================ 강도 분포 (4절)

const val INTENSITY_DEFAULT_WEEKS = 12
const val INTENSITY_MIN_WEEKS = 4
const val INTENSITY_MAX_WEEKS = 26
internal val BUCKET_EDGES = doubleArrayOf(0.6, 0.7, 0.8, 0.9)
internal const val DELOAD_MIN_BASELINE_HEAVY = 6.0
internal const val DELOAD_FRACTION = 1.0 / 3.0
internal const val DELOAD_BASELINE_WEEKS = 4

@Serializable
data class IntensityWeek(
    val weekStart: String,
    val buckets: List<Int>,
    val total: Int,
    val heavySets: Int,
    val heavyShare: Double? = null,
    val deload: Boolean,
    val deloadBaselineHeavySets: Double? = null,
    val partial: Boolean,
)

@Serializable
data class IntensityResult(val weeks: List<IntensityWeek>, val bucketEdges: List<Double>)

internal fun bucketOf(pct: Double): Int {
    var i = 0
    while (i < BUCKET_EDGES.size && pct >= BUCKET_EDGES[i] - 1e-12) i++
    return i
}

/** 디로드 주 판정. total·heavy 는 오래된 주부터, 마지막이 현재 주(부분 주)면 [lastIsCurrent] */
internal fun detectDeload(total: List<Int>, heavy: List<Int>, lastIsCurrent: Boolean): List<Pair<Boolean, Double?>> =
    total.indices.map { i ->
        if (lastIsCurrent && i == total.lastIndex) return@map false to null
        if (total[i] < 1) return@map false to null
        val prior = (maxOf(0, i - DELOAD_BASELINE_WEEKS) until i).filter { total[it] > 0 }
        if (prior.size < 2) return@map false to null
        val baseline = prior.map { heavy[it] }.average()
        if (baseline >= DELOAD_MIN_BASELINE_HEAVY && heavy[i] <= baseline * DELOAD_FRACTION + 1e-9) true to r1(baseline) else false to null
    }

/** 주별 강도 분포. [sets] 는 이력 전체(최고 e1RM 기준에 필요), 주 창은 [weeksArg] */
internal fun intensityWeeks(sets: List<ASetRow>, today: LocalDate, weeksArg: Int, formula: E1rmFormula): List<IntensityWeek> {
    val ws = weekStarts(today, weeksArg)
    val history = E1rmHistory(sets, formula)
    val counts = HashMap<LocalDate, IntArray>()
    for (s in sets) {
        if (s.date < ws.first() || s.date > today) continue
        val w = s.weightKg ?: continue
        if (w <= 0.0 || (s.reps ?: 0) < 1) continue
        val best = history.bestAsOf(s.exerciseId, s.date) ?: continue
        counts.getOrPut(com.fitlog.stats.mondayOf(s.date)) { IntArray(BUCKET_EDGES.size + 1) }[bucketOf(w / best)]++
    }
    val rows = ws.map { counts[it] ?: IntArray(BUCKET_EDGES.size + 1) }
    val totals = rows.map { it.sum() }
    val heavy = rows.map { it[3] + it[4] }
    val deload = detectDeload(totals, heavy, lastIsCurrent = true)
    return ws.indices.map { i ->
        IntensityWeek(
            weekStart = ws[i].toString(), buckets = rows[i].toList(), total = totals[i], heavySets = heavy[i],
            heavyShare = if (totals[i] > 0) r3(rows[i][4].toDouble() / totals[i]) else null,
            deload = deload[i].first, deloadBaselineHeavySets = deload[i].second, partial = i == ws.lastIndex,
        )
    }
}
