package com.fitlog.mcp

import com.fitlog.exercise.isAssisted
import com.fitlog.exercise.effectiveWeightMeanings
import com.fitlog.records.exerciseRecords
import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.ProgramAccessories
import com.fitlog.core.ProgramAdjustments
import com.fitlog.core.ProgramInstances
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedSet
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.ProgramState
import com.fitlog.engine.SkipPolicy
import com.fitlog.program.instance.AdjustInput
import com.fitlog.program.instance.adjustableKeys
import com.fitlog.program.instance.convertOneRm
import com.fitlog.program.instance.PatchInstance
import com.fitlog.program.instance.instanceView
import com.fitlog.program.instance.patchInstance
import com.fitlog.program.instance.plannedWorkouts
import com.fitlog.program.instance.Instance
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.InstanceState
import com.fitlog.program.instance.PlannedWorkout
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.program.instance.nextOnOrAfter
import com.fitlog.program.instance.replayInstance
import com.fitlog.program.instance.weekdayOf
import com.fitlog.records.OneRmMeasurement
import com.fitlog.records.currentOneRm
import com.fitlog.records.ExerciseRecords
import com.fitlog.records.RecordPoint
import com.fitlog.records.RepsRecord
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greater
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.less
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import java.util.UUID

/*
 * MCP 조회·조정 도구가 쓰는 질의. 같은 일을 하는 REST 핸들러(records, program.instance)의 함수가 private 이라
 * 같은 규칙으로 여기서 다시 구현했다(내부 함수 internal 로 열리면 이 복사본을 지울 수 있다).
 */

internal const val DEFAULT_TZ = "Asia/Seoul"

/** 사용자 시간대: 가장 최근 세션의 tz, 없으면 Asia/Seoul */
internal fun Transaction.userTz(userId: UUID): String =
    WorkoutSessions.select(WorkoutSessions.tz)
        .where { (WorkoutSessions.userId eq userId) and WorkoutSessions.deletedAt.isNull() }
        .orderBy(WorkoutSessions.startedAt to SortOrder.DESC)
        .limit(1).firstOrNull()?.get(WorkoutSessions.tz)
        ?.takeIf { runCatching { ZoneId.of(it) }.isSuccess } ?: DEFAULT_TZ

internal fun Transaction.userFormula(uid: UUID): E1rmFormula =
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.e1rmFormula)
        ?.let { s -> E1rmFormula.entries.firstOrNull { it.name == s } } ?: E1rmFormula.EPLEY

/** 도구 층(트랜잭션 밖)에서 사용자 e1rm 공식이 필요할 때 */
internal suspend fun userFormulaOf(uid: UUID): E1rmFormula = com.fitlog.core.dbQuery { userFormula(uid) }

// ---------------------------------------------------------------- 인스턴스 (program.instance 의 private 함수와 같은 규칙)


internal fun Transaction.mcpPlannedWorkouts(
    engine: ProgramCalculator, ctx: InstanceCtx, state: ProgramState, count: Int, anchor: LocalDate?, locationId: UUID? = null,
): List<PlannedWorkout> = plannedWorkouts(engine, ctx, state, count, anchor, locationId = locationId)

/** 호출자는 lockUser 를 먼저 호출한다(FIXED_DATE 는 조회 중 replay 가 쓴다) */
internal fun Transaction.mcpInstanceView(engine: ProgramCalculator, row: ResultRow, withNext: Boolean = true): Instance =
    instanceView(engine, row, withNext)

internal fun Transaction.mcpPlan(engine: ProgramCalculator, uid: UUID, id: UUID, count: Int, locationId: UUID? = null): List<PlannedWorkout> {
    lockUser(uid)
    var row = loadInstanceRow(uid, id) ?: notFound("program instance not found")
    var anchor: LocalDate? = null
    val state: ProgramState
    if (row[ProgramInstances.skipPolicy] == "FIXED_DATE") {
        val res = replayInstance(engine, row)
        state = res.state
        anchor = res.lastEventDate
        row = loadInstanceRow(uid, id)!!
    } else {
        state = AppJson.decodeFromString(row[ProgramInstances.state])
    }
    return mcpPlannedWorkouts(engine, InstanceCtx(row), state, count, anchor, locationId)
}

