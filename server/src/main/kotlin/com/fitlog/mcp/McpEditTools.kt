package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.core.dbQuery
import com.fitlog.core.validation
import com.fitlog.program.catalog.updateProgram
import com.fitlog.program.instance.Instance
import com.fitlog.program.instance.PatchInstance
import com.fitlog.program.instance.clearUpcomingPlanDates
import com.fitlog.program.instance.patchInstance
import com.fitlog.program.instance.SwapLift
import com.fitlog.program.instance.programAnalysis
import com.fitlog.program.instance.replaceInstanceDefinition
import com.fitlog.program.instance.swapInstanceLift
import com.fitlog.program.instance.validateDefinition
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.DefinitionChange
import com.fitlog.program.history.RevisionConflict
import com.fitlog.program.history.parseApplyTarget
import kotlinx.serialization.json.JsonArray
import org.jetbrains.exposed.sql.Transaction
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put

/*
 * v1.2 AI-4 도구(edit.md 7절). 분석·제안은 AI 가 대화에서 하고, 서버는 데이터와 바꾸는 도구만 준다.
 * 바꾸는 도구의 설명에는 "사용자에게 먼저 보여 주고 동의를 받은 뒤 호출" 을 적는다.
 */

private val idS = S.str("UUID", format = "uuid")

private val WEEKDAY_KO = mapOf("MON" to "월", "TUE" to "화", "WED" to "수", "THU" to "목", "FRI" to "금", "SAT" to "토", "SUN" to "일")

/** 일정 응답(contracts/v1.2/instance-weekdays.md 2절): 정책·날별 요일·다음 4회차(SHIFT 는 date 없음) */
private fun Transaction.scheduleOf(ctx: ToolCtx, inst: Instance): Pair<JsonObject, String> {
    val upcoming = mcpPlan(ctx.config.engine, ctx.userId, inst.id, 4)
    val fixed = inst.skipPolicy == "FIXED_DATE"
    val json = buildJsonObject {
        put("skipPolicy", inst.skipPolicy)
        put("weekdays", JsonObject(inst.weekdays.mapValues { JsonPrimitive(it.value) }))
        put("upcoming", JsonArray(upcoming.map { w ->
            buildJsonObject {
                if (fixed) w.scheduledDate?.let { put("date", it) }
                else w.expectedDate?.let { put("expectedDate", it) }
                put("dayKey", w.dayKey)
                put("dayName", w.dayName)
            }
        }))
    }
    fun md(date: String): String {
        val d = java.time.LocalDate.parse(date)
        return "${d.monthValue}/${d.dayOfMonth}(${WEEKDAY_KO[d.dayOfWeek.name.take(3)] ?: ""})"
    }
    val days = if (inst.weekdays.isEmpty()) "정해지지 않음" else inst.weekdays.entries.joinToString(" · ") { "${it.key} ${WEEKDAY_KO[it.value] ?: it.value}" }
    val text = "요일: $days / " + (if (fixed) "요일 고정" else "밀기(SHIFT)") + " / 다음 예정: " +
        upcoming.joinToString(", ") { w -> (if (fixed) w.scheduledDate?.let { md(it) + " " } else w.expectedDate?.let { md(it) + "(예상) " }).orEmpty() + w.dayKey }.ifEmpty { "없음" } +
        " / 요일은 이 진행에만 저장됩니다(원본 프로그램 정의는 그대로). 앞으로도 같은 요일이면 saveToProgram: true 로 원본에도 저장하세요."
    return json to text
}

private const val CONSENT_KO = "바꿀 내용을 사용자에게 먼저 보여 주고 동의를 받은 뒤 호출하세요."
private const val CONSENT_EN = "Show the user what will change and get their consent before calling."

