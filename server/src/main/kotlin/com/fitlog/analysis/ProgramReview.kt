package com.fitlog.analysis

import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.ProgramDefinition
import com.fitlog.records.Big3
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.math.ceil

/*
 * v1.5 분석 5절: 프로그램 회고. 인스턴스마다 출석·세트 성공률·3대 e1RM 변화·종료 피로도·가장 많이 실패한 종목. 순수 함수.
 */

const val REVIEW_DEFAULT_LIMIT = 20
const val REVIEW_MAX_LIMIT = 50
internal const val REVIEW_MIN_WEEKS_FOR_GAIN = 4
internal const val REVIEW_START_BEFORE_DAYS = 21L
internal const val REVIEW_START_AFTER_DAYS = 6L
internal const val REVIEW_END_SPAN_DAYS = 27L
internal const val REVIEW_MIN_TARGET_SETS = 6
internal const val REVIEW_LOW_ATTENDANCE = 0.7
internal const val REVIEW_FATIGUE_TOP = 3

@Serializable
data class Attendance(val completed: Int, val skipped: Int, val planned: Int, val rate: Double? = null)

@Serializable
data class Big3Change(val startKg: Double? = null, val endKg: Double? = null, val gainPerWeekKg: Double? = null)

@Serializable
data class EndFatigue(val score: Int, val level: String)

@Serializable
data class FailedExercise(
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val sets: Int,
    val successRate: Double,
)

@Serializable
data class ProgramReviewItem(
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val instanceId: UUID,
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val programId: UUID,
    val name: String,
    val status: String,
    val startDate: String,
    val endDate: String? = null,
    val weeks: Int,
    val attendance: Attendance,
    val setSuccess: SuccessTotal,
    val big3: Big3Change,
    val endFatigue: EndFatigue? = null,
    val mostFailedExercise: FailedExercise? = null,
)

@Serializable
data class GainHighlight(@Serializable(with = com.fitlog.core.UUIDSerializer::class) val instanceId: UUID, val gainPerWeekKg: Double)

@Serializable
data class ConsistentHighlight(@Serializable(with = com.fitlog.core.UUIDSerializer::class) val instanceId: UUID, val rate: Double)

@Serializable
data class ReviewHighlights(
    val bestGain: GainHighlight? = null,
    val mostConsistent: ConsistentHighlight? = null,
    val mostFailedExercise: FailedExercise? = null,
)

@Serializable
data class ProgramReview(val programs: List<ProgramReviewItem>, val highlights: ReviewHighlights)

/** DB 에서 읽은 인스턴스 요약(순수 함수 입력) */
internal class ProgramInput(
    val instanceId: UUID,
    val programId: UUID,
    val name: String,
    val status: String,
    val startDate: LocalDate,
    /** FINISHED 일 때 finishedAt 의 날짜 */
    val finishedDate: LocalDate?,
    val daysPerWeek: Double,
    val completedSeqs: Set<Int>,
    val skippedSeqs: Set<Int>,
    /** PAUSED 용: 마지막 세션·건너뛰기 날짜 */
    val lastActivity: LocalDate?,
)

/** 주당 날 수: phases 가 있으면 단계 days 수의 주 가중 평균, 없으면 days 수 */
internal fun daysPerWeekOf(def: ProgramDefinition): Double {
    val phases = def.phases
    if (phases.isNullOrEmpty()) return def.days.size.toDouble()
    val weeks = phases.sumOf { it.weeks }
    return if (weeks <= 0) def.days.size.toDouble() else phases.sumOf { it.days.size.toDouble() * it.weeks } / weeks
}

private fun bestInRange(sets: List<ASetRow>, exerciseId: UUID, from: LocalDate, to: LocalDate, formula: E1rmFormula): Double? =
    sets.filter { it.exerciseId == exerciseId && it.date >= from && it.date <= to }.mapNotNull { it.e1rm(formula) }.maxOrNull()

private fun big3Total(sets: List<ASetRow>, from: LocalDate, to: LocalDate, formula: E1rmFormula): Double? {
    val each = Big3.lifts.map { (_, id) -> bestInRange(sets, id, from, to, formula) }
    return if (each.any { it == null }) null else each.sumOf { it!! }
}

