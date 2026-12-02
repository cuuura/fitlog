package com.fitlog.program.instance

import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Lift
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.SlotSpec
import com.fitlog.exercise.toExercise
import com.fitlog.location.LocationAvailability
import com.fitlog.location.locationAvailability
import com.fitlog.stats.loadAnalysisSets
import com.fitlog.stats.loadSessionsBetween
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.time.temporal.ChronoUnit
import java.util.UUID

/** 선택형 보조 슬롯(contracts/v1.2/slots-timed.md 1절): 고른 종목 검사·시작 때 고르기·후보 조회 */

@Serializable
data class SlotCandidate(
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID,
    val nameKo: String,
    val primaryMuscle: String,
    val type: String,
    /** 최근 90일 안에 한 종목 */
    val recent: Boolean,
    /** 규칙 A: "MACHINE" | "EQUIPMENT" | 생략(모름) */
    val atLocation: String? = null,
    /** 그 장소에서 이 종목에 연결된 기구 이름(최대 3) */
    val machineNames: List<String>? = null,
)

@Serializable
data class SlotCandidates(val items: List<SlotCandidate>)

private const val RECENT_DAYS = 90L

/** 종목이 슬롯 조건(주동근이 muscles 안, type 필터가 있으면 그 안)에 맞는가 */
internal fun fitsSlot(slot: SlotSpec, primaryMuscle: String, type: String): Boolean =
    primaryMuscle in slot.muscles && (slot.type.isNullOrEmpty() || type in slot.type)

/** 내가 볼 수 있는 종목이 liftKey 의 슬롯에 맞는지 검사한다. 안 맞으면 400, 종목이 없으면 404 */
internal fun Transaction.requireSlotExercise(uid: UUID, liftKey: String, lift: Lift, exerciseId: UUID, field: String) {
    val slot = lift.slot ?: validation("'$liftKey' is not a slot lift", field)
    val row = Exercises.selectAll().where {
        (Exercises.id eq exerciseId) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.singleOrNull() ?: notFound("exercise not found")
    if (!fitsSlot(slot, row[Exercises.primaryMuscle], row[Exercises.type])) {
        val typeNote = slot.type?.takeIf { it.isNotEmpty() }?.let { ", type in $it" } ?: ""
        validation("exercise does not fit slot '${slot.label}' (primary muscle in ${slot.muscles}$typeNote)", field)
    }
}

/** 시작 요청의 slotChoices 를 정의 사본의 lifts.<key>.exercise 에 넣는다(슬롯은 그대로 둠) */
internal fun Transaction.applySlotChoices(uid: UUID, def: ProgramDefinition, choices: Map<String, UUID>): ProgramDefinition {
    if (choices.isEmpty()) return def
    var lifts = def.lifts
    for ((key, exerciseId) in choices) {
        val field = "slotChoices.$key"
        val lift = lifts[key] ?: validation("unknown liftKey", field)
        if (lift.slot == null) validation("'$key' is not a slot lift", field)
        try {
            requireSlotExercise(uid, key, lift, exerciseId, field)
        } catch (e: com.fitlog.core.ApiException) {
            if (e.code == com.fitlog.core.ErrorCode.NOT_FOUND) validation("exercise not found", field) else throw e
        }
        lifts = lifts + (key to lift.copy(exercise = ExerciseRef(id = exerciseId.toString())))
    }
    return def.copy(lifts = lifts)
}

/**
 * 후보: 내가 볼 수 있는 종목 중 슬롯 조건에 맞는 것. 장소(인자 > 설정 현재 장소)가 있으면 그 장소에서 할 수 있는 것만(규칙 A).
 * 최근 90일에 한 종목을 먼저, 그 안에서는 MACHINE > EQUIPMENT > 모름, 그다음 이름순.
 */
internal fun Transaction.slotCandidates(uid: UUID, lift: Lift, locationIdArg: UUID?): List<SlotCandidate> {
    val slot = lift.slot ?: validation("'liftKey' is not a slot lift", "liftKey")
    val avail = locationAvailability(uid, locationIdArg)
    val now = Times.now()
    val sessions = loadSessionsBetween(uid, now.minus(RECENT_DAYS, ChronoUnit.DAYS), now.plus(1, ChronoUnit.DAYS))
    val recent = loadAnalysisSets(sessions.map { it.id }).map { it.exerciseId }.toSet()
    return Exercises.selectAll().where {
        Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.map { it.toExercise() }
        .filter { fitsSlot(slot, it.primaryMuscle, it.type) }
        .filter { e -> avail == null || avail.possible(e.id, e.equipment) }
        .map { SlotCandidate(it.id, it.nameKo, it.primaryMuscle, it.type, it.id in recent, avail?.at(it.id, it.equipment), avail?.machineNames(it.id)) }
        .sortedWith(compareBy<SlotCandidate>({ !it.recent }, { LocationAvailability.rank(it.atLocation) }, { it.nameKo }, { it.exerciseId }))
}

/** 슬롯 후보 계산(회원 본인 경로와 트레이너 위임 경로가 함께 쓴다). 트랜잭션 안에서 부른다 */
internal fun Transaction.slotCandidatesFor(uid: UUID, id: UUID, liftKey: String?, locationId: UUID?): SlotCandidates {
    liftKey ?: validation("liftKey is required", "liftKey")
    lockUser(uid)
    val ctx = InstanceCtx(ownInstance(uid, id))
    val lift = ctx.definition.lifts[liftKey] ?: validation("unknown liftKey", "liftKey")
    if (lift.slot == null) validation("'$liftKey' is not a slot lift", "liftKey")
    return SlotCandidates(slotCandidates(uid, lift, locationId))
}

/** GET /program-instances/{id}/slot-candidates?liftKey=&locationId= (선택) */
fun Route.slotCandidatesRoute() {
    get("/slot-candidates") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val liftKey = call.request.queryParameters["liftKey"]
        val locationId = call.request.queryParameters["locationId"]?.let { Ids.parse(it, "locationId") }
        call.respond(dbQuery { slotCandidatesFor(uid, id, liftKey, locationId) })
    }
}
