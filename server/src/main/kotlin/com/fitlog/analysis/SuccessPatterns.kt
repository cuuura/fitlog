package com.fitlog.analysis

import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID

/*
 * v1.5 분석 8절: 성공 패턴. 목표(target_reps)가 있는 작업 세트의 성공률을 요일×종목, 쉰 날 수, 컨디션으로 나눈다.
 */

const val SUCCESS_DEFAULT_WEEKS = 26
const val SUCCESS_MIN_WEEKS = 4
const val SUCCESS_MAX_WEEKS = 52
internal const val SUCCESS_TOP_EXERCISES = 6
internal const val MIN_SAMPLES_CELL = 5
internal const val MIN_SAMPLES_BUCKET = 10
internal const val WEIGHT_TOLERANCE_KG = 0.01

@Serializable
data class SuccessTotal(val sets: Int, val successes: Int, val rate: Double? = null)

@Serializable
data class SuccessExercise(
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val sets: Int,
)

@Serializable
data class WeekdayCell(
    val weekday: Int,
    @Serializable(with = com.fitlog.core.UUIDSerializer::class) val exerciseId: UUID,
    val sets: Int,
    val successes: Int,
    val rate: Double,
)

@Serializable
data class SuccessBucket(val bucket: String, val sets: Int, val successes: Int, val rate: Double)

@Serializable
data class MinSamples(val cell: Int, val bucket: Int)

@Serializable
data class SuccessPatterns(
    val weeks: Int,
    val overall: SuccessTotal,
    val exercises: List<SuccessExercise>,
    val weekdayExercise: List<WeekdayCell>,
    val restDays: List<SuccessBucket>,
    val readiness: List<SuccessBucket>,
    val minSamples: MinSamples,
)

/** 목표가 있는 세트인가(드롭 세트 제외, 시간 세트는 targetReps 가 0 이라 제외) */
internal fun ASetRow.hasTarget(): Boolean = (targetReps ?: 0) > 0 && setType != "DROP"

/** 성공: 목표 횟수 이상이고, 목표 무게가 있으면 기록 무게가 목표 − 0.01 이상(보조 종목은 목표 + 0.01 이하) */
internal fun ASetRow.succeeded(): Boolean {
    if ((reps ?: 0) < (targetReps ?: 0)) return false
    val tw = targetWeightKg
    if (tw != null && tw > 0.0) {
        val w = weightKg ?: return false
        if (if (assisted) w > tw + WEIGHT_TOLERANCE_KG else w < tw - WEIGHT_TOLERANCE_KG) return false
    }
    return true
}

internal fun successTotal(sets: List<ASetRow>): SuccessTotal {
    val ok = sets.count { it.succeeded() }
    return SuccessTotal(sets.size, ok, if (sets.isEmpty()) null else r3(ok.toDouble() / sets.size))
}

internal fun restBucket(restDays: Long): String = when {
    restDays <= 0L -> "0"
    restDays == 1L -> "1"
    else -> "2PLUS"
}

internal fun readinessBucket(avg: Double): String = if (avg < 2.5) "LOW" else if (avg < 3.5) "MID" else "HIGH"

/** [sets] 는 이력 전체(직전 세션 날짜를 창 밖에서도 찾으려고), 창은 [weeks] */
internal fun successPatterns(sets: List<ASetRow>, nameOf: (UUID) -> String, today: LocalDate, weeks: Int): SuccessPatterns {
    val start = weekStarts(today, weeks).first()
    val sessionDates = sets.map { it.date }.distinct().sorted()
    val target = sets.filter { it.date >= start && it.date <= today && it.hasTarget() }

    val overall = successTotal(target)
    val topExercises = target.groupBy { it.exerciseId }.map { (id, list) -> SuccessExercise(id, nameOf(id), list.size) }
        .sortedWith(compareByDescending<SuccessExercise> { it.sets }.thenBy { it.nameKo }).take(SUCCESS_TOP_EXERCISES)
    val topIds = topExercises.map { it.exerciseId }.toSet()

    val cells = target.filter { it.exerciseId in topIds }.groupBy { it.date.dayOfWeek.value to it.exerciseId }
        .filter { it.value.size >= MIN_SAMPLES_CELL }
        .map { (k, list) ->
            val t = successTotal(list)
            WeekdayCell(k.first, k.second, t.sets, t.successes, t.rate!!)
        }.sortedWith(compareBy<WeekdayCell> { it.weekday }.thenBy { nameOf(it.exerciseId) })

    // 쉰 날 수: 직전 세션 날짜(전체 이력)와의 차이 − 1
    val rest = target.mapNotNull { s ->
        val idx = java.util.Collections.binarySearch(sessionDates, s.date)
        if (idx <= 0) null else restBucket(ChronoUnit.DAYS.between(sessionDates[idx - 1], s.date) - 1) to s
    }.groupBy({ it.first }, { it.second })
    val restBuckets = listOf("0", "1", "2PLUS").mapNotNull { b -> bucketOf(b, rest[b].orEmpty()) }

    val ready = target.filter { it.readiness != null }.groupBy { readinessBucket(it.readiness!!) }
    val readyBuckets = listOf("LOW", "MID", "HIGH").mapNotNull { b -> bucketOf(b, ready[b].orEmpty()) }

    return SuccessPatterns(weeks, overall, topExercises, cells, restBuckets, readyBuckets, MinSamples(MIN_SAMPLES_CELL, MIN_SAMPLES_BUCKET))
}

private fun bucketOf(name: String, list: List<ASetRow>): SuccessBucket? {
    if (list.size < MIN_SAMPLES_BUCKET) return null
    val t = successTotal(list)
    return SuccessBucket(name, t.sets, t.successes, t.rate!!)
}
