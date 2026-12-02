package com.fitlog.location

import com.fitlog.account.ensureSettings
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.GymLocations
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
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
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

/** 원판 한 종류: 한 쌍 = 양쪽에 한 장씩 */
@Serializable
data class Plate(val kg: Double, val pairs: Int)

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
    val address: String? = null,
    val lat: Double? = null,
    val lng: Double? = null,
    val placeProvider: String? = null,
    val placeId: String? = null,
    val machines: List<Machine> = emptyList(),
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

internal fun alive(uid: UUID) = (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull()

/** 내 장소(삭제 안 됨). 없으면 404. 트랜잭션 안에서 호출한다 */
fun Transaction.loadLocation(uid: UUID, id: UUID): Location =
    GymLocations.selectAll().where { alive(uid) and (GymLocations.id eq id) }.singleOrNull()
        ?.toLocation(attachRatios(uid, loadMachines(listOf(id))[id].orEmpty()))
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
        if (p.pairs !in 1..50) validation("plates[$i].pairs must be 1..50", "plates[$i].pairs")
    }
    if (plates.map { it.kg }.distinct().size != plates.size) validation("plates must not repeat the same kg", "plates")
    if (dumbbells.size > 100) validation("dumbbells must have at most 100 entries", "dumbbells")
    dumbbells.forEachIndexed { i, d ->
        if (!d.isFinite() || d <= 0.0 || d > 200.0) validation("dumbbells[$i] must be > 0 and <= 200", "dumbbells[$i]")
    }
    equipment.forEachIndexed { i, e ->
        if (e !in EQUIPMENT_CODES) validation("equipment[$i] must be one of $EQUIPMENT_CODES", "equipment[$i]")
    }
    return copy(
        name = n,
        barKg = BigDecimal.valueOf(barKg).setScale(2, RoundingMode.HALF_UP).toDouble(),
        plates = plates.sortedByDescending { it.kg },
        dumbbells = dumbbells.distinct().sorted(),
        equipment = equipment.distinct(),
    )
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
internal fun Transaction.createLocation(uid: UUID, input: LocationInput, place: PlaceVals?, machines: List<Machine>?): Location {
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
        it[address] = pl.address
        it[lat] = pl.lat?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
        it[lng] = pl.lng?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
        it[placeProvider] = pl.provider
        it[placeId] = pl.placeId
        it[createdAt] = now
        it[updatedAt] = now
    }
    if (ms.isNotEmpty()) replaceMachines(uid, id, ms)
    return loadLocation(uid, id)
}

/**
 * 장소 복제(contracts/v1.2/location-uses-bundle2-3.md 2-1): 지도 위치·주소는 비우고, 원판·덤벨·장비·기구(새 id)를 복사한다.
 * 기구의 종목 연결·단계·빈 무게는 그대로. 기본 장소 표시(isDefault)는 복사하지 않는다. 장소 개수 한도는 createLocation 이 검사한다.
 * 사용자 락은 호출자가 잡는다
 */
internal fun Transaction.copyLocation(uid: UUID, sourceId: UUID, name: String): Location {
    val src = loadLocation(uid, sourceId)
    val input = LocationInput(
        name = name, isDefault = false, barKg = src.barKg, plates = src.plates, dumbbells = src.dumbbells, equipment = src.equipment,
    ).validated()
    val machines = src.machines.map { it.copy(id = Ids.newId().toString(), locationId = null, updatedAt = null, ratios = null) }
    return createLocation(uid, input, null, machines)
}

/** 장소를 갱신한다. 이름 등 기본 필드는 전체 교체, place·machines 는 null 이면 그대로. 사용자 락은 호출자가 잡는다 */
internal fun Transaction.replaceLocation(uid: UUID, id: UUID, input: LocationInput, place: PlaceVals?, machines: List<Machine>?): Location {
    loadLocation(uid, id)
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
        if (place != null) {
            it[address] = place.address
            it[lat] = place.lat?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
            it[lng] = place.lng?.let { v -> BigDecimal.valueOf(v).setScale(6, RoundingMode.HALF_UP) }
            it[placeProvider] = place.provider
            it[placeId] = place.placeId
        }
        it[updatedAt] = now
    }
    if (ms != null) replaceMachines(uid, id, ms)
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
                rows.map { it.toLocation(attachRatios(uid, ms[it[GymLocations.id]].orEmpty())) }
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
