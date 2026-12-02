package com.fitlog.engine

import kotlinx.serialization.Serializable
import java.util.Collections

/**
 * 원판 장착 무게 계산기(contracts/v1.2/plate-loadout.md 1절). 순수 함수: DB·처방 가드 의존 없음.
 * 모든 계산은 0.25kg 단위 정수(한쪽 합)와 0.01kg 단위 정수(기록 무게)로 해서 부동소수 오차가 없다.
 * 앱(core/plate_loadout.dart)이 같은 계산을 하고 contracts/v1.2/plate-loadout-vectors.json 으로 서로 확인한다.
 */
enum class PlateBasis { TOTAL, PER_SIDE, PER_ARM }

/** 원판 한 종류. [pairs] 가 null 이면 수량 제한 없음(계산은 한쪽 최대 [PlateLoadout.MAX_PER_TYPE] 장) */
data class PlateItem(val kg: Double, val pairs: Int? = null)

/** [emptyKg] 는 TOTAL 일 때만 기록 무게에 더해진다(바벨·기구 빈 무게) */
data class PlateSpec(val plates: List<PlateItem>, val basis: PlateBasis, val emptyKg: Double = 0.0)

/** 응답용: 실제 원판 조합(한쪽, 큰 것부터) */
@Serializable
data class PlateLoadoutInfo(val perSideKg: List<Double>, val basis: String, val emptyKg: Double)

class PlateLoadout private constructor(val spec: PlateSpec) {
    /** (원판 0.25kg 단위 수, 한쪽 최대 장 수, kg) 큰 것부터 */
    private val types: List<Triple<Int, Int, Double>> = spec.plates
        .filter { it.kg.isFinite() && it.kg > 0.0 && Math.round(it.kg * 4) > 0 }
        .groupBy { Math.round(it.kg * 4).toInt() }
        .map { (u, list) -> Triple(u, list.maxOf { (it.pairs ?: MAX_PER_TYPE).coerceIn(0, MAX_PER_TYPE) }, u / 4.0) }
        .filter { it.second > 0 }
        .sortedByDescending { it.first }

    private val emptyH: Long = if (spec.basis == PlateBasis.TOTAL) Math.round(spec.emptyKg * 100) else 0L
    private val reachable: IntArray
    private val counts: Array<IntArray>

    init {
        val max = MAX_SIDE_UNITS
        val n = types.size
        var best = arrayOfNulls<IntArray>(max + 1)
        best[0] = IntArray(n)
        for ((i, t) in types.withIndex()) {
            val u = t.first
            val limit = t.second
            val next = arrayOfNulls<IntArray>(max + 1)
            for (s in 0..max) {
                var cur: IntArray? = null
                for (k in 0..limit) {
                    val prev = s - k * u
                    if (prev < 0) break
                    val p = best[prev] ?: continue
                    val cand = p.copyOf().also { it[i] = k }
                    if (cur == null || better(cand, cur)) cur = cand
                }
                next[s] = cur
            }
            best = next
        }
        val ss = (0..max).filter { best[it] != null }
        reachable = ss.toIntArray()
        counts = Array(ss.size) { best[ss[it]]!! }
    }

    /** 장 수가 적을수록, 같으면 앞(무거운) 원판이 많을수록 좋다 */
    private fun better(a: IntArray, b: IntArray): Boolean {
        val sa = a.sum()
        val sb = b.sum()
        if (sa != sb) return sa < sb
        for (i in a.indices) if (a[i] != b[i]) return a[i] > b[i]
        return false
    }

    /** 한쪽 합 [s](0.25kg 단위)의 기록 무게(0.01kg 단위) */
    private fun hundredths(s: Int): Long = when (spec.basis) {
        PlateBasis.PER_SIDE -> s * 50L
        PlateBasis.TOTAL -> emptyH + s * 50L
        PlateBasis.PER_ARM -> s * 25L
    }

    private val weightsH: LongArray = LongArray(reachable.size) { hundredths(reachable[it]) }

    /** 가능한 기록 무게(kg), 오름차순. 아무것도 안 끼운 값(PER_SIDE 0, TOTAL 빈 무게)을 포함 */
    fun values(): List<Double> = weightsH.map { it / 100.0 }

    /** [x] 이하 중 가장 큰 가능 무게. 없으면 최솟값 */
    fun floor(x: Double): Double {
        val xh = Math.floor(x * 100 + 1e-6).toLong()
        var ans = weightsH[0]
        for (w in weightsH) if (w <= xh) ans = w else break
        return ans / 100.0
    }

    /** [x] 이상 중 가장 작은 가능 무게(보조 종목용). 최댓값을 넘으면 최댓값 */
    fun ceil(x: Double): Double {
        val xh = Math.ceil(x * 100 - 1e-6).toLong()
        return (weightsH.firstOrNull { it >= xh } ?: weightsH.last()) / 100.0
    }

    /** 기록 무게 [w] 를 만드는 한쪽 원판 목록(큰 것부터, 장 수 최소). 구성할 수 없으면 null */
    fun combo(w: Double): List<Double>? {
        val wh = Math.round(w * 100)
        val idx = weightsH.indexOfFirst { it == wh }
        if (idx < 0) return null
        val c = counts[idx]
        return types.flatMapIndexed { i, t -> List(c[i]) { t.third } }
    }

    fun info(w: Double): PlateLoadoutInfo? =
        combo(w)?.let { PlateLoadoutInfo(it, spec.basis.name, if (spec.basis == PlateBasis.TOTAL) spec.emptyKg else 0.0) }

    companion object {
        const val MAX_PER_TYPE = 20
        const val MAX_SIDE_UNITS = 1200 // 한쪽 300kg

        private val cache: MutableMap<PlateSpec, PlateLoadout> = Collections.synchronizedMap(
            object : LinkedHashMap<PlateSpec, PlateLoadout>(16, 0.75f, true) {
                override fun removeEldestEntry(e: MutableMap.MutableEntry<PlateSpec, PlateLoadout>) = size > 64
            },
        )

        fun of(spec: PlateSpec): PlateLoadout = cache.getOrPut(spec) { PlateLoadout(spec) }

        /** 라벨용 숫자: 2.5 → "2.5", 5.0 → "5" */
        fun fmt(kg: Double): String = if (kg == Math.rint(kg)) kg.toLong().toString() else kg.toString()
    }
}
