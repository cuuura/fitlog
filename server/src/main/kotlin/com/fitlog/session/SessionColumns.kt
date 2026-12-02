package com.fitlog.session

import com.fitlog.account.Patch
import com.fitlog.core.AppJson
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachines
import com.fitlog.core.validation
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/**
 * 세션의 새 칸(workout_session.location_id, session_exercise.machine_id·machine_name) 보존 규칙
 * (contracts/v1.2/gym-machine-stage1.md 4절): 본문 JSON 에 키가 없으면 기존 값 유지, 키가 있고 null 이면 지움, 값이면 저장.
 * kotlinx DTO 의 null 기본값으로는 "없음"과 "null"을 구분할 수 없으므로 원본 JsonObject 에서 키의 유무만 읽는다.
 */
internal class ExerciseColumnPatch(val machineId: Patch<UUID>, val machineName: Patch<String>, val machineRatio: Patch<Double> = Patch.absent()) {
    companion object {
        val KEEP = ExerciseColumnPatch(Patch.absent(), Patch.absent())
    }
}

internal class SessionColumnPatch(
    val location: Patch<UUID>,
    /** session_exercise id → 그 종목의 칸 패치. 없으면 전부 유지 */
    val exercises: Map<UUID, ExerciseColumnPatch>,
) {
    fun forExercise(id: UUID) = exercises[id] ?: ExerciseColumnPatch.KEEP

    companion object {
        /** 새 칸을 모르는 호출자(가져오기 등): 전부 그대로 둔다 */
        val KEEP = SessionColumnPatch(Patch.absent(), emptyMap())
    }
}

/** PUT /sessions 본문(원본 JSON)과 그 DTO 에서 키 유무를 읽는다 */
internal fun sessionColumnPatch(raw: JsonObject, body: Session): SessionColumnPatch {
    val exRaw = (raw["exercises"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    val byId = exRaw.mapNotNull { o -> (o["id"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.let { runCatching { UUID.fromString(it) }.getOrNull()?.let { u -> u to o } } }.toMap()
    return SessionColumnPatch(
        location = Patch("locationId" in raw, body.locationId),
        exercises = body.exercises.mapNotNull { ex ->
            val o = byId[ex.id] ?: return@mapNotNull null
            ex.id to ExerciseColumnPatch(Patch("machineId" in o, ex.machineId), Patch("machineName" in o, ex.machineName), Patch("machineRatio" in o, ex.machineRatio))
        }.toMap(),
    )
}

/** PUT /sessions 본문을 JsonObject 로 받아 DTO 로 바꾼다. 모양이 틀리면 400 */
internal fun decodeSessionBody(raw: JsonObject): Session = try {
    AppJson.decodeFromJsonElement(Session.serializer(), raw)
} catch (e: SerializationException) {
    validation(e.message ?: "invalid body", null)
} catch (e: IllegalArgumentException) {
    validation(e.message ?: "invalid body", null)
}

/** 내 장소인가(삭제된 것 포함: 지난 기록 수정). 아니면 400 */
internal fun Transaction.requireOwnLocationAny(uid: UUID, id: UUID, field: String) {
    val ok = GymLocations.selectAll().where { (GymLocations.id eq id) and (GymLocations.userId eq uid) }.any()
    if (!ok) validation("unknown location", field)
}

/**
 * 종목의 기구 칸을 검증하고 저장할 값으로 정리한다. 삭제된 기구도 허용. 내 기구가 아니면 400.
 * machineId 를 주고 machineName 을 안 주면 기구 이름으로 채운다. machineName 은 1~40자
 */
internal fun Transaction.resolveMachineColumns(
    uid: UUID, p: ExerciseColumnPatch, idField: String, nameField: String, ratioField: String = "machineRatio",
): ExerciseColumnPatch {
    var name = p.machineName
    if (name.present && name.value != null) {
        val n = name.value.trim()
        if (n.isEmpty() || n.length > 40) validation("machineName must be 1..40 characters", nameField)
        name = Patch(true, n)
    }
    val mid = p.machineId.value
    if (p.machineId.present && mid != null) {
        val row = GymMachines.selectAll().where { (GymMachines.id eq mid) and (GymMachines.userId eq uid) }.singleOrNull()
            ?: validation("unknown machine", idField)
        if (!name.present || name.value == null) name = Patch(true, row[GymMachines.name])
    }
    p.machineRatio.value?.let { r ->
        if (!r.isFinite() || r < 0.30 || r > 3.00) validation("machineRatio must be a number between 0.30 and 3.00", ratioField)
    }
    return ExerciseColumnPatch(p.machineId, name, p.machineRatio)
}
