package com.fitlog.program.instance

import com.fitlog.core.clearMemo
import com.fitlog.core.memoized
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramPlanDates
import com.fitlog.core.Times
import com.fitlog.core.userId
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.core.Ids
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramState
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.put
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.time.DateTimeException
import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.util.UUID

/** GET plan 의 count 상한: 하루 최대 1회 기준 12주(contracts/v1.5/plan-move.md 1절) */
internal const val PLAN_MAX_COUNT = 84

/** 옮길 수 있는 날짜는 오늘(인스턴스 tz)부터 이 일수 뒤까지 */
internal const val PLAN_MOVE_MAX_DAYS = 365

@Serializable
data class PlanDateBody(val date: String)

@Serializable
data class PlanMove(val planSeq: Int, val date: String)

@Serializable
data class PlanMovesBody(val moves: List<PlanMove>)

/** 인스턴스의 날짜 덮어쓰기(회차 -> 날짜). 계획 계산과 FIXED_DATE 자동 건너뛰기가 같이 쓴다 */
internal fun Transaction.planDateOverrides(instanceId: UUID): Map<Int, LocalDate> =
    memoized(Pair("plan_dates", instanceId)) {
        ProgramPlanDates.selectAll().where { ProgramPlanDates.instanceId eq instanceId }
            .associate { it[ProgramPlanDates.planSeq] to it[ProgramPlanDates.date] }
    }

/** 계획을 계산하기 위한 최신 state 와 anchor. FIXED_DATE 는 replay(자동 건너뛰기 포함), SHIFT 는 저장된 state */
internal class PlanBase(val ctx: InstanceCtx, val state: ProgramState, val anchor: LocalDate?)

internal fun Transaction.planBase(engine: ProgramCalculator, uid: UUID, id: UUID, loaded: org.jetbrains.exposed.sql.ResultRow? = null): PlanBase {
    var row = loaded ?: ownInstance(uid, id)
    var anchor: LocalDate? = null
    val state: ProgramState
    if (row[ProgramInstances.skipPolicy] == "FIXED_DATE") {
        val res = replayInstance(engine, row)
        clearMemo() // replay 는 쓴다: 읽기 메모를 믿지 않는다
        state = res.state
        anchor = res.lastEventDate
        row = loadInstanceRow(uid, id)!!
    } else {
        state = AppJson.decodeFromString(row[ProgramInstances.state])
    }
    return PlanBase(InstanceCtx(row), state, anchor)
}

private fun parseMoveDate(s: String, field: String): LocalDate =
    try {
        LocalDate.parse(s)
    } catch (_: DateTimeParseException) {
        validation("$field must be yyyy-MM-dd", field)
    } catch (_: DateTimeException) {
        validation("$field must be yyyy-MM-dd", field)
    }

/** 회차·날짜 검증. 통과하면 계획에 실제로 있는 회차라는 뜻이다(없으면 404, 이미 한 회차는 409) */
private fun checkMove(base: PlanBase, rows: Set<Int>, planSeq: Int, date: LocalDate, field: String) {
    if (planSeq < 1) validation("planSeq must be >= 1", "planSeq")
    val today = InstanceClock.today(base.ctx.tz)
    if (date.isBefore(today) || date.isAfter(today.plusDays(PLAN_MOVE_MAX_DAYS.toLong()))) {
        validation("date must be between today and $PLAN_MOVE_MAX_DAYS days from today", field)
    }
    checkPlanSeq(base, rows, planSeq)
}

private fun checkPlanSeq(base: PlanBase, rows: Set<Int>, planSeq: Int) {
    if (planSeq <= base.state.seq) conflict("planSeq $planSeq is already done or skipped", "planSeq")
    if (planSeq !in rows) notFound("plan row not found")
}

private fun Transaction.requireMovable(base: PlanBase) {
    if (base.ctx.status == "FINISHED") conflict("instance is finished")
}

private fun Transaction.planSeqs(engine: ProgramCalculator, base: PlanBase): Set<Int> {
    val settings = engineSettings(base.ctx.userId, base.ctx.definition)
    return engine.plan(base.ctx.definition, base.state, PLAN_MAX_COUNT, settings).mapTo(HashSet()) { it.planSeq }
}

