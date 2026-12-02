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
    val lift = def.lifts[key]?.startPercent
    return when (needs) {
        Needs.TM -> lift ?: def.tmPercent
        Needs.E1RM -> lift ?: 1.0
        Needs.WORKING -> {
            // 명시값(종목 > 프로그램)도 "그 횟수를 실제로 할 수 있는 한계"는 넘지 못한다.
            // AI 가 workingPercent 1.0 을 적어 1RM 100% × 6~8회가 처방된 사례(2026-12-02) 방지.
            val explicit = lift ?: def.workingPercent
            val auto = workingLimit(def, key, DEFAULT_RIR)?.coerceIn(0.5, 0.9) ?: 0.8
            val limit = workingLimit(def, key, 0)
            // 한계를 넘는 명시값은 잘못 적은 값으로 보고 자동 계산(기본 여유 2회)으로 대신한다
            if (explicit == null || (limit != null && explicit > limit + 0.005)) auto else explicit
        }
    }
}

/**
 * 그 키를 WORKING 하중으로 쓰는 세트(워밍업·드롭 제외, 첫 주 기준) 전부를 목표 횟수 + 여유 횟수로 해낼 수 있는
 * 작업 무게의 1RM 대비 최대 비율. 여유 횟수는 세트의 rir, 없으면 [defaultRir]. 해당 세트가 없으면 null.
 */
fun workingLimit(def: ProgramDefinition, key: String, defaultRir: Int): Double? {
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
        val limit = 1.0 / (1.0 + (top + (spec.rir ?: defaultRir)) / 30.0) / value
        if (best == null || limit < best) best = limit
    }
    return best
}

/** 저장은 막지 않는 주의 사항(AI 가 고쳐 쓰도록 도구 응답에 싣는다). path 는 JSON 포인터 */
data class ProgramWarning(val path: String, val message: String)

private val RIR_WORD = Regex("(?i)\\b(RIR|RPE)\\b")

fun programWarnings(def: ProgramDefinition): List<ProgramWarning> {
    val out = ArrayList<ProgramWarning>()
    fun pct(v: Double) = "${Math.round(v * 100)}%"
    for ((key, needs) in ProgramEngine.requiredInputs(def)) {
        if (needs != Needs.WORKING) continue
        val limit = workingLimit(def, key, 0) ?: continue
        val lift = def.lifts[key]?.startPercent
        val explicit = lift ?: def.workingPercent ?: continue
        if (explicit > limit + 0.005) {
            val path = if (lift != null) "/lifts/$key/startPercent" else "/workingPercent"
            out += ProgramWarning(
                path,
                "$key: 시작 비율 ${pct(explicit)} 는 이 종목 세트의 목표 횟수로는 불가능합니다(1RM 의 약 ${pct(limit)} 가 한계). " +
                    "서버는 이 값을 무시하고 횟수·rir 로 자동 계산합니다. workingPercent 는 '1RM 대비 첫 본세트 무게' 비율입니다(예: 0.75). 비우면 횟수·rir 로 자동 계산합니다. " +
                    "/ start percent exceeds what the target reps allow; it will be capped. Leave it out to auto-calculate from reps and rir.",
            )
        }
    }
    val anyRir = def.days.any { d -> d.exercises.any { e -> e.sets.any { it.rir != null || it.load is Load.Rpe } } }
    if (!anyRir && def.description?.let { RIR_WORD.containsMatchIn(it) } == true) {
        out += ProgramWarning(
            "/description",
            "설명에 RIR/RPE 목표가 있지만 세트에는 rir 값이 없습니다. 세트마다 \"rir\": n (0~5) 을 넣어야 시작 무게 계산과 앱 표시에 반영됩니다. " +
                "/ The description mentions RIR/RPE but no set has an rir value; add \"rir\" to sets.",
        )
    }
    return out
}

/** 1RM 으로 [reps] 회 가능한 최대 추정 무게(Epley 역산). reps ≤ 1 이면 1RM 그대로 */
fun maxKgForReps(oneRmKg: Double, reps: Int): Double =
    if (reps <= 1) oneRmKg else oneRmKg / (1 + reps / 30.0)
