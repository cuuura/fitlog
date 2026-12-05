package com.fitlog.mcp

import com.fitlog.location.locationCheck
import com.fitlog.account.patchExerciseUnits
import com.fitlog.account.patchExerciseWeightMeanings
import com.fitlog.account.loadSettings
import com.fitlog.core.AppJson
import com.fitlog.core.DeletionRequests
import com.fitlog.core.GymLocations
import com.fitlog.core.Exercises
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.Ids
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.dbQuery
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.ProgramDefinition
import com.fitlog.exercise.EXERCISE_TYPES
import com.fitlog.exercise.MUSCLES
import com.fitlog.importing.ImportChannel
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.importing.ImportContext
import com.fitlog.importing.ImportOutcome
import com.fitlog.importing.ImportRequest
import com.fitlog.importing.Resolution
import com.fitlog.scheduled.findScheduled
import com.fitlog.scheduled.setScheduledSkipped
import com.fitlog.core.ImportItems
import com.fitlog.core.lockUser
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.jetbrains.exposed.exceptions.ExposedSQLException
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.time.ZoneId
import java.util.UUID

private val idS = S.str("UUID", format = "uuid")
internal const val UNIT_DESC = "이 종목의 표시 단위. 사용자가 lb 로 말한 종목은 LB — 무게 값은 항상 kg 로 바꿔 넣음"
internal val noteS = S.str("이력 화면에 표시할 설명(최대 500자)")
internal val onConflictS = S.str("ASK(기본): 충돌이 남으면 저장하지 않고 목록 반환 / SKIP_ALL: 충돌 항목을 건너뛰고 저장", enum = listOf("ASK", "SKIP_ALL"))
internal val resolutionsS = S.map(
    S.anyObj("{action: SKIP|KEEP_BOTH|REPLACE|MAP_TO|CREATE|UNLINK|SET, exerciseId?, exercise?, value?}"),
    "충돌 id → 해결 방법(이전 호출이 돌려준 conflictId 기준)",
)

internal val writeOut = S.obj(
    "status" to S.str("SAVED 또는 NEEDS_RESOLUTION", enum = listOf("SAVED", "NEEDS_RESOLUTION")),
    "created" to S.bool("false 면 같은 묶음이 이미 저장되어 있어 바뀐 것이 없음"),
    "counts" to S.anyObj("created=false 일 때 종류별 UNCHANGED/SKIP 등 개수"),
    "noChangeReason" to S.str("created=false 일 때 바뀐 것이 없는 이유. 기존 세션 수정은 edit_sessions"),
    "importBatchId" to idS,
    "batch" to S.anyObj("ImportBatch: id, createdAt, channel, clientName, note, summary"),
    "conflicts" to S.arr(S.anyObj("Conflict: conflictId, code, path, message, allowed, existing?, candidates?, suggested?")),
    "unresolved" to S.arr(S.str()),
    "counts" to S.anyObj(),
    "message" to S.str(),
    "programWarnings" to S.arr(S.obj("path" to S.str(), "message" to S.str(), required = listOf("path", "message"))),
    "resolved" to S.arr(
        S.obj(
            "exercise" to S.obj("id" to idS, "name" to S.str(), required = listOf("id", "name")),
            "machine" to S.obj("id" to idS, "name" to S.str(), "locationName" to S.str(), required = listOf("id", "name")),
            "matchedBy" to S.str("기구를 어떻게 정했는지: ID | NAME | CREATED(이번에 새로 만듦). 기구가 없는 줄은 생략", enum = listOf("ID", "NAME", "CREATED")),
            required = listOf("exercise"),
        ),
        "저장한 세션의 종목 줄마다 사용된 종목과 기구(기구 2단계). 새로 저장한 세션이 없으면 생략",
    ),
    required = listOf("status"),
)

private inline fun <reified T> enc(v: T): JsonElement = AppJson.encodeToJsonElement(v)

private fun parseResolutions(a: Args): Map<String, Resolution> {
    val o = a.obj("resolutions") ?: return emptyMap()
    return try {
        AppJson.decodeFromJsonElement(MapSerializer(String.serializer(), Resolution.serializer()), o)
    } catch (e: SerializationException) {
        validation("resolutions is invalid: ${e.message}", "resolutions")
    } catch (e: IllegalArgumentException) {
        validation("resolutions is invalid: ${e.message}", "resolutions")
    }
}

/** created=false 인 이유(contracts/v1.2/session-edit.md 2절). 같은 묶음 재전송이면 null(기존 문구 유지) */
private fun noChangeReason(out: ImportOutcome.Saved): String? =
    if (!out.sameBundle && (out.counts["sessions"]?.get("UNCHANGED") ?: 0) > 0)
        "기존 세션과 같은 세션으로 보았습니다(import 는 기존 세션의 장소·기구·세트를 고치지 않습니다). 기존 세션 수정은 edit_sessions 를 쓰세요."
    else null

/** 쓰기 도구 공통: 묶음을 만들어 config.importer 로 가져온다 (import.md 파이프라인) */
internal suspend fun importBundle(
    ctx: ToolCtx, a: Args, bundle: JsonObject, tz: String? = null,
    afterSave: (org.jetbrains.exposed.sql.Transaction.(ImportOutcome.Saved) -> Unit)? = null,
): ToolOutput {
    val onConflict = a.enum("onConflict", listOf("ASK", "SKIP_ALL")) ?: "ASK"
    val req = ImportRequest(
        bundle = bundle,
        channel = "MCP",
        clientName = ctx.principal.clientName,
        tz = tz,
        onConflict = onConflict,
        resolutions = parseResolutions(a),
    )
    val ictx = ImportContext(ctx.userId, ImportChannel.MCP, ctx.principal.clientName, ctx.principal.connectionId, afterSave)
    return when (val out = ctx.config.importer.import(ictx, req)) {
        is ImportOutcome.Saved -> {
            val b = out.batch
            val sum = b.summary.entries.filter { it.value != 0 }.joinToString(", ") { "${it.key} ${it.value}" }
            val machineLines = out.resolved.mapNotNull { r ->
                val m = r["machine"] as? JsonObject ?: return@mapNotNull null
                val ex = ((r["exercise"] as? JsonObject)?.get("name") as? JsonPrimitive)?.content ?: return@mapNotNull null
                val loc = (m["locationName"] as? JsonPrimitive)?.content
                val by = (r["matchedBy"] as? JsonPrimitive)?.content
                "$ex → ${(m["name"] as JsonPrimitive).content}" + (loc?.let { " ($it)" } ?: "") + (if (by == "CREATED") " [새 기구]" else "")
            }
            val msg = if (out.created) "저장했습니다" + (if (sum.isNotEmpty()) " ($sum)" else "") + ". $SAVED_NOTICE." +
                (if (machineLines.isNotEmpty()) " 기구: " + machineLines.joinToString("; ") + "." else "")
            else noChangeReason(out) ?: "이미 저장된 같은 묶음입니다. 바뀐 것이 없습니다."
            ToolOutput(
                msg,
                buildJsonObject {
                    put("status", "SAVED")
                    put("created", out.created)
                    put("importBatchId", b.id.toString())
                    put("batch", enc(b))
                    if (out.resolved.isNotEmpty()) put("resolved", JsonArray(out.resolved))
                    if (!out.created) {
                        put("counts", enc(out.counts))
                        put("noChangeReason", noChangeReason(out) ?: "이미 저장된 같은 묶음입니다. 바뀐 것이 없습니다.")
                    }
                    put("message", "$SAVED_NOTICE")
                },
            )
        }
        is ImportOutcome.NeedsResolution -> {
            val p = out.preview
            ToolOutput(
                "충돌 ${p.conflicts.size}건이 남아 저장하지 않았습니다. conflicts 의 allowed 중 하나를 골라 resolutions 에 넣고 다시 호출하세요.",
                buildJsonObject {
                    put("status", "NEEDS_RESOLUTION")
                    put("created", false)
                    put("conflicts", enc(p.conflicts))
                    put("unresolved", enc(p.unresolved))
                    put("counts", enc(p.counts))
                    put("message", "저장되지 않았습니다. 충돌을 해결한 뒤 같은 묶음에 resolutions 를 붙여 다시 호출하세요.")
                },
                code = "NEEDS_RESOLUTION",
            )
        }
    }
}