private fun Transaction.setOverride(instanceId: UUID, planSeq: Int, date: LocalDate) {
    val now = Times.now()
    val n = ProgramPlanDates.update({ (ProgramPlanDates.instanceId eq instanceId) and (ProgramPlanDates.planSeq eq planSeq) }) {
        it[ProgramPlanDates.date] = date
        it[updatedAt] = now
    }
    if (n == 0) ProgramPlanDates.insert {
        it[ProgramPlanDates.instanceId] = instanceId
        it[ProgramPlanDates.planSeq] = planSeq
        it[ProgramPlanDates.date] = date
        it[createdAt] = now
        it[updatedAt] = now
    }
}

/** 계획에서 [seqs] 회차만 골라 PlannedWorkout 으로(planSeq 오름차순) */
private fun Transaction.plannedFor(engine: ProgramCalculator, base: PlanBase, seqs: Collection<Int>): List<PlannedWorkout> {
    val count = (seqs.max() - base.state.seq).coerceIn(1, PLAN_MAX_COUNT)
    val want = seqs.toSet()
    return plannedWorkouts(engine, base.ctx, base.state, count, base.anchor).filter { it.planSeq in want }
}

private fun Transaction.moveOne(engine: ProgramCalculator, uid: UUID, id: UUID, planSeq: Int, dateText: String): PlannedWorkout {
    lockUser(uid)
    val base = planBase(engine, uid, id)
    requireMovable(base)
    val date = parseMoveDate(dateText, "date")
    checkMove(base, planSeqs(engine, base), planSeq, date, "date")
    setOverride(id, planSeq, date)
    return plannedFor(engine, base, listOf(planSeq)).single()
}

private fun Transaction.moveMany(engine: ProgramCalculator, uid: UUID, id: UUID, moves: List<PlanMove>): List<PlannedWorkout> {
    lockUser(uid)
    if (moves.isEmpty() || moves.size > PLAN_MAX_COUNT) validation("moves must have 1 to $PLAN_MAX_COUNT items", "moves")
    if (moves.map { it.planSeq }.toSet().size != moves.size) validation("moves has duplicate planSeq", "moves")
    val base = planBase(engine, uid, id)
    requireMovable(base)
    val rows = planSeqs(engine, base)
    // 전부 검증한 뒤에 쓴다: 하나라도 틀리면 아무것도 바꾸지 않는다
    val parsed = moves.mapIndexed { i, m ->
        val d = parseMoveDate(m.date, "moves[$i].date")
        checkMove(base, rows, m.planSeq, d, "moves[$i].date")
        m.planSeq to d
    }
    parsed.forEach { (seq, d) -> setOverride(id, seq, d) }
    return plannedFor(engine, base, parsed.map { it.first })
}

private fun Transaction.clearOne(uid: UUID, id: UUID, planSeq: Int) {
    lockUser(uid)
    ownInstance(uid, id)
    if (planSeq < 1) validation("planSeq must be >= 1", "planSeq")
    ProgramPlanDates.deleteWhere { (ProgramPlanDates.instanceId eq id) and (ProgramPlanDates.planSeq eq planSeq) }
}

private fun Transaction.clearAll(uid: UUID, id: UUID) {
    lockUser(uid)
    ownInstance(uid, id)
    ProgramPlanDates.deleteWhere { ProgramPlanDates.instanceId eq id }
}

/** contracts/v1.5/plan-move.md. /program-instances/{id} 아래에 붙는다 */
internal fun Route.planMoveRoutes(config: AppConfig, uidOf: suspend ApplicationCall.() -> UUID = { userId }) {
    put("/plan/dates") {
        val uid = call.uidOf()
        val id = Ids.parse(call.parameters["id"])
        val body = call.receive<PlanMovesBody>()
        call.respond(dbQuery { moveMany(config.engine, uid, id, body.moves) })
    }
    delete("/plan/dates") {
        val uid = call.uidOf()
        val id = Ids.parse(call.parameters["id"])
        dbQuery { clearAll(uid, id) }
        call.respond(HttpStatusCode.NoContent)
    }
    put("/plan/{planSeq}/date") {
        val uid = call.uidOf()
        val id = Ids.parse(call.parameters["id"])
        val planSeq = call.parameters["planSeq"]?.toIntOrNull() ?: validation("planSeq must be an integer", "planSeq")
        val body = call.receive<PlanDateBody>()
        call.respond(dbQuery { moveOne(config.engine, uid, id, planSeq, body.date) })
    }
    delete("/plan/{planSeq}/date") {
        val uid = call.uidOf()
        val id = Ids.parse(call.parameters["id"])
        val planSeq = call.parameters["planSeq"]?.toIntOrNull() ?: validation("planSeq must be an integer", "planSeq")
        dbQuery { clearOne(uid, id, planSeq) }
        call.respond(HttpStatusCode.NoContent)
    }
}
