package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import kotlinx.serialization.Serializable
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.ln
import kotlin.math.min

/*
 * v1.5 분석 9절: 부위별 피로도. 세트 부하(근육 계수 × 강도)를 반감기 지수 감쇠로 합치고,
 * 사용자 자신의 기준(지난 56일 일 최고 부하의 90백분위, 바닥 4.0)으로 0~100 정규화한다. 순수 함수.
 */

internal const val HALF_LIFE_LARGE_H = 48.0
internal const val HALF_LIFE_MEDIUM_H = 36.0
internal const val HALF_LIFE_SMALL_H = 24.0
internal const val RECOVERED_BELOW = 30
internal const val CONFLICT_AT_LEAST = 50
internal const val FATIGUE_REF_FLOOR = 4.0
internal const val FATIGUE_REF_DAYS = 56L
internal const val FATIGUE_REF_MIN_DAYS = 4
internal const val FATIGUE_REF_PERCENTILE = 0.9
internal const val FATIGUE_SERIES_DAYS = 14
internal const val FATIGUE_EVENT_DAYS = 70L
internal const val FATIGUE_DEFAULT_INTENSITY = 0.75
internal const val FATIGUE_MAX_RECOVER_HOURS = 336
internal const val CONFLICT_DAYS = 7

private val LARGE = setOf("QUADS", "HAMSTRINGS", "GLUTES", "CHEST", "BACK", "LATS", "LOWER_BACK")
private val SMALL = setOf("BICEPS", "REAR_DELTS", "FOREARMS", "CALVES", "ABS", "OBLIQUES")
private val NON_MUSCLE = setOf("CARDIO", "FULL_BODY")

internal fun halfLifeHours(muscle: String): Double = if (muscle in LARGE) HALF_LIFE_LARGE_H else if (muscle in SMALL) HALF_LIFE_SMALL_H else HALF_LIFE_MEDIUM_H

@Serializable
data class FatigueDay(val date: String, val score: Int)

@Serializable
data class MuscleFatigueItem(
    val muscle: String,
    val score: Int,
    val rawLoad: Double,
    val referenceLoad: Double,
    val hoursToRecovered: Int,
    val series: List<FatigueDay>,
)

@Serializable
data class ConflictMuscle(val muscle: String, val predictedScore: Int)

@Serializable
data class FatigueConflict(
    val source: String,
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val refId: UUID,
    val planSeq: Int? = null,
    val title: String,
    val date: String,
    val dateEstimated: Boolean,
    val muscles: List<ConflictMuscle>,
)

@Serializable
data class FatigueModelInfo(val halfLifeHours: Map<String, Int>, val recoveredBelow: Int, val conflictAtLeast: Int)

@Serializable
data class MuscleFatigueResult(
    @Serializable(with = com.fitlog.core.InstantSerializer::class) val asOf: Instant,
    val muscles: List<MuscleFatigueItem>,
    val upcomingConflicts: List<FatigueConflict>,
    val model: FatigueModelInfo,
)

internal fun fatigueModelInfo() = FatigueModelInfo(
    mapOf("LARGE" to HALF_LIFE_LARGE_H.toInt(), "MEDIUM" to HALF_LIFE_MEDIUM_H.toInt(), "SMALL" to HALF_LIFE_SMALL_H.toInt()),
    RECOVERED_BELOW, CONFLICT_AT_LEAST,
)

internal class FatigueEvent(val at: Instant, val load: Double)

/** 세트의 강도 0~1: RPE/10, 없으면 %e1RM(0.3~1.0), 둘 다 없으면 0.75 */
internal fun setIntensity(s: ASetRow, history: E1rmHistory): Double {
    s.rpe?.let { return (it / 10.0).coerceIn(0.1, 1.0) }
    val w = s.weightKg
    if (w != null && w > 0.0) {
        val best = history.bestAsOf(s.exerciseId, s.date)
        if (best != null && best > 0.0) return (w / best).coerceIn(0.3, 1.0)
    }
    return FATIGUE_DEFAULT_INTENSITY
}

