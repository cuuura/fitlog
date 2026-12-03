package com.fitlog.mcp

import com.fitlog.account.Patch
import com.fitlog.core.Ids
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.core.validation
import com.fitlog.session.BulkEdit
import com.fitlog.session.ExerciseEdit
import com.fitlog.session.SessionEditOp
import com.fitlog.session.SessionEditRequest
import com.fitlog.session.SessionEditResult
import com.fitlog.session.SetEdit
import com.fitlog.session.editSessions
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put
import java.util.UUID

/*
 * contracts/v1.2/session-edit.md: 이미 기록된 세션의 장소·기구·세트 값을 제자리에서 고친다. 로직은 session/SessionEdit.kt.
 */

private val idS = S.str("UUID", format = "uuid")
private const val MAX_EDITS = 50
private const val MAX_BULK = 100

private fun nullableId(desc: String) = S.str("$desc. null = 지움, 생략 = 그대로", format = "uuid")

private val SET_FIELDS = setOf("setId", "weightKg", "addedWeightKg", "reps", "rpe", "rir", "isWarmup", "note")

private fun JsonObject.idAt(key: String, path: String): UUID {
    val p = this[key] as? JsonPrimitive
    if (p == null || p is JsonNull || !p.isString) validation("$key is required", "$path.$key")
    return Ids.parse(p.content, "$path.$key")
}

/** 키가 있고 null 이면 지움, 값이면 UUID, 키가 없으면 absent */
private fun JsonObject.idPatch(key: String, path: String): Patch<UUID> {
    if (!containsKey(key)) return Patch.absent()
    val p = this[key]
    if (p is JsonNull) return Patch(true, null)
    val s = (p as? JsonPrimitive)?.takeIf { it.isString }?.content ?: validation("$key must be a UUID string or null", "$path.$key")
    return Patch(true, Ids.parse(s, "$path.$key"))
}

private fun JsonObject.numPatch(key: String, path: String): Patch<Double> {
    if (!containsKey(key)) return Patch.absent()
    val p = this[key]
    if (p is JsonNull) return Patch(true, null)
    val d = (p as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() } ?: validation("$key must be a number or null", "$path.$key")
    return Patch(true, d)
}

