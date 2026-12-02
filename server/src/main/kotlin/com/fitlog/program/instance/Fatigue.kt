package com.fitlog.program.instance

import com.fitlog.core.DeloadDecisions
import com.fitlog.core.Ids
import com.fitlog.core.SessionExercises
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.lockUser
import com.fitlog.core.validation
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.Rule
import com.fitlog.engine.WeightUnit
import com.fitlog.engine.WeightUnits
import com.fitlog.stats.ASession
import com.fitlog.stats.ASet
import com.fitlog.stats.loadAnalysisSets
import com.fitlog.stats.loadBodyWeights
import com.fitlog.stats.volumeKg
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Duration
import java.time.Instant
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt

/*
 * v1.1 피로도·디로드 (contracts/v1.1/analysis.md 2절).
 * 신호는 그 인스턴스에 속한 끝난 세션만 본다. "지금"은 InstanceClock(테스트에서 고정 가능).
 */

@Serializable
data class FatigueReason(val code: String, val text: String)

@Serializable
data class Fatigue(
    val score: Int,
    val level: String,
    val recommendDeload: Boolean,
    val deloadPercent: Double,
    val reasons: List<FatigueReason>,
    val suppressed: Boolean,
)

@Serializable
data class DeloadRequest(val planSeq: Int, val accept: Boolean)

@Serializable
data class DeloadResponse(val workout: PlannedWorkout)

internal const val DEFAULT_DELOAD_PERCENT = 0.1
internal const val FATIGUE_SUPPRESS_DAYS = 7L

private fun Rule.deloadPercentOrNull(): Double? = when (this) {
    is Rule.Linear -> deloadPercent
    is Rule.AmrapTable -> deloadPercent
    is Rule.Cycle -> deloadPercent
    is Rule.Stages -> deloadPercent
    is Rule.Double -> deloadPercent
    is Rule.Custom, is Rule.Ladder, Rule.NoRule -> null
}

/** 정의의 규칙 deloadPercent 중 본운동 키(진행 규칙 순서) 첫 값, 없으면 0.1 */
internal fun deloadPercentOf(def: ProgramDefinition): Double =
    def.progression.values.firstNotNullOfOrNull { it.deloadPercentOrNull() } ?: DEFAULT_DELOAD_PERCENT

/** 쿼리의 컨디션(1~5, 선택). 값이 하나도 없으면 null. 잘못된 값은 400 */
internal fun parseReadinessQuery(sleep: String?, energy: String?, soreness: String?): List<Int>? {
    fun one(name: String, v: String?): Int? {
        if (v == null) return null
        val n = v.toIntOrNull()
        if (n == null || n !in 1..5) validation("$name must be an integer between 1 and 5", name)
        return n
    }
    val xs = listOfNotNull(one("sleep", sleep), one("energy", energy), one("soreness", soreness))
    return xs.ifEmpty { null }
}

private const val WEEK_SEC = 7L * 24 * 3600

private class RpeSet(val sessionId: UUID, val rpe: Double)

private fun Transaction.loadWorkingRpe(sessionIds: Collection<UUID>): List<RpeSet> {
    if (sessionIds.isEmpty()) return emptyList()
    val join = WorkoutSets.join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
    return join.selectAll().where {
        (SessionExercises.sessionId inList sessionIds.toList()) and SessionExercises.deletedAt.isNull() and
            (SessionExercises.accessory eq false) and WorkoutSets.deletedAt.isNull() and
            (WorkoutSets.isWarmup eq false) and WorkoutSets.completedAt.isNotNull()
    }.mapNotNull {
        val v = it[WorkoutSets.rpe]?.toDouble() ?: it[WorkoutSets.rir]?.let { rir -> 10.0 - rir } ?: return@mapNotNull null
        RpeSet(it[SessionExercises.sessionId], v)
    }
}

