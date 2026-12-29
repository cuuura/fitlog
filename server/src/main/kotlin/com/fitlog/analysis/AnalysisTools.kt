package com.fitlog.analysis

import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramSkips
import com.fitlog.core.ScheduledWorkouts
import com.fitlog.core.WorkoutSessions
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.SkipPolicy
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.plannedWorkouts
import com.fitlog.records.Big3
import com.fitlog.records.currentOneRm
import com.fitlog.recommend.AccessoryItem
import com.fitlog.recommend.accessoryRecommendations
import com.fitlog.scheduled.ScheduledItem
import com.fitlog.stats.zoneOf
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.time.LocalDate
import java.util.UUID

/* v1.5 분석: 순수 계산 결과를 DB 입력(1RM·추천·인스턴스·예정 운동)과 이어 주는 층 */

@Serializable
data class BalanceResult(val weeks: Int, val ratios: List<BalanceRatio>, val suggestions: List<AccessoryItem>)

internal const val BALANCE_SUGGESTION_POOL = 20
internal const val BALANCE_SUGGESTION_MAX = 5

internal fun Transaction.analysisPlateau(ctx: AnalysisCtx, weeks: Int): PlateauResult =
    plateauAnalysis(ctx.sets, ctx::nameOf, ctx.today, weeks, ctx.formula)

internal fun Transaction.analysisBalance(ctx: AnalysisCtx, weeks: Int): BalanceResult {
    val start = weekStarts(ctx.today, weeks).first()
    val window = ctx.sets.filter { it.date >= start && it.date <= ctx.today }
    fun cur(id: UUID) = currentOneRm(ctx.uid, id, ctx.formula, ctx.now, allowInfer = false)?.oneRmKg
    val ratios = balanceRatios(window, cur(Big3.SQUAT), cur(Big3.BENCH), cur(Big3.DEADLIFT), weeks)
    val lacking = ratios.filter { it.kind == "SETS" && it.status != "IN" && it.status != "NO_DATA" }.flatMap { it.lackingMuscles }.toSet()
    val suggestions = if (lacking.isEmpty()) emptyList()
    else accessoryRecommendations(ctx.uid, null, null, BALANCE_SUGGESTION_POOL).items.filter { it.muscle in lacking }.take(BALANCE_SUGGESTION_MAX)
    return BalanceResult(weeks, ratios, suggestions)
}

// ---------------------------------------------------------------- 프로그램 회고

internal fun Transaction.analysisProgramReview(ctx: AnalysisCtx, limit: Int): ProgramReview {
    val rows = ProgramInstances.selectAll().where { (ProgramInstances.userId eq ctx.uid) and ProgramInstances.deletedAt.isNull() }
        .orderBy(ProgramInstances.startDate to SortOrder.DESC, ProgramInstances.createdAt to SortOrder.DESC).limit(limit).toList()
    if (rows.isEmpty()) return ProgramReview(emptyList(), ReviewHighlights())
    val ids = rows.map { it[ProgramInstances.id] }

    class Sess(val instanceId: UUID, val planSeq: Int, val date: LocalDate)
    val sessions = WorkoutSessions.selectAll().where {
        (WorkoutSessions.userId eq ctx.uid) and (WorkoutSessions.programInstanceId inList ids) and WorkoutSessions.deletedAt.isNull() and
            WorkoutSessions.endedAt.isNotNull() and WorkoutSessions.planSeq.isNotNull()
    }.map {
        Sess(it[WorkoutSessions.programInstanceId]!!, it[WorkoutSessions.planSeq]!!, it[WorkoutSessions.startedAt].atZone(zoneOf(it[WorkoutSessions.tz])).toLocalDate())
    }.groupBy { it.instanceId }
    val skips = ProgramSkips.selectAll().where { ProgramSkips.instanceId inList ids }
        .map { Triple(it[ProgramSkips.instanceId], it[ProgramSkips.planSeq], it[ProgramSkips.skippedOn]) }.groupBy { it.first }

    val items = rows.map { r ->
        val id = r[ProgramInstances.id]
        val def = AppJson.decodeFromString<ProgramDefinition>(r[ProgramInstances.definition])
        val sess = sessions[id].orEmpty()
        val sk = skips[id].orEmpty()
        val input = ProgramInput(
            instanceId = id, programId = r[ProgramInstances.programId], name = def.name, status = r[ProgramInstances.status],
            startDate = r[ProgramInstances.startDate],
            finishedDate = r[ProgramInstances.finishedAt]?.atZone(zoneOf(r[ProgramInstances.tz]))?.toLocalDate(),
            daysPerWeek = daysPerWeekOf(def),
            completedSeqs = sess.map { it.planSeq }.toSet(),
            skippedSeqs = sk.map { it.second }.toSet(),
            lastActivity = (sess.map { it.date } + sk.map { it.third }).maxOrNull(),
        )
        reviewProgram(input, ctx.sets, ctx.today, ctx.formula, ctx.zone, ctx::nameOf)
    }
    return ProgramReview(items, reviewHighlights(items, ctx.sets, ctx::nameOf))
}

