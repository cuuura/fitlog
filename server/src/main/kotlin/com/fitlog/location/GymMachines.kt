package com.fitlog.location

import com.fitlog.account.parseExerciseUnits
import com.fitlog.account.parseWeightStepProfile
import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.Ids
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.validation
import com.fitlog.engine.StepMode
import com.fitlog.engine.StepSource
import com.fitlog.engine.WeightStepProfile
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.UUID

/** 헬스장 보유 기구(contracts/v1.2/gym-equipment.md 2절) */
@Serializable
data class Machine(
    val id: String,
    val name: String,
    val kind: String = "OTHER",
    val exerciseIds: List<String> = emptyList(),
    val weightSteps: WeightStepProfile? = null,
    val note: String? = null,
)

/** 장소의 주소·좌표·지도 제공자(모두 선택). 전부 null 이면 위치 정보 없음 */
data class PlaceVals(
    val address: String? = null,
    val lat: Double? = null,
    val lng: Double? = null,
    val provider: String? = null,
    val placeId: String? = null,
)

const val MAX_MACHINES = 60
val MACHINE_KINDS = listOf("PIN", "PLATE_LOADED", "CABLE", "SMITH", "OTHER")

private val machinesSer = ListSerializer(Machine.serializer())

internal fun encodeMachines(m: List<Machine>): String = AppJson.encodeToString(machinesSer, m)

internal fun decodeMachines(text: String): List<Machine> =
    runCatching { AppJson.decodeFromString(machinesSer, text) }.getOrDefault(emptyList())

private fun JsonElement?.isAbsent() = this == null || this is JsonNull

private fun JsonObject.text(key: String, path: String, max: Int, min: Int = 1): String? {
    val e = this[key]
    if (e.isAbsent()) return null
    val p = e as? JsonPrimitive
    if (p == null || !p.isString) validation("$path.$key must be a string", "$path.$key")
    val s = p.content.trim()
    if (s.isEmpty()) return null
    if (s.length < min || s.length > max) validation("$path.$key must be $min..$max characters", "$path.$key")
    return s
}

/** place 객체 검증. 빈 객체면 전부 null(위치 정보 삭제) */
fun parsePlace(e: JsonElement, path: String = "place"): PlaceVals {
    val o = e as? JsonObject ?: validation("$path must be an object", path)
    val address = o.text("address", path, 200)
    fun coord(key: String, lim: Double): Double? {
        val v = o[key]
        if (v.isAbsent()) return null
        val p = v as? JsonPrimitive
        val d = if (p == null || p.isString) null else p.doubleOrNull
        if (d == null || !d.isFinite() || d < -lim || d > lim) validation("$path.$key must be a number between -$lim and $lim", "$path.$key")
        return BigDecimal.valueOf(d).setScale(6, RoundingMode.HALF_UP).toDouble()
    }
    val lat = coord("lat", 90.0)
    val lng = coord("lng", 180.0)
    if ((lat == null) != (lng == null)) validation("lat and lng must be given together", if (lat == null) "$path.lat" else "$path.lng")
    return PlaceVals(address, lat, lng, o.text("provider", path, 40), o.text("placeId", path, 200))
}

/** 기구 한 개의 모양 검증(DB 없이). id 가 없으면 새로 만든다 */
fun parseMachine(e: JsonElement, path: String): Machine {
    val o = e as? JsonObject ?: validation("$path must be an object", path)
    val id = o.text("id", path, 36)?.let { Ids.parse(it, "$path.id").toString() } ?: Ids.newId().toString()
    val name = o.text("name", path, 40) ?: validation("$path.name must be 1..40 characters", "$path.name")
    val kind = o.text("kind", path, 20) ?: "OTHER"
    if (kind !in MACHINE_KINDS) validation("$path.kind must be one of $MACHINE_KINDS", "$path.kind")
    val exIds = mutableListOf<String>()
    val exEl = o["exerciseIds"]
    if (!exEl.isAbsent()) {
        val arr = exEl as? JsonArray ?: validation("$path.exerciseIds must be an array", "$path.exerciseIds")
        if (arr.size > 20) validation("$path.exerciseIds must have at most 20 entries", "$path.exerciseIds")
        arr.forEachIndexed { j, v ->
            val p = v as? JsonPrimitive
            if (p == null || !p.isString) validation("$path.exerciseIds[$j] must be a UUID string", "$path.exerciseIds[$j]")
            val u = Ids.parse(p.content, "$path.exerciseIds[$j]").toString()
            if (u !in exIds) exIds += u
        }
    }
    val wsEl = o["weightSteps"]
    val ws = if (wsEl.isAbsent()) null else parseWeightStepProfile(wsEl!!, "$path.weightSteps")
    return Machine(id, name, kind, exIds, ws, o.text("note", path, 200))
}

