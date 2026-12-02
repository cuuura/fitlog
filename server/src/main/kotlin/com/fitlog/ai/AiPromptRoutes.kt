package com.fitlog.ai

import com.fitlog.core.AppConfig
import com.fitlog.core.dbQuery
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.location.requireOwnLocation
import com.fitlog.mcp.userTz
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import java.time.DateTimeException
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * contracts/v1.2/ai-program-prompt.md 1절. 입력은 저장하지 않고 로그에도 남기지 않는다.
 * 등록 위치: /v1 아래, 인증 필요(API 버킷)
 */
fun Route.aiPromptRoutes(config: AppConfig) {
    post("/ai/program-prompt") {
        val uid = call.userId
        val spec = call.receive<ProgramPromptRequest>().validated()
        val t = PromptTemplates.default
        val built = if (spec.mode == "JSON") {
            dbQuery {
                val tz = runCatching { ZoneId.of(userTz(uid)) }.getOrDefault(ZoneOffset.UTC)
                val data = loadPersonalData(uid, spec, config.engine, tz)
                buildProgramPrompt(t, spec, data, config.publicBaseUrl, LocalDate.now(tz).toString(), tz.id)
            }
        } else {
            // MCP 모드는 데이터를 문구에 넣지 않는다. 장소를 지정했으면 내 장소인지만 확인
            spec.locationId?.let { id -> dbQuery { requireOwnLocation(uid, id, "locationId") } }
            buildProgramPrompt(t, spec, null, config.publicBaseUrl, "", "")
        }
        call.respond(ProgramPromptResponse(built.text, t.version, spec.mode, built.text.length, built.included))
    }

    get("/ai/import-prompt") {
        val tzParam = call.request.queryParameters["tz"]?.takeIf { it.isNotBlank() }
        val zone = if (tzParam == null) ZoneOffset.UTC else try { ZoneId.of(tzParam) } catch (e: DateTimeException) { validation("tz must be an IANA time zone", "tz") }
        val todayParam = call.request.queryParameters["today"]?.takeIf { it.isNotBlank() }
        val today = if (todayParam == null) LocalDate.now(zone) else try { LocalDate.parse(todayParam) } catch (e: DateTimeException) { validation("today must be YYYY-MM-DD", "today") }
        val t = PromptTemplates.default
        val text = t.fillImport(t.importFull, config.publicBaseUrl, today.toString(), zone.id)
        call.respond(ImportPromptResponse(text, t.version, text.length))
    }
}