internal fun bundleOf(a: Args, vararg parts: Pair<String, JsonElement>): JsonObject = buildJsonObject {
    put("schemaVersion", 1)
    a.str("note", max = 500)?.let { put("note", it) }
    parts.forEach { (k, v) -> put(k, v) }
}

private val DELETE_ENTITIES = mapOf(
    "session" to "workout_session",
    "program" to "program",
    "program_instance" to "program_instance",
    "exercise" to "exercise",
    "body_measurement" to "body_measurement",
    "scheduled_workout" to "scheduled_workout",
    "one_rm_measurement" to "one_rm_measurement",
    "gym_location" to "gym_location",
)

/** 내 것이고 삭제되지 않은 대상이면 요약(label), 아니면 404 */
private fun org.jetbrains.exposed.sql.Transaction.deletionLabel(userId: UUID, table: String, id: UUID): String {
    val missing = "삭제 요청 대상을 찾을 수 없습니다(내 데이터만 요청할 수 있습니다)"
    return when (table) {
        "workout_session" -> {
            val r = WorkoutSessions.selectAll().where {
                (WorkoutSessions.id eq id) and (WorkoutSessions.userId eq userId) and WorkoutSessions.deletedAt.isNull()
            }.singleOrNull() ?: notFound(missing)
            val n = SessionExercises.selectAll().where { (SessionExercises.sessionId eq id) and SessionExercises.deletedAt.isNull() }.count()
            val date = r[WorkoutSessions.startedAt].atZone(ZoneId.of(r[WorkoutSessions.tz])).toLocalDate()
            "$date 운동 세션 (종목 ${n}개)"
        }
        "program" -> {
            val r = Programs.selectAll().where { (Programs.id eq id) and (Programs.ownerId eq userId) and Programs.deletedAt.isNull() }
                .singleOrNull() ?: notFound(missing)
            "프로그램 ${r[Programs.name]}"
        }
        "program_instance" -> {
            val r = ProgramInstances.selectAll().where {
                (ProgramInstances.id eq id) and (ProgramInstances.userId eq userId) and ProgramInstances.deletedAt.isNull()
            }.singleOrNull() ?: notFound(missing)
            val name = runCatching { AppJson.decodeFromString<ProgramDefinition>(r[ProgramInstances.definition]).name }.getOrDefault("프로그램")
            "진행 중인 프로그램 $name (시작 ${r[ProgramInstances.startDate]})"
        }
        "exercise" -> {
            val r = Exercises.selectAll().where { (Exercises.id eq id) and (Exercises.ownerId eq userId) and Exercises.deletedAt.isNull() }
                .singleOrNull() ?: notFound(missing)
            "종목 ${r[Exercises.nameKo]}"
        }
        "gym_location" -> {
            val r = GymLocations.selectAll().where { (GymLocations.id eq id) and (GymLocations.userId eq userId) and GymLocations.deletedAt.isNull() }
                .singleOrNull() ?: notFound(missing)
            "운동 장소 ${r[GymLocations.name]}"
        }
        "scheduled_workout" -> {
            val w = findScheduled(userId, id) ?: notFound(missing)
            "${w.plannedDate} 예정 운동 ${w.title} (종목 ${w.items.size}개)"
        }
        "one_rm_measurement" -> {
            val r = OneRmMeasurements.selectAll().where {
                (OneRmMeasurements.id eq id) and (OneRmMeasurements.userId eq userId) and OneRmMeasurements.deletedAt.isNull()
            }.singleOrNull() ?: notFound(missing)
            val name = Exercises.selectAll().where { Exercises.id eq r[OneRmMeasurements.exerciseId] }.singleOrNull()?.get(Exercises.nameKo) ?: "종목"
            "${r[OneRmMeasurements.measuredAt].atZone(ZoneId.of(userTz(userId))).toLocalDate()} $name 1RM ${r[OneRmMeasurements.weightKg].toDouble()}kg"
        }
        else -> {
            val r = BodyMeasurements.selectAll().where {
                (BodyMeasurements.id eq id) and (BodyMeasurements.userId eq userId) and BodyMeasurements.deletedAt.isNull()
            }.singleOrNull() ?: notFound(missing)
            val parts = listOfNotNull(
                r[BodyMeasurements.weightKg]?.let { "체중 ${it.toDouble()}kg" },
                r[BodyMeasurements.bodyFatPct]?.let { "체지방률 ${it.toDouble()}%" },
                r[BodyMeasurements.skeletalMuscleKg]?.let { "골격근량 ${it.toDouble()}kg" },
                r[BodyMeasurements.bodyFatMassKg]?.let { "체지방량 ${it.toDouble()}kg" },
                r[BodyMeasurements.leanBodyMassKg]?.let { "제지방량 ${it.toDouble()}kg" },
                r[BodyMeasurements.bmrKcal]?.let { "기초대사량 ${it}kcal" },
            )
            "${r[BodyMeasurements.measuredAt].atZone(ZoneId.of(userTz(userId))).toLocalDate()} ${parts.joinToString(" ")}"
        }
    }
}

