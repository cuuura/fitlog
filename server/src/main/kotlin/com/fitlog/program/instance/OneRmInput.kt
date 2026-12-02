package com.fitlog.program.instance

import com.fitlog.engine.EngineSettings
import com.fitlog.engine.Needs
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.startPercent
import com.fitlog.records.roundSuggestion

/*
 * contracts/v1.2/start-from-1rm.md 3절. `oneRm`(리프트 키 → 1RM kg)을 키의 needs 에 맞춰 tm·working·e1rm 값으로 바꾼다.
 * TM·WORKING 은 round(1RM × startPercent)(사용자 최소 원판, lb 종목은 lb 격자), E1RM 은 그대로.
 * 같은 키가 explicit tm·working·e1rm 에 있으면 명시한 값이 우선한다.
 */

internal class OneRmConverted(
    val tm: Map<String, Double>, val working: Map<String, Double>, val e1rm: Map<String, Double>,
    /** 키 → 오류 메시지(알 수 없는 키·범위 밖 값) */
    val errors: Map<String, String>,
)

/**
 * [keys] 가 null 이면 프로그램이 요구하는 키(requiredInputs + requiredE1rm), 아니면 그 집합만 받는다
 * (진행 중 인스턴스 adjust 는 상태의 키도 포함해서 넘긴다).
 */
internal fun convertOneRm(
    def: ProgramDefinition, settings: EngineSettings, oneRm: Map<String, Double>,
    tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>,
    keys: Set<String>? = null,
): OneRmConverted {
    val needs = ProgramEngine.requiredInputs(def)
    val e1rmKeys = ProgramEngine.requiredE1rm(def)
    val valid = keys ?: (needs.keys + e1rmKeys)
    val outTm = LinkedHashMap(tm)
    val outWorking = LinkedHashMap(working)
    val outE1rm = LinkedHashMap(e1rm)
    val errors = LinkedHashMap<String, String>()
    for ((key, kg) in oneRm) {
        if (key !in valid) {
            errors[key] = "unknown lift key '$key'; valid keys: ${valid.joinToString(", ").ifEmpty { "none" }}"
            continue
        }
        if (!kg.isFinite() || kg <= 0 || kg > 9999.99) {
            errors[key] = "1RM must be a number between 0 and 9999.99"
            continue
        }
        if (def.lifts[key]?.exercise?.id?.let { it in settings.assistedExerciseIds } == true) {
            errors[key] = "보조 종목은 1RM 대신 working(보조 무게)을 주세요 / assisted exercises take working (assistance weight) instead of a 1RM"
            continue
        }
        val lb = def.lifts[key]?.exercise?.id?.let { it in settings.lbExerciseIds } ?: false
        fun converted(n: Needs) = roundSuggestion(kg * startPercent(def, key, n, settings.e1rmFormula), def, lb, settings.minStepKg,
            if (n == Needs.WORKING) def.lifts[key]?.exercise?.id?.let { settings.weightSteps[it] } else null)
        when (needs[key]) {
            Needs.TM -> outTm.putIfAbsent(key, converted(Needs.TM))
            Needs.WORKING -> outWorking.putIfAbsent(key, converted(Needs.WORKING))
            Needs.E1RM, null -> {}
        }
        if (key in e1rmKeys || needs[key] == null) outE1rm.putIfAbsent(key, kg)
    }
    return OneRmConverted(outTm, outWorking, outE1rm, errors)
}
