package com.fitlog.account

import com.fitlog.core.AppJson
import com.fitlog.core.Ids
import com.fitlog.engine.WeightStepProfile
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.validation
import com.fitlog.location.requireOwnLocation
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.insertIgnore
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.UUID

@Serializable
data class Settings(
    val weightUnit: String? = null,
    val defaultRestSec: Int? = null,
    val keepScreenOn: Boolean? = null,
    val rpeInputEnabled: Boolean? = null,
    val heightCm: Double? = null,
    val sex: String? = null,
    val birthYear: Int? = null,
    val e1rmFormula: String? = null,
    /** 종목별 표시 단위(exerciseId → KG|LB). 없는 종목은 KG. 조회 응답에는 항상 들어간다 */
    val exerciseUnits: Map<String, String>? = null,
    /** v1.1 EXR-3: 현재 운동 장소(gym_location.id). 비우면 null */
    val currentLocationId: String? = null,
    /** v1.1 FTG-2: 운동 시작 전 컨디션 묻기(기본 false). 조회 응답에는 항상 들어간다 */
    val readinessCheckEnabled: Boolean? = null,
    /** 가장 작은 원판 단위(kg). 허용 0.5·1·1.25·2.5·5, 없으면(null) 기본 2.5. 처방 반올림 단위는 max(프로그램 단위, 이 값) */
    val minPlateStepKg: Double? = null,
    /** v1.2: 종목별 중량 단계 프로필(exerciseId → 프로필). 조회 응답에는 항상 들어간다 */
    val exerciseWeightSteps: Map<String, WeightStepProfile>? = null,
    /** AI 처방 3단계: 종목별 무게 의미 덮어쓰기(exerciseId → PER_HAND|ASSISTED|NORMAL). 없는 종목은 종목 기본값. 조회 응답에는 항상 들어간다 */
    val exerciseWeightMeanings: Map<String, String>? = null,
    /** 기구 2단계: 장소 id → 종목 id → 마지막으로 쓴 기구 id. 읽기 전용(조회 응답에만, PUT 에서는 무시) */
    val lastMachine: Map<String, Map<String, String>>? = null,
    /** 기구 4단계: 종목 id → 기준 기구 id(사용자 지정). 없는 종목은 자동(최근 180일 가장 많이 쓴 기구). 조회 응답에는 항상 들어간다 */
    val baseMachine: Map<String, String>? = null,
)

val MIN_PLATE_STEPS_KG = listOf(0.5, 1.0, 1.25, 2.5, 5.0)
const val DEFAULT_MIN_PLATE_STEP_KG = 2.5

/** 설정 행이 없으면 기본값으로 만든다 (auth 패키지도 가입 시 사용) */
fun Transaction.ensureSettings(userId: UUID) {
    UserSettingsTable.insertIgnore {
        it[UserSettingsTable.userId] = userId
        it[weightUnit] = "KG"
        it[defaultRestSec] = 120
        it[keepScreenOn] = true
        it[rpeInputEnabled] = true
        it[updatedAt] = Times.now()
    }
}

internal fun Transaction.loadSettings(userId: UUID): Settings {
    ensureSettings(userId)
    val r = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()
    return Settings(
        weightUnit = r[UserSettingsTable.weightUnit],
        defaultRestSec = r[UserSettingsTable.defaultRestSec],
        keepScreenOn = r[UserSettingsTable.keepScreenOn],
        rpeInputEnabled = r[UserSettingsTable.rpeInputEnabled],
        heightCm = r[UserSettingsTable.heightCm]?.toDouble(),
        sex = r[UserSettingsTable.sex],
        birthYear = r[UserSettingsTable.birthYear],
        e1rmFormula = r[UserSettingsTable.e1rmFormula],
        currentLocationId = r[UserSettingsTable.currentLocationId]?.toString(),
        exerciseUnits = parseExerciseUnits(r[UserSettingsTable.exerciseUnits]),
        readinessCheckEnabled = r[UserSettingsTable.readinessCheckEnabled],
        minPlateStepKg = r[UserSettingsTable.minPlateStepKg]?.toDouble(),
        exerciseWeightSteps = parseExerciseWeightSteps(r[UserSettingsTable.exerciseWeightSteps]),
        exerciseWeightMeanings = parseExerciseWeightMeanings(r[UserSettingsTable.exerciseWeightMeanings]),
        lastMachine = com.fitlog.location.parseLastMachine(r[UserSettingsTable.lastMachine]),
        baseMachine = com.fitlog.location.parseBaseMachine(r[UserSettingsTable.baseMachine]),
    )
}

