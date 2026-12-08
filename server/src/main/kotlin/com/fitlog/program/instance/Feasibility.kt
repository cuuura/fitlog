package com.fitlog.program.instance

import com.fitlog.core.Times
import com.fitlog.core.memoized
import com.fitlog.engine.EngineSettings
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedSet
import com.fitlog.engine.WeightUnits
import com.fitlog.engine.maxKgForReps
import com.fitlog.records.currentOneRm
import org.jetbrains.exposed.sql.Transaction
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.UUID

/*
 * contracts/v1.2/start-from-1rm.md 2절. 엔진은 1RM 을 모르므로 라우트 층이 계획을 만든 뒤 덧붙인다(공용 함수 하나).
 * 세트가 너무 무겁다 = 워밍업 아님 && 무게 있음 && 그 종목 현재 1RM 을 알고 && 무게 > maxKgForReps(1RM, 횟수) × 1.025.
 */

private const val TOLERANCE = 1.025

/** [exercises] 에 나오는 종목의 현재 1RM(kg)을 한 번씩만 읽는다(워밍업만·무게 없는 종목은 읽지 않는다). 종목 id 문자열 → 1RM */
internal fun Transaction.oneRmsFor(uid: UUID, settings: EngineSettings, exercises: Collection<PlannedExercise>): Map<String, Double> {
    val ids = exercises.filter { e -> e.sets.any { weighted(it) } }.mapNotNull { it.exerciseId }.distinct()
    if (ids.isEmpty()) return emptyMap()
    val now = Times.now()
    val out = HashMap<String, Double>()
    for (id in ids) {
        val uuid = runCatching { UUID.fromString(id) }.getOrNull() ?: continue
        // 같은 요청 안에서 같은 종목은 한 번만 읽는다(진행이 여럿이어도 종목 1RM 은 하나). 메모가 꺼져 있으면 매번 읽는다
        val cur = memoized(Triple("current_one_rm", uuid, settings.e1rmFormula)) { currentOneRm(uid, uuid, settings.e1rmFormula, now)?.oneRmKg }
        cur?.takeIf { it > 0 }?.let { out[id] = it }
    }
    return out
}

private fun weighted(s: PlannedSet): Boolean =
    !s.isWarmup && (s.targetWeightKg ?: 0.0) > 0.0 && s.targetDurationSec == null && s.totalReps == null

/** 사용자 최소 원판 단위(lb 종목은 lb 격자)로 내림. 종목 중량 단계 프로필(profile)이 있으면 그 유효 무게로 내림 */
internal fun floorToPlate(kg: Double, minStepKg: Double, lb: Boolean, profile: com.fitlog.engine.WeightStepProfile? = null): Double {
    if (profile != null && kg > 0.0) return profile.floorValidKg(kg)
    val step = if (minStepKg > 0) minStepKg else 2.5
    if (lb) {
        val stepLb = BigDecimal(WeightUnits.toLb(WeightUnits.lbFriendly(step))).setScale(6, RoundingMode.HALF_UP)
        val rawLb = BigDecimal(WeightUnits.toLb(kg)).setScale(6, RoundingMode.HALF_UP)
        val n = rawLb.divide(stepLb, 0, RoundingMode.FLOOR)
        return BigDecimal(WeightUnits.toKg(n.multiply(stepLb).toDouble())).setScale(2, RoundingMode.HALF_UP).toDouble()
    }
    val s = BigDecimal.valueOf(step)
    return BigDecimal.valueOf(kg).divide(s, 0, RoundingMode.FLOOR).multiply(s).setScale(2, RoundingMode.HALF_UP).toDouble()
}

/** 순수 함수: 1RM 맵(종목 id → kg)으로 세트에 tooHeavy·maxKgForReps 를 덧붙인 사본. 해당 없는 세트는 그대로 */
internal fun annotateFeasibility(exercises: List<PlannedExercise>, oneRms: Map<String, Double>, settings: EngineSettings): List<PlannedExercise> {
    if (oneRms.isEmpty()) return exercises
    return exercises.map { e ->
        val oneRm = e.exerciseId?.let { oneRms[it] } ?: return@map e
        val lb = e.exerciseId in settings.lbExerciseIds
        e.copy(sets = e.sets.map { s ->
            if (!weighted(s)) return@map s
            val max = maxKgForReps(oneRm, s.targetReps, settings.e1rmFormula)
            if (s.targetWeightKg!! > max * TOLERANCE) s.copy(tooHeavy = true, maxKgForReps = floorToPlate(max, settings.minStepKg, lb, e.exerciseId?.let { settings.weightSteps[it] })) else s
        })
    }
}

/** 1RM 을 읽어 한 번에 덧붙인다. 라우트 층(plannedWorkouts·preview)이 쓴다 */
internal fun Transaction.annotateFeasibility(uid: UUID, settings: EngineSettings, exercises: List<PlannedExercise>): List<PlannedExercise> =
    annotateFeasibility(exercises, oneRmsFor(uid, settings, exercises), settings)
