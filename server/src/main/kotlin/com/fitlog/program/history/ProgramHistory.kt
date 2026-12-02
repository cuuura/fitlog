package com.fitlog.program.history

import com.fitlog.core.AppJson
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramRevisions
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.forbidden
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.program.catalog.Program
import com.fitlog.program.catalog.programView
import com.fitlog.program.instance.Instance
import com.fitlog.program.instance.replaceInstanceDefinition
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.statements.InsertStatement
import org.jetbrains.exposed.sql.statements.UpdateStatement
import org.jetbrains.exposed.sql.update
import java.util.UUID

/*
 * contracts/v1.2/program-history.md 1·2절. 프로그램 정의를 저장하는 모든 경로가 [writeProgram] 을 거쳐
 * revision 과 스냅샷(program_revision)을 남긴다. 기본 템플릿(owner 없음)은 이력이 없다.
 */

/** expectedRevision 이 현재 revision 과 다르다. REST 는 409 CONFLICT(StatusPages), MCP 는 REVISION_CONFLICT 로 바꾼다 */
class RevisionConflict(val currentRevision: Int, val expectedRevision: Int) :
    RuntimeException("program revision conflict: expected revision $expectedRevision but current revision is $currentRevision")

internal class ProgramWrite(val revision: Int, val changed: Boolean, val beforeDefinition: String?, val created: Boolean)

private fun sameJson(a: String, b: String): Boolean = AppJson.parseToJsonElement(a) == AppJson.parseToJsonElement(b)

/** 스냅샷 한 줄(그 revision 이 된 뒤의 정의) */
internal fun Transaction.recordProgramRevision(
    programId: UUID, ownerId: UUID, revision: Int, name: String, definition: String, actor: ChangeActor, restoredFrom: Int? = null,
) {
    ProgramRevisions.insert {
        it[id] = Ids.newId()
        it[ProgramRevisions.programId] = programId
        it[userId] = ownerId
        it[ProgramRevisions.revision] = revision
        it[ProgramRevisions.name] = name
        it[ProgramRevisions.definition] = definition
        it[ProgramRevisions.actor] = actor.kind.name
        it[actorLabel] = actor.label
        it[reason] = actor.reason
        it[ProgramRevisions.restoredFrom] = restoredFrom
        it[createdAt] = Times.now()
    }
}

/**
 * 내 프로그램 정의 저장의 공통 경로(생성·수정). 호출자는 dbQuery 안에서 부르고, 기본 템플릿에는 쓰지 않는다.
 * - 행이 없으면 insert(revision 1) + 스냅샷. [onInsert] 로 source·createdAt·updatedAt 등 나머지 열을 채운다.
 * - 있고 이름·정의가 완전히 같으면 revision·이력 그대로(changed=false). [applyOnSame] 이면 [onUpdate] 만 적용(되살리기 등).
 * - 다르면 revision+1 과 스냅샷. V22 이전 프로그램(스냅샷 없음)은 바꾸기 전 정의를 먼저 baseline 으로 남긴다.
 * [expectedRevision] 이 있고 현재와 다르면 아무것도 쓰기 전에 [RevisionConflict].
 */
internal fun Transaction.writeProgram(
    id: UUID, ownerId: UUID, name: String, definition: String, actor: ChangeActor,
    restoredFrom: Int? = null, expectedRevision: Int? = null, applyOnSame: Boolean = false,
    onInsert: ((InsertStatement<Number>) -> Unit)? = null,
    onUpdate: ((UpdateStatement) -> Unit)? = null,
): ProgramWrite {
    val existing = Programs.selectAll().where { (Programs.id eq id) and (Programs.ownerId eq ownerId) }.forUpdate().firstOrNull()
    if (existing == null) {
        Programs.insert {
            it[Programs.id] = id
            it[Programs.ownerId] = ownerId
            it[Programs.name] = name
            it[Programs.definition] = definition
            it[Programs.revision] = 1
            onInsert?.invoke(it)
        }
        recordProgramRevision(id, ownerId, 1, name, definition, actor, restoredFrom)
        return ProgramWrite(1, true, null, true)
    }
    val cur = existing[Programs.revision]
    if (expectedRevision != null && expectedRevision != cur) throw RevisionConflict(cur, expectedRevision)
    val oldDef = existing[Programs.definition]
    if (existing[Programs.name] == name && sameJson(oldDef, definition)) {
        if (applyOnSame && onUpdate != null) Programs.update({ Programs.id eq id }) { onUpdate(it) }
        return ProgramWrite(cur, false, oldDef, false)
    }
    val hasSnapshot = ProgramRevisions.selectAll().where { (ProgramRevisions.programId eq id) and (ProgramRevisions.revision eq cur) }.any()
    if (!hasSnapshot) recordProgramRevision(id, ownerId, cur, existing[Programs.name], oldDef, ChangeActor(ChangeActor.Kind.SYSTEM, reason = "baseline"))
    val next = cur + 1
    Programs.update({ Programs.id eq id }) {
        it[Programs.name] = name
        it[Programs.definition] = definition
        it[revision] = next
        onUpdate?.invoke(it)
    }
    recordProgramRevision(id, ownerId, next, name, definition, actor, restoredFrom)
    return ProgramWrite(next, true, oldDef, false)
}

