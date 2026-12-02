package com.fitlog.location

import com.fitlog.core.Exercises
import com.fitlog.engine.ProgramDefinition
import com.fitlog.exercise.toExercise
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/** contracts/v1.2/location-uses-bundle2-3.md 1-4: 프로그램 시작 전 '이 장소에서 못 하는 종목'. 추가 필드일 뿐 처방 계산과 무관 */
@Serializable
data class LocationCheckAlt(val exerciseId: String, val name: String, val atLocation: String? = null)

@Serializable
data class LocationCheckItem(
    val liftKey: String? = null,
    val exerciseId: String,
    val exerciseName: String,
    val reason: String = "NO_EQUIPMENT",
    val missing: List<String> = emptyList(),
    val alternatives: List<LocationCheckAlt> = emptyList(),
)

@Serializable
data class LocationCheck(val locationId: String, val locationName: String, val unavailable: List<LocationCheckItem>)

private const val MAX_ALTERNATIVES = 3

/**
 * 정의의 lift 종목 중 규칙 A 가 확실히 '못 함'인 것(장소 equipment 가 있고 맞지 않으며 기구 연결도 없음)만 모은다.
 * 장소가 없으면 null. 모름(equipment 비어 있음)은 넣지 않는다. 트랜잭션 안에서 호출한다.
 */
fun Transaction.locationCheck(uid: UUID, def: ProgramDefinition, locationIdArg: UUID?): LocationCheck? {
    val avail = locationAvailability(uid, locationIdArg) ?: return null
    val have = avail.equipment
    val visible = Exercises.selectAll().where {
        Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.map { it.toExercise() }
    val byId = visible.associateBy { it.id }
    val seen = HashSet<UUID>()
    val items = ArrayList<LocationCheckItem>()
    for ((key, lift) in def.lifts) {
        val ex = lift.exercise.id?.let { runCatching { UUID.fromString(it) }.getOrNull() }?.let { byId[it] } ?: continue
        if (avail.possible(ex.id, ex.equipment) || !seen.add(ex.id)) continue
        val alts = visible.asSequence()
            .filter { it.id != ex.id && it.primaryMuscle == ex.primaryMuscle }
            .mapNotNull { c -> avail.at(c.id, c.equipment)?.let { c to it } }
            .sortedWith(compareBy({ LocationAvailability.rank(it.second) }, { it.first.nameKo }, { it.first.id }))
            .take(MAX_ALTERNATIVES)
            .map { LocationCheckAlt(it.first.id.toString(), it.first.nameKo, it.second) }
            .toList()
        items += LocationCheckItem(
            liftKey = key, exerciseId = ex.id.toString(), exerciseName = ex.nameKo,
            reason = if (avail.equipmentComplete) "NO_EQUIPMENT" else "NOT_REGISTERED",
            missing = ex.equipment.filter { have == null || it !in have },
            alternatives = alts,
        )
    }
    return LocationCheck(avail.locationId.toString(), avail.name, items)
}
