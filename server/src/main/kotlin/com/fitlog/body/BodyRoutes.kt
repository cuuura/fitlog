@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.body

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
)

private val SOURCES = setOf("MANUAL", "HEALTH_CONNECT", "HEALTHKIT", "OCR", "AI_JSON", "AI_MCP", "IMPORT")

internal const val WEIGHT_MIN = 20.0
internal const val WEIGHT_MAX = 300.0
internal const val BODY_FAT_MIN = 3.0
internal const val BODY_FAT_MAX = 60.0
internal const val MUSCLE_MIN = 10.0
internal const val MUSCLE_MAX = 80.0

private fun Double.round(scale: Int): BigDecimal = BigDecimal.valueOf(this).setScale(scale, RoundingMode.HALF_UP)

private fun checkRange(v: Double?, lo: Double, hi: Double, field: String) {
    if (v != null && (!v.isFinite() || v < lo || v > hi)) validation("$field must be between ${lo.toInt()} and ${hi.toInt()}", field)
}

/** 신체 수치 검증·정규화(체중·골격근량 둘째 자리, 체지방률 첫째 자리 반올림, source 기본 MANUAL). sync·가져오기도 같이 쓴다 */
internal fun checkMeasurement(m: BodyMeasurement): BodyMeasurement {
    checkRange(m.weightKg, WEIGHT_MIN, WEIGHT_MAX, "weightKg")
    checkRange(m.bodyFatPct, BODY_FAT_MIN, BODY_FAT_MAX, "bodyFatPct")
    checkRange(m.skeletalMuscleKg, MUSCLE_MIN, MUSCLE_MAX, "skeletalMuscleKg")
    if (m.weightKg == null && m.bodyFatPct == null && m.skeletalMuscleKg == null) {
        validation("at least one of weightKg, bodyFatPct, skeletalMuscleKg is required", "weightKg")
    }
    val src = m.source ?: "MANUAL"
    if (src !in SOURCES) validation("source must be one of $SOURCES", "source")
    return m.copy(
        weightKg = m.weightKg?.round(2)?.toDouble(),
        bodyFatPct = m.bodyFatPct?.round(1)?.toDouble(),
        skeletalMuscleKg = m.skeletalMuscleKg?.round(2)?.toDouble(),
        source = src,
    )
}

internal fun Transaction.upsertMeasurementRow(userId: UUID, m: BodyMeasurement, at: Instant) {
    fun fill(b: UpdateBuilder<*>) {
        b[BodyMeasurements.measuredAt] = m.measuredAt
        b[BodyMeasurements.weightKg] = m.weightKg?.round(2)
        b[BodyMeasurements.bodyFatPct] = m.bodyFatPct?.round(1)
        b[BodyMeasurements.skeletalMuscleKg] = m.skeletalMuscleKg?.round(2)
        b[BodyMeasurements.sourceCol] = m.source ?: "MANUAL"
        b[BodyMeasurements.updatedAt] = at
        b[BodyMeasurements.deletedAt] = null
        b[BodyMeasurements.serverSeq] = ChangeSeq.next
    }
    val n = BodyMeasurements.update({ BodyMeasurements.id eq m.id }) { fill(it) }
    if (n == 0) BodyMeasurements.insert {
        it[BodyMeasurements.id] = m.id
        it[BodyMeasurements.userId] = userId
        fill(it)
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
)

fun Route.bodyRoutes(config: AppConfig) {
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
        val m = checkMeasurement(call.receive<BodyMeasurement>())
        val saved = dbQuery {
            lockUser(uid)
            val existing = BodyMeasurements.selectAll().where { BodyMeasurements.id eq m.id }.singleOrNull()
            if (existing != null && existing[BodyMeasurements.userId] != uid) notFound("measurement not found")
            upsertMeasurementRow(uid, m, Times.now())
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
