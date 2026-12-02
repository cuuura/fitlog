package com.fitlog.engine

/*
 * contracts/v1.2/start-from-1rm.md 1·2절. 1RM → 시작 TM·작업 무게 비율, 횟수별 최대 무게. 순수 함수(DB·HTTP 의존 없음).
 */

/** 역산에서 쓰는 기본 목표 여유 횟수(세트·종목·프로그램 어디에도 rir 가 없을 때) */
private const val DEFAULT_RIR = 2

/**
 * contracts/v1.2/prescription-guard.md 4절. 1RM 대비 "r 회 가능한 무게" 비율(e1rm 공식의 역함수).
 * EPLEY 1/(1+r/30), BRZYCKI (37-r)/36(r ≥ 37 이면 EPLEY), LOMBARDI r^-0.1. r ≤ 1 이면 1.0.
 */
fun repsFraction(formula: E1rmFormula, reps: Int): Double {
    if (reps <= 1) return 1.0
    return when (formula) {
        E1rmFormula.EPLEY -> 1.0 / (1.0 + reps / 30.0)
        E1rmFormula.BRZYCKI -> if (reps >= 37) 1.0 / (1.0 + reps / 30.0) else (37 - reps) / 36.0
        E1rmFormula.LOMBARDI -> Math.pow(reps.toDouble(), -0.1)
    }
}

/** 시작 비율의 출처(basis.percentSource) */
enum class PercentSource { LIFT_START_PERCENT, PROGRAM_WORKING_PERCENT, TM_PERCENT, REPS_RIR, CAPPED_TO_REPS_RIR, E1RM }

/** rir 값의 출처(basis.rirSource) */
enum class RirSource { SET, LIFT, PROGRAM, DEFAULT }

/** 역산에서 한계를 정한 세트의 정보 */
class LimitInfo(val limit: Double, val reps: Int, val rir: Int, val rirSource: RirSource)

/** 시작 비율과 그 근거. reps·rir 는 REPS_RIR·CAPPED_TO_REPS_RIR 일 때만(없으면 null) */
class StartPercentInfo(
    val percent: Double, val source: PercentSource,
    val reps: Int? = null, val rir: Int? = null, val rirSource: RirSource? = null,
)

/**
 * 키 하나(TM·WORKING·E1RM)의 시작 비율. [key] 는 상태 키(ProgramEngine.requiredInputs 의 키).
 * 1) lifts.<key>.startPercent  2) TM = tmPercent, E1RM = 1.0  3) WORKING: 명시된 workingPercent
 * 4) WORKING 역산: 그 키를 WORKING 하중으로 쓰는 세트(워밍업·드롭 제외, 첫 주 기준)마다
 *    limit = repsFraction(R + rir) / value 의 최솟값을 0.5~0.9 로 자른 값. 해당 세트가 없으면 0.8.
 *    rir 우선순위: 세트 > 종목(lifts.rir) > 프로그램 defaultRir > 2. 공식은 사용자 e1rm 공식([formula])의 역함수.
 */
fun startPercent(def: ProgramDefinition, key: String, needs: Needs, formula: E1rmFormula = E1rmFormula.EPLEY): Double =
    startPercentInfo(def, key, needs, formula).percent

fun startPercentInfo(def: ProgramDefinition, key: String, needs: Needs, formula: E1rmFormula = E1rmFormula.EPLEY): StartPercentInfo {
    val lift = def.lifts[key]?.startPercent
    return when (needs) {
        Needs.TM -> if (lift != null) StartPercentInfo(lift, PercentSource.LIFT_START_PERCENT) else StartPercentInfo(def.tmPercent, PercentSource.TM_PERCENT)
        Needs.E1RM -> if (lift != null) StartPercentInfo(lift, PercentSource.LIFT_START_PERCENT) else StartPercentInfo(1.0, PercentSource.E1RM)
        Needs.WORKING -> {
            // 명시값(종목 > 프로그램)도 "그 횟수를 실제로 할 수 있는 한계"는 넘지 못한다.
            // AI 가 workingPercent 1.0 을 적어 1RM 100% × 6~8회가 처방된 사례(2026-12-02) 방지.
            val explicit = lift ?: def.workingPercent
            val autoInfo = workingLimitInfo(def, key, DEFAULT_RIR, formula)
            val auto = autoInfo?.limit?.coerceIn(0.5, 0.9) ?: 0.8
            val limit = workingLimit(def, key, 0, formula)
            val explicitSource = if (lift != null) PercentSource.LIFT_START_PERCENT else PercentSource.PROGRAM_WORKING_PERCENT
            // 한계를 넘는 명시값은 잘못 적은 값으로 보고 자동 계산(기본 여유 2회)으로 대신한다
            if (explicit != null && !(limit != null && explicit > limit + 0.005)) StartPercentInfo(explicit, explicitSource)
            else StartPercentInfo(
                auto, if (explicit != null) PercentSource.CAPPED_TO_REPS_RIR else PercentSource.REPS_RIR,
                autoInfo?.reps, autoInfo?.rir, autoInfo?.rirSource,
            )
        }
    }
}

/**
 * 그 키를 WORKING 하중으로 쓰는 세트(워밍업·드롭 제외, 첫 주 기준) 전부를 목표 횟수 + 여유 횟수로 해낼 수 있는
 * 작업 무게의 1RM 대비 최대 비율. 여유 횟수는 세트의 rir > 종목 rir > 프로그램 defaultRir > [defaultRir]. 해당 세트가 없으면 null.
 */
fun workingLimit(def: ProgramDefinition, key: String, defaultRir: Int, formula: E1rmFormula = E1rmFormula.EPLEY): Double? =
    workingLimitInfo(def, key, defaultRir, formula)?.limit

fun workingLimitInfo(def: ProgramDefinition, key: String, defaultRir: Int, formula: E1rmFormula = E1rmFormula.EPLEY): LimitInfo? {
    var best: LimitInfo? = null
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
        val liftRir = def.lifts[de.lift]?.rir
        val (rir, rirSource) = when {
            spec.rir != null -> spec.rir to RirSource.SET
            liftRir != null -> liftRir to RirSource.LIFT
            def.defaultRir != null -> def.defaultRir to RirSource.PROGRAM
            else -> defaultRir to RirSource.DEFAULT
        }
        val limit = repsFraction(formula, top + rir) / value
        if (best == null || limit < best.limit) best = LimitInfo(limit, top, rir, rirSource)
    }
    return best
}

/** 저장은 막지 않는 주의 사항(AI 가 고쳐 쓰도록 도구 응답에 싣는다). path 는 JSON 포인터 */
data class ProgramWarning(val path: String, val message: String)

private val RIR_WORD = Regex("(?i)\\b(RIR|RPE)\\b")

fun programWarnings(def: ProgramDefinition, formula: E1rmFormula = E1rmFormula.EPLEY): List<ProgramWarning> {
    val out = ArrayList<ProgramWarning>()
    fun pct(v: Double) = "${Math.round(v * 100)}%"
    for ((key, needs) in ProgramEngine.requiredInputs(def)) {
        if (needs != Needs.WORKING) continue
        val limit = workingLimit(def, key, 0, formula) ?: continue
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

/** 1RM 으로 [reps] 회 가능한 최대 추정 무게(사용자 e1rm 공식의 역산, 기본 Epley). reps ≤ 1 이면 1RM 그대로 */
fun maxKgForReps(oneRmKg: Double, reps: Int, formula: E1rmFormula = E1rmFormula.EPLEY): Double =
    if (reps <= 1) oneRmKg else oneRmKg * repsFraction(formula, reps)
