package com.fitlog.location

import com.fitlog.account.ensureSettings
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.exercise.EQUIPMENT_CODES
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

/** 원판 한 종류: 한 쌍 = 양쪽에 한 장씩. pairs 가 null 이면 장 수를 모름 = 충분히 있음(조합 계산에서 제한 없음) */
@Serializable
data class Plate(val kg: Double, val pairs: Int? = null)

/** 장소 점검 항목(gym-registration-fixes.md 5절). 서버가 계산해 응답에만 싣는다 */
@Serializable
data class ReviewItem(
    val code: String,
    val message: String,
    val machineId: String? = null,
    val suggestions: List<ExerciseSuggestion>? = null,
    val count: Int? = null,
)

/** 덤벨·원판 목록 상태 */
val LIST_STATUSES = listOf("COMPLETE", "PARTIAL", "UNKNOWN")

/** dumbbellRange: 범위를 덤벨 목록으로 펼친다. 최대 60개, 간격 0.5~10 */
const val MAX_RANGE_DUMBBELLS = 60

/** POST/PUT 본문 (v1.1 EXR-3). id 는 선택(POST 에서 생략하면 서버가 만든다) */
@Serializable
data class LocationInput(
    @Serializable(with = UUIDSerializer::class) val id: UUID? = null,
    val name: String,
    val isDefault: Boolean = false,
    val barKg: Double = 20.0,
    val plates: List<Plate> = emptyList(),
    val dumbbells: List<Double> = emptyList(),
    val equipment: List<String> = emptyList(),
    /** V29: 덤벨 범위 { fromKg, toKg, stepKg, extra? }. dumbbells 를 통째로 교체. dumbbells 와 같이 오면 400 */
    val dumbbellRange: JsonElement? = null,
    /** V29: COMPLETE | PARTIAL | UNKNOWN. 없으면 채널별 기본(범위=COMPLETE, MCP 목록=PARTIAL, 앱=COMPLETE) */
    val dumbbellsStatus: String? = null,
    val platesStatus: String? = null,
    /** V30: 장비·기구 목록 상태. 없으면 그대로(새 장소는 UNKNOWN) */
    val equipmentStatus: String? = null,
    val machinesStatus: String? = null,
    /** v1.2: 없으면 그대로(PUT)·빈 값(POST), `{}` 면 지움. JsonElement 로 받아 "없음"과 "빈 값"을 구분한다 */
    val place: JsonElement? = null,
    /** v1.2: 없으면 그대로(PUT)·빈 목록(POST), 있으면 통째로 교체 */
    val machines: JsonElement? = null,
)

@Serializable
data class Location(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val name: String,
    val isDefault: Boolean,
    val barKg: Double,
    val plates: List<Plate>,
    val dumbbells: List<Double>,
    val equipment: List<String>,
    /** V29 */
    val dumbbellsStatus: String = "UNKNOWN",
    val platesStatus: String = "UNKNOWN",
    /** V30 */
    val equipmentStatus: String = "UNKNOWN",
    val machinesStatus: String = "UNKNOWN",
    /** 원판 목록이 비어 있으면 "STANDARD"(표준 원판 기준으로 계산) */
    val platesAssumed: String? = null,
    val address: String? = null,
    val lat: Double? = null,
    val lng: Double? = null,
    val placeProvider: String? = null,
    val placeId: String? = null,
    val machines: List<Machine> = emptyList(),
    /** V29: 서버가 계산한 점검 목록 */
    val reviewItems: List<ReviewItem> = emptyList(),
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant,
)

/** POST /locations/{id}/copy 본문 */
@Serializable
data class LocationCopyInput(val name: String, val makeCurrent: Boolean = false)

const val MAX_LOCATIONS = 10

internal val platesSer = ListSerializer(Plate.serializer())
internal val dumbbellsSer = ListSerializer(Double.serializer())

