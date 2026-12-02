package com.fitlog.mcp

import com.fitlog.location.LocationCheck
import com.fitlog.location.locationCheck
import com.fitlog.core.ApiException
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.engine.Needs
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.SkipPolicy
import com.fitlog.engine.programWarnings
import com.fitlog.program.history.ApplyTarget
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.InstanceChangeView
import com.fitlog.program.history.ProgramUpdateResult
import com.fitlog.program.history.getProgramRevision
import com.fitlog.program.history.listInstanceChanges
import com.fitlog.program.history.listProgramRevisions
import com.fitlog.program.history.restoreProgramRevision
import com.fitlog.program.history.revertInstanceChange
import com.fitlog.program.history.summarized
import com.fitlog.program.instance.InstanceClock
import com.fitlog.program.instance.WeekdayException
import com.fitlog.program.instance.annotateMachines
import com.fitlog.program.instance.annotatePlates
import com.fitlog.program.instance.applyWeekdays
import com.fitlog.program.instance.nextOnOrAfter
import com.fitlog.program.instance.requireWeekdays
import com.fitlog.program.instance.weekdayOf
import com.fitlog.location.machineContext
import com.fitlog.program.instance.annotateFeasibility
import com.fitlog.program.instance.convertOneRm
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.program.instance.oneRmsFor
import com.fitlog.program.instance.parseScenario
import com.fitlog.program.instance.planRows
import com.fitlog.program.instance.suggestStartValues
import com.fitlog.program.instance.validateDefinition
import com.fitlog.records.currentOneRm
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID
import java.time.LocalDate
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs

/*
 * contracts/v1.2/program-history.md 4절: get_change_history · restore_change · preview_program.
 * 프로그램 쪽 이력은 program/history/ProgramHistory.kt, 인스턴스 쪽은 InstanceHistory.kt 를 부른다.
 */

private val idS = S.str("UUID", format = "uuid")

private const val CONSENT_KO = "사용자가 되돌리기를 원할 때만 호출하세요. 완료한 운동 기록은 바뀌지 않습니다."
private const val CONSENT_EN = "Call only when the user wants to undo; completed workout records are never changed."

/** 신뢰 1RM 출처(prescription-guard.md 2-2). McpPrescriptionGuard 와 같은 집합 */
private val TRUSTED = setOf("MEASURED", "CALCULATED", "ESTIMATED")

private val changeS = S.obj(
    "id" to idS, "kind" to S.str(enum = listOf("START", "DEFINITION", "SWAP", "ADJUST", "STATUS", "REVERT")),
    "actor" to S.str(enum = listOf("USER", "AI", "TRAINER", "SYSTEM")), "actorLabel" to S.str(), "reason" to S.str(),
    "before" to S.anyObj("바뀌기 전 값(정의 본문은 뺌)"), "after" to S.anyObj("바뀐 뒤 값(정의 본문은 뺌)"),
    "changedPaths" to S.arr(S.str(), "DEFINITION·SWAP 에서 달라진 정의 경로(최대 50)"),
    "revertedBy" to idS, "revertible" to S.bool("되돌릴 수 있으면 true(START·REVERT·이미 되돌린 것은 false)"),
    "createdAt" to S.str(format = "date-time"),
    required = listOf("id", "kind", "actor", "createdAt"),
)

private val revisionS = S.obj(
    "revision" to S.int(), "name" to S.str(), "actor" to S.str(enum = listOf("USER", "AI", "TRAINER", "SYSTEM")),
    "actorLabel" to S.str(), "reason" to S.str(), "restoredFrom" to S.int(), "createdAt" to S.str(format = "date-time"),
    required = listOf("revision", "name", "actor", "createdAt"),
)

private fun InstanceChangeView.revertible() = kind in setOf("DEFINITION", "SWAP", "ADJUST", "STATUS") && revertedBy == null

private fun programResultJson(r: ProgramUpdateResult): JsonObject = buildJsonObject {
    put("program", r.program)
    put("revision", r.revision)
    put("changed", r.changed)
    put("changes", AppJson.encodeToJsonElement(ListSerializer(com.fitlog.program.history.DefinitionChange.serializer()), r.changes))
    if (r.changesTruncated) put("changesTruncated", true)
    put("appliedInstanceIds", buildJsonArray { r.appliedInstanceIds.forEach { add(JsonPrimitive(it.toString())) } })
    put("activeInstanceIds", buildJsonArray { r.activeInstanceIds.forEach { add(JsonPrimitive(it.toString())) } })
}

