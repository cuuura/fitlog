package com.fitlog.engine

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/*
 * contracts/v0.2/program.schema.json 의 Kotlin 표현 (트랙 리드 소유, 엔진·검증기·API 공용).
 * 엔진 패키지는 DB·HTTP·시계에 의존하지 않는다. 이 파일도 kotlinx.serialization 외 의존 없음.
 * Load·Rule 은 "type" 판별자로 직렬화된다(kotlinx 기본 classDiscriminator = "type").
 */

@Serializable
data class ProgramDefinition(
    val schemaVersion: Int,
    val name: String,
    val description: String? = null,
    /** 목록 필터용 타입(BODYBUILDING 등). 계산에는 쓰지 않음 */
    val category: String? = null,
    /** 표시용 수준(BEGINNER·INTERMEDIATE·ADVANCED). 계산에는 쓰지 않음 */
    val level: String? = null,
    /** 같은 기준 무게 체계의 변형 묶음 키. 있으면 variantLabel 필수 */
    val family: String? = null,
    val variantLabel: String? = null,
    /** 흔히 부르는 이름(검색용) */
    val aka: List<String>? = null,
    /** 쉬운 말 규칙 세 줄(표시용) */
    val rules: ProgramRules? = null,
    val tmPercent: Double = 0.9,
    /** 명시 안 하면(null) 목표 횟수·RIR 로 역산한다(StartWeights.startPercent). 옛 기본값은 0.8 */
    val workingPercent: Double? = null,
    /** 선택(0~5): 세트·종목에 rir 가 없을 때 쓰는 프로그램 기본 목표 여유 횟수. 없으면 2(prescription-guard.md 4절) */
    val defaultRir: Int? = null,
    /** 없으면(null) 엔진이 진행 규칙에서 유효 반올림 단위를 정한다(WeightUnits.effectiveStepKg) */
    val roundingKg: Double? = null,
    val barKg: Double = 20.0,
    val cycleWeeks: Int? = null,
    val lifts: Map<String, Lift>,
    val progression: Map<String, Rule> = emptyMap(),
    val days: List<Day>,
    /** v1.2 2차: 단계(PRG-17). 있으면 cycleWeeks·durationWeeks 와 같이 못 쓴다(phases-rpe.md 1절) */
    val phases: List<Phase>? = null,
    /** v1.2 2차: 전체 주 수(phases 없는 정의). 지나면 onEnd 처리 */
    val durationWeeks: Int? = null,
    /** v1.2 2차: 끝 동작. 기본 = phases 면 REPEAT, durationWeeks 만 있으면 FINISH */
    val onEnd: OnEnd? = null,
)

/** 단계 하나: days 는 최상위 days[].key. weeks 는 이 단계의 주 수 */
@Serializable
data class Phase(val key: String, val name: String, val weeks: Int, val days: List<String>)

@Serializable
enum class OnEndType { REPEAT, FINISH, NEXT_PROGRAM }

