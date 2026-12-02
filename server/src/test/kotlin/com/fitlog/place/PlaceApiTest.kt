package com.fitlog.place

import com.fitlog.core.AppConfig
import com.fitlog.module
import com.fitlog.oauth.a2Config
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.support.TestEnv
import com.fitlog.support.auth
import com.fitlog.support.createUser
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.testApplication
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-map.md: 장소 검색 프록시, /map-picker, MCP search_gyms */
class PlaceApiTest {
    /** 호출을 기록하고 정해진 응답(또는 실패)을 돌려주는 가짜 */
    private class FakeClient(var response: () -> PlaceSearchResponse = { PlaceSearchResponse(emptyList(), true) }) : PlaceSearchClient {
        val calls = CopyOnWriteArrayList<PlaceSearchRequest>()
        override fun search(req: PlaceSearchRequest): PlaceSearchResponse {
            calls += req
            return response()
        }
    }

    private val kakaoBody = """{"meta":{"is_end":false,"total_count":2},"documents":[
      {"id":"111","place_name":"에이짐","category_name":"스포츠,레저 > 피트니스","phone":"02-111-2222","address_name":"서울 강남구 역삼동 1","road_address_name":"서울 강남구 테헤란로 1","x":"127.0276","y":"37.4979","place_url":"http://place.map.kakao.com/111","distance":"280"},
      {"id":"222","place_name":"비짐","category_name":"","phone":"","address_name":"서울 서초구 서초동 2","road_address_name":"","x":"127.03","y":"37.50","place_url":"","distance":""}
    ]}"""

    private fun cfg(client: PlaceSearchClient? = null, rest: String? = "rest-secret-key", js: String? = "js-public-key"): AppConfig =
        TestEnv.config.copy(kakaoRestApiKey = rest, kakaoJsKey = js, placeSearchClientOverride = client)

    private fun placeTest(config: AppConfig, block: suspend io.ktor.server.testing.ApplicationTestBuilder.() -> Unit) = testApplication {
        application { module(config) }
        block()
    }

    @Test
    fun config_reports_search_and_map_flags_by_key_presence() {
        placeTest(cfg()) {
            startApplication()
            val uid = createUser()
            val r = client.get("/v1/places/config") { auth(uid) }
            assertEquals(HttpStatusCode.OK, r.status)
            assertEquals("""{"search":true,"map":true}""", r.bodyAsText())
        }
        placeTest(cfg(rest = null, js = null)) {
            startApplication()
            val r = client.get("/v1/places/config") { auth(createUser()) }
            assertEquals("""{"search":false,"map":false}""", r.bodyAsText())
        }
        placeTest(cfg(rest = null, js = "only-js")) {
            startApplication()
            val r = client.get("/v1/places/config") { auth(createUser()) }
            assertEquals("""{"search":false,"map":true}""", r.bodyAsText())
        }
    }

    @Test
    fun config_requires_authentication() = placeTest(cfg()) {
        assertEquals(HttpStatusCode.Unauthorized, client.get("/v1/places/config").status)
        assertEquals(HttpStatusCode.Unauthorized, client.get("/v1/places/search?query=a").status)
    }

    @Test
    fun env_parsing_treats_blank_keys_as_unset() {
        val base = mapOf("JWT_SECRET" to "x".repeat(32), "KAKAO_REST_API_KEY" to "", "KAKAO_JS_KEY" to "  ")
        val c = AppConfig.fromEnv(base)
        assertNull(c.kakaoRestApiKey)
        assertNull(c.kakaoJsKey)
        assertNull(c.placeSearchClient)
        val d = AppConfig.fromEnv(base + mapOf("KAKAO_REST_API_KEY" to "r", "KAKAO_JS_KEY" to "j"))
        assertEquals("r", d.kakaoRestApiKey)
        assertEquals("j", d.kakaoJsKey)
        assertTrue(d.placeSearchClient is KakaoPlaceSearchClient)
    }

    @Test
    fun kakao_response_is_mapped_to_contract_fields() {
        val res = parseKakaoResponse(kakaoBody)
        assertFalse(res.isEnd)
        assertEquals(2, res.items.size)
        val a = res.items[0]
        assertEquals("KAKAO", a.provider)
        assertEquals("111", a.placeId)
        assertEquals("에이짐", a.name)
        assertEquals("서울 강남구 테헤란로 1", a.address)   // road_address_name 우선
        assertEquals("02-111-2222", a.phone)
        assertEquals(37.4979, a.lat)                          // y → lat
        assertEquals(127.0276, a.lng)                         // x → lng
        assertEquals(280, a.distanceM)
        assertEquals("스포츠,레저 > 피트니스", a.category)
        assertEquals("http://place.map.kakao.com/111", a.placeUrl)
        val b = res.items[1]
        assertEquals("서울 서초구 서초동 2", b.address)       // 도로명이 없으면 지번
        assertNull(b.phone); assertNull(b.distanceM); assertNull(b.category); assertNull(b.placeUrl)
    }