/** GET /v1/program-instances/{id}/fatigue. 호출자는 dbQuery 안에서 부른다 */
internal fun Transaction.computeFatigue(uid: UUID, id: UUID, readiness: List<Int>?): Fatigue {
    lockUser(uid)
    val ctx = InstanceCtx(ownInstance(uid, id))
    val now = InstanceClock.clock.instant()

    val sessions = WorkoutSessions.selectAll().where {
        (WorkoutSessions.programInstanceId eq id) and (WorkoutSessions.userId eq uid) and
            WorkoutSessions.endedAt.isNotNull() and WorkoutSessions.deletedAt.isNull()
    }.map { ASession(it[WorkoutSessions.id], it[WorkoutSessions.startedAt], it[WorkoutSessions.endedAt], it[WorkoutSessions.tz]) }
        .filter { !it.startedAt.isAfter(now) }
        .sortedWith(compareBy<ASession> { it.startedAt }.thenBy { it.id })
    val sets = loadAnalysisSets(sessions.map { it.id })
    val reasons = ArrayList<Pair<Int, FatigueReason>>()

    // ---- VOLUME_SPIKE: 최근 7일 볼륨 ÷ 그 전 28일 주평균(전 4주 중 기록 있는 주가 2주 이상일 때)
    val bw = loadBodyWeights(uid)
    val byId = sessions.associateBy { it.id }
    val volBySession = HashMap<UUID, Double>()
    for (s in sets) volBySession.merge(s.sessionId, s.volumeKg(bw.at(byId.getValue(s.sessionId).startedAt)), Double::plus)
    val recentFrom = now.minusSeconds(WEEK_SEC)
    var recentVol = 0.0
    val priorWeeks = DoubleArray(4)
    for (s in sessions) {
        val v = volBySession[s.id] ?: continue
        if (!s.startedAt.isBefore(recentFrom)) { recentVol += v; continue }
        val k = Duration.between(s.startedAt, recentFrom).seconds / WEEK_SEC
        if (k in 0..3) priorWeeks[k.toInt()] += v
    }
    val activeWeeks = priorWeeks.count { it > 0.0 }
    if (activeWeeks >= 2) {
        val avg = priorWeeks.sum() / 4.0
        if (avg > 0.0) {
            val ratio = recentVol / avg
            val pts = if (ratio >= 1.5) 30 else if (ratio >= 1.3) 20 else 0
            if (pts > 0) reasons += pts to FatigueReason("VOLUME_SPIKE", "최근 7일 볼륨이 평소보다 ${((ratio - 1.0) * 100).roundToInt()}% 많아요")
        }
    }

    // ---- REPS_DROP: 최근 2회차에서 같은 무게 횟수가 직전보다 2회 이상 준 종목이 2개 이상
    val recentIds = sessions.takeLast(2).map { it.id }
    if (recentIds.isNotEmpty()) {
        val order = sessions.map { it.id }
        val setsBySession = sets.filter { (it.weightKg ?: 0.0) > 0.0 && it.reps != null }.groupBy { it.sessionId }
        val dropped = HashSet<UUID>()
        for (rid in recentIds) {
            val ri = order.indexOf(rid)
            val cur = setsBySession[rid].orEmpty().groupBy { it.exerciseId }
            for ((ex, list) in cur) {
                if (ex in dropped) continue
                for (w in list.map { it.weightKg!! }.distinct()) {
                    val curReps = list.filter { abs(it.weightKg!! - w) <= 0.01 }.maxOf { it.reps!! }
                    val prev = (ri - 1 downTo 0).firstNotNullOfOrNull { pi ->
                        setsBySession[order[pi]].orEmpty().filter { it.exerciseId == ex && abs(it.weightKg!! - w) <= 0.01 }
                            .maxOfOrNull { it.reps!! }
                    } ?: continue
                    if (prev - curReps >= 2) { dropped += ex; break }
                }
            }
        }
        if (dropped.size >= 2) reasons += 20 to FatigueReason("REPS_DROP", "같은 무게에서 횟수가 줄어든 종목이 ${dropped.size}개예요")
    }

    // ---- FAIL_STREAK: state.failStreak 최댓값
    val maxFail = ctx.state.failStreak.values.maxOrNull() ?: 0
    if (maxFail >= 2) reasons += (if (maxFail >= 3) 30 else 20) to FatigueReason("FAIL_STREAK", "같은 종목에서 연속 실패가 ${maxFail}회 쌓였어요")

    // ---- RPE_RISE: 최근 2회차 본운동 작업 세트 평균 RPE − 그 전 4회차 평균 (양쪽 각 3세트 이상)
    if (sessions.size >= 3) {
        val recent2 = sessions.takeLast(2).map { it.id }.toSet()
        val prior4 = sessions.dropLast(2).takeLast(4).map { it.id }.toSet()
        val rpes = loadWorkingRpe(recent2 + prior4)
        val a = rpes.filter { it.sessionId in recent2 }.map { it.rpe }
        val b = rpes.filter { it.sessionId in prior4 }.map { it.rpe }
        if (a.size >= 3 && b.size >= 3) {
            val diff = a.average() - b.average()
            if (diff >= 1.0 - 1e-9) {
                reasons += 15 to FatigueReason("RPE_RISE", "최근 운동의 체감 강도(RPE)가 평소보다 ${BigDecimal(diff).setScale(1, RoundingMode.HALF_UP)} 높아요")
            }
        }
    }

    // ---- LOW_READINESS: 오늘 컨디션 평균
    if (readiness != null) {
        val avg = readiness.average()
        val pts = if (avg <= 2.0) 20 else if (avg <= 2.5) 10 else 0
        if (pts > 0) reasons += pts to FatigueReason("LOW_READINESS", "오늘 컨디션이 낮아요(평균 ${BigDecimal(avg).setScale(1, RoundingMode.HALF_UP)}/5)")
    }

    val score = reasons.sumOf { it.first }.coerceAtMost(100)
    val level = if (score >= 50) "HIGH" else if (score >= 30) "MODERATE" else "LOW"
    val since = now.minusSeconds(FATIGUE_SUPPRESS_DAYS * 24 * 3600)
    val suppressed = DeloadDecisions.selectAll().where {
        (DeloadDecisions.instanceId eq id) and (DeloadDecisions.createdAt greaterEq since)
    }.any()
    return Fatigue(
        score = score, level = level, recommendDeload = level == "HIGH" && !suppressed,
        deloadPercent = deloadPercentOf(ctx.definition), reasons = reasons.map { it.second }, suppressed = suppressed,
    )
}

