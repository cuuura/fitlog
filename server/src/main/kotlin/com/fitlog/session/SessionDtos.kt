@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.session

import com.fitlog.core.InstantSerializer
import com.fitlog.core.UUIDSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import java.time.Instant
import java.util.UUID

@Serializable
data class WorkoutSet(
    val id: UUID,
    val position: Int,
    val isWarmup: Boolean = false,
    /** v1.2: NORMAL | DROP | FAILURE (isWarmup 과 별개) */
    val setType: String = "NORMAL",
    val weightKg: Double? = null,
    val addedWeightKg: Double? = null,
    val reps: Int? = null,
    val durationSec: Int? = null,
    val distanceM: Double? = null,
    val bandLevel: String? = null,
    val rpe: Double? = null,
    val rir: Int? = null,
    val restSec: Int? = null,
    val note: String? = null,
    val completedAt: Instant? = null,
    // v0.2 계획 연결(모두 선택)
    val plannedSetKey: String? = null,
    val targetReps: Int? = null,
    val targetWeightKg: Double? = null,
    val isAmrap: Boolean = false,
    // v1.0 예정 운동 목표(모두 선택)
    val targetRepsMax: Int? = null,
    val targetRir: Int? = null,
    val targetRestSec: Int? = null,
    // v1.2 W1: 목표 RPE·시간 세트 목표(초)·총 반복 목표(모두 선택)
    val targetRpe: Double? = null,
    val targetDurationSec: Int? = null,
    val targetDurationMaxSec: Int? = null,
    val totalRepsMin: Int? = null,
    val totalRepsMax: Int? = null,
)

@Serializable
data class SessionExercise(
    val id: UUID,
    val exerciseId: UUID,
    val position: Int,
    val note: String? = null,
    val sets: List<WorkoutSet> = emptyList(),
    val liftKey: String? = null,
    val accessory: Boolean = false,
    /** v1.2: 슈퍼세트 묶음 글자(1~8자) 또는 null */
    val supersetGroup: String? = null,
    /** v1.2 기구 1단계: 이 종목을 한 기구(gym_machine.id, 소프트 참조)와 표시용 이름 스냅샷. 없으면 생략 */
    val machineId: UUID? = null,
    val machineName: String? = null,
    /** 기구 4단계: 저장 시점 기구 비율 스냅샷(0.30~3.00). 앱은 보내지 않는다(서버가 채움). 키가 없으면 유지 */
    val machineRatio: Double? = null,
)

@Serializable
data class Session(
    val id: UUID,
    val startedAt: Instant,
    val endedAt: Instant? = null,
    val tz: String,
    val note: String? = null,
    /** readOnly: 요청 값은 무시한다 */
    val source: String? = null,
    val exercises: List<SessionExercise> = emptyList(),
    /** readOnly */
    val updatedAt: Instant? = null,
    val programInstanceId: UUID? = null,
    val planSeq: Int? = null,
    val planDayKey: String? = null,
    /** readOnly (v0.3): 가져오기 묶음으로 만들었으면 그 id, 아니면 생략 */
    val importBatchId: UUID? = null,
    /** v1.0: 이 세션이 시작한 예정 운동(scheduled_workout) */
    val scheduledWorkoutId: UUID? = null,
    /** readOnly (v1.1 LOG-6): 추정 칼로리(정수). 끝난 세션이고 체중이 있을 때만 */
    val caloriesKcal: Int? = null,
    /** readOnly: caloriesKcal 이 있으면 true(추정치 표시용) */
    val caloriesEstimated: Boolean? = null,
    /** v1.1 FTG-2: 운동 전 컨디션(없으면 생략) */
    val readiness: Readiness? = null,
    /** v1.2 기구 1단계: 운동한 장소(gym_location.id, 소프트 참조). 없으면 생략 */
    val locationId: UUID? = null,
    /** readOnly (장소 확장 묶음 1): 장소 이름(삭제된 장소도), 삭제된 장소면 locationDeleted true */
    val locationName: String? = null,
    val locationDeleted: Boolean? = null,
)

/** 운동 전 컨디션. 각 1~5, 5가 가장 좋음(soreness 는 5 = 근육통 없음) */
@Serializable
data class Readiness(val sleep: Int? = null, val energy: Int? = null, val soreness: Int? = null)

@Serializable
data class SessionSummary(
    val id: UUID,
    val startedAt: Instant,
    val endedAt: Instant? = null,
    val tz: String,
    val exerciseCount: Int,
    val setCount: Int,
    val totalVolumeKg: Double,
    /** v0.3 출처 */
    val source: String? = null,
    val importBatchId: UUID? = null,
    /** v1.1 LOG-6 */
    val caloriesKcal: Int? = null,
    val caloriesEstimated: Boolean? = null,
    /** 장소 확장 묶음 1 3-1: 운동한 장소(삭제된 장소도 이름을 풀어 준다. 삭제된 장소면 locationDeleted true) */
    val locationId: UUID? = null,
    val locationName: String? = null,
    val locationDeleted: Boolean? = null,
)

@Serializable
data class LastSets(val sessionId: UUID, val startedAt: Instant, val sets: List<WorkoutSet>)
