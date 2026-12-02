package com.fitlog.engine

import kotlinx.serialization.Serializable
import kotlin.math.abs

/** contracts/v1.2/precision-stage3.md 3절. HOLD 는 시뮬레이션 없이 기존 plan 그대로 */
@Serializable
enum class SimScenario { HOLD, ALL_SUCCESS, ALL_FAIL, FAIL_EVERY }

/** 그 회차를 마친 뒤 엔진이 한 일. kind = INCREASE | HOLD | DELOAD | STAGE_CHANGE, field = tm|working|e1rm|stage|ladder|phase */
@Serializable
data class SimEvent(
    val kind: String,
    val key: String,
    val field: String? = null,
    val before: Double? = null,
    val after: Double? = null,
)

/** 시뮬레이션 한 회차: 계획 + 첫 회차가 아니면 projected + 그 회차 뒤의 엔진 변화 요약 */
data class SimulatedDay(val day: PlannedDay, val projected: Boolean, val events: List<SimEvent>)

private const val SIM_EPS = 1e-9

/**
 * 순수 시뮬레이션: 가짜 COMPLETED 이벤트를 만들어 기존 apply(fold)로 접으며 count 회차를 계획한다. 규칙 로직은 건드리지 않는다.
 * 시나리오(HOLD 는 plan 과 같음)별 가짜 기록: ALL_SUCCESS 모든 세트 윗값(AMRAP 은 +2) / ALL_FAIL 종목마다 첫 본세트 목표-2 /
 * FAIL_EVERY n 번째·2n 번째… 회차는 실패, 나머지는 성공.
 */
fun ProgramEngine.simulate(
    def: ProgramDefinition, state: ProgramState, scenario: SimScenario, count: Int,
    settings: EngineSettings = EngineSettings(), failEvery: Int? = null,
): List<SimulatedDay> {
    if (scenario == SimScenario.HOLD) {
        return plan(def, state, count, settings).map { SimulatedDay(it, projected = false, events = emptyList()) }
    }
    val out = ArrayList<SimulatedDay>()
    var s = state
    for (i in 0 until count) {
        if (s.finished) break
        val day = plan(def, s, 1, settings).firstOrNull() ?: break
        val fail = when (scenario) {
            SimScenario.ALL_FAIL -> true
            SimScenario.FAIL_EVERY -> (i + 1) % (failEvery ?: 2) == 0
            else -> false
        }
        val performed = day.exercises.map { e ->
            val firstWorking = e.sets.indexOfFirst { !it.isWarmup && it.setType != "DROP" && it.targetRpe == null }
            PerformedExercise(
                liftKey = e.key, accessory = e.accessory,
                sets = e.sets.mapIndexedNotNull { si, ps ->
                    // RPE 하중 세트는 plan 의 가정과 같이 기록 없음으로 둔다
                    if (ps.targetRpe != null) return@mapIndexedNotNull null
                    val failing = fail && si == firstWorking
                    val timed = ps.targetDurationSec != null
                    val top = ps.totalReps?.let { it.max ?: it.min } ?: ps.targetRepsMax ?: ps.targetReps
                    val success = if (ps.isAmrap && !ps.isWarmup) top + 2 else top
                    val reps = when {
                        ps.isWarmup -> ps.targetReps
                        failing -> maxOf(0, ps.targetReps - 2)
                        fail -> ps.targetReps
                        else -> success
                    }
                    val dur = if (timed) {
                        val d = ps.targetDurationMaxSec ?: ps.targetDurationSec!!
                        if (failing) maxOf(0, ps.targetDurationSec!! - 2) else if (fail) ps.targetDurationSec!! else d
                    } else null
                    PerformedSet(
                        ps.plannedSetKey, if (timed) 0 else reps, ps.targetWeightKg, ps.isWarmup,
                        if (ps.setType == "DROP") "DROP" else "NORMAL", durationSec = dur,
                    )
                },
            )
        }
        val next = apply(def, s, ProgramEvent.Completed(day.planSeq, performed), settings)
        out += SimulatedDay(day.copy(confirmed = i == 0), projected = i > 0, events = diffEvents(def, day, s, next, fail))
        s = next
    }
    return out
}

private fun ProgramEngine.diffEvents(def: ProgramDefinition, day: PlannedDay, a: ProgramState, b: ProgramState, failed: Boolean): List<SimEvent> {
    val out = ArrayList<SimEvent>()
    val changedKeys = HashSet<String>()
    fun num(field: String, x: Map<String, Double>, y: Map<String, Double>) {
        for (k in (x.keys + y.keys).sorted()) {
            val v0 = x[k]; val v1 = y[k]
            if (v1 == null || (v0 != null && abs(v0 - v1) < SIM_EPS)) continue
            changedKeys += k
            // tm·working 은 그 회차 결과(성공/실패)가 이름이고, e1rm 은 방향이 이름이다
            val kind = if (field == "e1rm") (if (v0 == null || v1 > v0) "INCREASE" else "DELOAD") else if (failed) "DELOAD" else "INCREASE"
            out += SimEvent(kind, k, field, v0, v1)
        }
    }
    fun int(field: String, x: Map<String, Int>, y: Map<String, Int>) {
        for (k in (x.keys + y.keys).sorted()) {
            val v0 = x[k] ?: 0; val v1 = y[k] ?: 0
            if (v0 == v1) continue
            changedKeys += k
            out += SimEvent("STAGE_CHANGE", k, field, v0.toDouble(), v1.toDouble())
        }
    }
    num("tm", a.tm, b.tm)
    num("working", a.working, b.working)
    num("e1rm", a.e1rm, b.e1rm)
    int("stage", a.stage, b.stage)
    int("ladder", a.ladderIndex, b.ladderIndex)
    if (a.phase != b.phase) out += SimEvent("STAGE_CHANGE", "phase", "phase", a.phase.toDouble(), b.phase.toDouble())
    // 진행 규칙이 있는 본 종목인데 아무 값도 안 바뀐 키는 HOLD
    for (e in day.exercises) {
        if (e.accessory || e.key.startsWith("acc:")) continue
        val rule = def.progression[e.key] ?: continue
        if (rule is Rule.NoRule) continue
        if (e.key in changedKeys || stateKey(def, e.key, null) in changedKeys) continue
        if (out.none { it.kind == "HOLD" && it.key == e.key }) out += SimEvent("HOLD", e.key)
    }
    return out
}