/**
 * POST /v1/program-instances/{id}/deload-today. planSeq 는 다음 회차여야 한다.
 * 수락이면 그 회차 계획(작업 세트 무게 × (1 − percent), 워밍업 제외)을, 거절이면 null.
 */
internal fun Transaction.deloadToday(engine: ProgramCalculator, uid: UUID, id: UUID, planSeq: Int, accept: Boolean): PlannedWorkout? {
    lockUser(uid)
    val row = ownInstance(uid, id)
    if (row[com.fitlog.core.ProgramInstances.status] == "FINISHED") conflict("instance is finished")
    val res = replayInstance(engine, row)
    if (planSeq != res.state.seq + 1) conflict("planSeq must be ${res.state.seq + 1}", "planSeq")
    val ctx = InstanceCtx(loadInstanceRow(uid, id)!!)
    val percent = deloadPercentOf(ctx.definition)
    val now = InstanceClock.clock.instant()
    val n = DeloadDecisions.update({ (DeloadDecisions.instanceId eq id) and (DeloadDecisions.planSeq eq planSeq) }) {
        it[accepted] = accept
        it[DeloadDecisions.percent] = BigDecimal.valueOf(percent).setScale(3, RoundingMode.HALF_UP)
        it[createdAt] = now
    }
    if (n == 0) DeloadDecisions.insert {
        it[DeloadDecisions.id] = Ids.newId()
        it[userId] = uid
        it[instanceId] = id
        it[DeloadDecisions.planSeq] = planSeq
        it[accepted] = accept
        it[DeloadDecisions.percent] = BigDecimal.valueOf(percent).setScale(3, RoundingMode.HALF_UP)
        it[createdAt] = now
    }
    if (!accept) return null
    val plan = plannedWorkouts(engine, ctx, res.state, 1, res.lastEventDate).firstOrNull() ?: conflict("no planned workout")
    return deloaded(engine, uid, ctx.definition, plan, percent)
}

/** 계획의 작업 세트 무게를 (1 − percent) 배 하고 기존 반올림(단위·바벨 하한 포함)을 적용한다. 워밍업·무게 없는 세트는 그대로 */
private fun Transaction.deloaded(engine: ProgramCalculator, uid: UUID, def: ProgramDefinition, plan: PlannedWorkout, percent: Double): PlannedWorkout {
    val settings = engineSettings(uid, def)
    val step = WeightUnits.effectiveStepKg(def, settings.minStepKg)
    return plan.copy(exercises = annotatePlates(plan.exercises.map { ex ->
        val barbell = ex.exerciseId in settings.barbellExerciseIds
        val unit = if (ex.exerciseId in settings.lbExerciseIds) WeightUnit.LB else WeightUnit.KG
        val st = if (unit == WeightUnit.LB) WeightUnits.lbFriendly(step) else step
        val bar = if (unit == WeightUnit.LB) WeightUnits.lbFriendly(def.barKg) else def.barKg
        val profile = ex.exerciseId?.let { settings.weightSteps[it] }
        // 보조(ASSISTED) 종목은 디로드가 보조 증가(× (1 + percent))이고 반올림은 위로(precision-stage3.md 1-2)
        val assisted = ex.exerciseId != null && ex.exerciseId in settings.assistedExerciseIds
        val factor = if (assisted) 1.0 + percent else 1.0 - percent
        ex.copy(sets = ex.sets.map { s ->
            val w = s.targetWeightKg
            if (s.isWarmup || w == null || w <= 0.0) s
            else if (profile != null) {
                // 종목 중량 단계 프로필이 있으면 바꾼 값에서 프로필 안으로 내림(보조는 올림, 바벨 하한 없음)
                val raw = w * factor
                val v = if (assisted) profile.ceilValidKg(raw) else profile.floorValidKg(raw)
                val changed = kotlin.math.abs(raw - v) > 0.004 && profile.usesList(raw)
                val src = ex.exerciseId?.let { settings.weightStepSources[it] }
                s.copy(
                    targetWeightKg = v,
                    rawWeightKg = if (changed) BigDecimal.valueOf(raw).setScale(2, RoundingMode.HALF_UP).toDouble() else null,
                    stepSource = if (changed) src?.kind else null,
                    stepLabel = if (changed) src?.label() else null,
                )
            }
            else if (assisted) s.copy(targetWeightKg = com.fitlog.engine.ProgramEngine.roundWeightCeil(w * factor, st, bar, barbell, unit))
            else s.copy(targetWeightKg = engine.roundWeight(w * factor, st, bar, barbell, unit))
        })
    }, settings))
}
