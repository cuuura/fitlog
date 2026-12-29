package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.records.wideE1rm
import com.fitlog.stats.mondayOf
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min

/*
 * v1.5 분석 개편(contracts/v1.5/analysis-overview.md 1절)의 순수 계산. DB 를 읽지 않는다(Overview.kt 가 읽어 넣는다).
 */

internal const val OV_UP_PCT = 0.005
internal const val OV_DOWN_PCT = 0.03
internal const val OV_BASELINE_GAP_DAYS = 21L
internal const val OV_SCORE_MAX_REPS = 30
internal const val OV_DEFAULT_BODY_KG = 80.0
internal const val OV_EXERCISE_MAX = 20
internal const val OV_LIGHT_RATIO = 0.65
internal const val OV_LIGHT_MIN_WEEKS = 4
internal const val OV_LIGHT_LOOKBACK_WEEKS = 26
internal const val OV_TREND_WEEKS = 8
internal const val OV_TREND_MIN_POINTS = 4

// ================================================================ 종목별 진척 (1-4)

private fun ASetRow.score(meaning: String, bodyKg: Double): Double? {
    val r = reps?.takeIf { it > 0 }?.coerceAtMost(OV_SCORE_MAX_REPS)
    return when (meaning) {
        "ASSISTED" -> r?.let { max(0.0, bodyKg - (weightKg ?: 0.0)) * (1 + it / 30.0) }
        "BODYWEIGHT" -> r?.toDouble()
        "DURATION" -> durationSec?.takeIf { it > 0 }?.toDouble()
        else -> if (r == null || (weightKg ?: 0.0) <= 0.0) null else weightKg!! * (1 + r / 30.0)
    }
}

private fun meaningOf(sets: List<ASetRow>): String = when {
    sets.any { it.assisted } -> "ASSISTED"
    sets.any { (it.weightKg ?: 0.0) > 0.0 && (it.reps ?: 0) > 0 } -> "NORMAL"
    sets.any { (it.reps ?: 0) > 0 } -> "BODYWEIGHT"
    else -> "DURATION"
}

/** 세션의 최고 세트 */
private class Best(val date: LocalDate, val set: ASetRow, val score: Double) {
    fun point(meaning: String) = OvSetPoint(
        date.toString(), set.weightKg?.takeIf { it > 0.0 }?.let(::r2),
        set.reps?.takeIf { meaning != "DURATION" }, set.durationSec?.takeIf { meaning == "DURATION" },
    )
}

private fun compare(now: Double, before: Double, middle: String): String = when {
    before <= 0.0 -> "SAME"
    now > before * (1 + OV_UP_PCT) + 1e-9 -> "UP"
    now < before * (1 - OV_DOWN_PCT) - 1e-9 -> "DOWN"
    else -> middle
}

/** 마지막 세션과 비교할 세션: 21일 이상 앞선 것 중 가장 최근, 없으면 첫 세션. 가벼운 주 세션은 다른 것이 있으면 고르지 않는다 */
private fun baselineOf(all: List<Best>, lightWeeks: Set<LocalDate>): Pair<Best, String>? {
    if (all.size < 2) return null
    val list = all.dropLast(1).filter { mondayOf(it.date) !in lightWeeks }.ifEmpty { all.dropLast(1) } + all.last()
    val cut = list.last().date.minusDays(OV_BASELINE_GAP_DAYS)
    val old = list.lastOrNull { it.date <= cut }
    return if (old != null) old to "WEEKS_AGO" else list.first() to "FIRST"
}

/**
 * 한 종목의 진척. [sets] 는 창 안의 그 종목 작업 세트, [lightWeeks] 는 지난 가벼운 주(월요일).
 * 점수를 낼 수 있는 세트가 없으면 null
 */
