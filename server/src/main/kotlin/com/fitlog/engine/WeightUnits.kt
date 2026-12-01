package com.fitlog.engine

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.abs

/** 사용자 표시 단위. 저장·전송 값은 항상 kg (contracts/v1.2/weight-unit.md) */
enum class WeightUnit {
    KG, LB;

    companion object {
        fun parse(s: String?): WeightUnit = if (s.equals("LB", ignoreCase = true)) LB else KG
    }
}

/** 무게 단위 변환·유효 반올림 단위·lb 기준 정의 변환 (순수 함수) */
object WeightUnits {
    const val LB_KG = 0.45359237
    private val AUTO_STEPS = listOf(5.0, 2.5, 1.25, 1.0, 0.5)

    fun toLb(kg: Double): Double = kg / LB_KG
    fun toKg(lb: Double): Double = lb * LB_KG

    /** lb 원판 기준 값(kg). 2.488lb(2.5-0.012) 이상은 2.5lb 단위, 미만은 1lb 단위로 가장 가까운(동률 올림) 값. 계산용이라 kg 로 반올림하지 않는다 */
    fun lbFriendly(kg: Double): Double {
        if (kg == 0.0) return 0.0
        val lb = toLb(abs(kg))
        val q = if (lb >= 2.5 - 0.012) BigDecimal("2.5") else BigDecimal.ONE
        val n = BigDecimal(lb).setScale(9, RoundingMode.HALF_UP).divide(q, 0, RoundingMode.HALF_UP)
        val r = toKg(n.multiply(q).toDouble())
        return if (kg < 0) -r else r
    }

    /** 규칙에 쓰인 양수 증량 중 가장 작은 값(없으면 null) */
    private fun minIncrement(p: ProgramDefinition): Double? {
        val xs = ArrayList<Double>()
        for (r in p.progression.values) when (r) {
            is Rule.Linear -> xs += r.incrementKg
            is Rule.Cycle -> xs += r.incrementKg
            is Rule.Stages -> xs += r.incrementKg
            is Rule.Double -> xs += r.incrementKg
            is Rule.AmrapTable -> r.table.forEach { xs += it.incrementKg }
            is Rule.Custom -> {
                r.steps.orEmpty().forEach { xs += it.amount }
                if (r.success.method == SuccessMethod.ADD_KG) xs += r.success.amount
            }
            Rule.NoRule, is Rule.Ladder -> {}
        }
        return xs.filter { it > 0.0 }.minOrNull()
    }

    /** 계약 2절: roundingKg 가 있으면 그 값, 없으면 가장 작은 증량 이하인 {0.5,1,1.25,2.5,5} 중 최대, 증량이 없으면 2.5 (kg 기준) */
    fun effectiveStepKg(p: ProgramDefinition): Double {
        p.roundingKg?.let { return it }
        val m = minIncrement(p) ?: return 2.5
        return AUTO_STEPS.firstOrNull { it <= m + 1e-9 } ?: 0.5
    }

    /** 사용자 최소 원판 단위를 반영한 유효 단위(kg) */
    fun effectiveStepKg(p: ProgramDefinition, minStepKg: Double): Double = maxOf(effectiveStepKg(p), minStepKg)

    /** roundingKg 를 유효 값으로 채우고, lb 종목(lbIds)이 주인인 상태 키의 진행 규칙 수치를 lb 원판 기준으로 바꾼 정의(계산 시점 변환). lbIds 가 비면 KG 결과와 같다 */
    fun effective(p: ProgramDefinition, lbIds: Set<String>, minStepKg: Double = 0.0): ProgramDefinition {
        val step = maxOf(effectiveStepKg(p), minStepKg)
        val base = if (p.roundingKg == step) p else p.copy(roundingKg = step)
        if (lbIds.isEmpty()) return base
        val f = ::lbFriendly
        return base.copy(
            progression = base.progression.mapValues { (k, r) ->
                if (base.lifts[k]?.exercise?.id in lbIds) convertRule(r, f) else r
            },
        )
    }

    private fun convertRule(r: Rule, f: (Double) -> Double): Rule = when (r) {
        is Rule.Linear -> r.copy(incrementKg = f(r.incrementKg))
        is Rule.Cycle -> r.copy(incrementKg = f(r.incrementKg))
        is Rule.Stages -> r.copy(incrementKg = f(r.incrementKg))
        is Rule.Double -> r.copy(incrementKg = f(r.incrementKg))
        is Rule.AmrapTable -> r.copy(table = r.table.map { it.copy(incrementKg = f(it.incrementKg)) })
        is Rule.Custom -> r.copy(
            success = if (r.success.method == SuccessMethod.ADD_KG) r.success.copy(amount = f(r.success.amount)) else r.success,
            failure = r.failure?.let { if (it.method == FailureMethod.SUBTRACT_KG) it.copy(amount = f(it.amount)) else it },
            steps = r.steps?.map { it.copy(amount = f(it.amount)) },
        )
        Rule.NoRule, is Rule.Ladder -> r
    }

    /** lb 공간 반올림: lb 단위 배수 중 가장 가까운 값(동률 내림). 결과는 소수 둘째 자리 kg. roundingKg 는 lb step 을 kg 로 바꾼 값 */
    fun roundWeightLb(kg: Double, roundingKg: Double, barKg: Double?, barbell: Boolean): Double {
        val lb = BigDecimal(toLb(kg)).setScale(6, RoundingMode.HALF_UP)
        val stepLb = BigDecimal(toLb(roundingKg)).setScale(6, RoundingMode.HALF_UP)
        val q = lb.divide(stepLb, 12, RoundingMode.HALF_UP).setScale(0, RoundingMode.HALF_DOWN)
        var result = BigDecimal(toKg(q.multiply(stepLb).toDouble())).setScale(2, RoundingMode.HALF_UP).toDouble()
        if (barbell && barKg != null) {
            val bar = BigDecimal(barKg).setScale(2, RoundingMode.HALF_UP).toDouble()
            if (result < bar) result = bar
        }
        return result
    }
}