@Serializable
data class OnEnd(
    val type: OnEndType,
    /** NEXT_PROGRAM 만: 이어서 시작할 프로그램(내 프로그램 또는 템플릿) id */
    val programId: String? = null,
    /** NEXT_PROGRAM 만: 같은 종목의 TM·working·e1rm 이어받기(기본 true) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val carryTm: Boolean = true,
)

@Serializable
data class ProgramRules(val progress: String, val failure: String, val deload: String)

/** 저장된 정의에서는 항상 id 가 채워져 있다(검증기가 name 을 id 로 푼다) */
@Serializable
data class ExerciseRef(val id: String? = null, val name: String? = null)

@Serializable
data class Lift(
    /** 슬롯을 아직 안 골랐으면 비어 있다(v1.2 3차). 사다리 lift 는 현재 단계 종목을 상태(ladderIndex)로 정한다 */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val exercise: ExerciseRef = ExerciseRef(),
    val tmFrom: String? = null,
    /** 시작 값을 비우면 from 종목 시작 값 × ratio 로 채운다(v1.1 계약 4절) */
    val derive: Derive? = null,
    /** WORKING 키만. 시작 때 비워도 되고, 첫 완료 회차의 최소 무게로 working 을 정한다 */
    val fromFirstSession: Boolean = false,
    /** v1.2 3차: 선택형 보조 슬롯(slots-timed.md 1절). 고른 종목은 exercise 에 들어간다 */
    val slot: SlotSpec? = null,
    /** v1.2 3차: 맨몸 사다리(쉬운 것부터, 2~8개 종목 id). 현재 단계는 상태 ladderIndex */
    val ladder: List<String>? = null,
    /** 선택(0.3~1.0): 1RM → 이 키의 시작 TM·작업 무게 비율. StartWeights.startPercent 가 가장 먼저 본다 */
    val startPercent: Double? = null,
    /** 선택(0~5): 이 종목 세트의 기본 목표 여유 횟수. 세트 rir 가 없을 때 쓴다(prescription-guard.md 4절) */
    val rir: Int? = null,
)

/** 슬롯 조건: 후보 종목의 주동근(하나 이상)과 종목 type 필터(선택) */
@Serializable
data class SlotSpec(val label: String, val muscles: List<String>, val type: List<String>? = null)

/** 세트 대신 그날 총 반복 목표. 합계 >= min 이면 성공(DOUBLE 은 max 가 상한) */
@Serializable
data class TotalReps(val min: Int, val max: Int? = null)

/** 계획 종목의 사다리 위치: index 는 0부터 */
@Serializable
data class LadderInfo(val index: Int, val count: Int)

@Serializable
data class Derive(val from: String, val ratio: Double)

@Serializable
sealed interface Load {
    @Serializable @SerialName("PERCENT_TM")
    data class PercentTm(val value: Double, val of: String? = null) : Load

    @Serializable @SerialName("WORKING")
    data class Working(val value: Double = 1.0, val of: String? = null) : Load

    @Serializable @SerialName("FIXED")
    data class Fixed(val kg: Double) : Load

    @Serializable @SerialName("BODYWEIGHT")
    data object Bodyweight : Load

    @Serializable @SerialName("NONE")
    data object NoLoad : Load

    /** v1.2 2차: RPE 목표 하중. rpe(6~10, 0.5 단위) 또는 rir(0~4) 중 하나. 기준은 상태 e1rm[of ?: 종목] */
    @Serializable @SerialName("RPE")
    data class Rpe(val rpe: kotlin.Double? = null, val rir: Int? = null, val of: String? = null) : Load {
        /** 목표 RPE (rir 이면 10 − rir) */
        fun targetRpe(): kotlin.Double = rpe ?: (10.0 - (rir ?: 0))
    }
}

@Serializable
data class WeeklyOverride(
    val reps: Int? = null,
    val amrap: Boolean? = null,
    val value: Double? = null,
    val repsMax: Int? = null,
    val count: Int? = null,
    val addKg: Double? = null,
    val skip: Boolean? = null,
)

@Serializable
data class SetSpec(
    val count: Int = 1,
    /** 시간 세트(durationSec)·총 반복(totalReps)이면 0 으로 둬도 된다 */
    val reps: Int = 0,
    val amrap: Boolean = false,
    val warmup: Boolean = false,
    val load: Load,
    val weekly: List<WeeklyOverride>? = null,
    val repsMax: Int? = null,
    val restSec: Int? = null,
    /** v1.2: 드롭 세트. 모든 규칙의 판정에서 워밍업처럼 제외 */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val drop: Boolean = false,
    /** v1.2 3차: 시간 세트 목표 초(1~3600). 있으면 reps 대신 초로 판정 */
    val durationSec: Int? = null,
    /** 시간 DOUBLE 의 범위 위 끝(초) */
    val durationMaxSec: Int? = null,
    /** v1.2 3차: 있으면 count 무시, 그날 총 반복 목표 */
    val totalReps: TotalReps? = null,
    /** 선택(0~5): 목표 여유 횟수. 시작 무게 역산·PlannedSet.targetRir 에 쓴다 */
    val rir: Int? = null,
)

@Serializable
data class DayExercise(
    val lift: String,
    val accessory: Boolean = false,
    val amrapSet: Int? = null,
    val sets: List<SetSpec>,
    val countsForProgression: Boolean = true,
    val restSec: Int? = null,
    /** v1.2: 같은 날 같은 값끼리 슈퍼세트(계산에는 영향 없음) */
    val superset: String? = null,
)

@Serializable
data class Day(val key: String, val name: String, val weekday: String? = null, val exercises: List<DayExercise>)

@Serializable
data class TableRow(val minReps: Int, val maxReps: Int? = null, val incrementKg: Double)

@Serializable
data class Stage(val sets: Int, val reps: Int, val lastAmrap: Boolean = false)

@Serializable
sealed interface Rule {
    @Serializable @SerialName("LINEAR")
    data class Linear(
        val incrementKg: kotlin.Double, val failuresBeforeDeload: Int = 3, val deloadPercent: kotlin.Double = 0.1,
        /** 시간 세트만 있는 lift 는 증량 대신 목표 초를 이만큼 늘린다 */
        @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER) val incrementSec: Int = 5,
        /** 선택(1~3): 종목에 중량 단계 프로필이 있으면 증량을 incrementKg 대신 지금 무게에서 유효 값 stepUp 칸 위(보조면 아래)로 */
        val stepUp: Int? = null,
    ) : Rule

    @Serializable @SerialName("AMRAP_TABLE")
    data class AmrapTable(
        val table: List<TableRow>,
        val applyAt: ApplyAt = ApplyAt.WEEK_END,
        val failuresBeforeDeload: Int = 2,
        val deloadPercent: kotlin.Double = 0.1,
    ) : Rule

    @Serializable @SerialName("CYCLE")
    data class Cycle(val incrementKg: kotlin.Double, val deloadPercent: kotlin.Double = 0.1) : Rule

    @Serializable @SerialName("STAGES")
    data class Stages(val incrementKg: kotlin.Double, val stages: List<Stage>, val deloadPercent: kotlin.Double = 0.15) : Rule

    @Serializable @SerialName("DOUBLE")
    data class Double(
        val incrementKg: kotlin.Double, val failuresBeforeDeload: Int = 3, val deloadPercent: kotlin.Double = 0.1,
        @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER) val incrementSec: Int = 5,
        /** 선택(1~3): Linear.stepUp 과 같다 */
        val stepUp: Int? = null,
    ) : Rule

    /** v1.2 사용자 정의 증량 규칙(contracts/v1.2/edit.md 1절) */
    @Serializable @SerialName("CUSTOM")
    data class Custom(
        val target: CustomTarget = CustomTarget.WORKING,
        val applyAt: CustomApplyAt = CustomApplyAt.SESSION,
        val success: CustomSuccess = CustomSuccess(),
        val failure: CustomFailure? = null,
        val steps: List<CustomStep>? = null,
        @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER) val incrementSec: Int = 5,
    ) : Rule

    /**
     * v1.2 3차 맨몸 사다리(slots-timed.md 3절). 모든 작업 세트가 upperReps(시간 세트면 upperSec) 이상인 회차가
     * afterConsecutive 번 이어지면 다음 단계로, 목표는 resetReps(resetSec)로. 단계 안에서는 회차마다 목표 +1회(+incrementSec 초)
     */
    @Serializable @SerialName("LADDER")
    data class Ladder(
        val upperReps: Int? = null,
        val upperSec: Int? = null,
        val resetReps: Int? = null,
        val resetSec: Int? = null,
        @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER) val afterConsecutive: Int = 2,
        @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER) val incrementSec: Int = 5,
    ) : Rule

    @Serializable @SerialName("NONE")
    data object NoRule : Rule
}