fun parseMachines(e: JsonElement, path: String = "machines"): List<Machine> {
    val arr = e as? JsonArray ?: validation("$path must be an array", path)
    if (arr.size > MAX_MACHINES) validation("$path must have at most $MAX_MACHINES entries", path)
    return arr.mapIndexed { i, m -> parseMachine(m, "$path[$i]") }
}

/** 기구 목록의 장소 안 규칙 검증과 정리: 이름·id 중복, 보이는 종목만, 한 종목은 한 기구에만, 단계 단위 채움 */
fun Transaction.finalizeMachines(uid: UUID, list: List<Machine>, path: String = "machines"): List<Machine> {
    if (list.size > MAX_MACHINES) validation("$path must have at most $MAX_MACHINES entries", path)
    val seenNames = HashSet<String>()
    val seenIds = HashSet<String>()
    list.forEachIndexed { i, m ->
        if (!seenNames.add(m.name.lowercase())) validation("duplicate machine name '${m.name}'", "$path[$i].name")
        if (!seenIds.add(m.id)) validation("duplicate machine id", "$path[$i].id")
    }
    val all = list.flatMap { it.exerciseIds }.map { UUID.fromString(it) }.distinct()
    val visible = if (all.isEmpty()) emptySet() else Exercises.selectAll().where {
        (Exercises.id inList all) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.map { it[Exercises.id].toString() }.toSet()
    val units = if (list.none { it.weightSteps != null }) emptyMap() else
        UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
            ?.get(UserSettingsTable.exerciseUnits)?.let { parseExerciseUnits(it) }.orEmpty()
    val linked = HashMap<String, String>()
    return list.mapIndexed { i, m ->
        m.exerciseIds.forEachIndexed { j, ex ->
            if (ex !in visible) validation("unknown exercise (must be a built-in or your own exercise)", "$path[$i].exerciseIds[$j]")
            val other = linked[ex]
            if (other != null) validation("exercise already linked to machine '$other'", "$path[$i].exerciseIds[$j]")
            linked[ex] = m.name
        }
        val unit = m.exerciseIds.firstOrNull()?.let { units[it] } ?: "KG"
        m.copy(weightSteps = m.weightSteps?.normalized(unit))
    }
}

/** 현재 장소 기준 유효 중량 단계와 출처(gym-equipment.md 4절). 우선순위: 기구 > 종목별 > 덤벨 장소 */
fun Transaction.effectiveWeightSteps(
    uid: UUID,
    userSteps: Map<String, WeightStepProfile>,
    dumbbellCandidates: Set<String>,
): Pair<Map<String, WeightStepProfile>, Map<String, StepSource>> {
    val curId = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.currentLocationId)
    val loc = curId?.let {
        GymLocations.selectAll().where { (GymLocations.id eq it) and (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull() }.singleOrNull()
    }
    val steps = LinkedHashMap<String, WeightStepProfile>()
    val src = LinkedHashMap<String, StepSource>()
    userSteps.forEach { (k, v) -> steps[k] = v; src[k] = StepSource("EXERCISE") }
    if (loc == null) return steps to src
    val locId = loc[GymLocations.id].toString()
    val locName = loc[GymLocations.name]
    for (m in decodeMachines(loc[GymLocations.machines])) {
        val p = m.weightSteps ?: continue
        for (ex in m.exerciseIds) {
            steps[ex] = p
            src[ex] = StepSource("LOCATION_MACHINE", locId, locName, m.id, m.name)
        }
    }
    val dumbbells = runCatching {
        AppJson.decodeFromString(ListSerializer(Double.serializer()), loc[GymLocations.dumbbells])
    }.getOrDefault(emptyList()).filter { it > 0.0 }.map { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP).toDouble() }.distinct().sorted()
    if (dumbbells.isNotEmpty()) {
        val profile = WeightStepProfile(unit = "KG", mode = StepMode.LIST, values = dumbbells)
        if (WeightStepProfile.validate(profile, "dumbbells") == null) {
            for (ex in dumbbellCandidates) {
                if (ex in steps) continue
                steps[ex] = profile
                src[ex] = StepSource("LOCATION_DUMBBELLS", locId, locName)
            }
        }
    }
    return steps to src
}
