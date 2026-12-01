package com.fitlog.engine

/*
 * contracts/v1.2/start-from-1rm.md 1·2절. 1RM → 시작 TM·작업 무게 비율, 횟수별 최대 무게. 순수 함수(DB·HTTP 의존 없음).
 */

/** 역산에서 쓰는 기본 목표 여유 횟수(SetSpec.rir 가 없을 때) */
private const val DEFAULT_RIR = 2

/**
 * 키 하나(TM·WORKING·E1RM)의 시작 비율. [key] 는 상태 키(ProgramEngine.requiredInputs 의 키).
 * 1) lifts.<key>.startPercent  2) TM = tmPercent, E1RM = 1.0  3) WORKING: 명시된 workingPercent
 * 4) WORKING 역산: 그 키를 WORKING 하중으로 쓰는 세트(워밍업·드롭 제외, 첫 주 기준)마다
 *    limit = 1 / (1 + (R + rir) / 30) / value 의 최솟값을 0.5~0.9 로 자른 값. 해당 세트가 없으면 0.8.
 */
fun startPercent(def: ProgramDefinition, key: String, needs: Needs): Double {
    def.lifts[key]?.startPercent?.let { return it }
    return when (needs) {
        Needs.TM -> def.tmPercent
        Needs.E1RM -> 1.0
        Needs.WORKING -> def.workingPercent ?: backCalculatedWorkingPercent(def, key)
    }
}

private fun backCalculatedWorkingPercent(def: ProgramDefinition, key: String): Double {
    var best: Double? = null
    for (day in def.days) for (de in day.exercises) for (spec in de.sets) {
        val load = spec.load as? Load.Working ?: continue
        if (spec.warmup || spec.drop || spec.durationSec != null || spec.totalReps != null) continue
        if (ProgramEngine.stateKey(def, de.lift, load.of) != key) continue
        val weekly = spec.weekly?.getOrNull(0)
        if (weekly?.skip == true) continue
        val amrap = weekly?.amrap ?: spec.amrap
        val reps = weekly?.reps ?: spec.reps
        val top = if (amrap) reps else (weekly?.repsMax ?: spec.repsMax) ?: reps
        val value = weekly?.value ?: load.value
        if (value <= 0.0) continue
        val limit = 1.0 / (1.0 + (top + (spec.rir ?: DEFAULT_RIR)) / 30.0) / value
        if (best == null || limit < best) best = limit
    }
    return best?.coerceIn(0.5, 0.9) ?: 0.8
}

/** 1RM 으로 [reps] 회 가능한 최대 추정 무게(Epley 역산). reps ≤ 1 이면 1RM 그대로 */
fun maxKgForReps(oneRmKg: Double, reps: Int): Double =
    if (reps <= 1) oneRmKg else oneRmKg / (1 + reps / 30.0)
