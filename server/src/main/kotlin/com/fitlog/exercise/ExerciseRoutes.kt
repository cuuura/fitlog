package com.fitlog.exercise

import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.ChangeSeq
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.dbQuery
import com.fitlog.core.forbidden
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.location.LocationAvailability
import com.fitlog.location.locationAvailability
import com.fitlog.core.validation
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.exceptions.ExposedSQLException
import org.jetbrains.exposed.sql.Op
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.time.Instant
import java.util.UUID

/** openapi ExerciseInput. type/muscle 은 문자열로 받고 [validated] 에서 enum 검사한다 */
@Serializable
data class ExerciseInput(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val nameKo: String,
    val nameEn: String? = null,
    val type: String,
    val primaryMuscle: String,
    val secondaryMuscles: List<String> = emptyList(),
    /** v1.1: 필요한 기구 코드(EQUIPMENT_CODES). 생략(null)이면 등록 때는 빈 배열, 수정 때는 기존 값 유지 */
    val equipment: List<String>? = null,
    /** 선택: PER_HAND(덤벨 한 개 무게) | ASSISTED(보조 무게) | NORMAL(보통). 생략(null)이면 등록 때는 보통, 수정 때는 기존 값 유지. precision-stage3.md 1절 */
    val weightMeaning: String? = null,
)

/** openapi Exercise (ExerciseInput + builtIn, updatedAt) */
@Serializable
data class Exercise(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val nameKo: String,
    val nameEn: String? = null,
    val type: String,
    val primaryMuscle: String,
    val secondaryMuscles: List<String> = emptyList(),
    val builtIn: Boolean,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant,
    /** v0.3 출처: APP | AI_JSON | AI_MCP | IMPORT */
    val source: String? = null,
    @Serializable(with = UUIDSerializer::class) val importBatchId: UUID? = null,
    /** v1.1: 필요한 기구 코드. 빈 배열 = 제한 없음(장소 필터에서 항상 보임) */
    val equipment: List<String> = emptyList(),
    /** AI 처방 3단계: 유효 무게 의미 PER_HAND | ASSISTED, 보통이면 생략. 목록·등록·수정 응답은 내 덮어쓰기까지 반영한 값 */
    val weightMeaning: String? = null,
    /** v1.2 장소 확장 묶음 2: 현재(또는 locationId) 장소 기준 규칙 A. "MACHINE" | "EQUIPMENT" | 생략(모름). 목록·검색 응답에만 */
    val atLocation: String? = null,
    /** 그 장소에서 이 종목에 연결된 기구 이름(최대 3) */
    val machineNames: List<String>? = null,
)

/** v1.1 기구 코드 (종목·장소 공용) */
val EQUIPMENT_CODES = setOf(
    "BARBELL", "RACK", "BENCH", "DUMBBELL", "CABLE", "MACHINE", "SMITH", "PULLUP_BAR", "DIP_BAR", "KETTLEBELL", "BAND", "CARDIO",
)

val EXERCISE_TYPES = setOf("BARBELL", "DUMBBELL", "MACHINE", "BODYWEIGHT", "BAND", "CARDIO")
val MUSCLES = setOf(
    "CHEST", "BACK", "LATS", "TRAPS", "SHOULDERS", "REAR_DELTS", "BICEPS", "TRICEPS", "FOREARMS",
    "QUADS", "HAMSTRINGS", "GLUTES", "CALVES", "ADDUCTORS", "ABS", "OBLIQUES", "LOWER_BACK", "FULL_BODY", "CARDIO",
)

/**
 * ExerciseInput 검증 (A3 sync 에서도 재사용). 실패하면 400 VALIDATION_FAILED + field.
 * [fieldPrefix] 는 필드 경로 앞에 붙는다 (예: "payload."). 정규화된 사본을 돌려준다
 * (nameKo/nameEn trim, 빈 nameEn → null, 보조근육 중복·주근육과 같은 값 제거).
 */
