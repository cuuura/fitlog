package com.fitlog.location

import com.fitlog.account.parseExerciseUnits
import com.fitlog.account.parseWeightStepProfile
import com.fitlog.core.memoized
import com.fitlog.core.userSettingsRow
import com.fitlog.core.ApiException
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachineExercises
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.notFound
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
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.batchInsert
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID

/**
 * 헬스장 보유 기구(contracts/v1.2/gym-machine-stage1.md 3절). gym_machine 표의 한 줄 + 연결 종목.
 * 장소 응답의 machines[] 와 기구 단위 API 응답이 같은 모양이다.
 */
@Serializable
data class Machine(
    val id: String,
    val locationId: String? = null,
    val name: String,
    val kind: String = "OTHER",
    val exerciseIds: List<String> = emptyList(),
    val weightSteps: WeightStepProfile? = null,
    /** 빈 무게(썰매·스미스 바). 0~500 kg */
    val emptyWeightKg: Double? = null,
    /** TOTAL(합계) | PER_SIDE(한쪽 원판만) | STACK(스택 숫자 그대로). null = 모름 */
    val loadBasis: String? = null,
    val note: String? = null,
    val position: Int = 0,
    /** V29: 제조사·모델(모르면 비움, 지어내지 않음) */
    val brand: String? = null,
    val model: String? = null,
    /** V29: 좌우 독립(iso-lateral) 기구 */
    val isoLateral: Boolean = false,
    /** V29: 만든·마지막으로 바꾼 경로 USER | AI | IMPORT, null = 모름(V29 이전). 응답 전용 */
    val source: String? = null,
    /** V29: 사용자가 앱에서 확인했는가(verified_at 있음). 응답 전용 */
    val verified: Boolean = false,
    /** 기구 4단계: 사용자 지정 비율 0.30~3.00(기준 기구 대비). null = 자동 */
    val ratioOverride: Double? = null,
    /** 기구 4단계: 계산된 비율(연결 종목마다, 응답 전용·저장 안 함). BARBELL 종목은 없음 */
    val ratios: List<ExerciseRatio>? = null,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant? = null,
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
val LOAD_BASES = listOf("TOTAL", "PER_SIDE", "STACK", "PER_ARM")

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

private fun parseUuidList(el: JsonElement?, path: String): List<String> {
    if (el.isAbsent()) return emptyList()
    val arr = el as? JsonArray ?: validation("$path must be an array", path)
    if (arr.size > 20) validation("$path must have at most 20 entries", path)
    val out = mutableListOf<String>()
    arr.forEachIndexed { j, v ->
        val p = v as? JsonPrimitive
        if (p == null || !p.isString) validation("$path[$j] must be a UUID string", "$path[$j]")
        val u = Ids.parse(p.content, "$path[$j]").toString()
        if (u !in out) out += u
    }
    return out
}

/** 기구 한 개의 모양 검증(DB 없이). id 가 없으면 새로 만든다 */
fun parseMachine(e: JsonElement, path: String): Machine {
    val o = e as? JsonObject ?: validation("$path must be an object", path)
    val id = o.text("id", path, 36)?.let { Ids.parse(it, "$path.id").toString() } ?: Ids.newId().toString()
    val name = o.text("name", path, 40) ?: validation("$path.name must be 1..40 characters", "$path.name")
    val kind = o.text("kind", path, 20) ?: "OTHER"
    if (kind !in MACHINE_KINDS) validation("$path.kind must be one of $MACHINE_KINDS", "$path.kind")
    val exIds = parseUuidList(o["exerciseIds"], "$path.exerciseIds")
    val wsEl = o["weightSteps"]
    val ws = if (wsEl.isAbsent()) null else parseWeightStepProfile(wsEl!!, "$path.weightSteps")
    val ewEl = o["emptyWeightKg"]
    val empty = if (ewEl.isAbsent()) null else {
        val p = ewEl as? JsonPrimitive
        val d = if (p == null || p.isString) null else p.doubleOrNull
        if (d == null || !d.isFinite() || d < 0.0 || d > 500.0) validation("$path.emptyWeightKg must be a number between 0 and 500", "$path.emptyWeightKg")
        BigDecimal.valueOf(d).setScale(2, RoundingMode.HALF_UP).toDouble()
    }
    val basis = o.text("loadBasis", path, 20)
    if (basis != null && basis !in LOAD_BASES) validation("$path.loadBasis must be one of $LOAD_BASES", "$path.loadBasis")
    val brand = o.text("brand", path, 40)
    val model = o.text("model", path, 60)
    val isoEl = o["isoLateral"]
    val isoLateral = if (isoEl.isAbsent()) false else (isoEl as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
        ?: validation("$path.isoLateral must be a boolean", "$path.isoLateral")
    val posEl = o["position"]
    val pos = if (posEl.isAbsent()) 0 else {
        val p = posEl as? JsonPrimitive
        val n = if (p == null || p.isString) null else p.intOrNull
        if (n == null || n < 0 || n > 1000) validation("$path.position must be an integer between 0 and 1000", "$path.position")
        n
    }
    val roEl = o["ratioOverride"]
    val ratioOverride = if (roEl.isAbsent()) null else {
        val p = roEl as? JsonPrimitive
        val d = if (p == null || p.isString) null else p.doubleOrNull
        if (d == null || !d.isFinite() || d < RATIO_MIN - 1e-9 || d > RATIO_MAX + 1e-9) validation("$path.ratioOverride must be a number between $RATIO_MIN and $RATIO_MAX", "$path.ratioOverride")
        round2(d.coerceIn(RATIO_MIN, RATIO_MAX))
    }
    return Machine(
        id = id, name = name, kind = kind, exerciseIds = exIds, weightSteps = ws,
        emptyWeightKg = empty, loadBasis = basis, note = o.text("note", path, 200), position = pos, ratioOverride = ratioOverride,
        brand = brand, model = model, isoLateral = isoLateral,
    )
}

fun parseMachines(e: JsonElement, path: String = "machines"): List<Machine> {
    val arr = e as? JsonArray ?: validation("$path must be an array", path)
    if (arr.size > MAX_MACHINES) validation("$path must have at most $MAX_MACHINES entries", path)
    return arr.mapIndexed { i, m -> parseMachine(m, "$path[$i]") }
}

private val MACHINE_META_KEYS = setOf("id", "locationId", "updatedAt", "exerciseNames", "preview", "ratios", "source", "verified")

/**
 * 기존 기구 위에 보낸 필드만 덮어쓴 JSON 을 만든다(REST PATCH 와 MCP save_location 공용).
 * null 은 그 필드를 지운다. addExerciseIds·removeExerciseIds 는 exerciseIds 와 같이 올 수 없다(400).
 */
fun mergeMachineJson(base: Machine, patch: JsonObject, path: String): JsonObject {
    val patchKeys = patch.keys
    val hasEx = "exerciseIds" in patchKeys
    val hasAdd = patch["addExerciseIds"].let { it != null && it !is JsonNull }
    val hasRemove = patch["removeExerciseIds"].let { it != null && it !is JsonNull }
    if (hasEx && (hasAdd || hasRemove)) validation("exerciseIds cannot be combined with addExerciseIds/removeExerciseIds", "$path.exerciseIds")
    val merged = LinkedHashMap<String, JsonElement>(AppJson.encodeToJsonElement(Machine.serializer(), base) as JsonObject)
    for ((k, v) in patch) {
        if (k in MACHINE_META_KEYS || k == "addExerciseIds" || k == "removeExerciseIds") continue
        if (v is JsonNull) merged.remove(k) else merged[k] = v
    }
    if (hasAdd || hasRemove) {
        val add = if (hasAdd) parseUuidList(patch["addExerciseIds"], "$path.addExerciseIds") else emptyList()
        val rem = if (hasRemove) parseUuidList(patch["removeExerciseIds"], "$path.removeExerciseIds").toSet() else emptySet()
        val next = (base.exerciseIds.filter { it !in rem } + add).distinct()
        merged["exerciseIds"] = JsonArray(next.map { JsonPrimitive(it) })
    }
    merged["id"] = JsonPrimitive(base.id)
    merged.remove("ratios")
    return JsonObject(merged)
}

/** 보이는 종목만 연결할 수 있다. 오류 경로는 [path].exerciseIds[j] */
private fun Transaction.checkVisibleExercises(uid: UUID, ids: List<String>, pathOf: (Int, Int) -> String, list: List<Machine>) {
    val all = ids.map { UUID.fromString(it) }.distinct()
    if (all.isEmpty()) return
    val visible = Exercises.selectAll().where {
        (Exercises.id inList all) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.map { it[Exercises.id].toString() }.toSet()
    list.forEachIndexed { i, m ->
        m.exerciseIds.forEachIndexed { j, ex ->
            if (ex !in visible) validation("unknown exercise (must be a built-in or your own exercise)", pathOf(i, j))
        }
    }
}

/**
 * 기구 목록의 장소 안 규칙 검증과 정리: 이름·id 중복, 보이는 종목만, 단계 단위 채움.
 * (1단계부터 한 종목을 여러 기구에 연결할 수 있다)
 */
fun Transaction.finalizeMachines(uid: UUID, list: List<Machine>, path: String = "machines"): List<Machine> {
    if (list.size > MAX_MACHINES) validation("$path must have at most $MAX_MACHINES entries", path)
    val seenNames = HashSet<String>()
    val seenIds = HashSet<String>()
    list.forEachIndexed { i, m ->
        if (!seenNames.add(m.name.lowercase())) validation("duplicate machine name '${m.name}'", "$path[$i].name")
        if (!seenIds.add(m.id)) validation("duplicate machine id", "$path[$i].id")
    }
    checkVisibleExercises(uid, list.flatMap { it.exerciseIds }, { i, j -> "$path[$i].exerciseIds[$j]" }, list)
    val units = if (list.none { it.weightSteps != null }) emptyMap() else
        UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
            ?.get(UserSettingsTable.exerciseUnits)?.let { parseExerciseUnits(it) }.orEmpty()
    return list.map { m ->
        val unit = m.exerciseIds.firstOrNull()?.let { units[it] } ?: "KG"
        m.copy(weightSteps = m.weightSteps?.normalized(unit))
    }
}

// ---------------------------------------------------------------- gym_machine 표 읽기·쓰기

private fun encodeSteps(p: WeightStepProfile): String = AppJson.encodeToString(WeightStepProfile.serializer(), p)

internal fun decodeSteps(text: String?): WeightStepProfile? =
    text?.let { runCatching { AppJson.decodeFromString(WeightStepProfile.serializer(), it) }.getOrNull() }

/** 장소들의 살아 있는 기구(position·생성 순). 연결 종목은 종목 id 순 */
fun Transaction.loadMachines(locationIds: Collection<UUID>): Map<UUID, List<Machine>> {
    if (locationIds.isEmpty()) return emptyMap()
    val rows = GymMachines.selectAll().where { (GymMachines.locationId inList locationIds.toList()) and GymMachines.deletedAt.isNull() }
        .orderBy(GymMachines.position to SortOrder.ASC, GymMachines.createdAt to SortOrder.ASC, GymMachines.id to SortOrder.ASC)
        .toList()
    if (rows.isEmpty()) return emptyMap()
    val links = GymMachineExercises.selectAll().where { GymMachineExercises.machineId inList rows.map { it[GymMachines.id] } }
        .map { it[GymMachineExercises.machineId] to it[GymMachineExercises.exerciseId].toString() }
        .groupBy({ it.first }, { it.second })
    return rows.map { r ->
        r[GymMachines.locationId] to Machine(
            id = r[GymMachines.id].toString(),
            locationId = r[GymMachines.locationId].toString(),
            name = r[GymMachines.name],
            kind = r[GymMachines.kind],
            exerciseIds = links[r[GymMachines.id]].orEmpty().sorted(),
            weightSteps = decodeSteps(r[GymMachines.weightSteps]),
            emptyWeightKg = r[GymMachines.emptyWeightKg]?.toDouble(),
            loadBasis = r[GymMachines.loadBasis],
            note = r[GymMachines.note],
            position = r[GymMachines.position],
            ratioOverride = r[GymMachines.ratioOverride]?.toDouble(),
            brand = r[GymMachines.brand],
            model = r[GymMachines.model],
            isoLateral = r[GymMachines.isoLateral],
            source = r[GymMachines.sourceCol],
            verified = r[GymMachines.verifiedAt] != null,
            updatedAt = r[GymMachines.updatedAt],
        )
    }.groupBy({ it.first }, { it.second })
}

/** 살아 있는 내 기구 한 개. 장소가 맞지 않거나 없으면 404 */
fun Transaction.loadMachine(uid: UUID, locationId: UUID, machineId: UUID): Machine =
    loadMachines(listOf(locationId))[locationId].orEmpty().firstOrNull { it.id == machineId.toString() }
        ?.takeIf { GymMachines.selectAll().where { (GymMachines.id eq machineId) and (GymMachines.userId eq uid) }.any() }
        ?.let { attachRatios(uid, listOf(it)).single() }
        ?: notFound("machine not found")

private fun Transaction.setLinks(machineId: UUID, exerciseIds: List<String>) {
    GymMachineExercises.deleteWhere { GymMachineExercises.machineId eq machineId }
    if (exerciseIds.isNotEmpty()) {
        GymMachineExercises.batchInsert(exerciseIds, shouldReturnGeneratedValues = false) {
            this[GymMachineExercises.machineId] = machineId
            this[GymMachineExercises.exerciseId] = UUID.fromString(it)
        }
    }
}

private fun same(a: Machine, b: Machine) =
    a.copy(locationId = null, updatedAt = null, ratios = null, source = null, verified = false, exerciseIds = a.exerciseIds.sorted()) ==
        b.copy(locationId = null, updatedAt = null, ratios = null, source = null, verified = false, exerciseIds = b.exerciseIds.sorted())

/** 기구를 만들거나 바꾼 경로(gym-registration-fixes.md 3-3): 앱(REST)은 USER + 확인됨, MCP 는 AI + 확인 안 됨 */
const val SRC_USER = "USER"
const val SRC_AI = "AI"
const val SRC_IMPORT = "IMPORT"

private fun ratioOverrideDb(v: Double?): BigDecimal? = v?.let { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP) }

/**
 * 장소의 기구를 보낸 목록으로 맞춘다(finalizeMachines 를 거친 목록). 보낸 id 는 갱신(삭제됐던 것은 되살림),
 * 새 id 는 추가, 빠진 기구는 소프트 삭제. position 은 목록 순서. 사용자 락은 호출자가 잡는다
 */
fun Transaction.replaceMachines(uid: UUID, locationId: UUID, list: List<Machine>, path: String = "machines", source: String = SRC_USER) {
    val now = Times.now()
    val current = loadMachines(listOf(locationId))[locationId].orEmpty().associateBy { it.id }
    val keep = list.map { it.id }.toSet()
    val gone = current.keys.filter { it !in keep }.map { UUID.fromString(it) }
    if (gone.isNotEmpty()) {
        GymMachines.update({ GymMachines.id inList gone }) {
            it[deletedAt] = now
            it[updatedAt] = now
        }
    }
    // 이름을 서로 바꾸는 요청도 유니크 인덱스에 걸리지 않게, 이름이 바뀌는 기구는 먼저 임시 이름(id)으로 비운다
    list.forEach { m ->
        val old = current[m.id]
        if (old != null && !old.name.equals(m.name, ignoreCase = true)) {
            GymMachines.update({ GymMachines.id eq UUID.fromString(m.id) }) { it[name] = m.id }
        }
    }
    list.forEachIndexed { i, m ->
        val mid = UUID.fromString(m.id)
        val withPos = m.copy(position = i)
        val old = current[m.id]
        if (old != null && same(old, withPos)) return@forEachIndexed
        val row = GymMachines.selectAll().where { GymMachines.id eq mid }.singleOrNull()
        if (row != null && (row[GymMachines.userId] != uid || row[GymMachines.locationId] != locationId)) {
            throw ApiException(ErrorCode.CONFLICT, "machine id already in use", "$path[$i].id")
        }
        fun fill(b: org.jetbrains.exposed.sql.statements.UpdateBuilder<*>) {
            b[GymMachines.name] = withPos.name
            b[GymMachines.kind] = withPos.kind
            b[GymMachines.weightSteps] = withPos.weightSteps?.let(::encodeSteps)
            b[GymMachines.emptyWeightKg] = withPos.emptyWeightKg?.let { v -> BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP) }
            b[GymMachines.loadBasis] = withPos.loadBasis
            b[GymMachines.note] = withPos.note
            b[GymMachines.position] = withPos.position
            b[GymMachines.ratioOverride] = ratioOverrideDb(withPos.ratioOverride)
            b[GymMachines.brand] = withPos.brand
            b[GymMachines.model] = withPos.model
            b[GymMachines.isoLateral] = withPos.isoLateral
            b[GymMachines.sourceCol] = source
            b[GymMachines.verifiedAt] = if (source == SRC_USER) now else null
            b[GymMachines.updatedAt] = now
            b[GymMachines.deletedAt] = null
        }
        if (row != null) GymMachines.update({ GymMachines.id eq mid }) { fill(it) }
        else GymMachines.insert {
            it[GymMachines.id] = mid
            it[GymMachines.userId] = uid
            it[GymMachines.locationId] = locationId
            it[createdAt] = now
            fill(it)
        }
        if (old == null || old.exerciseIds.sorted() != withPos.exerciseIds.sorted()) setLinks(mid, withPos.exerciseIds)
    }
}

/** 장소 소프트 삭제 때 그 장소의 기구도 같이 소프트 삭제 */
fun Transaction.softDeleteMachinesOf(locationId: UUID, now: Instant) {
    GymMachines.update({ (GymMachines.locationId eq locationId) and GymMachines.deletedAt.isNull() }) {
        it[deletedAt] = now
        it[updatedAt] = now
    }
}

private fun Transaction.requireFreeName(locationId: UUID, name: String, exceptId: UUID?, path: String) {
    val clash = GymMachines.selectAll().where {
        (GymMachines.locationId eq locationId) and GymMachines.deletedAt.isNull() and
            (org.jetbrains.exposed.sql.LowerCase(GymMachines.name) eq name.lowercase()) and
            (if (exceptId == null) org.jetbrains.exposed.sql.Op.TRUE else (GymMachines.id neq exceptId))
    }.any()
    if (clash) validation("duplicate machine name '$name'", "$path.name")
}

/** POST /locations/{id}/machines: 한 개 추가. position 을 안 주면 맨 뒤 */
fun Transaction.createMachine(uid: UUID, locationId: UUID, body: JsonElement): Machine {
    loadLocation(uid, locationId)
    val m0 = parseMachine(body, "body")
    val givenPos = (body as JsonObject)["position"].let { !it.isAbsent() }
    val current = loadMachines(listOf(locationId))[locationId].orEmpty()
    if (current.size >= MAX_MACHINES) throw ApiException(ErrorCode.CONFLICT, "at most $MAX_MACHINES machines per location", "machines")
    val m = finalizeMachines(uid, listOf(m0), "body").single()
    val mid = UUID.fromString(m.id)
    if (GymMachines.selectAll().where { GymMachines.id eq mid }.any()) {
        throw ApiException(ErrorCode.CONFLICT, "machine id already in use", "id")
    }
    requireFreeName(locationId, m.name, null, "body")
    val now = Times.now()
    val pos = if (givenPos) m.position else (current.maxOfOrNull { it.position } ?: -1) + 1
    GymMachines.insert {
        it[id] = mid
        it[userId] = uid
        it[GymMachines.locationId] = locationId
        it[name] = m.name
        it[kind] = m.kind
        it[weightSteps] = m.weightSteps?.let(::encodeSteps)
        it[emptyWeightKg] = m.emptyWeightKg?.let { v -> BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP) }
        it[loadBasis] = m.loadBasis
        it[note] = m.note
        it[position] = pos
        it[ratioOverride] = ratioOverrideDb(m.ratioOverride)
        it[brand] = m.brand
        it[model] = m.model
        it[isoLateral] = m.isoLateral
        it[sourceCol] = SRC_USER
        it[verifiedAt] = now
        it[createdAt] = now
        it[updatedAt] = now
    }
    setLinks(mid, m.exerciseIds)
    touchLocation(locationId, now)
    return loadMachine(uid, locationId, mid)
}