internal fun parseExerciseWeightSteps(text: String): Map<String, WeightStepProfile> =
    runCatching { AppJson.decodeFromString(MapSerializer(String.serializer(), WeightStepProfile.serializer()), text) }.getOrDefault(emptyMap())

private fun encodeWeightSteps(m: Map<String, WeightStepProfile>): String =
    AppJson.encodeToString(MapSerializer(String.serializer(), WeightStepProfile.serializer()), m)

/** 프로필 JSON 한 개를 읽고 검증한다(400 VALIDATION, 필드 경로 포함). path 는 예: exerciseWeightSteps.<id> */
internal fun parseWeightStepProfile(e: JsonElement, path: String): WeightStepProfile {
    val obj = e as? JsonObject ?: validation("$path must be an object or null", path)
    val p = try {
        AppJson.decodeFromJsonElement(WeightStepProfile.serializer(), obj)
    } catch (ex: SerializationException) {
        validation("$path is invalid: ${ex.message?.lineSequence()?.firstOrNull()}", path)
    } catch (ex: IllegalArgumentException) {
        validation("$path is invalid: ${ex.message?.lineSequence()?.firstOrNull()}", path)
    }
    WeightStepProfile.validate(p, path)?.let { (field, msg) -> validation(msg, field) }
    return p
}

/** 종목별 무게 의미 덮어쓰기 값 */
val WEIGHT_MEANING_OVERRIDES = setOf("PER_HAND", "ASSISTED", "NORMAL")

internal fun parseExerciseWeightMeanings(text: String): Map<String, String> =
    runCatching { Json.decodeFromString<Map<String, String>>(text) }.getOrDefault(emptyMap())

internal fun parseExerciseUnits(text: String): Map<String, String> =
    runCatching { Json.decodeFromString<Map<String, String>>(text) }.getOrDefault(emptyMap())


/** JSON merge-patch 의 필드 하나: present=false 면 키가 없음(유지), value=null 이면 비움 */
internal class Patch<T>(val present: Boolean, val value: T?) {
    companion object {
        fun <T> absent() = Patch<T>(false, null)
    }
}

/** PUT /me/settings 본문 해석 결과. 비울 수 있는 필드는 heightCm·sex·birthYear 뿐 */
internal class SettingsPatch(
    val weightUnit: String?,
    val defaultRestSec: Int?,
    val keepScreenOn: Boolean?,
    val rpeInputEnabled: Boolean?,
    val e1rmFormula: String?,
    val heightCm: Patch<Double>,
    val sex: Patch<String>,
    val birthYear: Patch<Int>,
    val currentLocationId: Patch<UUID> = Patch.absent(),
    /** 키별 병합: 값이 null 이면 그 키 삭제(기본 KG) */
    val exerciseUnits: Map<String, String?>? = null,
    val readinessCheckEnabled: Boolean? = null,
    /** present 이고 값이 null 이면 기본(2.5)으로 되돌림 */
    val minPlateStepKg: Patch<Double> = Patch.absent(),
    /** 키별 병합: 값이 null 이면 그 종목 프로필 삭제 */
    val exerciseWeightSteps: Map<String, WeightStepProfile?>? = null,
    /** 키별 병합: 값이 null 이면 그 종목 덮어쓰기 삭제(→ 종목 기본값) */
    val exerciseWeightMeanings: Map<String, String?>? = null,
    /** 키별 병합: 값이 null 이면 그 종목의 기준 기구 지정 해제(→ 자동) */
    val baseMachine: Map<String, String?>? = null,
) {
    /** 값 범위 검증용(비움은 제외) */
    fun asSettings() = Settings(
        weightUnit, defaultRestSec, keepScreenOn, rpeInputEnabled, heightCm.value, sex.value, birthYear.value, e1rmFormula,
        exerciseUnits = exerciseUnits?.filterValues { it != null }?.mapValues { it.value!! },
        currentLocationId = currentLocationId.value?.toString(),
        readinessCheckEnabled = readinessCheckEnabled,
        minPlateStepKg = minPlateStepKg.value,
        exerciseWeightSteps = exerciseWeightSteps?.filterValues { it != null }?.mapValues { it.value!! },
        exerciseWeightMeanings = exerciseWeightMeanings?.filterValues { it != null }?.mapValues { it.value!! },
        baseMachine = baseMachine?.filterValues { it != null }?.mapValues { it.value!! },
    )
}

