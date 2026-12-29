package com.fitlog.analysis

import com.fitlog.core.ApiException
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.records.requireVisibleExercise
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.Op
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Table
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.javatime.timestamp
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

/* v1.5 분석 6절: 목표 저장(V15 analysis_goal). 7절 예측의 입력 */

/** V15 테이블. 이 패키지가 소유한다(공용 Tables.kt 는 건드리지 않음) */
internal object AnalysisGoalsTable : Table("analysis_goal") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val type = text("type")
    val exerciseId = uuid("exercise_id").nullable()
    val targetKg = decimal("target_kg", 6, 2)
    val startKg = decimal("start_kg", 6, 2).nullable()
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    override val primaryKey = PrimaryKey(id)
}

internal const val MAX_GOALS = 20
internal val GOAL_TYPES = setOf("EXERCISE", "BIG3_TOTAL", "BODY_WEIGHT")

@Serializable
data class Goal(
    val key: String,
    val type: String,
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID? = null,
    val nameKo: String? = null,
    val targetKg: Double,
    val startKg: Double? = null,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant,
)

@Serializable
data class GoalList(val goals: List<Goal>)

@Serializable
data class GoalForecasts(val goals: List<GoalForecast>)

@Serializable
data class GoalInput(val type: String, val exerciseId: String? = null, val targetKg: Double)

internal fun goalKey(type: String, exerciseId: UUID?): String = if (type == "EXERCISE") "EXERCISE:$exerciseId" else type

private fun targetRange(type: String): ClosedFloatingPointRange<Double> = if (type == "BODY_WEIGHT") 20.0..400.0 else 1.0..1500.0

private fun ownGoal(uid: UUID, type: String, exerciseId: UUID?): Op<Boolean> =
    (AnalysisGoalsTable.userId eq uid) and (AnalysisGoalsTable.type eq type) and
        (if (exerciseId == null) AnalysisGoalsTable.exerciseId.isNull() else (AnalysisGoalsTable.exerciseId eq exerciseId))

private fun kg(d: Double): BigDecimal = BigDecimal.valueOf(d).setScale(2, RoundingMode.HALF_UP)

private fun ResultRow.toGoal(names: Map<UUID, String>) = Goal(
    key = goalKey(this[AnalysisGoalsTable.type], this[AnalysisGoalsTable.exerciseId]),
    type = this[AnalysisGoalsTable.type],
    exerciseId = this[AnalysisGoalsTable.exerciseId],
    nameKo = this[AnalysisGoalsTable.exerciseId]?.let { names[it] },
    targetKg = this[AnalysisGoalsTable.targetKg].toDouble(),
    startKg = this[AnalysisGoalsTable.startKg]?.toDouble(),
    createdAt = this[AnalysisGoalsTable.createdAt],
    updatedAt = this[AnalysisGoalsTable.updatedAt],
)

internal fun Transaction.loadGoals(uid: UUID, includeBody: Boolean = true): List<Goal> {
    val rows = AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.userId eq uid }
        .orderBy(AnalysisGoalsTable.createdAt to SortOrder.ASC, AnalysisGoalsTable.id to SortOrder.ASC).toList()
        .filter { includeBody || it[AnalysisGoalsTable.type] != "BODY_WEIGHT" }
    val names = exerciseNames(rows.mapNotNull { it[AnalysisGoalsTable.exerciseId] })
    return rows.map { it.toGoal(names) }
}

private fun parseGoalTarget(type: String?, exerciseIdArg: String?): Pair<String, UUID?> {
    if (type == null || type !in GOAL_TYPES) validation("type must be one of ${GOAL_TYPES.joinToString(", ")}", "type")
    if (type == "EXERCISE") {
        if (exerciseIdArg.isNullOrBlank()) validation("exerciseId is required for EXERCISE", "exerciseId")
        return type to Ids.parse(exerciseIdArg, "exerciseId")
    }
    if (!exerciseIdArg.isNullOrBlank()) validation("exerciseId is only for EXERCISE goals", "exerciseId")
    return type to null
}

/** PUT: 같은 (type, exerciseId) 가 있으면 덮어쓰고 startKg 를 새로 잡는다 */
internal fun Transaction.saveGoal(ctx: AnalysisCtx, input: GoalInput): Goal {
    val (type, exerciseId) = parseGoalTarget(input.type, input.exerciseId)
    val target = input.targetKg
    if (!target.isFinite() || target !in targetRange(type)) {
        validation("targetKg must be between ${targetRange(type).start} and ${targetRange(type).endInclusive}", "targetKg")
    }
    lockUser(ctx.uid)
    if (exerciseId != null) requireVisibleExercise(ctx.uid, exerciseId)
    val exists = AnalysisGoalsTable.selectAll().where { ownGoal(ctx.uid, type, exerciseId) }.any()
    if (!exists && AnalysisGoalsTable.selectAll().where { AnalysisGoalsTable.userId eq ctx.uid }.count() >= MAX_GOALS) {
        throw ApiException(ErrorCode.VALIDATION_FAILED, "at most $MAX_GOALS goals per user", "goals")
    }
    val spec = GoalSpec(goalKey(type, exerciseId), type, exerciseId, null, target, null)
    val start = forecastGoal(spec, goalSeries(spec, ctx.sets, loadWeights(ctx, WEIGHT_LOOKBACK_DAYS), ctx.today, ctx.formula), emptySet(), ctx.today).currentKg
    val now = Times.now()
    if (exists) {
        AnalysisGoalsTable.update({ ownGoal(ctx.uid, type, exerciseId) }) {
            it[targetKg] = kg(target)
            it[startKg] = start?.let(::kg)
            it[updatedAt] = now
        }
    } else {
        AnalysisGoalsTable.insert {
            it[id] = Ids.newId()
            it[userId] = ctx.uid
            it[AnalysisGoalsTable.type] = type
            it[AnalysisGoalsTable.exerciseId] = exerciseId
            it[targetKg] = kg(target)
            it[startKg] = start?.let(::kg)
            it[createdAt] = now
            it[updatedAt] = now
        }
    }
    return loadGoals(ctx.uid).first { it.key == spec.key }
}

internal fun Transaction.deleteGoal(uid: UUID, typeArg: String?, exerciseIdArg: String?) {
    val (type, exerciseId) = parseGoalTarget(typeArg, exerciseIdArg)
    lockUser(uid)
    val n = AnalysisGoalsTable.deleteWhere { ownGoal(uid, type, exerciseId) }
    if (n == 0) notFound("goal not found")
}

internal const val WEIGHT_LOOKBACK_DAYS = 120L

internal fun Transaction.goalForecasts(ctx: AnalysisCtx, includeBody: Boolean = true): List<GoalForecast> {
    val goals = loadGoals(ctx.uid, includeBody)
    if (goals.isEmpty()) return emptyList()
    val weights = loadWeights(ctx, WEIGHT_LOOKBACK_DAYS)
    val deload = deloadWeekSet(ctx.sets, ctx.today, ctx.formula)
    return goals.map { g ->
        val spec = GoalSpec(g.key, g.type, g.exerciseId, g.nameKo, g.targetKg, g.startKg)
        forecastGoal(spec, goalSeries(spec, ctx.sets, weights, ctx.today, ctx.formula), deload, ctx.today)
    }
}