internal fun failedExercise(targetSets: List<ASetRow>, nameOf: (UUID) -> String): FailedExercise? =
    targetSets.groupBy { it.exerciseId }.filter { it.value.size >= REVIEW_MIN_TARGET_SETS }
        .map { (id, list) -> FailedExercise(id, nameOf(id), list.size, successTotal(list).rate!!) }
        .filter { it.successRate < 1.0 }
        .minWithOrNull(compareBy<FailedExercise> { it.successRate }.thenByDescending { it.sets }.thenBy { it.nameKo })

internal fun fatigueLevel(score: Int) = if (score >= 50) "HIGH" else if (score >= 30) "MODERATE" else "LOW"

/** [allSets] 는 사용자 전체 작업 세트(이력). 인스턴스 세트는 instanceId 로 고른다 */
internal fun reviewProgram(
    p: ProgramInput, allSets: List<ASetRow>, today: LocalDate, formula: E1rmFormula, zone: ZoneId, nameOf: (UUID) -> String,
): ProgramReviewItem {
    val own = allSets.filter { it.instanceId == p.instanceId }
    val endRef = when (p.status) {
        "FINISHED" -> p.finishedDate ?: p.lastActivity ?: p.startDate
        "ACTIVE" -> today
        else -> p.lastActivity ?: p.startDate
    }.let { if (it < p.startDate) p.startDate else it }
    val days = ChronoUnit.DAYS.between(p.startDate, endRef) + 1
    val weeks = maxOf(1, ceil(days / 7.0).toInt())

    val planned = Math.round(p.daysPerWeek * days / 7.0).toInt()
    val completed = p.completedSeqs.size
    val skipped = (p.skippedSeqs - p.completedSeqs).size
    val denom = maxOf(planned, completed + skipped)
    val attendance = Attendance(completed, skipped, planned, if (denom <= 0) null else r3(minOf(1.0, completed.toDouble() / denom)))

    val target = own.filter { it.hasTarget() }
    val big3 = run {
        val start = big3Total(allSets, p.startDate.minusDays(REVIEW_START_BEFORE_DAYS), p.startDate.plusDays(REVIEW_START_AFTER_DAYS), formula)
        val end = big3Total(allSets, endRef.minusDays(REVIEW_END_SPAN_DAYS), endRef, formula)
        val gain = if (start != null && end != null && days >= REVIEW_MIN_WEEKS_FOR_GAIN * 7) r2((end - start) / (days / 7.0)) else null
        Big3Change(start?.let(::r2), end?.let(::r2), gain)
    }
    val lastSet = own.maxByOrNull { it.at }
    val endFatigue = lastSet?.let {
        buildFatigueModel(allSets, formula, it.at, zone).topAverage(REVIEW_FATIGUE_TOP)
    }?.let { EndFatigue(it, fatigueLevel(it)) }

    return ProgramReviewItem(
        instanceId = p.instanceId, programId = p.programId, name = p.name, status = p.status, startDate = p.startDate.toString(),
        endDate = if (p.status == "FINISHED") (p.finishedDate ?: endRef).toString() else null,
        weeks = weeks, attendance = attendance, setSuccess = successTotal(target), big3 = big3,
        endFatigue = endFatigue, mostFailedExercise = failedExercise(target, nameOf),
    )
}

internal fun reviewHighlights(items: List<ProgramReviewItem>, allSets: List<ASetRow>, nameOf: (UUID) -> String): ReviewHighlights {
    val gain = items.filter { it.weeks >= REVIEW_MIN_WEEKS_FOR_GAIN && it.big3.gainPerWeekKg != null }
        .maxByOrNull { it.big3.gainPerWeekKg!! }?.let { GainHighlight(it.instanceId, it.big3.gainPerWeekKg!!) }
    val consistent = items.filter { it.weeks >= REVIEW_MIN_WEEKS_FOR_GAIN && it.attendance.rate != null }
        .maxByOrNull { it.attendance.rate!! }?.let { ConsistentHighlight(it.instanceId, it.attendance.rate!!) }
    val ids = items.map { it.instanceId }.toSet()
    val failed = failedExercise(allSets.filter { it.instanceId in ids && it.hasTarget() }, nameOf)
    return ReviewHighlights(gain, consistent, failed)
}
