package com.fitlog.program.history

import com.fitlog.core.memoized
import com.fitlog.core.AppJson
import com.fitlog.core.Ids
import com.fitlog.core.ProgramAdjustments
import com.fitlog.core.ProgramInstanceChanges
import com.fitlog.core.ProgramInstances
import com.fitlog.core.ProgramRevisions
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.SkipPolicy
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.ownInstance
import com.fitlog.program.instance.replaceInstanceDefinition
import com.fitlog.program.instance.replayInstance
import com.fitlog.program.instance.requireWeekdays
import com.fitlog.program.instance.loadInstanceRow
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

/*
 * contracts/v1.2/program-history.md 3절: 인스턴스 변경 이력과 되돌리기.
 * 기록·되돌리기는 호출자의 트랜잭션 안에서 한다(실패하면 변경과 함께 롤백). 완료한 세션·세트는 건드리지 않는다.
 */

object ChangeKind {
    const val START = "START"
    const val DEFINITION = "DEFINITION"
    const val SWAP = "SWAP"
    const val ADJUST = "ADJUST"
    const val STATUS = "STATUS"
    const val REVERT = "REVERT"
}

private fun encodeJson(el: JsonElement?): String? = el?.let { AppJson.encodeToString(JsonElement.serializer(), it) }

private fun decodeJson(text: String?): JsonElement? = text?.let { runCatching { AppJson.parseToJsonElement(it) }.getOrNull() }

/** 변경 한 줄을 남기고 그 id 를 돌려준다 */
internal fun Transaction.recordInstanceChange(
    instanceId: UUID, userId: UUID, kind: String, actor: ChangeActor, before: JsonElement?, after: JsonElement?,
): UUID {
    val newId = Ids.newId()
    ProgramInstanceChanges.insert {
        it[id] = newId
        it[ProgramInstanceChanges.instanceId] = instanceId
        it[ProgramInstanceChanges.userId] = userId
        it[ProgramInstanceChanges.kind] = kind
        it[ProgramInstanceChanges.actor] = actor.kind.name
        it[actorLabel] = actor.label?.take(60)
        it[reason] = actor.reason?.take(200)
        it[ProgramInstanceChanges.before] = encodeJson(before)
        it[ProgramInstanceChanges.after] = encodeJson(after)
        it[createdAt] = Times.now()
    }
    return newId
}

internal fun Transaction.listInstanceChanges(uid: UUID, instanceId: UUID, limit: Int = 100): List<InstanceChangeView> {
    ownInstance(uid, instanceId)
    return ProgramInstanceChanges.selectAll()
        .where { (ProgramInstanceChanges.instanceId eq instanceId) and (ProgramInstanceChanges.userId eq uid) }
        .orderBy(ProgramInstanceChanges.createdAt to SortOrder.DESC, ProgramInstanceChanges.id to SortOrder.DESC)
        .limit(limit.coerceIn(1, 100))
        .map { it.toView() }
}

private fun org.jetbrains.exposed.sql.ResultRow.toView() = InstanceChangeView(
    id = this[ProgramInstanceChanges.id],
    kind = this[ProgramInstanceChanges.kind],
    actor = this[ProgramInstanceChanges.actor],
    actorLabel = this[ProgramInstanceChanges.actorLabel],
    reason = this[ProgramInstanceChanges.reason],
    before = decodeJson(this[ProgramInstanceChanges.before]),
    after = decodeJson(this[ProgramInstanceChanges.after]),
    revertedBy = this[ProgramInstanceChanges.revertedBy],
    createdAt = this[ProgramInstanceChanges.createdAt].toString(),
)

// ---------------------------------------------------------------- 기록 도우미

private fun numMapJson(m: Map<String, Double?>): JsonObject =
    JsonObject(m.mapNotNull { (k, v) -> v?.let { k to JsonPrimitive(it) } }.toMap())

/** ADJUST 이력의 before/after: {tm:{k:v}, working:{…}, e1rm:{…}}. null 값(상태에 없던 키)은 뺀다 */
internal fun adjustValuesJson(tm: Map<String, Double?>, working: Map<String, Double?>, e1rm: Map<String, Double?>): JsonObject =
    buildJsonObject {
        put("tm", numMapJson(tm)); put("working", numMapJson(working)); put("e1rm", numMapJson(e1rm))
    }

/** START 이력의 after: 시작 값 */
internal fun startValuesJson(tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>): JsonObject =
    buildJsonObject {
        put("tm", numMapJson(tm)); put("working", numMapJson(working)); put("e1rm", numMapJson(e1rm))
    }