    @Test
    fun search_returns_items_and_sends_normalized_request_to_client() {
        val fake = FakeClient { parseKakaoResponse(kakaoBody) }
        placeTest(cfg(fake)) {
            startApplication()
            val uid = createUser()
            val r = client.get("/v1/places/search?lat=37.5&lng=127.0&radius=1500&page=2") { auth(uid) }
            assertEquals(HttpStatusCode.OK, r.status)
            val j = Json.parseToJsonElement(r.bodyAsText()).jsonObject
            assertFalse(j["isEnd"]!!.jsonPrimitive.boolean)
            val first = j["items"]!!.jsonArray[0].jsonObject
            assertEquals(setOf("provider", "placeId", "name", "address", "phone", "lat", "lng", "distanceM", "category", "placeUrl"), first.keys)
            assertEquals(280, first["distanceM"]!!.jsonPrimitive.int)
            // 두 번째 항목은 값이 없는 필드를 생략한다
            assertEquals(setOf("provider", "placeId", "name", "address", "lat", "lng"), j["items"]!!.jsonArray[1].jsonObject.keys)
            // 빈 검색어 → "헬스장" + 거리순
            val req = fake.calls.single()
            assertEquals("헬스장", req.keyword)
            assertTrue(req.sortByDistance)
            assertEquals(1500, req.radiusM)
            assertEquals(2, req.page)
            assertEquals(37.5, req.lat); assertEquals(127.0, req.lng)
        }
    }

    @Test
    fun search_with_user_query_sorts_by_accuracy_and_allows_missing_coordinates() {
        val fake = FakeClient { PlaceSearchResponse(emptyList(), true) }
        placeTest(cfg(fake)) {
            startApplication()
            val uid = createUser()
            val q = java.net.URLEncoder.encode("강남 짐", Charsets.UTF_8)
            assertEquals(HttpStatusCode.OK, client.get("/v1/places/search?query=$q") { auth(uid) }.status)
            val req = fake.calls.single()
            assertEquals("강남 짐", req.keyword)
            assertFalse(req.sortByDistance)
            assertNull(req.lat)
            assertEquals(3000, req.radiusM)
            assertEquals(1, req.page)
        }
    }

    @Test
    fun search_validates_input() {
        val fake = FakeClient()
        placeTest(cfg(fake)) {
            startApplication()
            val uid = createUser()
            suspend fun bad(path: String) {
                val r = client.get(path) { auth(uid) }
                assertEquals(HttpStatusCode.BadRequest, r.status, path)
                assertTrue(r.bodyAsText().contains("VALIDATION_FAILED"), path)
            }
            bad("/v1/places/search")                                   // 빈 query 는 lat·lng 필수
            bad("/v1/places/search?lat=37.5")                          // lat 만
            bad("/v1/places/search?query=a&lng=127")                   // lng 만
            bad("/v1/places/search?lat=91&lng=127")
            bad("/v1/places/search?lat=37&lng=181")
            bad("/v1/places/search?lat=abc&lng=127")
            bad("/v1/places/search?lat=37&lng=127&radius=20001")
            bad("/v1/places/search?lat=37&lng=127&radius=0")
            bad("/v1/places/search?lat=37&lng=127&page=0")
            bad("/v1/places/search?lat=37&lng=127&page=46")
            bad("/v1/places/search?query=" + "가".repeat(51))
            assertTrue(fake.calls.isEmpty())
            assertEquals(HttpStatusCode.OK, client.get("/v1/places/search?lat=37&lng=127&radius=20000&page=45") { auth(uid) }.status)
            assertEquals(HttpStatusCode.OK, client.get("/v1/places/search?query=" + "가".repeat(50)) { auth(uid) }.status)
        }
    }

    @Test
    fun search_without_rest_key_returns_503_not_configured() = placeTest(cfg(rest = null)) {
        startApplication()
        val r = client.get("/v1/places/search?lat=37&lng=127") { auth(createUser()) }
        assertEquals(HttpStatusCode.ServiceUnavailable, r.status)
        assertEquals("PLACE_SEARCH_NOT_CONFIGURED", Json.parseToJsonElement(r.bodyAsText()).jsonObject["error"]!!.jsonObject["code"]!!.jsonPrimitive.content)
    }

    @Test
    fun search_returns_502_when_provider_fails_without_leaking_key() {
        val fake = FakeClient { throw PlaceSearchException("kakao returned HTTP 401") }
        placeTest(cfg(fake)) {
            startApplication()
            val r = client.get("/v1/places/search?lat=37&lng=127") { auth(createUser()) }
            assertEquals(HttpStatusCode.BadGateway, r.status)
            val body = r.bodyAsText()
            assertEquals("PLACE_SEARCH_FAILED", Json.parseToJsonElement(body).jsonObject["error"]!!.jsonObject["code"]!!.jsonPrimitive.content)
            assertFalse(body.contains("rest-secret-key"))
        }
    }

    @Test
    fun map_picker_is_404_without_js_key() = placeTest(cfg(js = null)) {
        assertEquals(HttpStatusCode.NotFound, client.get("/map-picker").status)
    }