@Serializable
enum class CustomTarget { WORKING, TM }

@Serializable
enum class CustomApplyAt { SESSION, WEEK_END, CYCLE_END }

@Serializable
enum class SuccessWhen { ALL_SETS, RANGE_TOP, AMRAP_REPS }

@Serializable
enum class SuccessMethod { ADD_KG, ADD_PERCENT, E1RM }

@Serializable
enum class FailureWhen { ANY_SET, AMRAP_BELOW }

@Serializable
enum class FailureMethod { MULTIPLY, SUBTRACT_KG, NONE }

@Serializable
data class CustomSuccess(
    @SerialName("when") val whenCond: SuccessWhen = SuccessWhen.ALL_SETS,
    val afterConsecutive: Int = 1,
    val method: SuccessMethod = SuccessMethod.ADD_KG,
    val amount: kotlin.Double = 0.0,
    /** 선택: true 면 기록된 RIR 이 있는 세트는 RIR >= 목표 rir 이어야 성공(RIR 을 안 적은 세트는 횟수로만 판정). precision-stage3.md 4절 */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val requireRir: Boolean = false,
    /** 선택(1~3): ADD_KG 일 때 증량을 amount 대신 종목 중량 단계 프로필의 유효 값 stepUp 칸 위(보조면 아래)로. 프로필이 없으면 amount */
    val stepUp: Int? = null,
)