private fun ResultRow.toLocation(machines: List<Machine>) = Location(
    id = this[GymLocations.id],
    name = this[GymLocations.name],
    isDefault = this[GymLocations.isDefault],
    barKg = this[GymLocations.barKg].toDouble(),
    plates = AppJson.decodeFromString(platesSer, this[GymLocations.plates]),
    platesAssumed = if (AppJson.decodeFromString(platesSer, this[GymLocations.plates]).isEmpty()) "STANDARD" else null,
    dumbbellsStatus = this[GymLocations.dumbbellsStatus],
    platesStatus = this[GymLocations.platesStatus],
    equipmentStatus = this[GymLocations.equipmentStatus],
    machinesStatus = this[GymLocations.machinesStatus],
    dumbbells = AppJson.decodeFromString(dumbbellsSer, this[GymLocations.dumbbells]),
    equipment = this[GymLocations.equipment],
    address = this[GymLocations.address],
    lat = this[GymLocations.lat]?.toDouble(),
    lng = this[GymLocations.lng]?.toDouble(),
    placeProvider = this[GymLocations.placeProvider],
    placeId = this[GymLocations.placeId],
    machines = machines,
    createdAt = this[GymLocations.createdAt],
    updatedAt = this[GymLocations.updatedAt],
)

/** 목록 상태 기본값(gym-registration-fixes.md 3절): 빈 목록 UNKNOWN, MCP(AI)가 넣은 목록 PARTIAL, 앱·범위·가져오기 COMPLETE */
internal fun defaultListStatus(nonEmpty: Boolean, channel: String): String =
    if (!nonEmpty) "UNKNOWN" else if (channel == SRC_AI) "PARTIAL" else "COMPLETE"