internal fun exerciseProgress(
    exerciseId: UUID, nameKo: String, sets: List<ASetRow>, lightWeeks: Set<LocalDate>, bodyKg: Double,
): OvExercise? {
    if (sets.isEmpty()) return null
    val meaning = meaningOf(sets)
    val bests = sets.groupBy { it.sessionId }.values.mapNotNull { list ->
        list.mapNotNull { s -> s.score(meaning, bodyKg)?.let { Best(s.date, s, it) } }
            .maxWithOrNull(compareBy<Best> { it.score }.thenByDescending { it.set.at })
    }.sortedWith(compareBy<Best> { it.date }.thenBy { it.set.at })
    if (bests.isEmpty()) return null
    val last = bests.last()
    val baseline = baselineOf(bests, lightWeeks)
    var stalled: Int? = null
    var status = "NEW"
    if (bests.size >= 2) {
        val heavy = bests.filter { mondayOf(it.date) !in lightWeeks }
        if (bests.size >= 4 && heavy.size >= 4) {
            val before = heavy.dropLast(3)
            status = compare(heavy.takeLast(3).maxOf { it.score }, before.maxOf { it.score }, "STALLED")
            if (status == "STALLED" || status == "DOWN") {
                val top = heavy.maxOf { it.score }
                val first = heavy.first { it.score >= top - 1e-9 }.date
                stalled = (ChronoUnit.DAYS.between(first, last.date) / 7).toInt()
                if (status == "STALLED" && stalled < 3) { status = "SAME"; stalled = null }
            }
        } else if (bests.size >= 4) {
            // 가벼운 주를 뺐더니 4개 미만: 남은 세션끼리 2~3개 규칙(디로드 주의 낮은 기록을 하락으로 보지 않는다)
            val b = baselineOf(heavy, lightWeeks)
            status = if (b == null) "SAME" else compare(heavy.last().score, b.first.score, "SAME")
        } else {
            status = compare(last.score, baseline!!.first.score, "SAME")
        }
    }
    val base = baseline?.first
    fun <T> diff(a: T?, b: T?, f: (T, T) -> T): T? = if (a == null || b == null) null else f(a, b)
    val lp = last.point(meaning)
    val bp = base?.point(meaning)
    return OvExercise(
        exerciseId = exerciseId, nameKo = nameKo, meaning = meaning, sessions = bests.size, status = status,
        baseline = bp, baselineKind = baseline?.second, last = lp,
        deltaKg = diff(lp.weightKg, bp?.weightKg) { a, b -> r2(a - b) },
        deltaReps = diff(lp.reps, bp?.reps) { a, b -> a - b },
        deltaSec = diff(lp.durationSec, bp?.durationSec) { a, b -> a - b },
        stalledWeeks = stalled,
    )
}

private fun rank(e: OvExercise): Int = when {
    e.status == "DOWN" && e.sessions >= 4 -> 0
    e.status == "STALLED" -> 1
    e.status == "UP" -> 2
    e.status == "NEW" -> 4
    else -> 3
}

/**
 * 판단 항목에 나온 종목([named]) → 경고(세션 4개 이상 DOWN → STALLED, 그 안에서 주요 종목 먼저, stalledWeeks 큰 순)
 * → UP → SAME → NEW. 같으면 최근 4주 세트 많은 순, 이름 순
 */
internal fun sortExercises(list: List<OvExercise>, recentSets: Map<UUID, Int>, named: Set<UUID> = emptySet()): List<OvExercise> =
    list.sortedWith(
        compareBy<OvExercise> { if (it.exerciseId in named) 0 else 1 }
            .thenBy { rank(it) }
            .thenBy { if (rank(it) <= 1 && it.exerciseId in MAIN_LIFTS) 0 else 1 }
            .thenByDescending { if (rank(it) <= 1) it.stalledWeeks ?: 0 else 0 }
            .thenByDescending { recentSets[it.exerciseId] ?: 0 }
            .thenBy { it.nameKo }
            .thenBy { it.exerciseId.toString() },
    )

// ================================================================ 계획 (1-2)

/** 계획의 본 세트 하나. [spare] 는 목표 여유 횟수(RIR, 10 − RPE, 둘 다 없으면 2) */
internal class PlanSet(val reps: Int, val weightKg: Double?, val spare: Double = 2.0)

/** 종목을 아직 안 고른 슬롯은 [exerciseId] 가 null */
internal class PlanExercise(val exerciseId: UUID?, val sets: List<PlanSet>, val accessory: Boolean = false)

internal class PlanDayRow(val planSeq: Int, val date: LocalDate, val exercises: List<PlanExercise>) {
    val setCount: Int get() = exercises.sumOf { it.sets.size }
}

internal fun planSpare(targetRir: Int?, targetRpe: Double?): Double =
    targetRir?.toDouble() ?: targetRpe?.let { max(0.0, 10.0 - it) } ?: 2.0

/** 계획 세트로 본 1RM 어림: 목표 횟수 + 여유(합은 20회까지) */
internal fun planE1rm(formula: E1rmFormula, set: PlanSet): Double? {
    if (set.reps <= 0) return null
    return wideE1rm(formula, set.weightKg, min(20, floor(set.reps + set.spare).toInt()))
}