internal val EDIT_READ_TOOLS: List<Tool> = listOf(
    Tool(
        name = "get_program_analysis", title = "프로그램 진행 분석",
        description = "진행 중인 프로그램의 종목 키별 상태(TM·작업 무게·실패 연속·정체 여부·회차별 값 이력)와 최근 회차의 계획 대비 실제 기록, 수행률을 조회합니다. 분석과 조정 제안에 쓰세요. / Get per-lift progression state, stall flags, recent plan-vs-actual sessions and adherence for a program instance.",
        write = false,
        input = S.obj(
            "instanceId" to idS, "sessions" to S.int("최근 회차 수. 기본 8, 1~20", 1, 20),
            required = listOf("instanceId"),
        ),
        output = S.obj(
            "analysis" to S.anyObj(
                "lifts[{key, exerciseId, exerciseName, ruleType, tm, working, failStreak, stalled, history[{planSeq,date,value,result}]}], " +
                    "recentSessions[{planSeq,date,dayName,exercises[{liftKey,planned[],actual[],hit}]}], adherence{completed,skipped,last28Days}",
            ),
            required = listOf("analysis"),
        ),
        run = { ctx, a ->
            val id = a.uuid("instanceId")
            val n = a.int("sessions", 1, 20, 8)!!
            val analysis = dbQuery { programAnalysis(ctx.config.engine, ctx.userId, id, n) }
            val lifts = analysis["lifts"]?.let { (it as kotlinx.serialization.json.JsonArray).size } ?: 0
            ToolOutput("프로그램 분석: 종목 키 ${lifts}개, 최근 ${n}회차 기준", buildJsonObject { put("analysis", analysis) })
        },
    ),
)