private fun JsonElement.asString(field: String): String =
    (this as? JsonPrimitive)?.takeIf { it.isString }?.content ?: validation("$field must be a string", field)

private fun JsonElement.asInt(field: String): Int =
    (this as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: validation("$field must be an integer", field)

private fun JsonElement.asDouble(field: String): Double =
    (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: validation("$field must be a number", field)

private fun JsonElement.asBool(field: String): Boolean =
    (this as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull ?: validation("$field must be a boolean", field)

internal fun parseSettingsPatch(o: JsonObject): SettingsPatch {
    fun <T> required(field: String, conv: (JsonElement, String) -> T): T? {
        val e = o[field] ?: return null
        if (e is JsonNull) validation("$field cannot be null", field)
        return conv(e, field)
    }
    fun <T> nullable(field: String, conv: (JsonElement, String) -> T): Patch<T> {
        val e = o[field] ?: return Patch.absent()
        return if (e is JsonNull) Patch(true, null) else Patch(true, conv(e, field))
    }
    return SettingsPatch(
        weightUnit = required("weightUnit") { e, f -> e.asString(f) },
        defaultRestSec = required("defaultRestSec") { e, f -> e.asInt(f) },
        keepScreenOn = required("keepScreenOn") { e, f -> e.asBool(f) },
        rpeInputEnabled = required("rpeInputEnabled") { e, f -> e.asBool(f) },
        e1rmFormula = required("e1rmFormula") { e, f -> e.asString(f) },
        heightCm = nullable("heightCm") { e, f -> e.asDouble(f) },
        sex = nullable("sex") { e, f -> e.asString(f) },
        birthYear = nullable("birthYear") { e, f -> e.asInt(f) },
        readinessCheckEnabled = required("readinessCheckEnabled") { e, f -> e.asBool(f) },
        minPlateStepKg = nullable("minPlateStepKg") { e, f -> e.asDouble(f) },
        currentLocationId = nullable("currentLocationId") { e, f -> Ids.parse(e.asString(f), f) },
        exerciseUnits = o["exerciseUnits"]?.let { e ->
            val obj = e as? JsonObject ?: validation("exerciseUnits must be an object", "exerciseUnits")
            obj.mapValues { (k, v) ->
                if (v is JsonNull) null else v.asString("exerciseUnits.$k")
            }
        },
        exerciseWeightSteps = o["exerciseWeightSteps"]?.let { e ->
            val obj = e as? JsonObject ?: validation("exerciseWeightSteps must be an object", "exerciseWeightSteps")
            obj.mapValues { (k, v) ->
                if (runCatching { UUID.fromString(k) }.isFailure) validation("exerciseWeightSteps key must be an exercise id (UUID)", "exerciseWeightSteps")
                if (v is JsonNull) null else parseWeightStepProfile(v, "exerciseWeightSteps.$k")
            }
        },
        exerciseWeightMeanings = o["exerciseWeightMeanings"]?.let { e ->
            val obj = e as? JsonObject ?: validation("exerciseWeightMeanings must be an object", "exerciseWeightMeanings")
            obj.mapValues { (k, v) ->
                if (runCatching { UUID.fromString(k) }.isFailure) validation("exerciseWeightMeanings key must be an exercise id (UUID)", "exerciseWeightMeanings")
                if (v is JsonNull) null else v.asString("exerciseWeightMeanings.$k").also {
                    if (it !in WEIGHT_MEANING_OVERRIDES) validation("exerciseWeightMeanings.$k must be PER_HAND, ASSISTED or NORMAL", "exerciseWeightMeanings.$k")
                }
            }
        },
        baseMachine = o["baseMachine"]?.let { e ->
            val obj = e as? JsonObject ?: validation("baseMachine must be an object", "baseMachine")
            obj.mapValues { (k, v) ->
                if (runCatching { UUID.fromString(k) }.isFailure) validation("baseMachine key must be an exercise id (UUID)", "baseMachine")
                if (v is JsonNull) null else Ids.parse(v.asString("baseMachine.$k"), "baseMachine.$k").toString()
            }
        },
    )
}

/** 저장된 종목별 단위에 키별 병합(null 이면 삭제=KG)을 적용한 결과. 쓰지는 않는다 */
internal fun Transaction.mergedExerciseUnits(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    val cur = parseExerciseUnits(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.exerciseUnits]).toMutableMap()
    patch.forEach { (k, v) -> if (v == null) cur.remove(k) else cur[k] = v }
    return cur
}

/** 종목별 단위를 병합해 저장하고 병합 결과 전체를 돌려준다(MCP·가져오기 공용). 호출자가 사용자 락을 잡을 것 */
internal fun Transaction.patchExerciseUnits(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    ensureSettings(userId)
    val merged = mergedExerciseUnits(userId, patch)
    UserSettingsTable.update({ UserSettingsTable.userId eq userId }) {
        it[exerciseUnits] = Json.encodeToString(MapSerializer(String.serializer(), String.serializer()), merged)
        it[updatedAt] = Times.now()
    }
    return merged
}

/** 종목별 중량 단계에 키별 병합(null 이면 삭제)을 적용한다. 프로필 unit 이 비면 그 종목 표시 단위(units)로 채운다. 쓰지는 않는다 */
internal fun Transaction.mergedExerciseWeightSteps(userId: UUID, patch: Map<String, WeightStepProfile?>, units: Map<String, String>): Map<String, WeightStepProfile> {
    val cur = parseExerciseWeightSteps(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.exerciseWeightSteps]).toMutableMap()
    patch.forEach { (k, v) -> if (v == null) cur.remove(k) else cur[k] = v.normalized(units[k] ?: "KG") }
    return cur
}

/** 종목별 중량 단계를 병합해 저장하고 병합 결과 전체를 돌려준다(MCP 공용). 호출자가 사용자 락을 잡을 것 */
internal fun Transaction.patchExerciseWeightSteps(userId: UUID, patch: Map<String, WeightStepProfile?>): Map<String, WeightStepProfile> {
    ensureSettings(userId)
    val units = parseExerciseUnits(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.exerciseUnits])
    val merged = mergedExerciseWeightSteps(userId, patch, units)
    UserSettingsTable.update({ UserSettingsTable.userId eq userId }) {
        it[exerciseWeightSteps] = encodeWeightSteps(merged)
        it[updatedAt] = Times.now()
    }
    return merged
}

