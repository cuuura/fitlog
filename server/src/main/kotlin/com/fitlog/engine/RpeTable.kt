package com.fitlog.engine

import kotlin.math.floor

/**
 * RPE 표 (contracts/v1.2/phases-rpe.md 3절). 서버 계산 전용이며 앱에는 내리지 않는다.
 * pct10(r): RPE 10 에서 r 회가 가능한 무게 비율(1RM 대비). pct(reps, rpe) = pct10(reps + (10 − rpe)).
 */
object RpeTable {
    private val PCT10 = doubleArrayOf(1.000, 0.955, 0.922, 0.892, 0.863, 0.837, 0.811, 0.786, 0.762, 0.739, 0.707, 0.680)

    /** r 은 1 이상의 정수 */
    private fun pct10Int(r: Int): Double = if (r <= PCT10.size) PCT10[maxOf(r, 1) - 1] else 1.0 / (1.0 + r / 30.0)

    /** r 은 0.5 단위 가능: 정수 칸이 아니면 이웃 두 값의 선형 보간 */
    fun pct10(r: Double): Double {
        val lo = floor(r)
        val frac = r - lo
        val a = pct10Int(lo.toInt())
        if (frac < 1e-9) return a
        return a + (pct10Int(lo.toInt() + 1) - a) * frac
    }

    fun pct(reps: Int, rpe: Double): Double = pct10(reps + (10.0 - rpe))
}
