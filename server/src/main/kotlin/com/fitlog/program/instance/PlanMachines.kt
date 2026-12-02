package com.fitlog.program.instance

import com.fitlog.engine.MachineOption
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedMachine
import com.fitlog.location.MachineContext

/**
 * contracts/v1.2/gym-machine-stage2.md 1-2절: 계획 종목에 machine(고른 기구)·machineOptions(그 장소에서 이 종목에 연결된 기구 전부)를 붙인다.
 * [ctx] 가 null(장소 없음)이거나 연결 기구가 없는 종목은 그대로 둔다.
 */
internal fun annotateMachines(exercises: List<PlannedExercise>, ctx: MachineContext?): List<PlannedExercise> {
    if (ctx == null) return exercises
    return exercises.map { e ->
        val ex = e.exerciseId ?: return@map e
        val (m, source) = ctx.choose(ex) ?: return@map e
        e.copy(
            machine = PlannedMachine(m.id, m.name, source),
            machineOptions = ctx.byExercise.getValue(ex).map { MachineOption(it.id, it.name, it.weightSteps, it.emptyWeightKg, it.loadBasis) },
        )
    }
}
