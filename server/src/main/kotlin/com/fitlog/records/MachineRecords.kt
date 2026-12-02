package com.fitlog.records

import com.fitlog.core.GymLocations
import com.fitlog.core.GymMachines
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.UUIDSerializer
import com.fitlog.engine.E1rmFormula
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.util.UUID

/**
 * 종목–기구 연동 3단계(contracts/v1.2/gym-machine-stage3.md 1절): 기구 묶음 키 = session_exercise.machine_id (null = 기구 미지정).
 */

/** 기구 묶음 필터: `none`(기구 미지정) 또는 기구 id. null 이면 거르지 않는다 */
internal sealed class MachineFilter {
    object None : MachineFilter()
    class Id(val id: UUID) : MachineFilter()

    fun matches(machineId: UUID?): Boolean = when (this) {
        None -> machineId == null
        is Id -> machineId == id
    }
}

/** 쿼리 machineId 해석: 비었으면 null(거르지 않음), `none`, 아니면 uuid(틀리면 400 machineId) */
internal fun parseMachineFilter(raw: String?): MachineFilter? {
    val s = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    if (s.equals("none", ignoreCase = true)) return MachineFilter.None
    return MachineFilter.Id(Ids.parse(s, "machineId"))
}

internal fun List<DoneSet>.byMachine(f: MachineFilter?): List<DoneSet> = if (f == null) this else filter { f.matches(it.machineId) }

/** 기구 미지정 묶음의 표시 이름 */
const val NO_MACHINE_NAME = "기구 미지정"

/** 종목 기록에 나온 기구 묶음 하나(응답 records.machines[]) */
@Serializable
data class MachineRecord(
    @Serializable(with = UUIDSerializer::class) val machineId: UUID? = null,
    /** 그 묶음의 가장 최근 기록의 기구 이름 스냅샷. 기구 미지정이면 "기구 미지정" */
    val machineName: String,
    /** 그 기구가 있는 장소 이름(지워진 기구여도 표시). 기구 미지정이면 생략 */
    val locationName: String? = null,
    val bestWeight: RecordPoint? = null,
    val bestE1rm: RecordPoint? = null,
    @Serializable(with = InstantSerializer::class) val lastAt: Instant,
    val sessionCount: Int,
)

/** 세트를 기구 묶음으로 나눠 묶음마다 최고 무게·최고 e1RM·마지막 시각·세션 수. lastAt 최근 순(같으면 이름·id). 트랜잭션 안에서 호출 */
internal fun machineRecords(sets: List<DoneSet>, formula: E1rmFormula, assisted: Boolean = false): List<MachineRecord> {
    if (sets.isEmpty()) return emptyList()
    val groups = sets.groupBy { it.machineId }
    val ids = groups.keys.filterNotNull()
    val rows = if (ids.isEmpty()) emptyMap() else GymMachines
        .join(GymLocations, JoinType.LEFT, GymMachines.locationId, GymLocations.id)
        .selectAll().where { GymMachines.id inList ids }
        .associate { it[GymMachines.id] to (it[GymMachines.name] to it.getOrNull(GymLocations.name)) }
    return groups.map { (mid, g) ->
        val order = compareBy<DoneSet> { it.at }.thenBy { it.setId }
        val latest = g.maxWithOrNull(order)!!
        val snapshot = g.filter { it.machineName != null }.maxWithOrNull(order)?.machineName
        MachineRecord(
            machineId = mid,
            machineName = if (mid == null) NO_MACHINE_NAME else snapshot ?: rows[mid]?.first ?: "기구",
            locationName = if (mid == null) null else rows[mid]?.second,
            bestWeight = g.minWithOrNull(if (assisted) lighter else heavier)?.let { if (assisted) pointNoE1rm(it) else point(it, formula) },
            bestE1rm = if (assisted) null else bestEstimated(g, formula)?.let { point(it.first, formula) },
            lastAt = latest.at,
            sessionCount = g.map { it.sessionId }.distinct().size,
        )
    }.sortedWith(compareByDescending<MachineRecord> { it.lastAt }.thenBy { it.machineName }.thenBy { it.machineId?.toString() ?: "" })
}

/** machineName 으로 묶음 찾기(MCP): 대소문자 무시 정확 일치 → 공백·대소문자 무시 부분 일치가 하나일 때만. 기구 미지정 묶음은 제외 */
internal fun findMachineGroup(groups: List<MachineRecord>, name: String): MachineRecord? {
    val named = groups.filter { it.machineId != null }
    val exact = named.filter { it.machineName.trim().equals(name.trim(), ignoreCase = true) }
    if (exact.size == 1) return exact[0]
    if (exact.isNotEmpty()) return null
    val key = name.filter { !it.isWhitespace() }.lowercase()
    if (key.isEmpty()) return null
    return named.filter { it.machineName.filter { c -> !c.isWhitespace() }.lowercase().contains(key) }.singleOrNull()
}

/** 기구 id → 이름(삭제된 기구 포함, 남의 기구는 안 나옴). 트랜잭션 안에서 호출 */
internal fun machineNamesOf(uid: UUID?, ids: Collection<UUID>): Map<UUID, String> {
    if (ids.isEmpty()) return emptyMap()
    return GymMachines.selectAll().where {
        if (uid == null) GymMachines.id inList ids.toList() else (GymMachines.id inList ids.toList()) and (GymMachines.userId eq uid)
    }.associate { it[GymMachines.id] to it[GymMachines.name] }
}

/** MCP 입력 해석 결과: filter(없으면 전체), note(못 찾았거나 여럿일 때 후보 이름) */
internal class MachineSel(val filter: MachineFilter?, val note: String?)

/**
 * MCP get_exercise_records·get_exercise_progress 의 machineId | machineName 입력(장소 무관, 그 종목 기록에 나온 기구 이름).
 * 이름을 못 찾거나 여럿이면 아무것도 맞지 않는 필터(빈 결과)와 후보 이름이 든 note 를 돌려준다. 트랜잭션 안에서 호출
 */
internal fun Transaction.resolveMachineSel(uid: UUID, exerciseId: UUID, machineId: String?, machineName: String?): MachineSel {
    if (machineId != null && machineName != null) com.fitlog.core.validation("give only one of machineId or machineName", "machineId")
    if (machineName == null) return MachineSel(parseMachineFilter(machineId), null)
    requireVisibleExercise(uid, exerciseId)
    val groups = machineRecords(loadDoneSets(uid, listOf(exerciseId)), userFormula(uid))
    val hit = findMachineGroup(groups, machineName)
    if (hit != null) return MachineSel(hit.machineId?.let { MachineFilter.Id(it) } ?: MachineFilter.None, null)
    val names = groups.filter { it.machineId != null }.map { it.machineName }
    val note = if (names.isEmpty()) "'$machineName' 기구 기록이 없습니다(이 종목에 기구가 기록된 적이 없습니다)."
    else "'$machineName' 에 맞는 기구를 하나로 정하지 못했습니다. 기록에 나온 기구: ${names.joinToString(", ")}"
    return MachineSel(MachineFilter.Id(UUID(0, 0)), note)
}