private suspend fun createDeletionRequest(ctx: ToolCtx, entity: String, id: UUID, reason: String): Pair<JsonObject, Boolean> {
    val table = DELETE_ENTITIES.getValue(entity)
    suspend fun tx() = dbQuery {
        val now = Times.now()
        val label = deletionLabel(ctx.userId, table, id)
        // 기한이 지난 PENDING 은 닫는다(같은 대상에 새 요청을 만들 수 있게)
        DeletionRequests.update({
            (DeletionRequests.userId eq ctx.userId) and (DeletionRequests.entity eq table) and
                (DeletionRequests.entityId eq id) and (DeletionRequests.status eq "PENDING") and (DeletionRequests.expiresAt lessEq now)
        }) {
            it[status] = "EXPIRED"
            it[decidedAt] = now
        }
        val existing = DeletionRequests.selectAll().where {
            (DeletionRequests.userId eq ctx.userId) and (DeletionRequests.entity eq table) and
                (DeletionRequests.entityId eq id) and (DeletionRequests.status eq "PENDING")
        }.singleOrNull()
        if (existing != null) return@dbQuery deletionJson(existing) to false
        val rid = Ids.newId()
        DeletionRequests.insert {
            it[DeletionRequests.id] = rid
            it[userId] = ctx.userId
            it[connectionId] = ctx.principal.connectionId
            it[clientName] = ctx.principal.clientName
            it[DeletionRequests.entity] = table
            it[entityId] = id
            it[DeletionRequests.label] = label
            it[DeletionRequests.reason] = reason
            it[status] = "PENDING"
            it[createdAt] = now
            it[expiresAt] = now.plusSeconds(7L * 24 * 3600)
        }
        deletionJson(DeletionRequests.selectAll().where { DeletionRequests.id eq rid }.single()) to true
    }
    return try {
        tx()
    } catch (e: ExposedSQLException) {
        // 같은 대상 동시 요청: 유니크 인덱스에 걸리면 이미 있는 PENDING 을 돌려준다
        if (e.sqlState != "23505") throw e
        tx()
    }
}

/** start_program 결과가 저장됐으면 만들어진(또는 이미 있던 같은) 인스턴스의 nextSession·warnings 를 더한다. 저장 안 됐으면 그대로 */
private suspend fun withStartReport(
    ctx: ToolCtx, out: ToolOutput, given: GivenWeights, override: Pair<String, List<String>>? = null, locationId: UUID? = null,
): ToolOutput {
    if ((out.data["status"] as? JsonPrimitive)?.content != "SAVED") return out
    val batchId = (out.data["importBatchId"] as? JsonPrimitive)?.content?.let { runCatching { UUID.fromString(it) }.getOrNull() } ?: return out
    val report = dbQuery {
        lockUser(ctx.userId)
        val instanceId = ImportItems.selectAll()
            .where { (ImportItems.batchId eq batchId) and (ImportItems.entity eq "program_instance") }
            .firstOrNull()?.get(ImportItems.entityId) ?: return@dbQuery null
        val row = loadInstanceRow(ctx.userId, instanceId) ?: return@dbQuery null
        val inst = mcpInstanceView(ctx.config.engine, row)
        // 장소 확장 묶음 2 1-4: 이 장소에 없을 수 있는 종목은 막지 않고 경고로만 더한다
        val check = locationCheck(ctx.userId, com.fitlog.program.instance.InstanceCtx(row).definition, locationId)
        Triple(programReport(ctx.userId, inst, mapOf("tm" to given.tm, "working" to given.working)).plusWarnings(notAvailableHereWarnings(check)).plusWarnings(duplicateActiveWarnings(inst.sameProgramActive)), inst.id, basisFor(ctx.userId, inst.id, given)) to check
    } ?: return out
    val (triple, check) = report
    val (r, instanceId, basis) = triple
    val extra = buildMap<String, JsonElement> {
        put("instanceId", JsonPrimitive(instanceId.toString()))
        if (basis.isNotEmpty()) put("basis", basis)
        override?.let { put("overridden", overriddenJson(it.first, it.second)) }
        check?.let { put("locationCheck", locationCheckJson(it)) }
    }
    return ToolOutput(out.text + r.text(), r.applyTo(JsonObject(out.data + extra)), out.code)
}

// ---------------------------------------------------------------- 쓰기 도구 (fitlog.write)