internal val EDIT_WRITE_TOOLS: List<Tool> = listOf(
    Tool(
        name = "update_program", title = "프로그램 정의 고치기",
        description = "내 프로그램의 정의를 검증해 고칩니다(기본 템플릿은 불가). 증량 조건: CUSTOM success.requireRir=true 면 RIR 을 기록한 세트는 RIR >= 목표 rir 이어야 성공(안 적은 세트는 횟수로만 판정), LINEAR·DOUBLE·CUSTOM(ADD_KG success)의 stepUp(1~3)은 종목에 중량 단계 프로필이 있으면 증량을 incrementKg 대신 유효 무게 stepUp칸 위(보조 종목은 아래)로 합니다. Progression: CUSTOM success.requireRir=true requires logged RIR >= target rir for success (sets without logged RIR are judged by reps); stepUp (1-3) on LINEAR/DOUBLE/CUSTOM ADD_KG moves up that many valid weight-step values instead of incrementKg when the exercise has a weight-step profile (down for assisted). 저장할 때마다 revision 이 오르고 변경 전후(changes: 바뀐 경로·이전값·새값)가 응답에 나옵니다. 같은 내용이면 revision 이 그대로(changed:false). 동시 수정을 막으려면 직전에 읽은 revision 을 expectedRevision 으로 보내세요(다르면 REVISION_CONFLICT 오류, 저장 안 함). 기본은 진행 중인 인스턴스가 바뀌지 않으며 응답의 activeInstanceIds 를 edit_program_instance 로 따로 적용하거나, applyToInstances(true=ACTIVE·PAUSED 전부, 또는 인스턴스 id 배열)를 주면 같은 호출에서 다음 회차부터 적용합니다(appliedInstanceIds, nextSession, warnings). 적용할 때 서버는 다음 3회차의 작업 무게가 현재 1RM 기준 불가능하면 프로그램 수정까지 전부 저장하지 않고 오류(violations)를 돌려줍니다. 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰고 그 사실을 사용자에게 말하세요. workingPercent·lifts.<key>.startPercent·세트 rir·증량 규칙(progression)도 이 도구로 고칩니다. $CONSENT_KO / Edit my program definition (built-in templates are read-only). Every save bumps revision and the response lists changes (path, before, after); identical content leaves revision unchanged (changed:false). Pass expectedRevision (the revision you last read) to avoid overwriting concurrent edits (REVISION_CONFLICT, nothing saved). Running instances are unchanged by default (activeInstanceIds); pass applyToInstances (true = all ACTIVE/PAUSED, or an array of instance ids) to apply from the next session in the same call (appliedInstanceIds, nextSession, warnings). When applying, if the next 3 sessions exceed what the user's current 1RM allows, nothing is saved (program included) and an error with violations is returned; use override: {reason} only when the user explicitly wants it and tell them. $CONSENT_EN",
        write = true,
        input = S.obj(
            "programId" to idS,
            "definition" to S.anyObj("program.schema.json 형식 전체. 스키마: /v1/public/schema/program.json"),
            "name" to S.str("바꿀 이름(선택). 없으면 definition.name"),
            "expectedRevision" to S.int("직전에 읽은 프로그램 revision. 현재와 다르면 REVISION_CONFLICT 로 저장하지 않음 / Revision you last read; mismatch returns REVISION_CONFLICT", 1, Int.MAX_VALUE),
            "applyToInstances" to S.anyObj("true = 이 프로그램의 ACTIVE·PAUSED 인스턴스 전부, 또는 인스턴스 id 배열(이 프로그램의 것만) / true or an array of instance ids"),
            "override" to overrideS,
            required = listOf("programId", "definition"),
        ),
        output = S.obj(
            "program" to S.anyObj("Program(revision 포함) + activeInstanceIds"), "message" to S.str(),
            "revision" to S.int("저장 뒤 프로그램 revision"), "changed" to S.bool("revision 이 올랐으면 true(같은 내용이면 false)"),
            "changes" to S.arr(
                S.obj("path" to S.str("JSON Pointer"), "before" to S.anyObj("이전 값(없던 경로면 생략)"), "after" to S.anyObj("새 값(사라진 경로면 생략)"), required = listOf("path")),
                "정의에서 달라진 잎 경로(최대 50개)",
            ),
            "changesTruncated" to S.bool("changes 가 50개를 넘어 잘렸으면 true"),
            "appliedInstanceIds" to S.arr(S.str(format = "uuid"), "applyToInstances 로 적용한 인스턴스"),
            "nextSession" to nextSessionS, "warnings" to warningsS, "overridden" to overriddenS,
            "programWarnings" to S.arr(S.obj("path" to S.str(), "message" to S.str(), required = listOf("path", "message"))),
            required = listOf("program", "revision", "changed"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val id = a.uuid("programId")
            val def = a.obj("definition", required = true)!!
            val name = a.str("name", max = 200)
            val expected = a.int("expectedRevision", 1, Int.MAX_VALUE)
            val apply = parseApplyTarget(a.o["applyToInstances"])
            val reason = a.overrideReason()
            var firstReport: ProgramReport? = null
            val codes = LinkedHashSet<String>()
            val result = try {
                updateProgram(
                    ctx.config.engine, ctx.userId, id, name, def, ChangeActor.ai(ctx.principal.clientName, reason), expected, apply,
                    onApplied = { instId, inst ->
                        // 인스턴스마다 다음 3회차 검사(막으면 던져서 프로그램 수정까지 전부 되돌린다)
                        codes += checkPrescription(ctx.config.engine, ctx.userId, instId, "update_program", GivenWeights(), reason)
                        if (firstReport == null) firstReport = programReport(ctx.userId, inst, emptyMap())
                    },
                )
            } catch (e: RevisionConflict) {
                val msg = "프로그램 revision 이 달라 저장하지 않았습니다(현재 ${e.currentRevision}, 요청 ${e.expectedRevision}). get_program 으로 다시 읽고 합치세요. " +
                    "/ Program revision mismatch (current ${e.currentRevision}, expected ${e.expectedRevision}); nothing was saved. Re-read with get_program and merge."
                throw ToolBlocked(
                    msg,
                    buildJsonObject {
                        put("error", "REVISION_CONFLICT")
                        put("currentRevision", e.currentRevision)
                        put("expectedRevision", e.expectedRevision)
                        put("message", msg)
                    },
                    "REVISION_CONFLICT",
                )
            }
            val programName = (result.program["name"] as? JsonPrimitive)?.content
            val warnings = runCatching { com.fitlog.engine.programWarnings(validateDefinition(ctx.userId, def), userFormulaOf(ctx.userId)) }.getOrDefault(emptyList())
            val applied = result.appliedInstanceIds
            val text = when {
                !result.changed -> "프로그램 '$programName' 은(는) 바뀐 내용이 없어 revision ${result.revision} 그대로입니다."
                else -> "프로그램 '$programName' 을(를) 고쳤습니다(revision ${result.revision}, 변경 ${result.changes.size}${if (result.changesTruncated) "+" else ""}곳)."
            } + (if (apply != null) " 진행 중 인스턴스 ${applied.size}개에 적용했습니다." else " 진행 중 인스턴스 ${result.activeInstanceIds.size}개는 그대로입니다.") +
                programWarningText(warnings) + (firstReport?.text() ?: "")
            val data = buildJsonObject {
                put("program", JsonObject(result.program + ("activeInstanceIds" to JsonArray(result.activeInstanceIds.map { JsonPrimitive(it.toString()) }))))
                put("revision", result.revision)
                put("changed", result.changed)
                put("changes", AppJson.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(DefinitionChange.serializer()), result.changes))
                if (result.changesTruncated) put("changesTruncated", true)
                if (apply != null) put("appliedInstanceIds", JsonArray(applied.map { JsonPrimitive(it.toString()) }))
                if (warnings.isNotEmpty()) put("programWarnings", programWarningJson(warnings))
                put(
                    "message",
                    if (apply != null) "정의를 고치고 진행 중인 인스턴스 ${applied.size}개에 다음 회차부터 적용했습니다."
                    else "정의를 고쳤습니다. 진행 중인 인스턴스에 적용하려면 applyToInstances 를 쓰거나 edit_program_instance 를 호출하세요.",
                )
                if (reason != null && applied.isNotEmpty()) put("overridden", overriddenJson(reason, codes.toList()))
            }
            ToolOutput(text, firstReport?.applyTo(data) ?: data)
        },
    ),
    Tool(
        name = "edit_program_instance", title = "진행 중 프로그램 고치기",
        description = "진행 중인 프로그램 인스턴스에 새 정의(definition)를 적용하거나 종목 하나를 바꿉니다(swap). 다음 회차부터 적용되고 지난 기록은 다시 판정되지 않습니다. definition·swap·일정만(weekdays·skipPolicy) 중 하나의 모양으로 주세요(definition 은 weekdays·skipPolicy 와 함께 가능, swap 은 불가). 요일만 바꾸려면 weekdays, 정해진 요일에 고정하려면 skipPolicy FIXED_DATE. SHIFT(기본)는 날짜를 고정하지 않고 운동한 순서대로 다음 회차가 나옵니다(요일은 표시일 뿐). 사용자가 '월·화·목·금에 한다'처럼 요일을 정했으면 weekdays + FIXED_DATE 입니다. 일정만 바꾸면 무게는 그대로라 처방 검사를 하지 않고 응답에 schedule(skipPolicy·요일·다음 4회차)이 나옵니다. 새로 필요한 TM·작업 무게는 tm·working 으로 주세요. 서버는 다음 3회차의 작업 무게가 현재 1RM(실측·환산·기록 추정) 기준 그 횟수로 불가능하거나 oneRm 과 tm/working 이 5% 넘게 다르면 저장하지 않고 오류(violations·suggested)를 돌려줍니다. 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰고, 썼다면 그 사실을 사용자에게 말하세요. $CONSENT_KO / Apply a new definition or swap one lift on a running program instance, effective from the next session. Call shape: definition, swap, or schedule-only (weekdays and/or skipPolicy); definition may be combined with weekdays/skipPolicy, swap may not. To change only weekdays pass weekdays; to pin to those weekdays use skipPolicy FIXED_DATE. SHIFT (default) does not pin dates: the next session follows the order the user trained (weekdays are only labels). If the user named weekdays ('Mon/Tue/Thu/Fri'), use weekdays + FIXED_DATE. Schedule-only edits do not change weights, so no prescription check runs; the response carries schedule (skipPolicy, weekdays, next 4 sessions). If the next 3 sessions exceed what the user's current 1RM allows (or oneRm and tm/working disagree by >5%), nothing is saved and an error with violations and suggested values is returned. Use override: {reason} only when the user explicitly wants it, and tell the user you did. $CONSENT_EN",
        write = true,
        input = S.obj(
            "instanceId" to idS,
            "definition" to S.anyObj("program.schema.json 형식 전체(swap 과 함께 쓸 수 없음)"),
            "swap" to S.obj(
                "liftKey" to S.str("바꿀 종목 키"), "exerciseId" to idS,
                required = listOf("liftKey", "exerciseId"), desc = "종목 하나 교체(definition 과 함께 쓸 수 없음)",
            ),
            "tm" to S.map(S.num(min = 0.0), "종목 키 → TM(kg)"),
            "working" to S.map(S.num(min = 0.0), "종목 키 → 작업 무게(kg)"),
            "e1rm" to S.map(S.num(min = 0.0), "종목 키 → RPE 하중의 기준 1RM(kg)"),
            "weekdays" to S.map(S.str(enum = listOf("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")), "날 키(A·B…) → 요일. 안 준 날은 그대로. 같은 요일을 두 날이 쓸 수 없음 / day key to weekday; omitted days unchanged"),
            "skipPolicy" to S.str("SHIFT(밀기, 기본) | FIXED_DATE(요일 고정, 모든 날에 요일 필요)", enum = listOf("SHIFT", "FIXED_DATE")),
            "saveToProgram" to S.bool("true 면 이 진행의 요일(바꾼 뒤)을 원본 프로그램의 기본 요일로도 저장합니다(내 프로그램일 때만). 사용자가 '앞으로도 이 요일'이라고 했으면 true. 다음에 이 프로그램을 다시 시작해도 요일이 따라옵니다"),
            "override" to overrideS,
            required = listOf("instanceId"),
        ),
        output = S.obj(
            "instance" to S.anyObj("Instance"), "message" to S.str(), "nextSession" to nextSessionS, "warnings" to warningsS, "overridden" to overriddenS,
            "schedule" to S.obj(
                "skipPolicy" to S.str(), "weekdays" to S.map(S.str()),
                "upcoming" to S.arr(S.obj("date" to S.str(format = "date"), "dayKey" to S.str(), "dayName" to S.str(), required = listOf("dayKey", "dayName"))),
                desc = "요일·정책을 바꾼 호출에만: 다음 4회차(SHIFT 는 date 없음)",
            ),
            required = listOf("instance"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val id = a.uuid("instanceId")
            val defEl = a.obj("definition")
            val swapEl = a.obj("swap")
            val weekdays = a.obj("weekdays")?.mapValues { (k, v) ->
                (v as? JsonPrimitive)?.takeIf { it.isString }?.content ?: validation("weekdays.$k must be a string", "weekdays.$k")
            }.orEmpty()
            val policy = a.enum("skipPolicy", listOf("SHIFT", "FIXED_DATE"))
            val saveToProgram = a.bool("saveToProgram") == true
            val scheduleGiven = weekdays.isNotEmpty() || policy != null || saveToProgram
            if (defEl != null && swapEl != null) validation("exactly one of definition, swap or weekdays/skipPolicy is required", "definition")
            if (swapEl != null && scheduleGiven) validation("swap cannot be combined with weekdays or skipPolicy", "swap")
            if (defEl == null && swapEl == null && !scheduleGiven) validation("one of definition, swap, weekdays or skipPolicy is required", "definition")
            val tm = a.numMap("tm")
            val working = a.numMap("working")
            val e1rm = a.numMap("e1rm")
            val given = GivenWeights(emptyMap(), tm, working, e1rm)
            val reason = a.overrideReason()
            val actor = com.fitlog.program.history.ChangeActor.ai(ctx.principal.clientName, reason)
            if (defEl == null && swapEl == null) {
                // 일정만: 무게가 안 바뀌므로 처방 검사 없음
                val (inst, sched) = dbQuery {
                    val inst = patchInstance(ctx.config.engine, ctx.userId, id, PatchInstance(skipPolicy = policy, weekdays = weekdays, saveWeekdaysToProgram = saveToProgram), actor)
                    inst to scheduleOf(ctx, inst)
                }
                return@Tool ToolOutput(
                    "프로그램 '${inst.name}' 의 일정을 바꿨습니다. ${sched.second}" +
                        if (saveToProgram) " (saveToProgram: 내 프로그램이면 원본의 기본 요일로도 저장했습니다)" else "",
                    buildJsonObject {
                        put("instance", AppJson.encodeToJsonElement(inst) as JsonObject)
                        put("message", "일정만 바꿨습니다. 세트·무게는 그대로이고 예정일만 달라집니다. 지난 기록은 다시 판정되지 않습니다.")
                        put("schedule", sched.first)
                    },
                )
            }
            // 바꾼 뒤 다음 3회차를 같은 트랜잭션에서 검사한다(막으면 되돌려 아무것도 저장하지 않는다)
            suspend fun applied(change: Transaction.() -> Instance): Triple<Instance, ProgramReport, List<String>> = dbQuery {
                val inst = change()
                val codes = checkPrescription(ctx.config.engine, ctx.userId, id, "edit_program_instance", given, reason)
                Triple(inst, programReport(ctx.userId, inst, mapOf("tm" to tm, "working" to working)), codes)
            }
            val (inst, report, codes) = if (defEl != null) {
                val validated = validateDefinition(ctx.userId, defEl)
                val def = try {
                    com.fitlog.program.instance.applyWeekdays(validated, weekdays)
                } catch (e: com.fitlog.program.instance.WeekdayException) {
                    validation(e.message ?: "invalid weekdays", e.field)
                }
                applied {
                    if (weekdays.isNotEmpty()) clearUpcomingPlanDates(ctx.config.engine, ctx.userId, id)
                    val replaced = replaceInstanceDefinition(ctx.config.engine, ctx.userId, id, def, tm, working, e1rm, actor = actor)
                    if (policy == null && !saveToProgram) replaced
                    else patchInstance(ctx.config.engine, ctx.userId, id, PatchInstance(skipPolicy = policy, saveWeekdaysToProgram = saveToProgram), actor)
                }
            } else {
                val liftKey = swapEl!!["liftKey"]?.let { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
                    ?: validation("swap.liftKey is required", "swap.liftKey")
                val exerciseId = swapEl["exerciseId"]?.let { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
                    ?.let { com.fitlog.core.Ids.parse(it, "swap.exerciseId") }
                    ?: validation("swap.exerciseId is required", "swap.exerciseId")
                applied { swapInstanceLift(ctx.config.engine, ctx.userId, id, SwapLift(liftKey, exerciseId, tm[liftKey], working[liftKey], e1rm[liftKey]), actor) }
            }
            val sched = if (scheduleGiven) dbQuery { scheduleOf(ctx, inst) } else null
            ToolOutput(
                "프로그램 '${inst.name}' 에 적용했습니다. 다음 회차부터 반영됩니다." + report.text() + (sched?.let { " ${it.second}" } ?: ""),
                report.applyTo(buildJsonObject {
                    put("instance", AppJson.encodeToJsonElement(inst) as JsonObject)
                    put("message", "다음 회차부터 적용됩니다. 지난 기록은 다시 판정되지 않습니다.")
                    if (sched != null) put("schedule", sched.first)
                    if (reason != null) put("overridden", overriddenJson(reason, codes))
                }),
            )
        },
    ),
)