/** v0.2 PATCH /program-instances/{id} 를 그대로 쓴다. MCP 는 status ACTIVE|PAUSED 만(호출자가 검사) */
internal fun Transaction.mcpAdjustInstance(
    engine: ProgramCalculator, uid: UUID, id: UUID,
    status: String?, tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double> = emptyMap(),
    oneRm: Map<String, Double> = emptyMap(),
    actor: com.fitlog.program.history.ChangeActor = com.fitlog.program.history.ChangeActor.USER,
): Instance {
    if (status != null && status != "ACTIVE" && status != "PAUSED") validation("status must be ACTIVE or PAUSED", "status")
    var t = tm
    var w = working
    var e = e1rm
    if (oneRm.isNotEmpty()) {
        // contracts/v1.2/start-from-1rm.md 3절: 1RM → 키의 needs 에 맞춰 tm·working·e1rm. 명시한 값이 우선
        lockUser(uid)
        val ctx = InstanceCtx(loadInstanceRow(uid, id) ?: notFound("program instance not found"))
        val usable = adjustableKeys(engine, ctx.definition, ctx.state).values.flatten().toCollection(LinkedHashSet())
        val conv = convertOneRm(ctx.definition, engineSettings(uid, ctx.definition), oneRm, tm, working, e1rm, usable)
        conv.errors.entries.firstOrNull()?.let { (k, m) -> validation(m, "oneRm.$k") }
        t = conv.tm; w = conv.working; e = conv.e1rm
    }
    val adjust = if (t.isEmpty() && w.isEmpty() && e.isEmpty()) null else AdjustInput(t, w, e)
    return patchInstance(engine, uid, id, PatchInstance(status = status, adjust = adjust), actor)
}

// ---------------------------------------------------------------- 기록(records) — RecordsRoutes 와 같은 판정

/** 종목 기록(REST 와 같은 판정·공용 함수). [filter] 는 기구 묶음 */
internal fun Transaction.mcpExerciseRecords(uid: UUID, exerciseId: UUID, filter: com.fitlog.records.MachineFilter? = null): ExerciseRecords =
    exerciseRecords(uid, exerciseId, filter)

// ---------------------------------------------------------------- 훈련 요약

private class Agg(var sets: Int = 0, var volume: BigDecimal = BigDecimal.ZERO, var maxWeight: Double? = null, var bestE1rm: Double? = null)