fun ExerciseInput.validated(fieldPrefix: String = ""): ExerciseInput {
    val ko = nameKo.trim()
    if (ko.isEmpty() || ko.length > 60) validation("nameKo must be 1..60 characters", "${fieldPrefix}nameKo")
    val en = nameEn?.trim()?.ifEmpty { null }
    if (en != null && en.length > 60) validation("nameEn must be at most 60 characters", "${fieldPrefix}nameEn")
    if (type !in EXERCISE_TYPES) validation("type must be one of $EXERCISE_TYPES", "${fieldPrefix}type")
    if (primaryMuscle !in MUSCLES) validation("primaryMuscle is not a valid muscle", "${fieldPrefix}primaryMuscle")
    secondaryMuscles.forEachIndexed { i, m ->
        if (m !in MUSCLES) validation("secondaryMuscles[$i] is not a valid muscle", "${fieldPrefix}secondaryMuscles[$i]")
    }
    equipment?.forEachIndexed { i, e ->
        if (e !in EQUIPMENT_CODES) validation("equipment[$i] must be one of $EQUIPMENT_CODES", "${fieldPrefix}equipment[$i]")
    }
    if (weightMeaning != null && weightMeaning !in WEIGHT_MEANINGS && weightMeaning != WM_NORMAL)
        validation("weightMeaning must be PER_HAND, ASSISTED or NORMAL", "${fieldPrefix}weightMeaning")
    return copy(
        equipment = equipment?.distinct(),
        nameKo = ko,
        nameEn = en,
        secondaryMuscles = secondaryMuscles.distinct().filter { it != primaryMuscle },
    )
}

/** exercise 행 → Exercise DTO (A3 sync 에서도 재사용) */
fun ResultRow.toExercise(): Exercise = Exercise(
    id = this[Exercises.id],
    nameKo = this[Exercises.nameKo],
    nameEn = this[Exercises.nameEn],
    type = this[Exercises.type],
    primaryMuscle = this[Exercises.primaryMuscle],
    secondaryMuscles = this[Exercises.secondaryMuscles],
    builtIn = this[Exercises.ownerId] == null,
    updatedAt = this[Exercises.updatedAt],
    source = this[Exercises.sourceCol],
    importBatchId = this[Exercises.importBatchId],
    equipment = this[Exercises.equipment],
    weightMeaning = this[Exercises.weightMeaning],
)

private fun normalizeForSearch(s: String): String = s.filterNot { it.isWhitespace() }.lowercase()

private fun isUniqueViolation(e: ExposedSQLException) = e.sqlState == "23505"

