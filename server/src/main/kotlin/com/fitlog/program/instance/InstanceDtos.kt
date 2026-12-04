@file:UseSerializers(UUIDSerializer::class)

package com.fitlog.program.instance

import com.fitlog.core.UUIDSerializer
import com.fitlog.engine.OnEnd
import com.fitlog.engine.SimEvent
import com.fitlog.engine.PlannedExercise
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import java.util.UUID

@Serializable
data class StartInstance(
    val id: UUID,
    val programId: UUID,
    /** yyyy-MM-dd */
    val startDate: String,
    val tz: String,
    val skipPolicy: String? = null,
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    /** 날 키 → MON~SUN. 인스턴스 정의 사본에만 반영 */
    val weekdays: Map<String, String> = emptyMap(),
    /** v1.2 2차: RPE 하중의 기준 1RM(키 → kg) */
    val e1rm: Map<String, Double> = emptyMap(),
    /** v1.2 2차: 1~104. phases 가 있는 정의엔 400. 인스턴스 정의 사본에만 반영 */
    val durationWeeks: Int? = null,
    val onEnd: OnEnd? = null,
    /** v1.2 3차: 슬롯 lift 키 → 종목 id. 인스턴스 정의 사본의 lifts.<key>.exercise 에 들어간다. 비워도 된다 */
    val slotChoices: Map<String, UUID> = emptyMap(),
)

/** POST /programs/{id}/preview 요청. StartInstance 에서 id·programId 를 뺀 모양 + count */
@Serializable
data class PreviewRequest(
    val startDate: String? = null,
    val tz: String? = null,
    val skipPolicy: String? = null,
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val weekdays: Map<String, String> = emptyMap(),
    val count: Int = 1,
    val e1rm: Map<String, Double> = emptyMap(),
    val durationWeeks: Int? = null,
    val onEnd: OnEnd? = null,
    val slotChoices: Map<String, UUID> = emptyMap(),
    /** 기구 2단계: 주면 현재 장소 대신 이 장소 기준(설정은 안 바꿈) */
    val locationId: String? = null,
    /** 3단계: HOLD(기본)|ALL_SUCCESS|ALL_FAIL|FAIL_EVERY. 결과를 가정해 다음 회차를 계산 */
    val scenario: String? = null,
    /** scenario FAIL_EVERY 일 때 2~6 */
    val failEvery: Int? = null,
)

@Serializable
data class PreviewInputs(
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val e1rm: Map<String, Double> = emptyMap(),
)

/** 인스턴스 없이 계산한 회차(instanceId 없음) */
@Serializable
data class PreviewWorkout(
    val planSeq: Int,
    val dayIndex: Int,
    val dayKey: String,
    val dayName: String,
    val week: Int,
    val cycle: Int,
    val scheduledDate: String? = null,
    val confirmed: Boolean = false,
    val estimatedMinutes: Int,
    val exercises: List<PlannedExercise>,
    val phaseKey: String? = null,
    val phaseName: String? = null,
    /** 시나리오 미리보기에서 첫 회차가 아닌 회차만 true */
    val projected: Boolean? = null,
    /** 시나리오 미리보기: 그 회차 뒤 엔진이 한 일 */
    val events: List<SimEvent>? = null,
)

@Serializable
data class PreviewResult(
    val workouts: List<PreviewWorkout>,
    val inputs: PreviewInputs,
    /** inputs 중 요청에 없어서 서버가 자동 계산으로 채운 키 */
    val derived: List<String> = emptyList(),
    /** 장소 확장 묶음 2 1-4: 이 장소에서 못 하는 종목. 장소가 없으면 생략 */
    val locationCheck: com.fitlog.location.LocationCheck? = null,
)

/** Instance.state: engine.md State 중 화면에 필요한 것 */
@Serializable
data class InstanceState(
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val stage: Map<String, Int> = emptyMap(),
    val failStreak: Map<String, Int> = emptyMap(),
    val week: Int = 1,
    val cycle: Int = 1,
    val seq: Int = 0,
    val e1rm: Map<String, Double> = emptyMap(),
)

/** Instance.phase: phases 가 있는 정의의 현재 단계. week 는 단계 안 주, count 는 단계 수 */
@Serializable
data class PhaseInfo(val index: Int, val key: String, val name: String, val week: Int, val weeks: Int, val count: Int)

@Serializable
data class PlannedWorkout(
    val instanceId: UUID,
    val planSeq: Int,
    val dayIndex: Int,
    val dayKey: String,
    val dayName: String,
    val week: Int,
    val cycle: Int,
    /** FIXED_DATE 일 때만, yyyy-MM-dd */
    val scheduledDate: String? = null,
    val confirmed: Boolean = false,
    /** v1.5 plan-move: 이 회차의 날짜를 사용자가 옮겼으면 true(scheduledDate 가 옮긴 날짜) */
    val moved: Boolean = false,
    /** 그 날의 정의 요일(MON~SUN). 정의에 없으면 생략 */
    val weekday: String? = null,
    /** 옮겼고 FIXED_DATE 일 때만: 옮기기 전 계산된 예정일(yyyy-MM-dd) */
    val originalDate: String? = null,
    /** SHIFT 일 때 서버가 계산한 예상 날짜(yyyy-MM-dd, instance-weekdays.md 8절). 날짜가 있는 회차는 scheduledDate 와 같다. FIXED_DATE 는 null */
    val expectedDate: String? = null,
    val exercises: List<PlannedExercise>,
    /** 회당 어림 시간(분), 보조 종목 포함 */
    val estimatedMinutes: Int? = null,
    val phaseKey: String? = null,
    val phaseName: String? = null,
)

