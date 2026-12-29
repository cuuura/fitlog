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
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.math.abs
import kotlin.math.ln

// ---------------------------------------------------------------- 현재 1RM (body-strength.md 3절)

/** source: MEASURED(실측) | CALCULATED(환산) | ESTIMATED(기록 자동 추정) | INFERRED(다른 종목에서 유추) */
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

private const val LOOSE_MAX_REPS = 20

/**
 * 넓은 e1RM(contracts/v1.5/analysis-overview.md 1-3): 1~10회는 [ProgramEngine.estimateOneRm], 11~[LOOSE_MAX_REPS]회는 같은 식을 늘려 쓴 어림.
 * 무게가 없거나 0 이하, 횟수가 범위 밖이면 null. PR·증량 규칙에는 쓰지 않는다
 */
internal fun wideE1rm(formula: E1rmFormula, weightKg: Double?, reps: Int?): Double? {
    if (weightKg == null || reps == null || weightKg <= 0.0 || reps !in 1..LOOSE_MAX_REPS) return null
    if (reps <= 10) return ProgramEngine.estimateOneRm(formula, weightKg, reps)
    val v = when (formula) {
        E1rmFormula.EPLEY -> weightKg * (1 + reps / 30.0)
        E1rmFormula.BRZYCKI -> weightKg * 36.0 / (37 - reps)
        E1rmFormula.LOMBARDI -> weightKg * Math.pow(reps.toDouble(), 0.10)
    }
    return BigDecimal.valueOf(v).d2()
}

/**
 * 11~[LOOSE_MAX_REPS]회 세트로 어림한 1RM 중 가장 큰 것. 엔진의 estimateOneRm 은 10회까지만 인정하므로(engine.md 9절)
 * 증량 규칙·PR 에는 쓰지 않고, 본인 값이 달리 없을 때 현재 1RM 어림(신뢰도 LOW)에만 쓴다
 */
private fun looseEstimated(sets: List<com.fitlog.records.DoneSet>, formula: E1rmFormula): Pair<com.fitlog.records.DoneSet, Double>? =
    sets.filter { it.reps in 11..LOOSE_MAX_REPS && it.weightKg > 0 }.map { s -> s to wideE1rm(formula, s.weightKg, s.reps)!! }.minWithOrNull(compareByDescending<Pair<com.fitlog.records.DoneSet, Double>> { it.second }.thenBy { it.first.at }.thenBy { it.first.setId })

private fun BigDecimal.d2(): Double = setScale(2, RoundingMode.HALF_UP).toDouble()

/**
 * 종목 하나의 현재 1RM. 우선순위 실측 > 환산 > 최근 90일 기록 추정 > 다른 종목에서 유추(본인 기록이 없을 때만, [inferOneRm]).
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
    // 한 적은 있는데 위 조건(최근 90일·10회 이하)에 안 걸리는 기록도 시작 무게 제안에는 쓴다(신뢰도 LOW, 근거 세트 표시).
    // 1) 최근 90일의 11~20회 세트  2) 90일보다 오래됐으면 마지막으로 한 날 기준 90일 안의 세트(10회 이하 우선)
    looseEstimated(allSets.filter { it.at >= since }, formula)?.let { return estimated(it, null) }
    allSets.maxOfOrNull { it.at }?.let { last ->
        val window = allSets.filter { it.at >= last.minus(ESTIMATE_WINDOW_DAYS, ChronoUnit.DAYS) }
        (bestEstimated(window, formula) ?: looseEstimated(window, formula))?.let { return estimated(it, null) }
    }
    if (!allowInfer) return null
    return inferOneRm(uid, exerciseId, formula, now)
}

// ---------------------------------------------------------------- 다른 종목에서 유추 (contracts/v1.2/start-weight-inference.md)

/** 유추에 쓰는 두 종목의 비율 차이 한도(대상/원천이 1/4~4배) */
private const val MAX_INFER_SPREAD = 4.0

