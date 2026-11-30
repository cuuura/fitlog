package com.fitlog.ops

import com.fitlog.module
import com.fitlog.support.TestEnv
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.ApplicationTestBuilder
import io.ktor.server.testing.testApplication
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** 같은 서버에서 웹 앱 서빙(WEB_STATIC_DIR) */
class WebStaticTest {
    private val dir: File = Files.createTempDirectory("web").toFile().apply {
        File(this, "index.html").writeText("<html>INDEX</html>")
        File(this, "main.dart.js").writeText("console.log(1)")
        File(this, "sqlite3.wasm").writeBytes(byteArrayOf(0, 97, 115, 109))
        File(this, "env.js").writeText("window.FITLOG_API_BASE_URL = \"\";")
        File(this, "assets").mkdir()
        File(this, "assets/a.txt").writeText("A")
    }
    private val secret: File = File(dir.parentFile, "secret-${dir.name}.txt").apply { writeText("SECRET") }

    private fun app(staticDir: String?, block: suspend ApplicationTestBuilder.() -> Unit) = testApplication {
        application { module(TestEnv.config.copy(webStaticDir = staticDir)) }
        block()
    }

    @Test
    fun `serves index at root and spa paths`() = app(dir.path) {
        for (p in listOf("/", "/week", "/analysis/plateau", "/history?date=2026-11-30")) {
            val res = client.get(p)
            assertEquals(HttpStatusCode.OK, res.status, p)
            assertEquals("<html>INDEX</html>", res.bodyAsText(), p)
        }
        assertEquals("no-cache", client.get("/").headers[HttpHeaders.CacheControl])
    }

    @Test
    fun `serves files with types`() = app(dir.path) {
        val js = client.get("/main.dart.js")
        assertEquals("console.log(1)", js.bodyAsText())
        assertTrue(js.headers[HttpHeaders.ContentType]!!.contains("javascript"))
        assertTrue(client.get("/sqlite3.wasm").headers[HttpHeaders.ContentType]!!.startsWith("application/wasm"))
        assertEquals("A", client.get("/assets/a.txt").bodyAsText())
        assertEquals(HttpStatusCode.NotFound, client.get("/missing.js").status)
    }

    @Test
    fun `env js points api at same origin`() = app(dir.path) {
        val body = client.get("/env.js").bodyAsText()
        assertTrue(body.contains("window.location.origin"), body)
    }

    @Test
    fun `api and ops paths keep working and unknown api paths stay 404 json`() = app(dir.path) {
        assertEquals("ok", client.get("/health").bodyAsText())
        val res = client.get("/v1/nope")
        assertEquals(HttpStatusCode.NotFound, res.status)
        assertTrue(res.bodyAsText().contains("NOT_FOUND"))
        assertEquals(HttpStatusCode.Unauthorized, client.get("/v1/me").status)
        assertEquals(HttpStatusCode.NotFound, client.get("/mcp/nope").status)
    }

    @Test
    fun `path traversal is blocked`() = app(dir.path) {
        val res = client.get("/../${secret.name}")
        assertTrue(!res.bodyAsText().contains("SECRET"))
        val res2 = client.get("/%2e%2e/${secret.name}")
        assertTrue(!res2.bodyAsText().contains("SECRET"))
    }

    @Test
    fun `off when not configured`() = app(null) {
        assertEquals(HttpStatusCode.NotFound, client.get("/week").status)
    }
}
