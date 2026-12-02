package com.fitlog.body

import com.fitlog.core.BodyMeasurements
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.ResultRow
import java.math.BigDecimal
import java.math.RoundingMode

/** v2.0 인바디 확장 항목 묶음. import 묶음·MCP 처럼 평평한 DTO 를 거치지 않는 곳에서 한꺼번에 나른다 */
internal data class BodyExt(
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
) {
    /** 값(externalKey 제외)이 하나라도 있는가 — 측정 기록 성립 조건 */
    fun hasValue() = listOf(bodyFatMassKg, leanBodyMassKg, totalBodyWaterKg, proteinKg, mineralKg, boneMassKg, visceralFatLevel, bmrKcal, inbodyScore)
        .any { it != null }

    /** 저장된 행과 같은 값인가(import 멱등 판정용, 소수 둘째 자리 기준) */
    fun sameAs(r: ResultRow): Boolean {
        fun d(a: Double?, c: BigDecimal?): Boolean {
            val x = a?.let { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP) }
            return if (x == null || c == null) x == c else x.compareTo(c) == 0
        }
        return d(bodyFatMassKg, r[BodyMeasurements.bodyFatMassKg]) && d(leanBodyMassKg, r[BodyMeasurements.leanBodyMassKg]) &&
            d(totalBodyWaterKg, r[BodyMeasurements.totalBodyWaterKg]) && d(proteinKg, r[BodyMeasurements.proteinKg]) &&
            d(mineralKg, r[BodyMeasurements.mineralKg]) && d(boneMassKg, r[BodyMeasurements.boneMassKg]) &&
            visceralFatLevel == r[BodyMeasurements.visceralFatLevel] && bmrKcal == r[BodyMeasurements.bmrKcal] &&
            inbodyScore == r[BodyMeasurements.inbodyScore] && externalKey == r[BodyMeasurements.externalKey]
    }
}

internal fun BodyMeasurement.withExt(e: BodyExt) = copy(
    bodyFatMassKg = e.bodyFatMassKg, leanBodyMassKg = e.leanBodyMassKg, totalBodyWaterKg = e.totalBodyWaterKg,
    proteinKg = e.proteinKg, mineralKg = e.mineralKg, boneMassKg = e.boneMassKg,
    visceralFatLevel = e.visceralFatLevel, bmrKcal = e.bmrKcal, inbodyScore = e.inbodyScore, externalKey = e.externalKey,
)

/** 행의 확장 항목 중 값이 있는 것만 JSON 에 넣는다(MCP 응답·충돌 요약 공용) */
internal fun JsonObjectBuilder.putBodyExt(r: ResultRow) {
    r[BodyMeasurements.bodyFatMassKg]?.let { put("bodyFatMassKg", it.toDouble()) }
    r[BodyMeasurements.leanBodyMassKg]?.let { put("leanBodyMassKg", it.toDouble()) }
    r[BodyMeasurements.totalBodyWaterKg]?.let { put("totalBodyWaterKg", it.toDouble()) }
    r[BodyMeasurements.proteinKg]?.let { put("proteinKg", it.toDouble()) }
    r[BodyMeasurements.mineralKg]?.let { put("mineralKg", it.toDouble()) }
    r[BodyMeasurements.boneMassKg]?.let { put("boneMassKg", it.toDouble()) }
    r[BodyMeasurements.visceralFatLevel]?.let { put("visceralFatLevel", it) }
    r[BodyMeasurements.bmrKcal]?.let { put("bmrKcal", it) }
    r[BodyMeasurements.inbodyScore]?.let { put("inbodyScore", it) }
    r[BodyMeasurements.externalKey]?.let { put("externalKey", it) }
}