/** 근육 코드 → 시간순 부하 이벤트. 주동근 1.0, 보조근 0.5, CARDIO 종목·비근육 코드 제외 */
internal fun fatigueEvents(sets: List<ASetRow>, formula: E1rmFormula, since: Instant, until: Instant): Map<String, List<FatigueEvent>> {
    val history = E1rmHistory(sets, formula)
    val out = HashMap<String, MutableList<FatigueEvent>>()
    for (s in sets) {
        if (s.type == "CARDIO" || !s.counts() || s.at < since || s.at > until) continue
        val intensity = setIntensity(s, history)
        if (s.primary !in NON_MUSCLE) out.getOrPut(s.primary) { ArrayList() } += FatigueEvent(s.at, intensity)
        for (m in s.secondary.distinct()) {
            if (m == s.primary || m in NON_MUSCLE) continue
            out.getOrPut(m) { ArrayList() } += FatigueEvent(s.at, intensity * SECONDARY_COEF)
        }
    }
    out.values.forEach { l -> l.sortBy { it.at } }
    return out
}

private fun decay(from: Instant, to: Instant, halfLifeH: Double): Double {
    val h = Duration.between(from, to).toMillis() / 3_600_000.0
    return Math.pow(0.5, h / halfLifeH)
}

/** 부위 하나의 부하 모델 (이벤트는 시간순) */
internal class MuscleLoad(val muscle: String, private val events: List<FatigueEvent>, private val zone: ZoneId, private val asOf: Instant) {
    private val half = halfLifeHours(muscle)

    /** 시각 t 의 부하(t 이전 이벤트만) */
    fun raw(t: Instant): Double {
        var v = 0.0
        var last: Instant? = null
        for (e in events) {
            if (e.at > t) break
            if (last != null) v *= decay(last, e.at, half)
            v += e.load
            last = e.at
        }
        return if (last == null) 0.0 else v * decay(last, t, half)
    }

    /** 날짜별 일 최고 부하(그 날 이월 부하와 그 날 세트 직후 값 중 최대). 세트가 있는 날만 [onlyTrained] */
    private fun dayPeaks(from: LocalDate, to: LocalDate, onlyTrained: Boolean): Map<LocalDate, Double> {
        val out = LinkedHashMap<LocalDate, Double>()
        var v = 0.0
        var last: Instant? = null
        val byDay = events.groupBy { it.at.atZone(zone).toLocalDate() }
        var d = from
        // 시작 날짜 이전 이벤트를 먼저 흡수
        val startInstant = from.atStartOfDay(zone).toInstant()
        for (e in events) {
            if (e.at >= startInstant) break
            if (last != null) v *= decay(last, e.at, half)
            v += e.load
            last = e.at
        }
        while (!d.isAfter(to)) {
            val dayStart = d.atStartOfDay(zone).toInstant()
            var peak = if (last == null) 0.0 else v * decay(last, dayStart, half)
            val todays = byDay[d].orEmpty()
            for (e in todays) {
                if (e.at < dayStart) continue
                if (last != null) v *= decay(last, e.at, half)
                v += e.load
                last = e.at
                if (v > peak) peak = v
            }
            if (!onlyTrained || todays.isNotEmpty()) out[d] = peak
            d = d.plusDays(1)
        }
        return out
    }

    /** 기준 부하: max(P90 of 훈련한 날의 일 최고 부하(지난 56일), 4.0). 훈련일이 4일 미만이면 4.0 */
    val reference: Double by lazy {
        val today = asOf.atZone(zone).toLocalDate()
        val peaks = dayPeaks(today.minusDays(FATIGUE_REF_DAYS - 1), today, onlyTrained = true).values.sorted()
        if (peaks.size < FATIGUE_REF_MIN_DAYS) FATIGUE_REF_FLOOR
        else maxOf(FATIGUE_REF_FLOOR, peaks[ceil(FATIGUE_REF_PERCENTILE * peaks.size).toInt() - 1])
    }