/** 계획에서 온 현재 값. [ratio] = 그 종목 1RM ÷ 대상 종목 1RM(자기 자신이면 1) */
internal class PlanEstimate(
    val exerciseId: UUID, val ratio: Double, val kg: Double, val set: PlanSet, val date: LocalDate,
)

/**
 * [days] 중 [lift] 자신, 없으면 [lift] 를 유추 기준으로 하는 종목([children]: 종목 → 비율, 1/4~4배) 중 비율이 1 에 가장 가까운 것.
 * 같은 종목 안에서는 가장 큰 어림
 */
internal fun planEstimate(
    days: List<PlanDayRow>, lift: UUID, children: Map<UUID, Double>, formula: E1rmFormula,
): PlanEstimate? {
    val ratios = children.filterValues { it >= 0.25 - 1e-9 && it <= 4.0 + 1e-9 } + (lift to 1.0)
    val all = days.flatMap { d ->
        d.exercises.flatMap { e ->
            val id = e.exerciseId
            val r = id?.let { ratios[it] }
            if (id == null || r == null) emptyList()
            else e.sets.mapNotNull { s -> planE1rm(formula, s)?.let { PlanEstimate(id, r, r2(it / r), s, d.date) } }
        }
    }
    return all.minWithOrNull(
        compareBy<PlanEstimate> { it.exerciseId != lift }.thenBy { abs(ln(it.ratio)) }.thenBy { it.exerciseId.toString() }
            .thenByDescending { it.kg }.thenBy { it.date },
    )
}

// ================================================================ 근력 예상 (1-3)

/** 끝난 최근 8주 값([weekly], 오래된 주부터)의 추세로 4주 뒤 */
internal fun trendForecast(weekly: List<Double?>, current: Double, status: String, today: LocalDate): OvForecast? {
    val xs = ArrayList<Double>()
    val ys = ArrayList<Double>()
    weekly.forEachIndexed { i, v -> if (v != null) { xs += i.toDouble(); ys += v } }
    if (ys.size < OV_TREND_MIN_POINTS) return null
    val fit = fitLine(xs, ys) ?: return null
    val slope = fit.slope.coerceIn(-current * 0.01, current * 0.01)
    // 상태 칩과 예상이 어긋나지 않게
    val b = when (status) {
        "STALLED" -> 0.0
        "UP" -> max(slope, 0.0)
        "DOWN" -> min(slope, 0.0)
        else -> slope
    }
    val kg = current + 4 * b
    val half = max(4 * (fit.slopeStdErr ?: 0.0), kg * 0.02)
    return OvForecast("TREND", today.plusWeeks(4).toString(), r2(kg), r2(kg - half), r2(kg + half))
}

/**
 * 계획 무게의 증가 비율로 마지막 계획 주의 값. [days] 는 ALL_SUCCESS 시뮬레이션 계획, [ids] 는 볼 종목(앞의 것 우선).
 * 앞 창(지금부터 [windowWeeks] 주)과 뒤 창(마지막 [windowWeeks] 주)이 겹치지 않고 뒤가 더 클 때만
 */
internal fun planForecast(
    days: List<PlanDayRow>, ids: List<UUID>, windowWeeks: Int, current: Double, estimated: Boolean,
    today: LocalDate, formula: E1rmFormula,
): OvForecast? {
    val lastMonday = days.maxOfOrNull { it.date }?.let(::mondayOf) ?: return null
    val lastSunday = lastMonday.plusDays(6)
    val frontEnd = today.plusDays(7L * windowWeeks - 1)
    val backStart = lastSunday.minusDays(7L * windowWeeks - 1)
    if (backStart <= frontEnd) return null
    fun best(id: UUID, from: LocalDate, to: LocalDate) = days.filter { it.date >= from && it.date <= to }
        .flatMap { d -> d.exercises.filter { it.exerciseId == id }.flatMap { it.sets } }
        .mapNotNull { planE1rm(formula, it) }.maxOrNull()
    for (id in ids) {
        val p0 = best(id, today, frontEnd) ?: continue
        val p1 = best(id, backStart, lastSunday) ?: continue
        if (p1 <= p0) return null
        val n = ChronoUnit.WEEKS.between(mondayOf(today), lastMonday).coerceAtLeast(1)
        val kg = current * min(p1 / p0, 1 + min(0.10, 0.01 * n))
        val band = if (estimated) 0.15 else 0.05
        return OvForecast("PLAN", lastSunday.toString(), r2(kg), r2(kg * (1 - band)), r2(kg * (1 + band)))
    }
    return null
}

