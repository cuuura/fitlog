package com.fitlog.program.instance

import com.fitlog.engine.EngineSettings
import com.fitlog.engine.MachineOption
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedMachine
import com.fitlog.engine.PlannedSet
import com.fitlog.engine.WeightStepProfile
import com.fitlog.location.Machine
import com.fitlog.location.MachineContext
import com.fitlog.core.GymMachines
import com.fitlog.engine.StepSource
import com.fitlog.location.decodeSteps
import com.fitlog.location.round2
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/**
 * contracts/v1.2/gym-machine-stage2.md 1-2절: 계획 종목에 machine(고른 기구)·machineOptions(그 장소에서 이 종목에 연결된 기구 전부)를 붙인다.
 * 기구 4단계(gym-machine-stage4-ratio.md 3-1절): BARBELL 이 아닌 종목은 기구 비율도 붙이고, 엔진 무게(baseWeightKg)에 비율을 곱해 그 기구 단계로 내린다.
 * [ctx] 가 null(장소 없음)이거나 연결 기구가 없는 종목은 그대로 둔다.
 */
internal fun annotateMachines(exercises: List<PlannedExercise>, ctx: MachineContext?, settings: EngineSettings? = null): List<PlannedExercise> {
    if (ctx == null) return exercises
    return exercises.map { e ->
        val ex = e.exerciseId ?: return@map e
        val (m, source) = ctx.choose(ex) ?: return@map e
        // 인스턴스 보조운동(acc:)의 무게는 사용자가 직접 정한 값이라 환산하지 않는다
        val useRatio = !e.key.startsWith("acc:")
        fun ratioOf(machine: Machine) = if (useRatio) ctx.book.ratio(ex, UUID.fromString(machine.id)) else null
        val ratio = ratioOf(m)
        val options = ctx.byExercise.getValue(ex).map { MachineOption(it.id, it.name, it.weightSteps, it.emptyWeightKg, it.loadBasis, ratioOf(it)) }
        val base = e.copy(
            machine = PlannedMachine(m.id, m.name, source, ratio),
            machineOptions = options,
            machineNote = if (ratio?.source == "UNKNOWN") "FIRST_USE" else null,
        )
        if (ratio == null) base else base.copy(sets = base.sets.map { applyRatio(it, ratio.value, m, ctx, settings, ex) })
    }
}

private fun applyRatio(s: PlannedSet, r: Double, m: Machine, ctx: MachineContext, settings: EngineSettings?, exerciseId: String): PlannedSet {
    val base = s.targetWeightKg
    if (base == null || base <= 0.0) return s
    if (r == 1.0) return s.copy(baseWeightKg = base)
    val raw = base * r
    val assisted = settings != null && exerciseId in settings.assistedExerciseIds
    val profile: WeightStepProfile? = m.weightSteps ?: settings?.weightSteps?.get(exerciseId)
    val target = when {
        // 보조(ASSISTED) 종목은 올림: 보조를 내리면 오히려 강도가 올라간다
        profile != null -> if (assisted) profile.ceilValidKg(raw) else profile.floorValidKg(raw)
        else -> {
            val step = settings?.minStepKg?.takeIf { it > 0 } ?: 2.5
            if (assisted) round2(kotlin.math.ceil(raw / step - 1e-9) * step)
            else round2(kotlin.math.floor(raw / step + 1e-9) * step)
        }
    }
    val changed = kotlin.math.abs(raw - target) > 0.004
    val fromMachine = m.weightSteps != null && changed
    return s.copy(
        targetWeightKg = target,
        baseWeightKg = base,
        rawWeightKg = if (changed) round2(raw) else null,
        stepSource = if (fromMachine) "LOCATION_MACHINE" else null,
        stepLabel = if (fromMachine) "${ctx.locationName} · ${m.name}" else null,
    )
}

/**
 * 엔진은 '기준 기구 무게'로 진행을 본다(gym-machine-stage4-ratio.md 서문). 고른 기구에 비율(1.00 이 아님)이 있고 그 기구에 단계가 있으면,
 * 엔진 반올림 단계를 고른 기구가 아니라 기준 기구의 단계로 바꾼다(그 기구 단계로 내림은 비율을 곱한 뒤 [annotateMachines] 가 한다).
 * 기준 기구에 단계가 없으면 종목별 단계로, 그것도 없으면 단계 없이(기본 반올림) 둔다.
 */
internal fun Transaction.baseMachineSteps(
    mc: MachineContext?, exerciseIds: Set<String>, userSteps: Map<String, WeightStepProfile>,
    steps: Map<String, WeightStepProfile>, sources: Map<String, StepSource>,
): Pair<Map<String, WeightStepProfile>, Map<String, StepSource>> {
    if (mc == null) return steps to sources
    var outSteps: MutableMap<String, WeightStepProfile>? = null
    var outSrc: MutableMap<String, StepSource>? = null
    for (ex in mc.byExercise.keys) {
        if (ex !in exerciseIds) continue
        val m = mc.choose(ex)?.first ?: continue
        if (m.weightSteps == null) continue
        val r = mc.book.ratio(ex, UUID.fromString(m.id)) ?: continue
        if (r.value == 1.0) continue
        val baseId = mc.book.baseMachineId(ex) ?: continue
        if (baseId.toString() == m.id) continue
        val st = outSteps ?: LinkedHashMap(steps).also { outSteps = it }
        val sr = outSrc ?: LinkedHashMap(sources).also { outSrc = it }
        val row = GymMachines.selectAll().where { GymMachines.id eq baseId }.singleOrNull()
        val bp = row?.let { decodeSteps(it[GymMachines.weightSteps]) }
        val own = userSteps[ex]
        when {
            bp != null -> { st[ex] = bp; sr[ex] = StepSource("LOCATION_MACHINE", null, mc.locationName, baseId.toString(), row[GymMachines.name]) }
            own != null -> { st[ex] = own; sr[ex] = StepSource("EXERCISE") }
            else -> { st.remove(ex); sr.remove(ex) }
        }
    }
    return (outSteps ?: steps) to (outSrc ?: sources)
}