/** [from, to] (날짜, 포함) 구간의 종목별 합계와 주 단위 운동 횟수 */
internal fun Transaction.mcpTrainingSummary(uid: UUID, from: LocalDate, to: LocalDate): JsonObject {
    val zone = ZoneId.of(userTz(uid))
    val start = from.atStartOfDay(zone).toInstant()
    val end = to.plusDays(1).atStartOfDay(zone).toInstant()
    val formula = userFormula(uid)

    val sessions = WorkoutSessions.selectAll().where {
        (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and
            (WorkoutSessions.startedAt greaterEq start) and (WorkoutSessions.startedAt less end)
    }.toList()
    val ids = sessions.map { it[WorkoutSessions.id] }

    val perExercise = LinkedHashMap<UUID, Agg>()
    val assistedIds: Set<UUID> = if (ids.isEmpty()) emptySet() else {
        val used = WorkoutSets.join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
            .select(SessionExercises.exerciseId).where { (SessionExercises.sessionId inList ids) and SessionExercises.deletedAt.isNull() }
            .map { it[SessionExercises.exerciseId] }.toSet()
        effectiveWeightMeanings(uid, used).filterValues { it == com.fitlog.exercise.WM_ASSISTED }.keys
    }
    if (ids.isNotEmpty()) {
        WorkoutSets.join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
            .select(SessionExercises.exerciseId, WorkoutSets.weightKg, WorkoutSets.reps)
            .where {
                (SessionExercises.sessionId inList ids) and SessionExercises.deletedAt.isNull() and
                    WorkoutSets.deletedAt.isNull() and (WorkoutSets.isWarmup eq false)
            }.forEach {
                val a = perExercise.getOrPut(it[SessionExercises.exerciseId]) { Agg() }
                val w = it[WorkoutSets.weightKg]
                val r = it[WorkoutSets.reps]
                a.sets++
                val assisted = it[SessionExercises.exerciseId] in assistedIds
                if (w != null && r != null) {
                    // 보조(ASSISTED) 종목: 볼륨 제외, 최고 = 가장 낮은 보조 무게, e1RM 없음
                    if (!assisted) a.volume = a.volume.add(w.multiply(BigDecimal(r)))
                    val wd = w.toDouble()
                    if (a.maxWeight == null || (if (assisted) wd < a.maxWeight!! else wd > a.maxWeight!!)) a.maxWeight = wd
                    if (!assisted) ProgramEngine.estimateOneRm(formula, wd, r)?.let { e ->
                        if (a.bestE1rm == null || e > a.bestE1rm!!) a.bestE1rm = e
                    }
                }
            }
    }
    val names = if (perExercise.isEmpty()) emptyMap() else
        Exercises.select(Exercises.id, Exercises.nameKo).where { Exercises.id inList perExercise.keys.toList() }
            .associate { it[Exercises.id] to it[Exercises.nameKo] }

    val weeks = sessions.groupingBy {
        val date = it[WorkoutSessions.startedAt].atZone(ZoneId.of(it[WorkoutSessions.tz])).toLocalDate()
        date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    }.eachCount().toSortedMap()

    return buildJsonObject {
        put("from", from.toString())
        put("to", to.toString())
        put("timezone", zone.id)
        put("sessionCount", sessions.size)
        put("exercises", buildJsonArray {
            perExercise.entries.sortedByDescending { it.value.volume }.forEach { (id, a) ->
                add(buildJsonObject {
                    put("exerciseId", id.toString())
                    put("name", names[id] ?: "")
                    put("sets", a.sets)
                    put("volumeKg", a.volume.setScale(2, java.math.RoundingMode.HALF_UP).toDouble())
                    a.maxWeight?.let { put("maxWeightKg", it) }
                    if (id in assistedIds) put("lowerIsBetter", true)
                    a.bestE1rm?.let { put("bestE1rmKg", it) }
                })
            }
        })
        put("weeks", buildJsonArray {
            weeks.forEach { (monday, n) ->
                add(buildJsonObject { put("weekStart", monday.toString()); put("sessions", n) })
            }
        })
    }
}

internal fun JsonObject.withText(key: String, value: String?): JsonObject =
    if (value == null) this else JsonObject(this + (key to JsonPrimitive(value)))

// ---------------------------------------------------------------- 예정 운동 (scheduled-workout.md §9)

/** 예정 운동 응답: 계산 필드(status, sessionId)와 종목 이름·종목 수를 더한다 */
internal fun Transaction.scheduledJson(list: List<com.fitlog.scheduled.ScheduledWorkout>): List<kotlinx.serialization.json.JsonObject> {
    val ids = list.flatMap { w -> w.items.map { it.exerciseId } }.distinct()
    val names = if (ids.isEmpty()) emptyMap() else com.fitlog.core.Exercises.select(com.fitlog.core.Exercises.id, com.fitlog.core.Exercises.nameKo)
        .where { com.fitlog.core.Exercises.id inList ids }.associate { it[com.fitlog.core.Exercises.id] to it[com.fitlog.core.Exercises.nameKo] }
    return list.map { w ->
        val base = com.fitlog.core.AppJson.encodeToJsonElement(com.fitlog.scheduled.ScheduledWorkout.serializer(), w) as kotlinx.serialization.json.JsonObject
        val items = kotlinx.serialization.json.JsonArray(
            (base["items"] as kotlinx.serialization.json.JsonArray).mapIndexed { i, el ->
                val n = names[w.items[i].exerciseId]
                kotlinx.serialization.json.JsonObject(
                    (el as kotlinx.serialization.json.JsonObject) + ("exerciseName" to (n?.let { kotlinx.serialization.json.JsonPrimitive(it) } ?: kotlinx.serialization.json.JsonNull)),
                )
            },
        )
        kotlinx.serialization.json.JsonObject(base + ("items" to items) + ("itemCount" to kotlinx.serialization.json.JsonPrimitive(w.items.size)))
    }
}