// ================================================================ 흐름 (1-7)

/**
 * 달력 주 → 프로그램 주차. [base] 주가 [baseNo] 주차이고 나머지는 달력으로 센다.
 * 기간이 있으면 다음 회차가 있는 주가 기준이라 진행이 밀리거나 이번 주를 일찍 끝내도 앞 계획의 주차가 맞는다.
 * 1 미만이거나 [totalWeeks] 를 넘으면 null, 반복 프로그램은 [from](첫 운동 주)부터 한 바퀴 단위로 돈다
 */
internal class WeekLabel(
    private val base: LocalDate, private val baseNo: Int, private val totalWeeks: Int?, private val repeats: Boolean, val from: LocalDate,
) {
    fun of(week: LocalDate): Int? {
        if (week < from) return null
        val n = baseNo + ChronoUnit.WEEKS.between(base, week).toInt()
        if (totalWeeks == null) return n.takeIf { it >= 1 }
        return if (repeats) Math.floorMod(n - 1, totalWeeks) + 1 else n.takeIf { it in 1..totalWeeks }
    }
}

internal const val OV_LIGHT_INTENSITY = 0.85
internal const val OV_LIGHT_REF_WEEKS = 3
internal const val OV_LIGHT_MAX_RUN = 2

private fun median(values: List<Int>): Double {
    val s = values.sorted()
    return if (s.size % 2 == 1) s[s.size / 2].toDouble() else (s[s.size / 2 - 1] + s[s.size / 2]) / 2.0
}

private fun finishedWeeks(curMonday: LocalDate): List<LocalDate> =
    (OV_LIGHT_LOOKBACK_WEEKS downTo 1).map { curMonday.minusWeeks(it.toLong()) }

/** 양 규칙의 경계(세트 있는 주 4주 이상의 중앙값 × 0.65). 표본이 모자라면 null */
internal fun volumeLimit(weeks: List<LocalDate>, sets: Map<LocalDate, Int>): Double? =
    if (weeks.size < OV_LIGHT_MIN_WEEKS) null else median(weeks.map { sets[it] ?: 0 }) * OV_LIGHT_RATIO

private fun lightAmong(weeks: List<LocalDate>, sets: Map<LocalDate, Int>): Set<LocalDate> {
    val limit = volumeLimit(weeks, sets) ?: return emptySet()
    return weeks.filter { val v = sets[it] ?: 0; v > 0 && v <= limit + 1e-9 }.toSet()
}

/** 지난 가벼운 주: 최근 26주의 끝난 주 중 세트가 있는 주들의 중앙값 × 0.65 이하 */
internal fun pastLightWeeks(done: Map<LocalDate, Int>, curMonday: LocalDate): Set<LocalDate> =
    lightAmong(finishedWeeks(curMonday).filter { (done[it] ?: 0) > 0 }, done)

/** 온전한 계획 주: 다음 주 이후, 계획 첫 주~마지막 주 안, 마지막 주는 끝이 있는 프로그램([includeLast])만 */
internal fun intactPlanWeeks(days: List<PlanDayRow>, curMonday: LocalDate, includeLast: Boolean): List<LocalDate> {
    if (days.isEmpty()) return emptyList()
    val first = mondayOf(days.minOf { it.date })
    val last = mondayOf(days.maxOf { it.date })
    val from = maxOf(first, curMonday.plusWeeks(1))
    val to = if (includeLast) last else last.minusWeeks(1)
    return generateSequence(from) { it.plusWeeks(1) }.takeWhile { it <= to }.toList()
}

/** 앞으로의 가벼운 주(온전한 계획 주의 중앙값 × 0.65 이하) */
internal fun futureLightWeeks(intact: List<LocalDate>, planned: Map<LocalDate, Int>): Set<LocalDate> = lightAmong(intact, planned)

/**
 * 판정하지 않지만(이번 주, 온전한 계획 주가 4주 미만일 때의 앞으로의 주) 세트가 경계 이하라 이어짐에는 세는 주.
 * 경계는 온전한 계획 주의 것, 없으면 지난 주의 것
 */
internal fun bridgeWeeks(
    intact: List<LocalDate>, planned: Map<LocalDate, Int>, done: Map<LocalDate, Int>, curMonday: LocalDate,
): Set<LocalDate> {
    val limit = volumeLimit(intact, planned)
        ?: volumeLimit(finishedWeeks(curMonday).filter { (done[it] ?: 0) > 0 }, done) ?: return emptySet()
    val ahead = if (intact.size < OV_LIGHT_MIN_WEEKS) planned.keys.filter { it > curMonday } else emptyList()
    return (ahead + curMonday).filter { val v = (done[it] ?: 0) + (planned[it] ?: 0); v > 0 && v <= limit + 1e-9 }.toSet()
}

