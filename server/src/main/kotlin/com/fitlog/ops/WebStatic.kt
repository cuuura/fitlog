package com.fitlog.ops

import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.http.content.LocalFileContent
import io.ktor.http.defaultForFileExtension
import io.ktor.server.response.header
import io.ktor.server.response.respond
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.request.path
import java.io.File

/**
 * 같은 서버에서 웹 앱(Flutter web 빌드 결과물)을 서빙한다. WEB_STATIC_DIR 가 있을 때만 켜진다(Render 테스트 서버, 2026-11-30 사용자 결정).
 * - API·MCP·OAuth·운영 경로는 건드리지 않는다(그 접두사로 시작하는 모르는 경로는 지금처럼 404).
 * - 파일이 있으면 그 파일, 확장자 없는 경로(앱 화면 주소)는 index.html (SPA).
 * - /env.js 는 동적으로 만들어 API 주소를 같은 출처로 맞춘다(서버 주소가 바뀌어도 웹을 다시 빌드할 필요 없음, CORS 불필요).
 */
fun Route.webStaticRoutes(dir: File) {
    val root = dir.canonicalFile
    get("/env.js") {
        call.response.header(HttpHeaders.CacheControl, "no-cache")
        call.respondText(
            "// 같은 서버가 웹과 API 를 함께 서빙한다\nwindow.FITLOG_API_BASE_URL = window.location.origin;\n",
            ContentType.parse("application/javascript"),
        )
    }
    get("/") { serveWeb(root, "") }
    get("/{path...}") { serveWeb(root, call.request.path().removePrefix("/")) }
}

private val reservedPrefixes = listOf("v1", "mcp", "oauth", ".well-known", "health", "privacy", "account-deletion")
private val noCacheFiles = setOf("index.html", "flutter_bootstrap.js", "flutter_service_worker.js", "version.json", "manifest.json")

internal fun isReservedWebPath(rel: String): Boolean =
    reservedPrefixes.any { rel == it || rel.startsWith("$it/") || rel.startsWith("$it.") }

private suspend fun io.ktor.server.routing.RoutingContext.serveWeb(root: File, rel: String) {
    if (isReservedWebPath(rel)) return call.respond(HttpStatusCode.NotFound)
    val target = if (rel.isEmpty()) File(root, "index.html") else File(root, rel).canonicalFile
    // 디렉터리 밖으로 나가는 경로(../) 차단
    if (!target.path.startsWith(root.path + File.separator) && target != File(root, "index.html").canonicalFile) {
        return call.respond(HttpStatusCode.NotFound)
    }
    val file = when {
        target.isFile -> target
        // 확장자 없는 마지막 조각 = 앱 화면 주소(/week, /analysis/plateau 등) → index.html
        !rel.substringAfterLast('/').contains('.') -> File(root, "index.html")
        else -> return call.respond(HttpStatusCode.NotFound)
    }
    if (!file.isFile) return call.respond(HttpStatusCode.NotFound)
    val cache = if (file.name in noCacheFiles) "no-cache" else "public, max-age=3600"
    call.response.header(HttpHeaders.CacheControl, cache)
    val type = when (file.extension) {
        "wasm" -> ContentType.parse("application/wasm")
        "mjs" -> ContentType.parse("text/javascript")
        else -> ContentType.defaultForFileExtension(file.extension)
    }
    call.respond(LocalFileContent(file, type))
}
