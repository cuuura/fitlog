package com.fitlog.ops

import com.fitlog.core.AppConfig
import com.fitlog.core.RateLimitConfig
import com.fitlog.core.parseWebOrigins
import com.fitlog.module
import com.fitlog.support.TestEnv
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.options
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.ApplicationTestBuilder
import io.ktor.server.testing.testApplication
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** 웹 앱 CORS(WEB_ALLOWED_ORIGINS) */
class WebCorsTest {
    private val web = "https://fitlog-web.onrender.com"

    private fun app(origins: List<String>, rate: Boolean = false, block: suspend ApplicationTestBuilder.() -> Unit) = testApplication {
        application {
            module(TestEnv.config.copy(webAllowedOrigins = origins, rateLimits = RateLimitConfig(enabled = rate, authPerMinute = 1, apiPerMinute = 1)))
        }
        block()
    }

    private suspend fun ApplicationTestBuilder.preflight(path: String, origin: String, reqHeaders: String? = "authorization,content-type") =
        client.options(path) {
            header(HttpHeaders.Origin, origin)
            header("Access-Control-Request-Method", "POST")
            if (reqHeaders != null) header("Access-Control-Request-Headers", reqHeaders)
        }

    @Test
    fun `preflight on api path answers 204 before auth`() = app(listOf(web)) {
        val res = preflight("/v1/sessions", web)
        assertEquals(HttpStatusCode.NoContent, res.status)
        assertEquals(web, res.headers["Access-Control-Allow-Origin"])
        assertEquals("Origin", res.headers[HttpHeaders.Vary])
        assertEquals("GET, POST, PUT, PATCH, DELETE, OPTIONS", res.headers["Access-Control-Allow-Methods"])
        assertEquals("authorization,content-type", res.headers["Access-Control-Allow-Headers"])
        assertEquals("86400", res.headers["Access-Control-Max-Age"])
        assertNull(res.headers["Access-Control-Allow-Credentials"])
    }

    @Test
    fun `preflight on auth path and fallback allow headers`() = app(listOf(web)) {
        val res = preflight("/v1/auth/google", web, reqHeaders = null)
        assertEquals(HttpStatusCode.NoContent, res.status)
        assertEquals("Authorization, Content-Type, Accept, X-Integrity-Token", res.headers["Access-Control-Allow-Headers"])
    }

    @Test
    fun `preflight is not blocked by rate limit`() = app(listOf(web), rate = true) {
        repeat(5) { assertEquals(HttpStatusCode.NoContent, preflight("/v1/auth/google", web).status) }
    }

    @Test
    fun `actual request gets allow origin and expose headers even when unauthorized`() = app(listOf(web)) {
        val res = client.get("/v1/sessions") { header(HttpHeaders.Origin, web) }
        assertEquals(HttpStatusCode.Unauthorized, res.status)
        assertEquals(web, res.headers["Access-Control-Allow-Origin"])
        assertEquals("Origin", res.headers[HttpHeaders.Vary])
        assertEquals("Retry-After, X-Request-Id", res.headers["Access-Control-Expose-Headers"])
    }

    @Test
    fun `other origin gets no cors headers`() = app(listOf(web)) {
        val res = preflight("/v1/sessions", "https://evil.example.com")
        assertNull(res.headers["Access-Control-Allow-Origin"])
        assertNull(res.headers["Access-Control-Allow-Methods"])
        val res2 = preflight("/v1/sessions", "http://fitlog-web.onrender.com")
        assertNull(res2.headers["Access-Control-Allow-Origin"])
    }

    @Test
    fun `non api path gets no web cors`() = app(listOf(web)) {
        val res = client.get("/health") { header(HttpHeaders.Origin, web) }
        assertNull(res.headers["Access-Control-Allow-Origin"])
    }

    @Test
    fun `feature off when origins empty`() = app(emptyList()) {
        val res = client.get("/v1/sessions") { header(HttpHeaders.Origin, web) }
        assertNull(res.headers["Access-Control-Allow-Origin"])
    }

    @Test
    fun `mcp cors stays wildcard`() = app(listOf(web)) {
        val res = client.options("/mcp") { header(HttpHeaders.Origin, web) }
        assertEquals(HttpStatusCode.NoContent, res.status)
        assertEquals("*", res.headers["Access-Control-Allow-Origin"])
        assertEquals("GET, POST, DELETE, OPTIONS", res.headers["Access-Control-Allow-Methods"])
    }

    @Test
    fun `parse origins adds https and trims`() {
        assertEquals(emptyList(), parseWebOrigins(null))
        assertEquals(
            listOf("https://a.onrender.com", "http://localhost:8081"),
            parseWebOrigins(" a.onrender.com/ , http://localhost:8081, ,A.onrender.com"),
        )
        val env = mapOf("JWT_SECRET" to "x".repeat(32), "WEB_ALLOWED_ORIGINS" to "")
        assertEquals(emptyList(), AppConfig.fromEnv(env).webAllowedOrigins)
        assertEquals(listOf("https://w.example"), AppConfig.fromEnv(env + ("WEB_ALLOWED_ORIGINS" to "w.example")).webAllowedOrigins)
    }
}