/** applyToInstances: true | [instanceId…] | 없음·false */
private fun Args.applyTarget(): ApplyTarget? {
    val e = o["applyToInstances"] ?: return null
    return when (e) {
        is JsonNull -> null
        is JsonArray -> ApplyTarget.Ids(e.map { Ids.parse((it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content, "applyToInstances") })
        is JsonPrimitive -> if (!e.isString && e.booleanOrNull == true) ApplyTarget.All
        else if (!e.isString && e.booleanOrNull == false) null
        else validation("applyToInstances must be true or an array of instance ids", "applyToInstances")
        else -> validation("applyToInstances must be true or an array of instance ids", "applyToInstances")
    }
}

internal val HISTORY_READ_TOOLS: List<Tool> = listOf(
    Tool(
        name = "get_change_history", title = "변경 이력 조회",
        description = "프로그램(programId)의 revision 이력 또는 진행 중 인스턴스(instanceId)의 변경 이력(시작·정의 교체·종목 교체·무게 조정·상태 변경·되돌리기)을 최신순으로 조회합니다. 둘 중 하나만 주세요. 되돌릴 변경은 restore_change 로 되돌립니다. / Get the revision history of a program (programId) or the change history of a running program instance (instanceId), newest first. Pass exactly one; undo with restore_change.",
        write = false,
        input = S.obj(
            "programId" to idS, "instanceId" to idS, "limit" to S.int("기본 20, 1~50", 1, 50),
        ),
        output = S.obj(
            "programId" to idS, "instanceId" to idS,
            "revisions" to S.arr(revisionS, "프로그램 revision 목록(programId 로 조회했을 때)"),
            "changes" to S.arr(changeS, "인스턴스 변경 목록(instanceId 로 조회했을 때)"),
        ),
        run = { ctx, a ->
            val programId = if (a.has("programId")) a.uuid("programId") else null
            val instanceId = if (a.has("instanceId")) a.uuid("instanceId") else null
            if ((programId == null) == (instanceId == null)) validation("exactly one of programId or instanceId is required", "programId")
            val limit = a.int("limit", 1, 50, 20)!!
            if (programId != null) {
                val list = dbQuery { listProgramRevisions(ctx.userId, programId, limit) }
                ToolOutput(
                    "프로그램 revision ${list.size}개" + list.take(3).joinToString("") { "\n- r${it.revision} ${it.actor}${it.actorLabel?.let { l -> "($l)" } ?: ""} ${it.createdAt}" },
                    buildJsonObject {
                        put("programId", programId.toString())
                        put("revisions", AppJson.encodeToJsonElement(ListSerializer(com.fitlog.program.history.ProgramRevisionView.serializer()), list))
                    },
                )
            } else {
                val list = dbQuery { listInstanceChanges(ctx.userId, instanceId!!, limit) }
                ToolOutput(
                    "인스턴스 변경 ${list.size}건" + list.take(3).joinToString("") { "\n- ${it.kind} ${it.actor}${it.actorLabel?.let { l -> "($l)" } ?: ""} ${it.createdAt}" },
                    buildJsonObject {
                        put("instanceId", instanceId.toString())
                        put("changes", buildJsonArray {
                            list.forEach { c -> add(JsonObject(c.summarized() + ("revertible" to JsonPrimitive(c.revertible())))) }
                        })
                    },
                )
            }
        },
    ),
    Tool(
        name = "preview_program", title = "프로그램 미리보기",
        description = "프로그램을 저장·시작하지 않고 앞으로 count(1~60, 기본 6)회차의 세트별 처방을 미리 계산합니다. fromSession(1부터, 기본 1, 최대 200)으로 뒤쪽 회차를 이어서 볼 수 있고 page.nextFromSession 이 다음 시작 회차입니다(회차 번호는 항상 절대값). skipPolicy(SHIFT 기본|FIXED_DATE)와 weekdays(날 키→MON..SUN, start_program 과 같음)를 주면 시작했을 때와 같은 날짜로 계산합니다: FIXED_DATE 는 세션마다 scheduledDate, SHIFT 는 estimatedDate(밀림 정책이라 실제 날짜는 운동한 날에 따라 바뀜, 추정)를 돌려주고 schedule 에 첫·마지막 날짜와 요일 배치를 담습니다. 종목의 기구(machine)·rawWeightKg·stepSource·stepLabel 은 locationId(생략=현재 장소) 기준 실제 계획과 같게 보정됩니다. programId(내 프로그램·템플릿), templateKey, definition(저장 전 정의) 중 하나와 oneRm·tm·working(start_program 과 같은 뜻), startDate 를 주세요. 아무것도 저장하지 않습니다. 세트의 tooHeavy 는 현재 1RM 기준 너무 무거움, wouldBlock 은 start_program 등이 저장을 막을 세트입니다(violations 에 요약). missingInputs 는 값이 모자란 키와 제안값입니다. scenario(ALL_SUCCESS·ALL_FAIL·FAIL_EVERY+failEvery 2~6)를 주면 매 회차 결과를 가정해 다음 회차 무게를 계산하고 세션마다 projected·events(INCREASE/HOLD/DELOAD/STAGE_CHANGE)를 돌려줍니다. start_program·update_program 전에 전체 회차를 확인할 때 쓰세요. / Preview the next count (1-60, default 6; fromSession 1-200 pages further, see page.nextFromSession; session numbers are absolute) sessions of a program without saving anything: pass one of programId, templateKey or an unsaved definition, plus oneRm/tm/working like start_program. tooHeavy marks sets too heavy for the current 1RM; wouldBlock marks sets the start/adjust/edit guard would refuse. Optional scenario (ALL_SUCCESS, ALL_FAIL, FAIL_EVERY with failEvery 2-6) assumes each session's outcome and projects later weights; sessions then carry projected and events (INCREASE/HOLD/DELOAD/STAGE_CHANGE). Use before start_program or update_program.",
        write = false,
        input = S.obj(
            "programId" to idS, "templateKey" to S.str("예: stronglifts-5x5"),
            "definition" to S.anyObj("저장 전 program.schema.json 형식 정의(검증만 하고 저장하지 않음)"),
            "oneRm" to S.map(S.num(min = 0.0), "리프트 키 → 1RM(kg). start_program 과 같음"),
            "tm" to S.map(S.num(min = 0.0), "리프트 키 → TM(kg)"),
            "working" to S.map(S.num(min = 0.0), "리프트 키 → 작업 무게(kg)"),
            "e1rm" to S.map(S.num(min = 0.0), "리프트 키 → 기준 1RM(kg, RPE 하중용)"),
            "startDate" to S.str("YYYY-MM-DD. 기본 오늘", format = "date"),
            "count" to S.int("미리 볼 회차 수. 기본 6, 1~60", 1, 60),
            "fromSession" to S.int("이 회차(1부터)부터 count 개를 돌려줌. 기본 1, 최대 200. 시뮬레이션은 항상 1회차부터라 시나리오 상태는 정확함", 1, 200),
            "skipPolicy" to S.str("SHIFT(기본) | FIXED_DATE. FIXED_DATE 는 모든 날에 요일이 있어야 함", enum = listOf("SHIFT", "FIXED_DATE")),
            "weekdays" to S.map(S.str(enum = listOf("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")), "날 키(A·B…) → 요일. start_program 과 같음. 안 준 날은 프로그램 그대로"),
            "scenario" to S.str("HOLD(기본: 결과를 가정하지 않은 계획) | ALL_SUCCESS | ALL_FAIL | FAIL_EVERY", enum = listOf("HOLD", "ALL_SUCCESS", "ALL_FAIL", "FAIL_EVERY")),
            "failEvery" to S.int("scenario FAIL_EVERY 일 때 n 회차마다 실패(2~6)", 2, 6),
            "locationId" to S.str("이 장소 기준으로 못 하는 종목(locationCheck)을 확인. 생략=현재 장소", format = "uuid"),
        ),
        output = S.obj(
            "locationCheck" to locationCheckS,
            "sessions" to S.arr(
                JsonObject(
                    (nextSessionS["properties"] as JsonObject).let { props ->
                        mapOf(
                            "type" to JsonPrimitive("object"),
                            "properties" to JsonObject(props + mapOf(
                                "session" to S.int("회차 번호(1부터, 절대값)"), "scheduledDate" to S.str(format = "date"),
                                "estimatedDate" to S.str("SHIFT 전용 추정 날짜. SHIFT 는 밀림 정책이라 실제 날짜는 운동한 날에 따라 바뀜(모든 날에 요일이 있으면 다음 해당 요일, 없으면 시작일 + 회차 × round(7/주당 일수)일)", format = "date"),
                                "wouldBlock" to S.bool("이 회차에 저장을 막을 세트가 있으면 true"),
                                "projected" to S.bool("시나리오로 가정한 결과에 따라 달라지는 회차(첫 회차 제외)면 true"),
                                "events" to S.arr(S.anyObj("kind(INCREASE|HOLD|DELOAD|STAGE_CHANGE), key, field, before, after"), "그 회차 뒤 엔진이 한 일(시나리오 지정 시)"),
                            )),
                        )
                    },
                ),
                "count 개 회차(nextSession 모양)",
            ),
            "schedule" to S.anyObj("skipPolicy, firstDate, lastDate, weekdays(날 키→요일)"),
            "page" to S.anyObj("fromSession, count, returned, nextFromSession(더 있을 때만)"),
            "violations" to S.arr(S.anyObj("session, exercise, setIndex, weightKg, reps, oneRmKg, oneRmSource, oneRmAgeDays, confidence, maxKgForReps"), "wouldBlock 세트 요약"),
            "warnings" to warningsS, "programWarnings" to S.arr(S.anyObj("path, message")),
            "basis" to basisS,
            "missingInputs" to S.arr(S.anyObj("liftKey, needs, suggestedKg, status(SUGGESTED|MISSING)"), "값이 모자란 키와 제안"),
            "programName" to S.str(), "message" to S.str(),
            required = listOf("sessions"),
        ),
        run = { ctx, a -> previewProgram(ctx, a) },
    ),
)

internal val HISTORY_WRITE_TOOLS: List<Tool> = listOf(
    Tool(
        name = "restore_change", title = "변경 되돌리기",
        description = "프로그램은 {programId, revision}(그 revision 의 정의로 새 revision 을 만듦, applyToInstances·expectedRevision 선택), 진행 중 인스턴스는 {instanceId, changeId}(정의·종목 교체·무게 조정·상태 변경을 이전 값으로)로 되돌립니다. 다음 회차부터 적용되며 그 사이 증량은 되돌리지 않습니다. 인스턴스 쪽은 처방 차단 검사를 거치며 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰세요. $CONSENT_KO / Undo a change: for a program {programId, revision} creates a new revision from that snapshot; for a running instance {instanceId, changeId} restores the previous definition, weights or status from the next session on (progression in between is not undone). Instance restores go through the prescription guard; use override only when the user explicitly wants it. $CONSENT_EN",
        write = true,
        input = S.obj(
            "programId" to idS, "revision" to S.int("되돌릴 프로그램 revision", 1, 1_000_000),
            "instanceId" to idS, "changeId" to idS,
            "applyToInstances" to S.anyObj("프로그램만: true 면 ACTIVE·PAUSED 인스턴스 전부, 인스턴스 id 배열이면 그중 지정한 것에도 적용"),
            "expectedRevision" to S.int("프로그램만: 지금 revision 이 이 값과 다르면 저장하지 않고 REVISION_CONFLICT", 1, 1_000_000),
            "override" to overrideS,
        ),
        output = S.obj(
            "instance" to S.anyObj("Instance(인스턴스 되돌리기)"), "revertChangeId" to idS,
            "program" to S.anyObj("Program(프로그램 되돌리기)"), "revision" to S.int(), "changed" to S.bool(),
            "changes" to S.arr(S.anyObj("path, before, after")), "appliedInstanceIds" to S.arr(idS), "activeInstanceIds" to S.arr(idS),
            "message" to S.str(), "nextSession" to nextSessionS, "warnings" to warningsS, "overridden" to overriddenS,
        ),
        idempotent = false,
        run = { ctx, a ->
            val programId = if (a.has("programId")) a.uuid("programId") else null
            val instanceId = if (a.has("instanceId")) a.uuid("instanceId") else null
            if ((programId == null) == (instanceId == null)) validation("exactly one of programId or instanceId is required", "programId")
            val reason = a.overrideReason()
            val actor = ChangeActor.ai(ctx.principal.clientName, reason)
            if (instanceId != null) {
                val changeId = a.uuid("changeId")
                val (res, inst, report, codes) = dbQuery {
                    val res = revertInstanceChange(ctx.config.engine, ctx.userId, instanceId, changeId, actor)
                    val codes = checkPrescription(ctx.config.engine, ctx.userId, instanceId, "restore_change", GivenWeights(), reason)
                    val inst = mcpInstanceView(ctx.config.engine, loadInstanceRow(ctx.userId, instanceId)!!)
                    Quad(res, inst, programReport(ctx.userId, inst, emptyMap()), codes)
                }
                ToolOutput(
                    "프로그램 '${inst.name}' 의 변경을 되돌렸습니다. ${res.message}" + report.text(),
                    report.applyTo(buildJsonObject {
                        put("instance", AppJson.encodeToJsonElement(inst))
                        put("revertChangeId", res.revertChangeId.toString())
                        put("message", res.message)
                        if (reason != null) put("overridden", overriddenJson(reason, codes))
                    }),
                )
            } else {
                val revision = a.int("revision", 1, 1_000_000, required = true)!!
                val apply = a.applyTarget()
                val expected = a.int("expectedRevision", 1, 1_000_000)
                val result = try {
                    dbQuery {
                        val r = restoreProgramRevision(
                            ctx.config.engine, ctx.userId, programId!!, revision, apply, expected, actor,
                            // 적용한 인스턴스마다 1단계 차단 검사. 막히면 프로그램 되돌리기까지 전부 취소된다
                            onApplied = { instId, _ -> checkPrescription(ctx.config.engine, ctx.userId, instId, "restore_change", GivenWeights(), reason) },
                        )
                        r
                    }
                } catch (e: com.fitlog.program.history.RevisionConflict) {
                    throw revisionConflict(e.currentRevision, e.expectedRevision)
                }
                val report = result.appliedInstanceIds.firstOrNull()?.let { first ->
                    dbQuery {
                        lockUser(ctx.userId)
                        loadInstanceRow(ctx.userId, first)?.let { row ->
                            val inst = mcpInstanceView(ctx.config.engine, row)
                            programReport(ctx.userId, inst, emptyMap())
                        }
                    }
                }
                val msg = "프로그램을 revision $revision 의 정의로 되돌려 새 revision ${result.revision} 을 만들었습니다." +
                    if (result.appliedInstanceIds.isEmpty()) " 진행 중 인스턴스는 그대로입니다." else " 인스턴스 ${result.appliedInstanceIds.size}개에 적용했습니다."
                ToolOutput(
                    msg + (report?.text() ?: ""),
                    (report?.applyTo(programResultJson(result)) ?: programResultJson(result)).let { JsonObject(it + ("message" to JsonPrimitive(msg))) },
                )
            }
        },
    ),
)

private fun revisionConflict(current: Int, expected: Int) = ToolBlocked(
    "프로그램 revision 이 $expected 이(가) 아니라 $current 입니다. 저장하지 않았습니다. 다시 조회한 뒤 시도하세요. / The program is at revision $current, not $expected; nothing was saved.",
    buildJsonObject {
        put("error", "REVISION_CONFLICT")
        put("currentRevision", current)
        put("expectedRevision", expected)
    },
    "REVISION_CONFLICT",
)

// ---------------------------------------------------------------- preview_program

private const val PREVIEW_MAX_VIOLATIONS = 30
private const val PREVIEW_MAX_COUNT = 60
private const val PREVIEW_MAX_FROM = 200

private suspend fun previewProgram(ctx: ToolCtx, a: Args): ToolOutput {
    val programId = if (a.has("programId")) a.uuid("programId") else null
    val templateKey = a.str("templateKey", max = 100)
    val defEl = a.obj("definition")
    if (listOfNotNull(programId, templateKey, defEl).size != 1) validation("exactly one of programId, templateKey or definition is required", "programId")
    val count = a.int("count", 1, PREVIEW_MAX_COUNT, 6)!!
    val fromSession = a.int("fromSession", 1, PREVIEW_MAX_FROM, 1)!!
    val skipPolicy = when (val sp = a.str("skipPolicy")) {
        null -> SkipPolicy.SHIFT
        else -> SkipPolicy.entries.firstOrNull { it.name == sp.uppercase() } ?: validation("skipPolicy must be SHIFT or FIXED_DATE", "skipPolicy")
    }
    val weekdays: Map<String, String> = a.obj("weekdays")?.mapValues { (k, v) ->
        (v as? JsonPrimitive)?.takeIf { it.isString }?.content ?: validation("weekday must be a string", "weekdays.$k")
    } ?: emptyMap()
    val startDate = a.str("startDate")?.let { parseDate(it, "startDate") }
    val oneRm = a.numMap("oneRm")
    val tm = a.numMap("tm")
    val working = a.numMap("working")
    val e1rm = a.numMap("e1rm")
    val scenario = parseScenario(a.str("scenario"), a.int("failEvery", 2, 6))
    val failEvery = a.int("failEvery", 2, 6)
    val locationId = if (a.has("locationId")) a.uuid("locationId") else null
    // 저장 전 정의는 저장 경로와 같은 검증기로 확인한다(DB 읽기만)
    val inline: ProgramDefinition? = defEl?.let { validateDefinition(ctx.userId, it) }
    return dbQuery {
        // 쓰기 없음: lockUser 도 하지 않는다
        val uid = ctx.userId
        val baseDef: ProgramDefinition = inline ?: run {
            val row = Programs.selectAll().where {
                (if (programId != null) Programs.id eq programId else Programs.templateKey eq templateKey!!) and
                    Programs.deletedAt.isNull() and (Programs.ownerId.isNull() or (Programs.ownerId eq uid))
            }.firstOrNull() ?: notFound("program not found")
            AppJson.decodeFromString(row[Programs.definition])
        }
        val def: ProgramDefinition = try {
            applyWeekdays(baseDef, weekdays)
        } catch (e: WeekdayException) {
            validation(e.message ?: "invalid weekdays", e.field)
        }
        if (skipPolicy == SkipPolicy.FIXED_DATE) requireWeekdays(def)
        val settings = engineSettings(uid, def, locationId)
        val machines = machineContext(uid, locationId)
        val needs = ProgramEngine.requiredInputs(def)
        val e1rmKeys = ProgramEngine.requiredE1rm(def)
        val conv = convertOneRm(def, settings, oneRm, tm, working, e1rm)
        conv.errors.entries.firstOrNull()?.let { (k, m) -> validation(m, "oneRm.$k") }
        val tmV = conv.tm.toMutableMap()
        val workingV = conv.working.toMutableMap()
        val e1rmV = conv.e1rm.toMutableMap()
        val optional = ProgramEngine.optionalInputs(def)
        fun missingTw() = needs.filter { (k, n) -> k !in optional && ((n == Needs.TM && k !in tmV) || (n == Needs.WORKING && k !in workingV)) }
        fun missingE() = e1rmKeys.filter { it !in e1rmV }
        val missingInputs = ArrayList<JsonObject>()
        if (missingTw().isNotEmpty() || missingE().isNotEmpty()) {
            val sugg = suggestStartValues(uid, def, missingTw().map { it.key to it.value } + missingE().map { it to Needs.E1RM })
            for ((k, n) in missingTw()) {
                val v = sugg[k to n]
                missingInputs += buildJsonObject {
                    put("liftKey", k); put("needs", n.name)
                    v?.let { put("suggestedKg", it) }
                    put("status", if (v != null) "SUGGESTED" else "MISSING")
                }
                if (v != null) (if (n == Needs.TM) tmV else workingV).putIfAbsent(k, v)
            }
            for (k in missingE()) {
                val v = sugg[k to Needs.E1RM]
                missingInputs += buildJsonObject {
                    put("liftKey", k); put("needs", "E1RM")
                    v?.let { put("suggestedKg", it) }
                    put("status", if (v != null) "SUGGESTED" else "MISSING")
                }
                if (v != null) e1rmV.putIfAbsent(k, v)
            }
        }
        val check = locationCheck(uid, def, locationId)
        val programWarn = programWarnings(def, settings.e1rmFormula)
        val warnJson = buildJsonArray { programWarn.forEach { add(buildJsonObject { put("path", it.path); put("message", it.message) }) } }
        if (missingTw().isNotEmpty() || missingE().isNotEmpty()) {
            val still = (missingTw().keys + missingE()).joinToString(", ")
            return@dbQuery ToolOutput(
                "시작 값이 모자라 회차를 계산하지 못했습니다: $still. tm·working·oneRm 으로 값을 주세요.",
                buildJsonObject {
                    put("programName", def.name)
                    put("sessions", JsonArray(emptyList()))
                    put("missingInputs", JsonArray(missingInputs))
                    put("programWarnings", warnJson)
                    check?.let { put("locationCheck", AppJson.encodeToJsonElement(LocationCheck.serializer(), it)) }
                    put("message", "값이 모자라 계산하지 못했습니다. / Missing start values; nothing computed.")
                },
            )
        }
        val initial = try {
            ProgramEngine.initialState(def, tmV, workingV, e1rmV, settings)
        } catch (e: IllegalArgumentException) {
            validation(e.message ?: "invalid initial values", "tm")
        }
        val tz = userTz(uid)
        val today = InstanceClock.today(tz)
        val start = startDate ?: today
        // 시뮬레이션은 항상 1회차부터(시나리오 상태가 이어져야 하므로). fromSession 앞은 버린다
        val allRows = planRows(ctx.config.engine, def, skipPolicy, start, initial, fromSession + count - 1, null, settings, today = today, scenario = scenario, failEvery = failEvery)
        // SHIFT 의 추정 날짜: 모든 날에 요일이 있으면 다음 해당 요일, 아니면 start + i * round(7 / 주당 일수)
        val dayWd = def.days.map { weekdayOf(it.weekday) }
        val allWd = dayWd.isNotEmpty() && dayWd.all { it != null }
        val daysPerWeek = def.days.size.coerceIn(1, 7)
        val gap = Math.round(7.0 / daysPerWeek).toLong().coerceAtLeast(1)
        var prevEst: LocalDate? = null
        val estimates: List<LocalDate> = allRows.mapIndexed { i, r ->
            if (allWd) {
                nextOnOrAfter(prevEst?.plusDays(1) ?: start, dayWd[r.day.dayIndex]!!).also { prevEst = it }
            } else start.plusDays(i * gap)
        }
        val rows = allRows.drop(fromSession - 1)
        val oneRms = oneRmsFor(uid, settings, rows.flatMap { it.day.exercises })
        // 불가능 처방 검사는 기준 기구 무게로 먼저, 그 뒤에 기구 비율(실제 계획 plannedWorkouts 와 같은 순서)
        val annotated = rows.map {
            val checked = annotateFeasibility(it.day.exercises, oneRms, settings)
            it.copy(day = it.day.copy(exercises = annotatePlates(annotateMachines(checked, machines, settings), settings)))
        }
        val names = exerciseNames(annotated.flatMap { it.day.exercises })
        val lbIds = settings.lbExerciseIds
        // 1단계 차단 대상: tooHeavy 이면서 그 종목 1RM 출처가 신뢰할 수 있는 것
        val sources = HashMap<String, com.fitlog.records.CurrentOneRm?>()
        fun trusted(exId: String): com.fitlog.records.CurrentOneRm? = sources.getOrPut(exId) {
            runCatching { UUID.fromString(exId) }.getOrNull()?.let { currentOneRm(uid, it, settings.e1rmFormula) }
        }?.takeIf { it.source in TRUSTED && it.confidence != "LOW" }
        val violations = ArrayList<JsonObject>()
        val warnings = ArrayList<JsonObject>()
        val warnedExercises = HashSet<String>()
        val sessions = annotated.mapIndexed { si, row ->
            val blocked = HashSet<Pair<Int, Int>>()
            row.day.exercises.forEachIndexed { ei, e ->
                if (e.key.startsWith("acc:")) return@forEachIndexed
                val heavyIdx = e.sets.indexOfFirst { it.tooHeavy == true }
                if (heavyIdx >= 0 && warnedExercises.add(e.key)) {
                    val s = e.sets[heavyIdx]
                    val nm = e.exerciseId?.let { names[it] } ?: e.key
                    warnings += buildJsonObject {
                        put("code", "TOO_HEAVY"); put("liftKey", e.key); put("exercise", nm)
                        put("message", "$nm ${setToken(s)} 는 현재 1RM 기준 너무 무겁습니다(회차 ${fromSession + si}).")
                    }
                }
                val cur = e.exerciseId?.let { trusted(it) } ?: return@forEachIndexed
                e.sets.forEachIndexed { setIdx, s ->
                    if (s.tooHeavy != true) return@forEachIndexed
                    blocked += ei to setIdx
                    if (violations.size < PREVIEW_MAX_VIOLATIONS) violations += buildJsonObject {
                        put("session", fromSession + si)
                        put("exercise", e.exerciseId?.let { names[it] } ?: e.key)
                        put("setIndex", setIdx)
                        s.targetWeightKg?.let { put("weightKg", it) }
                        put("reps", s.targetRepsMax ?: s.targetReps)
                        put("oneRmKg", cur.oneRmKg); put("oneRmSource", cur.source)
                        cur.ageDays?.let { put("oneRmAgeDays", it) }
                        cur.confidence?.let { put("confidence", it) }
                        s.maxKgForReps?.let { put("maxKgForReps", it) }
                    }
                }
            }
            val base = sessionJson(row.day.dayName, row.day.exercises, names, lbIds) { ei, si2 -> (ei to si2) in blocked }
            JsonObject(base + buildMap<String, JsonElement> {
                put("session", JsonPrimitive(fromSession + si))
                row.scheduled?.let { put("scheduledDate", JsonPrimitive(it.toString())) }
                if (skipPolicy == SkipPolicy.SHIFT) put("estimatedDate", JsonPrimitive(estimates[fromSession - 1 + si].toString()))
                if (blocked.isNotEmpty()) put("wouldBlock", JsonPrimitive(true))
                if (row.projected) put("projected", JsonPrimitive(true))
                if (row.events.isNotEmpty()) put("events", AppJson.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(com.fitlog.engine.SimEvent.serializer()), row.events))
            })
        }
        // oneRm 과 tm/working 이 같은 키에서 5% 넘게 다르면 start_program 이 막는다(CONFLICTING_WEIGHT_INPUT)
        if (oneRm.isNotEmpty()) {
            val derived = convertOneRm(def, settings, oneRm, emptyMap(), emptyMap(), emptyMap())
            fun cmp(path: String, explicit: Map<String, Double>, from: Map<String, Double>) {
                for ((k, v) in explicit) {
                    val f = from[k] ?: continue
                    if (k in oneRm && f > 0 && abs(v - f) / f > 0.05) warnings += buildJsonObject {
                        put("code", "CONFLICTING_WEIGHT_INPUT"); put("liftKey", k); put("exercise", k)
                        put("message", "$path/$k 값 $v 이(가) oneRm 으로 계산한 $f 와 5% 넘게 다릅니다. start_program 이 저장을 막습니다.")
                    }
                }
            }
            cmp("/tm", tm, derived.tm)
            cmp("/working", working, derived.working)
        }
        val basis = basisFor(def, settings, GivenWeights(oneRm, tm, working, e1rm))
        val heavySets = sessions.count { it["wouldBlock"] != null }
        ToolOutput(
            "'${def.name}' 미리보기 ${sessions.size}회차" + (if (heavySets > 0) " — 저장을 막을 회차 ${heavySets}개(wouldBlock)" else "") + locationCheckText(check),
            buildJsonObject {
                put("programName", def.name)
                put("sessions", JsonArray(sessions))
                put("schedule", buildJsonObject {
                    put("skipPolicy", skipPolicy.name)
                    val dates = sessions.mapNotNull { (it["scheduledDate"] ?: it["estimatedDate"])?.jsonPrimitive?.content }
                    dates.firstOrNull()?.let { put("firstDate", it) }
                    dates.lastOrNull()?.let { put("lastDate", it) }
                    put("weekdays", buildJsonObject { def.days.forEach { d -> d.weekday?.let { put(d.key, it) } } })
                })
                put("page", buildJsonObject {
                    put("fromSession", fromSession); put("count", count); put("returned", sessions.size)
                    if (allRows.size == fromSession + count - 1 && sessions.size == count) put("nextFromSession", fromSession + count)
                })
                if (violations.isNotEmpty()) put("violations", JsonArray(violations))
                if (warnings.isNotEmpty()) put("warnings", JsonArray(warnings))
                if (programWarn.isNotEmpty()) put("programWarnings", warnJson)
                if (basis.isNotEmpty()) put("basis", basis)
                if (missingInputs.isNotEmpty()) put("missingInputs", JsonArray(missingInputs))
                check?.let { put("locationCheck", AppJson.encodeToJsonElement(LocationCheck.serializer(), it)) }
                put("message", "미리보기입니다. 아무것도 저장하지 않았습니다. / Preview only; nothing was saved.")
            },
        )
    }
}