internal fun Transaction.countProgramInstances(uid: UUID): Int =
    ProgramInstances.selectAll().where { (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull() }.count().toInt()

// ---------------------------------------------------------------- 부위별 피로도 + 예정 충돌

private fun Transaction.primaryMuscles(ids: Collection<UUID>): Map<UUID, String> {
    if (ids.isEmpty()) return emptyMap()
    return Exercises.selectAll().where { Exercises.id inList ids.toList() }.associate { it[Exercises.id] to it[Exercises.primaryMuscle] }
}

private fun Transaction.scheduledConflicts(ctx: AnalysisCtx, model: FatigueModel): List<FatigueConflict> {
    val from = ctx.today
    val to = ctx.today.plusDays((CONFLICT_DAYS - 1).toLong())
    val rows = ScheduledWorkouts.selectAll().where {
        (ScheduledWorkouts.userId eq ctx.uid) and ScheduledWorkouts.deletedAt.isNull() and ScheduledWorkouts.skippedAt.isNull() and
            (ScheduledWorkouts.plannedDate greaterEq from) and (ScheduledWorkouts.plannedDate lessEq to)
    }.toList()
    if (rows.isEmpty()) return emptyList()
    val done = WorkoutSessions.selectAll().where {
        (WorkoutSessions.scheduledWorkoutId inList rows.map { it[ScheduledWorkouts.id] }) and WorkoutSessions.deletedAt.isNull()
    }.mapNotNull { it[WorkoutSessions.scheduledWorkoutId] }.toSet()
    val itemsOf = rows.filter { it[ScheduledWorkouts.id] !in done }.associateWith {
        runCatching { AppJson.decodeFromString(ListSerializer(ScheduledItem.serializer()), it[ScheduledWorkouts.items]) }.getOrDefault(emptyList())
    }
    val primary = primaryMuscles(itemsOf.values.flatten().map { it.exerciseId }.toSet())
    return itemsOf.mapNotNull { (r, items) ->
        val muscles = conflictMuscles(model, items.mapNotNull { primary[it.exerciseId] }, r[ScheduledWorkouts.plannedDate])
        if (muscles.isEmpty()) null
        else FatigueConflict("SCHEDULED", r[ScheduledWorkouts.id], null, r[ScheduledWorkouts.title], r[ScheduledWorkouts.plannedDate].toString(), false, muscles)
    }
}

private fun Transaction.programConflicts(ctx: AnalysisCtx, model: FatigueModel): List<FatigueConflict> {
    val rows = ProgramInstances.selectAll().where {
        (ProgramInstances.userId eq ctx.uid) and ProgramInstances.deletedAt.isNull() and (ProgramInstances.status eq "ACTIVE")
    }.toList()
    val out = ArrayList<FatigueConflict>()
    val last = ctx.today.plusDays((CONFLICT_DAYS - 1).toLong())
    for (row in rows) {
        val ic = InstanceCtx(row)
        val sessionDates = WorkoutSessions.selectAll().where {
            (WorkoutSessions.programInstanceId eq ic.id) and WorkoutSessions.deletedAt.isNull() and WorkoutSessions.endedAt.isNotNull() and
                WorkoutSessions.planSeq.isNotNull()
        }.map { it[WorkoutSessions.startedAt].atZone(zoneOf(ic.tz)).toLocalDate() }
        val skipDates = ProgramSkips.selectAll().where { ProgramSkips.instanceId eq ic.id }.map { it[ProgramSkips.skippedOn] }
        val anchor = (sessionDates + skipDates + listOfNotNull(ic.baseDate)).maxOrNull()
        val plan = runCatching { plannedWorkouts(ProgramEngine, ic, ic.state, CONFLICT_DAYS, anchor, feasibility = false) }.getOrDefault(emptyList())
        val candidates = ArrayList<Triple<com.fitlog.program.instance.PlannedWorkout, LocalDate, Boolean>>()
        plan.forEachIndexed { i, p ->
            val scheduled = p.scheduledDate?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
            if (ic.policy == SkipPolicy.FIXED_DATE && scheduled != null) {
                if (scheduled >= ctx.today && scheduled <= last) candidates += Triple(p, scheduled, false)
            } else if (i == 0) {
                candidates += Triple(p, ctx.today.plusDays(1), true)
            }
        }
        val primary = primaryMuscles(candidates.flatMap { c -> c.first.exercises.mapNotNull { it.exerciseId }.mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() } }.toSet())
        for ((p, date, estimated) in candidates) {
            val ids = p.exercises.mapNotNull { it.exerciseId }.mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }
            val muscles = conflictMuscles(model, ids.mapNotNull { primary[it] }, date)
            if (muscles.isNotEmpty()) out += FatigueConflict("PROGRAM", ic.id, p.planSeq, p.dayName, date.toString(), estimated, muscles)
        }
    }
    return out
}

internal fun Transaction.analysisMuscleFatigue(ctx: AnalysisCtx): MuscleFatigueResult {
    val model = buildFatigueModel(ctx.sets, ctx.formula, ctx.now, ctx.zone)
    val conflicts = (scheduledConflicts(ctx, model) + programConflicts(ctx, model))
        .sortedWith(compareBy<FatigueConflict> { it.date }.thenBy { if (it.source == "SCHEDULED") 0 else 1 }.thenBy { it.title })
    return MuscleFatigueResult(ctx.now, model.items(), conflicts, fatigueModelInfo())
}
