@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.body

import com.fitlog.body.ocr.bodyOcrRoutes
import com.fitlog.core.AppConfig
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.ChangeSeq
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.statements.UpdateBuilder
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

@Serializable
data class BodyMeasurement(
    val id: UUID,
    val measuredAt: Instant,
    /** v1.0(body-strength): 체중·체지방률·골격근량 중 하나 이상 */
    val weightKg: Double? = null,
    val source: String? = null,
    /** readOnly (v0.3) */
    val importBatchId: UUID? = null,
    val bodyFatPct: Double? = null,
    val skeletalMuscleKg: Double? = null,
    /** v2.0(body-composition): 인바디 확장 항목. push 에서 키가 없으면 기존 값 유지, null 이면 지움 */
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

/** v2.0 확장 항목의 JSON 키(부분 갱신 규칙 대상) */
internal val BODY_EXT_KEYS = setOf(
    "bodyFatMassKg", "leanBodyMassKg", "totalBodyWaterKg", "proteinKg", "mineralKg", "boneMassKg",
    "visceralFatLevel", "bmrKcal", "inbodyScore", "externalKey",
)

/** 확장 항목의 범위(DB CHECK 와 같다). 검증·OCR 파서가 같이 쓴다 */
internal object BodyRanges {
    val BODY_FAT_MASS = 1.0..150.0
    val LEAN_BODY_MASS = 10.0..150.0
    val TOTAL_BODY_WATER = 5.0..100.0
    val PROTEIN = 1.0..40.0
    val MINERAL = 0.5..15.0
    val BONE_MASS = 0.5..15.0
    val VISCERAL_FAT = 1..30
    val BMR = 500..5000
    val INBODY_SCORE = 0..120
    const val EXTERNAL_KEY_MAX = 100
}

private val SOURCES = setOf("MANUAL", "HEALTH_CONNECT", "HEALTHKIT", "OCR", "AI_JSON", "AI_MCP", "IMPORT")

internal const val WEIGHT_MIN = 20.0
internal const val WEIGHT_MAX = 300.0
internal const val BODY_FAT_MIN = 3.0
internal const val BODY_FAT_MAX = 60.0
internal const val MUSCLE_MIN = 10.0
internal const val MUSCLE_MAX = 80.0

private fun Double.round(scale: Int): BigDecimal = BigDecimal.valueOf(this).setScale(scale, RoundingMode.HALF_UP)

private fun fmt(v: Double) = if (v == Math.floor(v)) v.toInt().toString() else v.toString()

private fun checkRange(v: Double?, lo: Double, hi: Double, field: String) {
    if (v != null && (!v.isFinite() || v < lo || v > hi)) validation("$field must be between ${fmt(lo)} and ${fmt(hi)}", field)
}

private fun checkRange(v: Double?, r: ClosedFloatingPointRange<Double>, field: String) = checkRange(v, r.start, r.endInclusive, field)

private fun checkRange(v: Int?, r: IntRange, field: String) {
    if (v != null && (v < r.first || v > r.last)) validation("$field must be between ${r.first} and ${r.last}", field)
}

/** 확장 항목 중 값이 하나라도 있는가 */
private fun BodyMeasurement.hasExtValue() = listOf(
    bodyFatMassKg, leanBodyMassKg, totalBodyWaterKg, proteinKg, mineralKg, boneMassKg, visceralFatLevel, bmrKcal, inbodyScore,
).any { it != null }

/** 신체 수치 검증·정규화(체중·골격근량 둘째 자리, 체지방률 첫째 자리 반올림, source 기본 MANUAL). sync·가져오기도 같이 쓴다 */
internal fun checkMeasurement(m: BodyMeasurement): BodyMeasurement {
    checkRange(m.weightKg, WEIGHT_MIN, WEIGHT_MAX, "weightKg")
    checkRange(m.bodyFatPct, BODY_FAT_MIN, BODY_FAT_MAX, "bodyFatPct")
    checkRange(m.skeletalMuscleKg, MUSCLE_MIN, MUSCLE_MAX, "skeletalMuscleKg")
    checkRange(m.bodyFatMassKg, BodyRanges.BODY_FAT_MASS, "bodyFatMassKg")
    checkRange(m.leanBodyMassKg, BodyRanges.LEAN_BODY_MASS, "leanBodyMassKg")
    checkRange(m.totalBodyWaterKg, BodyRanges.TOTAL_BODY_WATER, "totalBodyWaterKg")
    checkRange(m.proteinKg, BodyRanges.PROTEIN, "proteinKg")
    checkRange(m.mineralKg, BodyRanges.MINERAL, "mineralKg")
    checkRange(m.boneMassKg, BodyRanges.BONE_MASS, "boneMassKg")
    checkRange(m.visceralFatLevel, BodyRanges.VISCERAL_FAT, "visceralFatLevel")
    checkRange(m.bmrKcal, BodyRanges.BMR, "bmrKcal")
    checkRange(m.inbodyScore, BodyRanges.INBODY_SCORE, "inbodyScore")
    if (m.externalKey != null && m.externalKey.length > BodyRanges.EXTERNAL_KEY_MAX) {
        validation("externalKey must be at most ${BodyRanges.EXTERNAL_KEY_MAX} characters", "externalKey")
    }
    if (m.weightKg == null && m.bodyFatPct == null && m.skeletalMuscleKg == null && !m.hasExtValue()) {
        validation("at least one measurement value is required", "weightKg")
    }
    val src = m.source ?: "MANUAL"
    if (src !in SOURCES) validation("source must be one of $SOURCES", "source")
    return m.copy(
        weightKg = m.weightKg?.round(2)?.toDouble(),
        bodyFatPct = m.bodyFatPct?.round(1)?.toDouble(),
        skeletalMuscleKg = m.skeletalMuscleKg?.round(2)?.toDouble(),
        bodyFatMassKg = m.bodyFatMassKg?.round(2)?.toDouble(),
        leanBodyMassKg = m.leanBodyMassKg?.round(2)?.toDouble(),
        totalBodyWaterKg = m.totalBodyWaterKg?.round(2)?.toDouble(),
        proteinKg = m.proteinKg?.round(2)?.toDouble(),
        mineralKg = m.mineralKg?.round(2)?.toDouble(),
        boneMassKg = m.boneMassKg?.round(2)?.toDouble(),
        source = src,
    )
}

/**
 * @param absentExt 갱신할 때 기존 값을 그대로 둘 확장 항목 키(BODY_EXT_KEYS 중). push·POST 에서 payload 에 키가 없었던 항목.
 *  새 행 삽입에는 영향 없다(어차피 null).
 */
internal fun Transaction.upsertMeasurementRow(userId: UUID, m: BodyMeasurement, at: Instant, absentExt: Set<String> = emptySet()) {
    fun fill(b: UpdateBuilder<*>, update: Boolean) {
        fun <T> ext(key: String, col: org.jetbrains.exposed.sql.Column<T?>, v: T?) {
            if (!(update && key in absentExt)) b[col] = v
        }
        ext("bodyFatMassKg", BodyMeasurements.bodyFatMassKg, m.bodyFatMassKg?.round(2))
        ext("leanBodyMassKg", BodyMeasurements.leanBodyMassKg, m.leanBodyMassKg?.round(2))
        ext("totalBodyWaterKg", BodyMeasurements.totalBodyWaterKg, m.totalBodyWaterKg?.round(2))
        ext("proteinKg", BodyMeasurements.proteinKg, m.proteinKg?.round(2))
        ext("mineralKg", BodyMeasurements.mineralKg, m.mineralKg?.round(2))
        ext("boneMassKg", BodyMeasurements.boneMassKg, m.boneMassKg?.round(2))
        ext("visceralFatLevel", BodyMeasurements.visceralFatLevel, m.visceralFatLevel)
        ext("bmrKcal", BodyMeasurements.bmrKcal, m.bmrKcal)
        ext("inbodyScore", BodyMeasurements.inbodyScore, m.inbodyScore)
        ext("externalKey", BodyMeasurements.externalKey, m.externalKey)
        b[BodyMeasurements.measuredAt] = m.measuredAt
        b[BodyMeasurements.weightKg] = m.weightKg?.round(2)
        b[BodyMeasurements.bodyFatPct] = m.bodyFatPct?.round(1)
        b[BodyMeasurements.skeletalMuscleKg] = m.skeletalMuscleKg?.round(2)
        b[BodyMeasurements.sourceCol] = m.source ?: "MANUAL"
        b[BodyMeasurements.updatedAt] = at
        b[BodyMeasurements.deletedAt] = null
        b[BodyMeasurements.serverSeq] = ChangeSeq.next
    }
    val n = BodyMeasurements.update({ BodyMeasurements.id eq m.id }) { fill(it, true) }
    if (n == 0) BodyMeasurements.insert {
        it[BodyMeasurements.id] = m.id
        it[BodyMeasurements.userId] = userId
        fill(it, false)
    }
}

internal fun Transaction.softDeleteMeasurementRow(id: UUID, at: Instant) {
    BodyMeasurements.update({ BodyMeasurements.id eq id }) {
        it[deletedAt] = at
        it[updatedAt] = at
        it[serverSeq] = ChangeSeq.next
    }
}

internal fun org.jetbrains.exposed.sql.ResultRow.toMeasurement() = BodyMeasurement(
    id = this[BodyMeasurements.id],
    measuredAt = this[BodyMeasurements.measuredAt],
    weightKg = this[BodyMeasurements.weightKg]?.toDouble(),
    source = this[BodyMeasurements.sourceCol],
    importBatchId = this[BodyMeasurements.importBatchId],
    bodyFatPct = this[BodyMeasurements.bodyFatPct]?.toDouble(),
    skeletalMuscleKg = this[BodyMeasurements.skeletalMuscleKg]?.toDouble(),
    bodyFatMassKg = this[BodyMeasurements.bodyFatMassKg]?.toDouble(),
    leanBodyMassKg = this[BodyMeasurements.leanBodyMassKg]?.toDouble(),
    totalBodyWaterKg = this[BodyMeasurements.totalBodyWaterKg]?.toDouble(),
    proteinKg = this[BodyMeasurements.proteinKg]?.toDouble(),
    mineralKg = this[BodyMeasurements.mineralKg]?.toDouble(),
    boneMassKg = this[BodyMeasurements.boneMassKg]?.toDouble(),
    visceralFatLevel = this[BodyMeasurements.visceralFatLevel],
    bmrKcal = this[BodyMeasurements.bmrKcal],
    inbodyScore = this[BodyMeasurements.inbodyScore],
    externalKey = this[BodyMeasurements.externalKey],
)

fun Route.bodyRoutes(config: AppConfig) {
    bodyOcrRoutes()
    get("/body/measurements") {
        val uid = call.userId
        val from = call.request.queryParameters["from"]?.let { Times.parse(it, "from") }
        val to = call.request.queryParameters["to"]?.let { Times.parse(it, "to") }
        val list = dbQuery {
            BodyMeasurements.selectAll().where {
                var c = (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull()
                if (from != null) c = c and (BodyMeasurements.measuredAt greaterEq from)
                if (to != null) c = c and (BodyMeasurements.measuredAt lessEq to)
                c
            }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC, BodyMeasurements.id to SortOrder.DESC)
                .map { it.toMeasurement() }
        }
        call.respond(list)
    }

    post("/body/measurements") {
        val uid = call.userId
        // 확장 항목은 키가 없으면 기존 값 유지, null 이면 지움 — 그래서 원본 JSON 키를 같이 본다
        val raw = call.receive<kotlinx.serialization.json.JsonObject>()
        val m = checkMeasurement(
            try {
                com.fitlog.core.AppJson.decodeFromJsonElement(BodyMeasurement.serializer(), raw)
            } catch (e: IllegalArgumentException) {
                validation(e.message ?: "invalid body", "body")
            },
        )
        val absent = BODY_EXT_KEYS - raw.keys
        val saved = dbQuery {
            lockUser(uid)
            val existing = BodyMeasurements.selectAll().where { BodyMeasurements.id eq m.id }.singleOrNull()
            if (existing != null && existing[BodyMeasurements.userId] != uid) notFound("measurement not found")
            upsertMeasurementRow(uid, m, Times.now(), absent)
            BodyMeasurements.selectAll().where { BodyMeasurements.id eq m.id }.single().toMeasurement()
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    delete("/body/measurements/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            lockUser(uid)
            val row = BodyMeasurements.selectAll().where { BodyMeasurements.id eq id }.singleOrNull()
            if (row != null) {
                if (row[BodyMeasurements.userId] != uid) notFound("measurement not found")
                if (row[BodyMeasurements.deletedAt] == null) softDeleteMeasurementRow(id, Times.now())
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }
}
