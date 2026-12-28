package com.fitlog.records

import com.fitlog.account.Patch
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Kg
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.Programs
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.E1rmFormula
import com.fitlog.exercise.isAssisted
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.visiblePrograms
import com.fitlog.engine.Needs
import com.fitlog.engine.startPercent
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greater
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID

// ---------------------------------------------------------------- DTO (openapi v0.2)

@Serializable
data class OneRmMeasurement(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID? = null,
    val weightKg: Double,
    @Serializable(with = InstantSerializer::class) val measuredAt: Instant,
    val note: String? = null,
    /** v1.0: TESTED(실측, 기본) | CALCULATED(환산). 응답에는 항상 들어간다 */
    val method: String? = null,
    /** 환산일 때 근거: 무게×횟수(1~10) */
    val reps: Int? = null,
    val sourceWeightKg: Double? = null,
    /** v1.2 기구 3단계: 이 측정에 쓴 기구(소프트 참조). POST·sync 에서 키가 없으면 유지, null 이면 지움. 응답에는 이름도 나온다(지워진 기구 포함) */
    @Serializable(with = UUIDSerializer::class) val machineId: UUID? = null,
    val machineName: String? = null,
)

@Serializable
data class RecordPoint(
    val weightKg: Double,
    val reps: Int,
    val e1rmKg: Double? = null,
    @Serializable(with = UUIDSerializer::class) val sessionId: UUID,
    @Serializable(with = UUIDSerializer::class) val setId: UUID,
    @Serializable(with = InstantSerializer::class) val achievedAt: Instant,
    /** v1.2 기구 3단계: 그 세트가 속한 session_exercise 의 기구(없으면 생략) */
    @Serializable(with = UUIDSerializer::class) val machineId: UUID? = null,
    val machineName: String? = null,
)

@Serializable
data class RepsRecord(val reps: Int, val point: RecordPoint)

@Serializable
data class ExerciseRecords(
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID,
    val formula: String,
    val bestWeight: RecordPoint? = null,
    val bestE1rm: RecordPoint? = null,
    val latestMeasured: OneRmMeasurement? = null,
    val byReps: List<RepsRecord>,
    /** v1.0: 실측 > 환산 > 기록 추정 > 다른 종목에서 유추 순서로 고른 현재 1RM(3절). 없으면 생략 */
    val currentOneRm: CurrentOneRm? = null,
    /** 보조(ASSISTED) 종목이면 true: bestWeight·byReps 는 가장 낮은 보조 무게, e1RM 류는 없음(precision-stage3.md 1-2). 아니면 생략 */
    val lowerIsBetter: Boolean? = null,
    /** v1.2 기구 3단계: 그 종목 기록에 나온 기구 묶음 전부(기구 미지정 포함, 쿼리 machineId 와 무관). lastAt 최근 순 */
    val machines: List<MachineRecord> = emptyList(),
)

@Serializable
data class SuggestItem(
    val key: String,
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID,
    val needs: String,
    val oneRmKg: Double? = null,
    val oneRmSource: String? = null,
    val suggestedKg: Double? = null,
    /** true 면 시작 때 비워둘 수 있는 키(DOUBLE 규칙·derive·fromFirstSession). 아니면 생략 */
    val optional: Boolean? = null,
    /** 자동 계산 키만: 기준 종목 키와 비율(lifts.<k>.derive) */
    val derivedFrom: String? = null,
    val derivedRatio: Double? = null,
    /** oneRmSource 가 INFERRED 일 때: 기준 종목 id 와 비율 */
    @Serializable(with = UUIDSerializer::class) val inferredFrom: UUID? = null,
    val inferenceRatio: Double? = null,
    /** v1.2: 1RM 에 곱해 입력값(TM·작업 무게)을 만드는 비율. 앱이 '1RM으로 계산' 때 쓴다(E1RM 은 1.0) */
    val percent: Double? = null,
    /** 정밀 3단계 2절: 기준 1RM 의 나이(일)·신뢰도·최근 추정·오래된 값 경고 */
    val oneRmAgeDays: Int? = null,
    val confidence: String? = null,
    val recentEstimateKg: Double? = null,
    val staleWarning: StaleOneRmWarning? = null,
)

// ---------------------------------------------------------------- 내부 도구

/** 판정 대상 세트(워밍업·삭제 제외, 끝낸 세트, 무게·횟수 있음) */
internal class DoneSet(
    val setId: UUID,
    val sessionId: UUID,
    val exerciseId: UUID,
    val weightKg: Double,
    val reps: Int,
    val at: Instant,
    val machineId: UUID? = null,
    val machineName: String? = null,
)


