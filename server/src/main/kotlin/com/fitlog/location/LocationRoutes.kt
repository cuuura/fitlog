package com.fitlog.location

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
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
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
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant,
)

const val MAX_LOCATIONS = 10

private val platesSer = ListSerializer(Plate.serializer())
private val dumbbellsSer = ListSerializer(Double.serializer())

private fun ResultRow.toLocation() = Location(
    id = this[GymLocations.id],
    name = this[GymLocations.name],
    isDefault = this[GymLocations.isDefault],
    barKg = this[GymLocations.barKg].toDouble(),
    plates = AppJson.decodeFromString(platesSer, this[GymLocations.plates]),
    dumbbells = AppJson.decodeFromString(dumbbellsSer, this[GymLocations.dumbbells]),
    equipment = this[GymLocations.equipment],
    createdAt = this[GymLocations.createdAt],
    updatedAt = this[GymLocations.updatedAt],
)

private fun alive(uid: UUID) = (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull()

/** 내 장소(삭제 안 됨). 없으면 404. 트랜잭션 안에서 호출한다 */
fun Transaction.loadLocation(uid: UUID, id: UUID): Location =
    GymLocations.selectAll().where { alive(uid) and (GymLocations.id eq id) }.singleOrNull()?.toLocation()
        ?: notFound("location not found")

/** 설정 currentLocationId 검증용: 내 장소가 맞는가. 아니면 400 */
fun Transaction.requireOwnLocation(uid: UUID, id: UUID, field: String) {
    val ok = GymLocations.selectAll().where { alive(uid) and (GymLocations.id eq id) }.any()
    if (!ok) validation("location not found", field)
}

private fun LocationInput.validated(): LocationInput {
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

/** v1.1 (EXR-3) 운동 장소. 동기화 대상 아님. 경로는 /v1 아래 상대 경로 */
fun Route.locationRoutes(config: AppConfig) {
    get("/locations") {
        val uid = call.userId
        call.respond(
            dbQuery {
                GymLocations.selectAll().where { alive(uid) }
                    .orderBy(GymLocations.createdAt to SortOrder.ASC, GymLocations.id to SortOrder.ASC)
                    .map { it.toLocation() }
            },
        )
    }

    post("/locations") {
        val uid = call.userId
        val input = call.receive<LocationInput>().validated()
        val saved = dbQuery {
            lockUser(uid)
            val count = GymLocations.selectAll().where { alive(uid) }.count()
            if (count >= MAX_LOCATIONS) throw ApiException(ErrorCode.CONFLICT, "at most $MAX_LOCATIONS locations per user", "locations")
            val id = input.id ?: Ids.newId()
            if (GymLocations.selectAll().where { GymLocations.id eq id }.any()) {
                throw ApiException(ErrorCode.CONFLICT, "location id already in use", "id")
            }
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
                it[createdAt] = now
                it[updatedAt] = now
            }
            loadLocation(uid, id)
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    put("/locations/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val input = call.receive<LocationInput>().validated()
        if (input.id != null && input.id != id) validation("body id must match path id", "id")
        val saved = dbQuery {
            lockUser(uid)
            loadLocation(uid, id)
            val now = Times.now()
            if (input.isDefault) clearOtherDefaults(uid, id, now)
            GymLocations.update({ alive(uid) and (GymLocations.id eq id) }) {
                it[name] = input.name
                it[isDefault] = input.isDefault
                it[barKg] = BigDecimal.valueOf(input.barKg)
                it[plates] = AppJson.encodeToString(platesSer, input.plates)
                it[dumbbells] = AppJson.encodeToString(dumbbellsSer, input.dumbbells)
                it[equipment] = input.equipment
                it[updatedAt] = now
            }
            loadLocation(uid, id)
        }
        call.respond(saved)
    }

    delete("/locations/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            lockUser(uid)
            val row = GymLocations.selectAll().where { (GymLocations.id eq id) and (GymLocations.userId eq uid) }.singleOrNull()
                ?: notFound("location not found")
            if (row[GymLocations.deletedAt] == null) {
                val now = Times.now()
                GymLocations.update({ GymLocations.id eq id }) {
                    it[deletedAt] = now
                    it[updatedAt] = now
                    it[isDefault] = false
                }
                // 현재 장소였다면 비운다
                UserSettingsTable.update({ (UserSettingsTable.userId eq uid) and (UserSettingsTable.currentLocationId eq id) }) {
                    it[currentLocationId] = null
                    it[updatedAt] = now
                }
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }
}
