package com.fitlog.mcp

import com.fitlog.core.AiToolCalls
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.ErrorCode
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.oauth.McpPrincipal
import com.fitlog.oauth.OAuthTokenService
import com.fitlog.oauth.SCOPE_READ
import com.fitlog.oauth.SCOPE_WRITE
import com.fitlog.oauth.Signer
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.header
import io.ktor.server.request.receiveText
import io.ktor.server.response.header
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.application
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.insert
import org.slf4j.LoggerFactory
import io.ktor.util.AttributeKey
import java.util.ArrayDeque
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

private val TRACE_KEY = AttributeKey<McpTraceRow>("fitlog.mcpTrace")

private val log = LoggerFactory.getLogger("com.fitlog.mcp")

internal const val LATEST_PROTOCOL = "2025-06-18"
internal val SUPPORTED_PROTOCOLS = listOf("2025-06-18", "2025-03-26", "2024-11-05")

private const val ERR_PARSE = -32700
private const val ERR_INVALID_REQUEST = -32600
private const val ERR_METHOD_NOT_FOUND = -32601
private const val ERR_INVALID_PARAMS = -32602
internal const val ERR_RATE_LIMITED = -32029

internal const val INSTRUCTIONS = """Fitlog 헬스 기록 서버입니다. / Fitlog workout log server.
- 모든 무게는 kg, 시각은 ISO-8601(시간대 포함), 날짜는 YYYY-MM-DD(사용자 시간대 기준, get_profile 의 timezone)입니다. / All weights are kg; times are ISO-8601; dates are YYYY-MM-DD in the user's timezone.
- 쓰기 도구는 충돌(같은 이름 종목, 같은 시각 세션, 필요한 TM 누락 등)이 없으면 바로 저장합니다. 충돌이 있으면 저장하지 않고 status NEEDS_RESOLUTION 과 충돌 목록(conflicts[].allowed)을 돌려주니, 사용자와 상의해 resolutions 에 해결 방법을 넣어 같은 묶음으로 다시 호출하세요. / Write tools save immediately when there are no conflicts; otherwise they return NEEDS_RESOLUTION with the conflicts and save nothing — retry the same bundle with resolutions.
- 저장된 묶음은 사용자가 앱의 AI 기록에서 되돌릴 수 있습니다. / Saved bundles can be reverted by the user in the app's AI history.
- 데이터를 직접 지울 수 없습니다. 삭제는 request_deletion 으로 요청만 만들고, 사용자가 앱에서 승인해야 실행됩니다. / You cannot delete data; request_deletion only creates a request the user must approve in the app.
- 프로그램 계산(무게·진행)은 서버 엔진이 합니다. get_plan 으로 계획을 읽기만 하세요. / Program math is done by the server; read plans with get_plan.
- 프로그램 시작 무게: working(작업 무게)은 첫 본세트에 실제로 드는 무게이지 1RM 이 아닙니다. 사용자의 1RM 을 알면 start_program·adjust_program_instance 에 oneRm 으로 넘기면 서버가 프로그램 의도(횟수·RIR)에 맞춰 계산합니다. 시작·조정 응답의 nextSession(세트별 처방)과 warnings(TOO_HEAVY·LOOKS_LIKE_ONE_RM)를 확인해 사용자에게 말해 주세요. 프로그램을 직접 만들 때(create_program) 작업 무게 기준 종목은 lifts.<key>.startPercent 또는 세트의 rir 로 의도를 적으세요. / Start weights: working is the weight actually lifted for the first working set, NOT a 1RM. If you know the user's 1RM pass it as oneRm to start_program / adjust_program_instance and the server computes the weights from the program's rep/RIR intent. Check nextSession (per-set prescription) and warnings (TOO_HEAVY, LOOKS_LIKE_ONE_RM) in the response and tell the user. When authoring a program with create_program, express intent with lifts.<key>.startPercent or per-set rir for working-weight lifts. 시작·조정·수정 도구는 다음 3회차 무게가 현재 1RM 기준 불가능하면 저장하지 않고 오류를 돌려줍니다. 사용자가 명시적으로 원할 때만 override: {reason} 을 쓰고 사용자에게 알리세요. / Start/adjust/edit tools refuse (nothing saved) when the next 3 sessions exceed the current 1RM; use override: {reason} only when the user explicitly wants it and tell them.
- 앞으로 할 하루짜리 운동 계획은 schedule_workout, 이미 한 운동 기록은 log_session, 여러 주 반복 규칙은 create_program 을 쓰세요. / Use schedule_workout for a one-day plan, log_session for a finished workout, create_program for multi-week rules.
- 표시 단위는 종목별입니다(get_profile 의 exerciseUnits: exerciseId → KG|LB, 없으면 KG). LB 종목의 kg 값은 lb 로 바꿔 보여 주고, 사용자가 lb 로 말한 무게는 kg 로 바꿔(1lb = 0.45359237kg) 넣으세요. 값 자체는 항상 kg 입니다. 사용자가 어떤 종목을 lb 로 말하면 무게를 kg 로 바꿔 넣고 그 종목 단위도 LB 로 지정하세요(create_exercise.unit, 묶음의 exercises[].unit·exerciseUnits, 또는 set_exercise_units). / Display units are per exercise (get_profile exerciseUnits: exerciseId -> KG|LB, default KG). Show kg values of LB exercises converted to lb, and convert weights the user states in lb to kg (1 lb = 0.45359237 kg) before sending; the values themselves stay kg. When the user speaks in lb for an exercise, convert the weights to kg AND set that exercise's unit to LB (create_exercise.unit, bundle exercises[].unit / exerciseUnits, or set_exercise_units).
- 기구·브랜드·그립이 다른 것은 새 종목이 아닙니다. 기본 종목 + machine 으로 기록하세요(list_exercise_machines). 기구를 모르면 machine 을 비우고 지어내지 마세요. 장소를 말하면 location 을 넣고, 안 말하면 현재 장소입니다(36시간보다 오래된 기록은 장소 없음). 기구가 다르면 무게를 직접 비교하지 마세요. / Machine, brand or grip variants are not new exercises: log the base exercise with a machine (see list_exercise_machines). If you don't know the machine, leave machine empty — never invent one. Pass location when the user names the gym; otherwise the current location is used. Do not compare weights directly across different machines (a session older than 36 hours without location gets no location).
- 기록·PR·추이는 기구별입니다(get_exercise_records.machines). 서로 다른 기구의 무게를 비교하거나 합쳐 말하지 마세요. / Records, PRs and progress are per machine (get_exercise_records.machines). Never compare or combine weights from different machines.
- 무게 표기: 기구의 loadBasis 가 PER_SIDE 면 weightKg 는 양쪽 원판 합계(빈 무게 제외)입니다. '한쪽에 20 두 장'은 80. TOTAL 은 빈 무게 포함 합계, STACK 은 핀 숫자 그대로, PER_ARM 은 한쪽 팔 무게(양쪽 40씩 = 40). 모르면 사용자가 말한 숫자를 그대로 쓰고 지어내지 마세요. / Weight convention: if the machine's loadBasis is PER_SIDE, weightKg is the total of plates on both sides, excluding the empty weight ('two 20 plates per side' = 80). TOTAL is the total including the empty weight; STACK is the pin number as is; PER_ARM is the weight on one arm (40 on each side = 40). If unsure use the number the user said and never invent.
- 덤벨 종목(weightMeaning PER_HAND)의 weightKg 는 한 개 무게입니다(양손 20kg씩 = 20). 어시스트 종목(ASSISTED)의 weightKg 는 보조 무게이며 숫자를 줄이는 것이 강도를 올리는 것입니다. / For dumbbell exercises (weightMeaning PER_HAND) weightKg is the weight of ONE dumbbell (20 kg in each hand = 20). For assisted exercises (ASSISTED) weightKg is the assistance weight; lowering the number raises the intensity.
- 기구가 다르면 처방은 기준 기구 대비 비율로 자동 환산됩니다(list_exercise_machines.ratio). 비율을 사용자에게 설명하고, 사용자가 바꾸고 싶어 하면 ratioOverride 를 쓰세요(save_location). / Prescriptions are auto-scaled by each machine's ratio to the base machine (list_exercise_machines.ratio); explain it to the user and use save_location ratioOverride to change it.
- 예전에 기구별로 따로 만든 종목이 보이면 request_exercise_merge 로 기본 종목 + 기구로 합치자고 제안하세요. 사용자가 앱에서 승인해야 합쳐집니다. / If you see old per-machine custom exercises, propose merging them into the base exercise + machine with request_exercise_merge; the user must approve it in the app.
- 기록·처방 전에 get_profile.currentLocation 으로 지금 장소를 확인하세요. 사용자가 다른 곳에서 했다고 하면 log_session 에 location 을 넣고, 잠깐 들른 곳이면 save_location 의 makeCurrent 를 쓰지 마세요. / Before logging or prescribing, check get_profile.currentLocation. If the user trained elsewhere, pass location to log_session; for a place they only dropped by, do not use makeCurrent in save_location.
- 좌우 독립(isoLateral) 기구: 좌우 독립 기구는 loadBasis PER_ARM 으로 저장하고 두 팔·한 팔 모두 한쪽 무게로 적으세요. 좌우가 다르면 가벼운 쪽 + 메모. 제조사·모델·유형은 모르면 비우고 지어내지 마세요. 저장 후 reviewItems 를 사용자에게 알려 주세요. / Iso-lateral machines: store with loadBasis PER_ARM and always write the one-arm weight (both arms or one arm); unequal sides = lighter side + note. Leave brand/model/type empty if unknown; report reviewItems after saving.
- 사용자가 운동 요일을 말했으면 프로그램 days[].weekday 를 그 요일로 적고 start_program 에 skipPolicy FIXED_DATE 를 쓰세요(임의로 다른 요일을 고르지 마세요). 진행 중인 프로그램의 요일·정책은 edit_program_instance 의 weekdays·skipPolicy 로 바꿉니다. / If the user named workout weekdays, put them in days[].weekday and start with skipPolicy FIXED_DATE (never pick other weekdays on your own); change a running instance's weekdays/policy with edit_program_instance weekdays/skipPolicy.
- 다른 헬스장에서 할 프로그램이면 preview_program 에 locationId 를 넣어 locationCheck.unavailable 를 사용자에게 알려 주세요.
- 이미 기록된 세션의 장소·기구·세트 정정은 edit_sessions(dryRun 으로 먼저 확인). import_bundle·log_session 은 새 기록용. / Fix location, machine or set values of already-logged sessions with edit_sessions (dryRun first); import_bundle and log_session are for new records."""