private fun parseFormula(s: String?): E1rmFormula =
    E1rmFormula.entries.firstOrNull { it.name == s } ?: E1rmFormula.EPLEY

private fun ResultRow.toOneRm(machineName: String? = null): OneRmMeasurement = OneRmMeasurement(
    id = this[OneRmMeasurements.id],
    exerciseId = this[OneRmMeasurements.exerciseId],
    weightKg = this[OneRmMeasurements.weightKg].toDouble(),
    measuredAt = this[OneRmMeasurements.measuredAt],
    note = this[OneRmMeasurements.note],
    method = this[OneRmMeasurements.method],
    reps = this[OneRmMeasurements.reps],
    sourceWeightKg = this[OneRmMeasurements.sourceWeightKg]?.toDouble(),
    machineId = this[OneRmMeasurements.machineId],
    machineName = machineName,
)

/** 1RM 행들을 응답으로(기구 이름은 gym_machine 에서, 삭제된 기구도). 트랜잭션 안에서 호출 */
internal fun List<ResultRow>.toOneRms(uid: UUID): List<OneRmMeasurement> {
    val names = machineNamesOf(uid, mapNotNull { it[OneRmMeasurements.machineId] }.distinct())
    return map { it.toOneRm(it[OneRmMeasurements.machineId]?.let(names::get)) }
}

internal fun userFormula(uid: UUID): E1rmFormula =
    parseFormula(
        UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()?.get(UserSettingsTable.e1rmFormula),
    )