/** PATCH /locations/{id}/machines/{machineId}: 본문에 있는 필드만 바꾼다 */
fun Transaction.patchMachine(uid: UUID, locationId: UUID, machineId: UUID, body: JsonElement): Machine {
    loadLocation(uid, locationId)
    val patch = body as? JsonObject ?: validation("body must be an object", "body")
    val base = loadMachine(uid, locationId, machineId)
    (patch["id"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.let {
        if (!it.equals(base.id, ignoreCase = true)) validation("body id must match path id", "id")
    }
    val merged = mergeMachineJson(base, patch, "body")
    val m = finalizeMachines(uid, listOf(parseMachine(merged, "body")), "body").single()
    requireFreeName(locationId, m.name, machineId, "body")
    val now = Times.now()
    GymMachines.update({ GymMachines.id eq machineId }) {
        it[name] = m.name
        it[kind] = m.kind
        it[weightSteps] = m.weightSteps?.let(::encodeSteps)
        it[emptyWeightKg] = m.emptyWeightKg?.let { v -> BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP) }
        it[loadBasis] = m.loadBasis
        it[note] = m.note
        it[position] = m.position
        it[ratioOverride] = ratioOverrideDb(m.ratioOverride)
        it[brand] = m.brand
        it[model] = m.model
        it[isoLateral] = m.isoLateral
        it[sourceCol] = SRC_USER
        it[verifiedAt] = now
        it[updatedAt] = now
    }
    if (base.exerciseIds.sorted() != m.exerciseIds.sorted()) setLinks(machineId, m.exerciseIds)
    touchLocation(locationId, now)
    return loadMachine(uid, locationId, machineId)
}

/** DELETE /locations/{id}/machines/{machineId}: 소프트 삭제 */
fun Transaction.deleteMachine(uid: UUID, locationId: UUID, machineId: UUID) {
    loadLocation(uid, locationId)
    loadMachine(uid, locationId, machineId)
    val now = Times.now()
    GymMachines.update({ GymMachines.id eq machineId }) {
        it[deletedAt] = now
        it[updatedAt] = now
    }
    touchLocation(locationId, now)
}

private fun Transaction.touchLocation(locationId: UUID, now: Instant) {
    GymLocations.update({ GymLocations.id eq locationId }) { it[updatedAt] = now }
}

// ---------------------------------------------------------------- 처방 단계

/** user_settings.last_machine: { "<locationId>": { "<exerciseId>": "<machineId>" } } */
internal fun parseLastMachine(text: String): Map<String, Map<String, String>> =
    runCatching { AppJson.decodeFromString(kotlinx.serialization.builtins.MapSerializer(String.serializer(), kotlinx.serialization.builtins.MapSerializer(String.serializer(), String.serializer())), text) }
        .getOrDefault(emptyMap())

/** 계획 계산에 쓰는 한 장소의 기구 정보: 종목 id → 연결 기구(position 순), 그 장소·종목의 마지막 기구 id */
class MachineContext(
    val locationId: UUID,
    val locationName: String,
    val dumbbellsJson: String,
    val byExercise: Map<String, List<Machine>>,
    val last: Map<String, String>,
    /** 기구 4단계: 이 장소 기구들의 기준 기구 대비 비율 계산 자료 */
    val book: RatioBook = RatioBook.EMPTY,
    /** V29: 덤벨 목록 상태 COMPLETE | PARTIAL | UNKNOWN. COMPLETE 가 아니면 목록 범위 안에서만 목록을 쓴다(gym-registration-fixes.md 2절) */
    val dumbbellsStatus: String = "COMPLETE",
    /** plate-loadout.md: 이 장소의 원판(비어 있으면 미등록)과 바벨 무게 */
    val plates: List<Plate> = emptyList(),
    val barKg: Double = 20.0,
) {
    /** 종목에 연결된 기구 중 고른 것(contracts/v1.2/gym-machine-stage2.md 1-2절): LAST_USED > ONLY > FIRST */
    fun choose(exerciseId: String): Pair<Machine, String>? {
        val cands = byExercise[exerciseId].orEmpty()
        if (cands.isEmpty()) return null
        last[exerciseId]?.let { id -> cands.firstOrNull { it.id == id } }?.let { return it to "LAST_USED" }
        return if (cands.size == 1) cands[0] to "ONLY" else cands[0] to "FIRST"
    }
}

/**
 * 기구 기준 장소를 읽는다. [locationId] 가 null 이면 설정의 현재 장소(없거나 삭제됐으면 null),
 * 주면 그 장소(내 살아 있는 장소가 아니면 400). 설정은 바꾸지 않는다.
 */
fun Transaction.machineContext(uid: UUID, locationId: UUID? = null): MachineContext? =
    memoized(Triple("machine_context", uid, locationId)) { loadMachineContext(uid, locationId) }

private fun Transaction.loadMachineContext(uid: UUID, locationId: UUID?): MachineContext? {
    val settings = userSettingsRow(uid)
    val locId = locationId ?: settings?.get(UserSettingsTable.currentLocationId) ?: return null
    val loc = GymLocations.selectAll().where { (GymLocations.id eq locId) and (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull() }.singleOrNull()
        ?: if (locationId != null) validation("unknown location", "locationId") else return null
    val last = settings?.get(UserSettingsTable.lastMachine)?.let(::parseLastMachine)?.get(locId.toString()).orEmpty()
    val byExercise = LinkedHashMap<String, MutableList<Machine>>()
    loadMachines(listOf(locId))[locId].orEmpty().forEach { m -> m.exerciseIds.forEach { ex -> byExercise.getOrPut(ex) { mutableListOf() } += m } }
    val book = ratioBook(uid, byExercise.keys, byExercise.values.flatten().map { UUID.fromString(it.id) })
    return MachineContext(locId, loc[GymLocations.name], loc[GymLocations.dumbbells], byExercise, last, book, loc[GymLocations.dumbbellsStatus],
        runCatching { AppJson.decodeFromString(platesSer, loc[GymLocations.plates]) }.getOrDefault(emptyList()),
        loc[GymLocations.barKg].toDouble())
}

/**
 * 장소 기준 유효 중량 단계와 출처(gym-equipment.md 4절 + gym-machine-stage1·2.md).
 * 우선순위: 기구 > 종목별 > 덤벨 장소. 한 종목에 연결 기구가 여럿이면 last_machine 의 기구, 없으면 position 이 가장 작은 기구(계획의 machine 과 같은 기구).
 * 그 기구에 단계가 없으면 다른 기구 것을 빌리지 않는다(종목별 → 덤벨 → 기본 반올림)
 * [locationId] 가 null 이면 현재 장소
 */
fun Transaction.effectiveWeightSteps(
    uid: UUID,
    userSteps: Map<String, WeightStepProfile>,
    dumbbellCandidates: Set<String>,
    locationId: UUID? = null,
): Pair<Map<String, WeightStepProfile>, Map<String, StepSource>> =
    effectiveWeightSteps(machineContext(uid, locationId), userSteps, dumbbellCandidates)

/** 읽어 둔 장소 기구 정보([mc], 없으면 null)로 계산하는 본체 */
fun effectiveWeightSteps(
    mc: MachineContext?,
    userSteps: Map<String, WeightStepProfile>,
    dumbbellCandidates: Set<String>,
    /** COMPLETE 가 아닌 덤벨 목록의 범위 밖 무게를 기본 반올림할 단계(kg). 보통 사용자 최소 원판 단위 */
    fallbackStepKg: Double? = null,
    /** plate-loadout.md 2절: 연결 기구 없는 BARBELL 종목 후보(원판 TOTAL 규칙). LB 종목은 원판 보정을 하지 않는다 */
    barbellCandidates: Set<String> = emptySet(),
    lbExerciseIds: Set<String> = emptySet(),
): Pair<Map<String, WeightStepProfile>, Map<String, StepSource>> {
    val steps = LinkedHashMap<String, WeightStepProfile>()
    val src = LinkedHashMap<String, StepSource>()
    userSteps.forEach { (k, v) -> steps[k] = v; src[k] = StepSource("EXERCISE") }
    if (mc == null) return steps to src
    val locId = mc.locationId.toString()
    val locName = mc.locationName
    for (ex in mc.byExercise.keys) {
        // 고른 기구(계획의 machine)를 그대로 따른다. 그 기구에 단계가 없으면 다른 기구 것을 빌리지 않고 종목별 → 덤벨 → 기본 반올림으로 둔다
        val m = mc.choose(ex)?.first?.takeIf { it.weightSteps != null } ?: continue
        steps[ex] = m.weightSteps!!
        src[ex] = StepSource("LOCATION_MACHINE", locId, locName, m.id, m.name)
    }
    // 장소 원판(plate-loadout.md 2절): 기구 단계·종목별 단계가 없는 원판 장착 종목. 덤벨보다 먼저
    if (mc.plates.isNotEmpty()) {
        for ((ex, t) in plateTargets(mc, barbellCandidates, lbExerciseIds)) {
            if (ex in steps) continue
            val spec = plateSpecOf(mc, t)
            val values = com.fitlog.engine.PlateLoadout.of(spec).values().filter { it > 0.0 }
            if (values.isEmpty()) continue
            steps[ex] = WeightStepProfile(unit = "KG", mode = StepMode.LIST, values = values)
            src[ex] = StepSource("LOCATION_PLATES", locId, locName, t.machineId, t.machineName, plateListLabel(spec))
        }
    }
    val dumbbells = runCatching {
        AppJson.decodeFromString(ListSerializer(Double.serializer()), mc.dumbbellsJson)
    }.getOrDefault(emptyList()).filter { it > 0.0 }.map { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP).toDouble() }.distinct().sorted()
    if (dumbbells.isNotEmpty()) {
        // PARTIAL·UNKNOWN: 목록 최솟값~최댓값 안의 무게만 목록으로 내리고 밖은 기본 반올림(WeightStepProfile.fallbackStepKg)
        val partial = mc.dumbbellsStatus != "COMPLETE"
        val profile = WeightStepProfile(
            unit = "KG", mode = StepMode.LIST, values = dumbbells,
            fallbackStepKg = if (partial) (fallbackStepKg?.takeIf { it > 0.0 } ?: com.fitlog.account.DEFAULT_MIN_PLATE_STEP_KG) else null,
        )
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


/** plate-loadout.md 2절: 원판 보정 대상 종목의 기준(원판 목록은 보지 않는다) */
internal class PlateTarget(val basis: com.fitlog.engine.PlateBasis, val emptyKg: Double, val machineId: String? = null, val machineName: String? = null)

/**
 * 원판 보정 대상: 연결 기구(계획의 machine)에 weightSteps 가 없고 PLATE_LOADED·SMITH 이거나 loadBasis 가 PER_SIDE·TOTAL·PER_ARM 인 종목,
 * 또는 연결 기구 없는 BARBELL 종목(TOTAL, 빈 무게 = 장소 barKg). 기구 loadBasis 가 STACK 이면 대상 아님. LB 종목 제외.
 * 종목별 단계(userSteps)가 있는 종목은 호출한 쪽이 거른다.
 */
internal fun plateTargets(mc: MachineContext, barbellCandidates: Set<String>, lbExerciseIds: Set<String>): Map<String, PlateTarget> {
    val out = LinkedHashMap<String, PlateTarget>()
    for (ex in mc.byExercise.keys) {
        if (ex in lbExerciseIds) continue
        val m = mc.choose(ex)?.first ?: continue
        if (m.weightSteps != null) continue
        val basis = when (m.loadBasis) {
            "PER_SIDE" -> com.fitlog.engine.PlateBasis.PER_SIDE
            "TOTAL" -> com.fitlog.engine.PlateBasis.TOTAL
            "PER_ARM" -> com.fitlog.engine.PlateBasis.PER_ARM
            "STACK" -> null
            else -> when (m.kind) {
                "PLATE_LOADED" -> com.fitlog.engine.PlateBasis.PER_SIDE
                "SMITH" -> com.fitlog.engine.PlateBasis.TOTAL
                else -> null
            }
        } ?: continue
        out[ex] = PlateTarget(basis, m.emptyWeightKg ?: 0.0, m.id, m.name)
    }
    for (ex in barbellCandidates) {
        if (ex in lbExerciseIds || ex in mc.byExercise) continue
        out[ex] = PlateTarget(com.fitlog.engine.PlateBasis.TOTAL, mc.barKg)
    }
    return out
}

internal fun plateSpecOf(mc: MachineContext, t: PlateTarget) = com.fitlog.engine.PlateSpec(
    mc.plates.map { com.fitlog.engine.PlateItem(it.kg, it.pairs) }, t.basis, t.emptyKg,
)

/** "2.5·5·10·20" (작은 것부터) */
internal fun plateListLabel(spec: com.fitlog.engine.PlateSpec): String =
    spec.plates.map { it.kg }.distinct().sorted().joinToString("·") { com.fitlog.engine.PlateLoadout.fmt(it) }