    @Test
    fun map_picker_renders_with_key_csp_and_no_auth() = placeTest(cfg()) {
        val r = client.get("/map-picker?lat=37.1&lng=127.2&q=%EA%B0%95%EB%82%A8")
        assertEquals(HttpStatusCode.OK, r.status)
        assertTrue(r.headers["Content-Type"]!!.startsWith("text/html"))
        val csp = r.headers["Content-Security-Policy"]!!
        assertTrue(csp.contains("frame-ancestors 'self'"))
        assertTrue(csp.contains("https://*.kakao.com") && csp.contains("https://*.daumcdn.net") && csp.contains("https://*.kakaocdn.net"))
        val html = r.bodyAsText()
        assertTrue(html.contains("js-public-key"))
        assertTrue(html.contains("libraries=services"))
        assertTrue(html.contains("FitlogBridge") && html.contains("fitlog.place"))
        assertTrue(html.contains("\"lat\":37.1") && html.contains("\"lng\":127.2") && html.contains("\"q\":\"강남\""))
        assertFalse(html.contains("rest-secret-key"))
        assertFalse(html.contains("__CFG__"))
    }

    @Test
    fun map_picker_escapes_query_and_ignores_bad_coordinates() = placeTest(cfg()) {
        val evil = java.net.URLEncoder.encode("</script><script>alert(1)</script>\"\\", Charsets.UTF_8)
        val html = client.get("/map-picker?lat=abc&lng=NaN&q=$evil").bodyAsText()
        assertFalse(html.contains("<script>alert(1)"))
        assertFalse(html.contains("</script><script>"))
        assertTrue(html.contains("\\u003c/script\\u003e"))
        // 잘못된 좌표는 서울시청으로
        assertTrue(html.contains("\"hasCenter\":false") && html.contains("\"lat\":37.5665"))
        val key = MapPickerPage.render("a\"</script>b", null, null, null)
        assertFalse(key.contains("a\"</script>b"))
        assertTrue(key.contains("a\\\"\\u003c/script\\u003eb"))
    }

    // ------------------------------------------------------------------ MCP

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    @Test
    fun mcp_search_gyms_returns_items_from_client() {
        val fake = FakeClient { parseKakaoResponse(kakaoBody) }
        a2Test(a2Config().copy(kakaoRestApiKey = "rest-secret-key", placeSearchClientOverride = fake)) {
            val c = plainClient()
            val conn = c.connect()
            val sid = c.mcpInit(conn.access)
            val res = c.mcpCall(conn.access, sid, "search_gyms", """{"query":"에이짐","near":{"lat":37.5,"lng":127.0},"radiusM":2000}""").result()
            assertFalse(res["isError"]!!.jsonPrimitive.boolean)
            val items = res.sc()["items"]!!.jsonArray
            assertEquals(2, items.size)
            assertEquals("KAKAO", items[0].jsonObject["provider"]!!.jsonPrimitive.content)
            assertEquals("111", items[0].jsonObject["placeId"]!!.jsonPrimitive.content)
            assertEquals(280, items[0].jsonObject["distanceM"]!!.jsonPrimitive.int)
            assertFalse(res.sc()["isEnd"]!!.jsonPrimitive.boolean)
            val req = fake.calls.single()
            assertEquals("에이짐", req.keyword); assertEquals(2000, req.radiusM); assertEquals(37.5, req.lat); assertEquals(127.0, req.lng)
            assertFalse(req.sortByDistance)
            // 읽기 도구라 쓰기 권한 없는 연결에서도 된다
            val ro = c.connect(write = false)
            val roSid = c.mcpInit(ro.access)
            assertFalse(c.mcpCall(ro.access, roSid, "search_gyms", """{"query":"에이짐"}""").result()["isError"]!!.jsonPrimitive.boolean)
        }
    }

    @Test
    fun mcp_search_gyms_without_key_is_not_configured_error() = a2Test(a2Config()) {
        val c = plainClient()
        val conn = c.connect()
        val sid = c.mcpInit(conn.access)
        val res = c.mcpCall(conn.access, sid, "search_gyms", """{"query":"헬스장"}""").result()
        assertTrue(res["isError"]!!.jsonPrimitive.boolean)
        assertEquals("PLACE_SEARCH_NOT_CONFIGURED", res.sc()["error"]!!.jsonPrimitive.content)
    }

    @Test
    fun mcp_search_gyms_reports_provider_failure_and_validates_input() {
        val fake = FakeClient { throw PlaceSearchException("boom") }
        a2Test(a2Config().copy(kakaoRestApiKey = "rest-secret-key", placeSearchClientOverride = fake)) {
            val c = plainClient()
            val conn = c.connect()
            val sid = c.mcpInit(conn.access)
            val failed = c.mcpCall(conn.access, sid, "search_gyms", """{"query":"x"}""").result()
            assertTrue(failed["isError"]!!.jsonPrimitive.boolean)
            assertEquals("PLACE_SEARCH_FAILED", failed.sc()["error"]!!.jsonPrimitive.content)
            // query 도 near 도 없으면 검증 오류
            val bad = c.mcpCall(conn.access, sid, "search_gyms", "{}").result()
            assertTrue(bad["isError"]!!.jsonPrimitive.boolean)
            assertEquals(1, fake.calls.size)
        }
    }
}