/** 유추의 원천이 될 수 있는 종목 한 줄과 그 본인 1RM */
private class InferenceSource(val row: ResultRow, val cur: CurrentOneRm) {
    val id: UUID get() = row[Exercises.id]
}

/** [ids] 중 1RM 측정값이나 완료 세트가 있는 종목. 종목마다 쿼리를 돌지 않고 한 번에 추린다 */
private fun idsWithOneRmData(uid: UUID, ids: Collection<UUID>): Set<UUID> {
    if (ids.isEmpty()) return emptySet()
    val measured = OneRmMeasurements.select(OneRmMeasurements.exerciseId).where {
        (OneRmMeasurements.userId eq uid) and (OneRmMeasurements.exerciseId inList ids.toList()) and OneRmMeasurements.deletedAt.isNull()
    }.mapNotNull { it[OneRmMeasurements.exerciseId] }
    return measured.toSet() + loadDoneSets(uid, ids).map { it.exerciseId }
}

/** [rows] 종목 중 본인 1RM(유추 제외)이 있는 것. 보조(ASSISTED) 종목은 currentOneRm 이 null 이라 빠진다 */
private fun Transaction.inferenceSources(uid: UUID, rows: List<ResultRow>, formula: E1rmFormula, now: Instant): List<InferenceSource> {
    val withData = idsWithOneRmData(uid, rows.map { it[Exercises.id] })
    return rows.filter { it[Exercises.id] in withData }.mapNotNull { r ->
        currentOneRm(uid, r[Exercises.id], formula, now, allowInfer = false)?.let { InferenceSource(r, it) }
    }
}

private fun visibleTo(uid: UUID) = Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))

/**
 * 본인 1RM 이 없는 종목의 유추 값. 기준 B·비율 rT 가 있으면 B × rT, B 에 값이 없으면 같은 기준의 형제 S × (rT / rS).
 * 기준이 없는 기본 종목(3대)은 자기를 기준으로 하는 종목 S 에서 S / rS. source=INFERRED, confidence=LOW
 */
private fun Transaction.inferOneRm(uid: UUID, exerciseId: UUID, formula: E1rmFormula, now: Instant): CurrentOneRm? {
    val target = Exercises.selectAll().where { Exercises.id eq exerciseId }.singleOrNull() ?: return null
    val base = target[Exercises.inferenceBaseExerciseId]
    val ratio = target[Exercises.inferenceRatio]
    fun inferred(sourceKg: Double, from: UUID, num: BigDecimal, den: BigDecimal) = CurrentOneRm(
        oneRmKg = BigDecimal.valueOf(sourceKg).multiply(num).divide(den, 2, RoundingMode.HALF_UP).toDouble(),
        source = "INFERRED", inferredFrom = from,
        inferenceRatio = num.divide(den, 3, RoundingMode.HALF_UP).toDouble(), confidence = "LOW",
    )
    // 형제(또는 3대를 기준으로 하는 종목) 중 하나: 주동근 같음 > 기구 종류 같음 > 최근 90일 값 > 비율이 1 에 가까움 > 값 날짜 최근 > id
    // (비율을 날짜보다 먼저 봐야 벤치가 체스트 프레스 머신이 아니라 며칠 뒤에 한 펙덱 플라이에서 나오지 않는다)
    // 비율 차이가 4배를 넘는 종목끼리는 작은 오차가 크게 불어나므로 자동 유추에 쓰지 않는다(직접 고르기로는 가능)
    fun dateOf(s: InferenceSource) = s.cur.measuredAt?.toString()?.take(10) ?: s.cur.basis?.date ?: ""
    val recentFrom = now.minus(90, ChronoUnit.DAYS).toString().take(10)
    fun pick(rows: List<ResultRow>, targetRatio: BigDecimal = BigDecimal.ONE): InferenceSource? = inferenceSources(uid, rows, formula, now).filter {
        val q = targetRatio.toDouble() / it.row[Exercises.inferenceRatio]!!.toDouble()
        q in (1.0 / MAX_INFER_SPREAD)..MAX_INFER_SPREAD
    }.minWithOrNull(
        compareByDescending<InferenceSource> { it.row[Exercises.primaryMuscle] == target[Exercises.primaryMuscle] }
            .thenByDescending { it.row[Exercises.type] == target[Exercises.type] }
            .thenByDescending { dateOf(it) >= recentFrom }
            .thenBy { abs(ln(targetRatio.toDouble() / it.row[Exercises.inferenceRatio]!!.toDouble())) }
            .thenByDescending { dateOf(it) }
            .thenBy { it.id.toString() },
    )
    if (base != null && ratio != null) {
        currentOneRm(uid, base, formula, now, allowInfer = false)?.let { return inferred(it.oneRmKg, base, ratio, BigDecimal.ONE) }
        val siblings = Exercises.selectAll().where {
            (Exercises.inferenceBaseExerciseId eq base) and (Exercises.id neq exerciseId) and visibleTo(uid)
        }.toList()
        val s = pick(siblings, ratio) ?: return null
        return inferred(s.cur.oneRmKg, s.id, ratio, s.row[Exercises.inferenceRatio]!!)
    }
    if (target[Exercises.ownerId] != null) return null
    val children = Exercises.selectAll().where { (Exercises.inferenceBaseExerciseId eq exerciseId) and visibleTo(uid) }.toList()
    val s = pick(children) ?: return null
    return inferred(s.cur.oneRmKg, s.id, BigDecimal.ONE, s.row[Exercises.inferenceRatio]!!)
}

