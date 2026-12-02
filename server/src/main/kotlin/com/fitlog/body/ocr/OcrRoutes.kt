package com.fitlog.body.ocr

import com.fitlog.core.AppConfig
import com.fitlog.core.dbQuery
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.mcp.userTz
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.post
import kotlinx.serialization.Serializable
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@Serializable
data class OcrParseRequest(
    val text: String = "",
    val lines: List<String>? = null,
    val locale: String? = null,
)

@Serializable
data class OcrFieldDto(val value: Double, val raw: String, val confidence: String)

@Serializable
data class OcrWarningDto(val code: String, val message: String)

@Serializable
data class OcrParseResponse(
    val fields: Map<String, OcrFieldDto>,
    val measuredAt: String? = null,
    val bmi: Double? = null,
    val warnings: List<OcrWarningDto> = emptyList(),
)

internal const val OCR_TEXT_MAX = 20_000

/**
 * v2.0 BDY-3: 기기 OCR 글자를 해석한다. 사진은 받지 않는다(건강 정보 최소 수집).
 * 요청 본문은 로그에 남기지 않는다(CallLogging 은 요청 줄만 기록하고 이 라우트는 본문을 어디에도 쓰지 않는다).
 * 호출 제한은 상위 API 버킷을 그대로 쓴다.
 */
fun Route.bodyOcrRoutes() {
    post("/body/ocr/parse") {
        val uid = call.userId
        val req = call.receive<OcrParseRequest>()
        // text 가 비어 있고 lines 만 온 경우는 줄을 이어 붙여 쓴다
        val text = if (req.text.isNotBlank()) req.text else req.lines?.joinToString("\n").orEmpty()
        if (text.length > OCR_TEXT_MAX) validation("text must be at most $OCR_TEXT_MAX characters", "text")
        val zone = dbQuery { ZoneId.of(userTz(uid)) }
        val r = InBodyTextParser.parse(text, zone)
        call.respond(
            OcrParseResponse(
                fields = r.fields.mapValues { (_, v) -> OcrFieldDto(v.value, v.raw, v.confidence.name) },
                measuredAt = r.measuredAt?.format(DateTimeFormatter.ISO_OFFSET_DATE_TIME),
                bmi = r.bmi,
                warnings = r.warnings.map { OcrWarningDto(it.code, it.message) },
            ),
        )
    }
}