/** 슬라이딩 윈도 호출 한도 (메모리) */
internal class SlidingWindow(private val limit: Int, private val windowMs: Long, private val now: () -> Long = System::currentTimeMillis) {
    private val hits = ConcurrentHashMap<UUID, ArrayDeque<Long>>()

    fun tryAcquire(key: UUID): Boolean {
        val t = now()
        val q = hits.computeIfAbsent(key) { ArrayDeque() }
        synchronized(q) {
            while (q.isNotEmpty() && q.peekFirst() <= t - windowMs) q.pollFirst()
            if (q.size >= limit) return false
            q.addLast(t)
            return true
        }
    }
}


private fun rpcError(id: JsonElement?, code: Int, message: String): JsonObject = buildJsonObject {
    put("jsonrpc", "2.0")
    put("id", id ?: JsonNull)
    put("error", buildJsonObject { put("code", code); put("message", message) })
}

private fun rpcResult(id: JsonElement?, result: JsonElement): JsonObject = buildJsonObject {
    put("jsonrpc", "2.0")
    put("id", id ?: JsonNull)
    put("result", result)
}

private val ALL_TOOLS: List<Tool> = READ_TOOLS + EDIT_READ_TOOLS + WRITE_TOOLS + EDIT_WRITE_TOOLS + WEIGHT_STEP_TOOLS + LOCATION_TOOLS + PLACE_TOOLS + STRENGTH_TOOLS + ANALYSIS_TOOLS + HISTORY_READ_TOOLS + HISTORY_WRITE_TOOLS + MERGE_TOOLS + SESSION_EDIT_TOOLS
private val TOOLS_BY_NAME = ALL_TOOLS.associateBy { it.name }