internal fun statusJson(status: String, skipPolicy: String): JsonObject = buildJsonObject {
    put("status", status); put("skipPolicy", skipPolicy)
}

internal fun definitionJson(definitionText: String, revision: Int?): JsonObject = buildJsonObject {
    put("definition", AppJson.parseToJsonElement(definitionText))
    put("definitionRevision", revision?.let { JsonPrimitive(it) } ?: JsonNull)
}

/** 원본 프로그램(내 것, 삭제 안 됨)의 현재 revision. 템플릿·없음이면 null */
internal fun Transaction.ownedProgramRevision(programId: UUID): Int? =
    Programs.selectAll().where { Programs.id eq programId }.singleOrNull()
        ?.takeIf { it[Programs.ownerId] != null && it[Programs.deletedAt] == null }?.get(Programs.revision)

internal class ProgramRevisionInfo(val revision: Int, val stale: Boolean)

/**
 * Instance DTO 의 programRevision·stale (1-4). 템플릿·없는 원본이면 null.
 * stale = definitionRevision != 원본 revision. 삭제된 원본은 false.
 * definitionRevision 이 null 이면(인스턴스만 고쳤거나 V22 이전) 정의를 직접 비교한다(같으면 stale 아님).
 */
internal fun Transaction.programRevisionInfo(instanceRow: org.jetbrains.exposed.sql.ResultRow): ProgramRevisionInfo? {
    val programId = instanceRow[ProgramInstances.programId]
    val p = memoized(Pair("program_row", programId)) { Programs.selectAll().where { Programs.id eq programId }.singleOrNull() } ?: return null
    if (p[Programs.ownerId] == null) return null
    val rev = p[Programs.revision]
    if (p[Programs.deletedAt] != null) return ProgramRevisionInfo(rev, false)
    val dr = instanceRow[ProgramInstances.definitionRevision]
    val stale = if (dr != null) dr != rev else {
        val a = runCatching { AppJson.decodeFromString<ProgramDefinition>(p[Programs.definition]) }.getOrNull()
        val b = runCatching { AppJson.decodeFromString<ProgramDefinition>(instanceRow[ProgramInstances.definition]) }.getOrNull()
        a?.withoutWeekdays() != b?.withoutWeekdays()
    }
    return ProgramRevisionInfo(rev, stale)
}

/** 요일(days[].weekday)을 뺀 정의. 요일은 인스턴스마다 따로 정하는 일정이라 '원본과 같은가' 비교에서 뺀다(instance-weekdays.md 4절) */
internal fun ProgramDefinition.withoutWeekdays(): ProgramDefinition = copy(days = days.map { it.copy(weekday = null) })

/** 1-4: 인스턴스 정의가 프로그램 현재 정의와 같으면(요일 차이는 무시) 현재 revision, 아니면 null */
internal fun Transaction.definitionRevisionFor(programId: UUID, def: ProgramDefinition): Int? {
    val row = Programs.selectAll().where { Programs.id eq programId }.singleOrNull() ?: return null
    val stored = runCatching { AppJson.decodeFromString<ProgramDefinition>(row[Programs.definition]) }.getOrNull() ?: return null
    return if (stored.withoutWeekdays() == def.withoutWeekdays()) row[Programs.revision] else null
}

/**
 * '최신 정의 적용'(새 정의가 원본 프로그램의 현재 정의 그대로)일 때 이 인스턴스에서 따로 정한 요일을 새 정의에 다시 얹는다.
 * 따로 정한 요일 = 인스턴스 요일이 그 인스턴스가 따르던 revision 의 원본 요일과 다른 날(그 revision 을 모르면 인스턴스 요일 전부).
 * 얹은 결과가 요일 규칙(같은 단계 안 중복)에 어긋나면 새 정의를 그대로 쓴다.
 */
