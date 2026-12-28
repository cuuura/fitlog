package com.fitlog.recommend

import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.ProgramAccessories
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.dbQuery
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.ProgramDefinition
import com.fitlog.exercise.toExercise
import com.fitlog.location.LocationAvailability
import com.fitlog.location.locationAvailability
import com.fitlog.stats.loadAnalysisSets
import com.fitlog.stats.loadSessionsBetween
import com.fitlog.stats.muscleSets
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.time.temporal.ChronoUnit
import java.util.UUID

/** v1.1 PRG-9 보조운동 추천 (contracts/v1.1/analysis.md 4절) */

@Serializable
data class AccessoryItem(
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val muscle: String,
    val reason: String,
    val deficitSets: Double,
    val relatedLift: String? = null,
    /** 규칙 A: "MACHINE" | "EQUIPMENT" | 생략(모름) */
    val atLocation: String? = null,
    /** 그 장소에서 이 종목에 연결된 기구 이름(최대 3) */
    val machineNames: List<String>? = null,
)

@Serializable
data class AccessoryRecommendations(val items: List<AccessoryItem>)

/** 주간 목표 세트(기본값) */
val WEEKLY_SET_TARGETS: Map<String, Double> = linkedMapOf(
    "CHEST" to 10.0, "BACK" to 10.0, "LATS" to 10.0, "SHOULDERS" to 10.0, "QUADS" to 10.0, "HAMSTRINGS" to 10.0, "GLUTES" to 10.0,
    "BICEPS" to 6.0, "TRICEPS" to 6.0, "REAR_DELTS" to 6.0, "CALVES" to 6.0, "ABS" to 6.0,
)

private val MUSCLE_KO = mapOf(
    "CHEST" to "가슴", "BACK" to "등", "LATS" to "광배근", "SHOULDERS" to "어깨", "QUADS" to "대퇴사두", "HAMSTRINGS" to "햄스트링",
    "GLUTES" to "둔근", "BICEPS" to "이두", "TRICEPS" to "삼두", "REAR_DELTS" to "후면 어깨", "CALVES" to "종아리", "ABS" to "복근",
)

const val ACCESSORY_DEFAULT_LIMIT = 5
const val ACCESSORY_MAX_LIMIT = 20
private const val MAX_PER_MUSCLE = 2
private const val RECENT_DAYS = 90L
private const val BONUS_DONE_RECENTLY = 2.0
private const val BONUS_SAME_FAMILY = 1.0

/**
 * 관련 본운동(relatedLift)으로 칠 만한 3대 변형(V8 시드). V31 의 유추 비율은 컬·레이즈까지 3대에 이어 두므로
 * 기본 종목은 이 목록만 기준 종목을 '같은 계열'로 본다
 */
private val BIG3_VARIATIONS = listOf("02", "04", "07", "08", "09", "0a", "0e")
    .map { UUID.fromString("019b76da-4000-7000-8000-0000000000$it") }.toSet()

private fun fmt(d: Double): String = if (d == Math.floor(d)) d.toLong().toString() else d.toString()