/** body/입력의 applyToInstances: true → 전부, 문자열 id 배열 → 지정, false·없음 → null */
fun parseApplyTarget(el: JsonElement?, field: String = "applyToInstances"): ApplyTarget? = when (el) {
    null, is JsonNull -> null
    is JsonArray -> ApplyTarget.Ids(
        el.map { e ->
            val p = e as? JsonPrimitive
            if (p == null || !p.isString) validation("$field must be true or an array of instance ids", field)
            Ids.parse(p.content, field)
        }.distinct(),
    )
    is JsonPrimitive -> when (el.booleanOrNull.takeIf { !el.isString }) {
        true -> ApplyTarget.All
        false -> null
        else -> validation("$field must be true or an array of instance ids", field)
    }
    else -> validation("$field must be true or an array of instance ids", field)
}

/** 선택 expectedRevision: 정수 */
fun parseExpectedRevision(el: JsonElement?, field: String = "expectedRevision"): Int? {
    if (el == null || el is JsonNull) return null
    val p = el as? JsonPrimitive
    val n = if (p == null || p.isString) null else p.content.toIntOrNull()
    if (n == null || n < 1) validation("$field must be a positive integer", field)
    return n
}

private fun Transaction.targetInstances(uid: UUID, programId: UUID, apply: ApplyTarget): List<UUID> {
    val own = ProgramInstances.selectAll().where {
        (ProgramInstances.programId eq programId) and (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull()
    }.orderBy(ProgramInstances.createdAt).toList()
    val open = own.filter { it[ProgramInstances.status] in OPEN }
    return when (apply) {
        ApplyTarget.All -> open.map { it[ProgramInstances.id] }
        is ApplyTarget.Ids -> apply.ids.map { want ->
            val r = own.firstOrNull { it[ProgramInstances.id] == want }
                ?: validation("instance $want does not belong to this program", "applyToInstances")
            if (r[ProgramInstances.status] !in OPEN) validation("instance $want is not ACTIVE or PAUSED", "applyToInstances")
            want
        }
    }
}

private val OPEN = listOf("ACTIVE", "PAUSED")

/**
 * 내 프로그램 정의 저장 + 선택적으로 진행 중 인스턴스에 적용(1-3). 호출자는 dbQuery 안에서 부른다.
 * [onApplied] 는 인스턴스마다 정의 교체 직후 불린다(MCP 처방 차단 검사: 던지면 프로그램 수정까지 전부 되돌려진다).
 * 기본 템플릿 403, 남의 것·없음 404.
 */
fun Transaction.applyProgramUpdate(
    engine: ProgramCalculator, uid: UUID, id: UUID, name: String, def: ProgramDefinition, actor: ChangeActor,
    expectedRevision: Int?, apply: ApplyTarget?, restoredFrom: Int? = null,
    onApplied: (Transaction.(UUID, Instance) -> Unit)? = null,
): ProgramUpdateResult {
    lockUser(uid)
    val row = Programs.selectAll().where { (Programs.id eq id) and Programs.deletedAt.isNull() }.firstOrNull()
        ?: notFound("program not found")
    val owner = row[Programs.ownerId]
    if (owner == null) forbidden("built-in templates cannot be edited")
    if (owner != uid) notFound("program not found")
    val text = AppJson.encodeToString(def)
    val w = writeProgram(
        id, uid, name, text, actor, restoredFrom, expectedRevision,
        onUpdate = { it[Programs.updatedAt] = Times.now() },
    )
    val diff = if (w.changed && w.beforeDefinition != null) {
        JsonDiff.diff(AppJson.parseToJsonElement(w.beforeDefinition), AppJson.parseToJsonElement(text))
    } else JsonDiff.Result(emptyList(), false)

    val applied = ArrayList<UUID>()
    if (apply != null) {
        for (instId in targetInstances(uid, id, apply)) {
            val inst = replaceInstanceDefinition(engine, uid, instId, def, emptyMap(), emptyMap(), actor = actor)
            ProgramInstances.update({ ProgramInstances.id eq instId }) { it[definitionRevision] = w.revision }
            onApplied?.invoke(this, instId, inst)
            applied += instId
        }
    }
    val active = ProgramInstances.selectAll().where {
        (ProgramInstances.programId eq id) and (ProgramInstances.userId eq uid) and
            ProgramInstances.deletedAt.isNull() and (ProgramInstances.status inList OPEN)
    }.orderBy(ProgramInstances.createdAt).map { it[ProgramInstances.id] }
    val program = programView(Programs.selectAll().where { Programs.id eq id }.first())
    return ProgramUpdateResult(
        program = AppJson.encodeToJsonElement(Program.serializer(), program) as JsonObject,
        revision = w.revision, changed = w.changed, changes = diff.changes, changesTruncated = diff.truncated,
        appliedInstanceIds = applied, activeInstanceIds = active,
    )
}

/**
 * REST PUT·restore 응답 모양: Program 필드 + activeInstanceIds + revision·changed·changes·changesTruncated
 * (+ applyToInstances 를 요청했을 때만 appliedInstanceIds)
 */
fun ProgramUpdateResult.toResponse(applyRequested: Boolean): JsonObject = JsonObject(
    program + buildMap<String, JsonElement> {
        put("activeInstanceIds", JsonArray(activeInstanceIds.map { JsonPrimitive(it.toString()) }))
        put("revision", JsonPrimitive(revision))
        put("changed", JsonPrimitive(changed))
        put("changes", AppJson.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(DefinitionChange.serializer()), changes))
        put("changesTruncated", JsonPrimitive(changesTruncated))
        if (applyRequested) put("appliedInstanceIds", JsonArray(appliedInstanceIds.map { JsonPrimitive(it.toString()) }))
    },
)