// ---------------------------------------------------------------- 기준 종목 후보 (직접 고르기)

@Serializable
data class InferenceCandidate(
    val exerciseId: UUID,
    val oneRmKg: Double,
    /** MEASURED | CALCULATED | ESTIMATED */
    val oneRmSource: String,
    /** 대상 1RM ≈ 이 종목 1RM × 값. 비율표로 구할 수 있을 때만 */
    val suggestedRatio: Double? = null,
)

/** [exerciseId] 의 1RM 을 유추할 때 기준으로 쓸 수 있는 내 종목(본인 1RM 이 있는 것). 대상 종목이 안 보이면 404 */
internal fun Transaction.inferenceCandidates(uid: UUID, exerciseId: UUID): List<InferenceCandidate> {
    requireVisibleExercise(uid, exerciseId)
    val target = Exercises.selectAll().where { Exercises.id eq exerciseId }.single()
    val tBase = target[Exercises.inferenceBaseExerciseId]
    val tRatio = target[Exercises.inferenceRatio]
    val rows = Exercises.selectAll().where { (Exercises.id neq exerciseId) and visibleTo(uid) }.toList()
    fun suggested(s: ResultRow): Double? {
        val sBase = s[Exercises.inferenceBaseExerciseId]
        val sRatio = s[Exercises.inferenceRatio]
        val (num, den) = when {
            tBase == s[Exercises.id] && tRatio != null -> tRatio to BigDecimal.ONE
            sBase == exerciseId && sRatio != null -> BigDecimal.ONE to sRatio
            tBase != null && sBase == tBase && tRatio != null && sRatio != null -> tRatio to sRatio
            else -> return null
        }
        // 4배 넘게 벌어지는 비율은 제안하지 않는다(사용자가 직접 넣는다)
        return num.divide(den, 3, RoundingMode.HALF_UP).toDouble().takeIf { it in (1.0 / MAX_INFER_SPREAD)..MAX_INFER_SPREAD }
    }
    return inferenceSources(uid, rows, userFormula(uid), Times.now())
        .map { it to InferenceCandidate(it.id, it.cur.oneRmKg, it.cur.source, suggested(it.row)) }
        .sortedWith(
            compareByDescending<Pair<InferenceSource, InferenceCandidate>> { it.second.suggestedRatio != null }
                .thenByDescending { it.first.row[Exercises.primaryMuscle] == target[Exercises.primaryMuscle] }
                .thenByDescending { it.second.oneRmKg }
                .thenBy { it.first.id.toString() },
        )
        .map { it.second }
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