    fun score(t: Instant): Int = min(100, roundInt(raw(t) / reference * 100.0))

    /** 지금 점수가 30 미만이 될 때까지 시간(올림, 최대 336) */
    fun hoursToRecovered(): Int {
        val now = raw(asOf)
        // 점수는 반올림이라 30 미만 = raw/ref*100 < 29.5
        val lim = (RECOVERED_BELOW - 0.5) / 100.0 * reference
        if (now < lim) return 0
        return min(FATIGUE_MAX_RECOVER_HOURS, ceil(half * ln(now / lim) / ln(2.0)).toInt().coerceAtLeast(1))
    }

    /** 오늘 포함 최근 14일 일별 점수(그 날 최고) */
    fun series(): List<FatigueDay> {
        val today = asOf.atZone(zone).toLocalDate()
        val ref = reference
        return dayPeaks(today.minusDays(FATIGUE_SERIES_DAYS - 1L), today, onlyTrained = false)
            .map { (d, p) -> FatigueDay(d.toString(), min(100, roundInt(p / ref * 100.0))) }
    }

    fun hasRecent(): Boolean {
        val since = asOf.minus(Duration.ofDays(FATIGUE_SERIES_DAYS.toLong()))
        return events.any { it.at >= since }
    }

    val rawNow: Double get() = raw(asOf)
}

internal class FatigueModel(val loads: Map<String, MuscleLoad>, val asOf: Instant, val zone: ZoneId) {
    fun score(muscle: String, t: Instant): Int = loads[muscle]?.score(t) ?: 0

    fun items(): List<MuscleFatigueItem> = loads.values.filter { it.hasRecent() }.map { l ->
        MuscleFatigueItem(
            muscle = l.muscle, score = l.score(asOf), rawLoad = r2(l.rawNow), referenceLoad = r2(l.reference),
            hoursToRecovered = l.hoursToRecovered(), series = l.series(),
        )
    }.sortedWith(compareByDescending<MuscleFatigueItem> { it.score }.thenBy { it.muscle })

    /** 지금 시각 기준 상위 [n] 부위 점수의 평균(없으면 null) */
    fun topAverage(n: Int): Int? {
        val top = loads.values.map { it.score(asOf) }.sortedDescending().take(n)
        return if (top.isEmpty()) null else roundInt(top.average())
    }
}

internal fun buildFatigueModel(sets: List<ASetRow>, formula: E1rmFormula, asOf: Instant, zone: ZoneId): FatigueModel {
    val since = asOf.minus(Duration.ofDays(FATIGUE_EVENT_DAYS))
    val events = fatigueEvents(sets, formula, since, asOf)
    return FatigueModel(events.mapValues { (m, l) -> MuscleLoad(m, l, zone, asOf) }, asOf, zone)
}

/** 예정 세션의 예정 시각: 날짜의 현지 정오, 오늘이고 정오가 지났으면 지금 */
internal fun plannedInstant(date: LocalDate, asOf: Instant, zone: ZoneId): Instant {
    val noon = date.atTime(12, 0).atZone(zone).toInstant()
    return if (noon < asOf) asOf else noon
}

/** 예정 세션의 주동근 중 예측 점수가 50 이상인 것 (점수 내림차순). 없으면 빈 목록 */
internal fun conflictMuscles(model: FatigueModel, primaryMuscles: Collection<String>, date: LocalDate): List<ConflictMuscle> {
    val t = plannedInstant(date, model.asOf, model.zone)
    return primaryMuscles.distinct().filter { it !in NON_MUSCLE }.map { ConflictMuscle(it, model.score(it, t)) }
        .filter { it.predictedScore >= CONFLICT_AT_LEAST }
        .sortedWith(compareByDescending<ConflictMuscle> { it.predictedScore }.thenBy { it.muscle })
}