/**
 * 달력으로 3주 이상 이어진 주는 회복주가 아니다(피킹처럼 줄이는 단계이거나 오래 쉰 것). 그런 주를 뺀 나머지.
 * [bridge] 는 결과에는 넣지 않고 이어짐을 셀 때만 쓰는 주([bridgeWeeks])
 */
internal fun withoutLongRuns(weeks: Set<LocalDate>, bridge: Set<LocalDate> = emptySet()): Set<LocalDate> {
    val all = (weeks + bridge).sorted()
    val out = HashSet<LocalDate>()
    var i = 0
    while (i < all.size) {
        var j = i + 1
        while (j < all.size && all[j] == all[j - 1].plusWeeks(1)) j++
        if (j - i <= OV_LIGHT_MAX_RUN) out += all.subList(i, j).filter { it in weeks }
        i = j
    }
    return out
}

/**
 * 강도 규칙: [judged] 주마다 주요 종목의 그 주 최고 e1RM ÷ 앞 3주의 최고 e1RM 의 평균이 0.85 이하면 회복주.
 * [best] 는 주 → 종목 → 최고 e1RM(기록과 남은 계획 중 큰 값), [needed] 는 견줄 수 있어야 하는 종목 수.
 * [volumeLight] 와 앞에서 걸린 주는 견주는 대상에서 뺀다. 3주 이상 이어지면 회복주로 보지 않는다
 */
internal fun intensityLightWeeks(
    judged: List<LocalDate>, best: Map<LocalDate, Map<UUID, Double>>, needed: Int, volumeLight: Set<LocalDate> = emptySet(),
): Set<LocalDate> {
    val light = HashSet<LocalDate>()
    for (w in judged.distinct().sorted()) {
        val own = best[w] ?: continue
        val refs = (1..OV_LIGHT_REF_WEEKS).map { w.minusWeeks(it.toLong()) }.filter { it !in volumeLight && it !in light }
        val ratios = own.mapNotNull { (id, now) ->
            refs.mapNotNull { best[it]?.get(id) }.maxOrNull()?.takeIf { it > 0.0 }?.let { now / it }
        }
        if (ratios.size >= max(1, needed) && ratios.average() <= OV_LIGHT_INTENSITY + 1e-9) light += w
    }
    return withoutLongRuns(light)
}

/** 지난주부터 거꾸로, 가볍지도 비지도 않은 주가 이어진 수 */
internal fun weeksSinceLight(done: Map<LocalDate, Int>, light: Set<LocalDate>, curMonday: LocalDate): Int =
    finishedWeeks(curMonday).asReversed().takeWhile { (done[it] ?: 0) > 0 && it !in light }.size

/** 16주를 넘으면 지난 주를 최대 8주까지 남기고, 그래도 넘으면 뒤를 자른다 */
internal fun trimFlowWeeks(weeks: List<LocalDate>, curMonday: LocalDate): List<LocalDate> {
    if (weeks.size <= 16) return weeks
    val past = weeks.count { it < curMonday }
    return weeks.drop(max(0, past - 8)).take(16)
}

// ================================================================ 몸 (1-6)

/** 신체 측정 하나(날짜는 사용자 tz) */
internal class BodyPoint(
    val date: LocalDate, val weightKg: Double?, val fatPct: Double?, val fatMassKg: Double?, val leanKg: Double?,
)

/** 지방·제지방을 알 수 있는 측정이면 구성 한 점. 체중이 없으면 3일 안의 가장 가까운 체중 */
private fun compositionOf(p: BodyPoint, all: List<BodyPoint>): OvCompositionPoint? {
    val weight = p.weightKg ?: all.filter { it.weightKg != null && abs(ChronoUnit.DAYS.between(it.date, p.date)) <= 3 }
        .minByOrNull { abs(ChronoUnit.DAYS.between(it.date, p.date)) }?.weightKg ?: return null
    val fat = p.fatMassKg ?: p.fatPct?.let { weight * it / 100.0 } ?: return null
    val lean = p.leanKg ?: (weight - fat)
    return OvCompositionPoint(p.date.toString(), r2(weight), r2(lean), r2(fat))
}

