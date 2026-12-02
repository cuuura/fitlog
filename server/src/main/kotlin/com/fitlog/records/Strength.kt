@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.records

import com.fitlog.core.AppConfig
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.Exercises
import com.fitlog.core.InstantSerializer
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.dbQuery
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.exercise.isAssisted
import com.fitlog.engine.Needs
import com.fitlog.engine.startPercent
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.WeightUnits
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.InstanceCtx
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID

// ---------------------------------------------------------------- 현재 1RM (body-strength.md 3절)

/** source: MEASURED(실측) | CALCULATED(환산) | ESTIMATED(기록 자동 추정) | INFERRED(3대에서 유추) */
@Serializable
data class CurrentOneRm(
    val oneRmKg: Double,
    val source: String,
    /** MEASURED·CALCULATED 만. 입력한 날짜 */
    val measuredAt: Instant? = null,
    /** INFERRED 만: 기준 종목 id 와 비율 */
    val inferredFrom: UUID? = null,
    val inferenceRatio: Double? = null,
    /** precision-stage3.md 2절: 기준 값(실측·환산 날짜, 추정 근거 세트 날짜)의 나이(일). 유추는 생략 */
    val ageDays: Int? = null,
    /** HIGH | MEDIUM | LOW */
    val confidence: String? = null,
    /** 최근 90일 최고 추정(있으면) */
    val recentEstimateKg: Double? = null,
    /** 모든 기간 최고 추정·실측 */
    val bestEverKg: Double? = null,
    /** source 가 ESTIMATED 일 때 근거 세트 */
    val basis: OneRmBasis? = null,
    val staleWarning: StaleOneRmWarning? = null,
)

@Serializable
data class OneRmBasis(val date: String, val weightKg: Double, val reps: Int)

@Serializable
data class StaleOneRmWarning(val code: String, val message: String)

const val STALE_ONE_RM = "STALE_ONE_RM"
private const val STALE_DAYS = 180L
private const val HIGH_DAYS = 90L
private const val ESTIMATE_FRESH_DAYS = 45L
private const val ESTIMATE_FRESH_MAX_REPS = 6
private const val STALE_RATIO = 0.9

private const val ESTIMATE_WINDOW_DAYS = 90L

private fun BigDecimal.d2(): Double = setScale(2, RoundingMode.HALF_UP).toDouble()

/**
 * 종목 하나의 현재 1RM. 우선순위 실측 > 환산 > 최근 90일 기록 추정 > 3대에서 유추(기준 종목이 있고 본인 기록이 없을 때만).
 * 단 실측·환산이 180일보다 오래됐고 최근 90일 추정이 있으면 그 추정을 쓴다(precision-stage3.md 2절).
 * 같은 종류 안에서는 최근 값. 없으면 null.
 */
