package com.fitlog.place

import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.ErrorCode
import com.fitlog.core.validation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.slf4j.LoggerFactory
import java.net.URI
import java.net.URLEncoder
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.time.Duration

private val log = LoggerFactory.getLogger("com.fitlog.place")

/** contracts/v1.2/gym-map.md 1절 결과 한 건. 카카오 검색 결과는 저장하지 않는다(운영정책) */
@Serializable
data class PlaceItem(
    val provider: String = "KAKAO",
    val placeId: String,
    val name: String,
    val address: String,
    val phone: String? = null,
    val lat: Double,
    val lng: Double,
    val distanceM: Int? = null,
    val category: String? = null,
    val placeUrl: String? = null,
)

@Serializable
data class PlaceSearchResponse(val items: List<PlaceItem>, val isEnd: Boolean)

/** 공급자로 보낼 정규화된 요청. keyword 는 항상 비어 있지 않다 */
data class PlaceSearchRequest(
    val keyword: String,
    val lat: Double?,
    val lng: Double?,
    val radiusM: Int,
    val page: Int,
    /** 검색어가 비어 주변 헬스장 기본 검색이면 true(거리순), 사용자가 쓴 검색어면 false(정확도순) */
    val sortByDistance: Boolean,
)

class PlaceSearchException(message: String) : RuntimeException(message)

/** 장소 검색 공급자. 테스트에서 가짜로 바꿔 끼운다. 실패하면 [PlaceSearchException] */
fun interface PlaceSearchClient {
    fun search(req: PlaceSearchRequest): PlaceSearchResponse
}

const val PLACE_PAGE_SIZE = 15
const val DEFAULT_RADIUS_M = 3000
const val MAX_RADIUS_M = 20000
const val DEFAULT_KEYWORD = "헬스장"

/** 카카오 로컬 키워드 검색. 키는 헤더로만 보내고 로그·예외 메시지에 싣지 않는다 */
class KakaoPlaceSearchClient(
    private val restKey: String,
    private val endpoint: String = "https://dapi.kakao.com/v2/local/search/keyword.json",
    private val timeout: Duration = Duration.ofSeconds(5),
) : PlaceSearchClient {
    private val http = HttpClient.newBuilder().connectTimeout(timeout).followRedirects(HttpClient.Redirect.NEVER).build()

    override fun search(req: PlaceSearchRequest): PlaceSearchResponse {
        fun enc(s: String) = URLEncoder.encode(s, Charsets.UTF_8)
        val q = buildString {
            append("query=").append(enc(req.keyword))
            if (req.lat != null && req.lng != null) {
                append("&x=").append(req.lng).append("&y=").append(req.lat).append("&radius=").append(req.radiusM)
            }
            append("&sort=").append(if (req.sortByDistance && req.lat != null) "distance" else "accuracy")
            append("&page=").append(req.page).append("&size=").append(PLACE_PAGE_SIZE)
        }
        val request = HttpRequest.newBuilder(URI.create("$endpoint?$q"))
            .timeout(timeout)
            .header("Authorization", "KakaoAK $restKey")
            .header("Accept", "application/json")
            .GET().build()
        val res = try {
            http.send(request, HttpResponse.BodyHandlers.ofString())
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
            throw PlaceSearchException("kakao request interrupted")
        } catch (e: Exception) {
            // 예외 메시지는 남기지 않는다(종류만)
            log.warn("kakao place search failed: {}", e.javaClass.simpleName)
            throw PlaceSearchException("kakao request failed")
        }
        if (res.statusCode() != 200) {
            log.warn("kakao place search HTTP {}: {}", res.statusCode(), res.body().take(300))
            throw PlaceSearchException("kakao returned HTTP ${res.statusCode()}")
        }
        return try {
            parseKakaoResponse(res.body())
        } catch (e: Exception) {
            log.warn("kakao place search response unreadable: {}", e.javaClass.simpleName)
            throw PlaceSearchException("kakao response unreadable")
        }
    }
}

private val parser = Json { ignoreUnknownKeys = true }

private fun JsonObject.s(k: String): String? =
    (this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.takeIf { it.isNotEmpty() }

/** 카카오 응답 → 계약 모양. id·좌표가 없는 문서는 건너뛴다 */
internal fun parseKakaoResponse(body: String): PlaceSearchResponse {
    val root = parser.parseToJsonElement(body).jsonObject
    val docs: JsonArray = root["documents"]?.jsonArray ?: JsonArray(emptyList())
    val items = docs.mapNotNull { e ->
        val d = e.jsonObject
        val lat = d.s("y")?.toDoubleOrNull()
        val lng = d.s("x")?.toDoubleOrNull()
        val id = d.s("id")
        if (lat == null || lng == null || id == null) return@mapNotNull null
        PlaceItem(
            placeId = id,
            name = d.s("place_name") ?: "",
            address = d.s("road_address_name") ?: d.s("address_name") ?: "",
            phone = d.s("phone"),
            lat = lat,
            lng = lng,
            distanceM = d.s("distance")?.toDoubleOrNull()?.toInt(),
            category = d.s("category_name"),
            placeUrl = d.s("place_url"),
        )
    }
    val isEnd = ((root["meta"] as? JsonObject)?.get("is_end") as? JsonPrimitive)?.booleanOrNull ?: true
    return PlaceSearchResponse(items, isEnd)
}

/** REST·MCP 공용: 입력 검증 → 키 확인 → 호출. 오류는 ApiException(VALIDATION_FAILED·PLACE_SEARCH_NOT_CONFIGURED·PLACE_SEARCH_FAILED) */
suspend fun searchPlaces(
    config: AppConfig,
    query: String?,
    lat: Double?,
    lng: Double?,
    radiusM: Int?,
    page: Int?,
): PlaceSearchResponse {
    val q = query?.trim().orEmpty()
    if (q.length > 50) validation("query must be at most 50 characters", "query")
    if ((lat == null) != (lng == null)) validation("lat and lng must be given together", if (lat == null) "lat" else "lng")
    if (lat != null && (!lat.isFinite() || lat < -90 || lat > 90)) validation("lat must be between -90 and 90", "lat")
    if (lng != null && (!lng.isFinite() || lng < -180 || lng > 180)) validation("lng must be between -180 and 180", "lng")
    if (q.isEmpty() && lat == null) validation("lat and lng are required when query is empty", "query")
    val radius = radiusM ?: DEFAULT_RADIUS_M
    if (radius < 1 || radius > MAX_RADIUS_M) validation("radius must be between 1 and $MAX_RADIUS_M", "radius")
    val pg = page ?: 1
    if (pg < 1 || pg > 45) validation("page must be between 1 and 45", "page")
    val client = config.placeSearchClient
        ?: throw ApiException(ErrorCode.PLACE_SEARCH_NOT_CONFIGURED, "place search is not configured on this server")
    val req = PlaceSearchRequest(
        keyword = q.ifEmpty { DEFAULT_KEYWORD },
        lat = lat, lng = lng, radiusM = radius, page = pg,
        sortByDistance = q.isEmpty(),
    )
    return try {
        withContext(Dispatchers.IO) { client.search(req) }
    } catch (e: PlaceSearchException) {
        throw ApiException(ErrorCode.PLACE_SEARCH_FAILED, "place search provider failed")
    }
}