/** 종목별 무게 의미 덮어쓰기에 키별 병합(null 이면 삭제)을 적용한 결과. 쓰지는 않는다 */
internal fun Transaction.mergedExerciseWeightMeanings(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    val cur = parseExerciseWeightMeanings(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.exerciseWeightMeanings]).toMutableMap()
    patch.forEach { (k, v) -> if (v == null) cur.remove(k) else cur[k] = v }
    return cur
}

private fun encodeWeightMeanings(m: Map<String, String>): String =
    Json.encodeToString(MapSerializer(String.serializer(), String.serializer()), m)

/** 종목별 무게 의미를 병합해 저장하고 병합 결과 전체를 돌려준다(MCP 공용). 호출자가 사용자 락을 잡을 것 */
internal fun Transaction.patchExerciseWeightMeanings(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    ensureSettings(userId)
    val merged = mergedExerciseWeightMeanings(userId, patch)
    UserSettingsTable.update({ UserSettingsTable.userId eq userId }) {
        it[exerciseWeightMeanings] = encodeWeightMeanings(merged)
        it[updatedAt] = Times.now()
    }
    return merged
}

internal fun Transaction.patchSettings(userId: UUID, s: SettingsPatch) {
    ensureSettings(userId)
    if (s.currentLocationId.present) s.currentLocationId.value?.let { requireOwnLocation(userId, it, "currentLocationId") }
    val merged = s.exerciseUnits?.let { mergedExerciseUnits(userId, it) }
    val mergedSteps = s.exerciseWeightSteps?.let { patch ->
        // unit 을 비운 프로필은 같은 요청이 바꾼 단위까지 반영한 표시 단위로 채운다
        mergedExerciseWeightSteps(userId, patch, merged ?: parseExerciseUnits(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.exerciseUnits]))
    }
    val mergedMeanings = s.exerciseWeightMeanings?.let { mergedExerciseWeightMeanings(userId, it) }
    val mergedBase = s.baseMachine?.let { patch -> mergedBaseMachine(userId, patch) }
    UserSettingsTable.update({ UserSettingsTable.userId eq userId }) {
        s.weightUnit?.let { v -> it[weightUnit] = v }
        s.defaultRestSec?.let { v -> it[defaultRestSec] = v }
        s.keepScreenOn?.let { v -> it[keepScreenOn] = v }
        s.rpeInputEnabled?.let { v -> it[rpeInputEnabled] = v }
        s.e1rmFormula?.let { v -> it[e1rmFormula] = v }
        if (s.heightCm.present) it[heightCm] = s.heightCm.value?.let { v -> BigDecimal.valueOf(v).setScale(1, RoundingMode.HALF_UP) }
        if (s.sex.present) it[sex] = s.sex.value
        if (s.birthYear.present) it[birthYear] = s.birthYear.value
        s.readinessCheckEnabled?.let { v -> it[readinessCheckEnabled] = v }
        if (s.minPlateStepKg.present) it[minPlateStepKg] = s.minPlateStepKg.value?.let { v -> BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP) }
        if (s.currentLocationId.present) it[currentLocationId] = s.currentLocationId.value
        if (merged != null) it[exerciseUnits] = Json.encodeToString(MapSerializer(String.serializer(), String.serializer()), merged)
        if (mergedSteps != null) it[exerciseWeightSteps] = encodeWeightSteps(mergedSteps)
        if (mergedMeanings != null) it[exerciseWeightMeanings] = encodeWeightMeanings(mergedMeanings)
        if (mergedBase != null) it[baseMachine] = com.fitlog.location.encodeBaseMachine(mergedBase)
        it[updatedAt] = Times.now()
    }
}