internal val WRITE_TOOLS: List<Tool> = listOf(
    Tool(
        name = "import_bundle", title = "묶음 가져오기",
        description = "import 스키마(exercises, programs, startPrograms, sessions, bodyMeasurements)의 묶음을 가져옵니다. 충돌이 없으면 바로 저장, 있으면 저장하지 않고 충돌 목록을 돌려줍니다. / Import a bundle; saves immediately if no conflicts, otherwise returns the conflicts without saving.",
        write = true,
        input = S.obj(
            "bundle" to S.anyObj("import.schema.json 형식 (schemaVersion: 1 필수). 스키마: /v1/public/schema/import.json. 사용자가 lb 로 말한 종목은 무게를 kg 로 바꾸고 exercises[].unit 또는 exerciseUnits{종목id: LB} 로 단위 지정. sessions[].exercises[].sets[].weightKg 는 기구 loadBasis 가 PER_SIDE 면 양쪽 원판 합계(빈 무게 제외), TOTAL 은 빈 무게 포함 합계, STACK 은 핀 숫자 그대로, PER_ARM 은 한쪽 팔 무게. 세션 location 이 없으면 시작이 36시간 이내일 때만 현재 장소"),
            "resolutions" to resolutionsS, "onConflict" to onConflictS,
            required = listOf("bundle"),
        ),
        output = writeOut,
        run = { ctx, a -> importBundle(ctx, a, a.obj("bundle", required = true)!!) },
    ),
    Tool(
        name = "create_program", title = "프로그램 만들기",
        description = "프로그램 정의를 검증해 내 프로그램으로 저장합니다. 작업 무게(WORKING) 기준 종목은 의도를 적으세요: lifts.<key>.startPercent(1RM 대비 시작 비율 0.3~1.0) 또는 세트의 rir(목표 여유 횟수 0~5)이 있으면 서버가 1RM 에서 시작 무게를 역산합니다. 최상위 workingPercent 는 '1RM 대비 첫 본세트 무게' 비율(보통 0.65~0.85)이며 1.0 을 넣지 마세요. 비우면 횟수·rir 로 자동 계산합니다. 설명에 RIR 을 적었다면 세트에도 rir 을 넣으세요. 응답의 programWarnings 를 확인하세요. 증량 조건: CUSTOM success.requireRir=true 면 RIR 을 기록한 세트는 RIR >= 목표 rir 이어야 성공(안 적은 세트는 횟수로만 판정), LINEAR·DOUBLE·CUSTOM(ADD_KG success)의 stepUp(1~3)은 종목에 중량 단계 프로필이 있으면 증량을 incrementKg 대신 유효 무게 stepUp칸 위(보조 종목은 아래)로 합니다. Progression: CUSTOM success.requireRir=true requires logged RIR >= target rir for success (sets without logged RIR are judged by reps); stepUp (1-3) on LINEAR/DOUBLE/CUSTOM ADD_KG moves up that many valid weight-step values instead of incrementKg when the exercise has a weight-step profile (down for assisted). lb 로 말한 무게는 kg 로 바꾸고 그 종목은 set_exercise_units 로 LB 지정하세요. / Validate and save a program definition as my program. For working-weight lifts state the intent: lifts.<key>.startPercent (0.3-1.0 of 1RM) or per-set rir (0-5) lets the server derive start weights from a 1RM.",
        write = true,
        input = S.obj(
            "definition" to S.anyObj("program.schema.json 형식. 스키마: /v1/public/schema/program.json"),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
            required = listOf("definition"),
        ),
        output = writeOut,
        run = { ctx, a ->
            val def = a.obj("definition", required = true)!!
            val out = importBundle(ctx, a, bundleOf(a, "programs" to buildJsonArray { add(buildJsonObject { put("definition", def) }) }))
            // 저장을 막지 않는 주의 사항(불가능한 시작 비율, 설명에만 있는 RIR)을 같이 돌려준다
            val warnings = (com.fitlog.program.schema.ProgramValidator.validate(def, com.fitlog.program.catalog.ExerciseIndex.load(ctx.userId).resolver) as? com.fitlog.program.schema.ValidationResult.Valid)
                ?.let { com.fitlog.engine.programWarnings(it.definition, userFormulaOf(ctx.userId)) }.orEmpty()
            if (warnings.isEmpty()) out
            else ToolOutput(out.text + programWarningText(warnings), JsonObject(out.data + ("programWarnings" to programWarningJson(warnings))), out.code)
        },
    ),
    Tool(
        name = "start_program", title = "프로그램 시작",
        description = "프로그램(내 것 또는 템플릿)을 시작일과 시작 무게로 시작합니다. 사용자의 1RM 을 알면 oneRm 으로 넘기세요: 서버가 프로그램 의도(횟수·RIR)에 맞춰 TM·작업 무게를 계산합니다. working 은 첫 본세트에 실제로 드는 무게이지 1RM 이 아닙니다(1RM 을 working 에 넣으면 너무 무겁게 처방됩니다). 응답의 nextSession 으로 세트별 무게를 확인하고 warnings 가 있으면 사용자에게 알리세요. basis 에 키별 계산 근거(1RM·비율·횟수·RIR)가 나옵니다. 서버는 다음 3회차의 작업 무게가 현재 1RM(실측·환산·기록 추정) 기준 그 횟수로 불가능하거나 oneRm 과 tm/working 이 5% 넘게 다르면 저장하지 않고 오류(violations·suggested)를 돌려줍니다. 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰고, 썼다면 그 사실을 사용자에게 말하세요. startDate 가 미래면 첫 회차가 그날로 잡힙니다 (SHIFT 도). 요일 고정은 skipPolicy FIXED_DATE + weekdays. 사용자가 요일을 말했으면 프로그램 days[].weekday 를 그 요일로 적고 skipPolicy FIXED_DATE 를 쓰며 임의로 다른 요일을 고르지 마세요(If the user named weekdays, use them with FIXED_DATE; do not pick others). 값이 모자라면 INSTANCE_NEEDS_VALUE 충돌과 제안값을 돌려줍니다. / Start a program with start date and starting weights. If you know the user's 1RM pass it as oneRm: the server computes TM/working from it using the program's rep/RIR intent. working is the weight actually lifted for the first working set, NOT a 1RM. Check nextSession in the response (per-set prescription) and relay any warnings; basis shows how each value was computed. If the next 3 sessions exceed what the user's current 1RM allows (or oneRm and tm/working disagree by >5%), nothing is saved and an error with violations and suggested values is returned. Use override: {reason} only when the user explicitly wants it, and tell the user you did. Missing values are returned as conflicts with suggestions.",
        write = true,
        input = S.obj(
            "program" to S.obj("id" to idS, "templateKey" to S.str("예: stronglifts-5x5"), desc = "id 또는 templateKey 중 하나"),
            "startDate" to S.str("YYYY-MM-DD. 미래면 첫 회차가 그날로 잡힙니다(SHIFT 도. 첫 날에 요일이 있으면 그날부터 그 요일의 첫 날). 요일 고정은 skipPolicy FIXED_DATE + weekdays", format = "date"),
            "tm" to S.map(S.num(min = 0.0), "리프트 키 → TM(트레이닝 맥스, kg). 1RM 이 아님(보통 1RM 의 90%). 1RM 을 알면 oneRm 으로 / Training max per lift key, NOT the 1RM; pass oneRm instead if you know the 1RM"),
            "working" to S.map(S.num(min = 0.0), "리프트 키 → 작업 무게(kg) = 첫 본세트에 실제로 드는 무게. 1RM 이 아님(104kg 1RM 을 넣으면 104kg 으로 처방됨). 1RM 을 알면 oneRm 으로 / Weight actually lifted for the first working set, NOT the 1RM; pass oneRm if you know the 1RM"),
            "oneRm" to S.map(S.num(min = 0.0), "리프트 키 → 그 종목의 1RM(kg). 서버가 키에 맞춰 round(1RM × 시작 비율)로 tm/working(RPE 하중은 e1rm)을 채웁니다. 같은 키를 tm/working 에 직접 주면 그 값이 우선. 프로그램에 없는 키는 오류(유효 키를 알려줌) / 1RM per lift key; server converts it to tm/working/e1rm per the program's intent. Explicit tm/working for the same key wins"),
            "skipPolicy" to S.str(enum = listOf("SHIFT", "FIXED_DATE")), "tz" to S.str("IANA 시간대. 기본 Asia/Seoul"),
            "weekdays" to S.map(S.str(enum = listOf("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")), "날 키(A·B…) → 요일. 안 준 날은 프로그램 그대로"),
            "e1rm" to S.map(S.num(min = 0.0), "리프트 키 → 기준 1RM(kg). RPE 하중을 쓰는 프로그램에서 필요(없으면 INSTANCE_NEEDS_VALUE 로 제안값을 돌려줌)"),
            "durationWeeks" to S.int("N주 뒤에 끝내기(1~104). 단계(phases)가 있는 프로그램에는 쓸 수 없음. 안 주면 프로그램 그대로", 1, 104),
            "onEnd" to S.obj(
                "type" to S.str(enum = listOf("REPEAT", "FINISH", "NEXT_PROGRAM")),
                "programId" to idS, "carryTm" to S.bool("NEXT_PROGRAM: 같은 종목의 TM·작업 무게·1RM 을 이어받기(기본 true)"),
                required = listOf("type"), desc = "끝나는 시점의 동작. 끝이 있는(phases 또는 durationWeeks) 프로그램에만. 기본: phases 면 REPEAT, durationWeeks 만 있으면 FINISH",
            ),
            "slotChoices" to S.map(idS, "선택형 보조 슬롯 키 → 종목 id. 슬롯은 프로그램 정의의 lifts.<key>.slot 이 있는 곳(라벨·근육 조건). 주동근이 조건에 맞는 종목만 가능. 안 주면 앱에서 나중에 고름"),
            "override" to overrideS,
            "locationId" to S.str("이 장소 기준으로 못 하는 종목을 확인(없을 수 있으면 warnings 에 NOT_AVAILABLE_HERE, 막지 않음). 생략=현재 장소", format = "uuid"),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
            required = listOf("program", "startDate"),
        ),
        output = withProps(writeOut, "locationCheck" to locationCheckS, "nextSession" to nextSessionS, "warnings" to warningsS, "basis" to basisS, "overridden" to overriddenS),
        run = { ctx, a ->
            val program = a.obj("program", required = true)!!
            val startDate = a.str("startDate", required = true)!!
            parseDate(startDate, "startDate")
            val sp = buildJsonObject {
                put("program", program)
                put("startDate", startDate)
                if (a.has("tm")) put("tm", a.obj("tm")!!)
                if (a.has("working")) put("working", a.obj("working")!!)
                if (a.has("oneRm")) put("oneRm", a.obj("oneRm")!!)
                a.enum("skipPolicy", listOf("SHIFT", "FIXED_DATE"))?.let { put("skipPolicy", it) }
                if (a.has("weekdays")) put("weekdays", a.obj("weekdays")!!)
                if (a.has("e1rm")) put("e1rm", a.obj("e1rm")!!)
                a.int("durationWeeks", 1, 104)?.let { put("durationWeeks", it) }
                if (a.has("onEnd")) put("onEnd", a.obj("onEnd")!!)
                if (a.has("slotChoices")) put("slotChoices", a.obj("slotChoices")!!)
            }
            val given = GivenWeights(a.numMap("oneRm"), a.numMap("tm"), a.numMap("working"), a.numMap("e1rm"))
            val reason = a.overrideReason()
            var codes: List<String> = emptyList()
            // 저장과 같은 트랜잭션에서 다음 3회차를 검사한다(막으면 되돌려 아무것도 저장하지 않는다)
            val out = importBundle(
                ctx, a, bundleOf(a, "startPrograms" to JsonArray(listOf(sp))), tz = a.str("tz"),
                afterSave = { saved ->
                    val instanceId = ImportItems.selectAll()
                        .where { (ImportItems.batchId eq saved.batch.id) and (ImportItems.entity eq "program_instance") }
                        .firstOrNull()?.get(ImportItems.entityId)
                    if (instanceId != null) {
                        codes = checkPrescription(ctx.config.engine, ctx.userId, instanceId, "start_program", given, reason)
                        // 차단을 넘겼으면 START 이력에 override 사유를 남긴다
                        if (reason != null && codes.isNotEmpty()) {
                            com.fitlog.core.ProgramInstanceChanges.update({
                                (com.fitlog.core.ProgramInstanceChanges.instanceId eq instanceId) and (com.fitlog.core.ProgramInstanceChanges.kind eq "START")
                            }) { it[com.fitlog.core.ProgramInstanceChanges.reason] = reason.take(200) }
                        }
                    }
                },
            )
            withStartReport(ctx, out, given, reason?.takeIf { out.data["created"]?.jsonPrimitive?.content == "true" }?.let { it to codes }, if (a.has("locationId")) a.uuid("locationId") else null)
        },
    ),
    Tool(
        name = "log_session", title = "운동 기록 추가",
        description = "이미 한 운동 세션 한 건(종목·세트)을 기록합니다. 사용자가 lb 로 말한 무게는 kg 로 바꿔 넣고 그 종목은 set_exercise_units 로 LB 지정하세요. 종목은 id 또는 이름으로 지정합니다. 기구·브랜드·그립이 다른 것은 새 종목이 아니라 기본 종목 + 줄의 machine({name} 또는 {id})으로 기록하세요(장소는 session.location, 생략하면 현재 장소; list_exercise_machines 로 기구 확인). 기구 이름을 못 찾거나 여럿이면 UNKNOWN_MACHINE 충돌(MAP_TO | CREATE_MACHINE | NO_MACHINE)을 돌려줍니다. 응답의 resolved 에 종목 줄마다 쓰인 기구가 나옵니다. exercises·sets 배열 순서가 수행 순서입니다. 앞으로 할 하루짜리 운동 계획은 schedule_workout, 여러 주 반복 규칙은 create_program 을 쓰세요. / Log one workout session that was already done; exercises by id or name. For a future one-day plan use schedule_workout; for a multi-week program use create_program.",
        write = true,
        input = S.obj(
            "session" to S.anyObj("import.schema.json 의 session: startedAt, location?({id}|{name}, 생략=현재 장소), exercises[{exercise:{id|name}, machine?({id}|{name}: 그 장소에서 쓴 기구, 모르면 생략·지어내지 말 것), supersetGroup?(1~8자, 같은 값끼리 슈퍼세트), sets[{weightKg(kg. 기구 loadBasis 가 PER_SIDE 면 양쪽 원판 합계·빈 무게 제외, TOTAL 은 빈 무게 포함 합계, STACK 은 핀 숫자 그대로, PER_ARM 은 한쪽 팔 무게. 모르면 사용자가 말한 숫자), reps, setType?(NORMAL|DROP|FAILURE), isWarmup?,...}]}] ..."),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
            required = listOf("session"),
        ),
        output = writeOut,
        run = { ctx, a ->
            val s = a.obj("session", required = true)!!
            importBundle(ctx, a, bundleOf(a, "sessions" to JsonArray(listOf(s))))
        },
    ),
    Tool(
        name = "schedule_workout", title = "예정 운동 추가",
        description = "앞으로 할 하루짜리 운동 계획(날짜·제목·종목별 세트 목표)을 예정 운동으로 저장합니다. lb 로 말한 무게는 kg 로 바꾸고 그 종목은 set_exercise_units 로 LB 지정하세요. 사용자가 그날 앱에서 눌러 시작하면 목표가 채워진 세션이 열립니다. items·sets 배열 순서가 수행 순서입니다. 이미 한 운동 기록은 log_session, 여러 주 반복 규칙은 create_program 을 쓰세요. 같은 날 같은 제목이 있으면 SCHEDULED_DUPLICATE 충돌(SKIP/KEEP_BOTH/REPLACE)로 알려줍니다. 예: 벨트 스쿼트 80kg×12 → {targetWeightKg:80,targetReps:12}, 12~15회 → targetReps 12 + targetRepsMax 15. / Save a future one-day workout plan (date, title, per-exercise set targets) as a scheduled workout the user can start in the app. Use log_session for workouts already done and create_program for multi-week programs.",
        write = true,
        input = S.obj(
            "workout" to S.obj(
                "plannedDate" to S.str("할 날짜 YYYY-MM-DD(사용자 현지)", format = "date"),
                "title" to S.str("제목 1~100자. 예: B-2 하체 2"),
                "note" to S.str("메모(최대 1000자). 예: RIR 3~4"),
                "items" to S.arr(
                    S.obj(
                        "exercise" to S.obj("id" to idS, "name" to S.str("종목 이름(한글·영문)"), desc = "id 또는 name 중 하나"),
                        "note" to S.str("종목 메모"),
                        "restSec" to S.int("세트 사이 목표 휴식(초) 0~3600", 0, 3600),
                        "sets" to S.arr(
                            S.obj(
                                "isWarmup" to S.bool("웜업 세트면 true. 기본 false"),
                                "targetWeightKg" to S.num("목표 무게(kg). 덤벨은 한쪽 무게", 0.0),
                                "targetReps" to S.int("목표 횟수(범위면 하한)", 0),
                                "targetRepsMax" to S.int("범위 상한. targetReps 이상이어야 하고 targetReps 도 함께 필요", 0),
                                "targetRir" to S.int("목표 RIR 0~10", 0, 10),
                                "targetRpe" to S.num("목표 RPE 1~10(0.5 단위)", 1.0, 10.0),
                                "targetDurationSec" to S.int("목표 시간(초)", 0),
                            ),
                            "1~50개. 모든 필드 선택",
                        ),
                        required = listOf("exercise", "sets"),
                    ),
                    "1~30개, 순서 = 운동 순서",
                ),
                required = listOf("plannedDate", "title", "items"),
                desc = "예정 운동 하나(import.schema.json 의 scheduledWorkout). id?, tz? 도 가능",
            ),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
            required = listOf("workout"),
        ),
        output = S.obj(
            *writeOut["properties"]!!.jsonObject.map { it.key to it.value }.toTypedArray(),
            "scheduledWorkouts" to S.arr(
                S.obj(
                    "id" to idS, "plannedDate" to S.str(format = "date"), "title" to S.str(), "itemCount" to S.int(),
                    required = listOf("id", "plannedDate", "title", "itemCount"),
                ),
                "이번 호출로 저장된 예정 운동",
            ),
            required = listOf("status"),
        ),
        run = { ctx, a ->
            val w = a.obj("workout", required = true)!!
            val out = importBundle(ctx, a, bundleOf(a, "scheduledWorkouts" to JsonArray(listOf(w))))
            if (out.data["status"]?.jsonPrimitive?.content != "SAVED") out else {
                val batchId = UUID.fromString(out.data["importBatchId"]!!.jsonPrimitive.content)
                val saved = dbQuery {
                    val ids = ImportItems.selectAll().where {
                        (ImportItems.batchId eq batchId) and (ImportItems.entity eq "scheduled_workout") and (ImportItems.action eq "CREATED")
                    }.map { it[ImportItems.entityId] }
                    ids.mapNotNull { findScheduled(ctx.userId, it) }
                }
                val arr = buildJsonArray {
                    saved.forEach {
                        add(buildJsonObject {
                            put("id", it.id.toString()); put("plannedDate", it.plannedDate); put("title", it.title); put("itemCount", it.items.size)
                        })
                    }
                }
                val text = if (saved.isEmpty()) out.text else out.text + saved.joinToString("") { " [${it.plannedDate} ${it.title}, 종목 ${it.items.size}개, id ${it.id}]" }
                ToolOutput(text, JsonObject(out.data + ("scheduledWorkouts" to arr)), out.code)
            }
        },
    ),
    Tool(
        name = "skip_scheduled_workout", title = "예정 운동 건너뛰기",
        description = "예정 운동을 건너뜀(SKIPPED)으로 표시하거나 skipped=false 로 되돌립니다. 삭제는 request_deletion 을 쓰세요. 이미 세션이 있으면 상태는 계속 DONE/IN_PROGRESS 입니다. / Mark a scheduled workout as skipped (or unskip with skipped=false); to delete use request_deletion.",
        write = true,
        input = S.obj("id" to idS, "skipped" to S.bool("기본 true. false 면 건너뜀 해제"), required = listOf("id")),
        output = S.obj("scheduledWorkout" to S.anyObj("예정 운동(status 포함)"), "message" to S.str(), required = listOf("scheduledWorkout")),
        run = { ctx, a ->
            val id = a.uuid("id")
            val skipped = a.bool("skipped") ?: true
            val w = dbQuery {
                lockUser(ctx.userId)
                val r = setScheduledSkipped(ctx.userId, id, skipped, Times.now()) ?: notFound("scheduled workout not found")
                scheduledJson(listOf(r)).single()
            }
            ToolOutput(
                "예정 운동 '${(w["title"] as JsonPrimitive).content}'을(를) " + (if (skipped) "건너뜀으로 표시했습니다" else "건너뜀을 해제했습니다") + " (상태 ${(w["status"] as JsonPrimitive).content}).",
                buildJsonObject { put("scheduledWorkout", w); put("message", if (skipped) "건너뜀으로 표시했습니다." else "건너뜀을 해제했습니다.") },
            )
        },
    ),
    Tool(
        name = "create_exercise", title = "종목 만들기",
        description = "내 종목을 하나 만듭니다. 같은 이름이 있으면 충돌로 알려줍니다. 기구·브랜드·그립이 다른 것은 새 종목이 아닙니다: 기본 종목 + 기구(machine)로 기록하세요(list_exercise_machines). 기존 종목 이름에 기구·브랜드 낱말이 붙은 이름(예: 해머 랫풀다운)은 저장하지 않고 EXERCISE_LOOKS_LIKE_MACHINE 충돌(USE_EXISTING_WITH_MACHINE | CREATE_ANYWAY)로 되묻습니다. 사용자가 lb 로 쓰는 종목이면 unit: LB 를 함께 주세요. / Create a custom exercise; a same-name exercise is reported as a conflict. Machine/brand/grip variants are NOT new exercises: log the base exercise with a machine (list_exercise_machines); names that look like a base exercise plus a machine/brand word return EXERCISE_LOOKS_LIKE_MACHINE. Pass unit: LB if the user works in lb for it.",
        write = true,
        input = S.obj(
            "id" to idS, "nameKo" to S.str(), "nameEn" to S.str(), "type" to S.str(enum = EXERCISE_TYPES.toList()),
            "primaryMuscle" to S.str(enum = MUSCLES.toList()), "secondaryMuscles" to S.arr(S.str(enum = MUSCLES.toList())),
            "unit" to S.str(UNIT_DESC, enum = listOf("KG", "LB")),
            "weightMeaning" to S.str("무게 의미. PER_HAND = weightKg 가 덤벨 한 개 무게, ASSISTED = 보조 무게(숫자를 줄이는 것이 강도를 올리는 것, 1RM 계산 제외). 생략 = 보통 / PER_HAND = one dumbbell, ASSISTED = assistance weight", enum = listOf("PER_HAND", "ASSISTED")),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
            required = listOf("nameKo", "type", "primaryMuscle"),
        ),
        output = writeOut,
        run = { ctx, a ->
            val ex = JsonObject(a.o.filterKeys { it !in setOf("onConflict", "resolutions", "note") })
            importBundle(ctx, a, bundleOf(a, "exercises" to JsonArray(listOf(ex))))
        },
    ),
    Tool(
        name = "set_exercise_units", title = "종목 단위 지정",
        description = "종목별 표시 단위(KG|LB)를 지정합니다. 사용자가 lb 로 말한 종목은 무게를 kg 로 바꿔 기록하고 이 도구로 LB 를 지정하세요. 값이 null 이면 KG(기본)로 되돌립니다. 선택 meanings 로 종목별 무게 의미(PER_HAND 덤벨 한 개 무게 | ASSISTED 보조 무게 | NORMAL 보통으로 덮어씀, null 이면 종목 기본값으로)도 지정할 수 있습니다(units·meanings 중 하나는 필요). 보이는 종목(기본·내 종목)만 가능하며 기록된 무게(kg)는 바뀌지 않습니다. / Set per-exercise display units (KG|LB); null resets to KG. Optional meanings sets per-exercise weight meaning (PER_HAND one dumbbell | ASSISTED assistance weight | NORMAL override to normal; null resets to the exercise default). Weights stay in kg.",
        write = true,
        input = S.obj(
            "units" to S.map(S.str(enum = listOf("KG", "LB")), "종목 id → KG|LB (null 이면 KG 로 되돌림). 병합(merge-patch): 적지 않은 종목은 그대로"),
            "meanings" to S.map(S.str(enum = listOf("PER_HAND", "ASSISTED", "NORMAL")), "종목 id → 무게 의미(PER_HAND|ASSISTED|NORMAL, null 이면 종목 기본값). 병합(merge-patch)"),
        ),
        output = S.obj(
            "exerciseUnits" to S.map(S.str(enum = listOf("KG", "LB")), "변경 뒤 전체 종목별 단위(없는 종목은 KG)"),
            "exerciseWeightMeanings" to S.map(S.str(enum = listOf("PER_HAND", "ASSISTED", "NORMAL")), "변경 뒤 전체 무게 의미 덮어쓰기"),
            "message" to S.str(), required = listOf("exerciseUnits"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val units = a.obj("units") ?: JsonObject(emptyMap())
            val meanings = a.obj("meanings") ?: JsonObject(emptyMap())
            if (units.isEmpty() && meanings.isEmpty()) validation("units or meanings must not be empty", "units")
            if (units.size > 200) validation("units must have at most 200 entries", "units")
            if (meanings.size > 200) validation("meanings must have at most 200 entries", "meanings")
            val meaningPatch = linkedMapOf<UUID, String?>()
            meanings.forEach { (k, v) ->
                val id = Ids.parse(k, "meanings.$k")
                meaningPatch[id] = if (v is kotlinx.serialization.json.JsonNull) null else {
                    val m = (v as? JsonPrimitive)?.takeIf { it.isString }?.content
                    if (m == null || m !in com.fitlog.account.WEIGHT_MEANING_OVERRIDES) validation("meanings value must be PER_HAND, ASSISTED or NORMAL (or null)", "meanings.$k")
                    m
                }
            }
            val patch = linkedMapOf<UUID, String?>()
            units.forEach { (k, v) ->
                val id = Ids.parse(k, "units.$k")
                patch[id] = if (v is kotlinx.serialization.json.JsonNull) null else {
                    val u = (v as? JsonPrimitive)?.takeIf { it.isString }?.content
                    if (u != "KG" && u != "LB") validation("units value must be KG or LB (or null)", "units.$k")
                    u
                }
            }
            val (merged, mergedMeanings, names) = dbQuery {
                lockUser(ctx.userId)
                val rows = Exercises.selectAll().where {
                    (Exercises.id inList (patch.keys + meaningPatch.keys).toList()) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq ctx.userId))
                }.associate { it[Exercises.id] to it[Exercises.nameKo] }
                patch.keys.firstOrNull { it !in rows }?.let { validation("unknown exercise (must be a built-in or your own exercise)", "units.$it") }
                meaningPatch.keys.firstOrNull { it !in rows }?.let { validation("unknown exercise (must be a built-in or your own exercise)", "meanings.$it") }
                val mergedUnits = if (patch.isEmpty()) loadSettings(ctx.userId).exerciseUnits.orEmpty()
                else patchExerciseUnits(ctx.userId, patch.mapKeys { it.key.toString() })
                val mergedMeanings = if (meaningPatch.isEmpty()) loadSettings(ctx.userId).exerciseWeightMeanings.orEmpty()
                else patchExerciseWeightMeanings(ctx.userId, meaningPatch.mapKeys { it.key.toString() })
                Triple(mergedUnits, mergedMeanings, rows)
            }
            val text = (patch.entries.map { (id, u) -> "${names[id] ?: id} → ${(u ?: "KG").lowercase()}" } +
                meaningPatch.entries.map { (id, m) -> "${names[id] ?: id} 무게 의미 → ${m ?: "기본값"}" }).joinToString(", ")
            ToolOutput(
                "종목 단위를 지정했습니다: $text.",
                buildJsonObject {
                    put("exerciseUnits", buildJsonObject { merged.toSortedMap().forEach { (k, v) -> put(k, v) } })
                    put("exerciseWeightMeanings", buildJsonObject { mergedMeanings.toSortedMap().forEach { (k, v) -> put(k, v) } })
                    put("message", "종목 단위를 지정했습니다. 앱은 다시 불러올 때 반영됩니다.")
                },
            )
        },
    ),
    Tool(
        name = "adjust_program_instance", title = "프로그램 무게·상태 조정",
        description = "진행 중인 프로그램의 TM·작업 무게를 조정하거나 일시중지/재개합니다. 한 종목만 바꿔도 됩니다. 첫 운동에서 정하기로 비워 둔 작업 무게(선택 입력)도 여기서 넣을 수 있습니다. 1RM 을 알면 oneRm 으로 넘기세요(서버가 TM·작업 무게로 계산). working 은 첫 본세트에 실제로 드는 무게이지 1RM 이 아닙니다. 응답의 nextSession 으로 세트별 무게를 확인하고 warnings 를 사용자에게 알리세요. basis 에 키별 계산 근거가 나옵니다. 서버는 다음 3회차의 작업 무게가 현재 1RM(실측·환산·기록 추정) 기준 그 횟수로 불가능하거나 oneRm 과 tm/working 이 5% 넘게 다르면 저장하지 않고 오류(violations·suggested)를 돌려줍니다. 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰고, 썼다면 그 사실을 사용자에게 말하세요. 모르는 키는 오류로 쓸 수 있는 키 목록을 돌려줍니다. 종료(FINISHED)와 삭제는 할 수 없습니다. / Adjust TM/working weights (one lift is fine) or pause/resume a program instance; also fills a start weight left blank for the first session. If you know the 1RM pass oneRm (server converts it). working is the weight actually lifted for the first working set, NOT a 1RM. Check nextSession and relay warnings; basis shows the computation. If the next 3 sessions exceed what the user's current 1RM allows (or oneRm and tm/working disagree by >5%), nothing is saved and an error with violations and suggested values is returned. Use override: {reason} only when the user explicitly wants it, and tell the user you did. Unknown keys return an error listing usable keys. Finishing and deleting are not allowed.",
        write = true,
        input = S.obj(
            "instanceId" to idS, "tm" to S.map(S.num(min = 0.0), "리프트 키 → 새 TM(kg). 1RM 이 아님(보통 1RM 의 90%)"),
            "working" to S.map(S.num(min = 0.0), "리프트 키 → 새 작업 무게(kg) = 첫 본세트에 실제로 드는 무게. 1RM 이 아님. 1RM 을 알면 oneRm 으로 / Weight actually lifted, NOT the 1RM"),
            "oneRm" to S.map(S.num(min = 0.0), "리프트 키 → 그 종목의 1RM(kg). 서버가 키에 맞춰 tm/working(RPE 하중은 e1rm)으로 계산. 같은 키를 tm/working 에 직접 주면 그 값이 우선 / 1RM per lift key; converted by the server"),
            "e1rm" to S.map(S.num(min = 0.0), "리프트 키 → 새 기준 1RM(kg, RPE 하중용)"),
            "status" to S.str(enum = listOf("ACTIVE", "PAUSED")),
            "override" to overrideS,
            required = listOf("instanceId"),
        ),
        output = S.obj("instance" to S.anyObj("Instance"), "message" to S.str(), "nextSession" to nextSessionS, "warnings" to warningsS, "basis" to basisS, "overridden" to overriddenS, required = listOf("instance")),
        idempotent = true,
        run = { ctx, a ->
            val id = a.uuid("instanceId")
            val tm = a.numMap("tm")
            val working = a.numMap("working")
            val e1rm = a.numMap("e1rm")
            val oneRm = a.numMap("oneRm")
            val status = a.enum("status", listOf("ACTIVE", "PAUSED"))
            if (tm.isEmpty() && working.isEmpty() && e1rm.isEmpty() && oneRm.isEmpty() && status == null) validation("tm, working, e1rm, oneRm or status is required", "tm")
            val given = GivenWeights(oneRm, tm, working, e1rm)
            val reason = a.overrideReason()
            val (inst, report, basis, codes) = dbQuery {
                val inst = mcpAdjustInstance(ctx.config.engine, ctx.userId, id, status, tm, working, e1rm, oneRm, com.fitlog.program.history.ChangeActor.ai(ctx.principal.clientName, reason))
                // 무게를 바꾼 호출만 검사한다(일시중지·재개만이면 건너뜀). 막으면 같은 트랜잭션이라 되돌려진다
                val codes = if (given.hasWeights()) checkPrescription(ctx.config.engine, ctx.userId, id, "adjust_program_instance", given, reason) else emptyList()
                Quad(inst, programReport(ctx.userId, inst, mapOf("tm" to tm, "working" to working)), basisFor(ctx.userId, id, given), codes)
            }
            ToolOutput(
                "프로그램 '${inst.name}' 조정 완료 (상태 ${inst.status})" + report.text(),
                report.applyTo(buildJsonObject {
                    put("instance", enc(inst))
                    put("message", "조정했습니다. 앱의 프로그램 화면에서 확인할 수 있습니다.")
                    if (basis.isNotEmpty()) put("basis", basis)
                    if (reason != null) put("overridden", overriddenJson(reason, codes))
                }),
            )
        },
    ),
    Tool(
        name = "request_deletion", title = "삭제 요청",
        description = "데이터를 직접 지우지 않고 삭제 요청만 만듭니다. 사용자가 앱에서 승인해야 실행되고 7일 안에 결정이 없으면 만료됩니다. / Only creates a deletion request; the user must approve it in the app (expires in 7 days).",
        write = true,
        input = S.obj(
            "entity" to S.str(enum = DELETE_ENTITIES.keys.toList()), "id" to idS,
            "reason" to S.str("사용자에게 보여줄 삭제 이유(최대 500자)"),
            required = listOf("entity", "id", "reason"),
        ),
        output = S.obj(
            "status" to S.str(enum = listOf("PENDING")), "created" to S.bool("false 면 이미 있던 PENDING 요청"),
            "request" to S.anyObj("id, entity, entityId, label, reason, status, createdAt, expiresAt"),
            "message" to S.str(), required = listOf("status", "request"),
        ),
        run = { ctx, a ->
            val entity = a.enum("entity", DELETE_ENTITIES.keys, required = true)!!
            val id = a.uuid("id")
            val reason = a.str("reason", required = true, max = 500)!!
            val (req, created) = createDeletionRequest(ctx, entity, id, reason)
            val label = (req["label"] as? JsonPrimitive)?.content ?: entity
            ToolOutput(
                (if (created) "삭제 요청을 만들었습니다" else "이미 대기 중인 삭제 요청이 있습니다") + ": $label. 사용자가 앱에서 승인해야 삭제됩니다.",
                buildJsonObject {
                    put("status", "PENDING")
                    put("created", created)
                    put("request", req)
                    put("message", "삭제는 아직 실행되지 않았습니다. 사용자가 앱에서 승인하면 실행됩니다.")
                },
            )
        },
    ),
)