/** [points] 는 측정 전체(시간순), 창은 [windowStart]~[today] */
internal fun bodyOverview(points: List<BodyPoint>, windowStart: LocalDate, today: LocalDate): OvBody {
    val inWindow = points.filter { it.date >= windowStart && it.date <= today }
    val weights = inWindow.filter { it.weightKg != null }
    val latest = weights.lastOrNull() ?: points.lastOrNull { it.weightKg != null }
    val fatPct = (inWindow.lastOrNull { it.fatPct != null } ?: points.lastOrNull { it.fatPct != null })?.fatPct
    if (latest == null) return OvBody("NO_DATA", fatPct = fatPct, series = emptyList())

    val series = if (weights.isEmpty()) listOf(OvPoint(mondayOf(latest.date).toString(), r2(latest.weightKg!!)))
    else weights.groupBy { mondayOf(it.date) }.toSortedMap().map { (w, l) -> OvPoint(w.toString(), r2(l.map { it.weightKg!! }.average())) }

    var delta: Double? = null
    var pct: Double? = null
    var from: LocalDate? = null
    if (weights.size >= 2) {
        val first = weights.first()
        val days = ChronoUnit.DAYS.between(first.date, latest.date)
        if (days >= 7) {
            delta = latest.weightKg!! - first.weightKg!!
            from = first.date
            if (days >= 14) pct = delta / first.weightKg * 100.0 / (days / 7.0)
        }
    }

    val comps = inWindow.mapNotNull { p -> compositionOf(p, points)?.let { p.date to it } }
    val composition = comps.lastOrNull()?.let { (toDate, to) ->
        comps.firstOrNull { ChronoUnit.DAYS.between(it.first, toDate) >= 14 }?.let { OvComposition(it.second, to) }
    }
    val change = composition?.let { it.to.weightKg - it.from.weightKg }

    val status = when {
        delta == null -> "SINGLE"
        pct != null && pct <= -1.0 -> "FAST_LOSS"
        composition != null && abs(change!!) >= 0.5 - 1e-9 ->
            if (change < 0) {
                if (composition.from.fatKg - composition.to.fatKg >= -change * 0.5 - 1e-9) "LOSING_MOSTLY_FAT" else "LOSING_LEAN"
            } else {
                if (composition.to.leanKg - composition.from.leanKg >= change * 0.5 - 1e-9) "GAINING_MOSTLY_LEAN" else "GAINING_FAT"
            }
        composition == null && delta <= -0.5 + 1e-9 -> "WEIGHT_DOWN"
        composition == null && delta >= 0.5 - 1e-9 -> "WEIGHT_UP"
        else -> "STABLE"
    }
    return OvBody(
        status, r2(latest.weightKg!!), delta?.let(::r2), from?.toString(), latest.date.toString(), pct?.let(::r2), fatPct,
        composition, series,
    )
}

// ================================================================ 판단 (1-8)

/** 주요 종목: 3대 + 오버헤드 프레스 */
internal val MAIN_LIFTS: Set<UUID> = setOf(
    com.fitlog.records.Big3.SQUAT, com.fitlog.records.Big3.BENCH, com.fitlog.records.Big3.DEADLIFT,
    UUID.fromString("019b76da-4000-7000-8000-000000000009"),
)

/** 판단에 쓰는 부위. BACK 은 BACK 과 LATS 를 합쳐 센 값([backGroupCredit])을 받는다 */
internal val JUDGED_MUSCLES = listOf("CHEST", "BACK", "SHOULDERS", "QUADS", "HAMSTRINGS", "BICEPS", "TRICEPS")

/** 최근 28일 목표 세트(종목별) */
internal class TargetStat(val exerciseId: UUID, val nameKo: String, val sets: Int, val successes: Int) {
    val rate: Double get() = if (sets == 0) 0.0 else successes.toDouble() / sets
}

internal class DecisionProgram(
    val daysPerWeek: Int, val completed: Int, val endsSoon: Boolean,
    /** 지금까지 계획 회차와 출석률, 시작 후 일수 */
    val planned: Int, val attendanceRate: Double?, val daysSinceStart: Long,
    /** 끝난 주의 실제 평균 세션 수 */
    val actualPerWeek: Double,
) {
    val attendanceEnough: Boolean get() = planned >= ATTENDANCE_MIN_PLANNED && daysSinceStart >= ATTENDANCE_MIN_DAYS && attendanceRate != null
}