internal fun Transaction.currentOneRm(
    uid: UUID, exerciseId: UUID, formula: E1rmFormula, now: Instant = Times.now(), allowInfer: Boolean = true,
): CurrentOneRm? {
    if (isAssisted(uid, exerciseId)) return null
    val rows = OneRmMeasurements.selectAll().where {
        (OneRmMeasurements.userId eq uid) and (OneRmMeasurements.exerciseId eq exerciseId) and OneRmMeasurements.deletedAt.isNull()
    }.orderBy(OneRmMeasurements.measuredAt to SortOrder.DESC, OneRmMeasurements.createdAt to SortOrder.DESC).toList()
    val measuredRow = rows.firstOrNull { it[OneRmMeasurements.method] == "TESTED" }
        ?: rows.firstOrNull { it[OneRmMeasurements.method] == "CALCULATED" }
    val allSets = loadDoneSets(uid, listOf(exerciseId))
    val since = now.minus(ESTIMATE_WINDOW_DAYS, ChronoUnit.DAYS)
    val recent = bestEstimated(allSets.filter { it.at >= since }, formula)
    val bestEstimate = bestEstimated(allSets, formula)?.second
    val bestEver = listOfNotNull(
        bestEstimate, rows.filter { it[OneRmMeasurements.method] in listOf("TESTED", "CALCULATED") }.maxOfOrNull { it[OneRmMeasurements.weightKg].d2() },
    ).maxOrNull()
    fun ageOf(at: Instant) = ChronoUnit.DAYS.between(at, now).coerceAtLeast(0).toInt()
    fun estimated(r: Pair<com.fitlog.records.DoneSet, Double>, warning: StaleOneRmWarning?): CurrentOneRm {
        val age = ageOf(r.first.at)
        val fresh = r.first.reps <= ESTIMATE_FRESH_MAX_REPS && age <= ESTIMATE_FRESH_DAYS
        return CurrentOneRm(
            r.second, "ESTIMATED", ageDays = age, confidence = if (fresh) "MEDIUM" else "LOW",
            recentEstimateKg = recent?.second, bestEverKg = bestEver,
            basis = OneRmBasis(r.first.at.toString().take(10), r.first.weightKg, r.first.reps), staleWarning = warning,
        )
    }
    if (measuredRow != null) {
        val kg = measuredRow[OneRmMeasurements.weightKg].d2()
        val at = measuredRow[OneRmMeasurements.measuredAt]
        val age = ageOf(at)
        val isTested = measuredRow[OneRmMeasurements.method] == "TESTED"
        val tooOld = age > STALE_DAYS
        val recentLow = recent != null && recent.second < kg * STALE_RATIO
        val warning = if (tooOld || recentLow) StaleOneRmWarning(
            STALE_ONE_RM,
            "${if (isTested) "실측" else "환산"} 1RM ${kg}kg 은 ${at.toString().take(10)}($age 일 전) 값입니다." +
                (recent?.let { " 최근 90일 기록으로는 약 ${it.second}kg(${it.first.at.toString().take(10)}). " } ?: " 최근 90일 기록이 없습니다. ") +
                "/ The ${if (isTested) "tested" else "calculated"} 1RM $kg kg is from ${at.toString().take(10)} ($age days ago)." +
                (recent?.let { " Recent logs suggest about ${it.second} kg." } ?: " No logs in the last 90 days."),
        ) else null
        if (tooOld && recent != null) return estimated(recent, warning)
        return CurrentOneRm(
            kg, if (isTested) "MEASURED" else "CALCULATED", at, ageDays = age,
            confidence = when { age <= HIGH_DAYS -> "HIGH"; age <= STALE_DAYS -> "MEDIUM"; else -> "LOW" },
            recentEstimateKg = recent?.second, bestEverKg = bestEver, staleWarning = warning,
        )
    }
    recent?.let { return estimated(it, null) }
    if (!allowInfer) return null
    val ex = Exercises.selectAll().where { Exercises.id eq exerciseId }.singleOrNull() ?: return null
    val base = ex[Exercises.inferenceBaseExerciseId] ?: return null
    val ratio = ex[Exercises.inferenceRatio] ?: return null
    val baseCur = currentOneRm(uid, base, formula, now, allowInfer = false) ?: return null
    return CurrentOneRm(
        oneRmKg = BigDecimal.valueOf(baseCur.oneRmKg).multiply(ratio).d2(),
        source = "INFERRED", inferredFrom = base, inferenceRatio = ratio.toDouble(), confidence = "LOW",
    )
}

// ---------------------------------------------------------------- 근력 요약 (4절)

@Serializable
data class StrengthLift(
    val key: String,
    val exerciseId: UUID,
    val oneRmKg: Double? = null,
    val source: String? = null,
    val measuredAt: Instant? = null,
    val ageDays: Int? = null,
    val confidence: String? = null,
    val recentEstimateKg: Double? = null,
    val bestEverKg: Double? = null,
    val basis: OneRmBasis? = null,
    val staleWarning: StaleOneRmWarning? = null,
)

@Serializable
data class StrengthSummary(
    val lifts: List<StrengthLift>,
    val totalKg: Double? = null,
    val totalIncludesEstimate: Boolean,
    val bodyweightKg: Double? = null,
    val bodyweightMultiple: Double? = null,
)

internal fun Transaction.latestBodyweightKg(uid: UUID): Double? =
    BodyMeasurements.selectAll().where {
        (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull() and BodyMeasurements.weightKg.isNotNull()
    }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC, BodyMeasurements.id to SortOrder.DESC)
        .limit(1).singleOrNull()?.get(BodyMeasurements.weightKg)?.toDouble()

internal fun Transaction.strengthSummary(uid: UUID): StrengthSummary {
    val formula = userFormula(uid)
    val now = Times.now()
    val cur = Big3.lifts.map { (key, id) -> key to id to currentOneRm(uid, id, formula, now, allowInfer = false) }
    val lifts = cur.map { (ki, c) ->
        StrengthLift(ki.first, ki.second, c?.oneRmKg, c?.source, c?.measuredAt, c?.ageDays, c?.confidence, c?.recentEstimateKg, c?.bestEverKg, c?.basis, c?.staleWarning)
    }
    val all = cur.all { it.second != null }
    val total = if (all) cur.fold(BigDecimal.ZERO) { a, (_, c) -> a.add(BigDecimal.valueOf(c!!.oneRmKg)) }.d2() else null
    val bw = latestBodyweightKg(uid)
    val multiple = if (total != null && bw != null && bw > 0) BigDecimal.valueOf(total).divide(BigDecimal.valueOf(bw), 2, RoundingMode.HALF_UP).toDouble() else null
    return StrengthSummary(
        lifts = lifts,
        totalKg = total,
        totalIncludesEstimate = cur.any { it.second?.source == "ESTIMATED" },
        bodyweightKg = bw,
        bodyweightMultiple = multiple,
    )
}

