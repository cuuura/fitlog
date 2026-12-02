package com.fitlog.program.instance

import com.fitlog.engine.EngineSettings
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlateLoadout

/**
 * contracts/v1.2/plate-loadout.md 3절: 최종 계획 무게(기구 비율·디로드까지 적용된 뒤)에 맞춰 원판 조합(plateLoadout)과
 * 미등록 경고(stepWarning)를 붙인다. 무게는 바꾸지 않는다(보정은 엔진의 단계 프로필이 이미 했다).
 * 인스턴스 보조운동(acc:)은 사용자가 정한 무게라 대상이 아니다. 여러 번 불러도 같은 결과(덮어쓴다).
 */
internal fun annotatePlates(exercises: List<PlannedExercise>, settings: EngineSettings): List<PlannedExercise> {
    if (settings.plateSpecs.isEmpty() && settings.platesUnknownIds.isEmpty()) return exercises
    return exercises.map { e ->
        val ex = e.exerciseId
        if (ex == null || e.key.startsWith("acc:")) return@map e
        val spec = settings.plateSpecs[ex]
        val unknown = ex in settings.platesUnknownIds
        if (spec == null && !unknown) return@map e
        val calc = spec?.let { PlateLoadout.of(it) }
        val src = settings.weightStepSources[ex]
        e.copy(sets = e.sets.map { s ->
            val w = s.targetWeightKg
            if (w == null || w <= 0.0) s
            else if (calc != null) s.copy(
                plateLoadout = calc.info(w),
                // 기구 비율 적용 세트는 PlanMachines 가 기구 단계 출처만 채우므로, 원판으로 바뀐 세트의 출처를 여기서 채운다
                stepSource = s.stepSource ?: if (s.rawWeightKg != null) src?.kind else null,
                stepLabel = s.stepLabel ?: if (s.rawWeightKg != null) src?.label() else null,
            )
            else s.copy(stepWarning = "PLATES_UNKNOWN")
        })
    }
}
