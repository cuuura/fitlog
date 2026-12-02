package com.fitlog.place

import com.fitlog.core.AppConfig
import com.fitlog.core.validation
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.withCharset
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import kotlinx.serialization.Serializable

@Serializable
data class PlacesConfigResponse(val search: Boolean, val map: Boolean)

private fun String?.toDoubleParam(name: String): Double? {
    if (this == null || isBlank()) return null
    return trim().toDoubleOrNull()?.takeIf { it.isFinite() } ?: validation("$name must be a number", name)
}

private fun String?.toIntParam(name: String): Int? {
    if (this == null || isBlank()) return null
    return trim().toIntOrNull() ?: validation("$name must be an integer", name)
}

/** 인증이 필요한 REST: GET /v1/places/config, /v1/places/search (contracts/v1.2/gym-map.md 1절) */
fun Route.placeRoutes(config: AppConfig) {
    get("/places/config") {
        call.respond(PlacesConfigResponse(search = config.placeSearchClient != null, map = config.kakaoJsKey != null))
    }
    get("/places/search") {
        val p = call.request.queryParameters
        val res = searchPlaces(
            config,
            query = p["query"],
            lat = p["lat"].toDoubleParam("lat"),
            lng = p["lng"].toDoubleParam("lng"),
            radiusM = p["radius"].toIntParam("radius"),
            page = p["page"].toIntParam("page"),
        )
        call.respond(res)
    }
}

/** 인증 없는 지도 선택 화면. KAKAO_JS_KEY 가 없으면 404 */
fun Route.mapPickerRoutes(config: AppConfig) {
    get("/map-picker") {
        val key = config.kakaoJsKey
        if (key == null) {
            call.respondText("not found", status = HttpStatusCode.NotFound)
            return@get
        }
        val q = call.request.queryParameters
        call.response.header("Content-Security-Policy", MapPickerPage.CSP)
        call.response.header("X-Content-Type-Options", "nosniff")
        // 카카오 SDK 가 Referer/Origin 으로 등록 도메인을 확인하므로 origin 은 보낸다
        call.response.header("Referrer-Policy", "strict-origin-when-cross-origin")
        call.response.header(HttpHeaders.CacheControl, "no-cache")
        call.respondText(
            MapPickerPage.render(key, q["lat"], q["lng"], q["q"]),
            ContentType.Text.Html.withCharset(Charsets.UTF_8),
        )
    }
}
