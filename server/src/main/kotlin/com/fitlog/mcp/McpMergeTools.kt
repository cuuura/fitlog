package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.Ids
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.dbQuery
import com.fitlog.core.validation
import com.fitlog.exercise.ExerciseMerge
import com.fitlog.exercise.MERGE_STATUSES
import com.fitlog.exercise.MergeMachineInput
import com.fitlog.exercise.aliasLookup
import com.fitlog.exercise.createMergeRequest
import com.fitlog.exercise.listMerges
import com.fitlog.exercise.mergeDtos
import com.fitlog.exercise.toSpec
import com.fitlog.program.schema.ProgramValidator
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/** contracts/v1.2/gym-machine-stage5-merge.md 5절 */

private val idS = S.str("UUID", format = "uuid")

private fun mergeJson(m: ExerciseMerge): JsonObject = AppJson.encodeToJsonElement(ExerciseMerge.serializer(), m) as JsonObject

private fun Transaction.pickExercise(uid: UUID, id: String?, name: String?, mineOnly: Boolean, field: String): UUID {
    if (id != null) return Ids.parse(id, field + "Id")
    val key = ProgramValidator.normalizeName(name!!)
    val rows = Exercises.selectAll().where {
        Exercises.deletedAt.isNull() and (if (mineOnly) (Exercises.ownerId eq uid) else (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid)))
    }.filter { r ->
        ProgramValidator.normalizeName(r[Exercises.nameKo]) == key || r[Exercises.nameEn]?.let(ProgramValidator::normalizeName) == key
    }
    val mine = rows.filter { it[Exercises.ownerId] != null }
    val hit = if (mine.size == 1) mine[0][Exercises.id] else if (mine.isEmpty() && rows.size == 1) rows[0][Exercises.id] else null
    if (hit != null) return hit
    if (rows.isEmpty()) {
        aliasLookup(uid, name)?.let { return it }
        validation("no ${if (mineOnly) "own " else ""}exercise named '$name'", field + "Name")
    }
    validation("exercise name '$name' is ambiguous: " + rows.take(5).joinToString(", ") { "${it[Exercises.nameKo]} (${it[Exercises.id]})" } + ". Use ${field}Id", field + "Name")
}