internal class DecisionInput(
    val hasRecords: Boolean,
    val program: DecisionProgram?,
    /** 세트가 있는 끝난 주 수(전체 기록) */
    val finishedWeeks: Int,
    val fatigueDeload: Boolean,
    val weeksSinceLight: Int,
    /** 앞으로 3주 안에 가벼운 주가 있는가 */
    val lightSoon: Boolean,
    val nextLightWeekNo: Int?,
    val targets: List<TargetStat>,
    /** 전체 종목의 진척(잘라내기 전) */
    val exercises: List<OvExercise>,
    val musclesBasis: String,
    /** 근육 → 보통 한 주 세트 */
    val typical: Map<String, Double>,
    /** 프로그램이 없을 때: 최근 끝난 4주 중 기록 있는 주의 평균 세션 수 */
    val recentPerWeek: Double?,
    /** 이번 주나 다음 주가 가벼운 주인가 */
    val lightNow: Boolean = false,
)

private val BACK_GROUP = setOf("BACK", "LATS")

/** 등·광배를 한 부위로 센 세트 하나의 크레딧: 주동근이면 1, 보조근에만 있으면 0.5(둘 다 있어도 한 번) */
internal fun backGroupCredit(primary: String, secondary: List<String>): Double = when {
    primary in BACK_GROUP -> 1.0
    secondary.any { it in BACK_GROUP } -> 0.5
    else -> 0.0
}

private fun targetOf(muscle: String): Double = com.fitlog.recommend.WEEKLY_SET_TARGETS.getValue(muscle)

private fun intensityItem(i: DecisionInput): OvDecisionItem {
    val key = "INTENSITY"
    val sets = i.targets.sumOf { it.sets }
    if (sets < 20) return OvDecisionItem(key, "WAIT", "NEED_SETS", count = 20 - sets)
    val rate = i.targets.sumOf { it.successes }.toDouble() / sets
    if (rate < 0.8) return OvDecisionItem(key, "LOWER", "SUCCESS_LOW", value = r3(rate))
    i.targets.filter { it.exerciseId in MAIN_LIFTS && it.sets >= 6 && it.rate < 0.7 }.minByOrNull { it.rate }?.let {
        return OvDecisionItem(key, "LOWER", "LIFT_SUCCESS_LOW", value = r3(it.rate), exerciseId = it.exerciseId, nameKo = it.nameKo)
    }
    i.exercises.filter { it.exerciseId in MAIN_LIFTS && (it.stalledWeeks ?: 0) >= 3 }.maxByOrNull { it.stalledWeeks!! }?.let {
        return OvDecisionItem(key, "CHANGE_REPS", "STALLED", exerciseId = it.exerciseId, nameKo = it.nameKo, weeks = it.stalledWeeks)
    }
    return OvDecisionItem(key, "KEEP", if (rate >= 0.95) "SUCCESS_HIGH" else "SUCCESS_OK", value = r3(rate))
}

private fun exerciseItem(i: DecisionInput): OvDecisionItem {
    val key = "EXERCISE"
    i.targets.filter { it.exerciseId !in MAIN_LIFTS && it.sets >= 6 && it.rate < 0.7 }.minByOrNull { it.rate }?.let {
        return OvDecisionItem(key, "REPLACE", "SUCCESS_LOW", value = r3(it.rate), exerciseId = it.exerciseId, nameKo = it.nameKo)
    }
    i.exercises.filter { it.exerciseId !in MAIN_LIFTS && (it.stalledWeeks ?: 0) >= 4 }.maxByOrNull { it.stalledWeeks!! }?.let {
        return OvDecisionItem(key, "REPLACE", "STALLED", exerciseId = it.exerciseId, nameKo = it.nameKo, weeks = it.stalledWeeks)
    }
    if (i.exercises.none { it.sessions >= 4 }) return OvDecisionItem(key, "WAIT", "NEED_SESSIONS")
    return OvDecisionItem(key, "KEEP", "NONE_STUCK")
}

private fun daysItem(i: DecisionInput): OvDecisionItem {
    val key = "DAYS"
    val p = i.program
    if (p == null) {
        val avg = i.recentPerWeek ?: return OvDecisionItem(key, "WAIT", "NEED_WEEKS")
        return OvDecisionItem(key, "KEEP", "NO_PROGRAM", days = roundInt(avg))
    }
    if (!p.attendanceEnough) {
        return OvDecisionItem(key, "KEEP", "ATTENDANCE", days = p.daysPerWeek, count = p.completed, target = max(p.planned, p.completed).toDouble())
    }
    val rate = p.attendanceRate!!
    if (rate < REVIEW_LOW_ATTENDANCE && p.daysPerWeek > 1) {
        val days = max(1, min(p.daysPerWeek - 1, roundInt(p.actualPerWeek)))
        return OvDecisionItem(key, "REDUCE", "ATTENDANCE_LOW", days = days, value = rate)
    }
    return OvDecisionItem(key, "KEEP", "ATTENDANCE_OK", days = p.daysPerWeek, value = rate)
}