// ---------------------------------------------------------------- TM 제안 (4절)

@Serializable
data class TmSuggestion(
    val instanceId: UUID,
    val programName: String,
    val liftKey: String,
    val currentTmKg: Double,
    val suggestedTmKg: Double,
    val tmPercent: Double,
)

@Serializable
data class TmSuggestions(val oneRmKg: Double? = null, val suggestions: List<TmSuggestion>)

private fun roundTo(kg: Double, step: Double): Double {
    val s = BigDecimal.valueOf(if (step > 0) step else 2.5)
    return BigDecimal.valueOf(kg).divide(s, 0, RoundingMode.HALF_UP).multiply(s).d2()
}

/** 제안 무게를 유효 반올림 단위(max(프로그램 단위, 사용자 최소 원판))로 반올림. lb 종목은 lb 원판 기준 (contracts/v1.2/weight-unit.md) */
internal fun roundSuggestion(raw: Double, def: ProgramDefinition, lb: Boolean, minStepKg: Double, profile: com.fitlog.engine.WeightStepProfile? = null): Double {
    // 종목 중량 단계가 있으면 그 안에서 내림(prescription-guard.md 1-2). 작업 무게 값에만 넘긴다
    if (profile != null && raw > 0) return profile.floorValidKg(raw)
    val step = WeightUnits.effectiveStepKg(def, minStepKg)
    return if (lb) WeightUnits.roundWeightLb(raw, WeightUnits.lbFriendly(step), null, false) else roundTo(raw, step)
}

/**
 * 진행 중(ACTIVE·PAUSED) 인스턴스에서 TM 입력이 이 종목을 가리키는 키마다 한 줄. 지금 TM 과 같은 제안은 뺀다.
 * [oneRmKg] 가 없으면 현재 1RM(3절). 서버는 TM 을 바꾸지 않는다(수락은 PATCH adjust).
 */
internal fun Transaction.tmSuggestions(uid: UUID, exerciseId: UUID, oneRmKg: Double?): TmSuggestions {
    val oneRm = oneRmKg ?: currentOneRm(uid, exerciseId, userFormula(uid))?.oneRmKg
    if (oneRm == null) return TmSuggestions(null, emptyList())
    val exIdText = exerciseId.toString()
    val rows = ProgramInstances.selectAll().where {
        (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull() and (ProgramInstances.status inList listOf("ACTIVE", "PAUSED"))
    }.orderBy(ProgramInstances.createdAt to SortOrder.DESC, ProgramInstances.id to SortOrder.DESC).toList()
    val out = mutableListOf<TmSuggestion>()
    for (r in rows) {
        val ctx = InstanceCtx(r)
        val def = ctx.definition
        val settings = engineSettings(uid, def)
        val needs = ProgramEngine.requiredInputs(def)
        for ((key, need) in needs) {
            if (need != Needs.TM) continue
            if (def.lifts[key]?.exercise?.id?.lowercase() != exIdText) continue
            val current = ctx.state.tm[key] ?: continue
            val raw = BigDecimal.valueOf(oneRm).multiply(BigDecimal.valueOf(startPercent(def, key, Needs.TM, settings.e1rmFormula))).toDouble()
            val suggested = roundSuggestion(raw, def, exIdText in settings.lbExerciseIds, settings.minStepKg)
            if (BigDecimal.valueOf(suggested).compareTo(BigDecimal.valueOf(current).setScale(2, RoundingMode.HALF_UP)) == 0) continue
            out += TmSuggestion(ctx.id, def.name, key, current, suggested, startPercent(def, key, Needs.TM, settings.e1rmFormula))
        }
    }
    return TmSuggestions(oneRm, out)
}

/** A4 소유 (v1.0 body-strength). /v1 아래 상대 경로 */
fun Route.strengthRoutes(config: AppConfig) {
    get("/me/strength-summary") {
        val uid = call.userId
        call.respond(dbQuery { strengthSummary(uid) })
    }

    get("/program-instances/tm-suggestions") {
        val uid = call.userId
        val exerciseId = com.fitlog.core.Ids.parse(call.request.queryParameters["exerciseId"])
        val oneRm = call.request.queryParameters["oneRmKg"]?.let {
            val v = it.toDoubleOrNull()
            if (v == null || !v.isFinite() || v < ONE_RM_MIN_KG || v > ONE_RM_MAX_KG) validation("oneRmKg must be between 1 and 500", "oneRmKg")
            v
        }
        call.respond(dbQuery {
            requireVisibleExercise(uid, exerciseId)
            tmSuggestions(uid, exerciseId, oneRm)
        })
    }
}
