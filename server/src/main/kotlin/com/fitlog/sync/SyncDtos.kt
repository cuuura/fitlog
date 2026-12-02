@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.sync

import com.fitlog.core.InstantSerializer
import com.fitlog.core.UUIDSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.util.UUID

/** entity: exercise | workout_session | session_exercise | workout_set | body_measurement | scheduled_workout | one_rm_measurement, op: UPSERT | DELETE */
@Serializable
data class Change(
    val entity: String,
    val id: UUID,
    val op: String,
    val parentId: UUID? = null,
    val payload: JsonObject? = null,
    val clientUpdatedAt: Instant,
    val serverSeq: Long? = null,
)

@Serializable
data class PushRequest(val changes: List<Change>)

/** status: applied | conflict | rejected. code: VALIDATION_FAILED | PARENT_MISSING | FORBIDDEN | ... */
@Serializable
data class ChangeResult(
    val id: UUID,
    val status: String,
    val code: String? = null,
    val server: Change? = null,
    /** 종목 합치기 후 옛 종목 id 로 온 세션 종목·1RM 을 서버가 바꿔 저장한 경우 실제 저장된 종목 id */
    val exerciseId: UUID? = null,
)

@Serializable
data class PushResponse(val results: List<ChangeResult>)

@Serializable
data class PullResponse(val changes: List<Change>, val nextSince: Long, val hasMore: Boolean)

// ---- entity 별 payload (openapi 스키마 camelCase) ----

@Serializable
internal data class SessionPayload(
    val startedAt: Instant,
    val endedAt: Instant? = null,
    val tz: String,
    val note: String? = null,
    val programInstanceId: UUID? = null,
    val planSeq: Int? = null,
    val planDayKey: String? = null,
    val scheduledWorkoutId: UUID? = null,
    /** pull 전용(readOnly): APP | AI_JSON | AI_MCP | IMPORT. 앱의 출처 배지가 쓴다. push 에서는 무시 */
    val source: String? = null,
    /** pull 전용(readOnly): 가져오기 묶음 id */
    val importBatchId: UUID? = null,
    /** v1.1 FTG-2: 운동 전 컨디션(없으면 생략) */
    val readiness: com.fitlog.session.Readiness? = null,
    /** v1.2 기구 1단계: 운동 장소(소프트 참조). push 에서 키가 없으면 기존 값 유지, null 이면 지움 */
    val locationId: UUID? = null,
)

@Serializable
internal data class SessionExercisePayload(
    val exerciseId: UUID,
    val position: Int,
    val note: String? = null,
    val liftKey: String? = null,
    val accessory: Boolean = false,
    val supersetGroup: String? = null,
    /** v1.2 기구 1단계: push 에서 키가 없으면 기존 값 유지, null 이면 지움. machineName 이 없으면 기구 이름으로 채움 */
    val machineId: UUID? = null,
    val machineName: String? = null,
    /** 기구 4단계: 키가 없으면 서버가 채우거나 유지 */
    val machineRatio: Double? = null,
)

@Serializable
internal data class BodyPayload(
    val measuredAt: Instant,
    /** v1.0: 셋 중 하나 이상(옛 앱은 weightKg 만 보낸다) */
    val weightKg: Double? = null,
    val source: String? = null,
    /** pull 전용(readOnly) */
    val importBatchId: UUID? = null,
    val bodyFatPct: Double? = null,
    val skeletalMuscleKg: Double? = null,
    /** v2.0 인바디 확장: push 에서 키가 없으면 기존 값 유지, null 이면 지움 */
    val bodyFatMassKg: Double? = null,
    val leanBodyMassKg: Double? = null,
    val totalBodyWaterKg: Double? = null,
    val proteinKg: Double? = null,
    val mineralKg: Double? = null,
    val boneMassKg: Double? = null,
    val visceralFatLevel: Int? = null,
    val bmrKcal: Int? = null,
    val inbodyScore: Int? = null,
    val externalKey: String? = null,
)

/** one_rm_measurement(v1.0 body-strength 2절). 부모 없음 */
@Serializable
internal data class OneRmPayload(
    val exerciseId: UUID,
    val weightKg: Double,
    val measuredAt: Instant,
    val method: String? = null,
    val reps: Int? = null,
    val sourceWeightKg: Double? = null,
    val note: String? = null,
    /** pull 전용(readOnly) */
    val importBatchId: UUID? = null,
    /** v1.2 기구 3단계: push 에서 키가 없으면 기존 값 유지, null 이면 지움. machineName 은 pull 전용(기구 이름) */
    val machineId: UUID? = null,
    val machineName: String? = null,
)

/** ExerciseInput */
@Serializable
internal data class ExercisePayload(
    val id: UUID? = null,
    val nameKo: String,
    val nameEn: String? = null,
    val type: String,
    val primaryMuscle: String,
    val secondaryMuscles: List<String> = emptyList(),
    /** pull 전용(readOnly): 출처와 가져오기 묶음 id. push 에서는 무시 */
    val source: String? = null,
    val importBatchId: UUID? = null,
    /** v1.1 필요한 기구. push 에서 생략하면 기존 값 유지(없으면 빈 배열) */
    val equipment: List<String>? = null,
    /** v1.2 3단계: PER_HAND | ASSISTED | NORMAL. push 에서 생략하면 기존 값 유지, NORMAL 은 지움. pull 은 종목 컬럼 값 */
    val weightMeaning: String? = null,
    /** pull 전용(readOnly): 합쳐진 종목이면 대상 종목 id (op=DELETE 이면서 payload 에 이 값이 있음). push 에서는 무시 */
    val mergedIntoId: UUID? = null,
)