private fun volumeItem(i: DecisionInput, hold: Boolean): OvDecisionItem {
    val key = "VOLUME"
    if (i.musclesBasis == "NONE") return OvDecisionItem(key, "WAIT", "NEED_WEEKS")
    val typical = JUDGED_MUSCLES.associateWith { i.typical[it] ?: 0.0 }
    val low = JUDGED_MUSCLES.filter { typical.getValue(it) < targetOf(it) * 0.7 - 1e-9 }
        .sortedByDescending { targetOf(it) - typical.getValue(it) }.take(2)
    if (low.isNotEmpty()) {
        if (hold) return OvDecisionItem(key, "KEEP", "HOLD_FOR_RECOVERY", muscles = low)
        val first = low.first()
        val deficit = targetOf(first) - typical.getValue(first)
        return OvDecisionItem(
            key, "ADD", "BELOW_TARGET", muscles = low, sets = min(4, ceil(deficit - 1e-9).toInt()),
            value = r2(typical.getValue(first)), target = targetOf(first),
        )
    }
    val high = JUDGED_MUSCLES.filter { typical.getValue(it) > 20.0 + 1e-9 }.sortedByDescending { typical.getValue(it) }.take(2)
    if (high.isNotEmpty()) return OvDecisionItem(key, "REDUCE", "ABOVE_RANGE", muscles = high, value = r2(typical.getValue(high.first())))
    return OvDecisionItem(key, "KEEP", "IN_RANGE")
}

private fun deloadItem(i: DecisionInput): OvDecisionItem {
    val key = "DELOAD"
    return when {
        i.finishedWeeks < 2 -> OvDecisionItem(key, "WAIT", "NEED_WEEKS")
        // 이번 주나 다음 주가 이미 회복주면 따로 쉬라고 하지 않는다
        i.lightNow && i.nextLightWeekNo != null -> OvDecisionItem(key, "KEEP", "PLANNED_WEEK", week = i.nextLightWeekNo)
        i.fatigueDeload -> OvDecisionItem(key, "DELOAD", "FATIGUE_SIGNALS")
        i.weeksSinceLight >= 6 && !i.lightSoon -> OvDecisionItem(key, "DELOAD", "WEEKS_WITHOUT_LIGHT", count = i.weeksSinceLight)
        i.nextLightWeekNo != null -> OvDecisionItem(key, "KEEP", "PLANNED_WEEK", week = i.nextLightWeekNo)
        else -> OvDecisionItem(key, "KEEP", "NOT_NEEDED", count = i.weeksSinceLight)
    }
}

internal fun decide(i: DecisionInput): OvDecision {
    val deload = deloadItem(i)
    val intensity = intensityItem(i)
    val exercise = exerciseItem(i)
    val days = daysItem(i)
    val volume = volumeItem(i, hold = deload.reason == "FATIGUE_SIGNALS" || intensity.action == "LOWER" || days.action == "REDUCE")
    fun quiet(it: OvDecisionItem) = it.action == "KEEP" || it.action == "WAIT"
    val items = listOf(deload, intensity, exercise, volume, days).sortedBy { if (quiet(it)) 1 else 0 }
    val changes = items.count { !quiet(it) }
    val p = i.program
    val toJudge = p?.let { max(0, it.daysPerWeek * 4 - it.completed) }?.takeIf { it > 0 }
    val headline = when {
        p == null && !i.hasRecords -> "NO_RECORD"
        p == null -> "NO_PROGRAM"
        p.endsSoon -> if (changes > 0) "FINISHING" else "FINISHING_KEEP"
        toJudge != null -> "JUST_STARTED"
        changes > 0 -> "ADJUST"
        else -> "KEEP_GOING"
    }
    val targetSets = i.targets.sumOf { it.sets }
    val stats = OvStats(
        setSuccessRate = if (targetSets >= 10) r3(i.targets.sumOf { it.successes }.toDouble() / targetSets) else null,
        attendanceRate = p?.takeIf { it.attendanceEnough }?.attendanceRate,
        improving = i.exercises.count { it.status == "UP" },
        tracked = i.exercises.count { it.sessions >= 2 },
    )
    return OvDecision(headline, toJudge, changes, stats, items)
}
