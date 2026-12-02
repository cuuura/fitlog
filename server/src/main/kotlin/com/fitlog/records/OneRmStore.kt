package com.fitlog.records

import com.fitlog.account.Patch
import com.fitlog.core.AppJson
import com.fitlog.core.ChangeSeq
import com.fitlog.core.GymMachines
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.ProgramEngine
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.statements.UpdateBuilder
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

/** 3대 고정 종목(앱 core/big3.dart 와 같은 id). body-strength.md 머리말 */
object Big3 {
    val SQUAT: UUID = UUID.fromString("019b76da-4000-7000-8000-000000000001")
    val BENCH: UUID = UUID.fromString("019b76da-4000-7000-8000-000000000003")
    val DEADLIFT: UUID = UUID.fromString("019b76da-4000-7000-8000-000000000006")

    /** 응답 순서 그대로: (key, exerciseId) */
    val lifts: List<Pair<String, UUID>> = listOf("SQUAT" to SQUAT, "BENCH" to BENCH, "DEADLIFT" to DEADLIFT)
}

internal const val ONE_RM_MIN_KG = 1.0
internal const val ONE_RM_MAX_KG = 500.0
internal val ONE_RM_METHODS = setOf("TESTED", "CALCULATED")

/** 검증·정규화를 마친 1RM 한 건 */
internal class OneRmRow(
    val id: UUID,
    val exerciseId: UUID,
    val weightKg: BigDecimal,
    val measuredAt: Instant,
    val method: String,
    val reps: Int?,
    val sourceWeightKg: BigDecimal?,
    val note: String?,
    /** v1.2 기구 3단계: absent 면 기존 값 유지, 값 null 이면 지움 */
    val machineId: Patch<UUID> = Patch.absent(),
)

private fun Double.kg(): BigDecimal = BigDecimal.valueOf(this).setScale(2, RoundingMode.HALF_UP)

/**
 * 1RM 입력 검증(REST·동기화·가져오기·MCP 공용). weightKg 범위는 1~500, 환산(CALCULATED)이면 reps(1~10)·sourceWeightKg 필수.
 * [formula] 가 있고 환산인데 weightKg 가 없으면 그 추정식으로 채운다(MCP·가져오기). 실측이면 reps·sourceWeightKg 는 버린다.
 * [prefix] 는 오류 필드 이름 앞에 붙는다(예: "payload.")
 */
internal fun normalizeOneRm(
    id: UUID, exerciseId: UUID, weightKg: Double?, measuredAt: Instant, method: String?, reps: Int?, sourceWeightKg: Double?,
    note: String?, formula: E1rmFormula? = null, prefix: String = "", machineId: Patch<UUID> = Patch.absent(),
): OneRmRow {
    val m = method ?: "TESTED"
    if (m !in ONE_RM_METHODS) validation("method must be TESTED or CALCULATED", "${prefix}method")
    val n = note?.trim()?.ifEmpty { null }
    if (n != null && n.length > 500) validation("note must be at most 500 characters", "${prefix}note")
    var weight = weightKg
    var rp: Int? = null
    var src: BigDecimal? = null
    if (m == "CALCULATED") {
        if (reps == null || reps !in 1..10) validation("reps must be between 1 and 10 for CALCULATED", "${prefix}reps")
        if (sourceWeightKg == null || !sourceWeightKg.isFinite() || sourceWeightKg < ONE_RM_MIN_KG || sourceWeightKg > ONE_RM_MAX_KG) {
            validation("sourceWeightKg must be between 1 and 500 for CALCULATED", "${prefix}sourceWeightKg")
        }
        rp = reps
        src = sourceWeightKg.kg()
        if (weight == null && formula != null) {
            weight = ProgramEngine.estimateOneRm(formula, src.toDouble(), reps)
                ?.let { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP).toDouble() }
        }
    }
    if (weight == null) validation("weightKg is required", "${prefix}weightKg")
    if (!weight.isFinite() || weight < ONE_RM_MIN_KG || weight > ONE_RM_MAX_KG) {
        validation("weightKg must be between 1 and 500", "${prefix}weightKg")
    }
    return OneRmRow(id, exerciseId, weight.kg(), measuredAt, m, rp, src, n, machineId)
}

/** 같은 id 가 있으면 갱신(삭제 표시도 풀린다), 없으면 만든다. 호출 전에 lockUser 를 부른다. 소유 확인은 호출자 몫 */
internal fun Transaction.upsertOneRmRow(
    userId: UUID, r: OneRmRow, at: Instant, importBatchId: UUID? = null, machineField: String = "machineId",
) {
    // 내 기구여야 한다(삭제된 기구 허용). 아니면 400
    val mid = r.machineId.value
    if (r.machineId.present && mid != null) {
        val ok = GymMachines.selectAll().where { (GymMachines.id eq mid) and (GymMachines.userId eq userId) }.any()
        if (!ok) validation("unknown machine", machineField)
    }
    fun fill(b: UpdateBuilder<*>) {
        b[OneRmMeasurements.exerciseId] = r.exerciseId
        b[OneRmMeasurements.weightKg] = r.weightKg
        b[OneRmMeasurements.measuredAt] = r.measuredAt
        b[OneRmMeasurements.method] = r.method
        b[OneRmMeasurements.reps] = r.reps
        b[OneRmMeasurements.sourceWeightKg] = r.sourceWeightKg
        b[OneRmMeasurements.note] = r.note
        if (r.machineId.present) b[OneRmMeasurements.machineId] = r.machineId.value
        b[OneRmMeasurements.updatedAt] = at
        b[OneRmMeasurements.deletedAt] = null
        b[OneRmMeasurements.serverSeq] = ChangeSeq.next
    }
    val n = OneRmMeasurements.update({ OneRmMeasurements.id eq r.id }) {
        fill(it)
        if (importBatchId != null) it[OneRmMeasurements.importBatchId] = importBatchId
    }
    if (n == 0) OneRmMeasurements.insert {
        it[OneRmMeasurements.id] = r.id
        it[OneRmMeasurements.userId] = userId
        it[createdAt] = at
        fill(it)
        it[OneRmMeasurements.importBatchId] = importBatchId
    }
}

internal fun Transaction.softDeleteOneRmRow(id: UUID, at: Instant) {
    OneRmMeasurements.update({ OneRmMeasurements.id eq id }) {
        it[deletedAt] = at
        it[updatedAt] = at
        it[serverSeq] = ChangeSeq.next
    }
}

/** POST /exercises/{id}/one-rm 본문(원본 JSON)을 DTO 로. 모양이 틀리면 400 */
internal fun decodeOneRmBody(raw: JsonObject): OneRmMeasurement = try {
    AppJson.decodeFromJsonElement(OneRmMeasurement.serializer(), raw)
} catch (e: SerializationException) {
    validation(e.message ?: "invalid body", null)
} catch (e: IllegalArgumentException) {
    validation(e.message ?: "invalid body", null)
}