private fun org.jetbrains.exposed.sql.ResultRow.toRevisionView(withDefinition: Boolean) = ProgramRevisionView(
    revision = this[ProgramRevisions.revision], name = this[ProgramRevisions.name], actor = this[ProgramRevisions.actor],
    actorLabel = this[ProgramRevisions.actorLabel], reason = this[ProgramRevisions.reason],
    restoredFrom = this[ProgramRevisions.restoredFrom], createdAt = Times.format(this[ProgramRevisions.createdAt]),
    definition = if (withDefinition) AppJson.parseToJsonElement(this[ProgramRevisions.definition]) else null,
)

/** 내 프로그램(삭제된 것 포함, 기본 템플릿 제외)인지 확인. 아니면 404 */
private fun Transaction.requireOwnProgram(uid: UUID, programId: UUID) {
    val row = Programs.selectAll().where { Programs.id eq programId }.firstOrNull()
    if (row == null || row[Programs.ownerId] != uid) notFound("program not found")
}

/** 2절: 최신 먼저, 최대 [limit] 개(기본 100) */
fun Transaction.listProgramRevisions(uid: UUID, programId: UUID, limit: Int = 100): List<ProgramRevisionView> {
    requireOwnProgram(uid, programId)
    return ProgramRevisions.selectAll().where { (ProgramRevisions.programId eq programId) and (ProgramRevisions.userId eq uid) }
        .orderBy(ProgramRevisions.revision, SortOrder.DESC).limit(limit.coerceIn(1, 100)).map { it.toRevisionView(false) }
}

/** 2절: 한 revision (definition 포함). 없으면 404 */
fun Transaction.getProgramRevision(uid: UUID, programId: UUID, revision: Int): ProgramRevisionView {
    requireOwnProgram(uid, programId)
    return ProgramRevisions.selectAll().where {
        (ProgramRevisions.programId eq programId) and (ProgramRevisions.userId eq uid) and (ProgramRevisions.revision eq revision)
    }.firstOrNull()?.toRevisionView(true) ?: notFound("program revision not found")
}

/**
 * 2절: 그 스냅샷 정의로 새 revision 을 만든다(restoredFrom = revision, reason "restore"). 이력은 지우지 않는다.
 * 현재 정의와 완전히 같으면 새 revision 없이 changed=false. 스냅샷 정의는 저장 당시 검증을 통과한 것이라 다시 검증하지 않는다.
 */
fun Transaction.restoreProgramRevision(
    engine: ProgramCalculator, uid: UUID, programId: UUID, revision: Int, apply: ApplyTarget?, expectedRevision: Int?, actor: ChangeActor,
    onApplied: (Transaction.(UUID, Instance) -> Unit)? = null,
): ProgramUpdateResult {
    val snap = getProgramRevision(uid, programId, revision)
    val def = AppJson.decodeFromJsonElement(ProgramDefinition.serializer(), snap.definition!!)
    return applyProgramUpdate(
        engine, uid, programId, snap.name, def, actor.withReason(actor.reason ?: "restore"),
        expectedRevision, apply, restoredFrom = revision, onApplied = onApplied,
    )
}