@Serializable
data class CustomFailure(
    @SerialName("when") val whenCond: FailureWhen = FailureWhen.ANY_SET,
    val afterConsecutive: Int = 3,
    val method: FailureMethod = FailureMethod.MULTIPLY,
    val amount: kotlin.Double = 1.0,
)

/** AMRAP_REPS 표 한 줄(TableRow 와 같은 모양, incrementKg 대신 amount) */
@Serializable
data class CustomStep(val minReps: Int, val maxReps: Int? = null, val amount: kotlin.Double)

@Serializable
enum class ApplyAt { WEEK_END, SESSION }

// ---------------------------------------------------------------- 상태·이벤트·계획

/** engine.md 1절. 인스턴스마다 하나. JSON 으로 저장된다 */
@Serializable
data class ProgramState(
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val stage: Map<String, Int> = emptyMap(),
    val failStreak: Map<String, Int> = emptyMap(),
    val pendingTmDelta: Map<String, Double> = emptyMap(),
    val week: Int = 1,
    val cycle: Int = 1,
    val nextDayIndex: Int = 0,
    /** 지금까지 반영한 회차 수. COMPLETED·SKIPPED 마다 +1, ADJUSTED 는 그대로. 다음 회차의 planSeq = seq + 1 */
    val seq: Int = 0,
    /** v1.2 CUSTOM: 성공 연속 횟수 */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val successStreak: Map<String, Int> = emptyMap(),
    /** v1.2 CUSTOM: 기간(WEEK_END·CYCLE_END) 중 모은 회차 결과 SUCCESS·FAIL·HOLD */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val periodResult: Map<String, String> = emptyMap(),
    /** v1.2 2차: RPE 하중의 기준 1RM(키 → kg) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val e1rm: Map<String, Double> = emptyMap(),
    /** v1.2 2차: 현재 단계 인덱스(0부터) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val phase: Int = 0,
    /** v1.2 2차: 지난 주 수 합계(기간 계산용) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val weeksDone: Int = 0,
    /** v1.2 2차: 끝난 프로그램(plan 은 빈 목록) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val finished: Boolean = false,
    /** v1.2 3차: 사다리 현재 단계(0부터) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val ladderIndex: Map<String, Int> = emptyMap(),
    /** v1.2 3차: 사다리 단계 안의 현재 목표(횟수, 시간 세트면 초). 없으면 정의의 reps/durationSec */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val ladderTarget: Map<String, Int> = emptyMap(),
    /** v1.2 3차: 시간 세트 lift 가 정의 목표 초에 더한 초(증량 대신) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val durationAdd: Map<String, Int> = emptyMap(),
)

@Serializable
enum class SkipPolicy { SHIFT, FIXED_DATE }

@Serializable
enum class E1rmFormula { EPLEY, BRZYCKI, LOMBARDI }

data class EngineSettings(
    val e1rmFormula: E1rmFormula = E1rmFormula.EPLEY,
    /** 바벨 종목 id(type=BARBELL). 계획 무게가 barKg 미만이면 barKg 로 올린다. API 계층이 DB 에서 채운다 */
    val barbellExerciseIds: Set<String> = emptySet(),
    /** 표시 단위가 LB 인 종목 id(user_settings.exercise_units). 이 종목의 무게 계산은 lb 원판 기준(값은 계속 kg) */
    val lbExerciseIds: Set<String> = emptySet(),
    /** 사용자 가장 작은 원판 단위(kg). 유효 반올림 단위 = max(프로그램 유효 단위, 이 값) */
    val minStepKg: Double = 2.5,
    /** 종목 id → 중량 단계 프로필(user_settings.exercise_weight_steps). 있으면 그 종목의 계획 무게는 원래 반올림 대신 프로필에서 내림 */
    val weightSteps: Map<String, WeightStepProfile> = emptyMap(),
    /** 종목 id → 위 weightSteps 의 출처(gym-equipment.md 4절). 엔진 계산에는 쓰지 않고 PlannedSet 표시(stepSource·stepLabel)에만 쓴다 */
    val weightStepSources: Map<String, StepSource> = emptyMap(),
    /**
     * 무게 의미가 ASSISTED(보조 무게, 가벼울수록 어렵다)인 종목 id(precision-stage3.md 1-2). 이 종목이 주인인 키는 진행 방향이 반대고
     * (성공 = 보조 감소, 디로드 = 보조 증가) 계획 무게 반올림은 위로 한다. Replay.engineSettings 가 채운다
     */
    val assistedExerciseIds: Set<String> = emptySet(),
    /** plate-loadout.md: 종목 id → 장소 원판 계산 명세(stepSource LOCATION_PLATES 인 종목). 응답의 plateLoadout 조합 계산용 */
    val plateSpecs: Map<String, PlateSpec> = emptyMap(),
    /** plate-loadout.md 3절: 원판 보정 대상인데 장소 원판이 미등록인 종목 id → 세트에 stepWarning PLATES_UNKNOWN */
    val platesUnknownIds: Set<String> = emptySet(),
)

