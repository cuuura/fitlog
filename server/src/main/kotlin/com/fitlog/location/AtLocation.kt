package com.fitlog.location

import com.fitlog.core.UserSettingsTable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/**
 * contracts/v1.2/location-uses-bundle2-3.md 규칙 A: 종목이 한 장소에서 가능한가.
 * MACHINE = 그 장소에 이 종목이 연결된 기구가 있음, EQUIPMENT = 종목 equipment 가 모두 장소 equipment 에 있음,
 * null = 모름(장소 equipment 가 비었고 기구 연결도 없음) 또는 할 수 없음. 판정만 하고 거르지는 않는다(호출자가 정한다).
 */
class LocationAvailability(
    val locationId: UUID,
    /** 장소 equipment. 비어 있으면 null(판정 안 함) */
    val equipment: Set<String>?,
    private val byExercise: Map<String, List<Machine>>,
    /** 장소 이름(locationCheck 표시용) */
    val name: String = "",
    /** V30: 장소 equipment 목록이 전부(COMPLETE)인가. 아니면 '없음'이 아니라 '등록 안 됨' */
    val equipmentComplete: Boolean = true,
) {
    /** "MACHINE" | "EQUIPMENT" | null */
    fun at(exerciseId: UUID, exerciseEquipment: List<String>): String? = when {
        byExercise[exerciseId.toString()].orEmpty().isNotEmpty() -> "MACHINE"
        equipment != null && equipment.containsAll(exerciseEquipment) -> "EQUIPMENT"
        else -> null
    }

    /** 그 장소에서 이 종목에 연결된 기구 이름(position 순, 최대 3). 없으면 null */
    fun machineNames(exerciseId: UUID): List<String>? =
        byExercise[exerciseId.toString()].orEmpty().map { it.name }.distinct().take(3).ifEmpty { null }

    /** 장소 equipment 가 있는데 맞지 않고 기구 연결도 없으면 '못 함' (equipment 가 비었으면 거르지 않는다) */
    fun possible(exerciseId: UUID, exerciseEquipment: List<String>): Boolean =
        equipment == null || at(exerciseId, exerciseEquipment) != null

    companion object {
        /** 정렬 동점 순서: MACHINE > EQUIPMENT > null */
        fun rank(at: String?): Int = when (at) { "MACHINE" -> 0; "EQUIPMENT" -> 1; else -> 2 }
    }
}

/**
 * 인자 장소(내 장소가 아니면 404) > 설정의 현재 장소(낡은 값은 조용히 무시) > null.
 * 트랜잭션 안에서 호출한다.
 */
fun Transaction.locationAvailability(uid: UUID, locationIdArg: UUID?): LocationAvailability? {
    val locId = locationIdArg ?: UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.currentLocationId) ?: return null
    val loc = if (locationIdArg != null) loadLocation(uid, locId) else runCatching { loadLocation(uid, locId) }.getOrNull() ?: return null
    val byExercise = LinkedHashMap<String, MutableList<Machine>>()
    loc.machines.forEach { m -> m.exerciseIds.forEach { ex -> byExercise.getOrPut(ex) { mutableListOf() } += m } }
    return LocationAvailability(locId, loc.equipment.toSet().takeIf { it.isNotEmpty() }, byExercise, loc.name, loc.equipmentStatus == "COMPLETE")
}
