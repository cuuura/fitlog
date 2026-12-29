package com.fitlog.analysis

import com.fitlog.core.BodyMeasurements
import com.fitlog.core.Exercises
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.exercise.WM_ASSISTED
import com.fitlog.exercise.effectiveWeightMeanings
import com.fitlog.records.userFormula
import com.fitlog.stats.anchorZone
import com.fitlog.stats.zoneOf
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID

/* v1.5 분석 DB 읽기 (순수 계산과 분리). 모든 함수는 트랜잭션 안에서 부른다 */

/** 한 요청의 공용 입력: 사용자 tz 기준 오늘, 설정 e1RM 식, 이력 세트 전체 */
internal class AnalysisCtx(
    val uid: UUID,
    val zone: ZoneId,
    val now: Instant,
    val formula: E1rmFormula,
    val sets: List<ASetRow>,
    private val names: Map<UUID, String>,
) {
    val today: LocalDate = LocalDate.ofInstant(now, zone)
    fun nameOf(id: UUID): String = names[id] ?: ""
}

internal fun intQuery(raw: String?, name: String): Int? = raw?.let { it.trim().toIntOrNull() ?: validation("$name must be an integer", name) }

internal fun checkRange(value: Int?, name: String, def: Int, min: Int, max: Int): Int {
    val v = value ?: def
    if (v !in min..max) validation("$name must be between $min and $max", name)
    return v
}

/** 이력(최근 1100일) 작업 세트. 삭제·워밍업·미완료 제외, reps>0 또는 duration>0 */
internal fun Transaction.loadSetRows(uid: UUID, since: Instant): List<ASetRow> {
    val join = WorkoutSets
        .join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
        .join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
        .join(Exercises, JoinType.INNER, SessionExercises.exerciseId, Exercises.id)
    val rows = join.selectAll().where {
        (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and (WorkoutSessions.startedAt greaterEq since) and
            SessionExercises.deletedAt.isNull() and WorkoutSets.deletedAt.isNull() and
            (WorkoutSets.isWarmup eq false) and WorkoutSets.completedAt.isNotNull()
    }.toList()
    val assisted = effectiveWeightMeanings(uid, rows.mapTo(HashSet()) { it[SessionExercises.exerciseId] })
        .filterValues { it == WM_ASSISTED }.keys
    return rows.mapNotNull {
        val reps = it[WorkoutSets.reps]
        val dur = it[WorkoutSets.durationSec]
        if ((reps ?: 0) <= 0 && (dur ?: 0) <= 0) return@mapNotNull null
        val started = it[WorkoutSessions.startedAt]
        val rpe = it[WorkoutSets.rpe]?.toDouble() ?: it[WorkoutSets.rir]?.let { rir -> 10.0 - rir }
        val ready = listOfNotNull(
            it[WorkoutSessions.readinessSleep], it[WorkoutSessions.readinessEnergy], it[WorkoutSessions.readinessSoreness],
        ).map { v -> v.toDouble() }.takeIf { l -> l.isNotEmpty() }?.average()
        ASetRow(
            sessionId = it[WorkoutSessions.id],
            date = started.atZone(zoneOf(it[WorkoutSessions.tz])).toLocalDate(),
            at = it[WorkoutSets.completedAt] ?: started,
            exerciseId = it[SessionExercises.exerciseId],
            type = it[Exercises.type],
            primary = it[Exercises.primaryMuscle],
            secondary = it[Exercises.secondaryMuscles],
            weightKg = it[WorkoutSets.weightKg]?.toDouble(),
            reps = reps,
            durationSec = dur,
            rpe = rpe,
            setType = it[WorkoutSets.setType],
            targetReps = it[WorkoutSets.targetReps],
            targetWeightKg = it[WorkoutSets.targetWeightKg]?.toDouble(),
            readiness = ready,
            instanceId = it[WorkoutSessions.programInstanceId],
            planSeq = it[WorkoutSessions.planSeq],
            assisted = it[SessionExercises.exerciseId] in assisted,
        )
    }
}

internal fun Transaction.exerciseNames(ids: Collection<UUID>): Map<UUID, String> {
    if (ids.isEmpty()) return emptyMap()
    return ids.toList().chunked(500).flatMap { chunk ->
        Exercises.selectAll().where { Exercises.id inList chunk }.map { it[Exercises.id] to it[Exercises.nameKo] }
    }.toMap()
}

internal fun Transaction.analysisCtx(uid: UUID, tzArg: String?, now: Instant = Times.now()): AnalysisCtx {
    val zone = anchorZone(uid, tzArg)
    val sets = loadSetRows(uid, now.minus(HISTORY_DAYS, ChronoUnit.DAYS))
    return AnalysisCtx(uid, zone, now, userFormula(uid), sets, exerciseNames(sets.map { it.exerciseId }.distinct()))
}

/** 체중 기록(날짜는 [zone] 기준). 최근 [days] 일 */
internal fun Transaction.loadWeights(ctx: AnalysisCtx, days: Long): List<Pair<LocalDate, Double>> {
    val since = ctx.now.minus(days, ChronoUnit.DAYS)
    return BodyMeasurements.selectAll().where {
        (BodyMeasurements.userId eq ctx.uid) and BodyMeasurements.deletedAt.isNull() and BodyMeasurements.weightKg.isNotNull() and
            (BodyMeasurements.measuredAt greaterEq since)
    }.orderBy(BodyMeasurements.measuredAt to SortOrder.ASC)
        .map { it[BodyMeasurements.measuredAt].atZone(ctx.zone).toLocalDate() to it[BodyMeasurements.weightKg]!!.toDouble() }
}

internal fun Transaction.latestBodyFatPct(uid: UUID): Double? =
    BodyMeasurements.selectAll().where {
        (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull() and BodyMeasurements.bodyFatPct.isNotNull()
    }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC).limit(1).singleOrNull()?.get(BodyMeasurements.bodyFatPct)?.toDouble()

/** v2.0: 분석 신체 수치에서 고를 수 있는 인바디 확장 항목 — 항목별 최신 값(값이 있는 항목만) */
internal fun Transaction.latestBodyExtras(uid: UUID): List<Pair<String, Double>> {
    fun <T : Any> latest(col: org.jetbrains.exposed.sql.Column<T?>): Double? =
        BodyMeasurements.select(col).where {
            (BodyMeasurements.userId eq uid) and BodyMeasurements.deletedAt.isNull() and col.isNotNull()
        }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC).limit(1).singleOrNull()?.get(col)?.let {
            (it as? Number)?.toDouble() ?: (it as java.math.BigDecimal).toDouble()
        }
    return listOfNotNull(
        latest(BodyMeasurements.bodyFatMassKg)?.let { "BODY_FAT_MASS_KG" to it },
        latest(BodyMeasurements.leanBodyMassKg)?.let { "LEAN_BODY_MASS_KG" to it },
        latest(BodyMeasurements.bmrKcal)?.let { "BMR_KCAL" to it },
        latest(BodyMeasurements.visceralFatLevel)?.let { "VISCERAL_FAT_LEVEL" to it },
    )
}
