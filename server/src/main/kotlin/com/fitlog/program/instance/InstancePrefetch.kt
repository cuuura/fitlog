package com.fitlog.program.instance

import com.fitlog.core.ProgramAccessories
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramPlanDates
import com.fitlog.core.Programs
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.exerciseBasics
import com.fitlog.core.memoPut
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.max
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.time.LocalDate
import java.util.UUID

/**
 * 인스턴스 목록 응답을 만들기 전에, 인스턴스마다 한 번씩 읽던 것들(원본 프로그램·옮긴 날짜·보조운동·마지막 운동·다음 진행·같은 프로그램 진행·종목 type)을
 * 목록 전체에 대해 문장 하나씩으로 읽어 읽기 메모에 채운다. 읽기 메모가 꺼져 있으면 아무것도 하지 않는다(그때는 각자 읽는다).
 * 채워 둔 값은 개별로 읽을 때와 같은 결과다(인스턴스에 행이 없으면 빈 값).
 */
internal fun Transaction.prefetchInstanceViews(uid: UUID, rows: List<ResultRow>) {
    if (rows.isEmpty()) return
    val ids = rows.map { it[ProgramInstances.id] }
    val programIds = rows.map { it[ProgramInstances.programId] }.distinct()

    val programs = Programs.selectAll().where { Programs.id inList programIds }.associateBy { it[Programs.id] }
    for (pid in programIds) memoPut(Pair("program_row", pid), programs[pid])

    val dates = ProgramPlanDates.selectAll().where { ProgramPlanDates.instanceId inList ids }
        .groupBy({ it[ProgramPlanDates.instanceId] }, { it[ProgramPlanDates.planSeq] to it[ProgramPlanDates.date] })
    for (id in ids) memoPut(Pair("plan_dates", id), dates[id].orEmpty().toMap<Int, LocalDate>())

    val accessories = ProgramAccessories.selectAll()
        .where { (ProgramAccessories.instanceId inList ids) and ProgramAccessories.deletedAt.isNull() }
        .orderBy(ProgramAccessories.position to SortOrder.ASC, ProgramAccessories.id to SortOrder.ASC)
        .toList().groupBy { it[ProgramAccessories.instanceId] }
    for (id in ids) memoPut(Pair("accessories", id), accessories[id].orEmpty())

    val lastCol = WorkoutSessions.startedAt.max()
    val last: Map<UUID, Instant?> = WorkoutSessions.select(WorkoutSessions.programInstanceId, lastCol)
        .where { (WorkoutSessions.programInstanceId inList ids) and WorkoutSessions.deletedAt.isNull() and WorkoutSessions.planSeq.isNotNull() }
        .groupBy(WorkoutSessions.programInstanceId)
        .associate { it[WorkoutSessions.programInstanceId]!! to it[lastCol] }
    for (id in ids) memoPut(Pair("last_workout", id), last[id])

    // 다음 진행(previous_instance_id 가 나인 것)과 같은 프로그램의 다른 ACTIVE/PAUSED 진행을 한 번에
    val linked = ProgramInstances.selectAll().where {
        ProgramInstances.deletedAt.isNull() and (
            (ProgramInstances.previousInstanceId inList ids) or
                ((ProgramInstances.userId eq uid) and (ProgramInstances.programId inList programIds) and (ProgramInstances.status inList listOf("ACTIVE", "PAUSED")))
            )
    }.toList()
    for (r in rows) {
        val id = r[ProgramInstances.id]
        memoPut(Pair("next_instance", id), linked.firstOrNull { it[ProgramInstances.previousInstanceId] == id }?.get(ProgramInstances.id))
        memoPut(
            Pair("same_program_active", id),
            linked.filter {
                it[ProgramInstances.userId] == r[ProgramInstances.userId] && it[ProgramInstances.programId] == r[ProgramInstances.programId] &&
                    it[ProgramInstances.id] != id && it[ProgramInstances.status] in listOf("ACTIVE", "PAUSED")
            }.sortedWith(compareBy<ResultRow> { it[ProgramInstances.createdAt] }.thenBy { it[ProgramInstances.id] })
                .map { it[ProgramInstances.id].toString() },
        )
    }

    // 종목 type·기본 무게 의미: 정의의 리프트 종목과 보조운동 종목 전부를 한 번에(엔진 설정·1RM 판정이 쓴다)
    val exIds = HashSet<UUID>()
    for (r in rows) {
        runCatching { InstanceCtx(r).definition }.getOrNull()?.lifts?.values?.forEach { l ->
            l.exercise.id?.let { s -> runCatching { UUID.fromString(s) }.getOrNull()?.let(exIds::add) }
        }
    }
    accessories.values.forEach { l -> l.forEach { exIds += it[ProgramAccessories.exerciseId] } }
    exerciseBasics(exIds)
}