internal fun Transaction.keepInstanceWeekdays(
    instanceRow: org.jetbrains.exposed.sql.ResultRow, oldDef: ProgramDefinition, newDef: ProgramDefinition,
    /** true(AI 가 보낸 정의): 요일을 안 적은 날은 '지움'이 아니라 '그대로'로 본다(instance-weekdays.md 4절) */
    keepMissing: Boolean = false,
): ProgramDefinition {
    val p = Programs.selectAll().where { Programs.id eq instanceRow[ProgramInstances.programId] }.singleOrNull()
    val current = p?.let { runCatching { AppJson.decodeFromString<ProgramDefinition>(it[Programs.definition]) }.getOrNull() }
    val latest = current != null && current == newDef
    if (!latest && !keepMissing) return newDef
    val baseline: Map<String, String?>? = if (!latest) null else instanceRow[ProgramInstances.definitionRevision]?.let { dr ->
        ProgramRevisions.selectAll().where { (ProgramRevisions.programId eq p!![Programs.id]) and (ProgramRevisions.revision eq dr) }.singleOrNull()
            ?.let { runCatching { AppJson.decodeFromString<ProgramDefinition>(it[ProgramRevisions.definition]) }.getOrNull() }
            ?.days?.associate { it.key to it.weekday }
    }
    val newByKey = newDef.days.associateBy { it.key }
    val keep = oldDef.days.mapNotNull { d ->
        val wd = d.weekday ?: return@mapNotNull null
        val nd = newByKey[d.key] ?: return@mapNotNull null
        if (nd.weekday == null) return@mapNotNull d.key to wd // 새 정의가 요일을 안 적은 날: 진행의 요일 유지
        if (!latest) return@mapNotNull null // 직접 보낸 정의가 요일을 적었으면 그 값
        if (baseline != null && baseline[d.key] == wd) return@mapNotNull null
        d.key to wd
    }.toMap()
    val apply = fun(m: Map<String, String>): ProgramDefinition? = try {
        com.fitlog.program.instance.applyWeekdays(newDef, m)
    } catch (e: com.fitlog.program.instance.WeekdayException) {
        null
    }
    if (keep.isNotEmpty()) return apply(keep) ?: newDef
    // 날 키가 통째로 바뀐 경우(예: A·B·C·D → A1·B1·A2·B2 + 단계): 새 정의에 요일이 하나도 없고
    // 진행의 요일이 한 묶음(단계) 날 수와 같으면 묶음 안 순서대로 옮긴다
    if (newDef.days.any { it.weekday != null }) return newDef
    val oldGroup = weekdayGroupKeys(oldDef).firstOrNull().orEmpty()
    val oldByKey = oldDef.days.associateBy { it.key }
    val oldWds = oldGroup.map { oldByKey[it]?.weekday ?: return newDef }
    if (oldWds.isEmpty()) return newDef
    val byPos = HashMap<String, String>()
    for (g in weekdayGroupKeys(newDef)) {
        if (g.size != oldWds.size) return newDef
        g.forEachIndexed { i, k -> byPos[k] = oldWds[i] }
    }
    return apply(byPos) ?: newDef
}

/** 요일이 서로 겹치면 안 되는 날 묶음(단계별, 단계가 없으면 전체). 빈 묶음은 뺀다 */
private fun weekdayGroupKeys(def: ProgramDefinition): List<List<String>> {
    val keys = def.days.map { it.key }
    val phases = def.phases.orEmpty()
    if (phases.isEmpty()) return listOf(keys).filter { it.isNotEmpty() }
    val inPhase = phases.flatMap { it.days }.toSet()
    return (phases.map { ph -> ph.days.distinct().filter { it in keys } } + listOf(keys.filter { it !in inPhase })).filter { it.isNotEmpty() }
}

// ---------------------------------------------------------------- 되돌리기

/** 응답·MCP용 요약: definition 본문은 빼고 바뀐 잎 경로만(`changedPaths`, 최대 50개) */
internal fun InstanceChangeView.summarized(): JsonObject {
    fun strip(el: JsonElement?): JsonElement? {
        val o = el as? JsonObject ?: return el
        return JsonObject(o.filterKeys { it != "definition" })
    }
    val b = (before as? JsonObject)?.get("definition")
    val a = (after as? JsonObject)?.get("definition")
    val paths = if (b != null || a != null) leafDiffPaths(b, a, "", ArrayList()).take(50) else emptyList()
    return buildJsonObject {
        put("id", id.toString())
        put("kind", kind)
        put("actor", actor)
        actorLabel?.let { put("actorLabel", it) }
        reason?.let { put("reason", it) }
        strip(before)?.let { put("before", it) }
        strip(after)?.let { put("after", it) }
        if (paths.isNotEmpty()) put("changedPaths", JsonArray(paths.map { JsonPrimitive(it) }))
        revertedBy?.let { put("revertedBy", it.toString()) }
        put("createdAt", createdAt)
    }
}

private fun leafDiffPaths(a: JsonElement?, b: JsonElement?, path: String, out: MutableList<String>): MutableList<String> {
    if (out.size >= 51) return out
    if (a is JsonObject && b is JsonObject) {
        (a.keys + b.keys).forEach { k -> leafDiffPaths(a[k], b[k], "$path/$k", out) }
    } else if (a is JsonArray && b is JsonArray) {
        for (i in 0 until maxOf(a.size, b.size)) leafDiffPaths(a.getOrNull(i), b.getOrNull(i), "$path/$i", out)
    } else if (a != b) out += path.ifEmpty { "/" }
    return out
}