/** A2 소유. 경로는 /v1 아래 상대 경로로 등록한다 */
fun Route.exerciseRoutes(config: AppConfig) {
    get("/exercises") {
        val uid = call.userId
        val q = call.request.queryParameters["q"]?.let(::normalizeForSearch)?.ifEmpty { null }
        val muscle = call.request.queryParameters["muscle"]?.also {
            if (it !in MUSCLES) validation("muscle is not a valid muscle", "muscle")
        }
        val type = call.request.queryParameters["type"]?.also {
            if (it !in EXERCISE_TYPES) validation("type must be one of $EXERCISE_TYPES", "type")
        }
        val locationId = call.request.queryParameters["locationId"]?.let { Ids.parse(it, "locationId") }
        val list = dbQuery {
            var cond: Op<Boolean> = Exercises.deletedAt.isNull() and
                (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
            if (type != null) cond = cond and (Exercises.type eq type)
            // v1.1 EXR-4: 장소가 있고 그 장소에 기구가 지정돼 있으면 필요한 기구가 모두 장소에 있는 종목만
            // 장소는 인자 > 설정의 현재 장소. 인자 장소가 내 것이 아니면 404. 거르는 것은 인자가 있을 때만
            val avail = locationAvailability(uid, locationId)
            withEffectiveMeanings(uid, Exercises.selectAll().where(cond).map { it.toExercise() })
                .filter { e -> locationId == null || avail == null || avail.possible(e.id, e.equipment) }
                .map { e -> avail?.let { e.copy(atLocation = it.at(e.id, e.equipment), machineNames = it.machineNames(e.id)) } ?: e }
        }
        // 종목 합치기(stage5): 옛 이름(별칭)으로도 검색된다
        val aliasHits: Set<UUID> = if (q == null) emptySet() else dbQuery {
            com.fitlog.core.ExerciseAliases.selectAll().where { com.fitlog.core.ExerciseAliases.userId eq uid }
                .filter { normalizeForSearch(it[com.fitlog.core.ExerciseAliases.name]).contains(q) }
                .map { resolveMergedId(it[com.fitlog.core.ExerciseAliases.exerciseId]) }.toSet()
        }
        val result = list
            .filter { e -> muscle == null || e.primaryMuscle == muscle || muscle in e.secondaryMuscles }
            .filter { e ->
                q == null || e.id in aliasHits || normalizeForSearch(e.nameKo).contains(q) ||
                    (e.nameEn != null && normalizeForSearch(e.nameEn).contains(q))
            }
            .sortedWith(compareBy<Exercise> { LocationAvailability.rank(it.atLocation) }.thenBy { it.nameKo }.thenBy { it.id })
        call.respond(result)
    }

    post("/exercises") {
        val uid = call.userId
        val input = call.receive<ExerciseInput>().validated()
        // 해석: 내 종목의 같은 id 가 이미 있으면(삭제된 것 포함) 멱등 갱신(삭제 해제) 후 201 을 그대로 돌려준다.
        val created = try {
            dbQuery {
                lockUser(uid)
                val now = Times.now()
                val existing = Exercises.selectAll().where { Exercises.id eq input.id }.singleOrNull()
                when {
                    existing == null -> Exercises.insert {
                        it[id] = input.id
                        it[ownerId] = uid
                        it[nameKo] = input.nameKo
                        it[nameEn] = input.nameEn
                        it[type] = input.type
                        it[primaryMuscle] = input.primaryMuscle
                        it[secondaryMuscles] = input.secondaryMuscles
                        it[equipment] = input.equipment.orEmpty()
                        it[weightMeaning] = input.weightMeaning?.takeIf { m -> m in WEIGHT_MEANINGS }
                        it[createdAt] = now
                        it[updatedAt] = now
                        it[serverSeq] = ChangeSeq.next
                    }
                    existing[Exercises.ownerId] == uid -> Exercises.update({ Exercises.id eq input.id }) {
                        it[nameKo] = input.nameKo
                        it[nameEn] = input.nameEn
                        it[type] = input.type
                        it[primaryMuscle] = input.primaryMuscle
                        it[secondaryMuscles] = input.secondaryMuscles
                        input.equipment?.let { eq -> it[equipment] = eq }
                        input.weightMeaning?.let { m -> it[weightMeaning] = m.takeIf { v -> v in WEIGHT_MEANINGS } }
                        it[deletedAt] = null
                        it[updatedAt] = now
                        it[serverSeq] = ChangeSeq.next
                    }
                    else -> throw ApiException(ErrorCode.CONFLICT, "exercise id already in use", "id")
                }
                withEffectiveMeanings(uid, listOf(Exercises.selectAll().where { Exercises.id eq input.id }.single().toExercise())).single()
            }
        } catch (e: ExposedSQLException) {
            if (isUniqueViolation(e)) throw ApiException(ErrorCode.CONFLICT, "exercise id already in use", "id")
            throw e
        }
        call.respond(HttpStatusCode.Created, created)
    }

    put("/exercises/{id}") {
        val uid = call.userId
        val pathId = Ids.parse(call.parameters["id"])
        val input = call.receive<ExerciseInput>().validated()
        if (input.id != pathId) validation("body id must match path id", "id")
        val updated = dbQuery {
            lockUser(uid)
            val row = Exercises.selectAll().where { Exercises.id eq pathId }.singleOrNull() ?: notFound("exercise not found")
            val owner = row[Exercises.ownerId]
            if (owner == null) forbidden("built-in exercises cannot be modified")
            if (owner != uid || row[Exercises.deletedAt] != null) notFound("exercise not found")
            Exercises.update({ Exercises.id eq pathId }) {
                it[nameKo] = input.nameKo
                it[nameEn] = input.nameEn
                it[type] = input.type
                it[primaryMuscle] = input.primaryMuscle
                it[secondaryMuscles] = input.secondaryMuscles
                input.equipment?.let { eq -> it[equipment] = eq }
                input.weightMeaning?.let { m -> it[weightMeaning] = m.takeIf { v -> v in WEIGHT_MEANINGS } }
                it[updatedAt] = Times.now()
                it[serverSeq] = ChangeSeq.next
            }
            withEffectiveMeanings(uid, listOf(Exercises.selectAll().where { Exercises.id eq pathId }.single().toExercise())).single()
        }
        call.respond(updated)
    }

    delete("/exercises/{id}") {
        val uid = call.userId
        val pathId = Ids.parse(call.parameters["id"])
        dbQuery {
            lockUser(uid)
            val row = Exercises.selectAll().where { Exercises.id eq pathId }.singleOrNull() ?: notFound("exercise not found")
            val owner = row[Exercises.ownerId]
            if (owner == null) forbidden("built-in exercises cannot be deleted")
            if (owner != uid) notFound("exercise not found")
            if (row[Exercises.deletedAt] == null) {
                val now = Times.now()
                Exercises.update({ Exercises.id eq pathId }) {
                    it[deletedAt] = now
                    it[updatedAt] = now
                    it[serverSeq] = ChangeSeq.next
                }
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }
}