internal fun alive(uid: UUID) = (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull()

/** 내 장소(삭제 안 됨). 없으면 404. 트랜잭션 안에서 호출한다 */
fun Transaction.loadLocation(uid: UUID, id: UUID): Location =
    GymLocations.selectAll().where { alive(uid) and (GymLocations.id eq id) }.singleOrNull()
        ?.toLocation(attachRatios(uid, loadMachines(listOf(id))[id].orEmpty()))
        ?.let { attachReview(uid, listOf(it)).single() }
        ?: notFound("location not found")

/** 설정 currentLocationId 검증용: 내 장소가 맞는가. 아니면 400 */
fun Transaction.requireOwnLocation(uid: UUID, id: UUID, field: String) {
    val ok = GymLocations.selectAll().where { alive(uid) and (GymLocations.id eq id) }.any()
    if (!ok) validation("location not found", field)
}

internal fun LocationInput.validated(): LocationInput {
    val n = name.trim()
    if (n.isEmpty() || n.length > 40) validation("name must be 1..40 characters", "name")
    if (!barKg.isFinite() || barKg < 0.0 || barKg > 100.0) validation("barKg must be 0..100", "barKg")
    if (plates.size > 20) validation("plates must have at most 20 entries", "plates")
    plates.forEachIndexed { i, p ->
        if (!p.kg.isFinite() || p.kg <= 0.0 || p.kg > 100.0) validation("plates[$i].kg must be > 0 and <= 100", "plates[$i].kg")
        if (p.pairs != null && p.pairs !in 1..50) validation("plates[$i].pairs must be 1..50", "plates[$i].pairs")
    }
    if (plates.map { it.kg }.distinct().size != plates.size) validation("plates must not repeat the same kg", "plates")
    if (dumbbells.size > 100) validation("dumbbells must have at most 100 entries", "dumbbells")
    dumbbells.forEachIndexed { i, d ->
        if (!d.isFinite() || d <= 0.0 || d > 200.0) validation("dumbbells[$i] must be > 0 and <= 200", "dumbbells[$i]")
    }
    equipment.forEachIndexed { i, e ->
        if (e !in EQUIPMENT_CODES) validation("equipment[$i] must be one of $EQUIPMENT_CODES", "equipment[$i]")
    }
    dumbbellsStatus?.let { if (it !in LIST_STATUSES) validation("dumbbellsStatus must be one of $LIST_STATUSES", "dumbbellsStatus") }
    platesStatus?.let { if (it !in LIST_STATUSES) validation("platesStatus must be one of $LIST_STATUSES", "platesStatus") }
    equipmentStatus?.let { if (it !in LIST_STATUSES) validation("equipmentStatus must be one of $LIST_STATUSES", "equipmentStatus") }
    machinesStatus?.let { if (it !in LIST_STATUSES) validation("machinesStatus must be one of $LIST_STATUSES", "machinesStatus") }
    val range = dumbbellRange?.takeIf { it !is JsonNull }
    if (range != null && dumbbells.isNotEmpty()) validation("dumbbells and dumbbellRange cannot be sent together", "dumbbellRange")
    val list = if (range != null) expandDumbbellRange(range) else dumbbells
    return copy(
        dumbbellRange = null,
        dumbbellsStatus = dumbbellsStatus ?: if (range != null) "COMPLETE" else null,
        dumbbells = list.distinct().sorted(),
        name = n,
        barKg = BigDecimal.valueOf(barKg).setScale(2, RoundingMode.HALF_UP).toDouble(),
        plates = plates.sortedByDescending { it.kg },
        equipment = equipment.distinct(),
    )
}

/** 덤벨 범위 { fromKg, toKg, stepKg, extra? } 를 무게 목록으로 펼친다(최대 60개, 간격 0.5~10). 소수 둘째 자리 */
fun expandDumbbellRange(e: JsonElement, path: String = "dumbbellRange"): List<Double> {
    val o = e as? JsonObject ?: validation("$path must be an object", path)
    fun num(k: String): Double {
        val p = o[k] as? JsonPrimitive
        val d = if (p == null || p.isString) null else p.doubleOrNull
        if (d == null || !d.isFinite()) validation("$path.$k must be a number", "$path.$k")
        return d
    }
    val from = num("fromKg")
    val to = num("toKg")
    val step = num("stepKg")
    if (from <= 0.0 || from > 200.0) validation("$path.fromKg must be > 0 and <= 200", "$path.fromKg")
    if (to < from || to > 200.0) validation("$path.toKg must be >= fromKg and <= 200", "$path.toKg")
    if (step < 0.5 || step > 10.0) validation("$path.stepKg must be 0.5..10", "$path.stepKg")
    val out = sortedSetOf<Double>()
    val bd = { x: Double -> BigDecimal.valueOf(x).setScale(2, RoundingMode.HALF_UP).toDouble() }
    var k = 0
    while (true) {
        val v = bd(from + k * step)
        if (v > to + 1e-9) break
        out += v
        k++
        if (k > 1000) validation("$path expands to too many values", path)
    }
    when (val ex = o["extra"]) {
        null, is JsonNull -> {}
        is JsonArray -> ex.forEachIndexed { i, x ->
            val p = x as? JsonPrimitive
            val d = if (p == null || p.isString) null else p.doubleOrNull
            if (d == null || !d.isFinite() || d <= 0.0 || d > 200.0) validation("$path.extra[$i] must be > 0 and <= 200", "$path.extra[$i]")
            out += bd(d)
        }
        else -> validation("$path.extra must be an array", "$path.extra")
    }
    if (out.size > MAX_RANGE_DUMBBELLS) validation("$path expands to ${out.size} values (max $MAX_RANGE_DUMBBELLS)", path)
    return out.toList()
}

private fun Transaction.clearOtherDefaults(uid: UUID, keep: UUID, now: Instant) {
    GymLocations.update({ alive(uid) and (GymLocations.isDefault eq true) and (GymLocations.id neq keep) }) {
        it[isDefault] = false
        it[updatedAt] = now
    }
}

internal fun Location.placeVals() = PlaceVals(address, lat, lng, placeProvider, placeId)

/** 요청 본문의 place·machines 를 모양 검증해 돌려준다(없거나 null 이면 null = 그대로/빈 값) */
internal fun LocationInput.parsedPlace(): PlaceVals? = place?.takeIf { it !is JsonNull }?.let { parsePlace(it) }
internal fun LocationInput.parsedMachines(): List<Machine>? = machines?.takeIf { it !is JsonNull }?.let { parseMachines(it) }

/** 새 장소를 저장한다(input 은 validated). place·machines 가 null 이면 빈 값. 한도 409. 사용자 락은 호출자가 잡는다 */
internal fun Transaction.createLocation(uid: UUID, input: LocationInput, place: PlaceVals?, machines: List<Machine>?, channel: String = SRC_USER): Location {
    val count = GymLocations.selectAll().where { alive(uid) }.count()
    if (count >= MAX_LOCATIONS) throw ApiException(ErrorCode.CONFLICT, "at most $MAX_LOCATIONS locations per user", "locations")
    val id = input.id ?: Ids.newId()
    if (GymLocations.selectAll().where { GymLocations.id eq id }.any()) {
        throw ApiException(ErrorCode.CONFLICT, "location id already in use", "id")
    }
    val ms = finalizeMachines(uid, machines.orEmpty())
    val pl = place ?: PlaceVals()
    val now = Times.now()
    if (input.isDefault) clearOtherDefaults(uid, id, now)
    GymLocations.insert {
        it[GymLocations.id] = id
        it[userId] = uid
        it[name] = input.name
        it[isDefault] = input.isDefault
        it[barKg] = BigDecimal.valueOf(input.barKg)
        it[plates] = AppJson.encodeToString(platesSer, input.plates)
        it[dumbbells] = AppJson.encodeToString(dumbbellsSer, input.dumbbells)
        it[equipment] = input.equipment
        it[dumbbellsStatus] = input.dumbbellsStatus ?: defaultListStatus(input.dumbbells.isNotEmpty(), channel)
        it[platesStatus] = input.platesStatus ?: defaultListStatus(input.plates.isNotEmpty(), channel)
        it[equipmentStatus] = input.equipmentStatus ?: defaultListStatus(input.equipment.isNotEmpty(), channel)
        it[machinesStatus] = input.machinesStatus ?: "UNKNOWN"
        it[address] = pl.address
        it[lat] = pl.lat?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
        it[lng] = pl.lng?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
        it[placeProvider] = pl.provider
        it[placeId] = pl.placeId
        it[createdAt] = now
        it[updatedAt] = now
    }
    if (ms.isNotEmpty()) replaceMachines(uid, id, ms, source = channel)
    return loadLocation(uid, id)
}

/**
 * 장소 복제(contracts/v1.2/location-uses-bundle2-3.md 2-1): 지도 위치·주소는 비우고, 원판·덤벨·장비·기구(새 id)를 복사한다.
 * 기구의 종목 연결·단계·빈 무게는 그대로. 기본 장소 표시(isDefault)는 복사하지 않는다. 장소 개수 한도는 createLocation 이 검사한다.
 * 사용자 락은 호출자가 잡는다
 */
internal fun Transaction.copyLocation(uid: UUID, sourceId: UUID, name: String, channel: String = SRC_USER): Location {
    val src = loadLocation(uid, sourceId)
    val input = LocationInput(
        name = name, isDefault = false, barKg = src.barKg, plates = src.plates, dumbbells = src.dumbbells, equipment = src.equipment,
        dumbbellsStatus = src.dumbbellsStatus, platesStatus = src.platesStatus,
        equipmentStatus = src.equipmentStatus, machinesStatus = src.machinesStatus,
    ).validated()
    val machines = src.machines.map { it.copy(id = Ids.newId().toString(), locationId = null, updatedAt = null, ratios = null) }
    return createLocation(uid, input, null, machines, channel)
}

/** 장소를 갱신한다. 이름 등 기본 필드는 전체 교체, place·machines 는 null 이면 그대로. 사용자 락은 호출자가 잡는다 */
internal fun Transaction.replaceLocation(uid: UUID, id: UUID, input: LocationInput, place: PlaceVals?, machines: List<Machine>?, channel: String = SRC_USER): Location {
    val old = loadLocation(uid, id)
    val ms = machines?.let { finalizeMachines(uid, it) }
    val now = Times.now()
    if (input.isDefault) clearOtherDefaults(uid, id, now)
    GymLocations.update({ alive(uid) and (GymLocations.id eq id) }) {
        it[name] = input.name
        it[isDefault] = input.isDefault
        it[barKg] = BigDecimal.valueOf(input.barKg)
        it[plates] = AppJson.encodeToString(platesSer, input.plates)
        it[dumbbells] = AppJson.encodeToString(dumbbellsSer, input.dumbbells)
        it[equipment] = input.equipment
        // 상태를 안 보냈으면: 목록이 바뀐 경우에만 채널 기본값, 그대로면 지금 상태 유지
        it[dumbbellsStatus] = input.dumbbellsStatus ?: if (input.dumbbells == old.dumbbells) old.dumbbellsStatus else defaultListStatus(input.dumbbells.isNotEmpty(), channel)
        it[platesStatus] = input.platesStatus ?: if (input.plates == old.plates) old.platesStatus else defaultListStatus(input.plates.isNotEmpty(), channel)
        // 장비 상태: 보낸 값, 없으면 목록이 바뀐 경우에만 채널 기본값(덤벨과 같음). 기구 상태는 보낸 값만. MCP 의 PARTIAL 기본은 도구가 채워 보낸다
        it[equipmentStatus] = input.equipmentStatus ?: if (input.equipment == old.equipment) old.equipmentStatus else defaultListStatus(input.equipment.isNotEmpty(), channel)
        input.machinesStatus?.let { s -> it[machinesStatus] = s }
        if (place != null) {
            it[address] = place.address
            it[lat] = place.lat?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
            it[lng] = place.lng?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
            it[placeProvider] = place.provider
            it[placeId] = place.placeId
        }
        it[updatedAt] = now
    }
    if (ms != null) replaceMachines(uid, id, ms, source = channel)
    return loadLocation(uid, id)
}

/** REST DELETE 와 승인된 삭제 요청 공용: 소프트 삭제 + 현재 장소였다면 비움. 이미 삭제됐으면 false */
internal fun Transaction.softDeleteLocation(uid: UUID, id: UUID): Boolean {
    val row = GymLocations.selectAll().where { (GymLocations.id eq id) and (GymLocations.userId eq uid) }.singleOrNull()
        ?: notFound("location not found")
    if (row[GymLocations.deletedAt] != null) return false
    val now = Times.now()
    GymLocations.update({ GymLocations.id eq id }) {
        it[deletedAt] = now
        it[updatedAt] = now
        it[isDefault] = false
    }
    softDeleteMachinesOf(id, now)
    forgetLastMachineOf(uid, id)
    UserSettingsTable.update({ (UserSettingsTable.userId eq uid) and (UserSettingsTable.currentLocationId eq id) }) {
        it[currentLocationId] = null
        it[updatedAt] = now
    }
    return true
}

/** v1.1 (EXR-3) 운동 장소. 동기화 대상 아님. 경로는 /v1 아래 상대 경로 */
fun Route.locationRoutes(config: AppConfig) {
    get("/locations") {
        val uid = call.userId
        call.respond(
            dbQuery {
                val rows = GymLocations.selectAll().where { alive(uid) }
                    .orderBy(GymLocations.createdAt to SortOrder.ASC, GymLocations.id to SortOrder.ASC)
                    .toList()
                val ms = loadMachines(rows.map { it[GymLocations.id] })
                attachReview(uid, rows.map { it.toLocation(attachRatios(uid, ms[it[GymLocations.id]].orEmpty())) })
            },
        )
    }

    post("/locations") {
        val uid = call.userId
        val input = call.receive<LocationInput>().validated()
        val place = input.parsedPlace()
        val machines = input.parsedMachines()
        val saved = dbQuery {
            lockUser(uid)
            createLocation(uid, input, place, machines)
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    post("/locations/{id}/copy") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val body = call.receive<LocationCopyInput>()
        val saved = dbQuery {
            lockUser(uid)
            val copy = copyLocation(uid, id, body.name)
            if (body.makeCurrent) {
                ensureSettings(uid)
                UserSettingsTable.update({ UserSettingsTable.userId eq uid }) {
                    it[currentLocationId] = copy.id
                    it[updatedAt] = Times.now()
                }
            }
            copy
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    put("/locations/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val input = call.receive<LocationInput>().validated()
        if (input.id != null && input.id != id) validation("body id must match path id", "id")
        val place = input.parsedPlace()
        val machines = input.parsedMachines()
        val saved = dbQuery {
            lockUser(uid)
            replaceLocation(uid, id, input, place, machines)
        }
        call.respond(saved)
    }

    // gym-machine-stage1.md 3절: 기구 단위 API. 동시 편집에서 다른 기구를 덮어쓰지 않는다
    post("/locations/{id}/machines") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val body = call.receive<JsonElement>()
        val saved = dbQuery {
            lockUser(uid)
            createMachine(uid, id, body)
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    patch("/locations/{id}/machines/{machineId}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val mid = Ids.parse(call.parameters["machineId"])
        val body = call.receive<JsonElement>()
        val saved = dbQuery {
            lockUser(uid)
            patchMachine(uid, id, mid, body)
        }
        call.respond(saved)
    }

    // gym-registration-fixes.md 3-3: 사용자가 앱에서 AI 가 넣은 기구를 확인했다고 표시한다
    post("/locations/{id}/machines/verify") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val body = call.receive<JsonElement>()
        val saved = dbQuery {
            lockUser(uid)
            verifyMachines(uid, id, body)
        }
        call.respond(saved)
    }

    delete("/locations/{id}/machines/{machineId}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val mid = Ids.parse(call.parameters["machineId"])
        dbQuery {
            lockUser(uid)
            deleteMachine(uid, id, mid)
        }
        call.respond(HttpStatusCode.NoContent)
    }

    delete("/locations/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            lockUser(uid)
            softDeleteLocation(uid, id)
        }
        call.respond(HttpStatusCode.NoContent)
    }
}

/** 장소들에 점검 목록(reviewItems)을 계산해 붙인다(gym-registration-fixes.md 5절). 후보 찾기 도구는 필요할 때만 만든다 */
internal fun Transaction.attachReview(uid: UUID, locs: List<Location>): List<Location> {
    if (locs.isEmpty()) return locs
    val matcher = lazy { machineMatcher(uid) }
    val linked = locs.flatMap { l -> l.machines.filter { it.isoLateral }.flatMap { it.exerciseIds } }.distinct().map { UUID.fromString(it) }
    val perHand: Set<String> = if (linked.isEmpty()) emptySet() else
        Exercises.selectAll().where { (Exercises.id inList linked) and (Exercises.weightMeaning eq "PER_HAND") }.map { it[Exercises.id].toString() }.toSet()
    return locs.map { it.copy(reviewItems = computeReviewItems(it, perHand, matcher)) }
}

private fun fmtKg(x: Double) = if (x == Math.rint(x)) x.toLong().toString() else x.toString()

internal fun computeReviewItems(loc: Location, perHandIds: Set<String>, matcher: Lazy<MachineMatcher>): List<ReviewItem> {
    val out = mutableListOf<ReviewItem>()
    if (loc.dumbbells.isNotEmpty() && loc.dumbbellsStatus != "COMPLETE") {
        out += ReviewItem("DUMBBELLS_PARTIAL", "덤벨 목록이 일부일 수 있습니다(${fmtKg(loc.dumbbells.min())}~${fmtKg(loc.dumbbells.max())}kg). 이 범위 밖 무게는 목록을 쓰지 않고 기본 반올림합니다. 전부 맞으면 확인해 주세요.")
    }
    if (loc.dumbbells.isEmpty() && "DUMBBELL" in loc.equipment) {
        out += ReviewItem("DUMBBELLS_EMPTY", "덤벨이 있다고 했지만 덤벨 무게 목록이 없습니다. 있는 무게 범위를 알려 주세요(dumbbellRange).")
    }
    if (loc.equipment.isNotEmpty() && loc.equipmentStatus != "COMPLETE") {
        out += ReviewItem("EQUIPMENT_PARTIAL", "장비 목록이 일부일 수 있습니다. 확인 후 '전부'로 표시하세요(equipmentStatus COMPLETE).")
    }
    if (loc.machines.isNotEmpty() && loc.machinesStatus != "COMPLETE") {
        out += ReviewItem("MACHINES_PARTIAL", "기구 목록이 일부일 수 있습니다. 확인 후 '전부'로 표시하세요(machinesStatus COMPLETE).")
    }
    val needsPlates = "BARBELL" in loc.equipment || "SMITH" in loc.equipment || loc.machines.any { it.loadBasis == "PER_SIDE" || it.loadBasis == "TOTAL" }
    if (loc.plates.isEmpty() && needsPlates) {
        out += ReviewItem("PLATES_ASSUMED", "원판 목록이 없어 표준 원판 기준으로 계산합니다. 있는 원판을 알려 주세요.")
    }
    for (m in loc.machines) {
        if (m.exerciseIds.isEmpty()) {
            val sug = matcher.value.suggest(m.name, m.brand, m.model)
            out += ReviewItem("MACHINE_UNLINKED", "'${m.name}' 기구에 연결된 종목이 없습니다.", machineId = m.id, suggestions = sug.takeIf { it.isNotEmpty() })
        }
    }
    val unverified = loc.machines.count { it.source == SRC_AI && !it.verified }
    if (unverified > 0) out += ReviewItem("MACHINES_UNVERIFIED", "AI 가 추가·수정한 기구 ${unverified}개를 사용자가 아직 확인하지 않았습니다.", count = unverified)
    for (m in loc.machines) {
        if (m.isoLateral && m.exerciseIds.none { it in perHandIds }) {
            out += ReviewItem("ISO_LATERAL_NO_SINGLE", "'${m.name}' 은 좌우 독립 기구인데 한 손(PER_HAND) 종목이 연결돼 있지 않습니다. 한 팔씩 할 때 쓸 종목을 연결할 수 있습니다.", machineId = m.id)
        }
    }
    for (m in loc.machines) {
        if (m.isoLateral && (m.loadBasis == "PER_SIDE" || m.loadBasis == "TOTAL")) {
            out += ReviewItem("ISO_LATERAL_BASIS", "'${m.name}' 은 좌우 독립 기구입니다. 좌우 독립 기구는 한쪽 무게(PER_ARM)로 적는 것을 권장합니다.", machineId = m.id)
        }
    }
    return out
}

/** POST /locations/{id}/machines/verify: 본문 { machineIds: [..] } 또는 { all: true }. 확인한 기구가 들어 있는 장소를 돌려준다 */
internal fun Transaction.verifyMachines(uid: UUID, locationId: UUID, body: JsonElement): Location {
    val o = body as? JsonObject ?: validation("body must be an object", "body")
    val all = (o["all"] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull == true
    val idsEl = o["machineIds"]?.takeIf { it !is JsonNull }
    if (all == (idsEl != null)) validation("send exactly one of machineIds or all: true", "machineIds")
    val loc = loadLocation(uid, locationId)
    val targets: List<String> = if (all) loc.machines.map { it.id } else {
        val arr = idsEl as? JsonArray ?: validation("machineIds must be an array", "machineIds")
        if (arr.size > MAX_MACHINES) validation("machineIds must have at most $MAX_MACHINES entries", "machineIds")
        arr.mapIndexed { i, e ->
            val p = e as? JsonPrimitive
            if (p == null || !p.isString) validation("machineIds[$i] must be a UUID string", "machineIds[$i]")
            val u = Ids.parse(p.content, "machineIds[$i]").toString()
            if (loc.machines.none { it.id == u }) validation("machine not found in this location", "machineIds[$i]")
            u
        }.distinct()
    }
    val now = Times.now()
    val ids = targets.map { UUID.fromString(it) }
    if (ids.isNotEmpty()) {
        GymMachines.update({ (GymMachines.id inList ids) and (GymMachines.locationId eq locationId) and GymMachines.deletedAt.isNull() and GymMachines.verifiedAt.isNull() }) {
            it[verifiedAt] = now
            it[updatedAt] = now
        }
        GymLocations.update({ GymLocations.id eq locationId }) { it[updatedAt] = now }
    }
    return loadLocation(uid, locationId)
}