private fun JsonElement?.numMap(): Map<String, Double> =
    (this as? JsonObject)?.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.content?.toDoubleOrNull()?.let { k to it } }?.toMap().orEmpty()

/**
 * 3절 되돌리기. DEFINITION·SWAP = before 정의로 교체, ADJUST = before 값으로 새 조정, STATUS = before 값으로.
 * START·REVERT·이미 되돌린 변경은 400. REVERT 줄을 남기고 원래 변경의 reverted_by 를 채운다.
 */
internal fun Transaction.revertInstanceChange(
    engine: ProgramCalculator, uid: UUID, instanceId: UUID, changeId: UUID, actor: ChangeActor,
): RevertResult {
    lockUser(uid)
    val row = ownInstance(uid, instanceId)
    val change = ProgramInstanceChanges.selectAll().where {
        (ProgramInstanceChanges.id eq changeId) and (ProgramInstanceChanges.instanceId eq instanceId) and (ProgramInstanceChanges.userId eq uid)
    }.singleOrNull() ?: notFound("change not found")
    val kind = change[ProgramInstanceChanges.kind]
    if (kind == ChangeKind.START || kind == ChangeKind.REVERT) validation("a $kind change cannot be reverted", "changeId")
    if (change[ProgramInstanceChanges.revertedBy] != null) validation("this change was already reverted", "changeId")
    val before = decodeJson(change[ProgramInstanceChanges.before]) as? JsonObject
        ?: validation("this change has no previous value to restore", "changeId")

    val message: String
    when (kind) {
        ChangeKind.DEFINITION, ChangeKind.SWAP -> {
            val defEl = before["definition"] ?: validation("this change has no previous definition", "changeId")
            val def = runCatching { AppJson.decodeFromJsonElement(ProgramDefinition.serializer(), defEl) }.getOrNull()
                ?: validation("the previous definition cannot be read", "changeId")
            replaceInstanceDefinition(engine, uid, instanceId, def, emptyMap(), emptyMap(), recordKind = null, keepWeekdays = false)
            message = "이전 정의로 되돌렸어요. 다음 회차부터 적용되고 완료한 기록은 그대로예요. / Restored the previous definition from the next session; completed sessions are unchanged."
        }
        ChangeKind.ADJUST -> {
            val tm = before["tm"].numMap()
            val working = before["working"].numMap()
            val e1rm = before["e1rm"].numMap()
            if (tm.isEmpty() && working.isEmpty() && e1rm.isEmpty()) validation("no previous values to restore", "changeId")
            val seq = replayInstance(engine, row).state.seq
            ProgramAdjustments.insert {
                it[ProgramAdjustments.id] = Ids.newId()
                it[ProgramAdjustments.instanceId] = instanceId
                it[afterSeq] = seq
                it[ProgramAdjustments.tm] = AppJson.encodeToString(tm)
                it[ProgramAdjustments.working] = AppJson.encodeToString(working)
                it[ProgramAdjustments.e1rm] = AppJson.encodeToString(e1rm)
                it[createdAt] = Times.now()
            }
            replayInstance(engine, loadInstanceRow(uid, instanceId)!!)
            message = "조정 전 값으로 되돌렸어요(현재 회차 뒤부터). 그 사이 증량으로 바뀐 값은 되돌리지 않아요. / Restored the previous values from after the current session; progression that happened in between is not undone."
        }
        ChangeKind.STATUS -> {
            val status = (before["status"] as? JsonPrimitive)?.content ?: validation("this change has no previous status", "changeId")
            val policy = (before["skipPolicy"] as? JsonPrimitive)?.content ?: row[ProgramInstances.skipPolicy]
            if (policy == SkipPolicy.FIXED_DATE.name) requireWeekdays(InstanceCtx(row).definition)
            ProgramInstances.update({ ProgramInstances.id eq instanceId }) {
                it[ProgramInstances.status] = status
                it[skipPolicy] = policy
                it[updatedAt] = Times.now()
            }
            replayInstance(engine, loadInstanceRow(uid, instanceId)!!)
            message = "이전 상태(상태 $status, 건너뛰기 $policy)로 되돌렸어요. / Restored the previous status."
        }
        else -> validation("unknown change kind", "changeId")
    }
    val revertId = recordInstanceChange(
        instanceId, uid, ChangeKind.REVERT, actor,
        buildJsonObject { put("changeId", changeId.toString()) },
        buildJsonObject { put("kind", kind); put("message", message) },
    )
    ProgramInstanceChanges.update({ ProgramInstanceChanges.id eq changeId }) { it[revertedBy] = revertId }
    return RevertResult(revertId, message)
}