/** 종목별 기준 기구를 병합해 저장하고 병합 결과 전체를 돌려준다(MCP 공용). 호출자가 사용자 락을 잡을 것 */
internal fun Transaction.patchBaseMachine(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    val merged = mergedBaseMachine(userId, patch)
    UserSettingsTable.update({ UserSettingsTable.userId eq userId }) {
        it[baseMachine] = com.fitlog.location.encodeBaseMachine(merged)
        it[updatedAt] = Times.now()
    }
    return merged
}

/** 종목별 기준 기구에 키별 병합(null 이면 해제)을 적용한 결과. 값은 내 기구여야 한다(삭제된 기구는 안 됨, 400 baseMachine.<종목>). 쓰지는 않는다 */
internal fun Transaction.mergedBaseMachine(userId: UUID, patch: Map<String, String?>): Map<String, String> {
    ensureSettings(userId)
    val cur = com.fitlog.location.parseBaseMachine(UserSettingsTable.selectAll().where { UserSettingsTable.userId eq userId }.single()[UserSettingsTable.baseMachine]).toMutableMap()
    patch.forEach { (k, v) ->
        if (v == null) cur.remove(k) else {
            val ok = com.fitlog.core.GymMachines.selectAll().where {
                (com.fitlog.core.GymMachines.id eq UUID.fromString(v)) and (com.fitlog.core.GymMachines.userId eq userId) and com.fitlog.core.GymMachines.deletedAt.isNull()
            }.any()
            if (!ok) validation("unknown machine", "baseMachine.$k")
            cur[k] = v
        }
    }
    return cur
}
