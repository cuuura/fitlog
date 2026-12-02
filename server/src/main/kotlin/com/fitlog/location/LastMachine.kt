package com.fitlog.location

import com.fitlog.account.ensureSettings
import com.fitlog.core.AppJson
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greater
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

private val LAST_MACHINE_SERIALIZER = MapSerializer(String.serializer(), MapSerializer(String.serializer(), String.serializer()))

/**
 * contracts/v1.2/gym-machine-stage2.md 1-1절: 저장된 세션의 (장소, 종목) → 기구를 user_settings.last_machine 에 기억한다.
 *
 * - 세션에 location_id 가 있고 종목 줄에 machine_id 가 값이면 last_machine[장소][종목] = 기구. 기구를 안 고른(null) 줄은 지우지 않는다.
 * - "세션 시작 시각이 더 최근일 때만": 따로 시각을 저장하지 않고, 같은 사용자·장소·종목에 기구 칸이 값인 **다른 살아 있는 세션**이
 *   이 세션보다 나중(startedAt 이 더 큼)에 있으면 갱신하지 않는다. (지워진 세션의 기록은 비교에서 빠진다. 같은 시각이면 이 세션이 이긴다)
 * - 세션 안에서 같은 종목이 여러 줄이면 position 이 가장 큰 줄의 기구.
 * 호출자는 사용자 락을 잡은 트랜잭션 안에서 부른다(PUT·sync push·가져오기 공통).
 */
fun Transaction.rememberLastMachines(uid: UUID, sessionIds: Collection<UUID>) {
    if (sessionIds.isEmpty()) return
    val sessions = WorkoutSessions.selectAll().where {
        (WorkoutSessions.id inList sessionIds.toList()) and (WorkoutSessions.userId eq uid) and
            WorkoutSessions.deletedAt.isNull() and WorkoutSessions.locationId.isNotNull()
    }.toList()
    if (sessions.isEmpty()) return
    val updates = LinkedHashMap<String, LinkedHashMap<String, String>>() // 장소 → 종목 → 기구
    // 오래된 세션부터 처리해 같은 요청 안에서도 더 최근 세션이 이기게 한다
    for (s in sessions.sortedBy { it[WorkoutSessions.startedAt] }) {
        val sid = s[WorkoutSessions.id]
        val loc = s[WorkoutSessions.locationId]!!
        val at = s[WorkoutSessions.startedAt]
        val lines = SessionExercises.selectAll().where {
            (SessionExercises.sessionId eq sid) and SessionExercises.deletedAt.isNull() and SessionExercises.machineId.isNotNull()
        }.orderBy(SessionExercises.position to SortOrder.ASC, SessionExercises.id to SortOrder.ASC).toList()
        val chosen = LinkedHashMap<UUID, UUID>()
        lines.forEach { chosen[it[SessionExercises.exerciseId]] = it[SessionExercises.machineId]!! }
        for ((ex, machine) in chosen) {
            val newer = SessionExercises.join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
                .select(SessionExercises.id).where {
                    (WorkoutSessions.userId eq uid) and (WorkoutSessions.locationId eq loc) and WorkoutSessions.deletedAt.isNull() and
                        (WorkoutSessions.id neq sid) and (WorkoutSessions.startedAt greater at) and
                        SessionExercises.deletedAt.isNull() and (SessionExercises.exerciseId eq ex) and SessionExercises.machineId.isNotNull()
                }.limit(1).any()
            if (!newer) updates.getOrPut(loc.toString()) { LinkedHashMap() }[ex.toString()] = machine.toString()
        }
    }
    if (updates.isEmpty()) return
    ensureSettings(uid)
    val cur = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.single()[UserSettingsTable.lastMachine]
        .let(::parseLastMachine)
    val merged = LinkedHashMap<String, Map<String, String>>(cur)
    var changed = false
    for ((loc, m) in updates) {
        val next = LinkedHashMap(cur[loc].orEmpty())
        for ((ex, id) in m) if (next[ex] != id) { next[ex] = id; changed = true }
        merged[loc] = next
    }
    if (!changed) return
    UserSettingsTable.update({ UserSettingsTable.userId eq uid }) {
        it[lastMachine] = AppJson.encodeToString(LAST_MACHINE_SERIALIZER, merged)
        it[updatedAt] = Times.now()
    }
}

/** 장소 소프트 삭제 때 user_settings.last_machine 에서 그 장소 키를 지운다(장소 확장 묶음 1 3-1) */
fun Transaction.forgetLastMachineOf(uid: UUID, locationId: UUID) {
    val row = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull() ?: return
    val cur = parseLastMachine(row[UserSettingsTable.lastMachine])
    val key = locationId.toString()
    if (key !in cur) return
    UserSettingsTable.update({ UserSettingsTable.userId eq uid }) {
        it[lastMachine] = AppJson.encodeToString(LAST_MACHINE_SERIALIZER, cur - key)
        it[updatedAt] = Times.now()
    }
}
