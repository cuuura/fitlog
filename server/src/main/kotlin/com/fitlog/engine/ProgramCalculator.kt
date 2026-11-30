package com.fitlog.engine

/**
 * 계산 엔진 공개 인터페이스 (engine.md). 구현: [ProgramEngine] (A2).
 * 모든 함수는 결정적이어야 한다(시각·난수 사용 금지).
 */
interface ProgramCalculator {
    /** 이 프로그램이 시작할 때 필요한 입력: 키 → TM 또는 WORKING (tmFrom·of 를 따라 실제 상태 키로 푼 결과) */
    fun requiredInputs(program: ProgramDefinition): Map<String, Needs>

    /**
     * requiredInputs 중 시작 때 비워둘 수 있는 키: DOUBLE 규칙의 working, lifts.<k>.derive 키(initialState 가 from × ratio 로 채움),
     * lifts.<k>.fromFirstSession 키(비우면 null 무게, 첫 완료 회차의 최소 무게로 working 을 정한 뒤 그 규칙대로 판정)
     */
    fun optionalInputs(program: ProgramDefinition): Set<String> = emptySet()

    /** v1.2 2차: RPE 하중이 기준으로 쓰는 e1rm 키 전체(다른 하중도 쓰는 키 포함). requiredInputs 에는 그런 키가 TM·WORKING 으로 나온다 */
    fun requiredE1rm(program: ProgramDefinition): Set<String> = emptySet()

    /** 사용자 입력으로 초기 상태를 만든다. 필요한 키가 빠지면 IllegalArgumentException(메시지에 키) */
    fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>): ProgramState

    /** 사용자 설정(무게 단위)을 반영한 초기 상태. 기본 구현은 설정 없는 버전과 같다 */
    fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, settings: EngineSettings): ProgramState =
        initialState(program, tm, working)

    /** v1.2 2차: RPE 하중용 기준 1RM(e1rm)을 함께 받는다. 기본 구현은 e1rm 을 무시한다 */
    fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>): ProgramState =
        initialState(program, tm, working)

    /** e1rm 과 사용자 설정을 모두 받는 버전. 기본 구현은 e1rm 만 반영 */
    fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>, settings: EngineSettings): ProgramState =
        initialState(program, tm, working, e1rm)

    /** 지금 상태에서 앞으로 count 회차. 첫 회차만 confirmed=true, 나머지는 모두 성공 가정 */
    fun plan(program: ProgramDefinition, state: ProgramState, count: Int, settings: EngineSettings = EngineSettings()): List<PlannedDay>

    fun apply(program: ProgramDefinition, state: ProgramState, event: ProgramEvent, settings: EngineSettings = EngineSettings()): ProgramState

    fun replay(program: ProgramDefinition, initial: ProgramState, events: List<ProgramEvent>, settings: EngineSettings = EngineSettings()): ProgramState =
        events.fold(initial) { s, e -> apply(program, s, e, settings) }

    /** engine.md 9절. 1RM 추정 불가(워밍업 제외는 호출자 몫, reps 0·>10, 무게 없음)면 null */
    fun estimateOneRm(formula: E1rmFormula, weightKg: Double?, reps: Int?): Double?

    /** engine.md 2절 반올림. barbell=true 면 barKg 미만은 barKg */
    fun roundWeight(kg: Double, roundingKg: Double, barKg: Double?, barbell: Boolean): Double

    /** 단위별 반올림. KG 는 기존 roundWeight 그대로. LB 면 lb 공간에서 반올림(roundingKg·barKg 는 lb 기준으로 변환된 kg 값) */
    fun roundWeight(kg: Double, roundingKg: Double, barKg: Double?, barbell: Boolean, unit: WeightUnit): Double =
        if (unit == WeightUnit.LB) WeightUnits.roundWeightLb(kg, roundingKg, barKg, barbell) else roundWeight(kg, roundingKg, barKg, barbell)
}