/** 기본 종목이거나 내 종목(삭제 안 됨)이어야 한다. 아니면 404 */
internal fun requireVisibleExercise(uid: UUID, exerciseId: UUID) {
    val row = Exercises.selectAll().where {
        (Exercises.id eq exerciseId) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.singleOrNull()
    if (row == null) notFound("exercise not found")
}

/**
 * 내가 끝낸(completedAt 있음) 본 세트들. 워밍업·삭제(세트·종목·세션)·무게/횟수 없는 세트 제외.
 * 끝나지 않은 세션(ended_at 없음)의 완료된 세트도 포함한다.
 */
internal fun loadDoneSets(uid: UUID, exerciseIds: Collection<UUID>, since: Instant? = null): List<DoneSet> {
    if (exerciseIds.isEmpty()) return emptyList()
    val join = WorkoutSets
        .join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
        .join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
    return join.selectAll().where {
        var c = (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and
            SessionExercises.deletedAt.isNull() and WorkoutSets.deletedAt.isNull() and
            (SessionExercises.exerciseId inList exerciseIds.toList()) and
            (WorkoutSets.isWarmup eq false) and WorkoutSets.completedAt.isNotNull() and
            WorkoutSets.weightKg.isNotNull() and (WorkoutSets.weightKg greater BigDecimal.ZERO) and
            WorkoutSets.reps.isNotNull() and (WorkoutSets.reps greaterEq 1)
        if (since != null) c = c and (WorkoutSets.completedAt greaterEq since)
        c
    }.map {
        DoneSet(
            setId = it[WorkoutSets.id],
            sessionId = it[SessionExercises.sessionId],
            exerciseId = it[SessionExercises.exerciseId],
            weightKg = it[WorkoutSets.weightKg]!!.toDouble(),
            reps = it[WorkoutSets.reps]!!,
            at = it[WorkoutSets.completedAt]!!,
            machineId = it[SessionExercises.machineId],
            machineName = it[SessionExercises.machineName],
        )
    }
}

internal fun point(s: DoneSet, formula: E1rmFormula) = RecordPoint(
    weightKg = s.weightKg,
    reps = s.reps,
    e1rmKg = ProgramEngine.estimateOneRm(formula, s.weightKg, s.reps),
    sessionId = s.sessionId,
    setId = s.setId,
    achievedAt = s.at,
    machineId = s.machineId,
    machineName = s.machineName,
)

/** 가장 무거운 세트. 같으면 횟수 많은 쪽, 그래도 같으면 먼저 한 쪽 */
internal val heavier = compareByDescending<DoneSet> { it.weightKg }.thenByDescending { it.reps }.thenBy { it.at }.thenBy { it.setId }

/** 보조(ASSISTED) 종목의 최고: 가장 가벼운 보조 무게. 같으면 횟수 많은 쪽, 그래도 같으면 먼저 한 쪽 */
internal val lighter = compareBy<DoneSet> { it.weightKg }.thenByDescending { it.reps }.thenBy { it.at }.thenBy { it.setId }

/** 보조 종목 기록 점: e1RM 은 없다 */
internal fun pointNoE1rm(s: DoneSet) = point(s, E1rmFormula.EPLEY).copy(e1rmKg = null)

internal fun bestEstimated(sets: List<DoneSet>, formula: E1rmFormula): Pair<DoneSet, Double>? =
    sets.mapNotNull { s -> ProgramEngine.estimateOneRm(formula, s.weightKg, s.reps)?.let { s to it } }
        .minWithOrNull(compareByDescending<Pair<DoneSet, Double>> { it.second }.thenBy { it.first.at }.thenBy { it.first.setId })

private fun latestMeasured(uid: UUID, exerciseId: UUID): ResultRow? =
    OneRmMeasurements.selectAll().where {
        (OneRmMeasurements.userId eq uid) and (OneRmMeasurements.exerciseId eq exerciseId) and OneRmMeasurements.deletedAt.isNull()
    }.orderBy(OneRmMeasurements.measuredAt to SortOrder.DESC, OneRmMeasurements.createdAt to SortOrder.DESC)
        .limit(1).singleOrNull()

/**
 * 종목 기록(REST·MCP 공용). [filter] 가 있으면 그 기구 묶음의 세트만으로 bestWeight·bestE1rm·byReps 를 계산한다.
 * machines[]·currentOneRm·latestMeasured 는 필터와 무관하다. 트랜잭션 안에서 호출한다
 */
internal fun Transaction.exerciseRecords(uid: UUID, exerciseId: UUID, filter: MachineFilter?): ExerciseRecords {
    requireVisibleExercise(uid, exerciseId)
    val formula = userFormula(uid)
    val all = loadDoneSets(uid, listOf(exerciseId))
    val sets = all.byMachine(filter)
    // 보조(ASSISTED) 종목: 가장 낮은 보조 무게가 최고, e1RM 없음(precision-stage3.md 1-2)
    val assisted = isAssisted(uid, exerciseId)
    val order = if (assisted) lighter else heavier
    val pt = { s: DoneSet -> if (assisted) pointNoE1rm(s) else point(s, formula) }
    val byReps = (1..10).mapNotNull { r ->
        sets.filter { it.reps == r }.minWithOrNull(order)?.let { RepsRecord(r, pt(it)) }
    }
    return ExerciseRecords(
        exerciseId = exerciseId,
        formula = formula.name,
        bestWeight = sets.minWithOrNull(order)?.let(pt),
        bestE1rm = if (assisted) null else bestEstimated(sets, formula)?.let { point(it.first, formula) },
        lowerIsBetter = if (assisted) true else null,
        latestMeasured = latestMeasured(uid, exerciseId)?.let { listOf(it).toOneRms(uid).single() },
        byReps = byReps,
        currentOneRm = currentOneRm(uid, exerciseId, formula),
        machines = machineRecords(all, formula, assisted),
    )
}

/** A2 소유 (v0.2). 경로는 /v1 아래 상대 경로로 등록한다 */
/** 프로그램 시작 입력 제안(uid 의 1RM 기준). 트레이너 위임 경로는 uid=회원, extraOwner=트레이너로 부른다 */
internal fun Transaction.programSuggestions(uid: UUID, programId: UUID, extraOwner: UUID? = null): List<SuggestItem> {
    val row = Programs.selectAll().where {
        (Programs.id eq programId) and Programs.deletedAt.isNull() and visiblePrograms(uid, extraOwner)
    }.singleOrNull() ?: notFound("program not found")
    val def = AppJson.decodeFromString<ProgramDefinition>(row[Programs.definition])
    // E1RM 키가 TM·WORKING 도 쓰면 두 항목(TM/WORKING 과 E1RM)을 모두 낸다
    val inputs = ProgramEngine.requiredInputs(def).entries.map { it.key to it.value } +
        ProgramEngine.requiredE1rm(def).filter { k -> ProgramEngine.requiredInputs(def)[k] != Needs.E1RM }.map { it to Needs.E1RM }
    val optionalKeys = ProgramEngine.optionalInputs(def)
    val formula = userFormula(uid)
    val settings = engineSettings(uid, def)
    val now = Times.now()
    return inputs.mapNotNull { (key, needs) ->
        val exerciseId = def.lifts[key]?.exercise?.id?.let { runCatching { UUID.fromString(it) }.getOrNull() }
            ?: return@mapNotNull null
        val current = currentOneRm(uid, exerciseId, formula, now)
        val oneRm = current?.oneRmKg
        val percent = startPercent(def, key, needs, formula)
        SuggestItem(
            key = key,
            exerciseId = exerciseId,
            needs = needs.name,
            oneRmKg = oneRm,
            oneRmSource = current?.source,
            suggestedKg = oneRm?.let {
                roundSuggestion(BigDecimal.valueOf(it).multiply(BigDecimal.valueOf(percent)).toDouble(), def, exerciseId.toString() in settings.lbExerciseIds, settings.minStepKg,
                    if (needs == Needs.WORKING) settings.weightSteps[exerciseId.toString()] else null)
            },
            optional = if (key in optionalKeys) true else null,
            derivedFrom = def.lifts[key]?.derive?.from,
            derivedRatio = def.lifts[key]?.derive?.ratio,
            inferredFrom = current?.inferredFrom,
            inferenceRatio = current?.inferenceRatio,
            // 보조 종목은 비율·제안 무게를 주지 않는다(working 을 직접 입력)
            percent = if (isAssisted(uid, exerciseId)) null else percent,
            oneRmAgeDays = current?.ageDays,
            confidence = current?.confidence,
            recentEstimateKg = current?.recentEstimateKg,
            staleWarning = current?.staleWarning,
        )
    }
}

fun Route.recordsRoutes(config: AppConfig) {
    strengthRoutes(config)

    get("/exercises/{id}/records") {
        val uid = call.userId
        val exerciseId = Ids.parse(call.parameters["id"])
        val filter = parseMachineFilter(call.request.queryParameters["machineId"])
        val body = dbQuery { exerciseRecords(uid, exerciseId, filter) }
        call.respond(body)
    }

    get("/exercises/{id}/inference-candidates") {
        val uid = call.userId
        val exerciseId = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { inferenceCandidates(uid, exerciseId) })
    }

    get("/exercises/{id}/one-rm") {
        val uid = call.userId
        val exerciseId = Ids.parse(call.parameters["id"])
        val list = dbQuery {
            requireVisibleExercise(uid, exerciseId)
            OneRmMeasurements.selectAll().where {
                (OneRmMeasurements.userId eq uid) and (OneRmMeasurements.exerciseId eq exerciseId) and OneRmMeasurements.deletedAt.isNull()
            }.orderBy(OneRmMeasurements.measuredAt to SortOrder.DESC, OneRmMeasurements.createdAt to SortOrder.DESC)
                .toList().toOneRms(uid)
        }
        call.respond(list)
    }

    post("/exercises/{id}/one-rm") {
        val uid = call.userId
        val exerciseId = Ids.parse(call.parameters["id"])
        // machineId 는 키가 없으면 유지해야 하므로 원본 JSON 에서 키 유무를 읽는다
        val raw = call.receive<kotlinx.serialization.json.JsonObject>()
        val input = decodeOneRmBody(raw)
        if (input.exerciseId != null && input.exerciseId != exerciseId) validation("exerciseId must match path id", "exerciseId")
        val row = normalizeOneRm(
            input.id, exerciseId, input.weightKg, input.measuredAt, input.method, input.reps, input.sourceWeightKg, input.note,
            machineId = Patch("machineId" in raw, input.machineId),
        )
        val saved = dbQuery {
            lockUser(uid)
            requireVisibleExercise(uid, exerciseId)
            // 같은 id 가 이미 있으면(내 것·같은 종목) 같은 내용으로 갱신해 돌려준다(재전송 멱등). 남의 것이면 409
            val existing = OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq input.id }.singleOrNull()
            if (existing != null && (existing[OneRmMeasurements.userId] != uid || existing[OneRmMeasurements.exerciseId] != exerciseId)) {
                throw ApiException(ErrorCode.CONFLICT, "one-rm id already in use", "id")
            }
            upsertOneRmRow(uid, row, Times.now())
            listOf(OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq input.id }.single()).toOneRms(uid).single()
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    delete("/one-rm/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            lockUser(uid)
            val row = OneRmMeasurements.selectAll().where { OneRmMeasurements.id eq id }.singleOrNull()
            // 없으면 204(멱등), 남의 것이면 404, 이미 지운 내 것도 204
            if (row != null) {
                if (row[OneRmMeasurements.userId] != uid) notFound("measurement not found")
                if (row[OneRmMeasurements.deletedAt] == null) softDeleteOneRmRow(id, Times.now())
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }

    get("/programs/{id}/suggest") {
        val uid = call.userId
        val programId = Ids.parse(call.parameters["id"])
        val items = dbQuery { programSuggestions(uid, programId) }
        call.respond(items)
    }
}