/** 실제로 수행한 세트. plannedSetKey 로 계획과 잇는다(없으면 계획 밖 추가 세트) */
data class PerformedSet(
    val plannedSetKey: String?,
    val reps: Int?,
    val weightKg: Double?,
    val isWarmup: Boolean = false,
    /** NORMAL · DROP · FAILURE. DROP 은 판정에서 제외(워밍업처럼) */
    val setType: String = "NORMAL",
    /** 기록 RPE(없고 rir 만 있으면 10 − rir). RPE 하중 세트의 e1rm 갱신에 쓴다 */
    val rpe: Double? = null,
    /** 기록한 시간(초). 시간 세트의 판정에 쓴다 */
    val durationSec: Int? = null,
)

data class PerformedExercise(val liftKey: String?, val accessory: Boolean, val sets: List<PerformedSet>)

sealed interface ProgramEvent {
    /** 끝난 세션 하나. exercises 는 그 세션의 (삭제 안 된) 종목·세트 */
    data class Completed(
        val planSeq: Int,
        val exercises: List<PerformedExercise>,
        /** 디로드 수락 회차: 판정(성공·실패·연속 횟수·e1rm 갱신)을 하지 않고 날·주만 넘긴다 */
        val deload: Boolean = false,
    ) : ProgramEvent

    data class Skipped(val planSeq: Int, val policy: SkipPolicy) : ProgramEvent

    /** PATCH adjust: 주어진 키의 tm/working 을 그 값으로 바꾼다 */
    data class Adjusted(val tm: Map<String, Double>, val working: Map<String, Double>, val e1rm: Map<String, Double> = emptyMap()) : ProgramEvent
}

