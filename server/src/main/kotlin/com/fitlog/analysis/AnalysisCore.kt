package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.ProgramEngine
import com.fitlog.records.wideE1rm
import com.fitlog.stats.mondayOf
import java.time.Instant
import java.time.LocalDate
import java.util.UUID
import kotlin.math.round
import kotlin.math.sqrt

/*
 * v1.5 웹 분석 공용 모델·순수 함수 (contracts/v1.5/analysis.md 0절).
 * DB 를 읽지 않는다: 입력은 [ASetRow] 목록과 "오늘"(사용자 tz 날짜), 지금 시각뿐이라 단위 테스트가 쉽다.
 */

/** 분석용 세트 한 줄(작업 세트: 삭제·워밍업 아님, 끝낸 세트). 세션 정보를 같이 들고 있다 */
internal class ASetRow(
    val sessionId: UUID,
    /** 세션 자기 tz 의 시작 날짜 */
    val date: LocalDate,
    /** 세트 완료 시각(없으면 세션 시작) */
    val at: Instant,
    val exerciseId: UUID,
    val type: String,
    val primary: String,
    val secondary: List<String>,
    val weightKg: Double?,
    val reps: Int?,
    val durationSec: Int?,
    /** rpe, 없고 rir 만 있으면 10 − rir */
    val rpe: Double?,
    val setType: String = "NORMAL",
    val targetReps: Int? = null,
    val targetWeightKg: Double? = null,
    /** 운동 전 컨디션 평균(1~5), 입력 없으면 null */
    val readiness: Double? = null,
    val instanceId: UUID? = null,
    val planSeq: Int? = null,
    /** 보조(ASSISTED) 종목(유효 무게 의미 기준): 무게가 도움 무게라 e1RM 에 쓰지 않고, 성공은 목표 무게 이하 */
    val assisted: Boolean = false,
)

internal const val E1RM_MAX_REPS = 10
internal const val HISTORY_DAYS = 1100L
internal const val SECONDARY_COEF = 0.5

/** 현재 주 포함 [weeks] 개 주의 월요일 목록(오래된 순) */
internal fun weekStarts(today: LocalDate, weeks: Int): List<LocalDate> {
    val cur = mondayOf(today)
    return (weeks - 1 downTo 0).map { cur.minusWeeks(it.toLong()) }
}

internal fun r2(d: Double): Double = Math.round(d * 100.0) / 100.0
internal fun r3(d: Double): Double = Math.round(d * 1000.0) / 1000.0
internal fun r1(d: Double): Double = Math.round(d * 10.0) / 10.0

/** 세트의 e1RM (weight > 0, reps 1~10, 보조 종목 제외). 아니면 null */
internal fun ASetRow.e1rm(formula: E1rmFormula): Double? {
    if (assisted) return null
    val w = weightKg ?: return null
    if (w <= 0.0) return null
    return ProgramEngine.estimateOneRm(formula, w, reps)
}

/** 11~20회까지 넣은 e1RM([wideE1rm]). 보조 종목 제외 */
internal fun ASetRow.wideE1rmOf(formula: E1rmFormula): Double? = if (assisted) null else wideE1rm(formula, weightKg, reps)

internal fun ASetRow.counts(): Boolean = (reps ?: 0) > 0 || (durationSec ?: 0) > 0

/** 종목별 날짜 오름차순 누적 최고 e1RM. [bestAsOf] 로 "그 날짜까지"의 값을 찾는다 */
internal class E1rmHistory(sets: List<ASetRow>, formula: E1rmFormula) {
    // 종목 → (날짜, 그 날짜까지의 누적 최고) 오름차순
    private val byExercise: Map<UUID, List<Pair<LocalDate, Double>>>

    init {
        val perDayBest = HashMap<UUID, java.util.TreeMap<LocalDate, Double>>()
        for (s in sets) {
            val e = s.e1rm(formula) ?: continue
            perDayBest.getOrPut(s.exerciseId) { java.util.TreeMap() }.merge(s.date, e, ::maxOf)
        }
        byExercise = perDayBest.mapValues { (_, m) ->
            var run = Double.NEGATIVE_INFINITY
            m.map { (d, v) -> run = maxOf(run, v); d to run }
        }
    }

    /** [date] 당일 포함, 그 날짜까지의 종목 최고 e1RM. 없으면 null */
    fun bestAsOf(exerciseId: UUID, date: LocalDate): Double? {
        val list = byExercise[exerciseId] ?: return null
        var lo = 0
        var hi = list.size - 1
        var ans: Double? = null
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (list[mid].first <= date) { ans = list[mid].second; lo = mid + 1 } else hi = mid - 1
        }
        return ans
    }
}

/** 종목·주별 최고 e1RM (주 월요일 → 값) */
internal fun weeklyBestE1rm(sets: List<ASetRow>, formula: E1rmFormula): Map<UUID, Map<LocalDate, Double>> {
    val out = HashMap<UUID, HashMap<LocalDate, Double>>()
    for (s in sets) {
        val e = s.e1rm(formula) ?: continue
        out.getOrPut(s.exerciseId) { HashMap() }.merge(mondayOf(s.date), e, ::maxOf)
    }
    return out
}

/** 최소제곱 직선. n ≥ 2 이고 x 가 모두 같지 않을 때만 */
internal class LineFit(val slope: Double, val intercept: Double, val n: Int, val sxx: Double, val sse: Double) {
    /** 기울기의 표준오차. n < 3 이면 null */
    val slopeStdErr: Double? get() = if (n < 3 || sxx <= 0.0) null else sqrt(sse / (n - 2) / sxx)
}

internal fun fitLine(xs: List<Double>, ys: List<Double>): LineFit? {
    val n = xs.size
    if (n < 2 || ys.size != n) return null
    val mx = xs.average()
    val my = ys.average()
    var sxx = 0.0
    var sxy = 0.0
    for (i in 0 until n) {
        sxx += (xs[i] - mx) * (xs[i] - mx)
        sxy += (xs[i] - mx) * (ys[i] - my)
    }
    if (sxx <= 0.0) return null
    val b = sxy / sxx
    val a = my - b * mx
    var sse = 0.0
    for (i in 0 until n) {
        val e = ys[i] - (a + b * xs[i])
        sse += e * e
    }
    return LineFit(b, a, n, sxx, sse)
}

internal fun <T> List<T>.takeLastNotNull(n: Int, sel: (T) -> Double?): List<Double> = mapNotNull(sel).takeLast(n)

internal fun roundInt(d: Double): Int = round(d).toInt()
