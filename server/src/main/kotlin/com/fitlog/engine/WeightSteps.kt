package com.fitlog.engine

import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** 종목별 중량 단계(contracts/v1.2/prescription-guard.md 1절). 순수 모델·검증·유효 무게 계산 */
@Serializable
enum class StepMode { STEP, SEGMENTS, LIST }

@Serializable
data class StepSegment(val from: Double, val to: Double, val step: Double)

/** 유효 중량 단계의 출처(gym-equipment.md 4절) */
data class StepSource(
    val kind: String,
    val locationId: String? = null,
    val locationName: String? = null,
    val machineId: String? = null,
    val machineName: String? = null,
    /** LOCATION_PLATES: 라벨에 쓰는 원판 목록(예 "2.5·5·10·20") */
    val detail: String? = null,
) {
    /** 사람이 읽는 출처. EXERCISE 는 null */
    fun label(): String? = when (kind) {
        "LOCATION_MACHINE" -> "$locationName · $machineName"
        "LOCATION_DUMBBELLS" -> "$locationName 덤벨"
        "LOCATION_PLATES" -> "원판 기준 · $detail"
        else -> null
    }
}

@Serializable
data class WeightStepProfile(
    /** 아래 숫자들의 단위 KG|LB. 저장할 때는 항상 채워진다(입력에서 비우면 그 종목 표시 단위) */
    val unit: String? = null,
    val mode: StepMode,
    val step: Double? = null,
    val min: Double? = null,
    val max: Double? = null,
    val segments: List<StepSegment>? = null,
    val values: List<Double>? = null,
    /**
     * 저장·응답에 나가지 않는 계산용 값(gym-registration-fixes.md 2절). 있으면 LIST 는 목록의 최솟값~최댓값 안에서만 쓰고,
     * 그 밖의 무게는 이 단계(kg)로 기본 반올림한다. PARTIAL·UNKNOWN 덤벨 목록에서 장소 계산이 채운다
     */
    @Transient val fallbackStepKg: Double? = null,
) {
    private val factor: Double get() = if (unit.equals("LB", ignoreCase = true)) WeightUnits.LB_KG else 1.0

    /** 프로필 단위 값을 kg 로(소수 둘째 자리) */
    private fun kg(x: Double): Double = BigDecimal(x * factor).setScale(2, RoundingMode.HALF_UP).toDouble()

    /** 이 프로필에서 가능한 가장 가벼운 값(프로필 단위). STEP 은 min 이 없으면 step */
    private fun lowestU(): Double = when (mode) {
        StepMode.STEP -> min ?: step!!
        StepMode.SEGMENTS -> segments!!.minOf { firstIn(it) ?: Double.MAX_VALUE }
        StepMode.LIST -> values!!.min()
    }

    /** 구간 안에서 min·max 를 지키는 가장 작은 값(없으면 null) */
    private fun firstIn(s: StepSegment): Double? {
        val lo = max(s.from, min ?: s.from)
        val k = ceil((lo - s.from) / s.step - EPS).coerceAtLeast(0.0)
        val v = h(s.from + k * s.step)
        return if (v <= s.to + EPS && v <= (max ?: Double.MAX_VALUE) + EPS) v else null
    }

    private val rangeLimited: Boolean get() = fallbackStepKg != null && mode == StepMode.LIST && !values.isNullOrEmpty()

    /** 이 무게에 목록(단계)을 쓰는가. 범위 제한이 없으면 항상 true, 있으면 목록 최솟값~최댓값 안일 때만 true */
    fun usesList(rawKg: Double): Boolean {
        if (!rangeLimited) return true
        val x = rawKg / factor
        val tol = TOL_KG / factor
        return x + tol >= values!!.min() - EPS && x - tol <= values.max() + EPS
    }

    /** 범위 밖 무게의 기본 반올림(가장 가까운 단계, 올림이면 위로) */
    private fun fallbackKg(rawKg: Double, up: Boolean): Double {
        val step = BigDecimal.valueOf(fallbackStepKg!!.takeIf { it > 0.0 } ?: 2.5)
        val n = BigDecimal.valueOf(rawKg).divide(step, 0, if (up) RoundingMode.CEILING else RoundingMode.HALF_UP)
        return n.multiply(step).max(BigDecimal.ZERO).setScale(2, RoundingMode.HALF_UP).toDouble()
    }

    /** raw(kg) 이하 중 가장 큰 유효 무게(kg). raw 가 최솟값보다 작으면 최솟값. 허용 오차 0.01kg, 결과는 소수 둘째 자리 */
    fun floorValidKg(rawKg: Double): Double {
        if (!usesList(rawKg)) return fallbackKg(rawKg, false)
        val x = rawKg / factor + TOL_KG / factor
        val low = lowestU()
        if (x < low) return kg(low)
        val v: Double = when (mode) {
            StepMode.STEP -> {
                val base = min ?: 0.0
                var top = x
                max?.let { top = min(top, it + EPS) }
                h(base + floor((top - base) / step!! + EPS) * step)
            }
            StepMode.SEGMENTS -> {
                var best = low
                for (s in segments!!) {
                    var top = min(x, s.to)
                    max?.let { top = min(top, it + EPS) }
                    val lo = max(s.from, min ?: s.from)
                    if (top < lo - EPS) continue
                    val c = h(s.from + floor((top - s.from) / s.step + EPS) * s.step)
                    if (c >= lo - EPS && c > best) best = c
                }
                best
            }
            StepMode.LIST -> values!!.filter { it <= x + EPS }.maxOrNull() ?: low
        }
        return kg(v)
    }

    /**
     * raw(kg) 이상 중 가장 작은 유효 무게(kg). 최댓값을 넘으면 최댓값, raw 가 최솟값보다 작으면 최솟값.
     * 보조(ASSISTED) 종목의 올림(보조를 더 주는 쪽이 안전, precision-stage3.md 1-2). 허용 오차 0.01kg, 결과는 소수 둘째 자리
     */
    fun ceilValidKg(rawKg: Double): Double {
        if (!usesList(rawKg)) return fallbackKg(rawKg, true)
        val x = rawKg / factor - TOL_KG / factor
        val low = lowestU()
        if (x <= low) return kg(low)
        val v: Double = when (mode) {
            StepMode.STEP -> {
                val base = min ?: 0.0
                val c = h(base + ceil((x - base) / step!! - EPS) * step)
                if (max != null && c > max + EPS) max else maxOf(c, low)
            }
            StepMode.SEGMENTS -> {
                var found: Double? = null
                for (s in segments!!) {
                    val lo = max(s.from, min ?: s.from)
                    val hi = min(s.to, max ?: Double.MAX_VALUE)
                    if (x > hi + EPS || lo > hi + EPS) continue
                    val start = max(x, lo)
                    val c = h(s.from + ceil((start - s.from) / s.step - EPS).coerceAtLeast(0.0) * s.step)
                    if (c <= hi + EPS) { found = c; break }
                }
                found ?: floorValidKg(1e9) / factor
            }
            StepMode.LIST -> values!!.filter { it >= x - EPS }.minOrNull() ?: values!!.max()
        }
        return kg(v)
    }

    /**
     * [fromKg] 에서 유효 무게 [n] 칸 위(up)·아래(!up)로 옮긴 값(kg). 먼저 현재 값을 유효 값으로 맞춘다(올릴 때 내림, 내릴 때 올림).
     * 끝(최댓값·최솟값)에서는 더 못 가고 그 값에 머문다. stepUp(증량 조건) 계산용
     */
    fun stepKg(fromKg: Double, n: Int, up: Boolean): Double {
        var cur = if (up) floorValidKg(fromKg) else ceilValidKg(fromKg)
        repeat(n.coerceAtLeast(0)) { cur = if (up) nextUpKg(cur) else nextDownKg(cur) }
        return cur
    }

    /** 유효 값 [curKg] 바로 위 유효 값(kg). 최댓값이면 그대로 */
    private fun nextUpKg(curKg: Double): Double {
        val x = curKg / factor
        if (rangeLimited) {
            val lo = values!!.min()
            val hi = values.max()
            val st = (fallbackStepKg!!.takeIf { it > 0.0 } ?: 2.5) / factor
            if (x < lo - EPS) return kg(minOf(x + st, lo))
            if (x >= hi - EPS) return kg(x + st)
        }
        val v: Double? = when (mode) {
            StepMode.STEP -> {
                val base = min ?: 0.0
                val c = h(base + (floor((x - base) / step!! + EPS) + 1) * step)
                c.takeIf { max == null || it <= max + EPS }
            }
            StepMode.SEGMENTS -> {
                var f: Double? = null
                for (s in segments!!) {
                    val lo = max(s.from, min ?: s.from)
                    val hi = min(s.to, max ?: Double.MAX_VALUE)
                    if (lo > hi + EPS) continue
                    val c = if (x < lo - EPS) h(s.from + ceil((lo - s.from) / s.step - EPS).coerceAtLeast(0.0) * s.step)
                    else h(s.from + (floor((x - s.from) / s.step + EPS) + 1) * s.step)
                    if (c <= hi + EPS && c > x + EPS) { f = c; break }
                }
                f
            }
            StepMode.LIST -> values!!.filter { it > x + EPS }.minOrNull()
        }
        return if (v == null) curKg else kg(v)
    }

    /** 유효 값 [curKg] 바로 아래 유효 값(kg). 최솟값이면 그대로 */
    private fun nextDownKg(curKg: Double): Double {
        val x = curKg / factor
        val low = lowestU()
        if (rangeLimited) {
            val hi = values!!.max()
            val st = (fallbackStepKg!!.takeIf { it > 0.0 } ?: 2.5) / factor
            if (x > hi + EPS) return kg(maxOf(x - st, hi))
            if (x <= low + EPS) return if (x - st > 0.0) kg(x - st) else curKg
        }
        val v: Double? = when (mode) {
            StepMode.STEP -> {
                val base = min ?: 0.0
                val c = h(base + (ceil((x - base) / step!! - EPS) - 1) * step)
                c.takeIf { it >= low - EPS }
            }
            StepMode.SEGMENTS -> {
                var f: Double? = null
                for (s in segments!!.reversed()) {
                    val lo = max(s.from, min ?: s.from)
                    val hi = min(s.to, max ?: Double.MAX_VALUE)
                    if (lo > hi + EPS) continue
                    val c = if (x > hi + EPS) h(s.from + floor((hi - s.from) / s.step + EPS) * s.step)
                    else h(s.from + (ceil((x - s.from) / s.step - EPS) - 1) * s.step)
                    if (c >= lo - EPS && c < x - EPS) { f = c; break }
                }
                f
            }
            StepMode.LIST -> values!!.filter { it < x - EPS }.maxOrNull()
        }
        return if (v == null) curKg else kg(v)
    }

    /** 앞에서 n 개의 유효 값(프로필 단위, 오름차순) */
    fun previewValues(n: Int): List<Double> {
        val out = ArrayList<Double>(n)
        when (mode) {
            StepMode.STEP -> {
                val base = min ?: 0.0
                var k = if (min == null) 1 else 0
                while (out.size < n) {
                    val v = h(base + k * step!!)
                    if (max != null && v > max + EPS) break
                    out += v; k++
                }
            }
            StepMode.SEGMENTS -> {
                for (s in segments!!) {
                    val first = firstIn(s) ?: continue
                    var v = first
                    while (out.size < n && v <= s.to + EPS && v <= (max ?: Double.MAX_VALUE) + EPS) {
                        out += v
                        v = h(v + s.step)
                    }
                    if (out.size >= n) break
                }
            }
            StepMode.LIST -> out += values!!.sorted().take(n)
        }
        return out
    }

    /** unit 이 비었으면 채운 사본, 목록은 정렬·중복 제거 */
    fun normalized(defaultUnit: String): WeightStepProfile = copy(
        unit = (unit ?: defaultUnit).uppercase(),
        values = values?.distinct()?.sorted(),
    )

    companion object {
        const val TOL_KG = 0.01
        private const val EPS = 1e-9

        /** 소수 둘째 자리로 정리 */
        private fun h(x: Double): Double = BigDecimal(x).setScale(2, RoundingMode.HALF_UP).toDouble()

        private fun okNum(x: Double) = x.isFinite() && x in 0.0..1000.0 && Math.abs(x * 100 - Math.rint(x * 100)) < 1e-6

        /** 검증. 문제 없으면 null, 있으면 (필드 경로, 메시지). path 는 호출자가 붙이는 접두 경로 */
        fun validate(p: WeightStepProfile, path: String): Pair<String, String>? {
            fun bad(f: String, m: String) = "$path.$f" to m
            if (p.unit != null && !p.unit.equals("KG", true) && !p.unit.equals("LB", true)) return bad("unit", "unit must be KG or LB")
            fun num(f: String, x: Double?): Pair<String, String>? =
                if (x != null && !okNum(x)) bad(f, "$f must be 0..1000 with at most 2 decimals") else null
            num("min", p.min)?.let { return it }
            num("max", p.max)?.let { return it }
            num("step", p.step)?.let { return it }
            if (p.min != null && p.max != null && p.min > p.max) return bad("min", "min must be <= max")
            when (p.mode) {
                StepMode.STEP -> {
                    if (p.step == null || p.step <= 0.0) return bad("step", "step must be > 0 for STEP mode")
                }
                StepMode.SEGMENTS -> {
                    val sg = p.segments
                    if (sg == null || sg.size !in 1..10) return bad("segments", "segments must have 1..10 entries for SEGMENTS mode")
                    for ((i, s) in sg.withIndex()) {
                        num("segments[$i].from", s.from)?.let { return it }
                        num("segments[$i].to", s.to)?.let { return it }
                        num("segments[$i].step", s.step)?.let { return it }
                        if (s.from >= s.to) return bad("segments[$i].to", "from must be < to")
                        if (s.step <= 0.0) return bad("segments[$i].step", "step must be > 0")
                        if (i > 0 && s.from <= sg[i - 1].to) return bad("segments[$i].from", "segments must be ascending and must not overlap")
                    }
                }
                StepMode.LIST -> {
                    val v = p.values
                    if (v == null || v.size !in 1..60) return bad("values", "values must have 1..60 entries for LIST mode")
                    for ((i, x) in v.withIndex()) {
                        num("values[$i]", x)?.let { return it }
                        if (x <= 0.0) return bad("values[$i]", "values must be > 0")
                    }
                }
            }
            return null
        }
    }
}