@Serializable
data class Instance(
    val id: UUID,
    val programId: UUID,
    val name: String,
    val status: String,
    val skipPolicy: String,
    val startDate: String,
    val state: InstanceState,
    val next: PlannedWorkout? = null,
    /** v1.2: {dayKey: 정의 종목 인덱스 순열}. 없으면 빈 객체 */
    val dayOrder: Map<String, List<Int>> = emptyMap(),
    /** 날 키 → 요일(MON~SUN). 요일이 없는 날은 빠진다 */
    val weekdays: Map<String, String> = emptyMap(),
    /** v1.2: 이 인스턴스가 쓰는 정의 사본(GET 단건·정의 교체 응답에만). 목록·MCP 에는 없음 */
    val definition: kotlinx.serialization.json.JsonElement? = null,
    /** v1.2 2차: phases 가 없으면 null */
    val phase: PhaseInfo? = null,
    /** 지난 주 수 합계 */
    val weeksDone: Int = 0,
    /** 끝이 있으면(phases 주 합계 또는 durationWeeks) 전체 주, 없으면 null */
    val totalWeeks: Int? = null,
    val finishedAt: String? = null,
    val previousInstanceId: UUID? = null,
    /** 이 인스턴스 뒤로 NEXT_PROGRAM 으로 만들어진 인스턴스 */
    val nextInstanceId: UUID? = null,
    val nextError: String? = null,
    /** v1.2 W1: 끝난(FINISHED) 인스턴스만. 종목별 시작 값 → 끝 값과 완료 회차 수 */
    val result: InstanceResult? = null,
    /** v2.0: 트레이너가 배정한 인스턴스면 그 트레이너(탈퇴했으면 생략) */
    val assignedBy: com.fitlog.trainer.AssignedBy? = null,
    /** v1.2 2단계: 마지막으로 맞춘 원본 프로그램 revision. 템플릿 인스턴스는 생략, null = 인스턴스만 고쳤거나 V22 이전 */
    val definitionRevision: Int? = null,
    /** 원본 프로그램의 현재 revision. 템플릿이면 생략 */
    val programRevision: Int? = null,
    /** 원본이 바뀌어 인스턴스 정의가 옛 것이면 true. 원본이 삭제됐거나 템플릿이면 false */
    val stale: Boolean = false,
    /** 같은 사용자의 같은 프로그램(programId)으로 만든 다른 ACTIVE/PAUSED 인스턴스 id. 막지 않고 보이게만 한다 */
    val sameProgramActive: List<String> = emptyList(),
)

/** contracts/v1.2/sync-targets.md 3절 */
@Serializable
data class InstanceResult(val sessionsDone: Int, val lifts: List<LiftResult> = emptyList())

/** kind: TM | WORKING | E1RM. startKg 는 시작 상태에 그 키가 없으면 생략 */
@Serializable
data class LiftResult(val key: String, val exerciseId: String? = null, val kind: String, val startKg: Double? = null, val endKg: Double)

/** PUT /program-instances/{id}/definition */
@Serializable
data class ReplaceDefinition(
    val definition: kotlinx.serialization.json.JsonElement,
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val e1rm: Map<String, Double> = emptyMap(),
)

/** POST /program-instances/{id}/swap */
@Serializable
data class SwapLift(
    val liftKey: String,
    val exerciseId: UUID,
    val tm: Double? = null,
    val working: Double? = null,
    val e1rm: Double? = null,
)

/** PUT /program-instances/{id}/day-order */
@Serializable
data class DayOrderRequest(val dayKey: String, val order: List<Int>)

@Serializable
data class DayOrderResponse(val dayOrder: Map<String, List<Int>>)

@Serializable
data class AdjustInput(
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val e1rm: Map<String, Double> = emptyMap(),
)

@Serializable
data class PatchInstance(
    val status: String? = null,
    val skipPolicy: String? = null,
    val adjust: AdjustInput? = null,
    /** contracts/v1.2/instance-weekdays.md: 날 키 → MON~SUN. 인스턴스 정의 사본의 days[].weekday 만 바꾼다 */
    val weekdays: Map<String, String> = emptyMap(),
    /** instance-weekdays.md 7절: true 면 이 진행의 요일(바꾼 뒤)을 원본 프로그램의 기본 요일로도 저장한다(내 프로그램일 때만) */
    val saveWeekdaysToProgram: Boolean = false,
)

@Serializable
data class SkipRequest(val planSeq: Int)

@Serializable
data class Accessory(
    val id: UUID,
    val dayKey: String,
    val exerciseId: UUID,
    val position: Int,
    val sets: Int,
    val reps: Int,
    val weightKg: Double? = null,
)

/** POST /program-instances/{id}/changes/{changeId}/revert 응답 */
@Serializable
data class InstanceRevertResponse(val instance: Instance, val revertChangeId: UUID, val message: String)