private fun toolJson(t: Tool): JsonObject = buildJsonObject {
    put("name", t.name)
    put("title", t.title)
    put(
        "description",
        t.description + if (t.write) " [필요 권한/Requires: $SCOPE_WRITE]" else " [필요 권한/Requires: $SCOPE_READ]",
    )
    put("inputSchema", t.input)
    put("outputSchema", t.output)
    put("annotations", buildJsonObject {
        put("title", t.title)
        put("readOnlyHint", !t.write)
        put("destructiveHint", false)
        put("idempotentHint", if (t.write) t.idempotent else true)
        put("openWorldHint", false)
    })
}

private val TOOLS_LIST: JsonArray = JsonArray(ALL_TOOLS.map(::toolJson))

private fun errorText(e: ApiException): String = buildString {
    append(e.message)
    if (e.field != null) append(" (").append(e.field).append(")")
    e.details?.take(20)?.forEach { append("\n- ").append(it.path).append(": ").append(it.message) }
}

/** A2 소유 (v0.3). 등록 위치: 루트(/mcp), 자체 OAuth 토큰 인증. 사양 2025-06-18 Streamable HTTP(JSON 응답만) */
fun Route.mcpRoutes(config: AppConfig) {
    // 세션 ID 는 서명된 토큰(연결 ID 포함)이라 서버가 재시작·재배포돼도(무료 호스팅은 자주 잠든다) 그대로 통한다.
    // 인증은 전적으로 Bearer 토큰이 한다. 세션 ID 는 보안 경계가 아니므로, 없거나 검증에 실패한(예전 연결용·DELETE 로 닫은 것)
    // 세션도 거절하지 않고 처리한다(ChatGPT 등 세션을 제대로 안 다루는 클라이언트 대응). 검증 결과는 로그·추적에만 남긴다
    val sessionSecret = config.jwt.secret
    fun sessionValid(sid: String, connectionId: UUID): Boolean {
        val v = Signer.verify(sessionSecret, "mcpsid", sid) ?: return false
        return v["cid"] == connectionId.toString()
    }
    val trace = application.mcpTraceBuffer()
    val clients = ClientNames()
    val traceEnabled = config.mcpTraceEnabled

    fun beginTrace(call: ApplicationCall): McpTraceRow {
        val tr = McpTraceRow(call.request.local.method.value)
        tr.userAgent = truncateUa(call.request.header(HttpHeaders.UserAgent))
        tr.accept = truncateUa(call.request.header(HttpHeaders.Accept))
        tr.protocolVersion = truncateUa(call.request.header("MCP-Protocol-Version"))
        tr.authPresent = call.request.header(HttpHeaders.Authorization) != null
        tr.sessionPresent = call.request.header("Mcp-Session-Id") != null
        call.attributes.put(TRACE_KEY, tr)
        return tr
    }

    fun finishTrace(call: ApplicationCall, tr: McpTraceRow) {
        tr.status = call.response.status()?.value
        log.info(tr.logLine())
        if (traceEnabled) trace.add(tr)
    }

    /** 세션 헤더를 점검한다. 통과하지 못해도 요청은 처리한다 */
    fun checkSession(call: ApplicationCall, tr: McpTraceRow, connectionId: UUID): String? {
        val sid = call.request.header("Mcp-Session-Id") ?: return null
        val ok = sessionValid(sid, connectionId)
        tr.sessionVerified = ok
        if (!ok) log.info("stale or unknown MCP session accepted (rpc={}, ua={})", tr.rpcMethod, tr.userAgent ?: "-")
        return sid
    }
    val callLimiter = SlidingWindow(60, 60_000)
    val writeLimiter = SlidingWindow(20, 60_000)
    val metadataUrl = "${config.publicBaseUrl}/.well-known/oauth-protected-resource"

    suspend fun ApplicationCall.rpc(status: HttpStatusCode, body: JsonElement) {
        val tr = attributes.getOrNull(TRACE_KEY)
        if (tr != null && body is JsonObject) {
            val err = body["error"] as? JsonObject
            tr.rpcError = (err?.get("code") as? JsonPrimitive)?.contentOrNull?.toIntOrNull()
            val res = body["result"] as? JsonObject
            if (tr.tool != null && res != null) tr.toolError = (res["isError"] as? JsonPrimitive)?.contentOrNull?.toBooleanStrictOrNull()
        }
        respondText(body.toString(), ContentType.Application.Json, status)
    }

    suspend fun ApplicationCall.unauthorized() {
        // 토큰을 보냈는데 거절된 경우(만료·폐기)는 error="invalid_token" 을 붙여 클라이언트가 갱신하게 한다(RFC 6750)
        val presented = request.header(HttpHeaders.Authorization) != null
        response.header(
            HttpHeaders.WWWAuthenticate,
            "Bearer " + (if (presented) "error=\"invalid_token\", " else "") + "resource_metadata=\"$metadataUrl\"",
        )
        respondText(
            buildJsonObject { put("error", "unauthorized"); put("error_description", "missing, invalid or revoked access token") }.toString(),
            ContentType.Application.Json, HttpStatusCode.Unauthorized,
        )
    }

    suspend fun authenticate(call: ApplicationCall): McpPrincipal? {
        val h = call.request.header(HttpHeaders.Authorization) ?: return null
        if (!h.startsWith("Bearer ", ignoreCase = true)) return null
        val token = h.substring(7).trim()
        if (token.isEmpty()) return null
        return OAuthTokenService.authenticate(token)
    }

    suspend fun logCall(p: McpPrincipal, tool: String, code: String, startNs: Long) {
        try {
            val ms = ((System.nanoTime() - startNs) / 1_000_000).toInt()
            dbQuery {
                AiToolCalls.insert {
                    it[connectionId] = p.connectionId
                    it[AiToolCalls.tool] = tool
                    it[resultCode] = code
                    it[durationMs] = ms
                    it[createdAt] = Times.now()
                }
            }
        } catch (e: Exception) {
            log.warn("ai_tool_call log failed: {}", e.toString())
        }
    }

    fun toolResult(text: String, data: JsonObject?, isError: Boolean): JsonObject = buildJsonObject {
        put("content", buildJsonArray { add(buildJsonObject { put("type", "text"); put("text", text) }) })
        if (data != null) put("structuredContent", data)
        put("isError", isError)
    }

    suspend fun callTool(config: AppConfig, p: McpPrincipal, id: JsonElement?, params: JsonObject?, tr: McpTraceRow): JsonObject {
        val startNs = System.nanoTime()
        val name = (params?.get("name") as? JsonPrimitive)?.takeIf { it.isString }?.content
            ?: return rpcError(id, ERR_INVALID_PARAMS, "params.name is required")
        tr.tool = name.take(64)
        val tool = TOOLS_BY_NAME[name] ?: return rpcError(id, ERR_INVALID_PARAMS, "Unknown tool: $name")
        val argsEl = params["arguments"]
        if (argsEl != null && argsEl !is JsonObject && argsEl !is JsonNull) {
            return rpcError(id, ERR_INVALID_PARAMS, "params.arguments must be an object")
        }
        if (!callLimiter.tryAcquire(p.tokenId) || (tool.write && !writeLimiter.tryAcquire(p.tokenId))) {
            logCall(p, name, "RATE_LIMITED", startNs)
            return rpcError(id, ERR_RATE_LIMITED, "RATE_LIMITED")
        }
        if (tool.write && SCOPE_WRITE !in p.scopes) {
            logCall(p, name, "ERROR", startNs)
            return rpcResult(
                id,
                toolResult("권한 없음: 이 연결에는 쓰기 권한($SCOPE_WRITE)이 없습니다. 사용자가 앱에서 연결을 끊고 다시 연결하며 쓰기를 허용해야 합니다. / Permission denied: this connection has read-only access.", null, true),
            )
        }
        var code = "OK"
        val result = try {
            val out = tool.run(ToolCtx(config, p), Args((argsEl as? JsonObject) ?: JsonObject(emptyMap())))
            code = out.code
            toolResult(out.text, out.data, false)
        } catch (e: ToolBlocked) {
            code = e.resultCode
            toolResult(e.text, e.data, true)
        } catch (e: ApiException) {
            code = if (e.code == ErrorCode.VALIDATION_FAILED) "VALIDATION_FAILED" else "ERROR"
            toolResult(errorText(e), null, true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            log.error("mcp tool {} failed", name, e)
            code = "ERROR"
            toolResult("서버 오류로 도구를 실행하지 못했습니다. / Internal error while running the tool.", null, true)
        }
        logCall(p, name, code, startNs)
        return rpcResult(id, result)
    }

    route("/mcp") {
        post {
            val call = this.call
            val tr = beginTrace(call)
            try {
            val principal = authenticate(call) ?: return@post call.unauthorized()
            tr.authenticated = true

            val body = try {
                Json.parseToJsonElement(call.receiveText())
            } catch (e: Exception) {
                return@post call.rpc(HttpStatusCode.BadRequest, rpcError(null, ERR_PARSE, "Parse error"))
            }
            if (body is JsonArray) {
                return@post call.rpc(HttpStatusCode.BadRequest, rpcError(null, ERR_INVALID_REQUEST, "JSON-RPC batch is not supported"))
            }
            val msg = body as? JsonObject
                ?: return@post call.rpc(HttpStatusCode.BadRequest, rpcError(null, ERR_INVALID_REQUEST, "Invalid request"))
            val method = (msg["method"] as? JsonPrimitive)?.takeIf { it.isString }?.content
            if (method == null) {
                // 클라이언트가 보낸 응답(result/error)은 받기만 한다
                if (msg["result"] != null || msg["error"] != null) {
                    return@post call.respondText("", status = HttpStatusCode.Accepted)
                }
                return@post call.rpc(HttpStatusCode.BadRequest, rpcError(msg["id"], ERR_INVALID_REQUEST, "method is required"))
            }
            tr.rpcMethod = method.take(64)
            val id = msg["id"]?.takeIf { it !is JsonNull }
            val params = msg["params"] as? JsonObject

            if (method == "initialize") {
                if (id == null) return@post call.rpc(HttpStatusCode.BadRequest, rpcError(null, ERR_INVALID_REQUEST, "initialize must be a request"))
                val asked = (params?.get("protocolVersion") as? JsonPrimitive)?.contentOrNull
                val version = if (asked in SUPPORTED_PROTOCOLS) asked!! else LATEST_PROTOCOL
                tr.client = clientLabel(params)
                val sid = Signer.sign(
                    sessionSecret, "mcpsid",
                    mapOf("cid" to principal.connectionId.toString(), "n" to UUID.randomUUID().toString()),
                    30L * 24 * 3600,
                )
                call.response.header("Mcp-Session-Id", sid)
                tr.client?.let { clients.put(sid, it) }
                return@post call.rpc(
                    HttpStatusCode.OK,
                    rpcResult(id, buildJsonObject {
                        put("protocolVersion", version)
                        put("capabilities", buildJsonObject {
                            put("tools", buildJsonObject { })
                            put("prompts", buildJsonObject { put("listChanged", false) })
                        })
                        put("serverInfo", buildJsonObject { put("name", "fitlog"); put("title", "Fitlog"); put("version", "0.3.0") })
                        put("instructions", INSTRUCTIONS)
                    }),
                )
            }

            // 세션 헤더는 없거나 틀려도 처리한다(상태 없는 서버, 사양상 허용)
            checkSession(call, tr, principal.connectionId)?.let { tr.client = clients.get(it) }

            if (id == null) return@post call.respondText("", status = HttpStatusCode.Accepted) // 알림
            when (method) {
                "ping" -> call.rpc(HttpStatusCode.OK, rpcResult(id, buildJsonObject { }))
                "tools/list" -> call.rpc(HttpStatusCode.OK, rpcResult(id, buildJsonObject { put("tools", TOOLS_LIST) }))
                "tools/call" -> call.rpc(HttpStatusCode.OK, callTool(config, principal, id, params, tr))
                "prompts/list", "prompts/get" -> {
                    val startNs = System.nanoTime()
                    val pname = (params?.get("name") as? JsonPrimitive)?.takeIf { it.isString }?.content
                    if (method == "prompts/get" && pname == PROMPT_MAKE_PROGRAM) tr.tool = PROMPT_TRACE_NAME
                    if (!callLimiter.tryAcquire(principal.tokenId)) {
                        if (tr.tool != null) logCall(principal, PROMPT_TRACE_NAME, "RATE_LIMITED", startNs)
                        call.rpc(HttpStatusCode.OK, rpcError(id, ERR_RATE_LIMITED, "RATE_LIMITED"))
                    } else if (method == "prompts/list") {
                        call.rpc(HttpStatusCode.OK, rpcResult(id, promptsListResult()))
                    } else if (pname == null) {
                        call.rpc(HttpStatusCode.OK, rpcError(id, ERR_INVALID_PARAMS, "params.name is required"))
                    } else {
                        val res = promptGetResult(pname, params["arguments"] as? JsonObject, config.publicBaseUrl)
                        if (res == null) {
                            call.rpc(HttpStatusCode.OK, rpcError(id, ERR_INVALID_PARAMS, "Unknown prompt: ${pname.take(64)}"))
                        } else {
                            logCall(principal, PROMPT_TRACE_NAME, "OK", startNs)
                            call.rpc(HttpStatusCode.OK, rpcResult(id, res))
                        }
                    }
                }
                else -> call.rpc(HttpStatusCode.OK, rpcError(id, ERR_METHOD_NOT_FOUND, "Method not found: $method"))
            }
            } finally {
                finishTrace(call, tr)
            }
        }

        // 서버가 먼저 보내는 SSE 스트림은 지원하지 않는다
        get {
            val tr = beginTrace(call)
            call.response.header(HttpHeaders.Allow, "POST, DELETE")
            call.respondText("", status = HttpStatusCode.MethodNotAllowed)
            finishTrace(call, tr)
        }

        delete {
            val tr = beginTrace(call)
            try {
                val principal = authenticate(call) ?: return@delete call.unauthorized()
                tr.authenticated = true
                tr.rpcMethod = "DELETE"
                val sid = checkSession(call, tr, principal.connectionId)
                // 세션은 서버에 상태가 없어 닫아도 이후 요청이 거절되지 않는다. 검증되는 세션만 200
                call.respondText("", status = if (sid != null && tr.sessionVerified == true) HttpStatusCode.OK else HttpStatusCode.NotFound)
            } finally {
                finishTrace(call, tr)
            }
        }
    }

    // 진단용 추적 기록. 꺼져 있으면 없는 것처럼 404
    get("/health/mcp-trace") {
        if (!traceEnabled) return@get call.respondText("", status = HttpStatusCode.NotFound)
        call.respondText(trace.json().toString(), ContentType.Application.Json)
    }
}