/** 트랜잭션 안에서 호출한다. instanceId·locationId 는 선택 */
fun Transaction.accessoryRecommendations(uid: UUID, instanceId: UUID?, locationIdArg: UUID?, limitArg: Int?): AccessoryRecommendations {
    val limit = limitArg ?: ACCESSORY_DEFAULT_LIMIT
    if (limit !in 1..ACCESSORY_MAX_LIMIT) validation("limit must be between 1 and $ACCESSORY_MAX_LIMIT", "limit")

    // 장소: 인자 > 설정 currentLocationId > 없음(기구 필터 없음). 인자 장소가 없으면 404, 설정에 남은 낡은 값은 조용히 무시
    val avail = locationAvailability(uid, locationIdArg)

    // 본운동: 인스턴스 정의의 종목들
    val lifts = LinkedHashMap<String, UUID>() // liftKey -> exerciseId
    val excluded = HashSet<UUID>()
    if (instanceId != null) {
        val row = ProgramInstances.selectAll().where {
            (ProgramInstances.id eq instanceId) and (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull()
        }.singleOrNull() ?: notFound("program instance not found")
        val defJson = row[ProgramInstances.definition]
        val def = AppJson.decodeFromString<ProgramDefinition>(defJson)
        def.lifts.forEach { (k, l) -> l.exercise.id?.let { runCatching { UUID.fromString(it) }.getOrNull() }?.let { lifts[k] = it } }
        // 정의 어디에든 나오는 종목 id(보조 포함)와 앱에서 붙인 보조 종목은 추천하지 않는다
        Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}").findAll(defJson)
            .forEach { excluded += UUID.fromString(it.value) }
        ProgramAccessories.selectAll().where { (ProgramAccessories.instanceId eq instanceId) and ProgramAccessories.deletedAt.isNull() }
            .forEach { excluded += it[ProgramAccessories.exerciseId] }
    }

    val now = Times.now()
    val sessions90 = loadSessionsBetween(uid, now.minus(RECENT_DAYS, ChronoUnit.DAYS), now.plus(1, ChronoUnit.DAYS))
    val sets90 = loadAnalysisSets(sessions90.map { it.id })
    val doneRecently = sets90.map { it.exerciseId }.toSet()
    val weekStart = now.minus(7, ChronoUnit.DAYS)
    val weekIds = sessions90.filter { !it.startedAt.isBefore(weekStart) }.map { it.id }.toSet()
    val weekSets = muscleSets(sets90.filter { it.sessionId in weekIds })

    val rows = Exercises.selectAll().where {
        Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.toList()
    val visible = rows.map { it.toExercise() }
    val baseOf = rows.associate {
        it[Exercises.id] to it[Exercises.inferenceBaseExerciseId].takeIf { _ -> it[Exercises.ownerId] != null || it[Exercises.id] in BIG3_VARIATIONS }
    }
    val byId = visible.associateBy { it.id }
    val liftPrimary = lifts.mapValues { byId[it.value]?.primaryMuscle }

    val candidates = ArrayList<Pair<Double, AccessoryItem>>()
    for ((muscle, target) in WEEKLY_SET_TARGETS) {
        val done = weekSets[muscle] ?: 0.0
        val deficit = target - done
        if (deficit <= 0.0) continue
        val scored = visible.asSequence()
            .filter { it.primaryMuscle == muscle && it.id !in excluded }
            .filter { e -> avail == null || avail.possible(e.id, e.equipment) }
            .map { e ->
                val base = baseOf[e.id]
                val related = lifts.entries.firstOrNull { (_, exId) -> base != null && exId == base }?.key
                    ?: lifts.keys.firstOrNull { liftPrimary[it] == muscle }
                var score = deficit
                if (e.id in doneRecently) score += BONUS_DONE_RECENTLY
                if (related != null) score += BONUS_SAME_FAMILY
                score to AccessoryItem(
                    exerciseId = e.id, nameKo = e.nameKo, muscle = muscle,
                    reason = "최근 7일 ${MUSCLE_KO[muscle] ?: muscle} ${fmt(done)}/${fmt(target)}세트",
                    deficitSets = deficit, relatedLift = related,
                    atLocation = avail?.at(e.id, e.equipment), machineNames = avail?.machineNames(e.id),
                )
            }
            .sortedWith(compareByDescending<Pair<Double, AccessoryItem>> { it.first }.thenBy { LocationAvailability.rank(it.second.atLocation) }.thenBy { it.second.nameKo }.thenBy { it.second.exerciseId })
            .take(MAX_PER_MUSCLE)
        candidates += scored
    }
    val items = candidates
        .sortedWith(compareByDescending<Pair<Double, AccessoryItem>> { it.first }.thenByDescending { it.second.deficitSets }.thenBy { LocationAvailability.rank(it.second.atLocation) }.thenBy { it.second.nameKo })
        .take(limit).map { it.second }
    return AccessoryRecommendations(items)
}

/** v1.1 PRG-9. 경로는 /v1 아래 상대 경로 */
fun Route.recommendRoutes(config: AppConfig) {
    get("/recommendations/accessories") {
        val uid = call.userId
        val q = call.request.queryParameters
        val instanceId = q["instanceId"]?.let { Ids.parse(it, "instanceId") }
        val locationId = q["locationId"]?.let { Ids.parse(it, "locationId") }
        val limit = q["limit"]?.let { it.trim().toIntOrNull() ?: validation("limit must be an integer", "limit") }
        call.respond(dbQuery { accessoryRecommendations(uid, instanceId, locationId, limit) })
    }
}