private fun JsonObject.intPatch(key: String, path: String): Patch<Int> {
    if (!containsKey(key)) return Patch.absent()
    val p = this[key]
    if (p is JsonNull) return Patch(true, null)
    val d = (p as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: validation("$key must be an integer or null", "$path.$key")
    return Patch(true, d)
}

private fun JsonObject.strPatch(key: String, path: String, max: Int): Patch<String> {
    if (!containsKey(key)) return Patch.absent()
    val p = this[key]
    if (p is JsonNull) return Patch(true, null)
    val s = (p as? JsonPrimitive)?.takeIf { it.isString }?.content ?: validation("$key must be a string or null", "$path.$key")
    if (s.length > max) validation("$key must be at most $max characters", "$path.$key")
    return Patch(true, s.ifEmpty { null })
}

private fun JsonObject.boolPatch(key: String, path: String): Patch<Boolean> {
    if (!containsKey(key)) return Patch.absent()
    val p = this[key]
    if (p is JsonNull) return Patch(true, null)
    val b = (p as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull ?: validation("$key must be a boolean", "$path.$key")
    return Patch(true, b)
}

private fun JsonElement?.objects(path: String, max: Int): List<JsonObject> {
    if (this == null || this is JsonNull) return emptyList()
    val arr = this as? JsonArray ?: validation("must be an array", path)
    if (arr.size > max) validation("at most $max items", path)
    return arr.mapIndexed { i, e -> e as? JsonObject ?: validation("must be an object", "$path[$i]") }
}

internal fun parseSessionEditRequest(a: Args): SessionEditRequest {
    val edits = a.o["edits"].objects("edits", MAX_EDITS).mapIndexed { i, e ->
        val p = "edits[$i]"
        SessionEditOp(
            sessionId = e.idAt("sessionId", p),
            location = e.idPatch("locationId", p),
            exercises = e["exercises"].objects("$p.exercises", 500).mapIndexed { j, x ->
                val xp = "$p.exercises[$j]"
                ExerciseEdit(x.idAt("sessionExerciseId", xp), x.idPatch("machineId", xp), x.strPatch("note", xp, 500))
            },
            sets = e["sets"].objects("$p.sets", 2000).mapIndexed { j, x ->
                val xp = "$p.sets[$j]"
                (x.keys - SET_FIELDS).firstOrNull()?.let { validation("unknown field $it", "$xp.$it") }
                SetEdit(
                    setId = x.idAt("setId", xp),
                    weightKg = x.numPatch("weightKg", xp), addedWeightKg = x.numPatch("addedWeightKg", xp),
                    reps = x.intPatch("reps", xp), rpe = x.numPatch("rpe", xp), rir = x.intPatch("rir", xp),
                    isWarmup = x.boolPatch("isWarmup", xp), note = x.strPatch("note", xp, 500),
                )
            },
        )
    }
    val bulk = a.obj("bulk")?.let { b ->
        val ids = (b["sessionIds"] as? JsonArray ?: validation("sessionIds is required", "bulk.sessionIds"))
        if (ids.isEmpty() || ids.size > MAX_BULK) validation("sessionIds must have 1..$MAX_BULK items", "bulk.sessionIds")
        val machines = b["machines"].objects("bulk.machines", 200).mapIndexed { i, m ->
            val mp = "bulk.machines[$i]"
            val mid = m.idPatch("machineId", mp)
            if (!mid.present) validation("machineId is required (null to clear)", "$mp.machineId")
            m.idAt("exerciseId", mp) to mid.value
        }
        BulkEdit(
            ids.mapIndexed { i, e -> Ids.parse((e as? JsonPrimitive)?.takeIf { it.isString }?.content, "bulk.sessionIds[$i]") },
            b.idPatch("locationId", "bulk"), machines,
        )
    }
    if (edits.isEmpty() && bulk == null) validation("edits or bulk is required", "edits")
    return SessionEditRequest(a.bool("dryRun") ?: false, edits, bulk)
}

private fun SessionEditResult.toJson(dryRun: Boolean): JsonObject = buildJsonObject {
    put("status", status)
    put("changes", buildJsonArray {
        changes.forEach { c ->
            add(buildJsonObject {
                put("sessionId", c.sessionId.toString())
                put("startedAt", Times.format(c.startedAt))
                put("field", c.field)
                c.sessionExerciseId?.let { put("sessionExerciseId", it.toString()) }
                c.setId?.let { put("setId", it.toString()) }
                c.exercise?.let { put("exercise", it) }
                put("before", c.before)
                put("after", c.after)
            })
        }
    })
    put("counts", buildJsonObject { put("sessions", sessions); put("exercises", exercises); put("sets", sets) })
    if (noChangeReasons.isNotEmpty()) put("noChangeReasons", buildJsonArray {
        noChangeReasons.forEach { (id, r) -> add(buildJsonObject { put("sessionId", id.toString()); put("reason", r) }) }
    })
    if (warnings.isNotEmpty()) put("warnings", buildJsonArray {
        warnings.forEach { (id, r) -> add(buildJsonObject { put("sessionId", id.toString()); put("message", r) }) }
    })
    put("recalculated", buildJsonObject {
        put("note", "PR·e1RM·통계·프로그램 진행은 조회 때 다시 계산됩니다")
        put("programInstanceIds", buildJsonArray { programInstanceIds.forEach { add(JsonPrimitive(it.toString())) } })
    })
    if (errors.isNotEmpty()) put("errors", buildJsonArray {
        errors.forEach { add(buildJsonObject { put("path", it.path); put("message", it.message) }) }
    })
    put("dryRun", dryRun)
}

private fun summaryText(r: SessionEditResult, dryRun: Boolean): String = when (r.status) {
    "INVALID" -> "수정할 수 없습니다(${r.errors.size}건). 아무것도 바꾸지 않았습니다: " + r.errors.take(5).joinToString("; ") { "${it.path}: ${it.message}" }
    "NO_CHANGE" -> "바뀐 것이 없습니다. " + r.noChangeReasons.take(3).joinToString(" ") { it.second }
    "DRY_RUN" -> "미리보기(저장 안 함): 세션 ${r.sessions}건, 종목 ${r.exercises}건, 세트 ${r.sets}건, 변경 ${r.changes.size}개. dryRun 을 빼고 다시 호출하면 적용합니다."
    else -> "수정했습니다: 세션 ${r.sessions}건, 종목 ${r.exercises}건, 세트 ${r.sets}건, 변경 ${r.changes.size}개. 되돌리려면 changes 의 before 값으로 다시 호출하세요."
}

internal val SESSION_EDIT_TOOLS: List<Tool> = listOf(
    Tool(
        name = "edit_sessions", title = "기록된 세션 고치기",
        description = "이미 기록된 세션의 장소(locationId)·종목별 기구(machineId)·세트 값(weightKg, addedWeightKg, reps, rpe, rir, isWarmup, note)을 제자리에서 고칩니다. 세션·종목·세트 id, 시각, 메모, 프로그램 연결은 그대로 두고 삭제·재생성하지 않습니다. 보낸 필드만 바뀌고 null 은 지웁니다(필수 칸 제외). bulk 로 여러 세션의 장소·종목별 기구를 한꺼번에 바꿀 수 있습니다. 항상 dryRun:true 로 먼저 변경 전후(changes)를 사용자에게 보여 주고 동의를 받은 뒤 적용하세요. 하나라도 검증에 실패하면 아무것도 바꾸지 않고 INVALID 와 errors 를 돌려줍니다. 같은 값이면 NO_CHANGE 와 사유. PR·e1RM·통계·프로그램 진행은 조회 때 다시 계산됩니다. 되돌리기는 응답의 before 값으로 다시 호출하세요. 새 기록은 log_session, import_bundle 을 쓰세요. 세션·종목·세트 id 는 get_session 에서 읽습니다. / Edit already-logged sessions in place: session location, per-exercise machine, set values (id, time, notes, program link preserved; no delete/recreate). Only sent fields change; null clears. Use bulk for many sessions. Always dryRun first, show the diff, get consent. Any validation failure changes nothing (INVALID + errors). Same values give NO_CHANGE with a reason. To undo, call again with the before values.",
        write = true,
        input = S.obj(
            "dryRun" to S.bool("true 면 저장하지 않고 변경 전후만 돌려줌(기본 false)"),
            "edits" to S.arr(
                S.obj(
                    "sessionId" to idS, "locationId" to nullableId("세션 장소(내 살아 있는 장소)"),
                    "exercises" to S.arr(S.obj(
                        "sessionExerciseId" to idS, "machineId" to nullableId("그 종목의 기구(세션 장소의 살아 있는 기구. 세션에 장소가 없으면 기구의 장소가 세션 장소가 됨)"),
                        "note" to S.str("종목 메모. null = 지움"),
                        required = listOf("sessionExerciseId"),
                    )),
                    "sets" to S.arr(S.obj(
                        "setId" to idS, "weightKg" to S.num("kg"), "addedWeightKg" to S.num("추가 중량 kg"), "reps" to S.int(min = 0),
                        "rpe" to S.num("1~10, 0.5 단위"), "rir" to S.int(min = 0, max = 10), "isWarmup" to S.bool(), "note" to S.str(),
                        required = listOf("setId"),
                    )),
                    required = listOf("sessionId"),
                ),
                "세션별 수정(최대 $MAX_EDITS). get_session 의 세션·종목·세트 id 를 씁니다",
            ),
            "bulk" to S.obj(
                "sessionIds" to S.arr(idS, "대상 세션 id(최대 $MAX_BULK)"),
                "locationId" to nullableId("모든 대상 세션의 장소"),
                "machines" to S.arr(S.obj(
                    "exerciseId" to idS, "machineId" to S.str("기구 id 또는 null(지움)", format = "uuid"),
                    required = listOf("exerciseId", "machineId"),
                ), "대상 세션들에서 이 종목인 세션 종목 전부의 기구"),
                required = listOf("sessionIds"), desc = "여러 세션의 장소·종목별 기구를 한꺼번에 바꿈. edits 보다 먼저 적용",
            ),
            required = emptyList(),
        ),
        output = S.obj(
            "status" to S.str("APPLIED | DRY_RUN | NO_CHANGE | INVALID", enum = listOf("APPLIED", "DRY_RUN", "NO_CHANGE", "INVALID")),
            "changes" to S.arr(S.anyObj("{sessionId, startedAt, field, sessionExerciseId?, setId?, exercise?, before, after}")),
            "counts" to S.obj("sessions" to S.int(), "exercises" to S.int(), "sets" to S.int()),
            "noChangeReasons" to S.arr(S.obj("sessionId" to idS, "reason" to S.str())),
            "warnings" to S.arr(S.obj("sessionId" to idS, "message" to S.str())),
            "recalculated" to S.obj("note" to S.str(), "programInstanceIds" to S.arr(idS)),
            "errors" to S.arr(S.obj("path" to S.str(), "message" to S.str())),
            "dryRun" to S.bool(),
            required = listOf("status", "changes", "counts"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val req = parseSessionEditRequest(a)
            val r = dbQuery { editSessions(ctx.userId, req, ctx.config.engine) }
            val data = r.toJson(req.dryRun)
            val text = summaryText(r, req.dryRun)
            if (r.status == "INVALID") throw ToolBlocked(text, data, "VALIDATION_FAILED")
            ToolOutput(text, data)
        },
    ),
)