private fun Transaction.machineInput(uid: UUID, m: JsonObject): MergeMachineInput {
    fun s(k: String) = (m[k] as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()?.ifEmpty { null }
    val machineId = s("id")?.let { Ids.parse(it, "machine.id") }
    val name = s("name")
    var locId = s("locationId")?.let { Ids.parse(it, "machine.locationId") }
    val locName = s("location")
    if (locId == null && locName != null) {
        locId = GymLocations.selectAll().where { (GymLocations.userId eq uid) and GymLocations.deletedAt.isNull() }
            .firstOrNull { it[GymLocations.name].trim().equals(locName, ignoreCase = true) }?.get(GymLocations.id)
            ?: validation("no location named '$locName'", "machine.location")
    }
    if (locId == null && machineId == null) {
        locId = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()?.get(UserSettingsTable.currentLocationId)
            ?: validation("machine.name needs a location: give locationId/location or set a current location", "machine.locationId")
    }
    return MergeMachineInput(locId, machineId, name)
}

internal val MERGE_TOOLS: List<Tool> = listOf(
    Tool(
        name = "request_exercise_merge", title = "종목 합치기 요청",
        description = "예전에 기구별로 따로 만든 내 종목(예: 'MAG 그립 랫풀다운')을 기본 종목(랫풀다운) + 기구로 합치자고 제안합니다. 바로 합치지 않고 PENDING 요청만 만들며(DB 는 그대로), 사용자가 앱에서 승인해야 합쳐지고 30일 안에 되돌릴 수 있습니다. 7일 안에 결정이 없으면 만료됩니다. 같은 원본에 대기 중인 요청이 있으면 그것을 돌려줍니다. 원본은 내가 만든 종목만, 대상은 같은 종류(또는 한쪽이 MACHINE)여야 합니다. / Proposes merging a custom per-machine exercise into a base exercise + machine. Only creates a PENDING request (nothing changes); the user must approve it in the app, and merges can be undone for 30 days. Expires in 7 days; returns the existing pending request for the same source exercise.",
        write = true,
        input = S.obj(
            "fromExerciseId" to idS, "fromExerciseName" to S.str("원본(내 종목) 이름. fromExerciseId 대신"),
            "intoExerciseId" to idS, "intoExerciseName" to S.str("대상 종목 이름. intoExerciseId 대신"),
            "machine" to S.obj(
                "locationId" to idS, "location" to S.str("장소 이름(locationId 대신). 생략하면 현재 장소"),
                "id" to idS, "name" to S.str("기구 이름. 그 장소에 없으면 승인 때 만들고 대상 종목에 연결"),
                desc = "옮긴 기록에 붙일 기구(선택). 모르면 생략하고 지어내지 마세요",
            ),
            "reason" to S.str("사용자에게 보여줄 합치기 이유(최대 500자)"),
            required = listOf("reason"),
        ),
        output = S.obj(
            "status" to S.str(enum = listOf("PENDING")), "created" to S.bool("false 면 이미 있던 PENDING 요청"),
            "request" to S.anyObj("ExerciseMerge: id, from{id,name}, into{id,name}, machine?, counts{sessions,sets,oneRms,programs,scheduled,machines}, status, createdAt"),
            "message" to S.str(), required = listOf("status", "request"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val fromId = a.str("fromExerciseId"); val fromName = a.str("fromExerciseName", max = 100)
            val intoId = a.str("intoExerciseId"); val intoName = a.str("intoExerciseName", max = 100)
            if ((fromId == null) == (fromName == null)) validation("exactly one of fromExerciseId or fromExerciseName is required", "fromExerciseId")
            if ((intoId == null) == (intoName == null)) validation("exactly one of intoExerciseId or intoExerciseName is required", "intoExerciseId")
            val reason = a.str("reason", required = true, max = 500)!!
            val machineArg = a.obj("machine")
            val (dto, created) = dbQuery {
                val from = pickExercise(ctx.userId, fromId, fromName, true, "fromExercise")
                val into = pickExercise(ctx.userId, intoId, intoName, false, "intoExercise")
                val spec = machineArg?.let { machineInput(ctx.userId, it).toSpec() }
                val (row, created) = createMergeRequest(ctx.userId, from, into, spec, ctx.principal.connectionId, ctx.principal.clientName, reason)
                mergeDtos(listOf(row)).single() to created
            }
            val c = dto.counts
            ToolOutput(
                (if (created) "합치기 요청을 만들었습니다" else "이미 대기 중인 합치기 요청이 있습니다") +
                    ": ${dto.from.name} → ${dto.into.name} (운동 ${c.sessions}회·${c.sets}세트, 1RM ${c.oneRms}건, 프로그램 ${c.programs}개). 사용자가 앱에서 승인해야 합쳐집니다.",
                buildJsonObject {
                    put("status", "PENDING")
                    put("created", created)
                    put("request", mergeJson(dto))
                    put("message", "합치기는 아직 실행되지 않았습니다. 사용자가 앱에서 승인하면 실행되고, 30일 안에 되돌릴 수 있습니다.")
                },
            )
        },
    ),
    Tool(
        name = "list_merge_requests", title = "종목 합치기 목록",
        description = "내 종목 합치기 요청·완료 목록(status, counts, 되돌리기 기한 undoUntil)을 읽습니다. / Lists the user's exercise merge requests and completed merges (status, counts, undoUntil).",
        write = false,
        input = S.obj(
            "status" to S.str("PENDING | DONE | UNDONE | REJECTED | EXPIRED. 생략하면 전부", enum = MERGE_STATUSES.toList()),
            "limit" to S.int("기본 50, 최대 100", 1, 100),
        ),
        output = S.obj("requests" to S.arr(S.anyObj("ExerciseMerge")), required = listOf("requests")),
        run = { ctx, a ->
            val status = a.enum("status", MERGE_STATUSES)
            val limit = a.int("limit", 1, 100, default = 50)!!
            val list = dbQuery { listMerges(ctx.userId, status, limit) }
            ToolOutput(
                if (list.isEmpty()) "합치기 요청이 없습니다." else "합치기 ${list.size}건: " + list.joinToString(", ") { "${it.from.name}→${it.into.name} ${it.status}" },
                buildJsonObject { put("requests", JsonArray(list.map(::mergeJson))) },
            )
        },
    ),
)