@Serializable
data class PlannedSet(
    val plannedSetKey: String,
    val targetReps: Int,
    val targetWeightKg: Double? = null,
    val isAmrap: Boolean,
    val isWarmup: Boolean,
    val targetRepsMax: Int? = null,
    val restSec: Int? = null,
    /** "DROP" 일 때만, 아니면 생략 */
    val setType: String? = null,
    /** v1.2 2차: RPE 하중 세트의 목표 RPE. 아니면 생략 */
    val targetRpe: Double? = null,
    /** v1.2 3차: 시간 세트의 목표 초(이때 targetReps 는 0). DOUBLE 이면 범위 위 끝이 targetDurationMaxSec */
    val targetDurationSec: Int? = null,
    val targetDurationMaxSec: Int? = null,
    /** v1.2 3차: 총 반복 목표. 이 운동은 이 세트 하나만 계획에 나오고(targetReps = min) 앱이 세트를 더한다 */
    val totalReps: TotalReps? = null,
    /** 선택: SetSpec.rir 가 있을 때만 */
    val targetRir: Int? = null,
    /** 선택: 1RM 기준 너무 무거울 때만 true(라우트 층이 계획을 만든 뒤 덧붙임) */
    val tooHeavy: Boolean? = null,
    /** 선택: tooHeavy 일 때 그 횟수로 가능한 최대 추정 무게(원판 단위 내림) */
    val maxKgForReps: Double? = null,
    /** 선택: 종목별 중량 단계(프로필)로 무게가 바뀐 세트만. 반올림 전 계산 무게(kg, 소수 둘째 자리) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val rawWeightKg: Double? = null,
    /** 선택: rawWeightKg 가 있는 세트만. 단계 출처 LOCATION_MACHINE|EXERCISE|LOCATION_DUMBBELLS */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val stepSource: String? = null,
    /** 선택: 사람이 읽는 출처. "장소 · 기구" / "장소 덤벨". EXERCISE 면 생략 */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val stepLabel: String? = null,
    /** 기구 4단계: 기준 기구 기준 엔진 무게. 기구 비율이 적용된 세트에만(targetWeightKg 는 그 기구용으로 환산·단계 내림) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val baseWeightKg: Double? = null,
    /** plate-loadout.md 3절: stepSource 가 LOCATION_PLATES 인 종목의 세트. 실제 원판 조합(한쪽, 큰 것부터) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val plateLoadout: PlateLoadoutInfo? = null,
    /** plate-loadout.md 3절: "PLATES_UNKNOWN" = 원판 보정 대상인데 장소 원판이 미등록이라 보정 못 함(기본 반올림) */
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault(EncodeDefault.Mode.NEVER)
    val stepWarning: String? = null,
)

@Serializable
data class PlannedExercise(
    val key: String,
    /** 아직 안 고른 슬롯이면 생략 */
    val exerciseId: String? = null,
    val accessory: Boolean,
    val sets: List<PlannedSet>,
    val superset: String? = null,
    /** v1.2 3차: 슬롯 lift 면 슬롯 조건(고른 뒤에도 같이 나옴) */
    val slot: SlotSpec? = null,
    /** v1.2 3차: 사다리 lift 면 현재 단계 */
    val ladder: LadderInfo? = null,
    /** 기구 2단계: 현재(또는 요청) 장소에서 이 종목에 연결된 기구 중 고른 것. 연결 기구가 없으면 생략 */
    val machine: PlannedMachine? = null,
    /** 기구 2단계: 그 장소에서 이 종목에 연결된 기구 전부. 없으면 생략 */
    val machineOptions: List<MachineOption>? = null,
    /** 기구 4단계: 고른 기구의 비율 source 가 UNKNOWN(처음 쓰는 기구)이면 "FIRST_USE". 아니면 생략 */
    val machineNote: String? = null,
)

/** source: LAST_USED(마지막으로 쓴 기구) | ONLY(연결 기구가 하나뿐) | FIRST(position 이 가장 작은 기구) */
@Serializable
data class PlannedMachine(val id: String, val name: String, val source: String, val ratio: MachineRatio? = null)

/** 기구 4단계(gym-machine-stage4-ratio.md 3-1): 기준 기구 대비 비율. source MANUAL | BASE | AUTO | UNKNOWN | NONE */
@Serializable
data class MachineRatio(
    val value: Double,
    val source: String,
    val basisSessions: Int? = null,
    val baseMachine: BaseMachineRef? = null,
)

@Serializable
data class BaseMachineRef(val id: String, val name: String)

@Serializable
data class MachineOption(
    val id: String,
    val name: String,
    val weightSteps: WeightStepProfile? = null,
    val emptyWeightKg: Double? = null,
    val loadBasis: String? = null,
    val ratio: MachineRatio? = null,
)

/** engine.md 7절. instanceId·scheduledDate 는 API 계층이 붙인다 */
@Serializable
data class PlannedDay(
    val planSeq: Int,
    val dayIndex: Int,
    val dayKey: String,
    val dayName: String,
    val week: Int,
    val cycle: Int,
    val confirmed: Boolean,
    val exercises: List<PlannedExercise>,
    /** v1.2 2차: phases 가 있을 때 현재 단계 */
    val phaseKey: String? = null,
    val phaseName: String? = null,
)

@Serializable
enum class Needs { TM, WORKING, E1RM }
