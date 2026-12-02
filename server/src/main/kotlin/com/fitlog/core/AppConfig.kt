package com.fitlog.core

/** 빈 문자열은 설정되지 않은 것으로 본다(compose 의 `${VAR:-}` 기본값 대응) */
fun Map<String, String>.v(k: String): String? = this[k]?.takeIf { it.isNotBlank() }

/** DATABASE_URL(`postgres://user:pass@host[:port]/db[?query]`)을 JDBC 접속 정보로 푼 결과 */
internal data class ParsedDatabaseUrl(val jdbcUrl: String, val user: String?, val password: String?)

/** Render·Heroku 형식 URL 을 JDBC 로 변환한다. 형식이 맞지 않으면 null */
internal fun parseDatabaseUrl(raw: String): ParsedDatabaseUrl? {
    val m = Regex("""^postgres(?:ql)?://(?:([^:@/]*)(?::([^@/]*))?@)?([^:/?#]+)(?::(\d+))?/([^?#]+)(?:\?(.*))?$""")
        .matchEntire(raw.trim()) ?: return null
    val (user, pass, host, port, db, query) = m.destructured
    fun dec(x: String) = java.net.URLDecoder.decode(x.replace("+", "%2B"), Charsets.UTF_8)
    val jdbc = "jdbc:postgresql://$host:${port.ifEmpty { "5432" }}/$db" + if (query.isNotEmpty()) "?$query" else ""
    return ParsedDatabaseUrl(jdbc, user.takeIf { it.isNotEmpty() }?.let(::dec), pass.takeIf { it.isNotEmpty() }?.let(::dec))
}

/** 외부 주소 정규화: 공백·끝 슬래시 제거, 스킴이 없으면 https 를 붙인다(대시보드에 호스트만 적은 경우) */
internal fun normalizeBaseUrl(raw: String): String {
    val t = raw.trim().trimEnd('/')
    return if (Regex("^[a-zA-Z][a-zA-Z0-9+.-]*://").containsMatchIn(t)) t else "https://$t"
}

/**
 * WEB_ALLOWED_ORIGINS(쉼표 구분) 해석. 스킴이 없으면 https://<호스트>, 끝 슬래시 제거, 소문자.
 * 비어 있거나 null 이면 빈 목록(기능 꺼짐)
 */
internal fun parseWebOrigins(raw: String?): List<String> =
    raw?.split(',')?.map { it.trim().trimEnd('/').lowercase() }?.filter { it.isNotEmpty() }
        ?.map { if (Regex("^[a-z][a-z0-9+.-]*://").containsMatchIn(it)) it else "https://$it" }
        ?.distinct() ?: emptyList()

/** ADMIN_USERNAMES(쉼표 구분) 해석: 공백 제거·소문자·빈 값 제외 */
internal fun parseAdminUsernames(raw: String?): Set<String> =
    raw?.split(',')?.map { it.trim().lowercase() }?.filter { it.isNotEmpty() }?.toSet() ?: emptySet()

data class DbConfig(val url: String, val user: String, val password: String, val maxPool: Int = 10)

data class JwtConfig(
    val secret: String,
    val issuer: String = "fitlog",
    val audience: String = "fitlog-app",
    val accessTtlSec: Long = 15 * 60,
    val refreshTtlSec: Long = 30L * 24 * 60 * 60,
)

data class AppConfig(
    val port: Int,
    /** 바인드 주소(env HOST). 기본 모든 인터페이스 */
    val host: String = "0.0.0.0",
    val db: DbConfig,
    val jwt: JwtConfig,
    /** Google OAuth 클라이언트 ID 목록(Android/Web). ID 토큰 audience 검증에 쓴다 */
    val googleClientIds: List<String>,
    /** null 이면 auth 패키지가 googleClientIds 로 실제 검증기를 만든다. 테스트에서 가짜 주입용 */
    val googleVerifier: GoogleIdTokenVerifier? = null,
    /** null 이면 com.fitlog.engine.ProgramEngine. 테스트에서 가짜 엔진 주입용 */
    val calculator: com.fitlog.engine.ProgramCalculator? = null,
    /** 외부에서 보이는 서버 주소(끝 슬래시 없음). MCP 리소스 URL·OAuth 메타데이터·리다이렉트에 쓴다 */
    val publicBaseUrl: String = "http://localhost:8080",
    /** MCP 로그인 페이지용 Google 웹 OAuth 클라이언트(인가 코드 흐름) */
    val googleWebClientId: String? = null,
    val googleWebClientSecret: String? = null,
    /** null 이면 oauth 패키지의 실제 구현(Google 토큰 엔드포인트). 테스트에서 가짜 주입용 */
    val googleCodeExchanger: GoogleCodeExchanger? = null,
    /** null 이면 com.fitlog.importing.ImportPipeline. 테스트에서 가짜 주입용 */
    val importerOverride: com.fitlog.importing.Importer? = null,
    // ---------------------------------------------------------------- v1.0
    /** 호출 제한(contracts/v1.0/security.md). 테스트 기본은 꺼짐 */
    val rateLimits: RateLimitConfig = RateLimitConfig(),
    /** true 일 때만 X-Forwarded-For 를 믿는다(리버스 프록시 뒤) */
    val trustProxy: Boolean = false,
    val integrity: IntegrityConfig = IntegrityConfig(),
    /** null 이면 security 패키지의 실제 Google decodeIntegrityToken 구현. 테스트에서 가짜 주입용 */
    val integrityVerifierOverride: com.fitlog.security.IntegrityVerifier? = null,
    /** 공개 페이지(/privacy, /account-deletion) 값 */
    val site: SiteConfig = SiteConfig(),
    /** 요청 본문 최대 바이트(Content-Length 기준) */
    val maxBodyBytes: Long = 5L * 1024 * 1024,
    /** 테스트용 아이디·비밀번호 로그인(contracts/v1.0/auth-password.md). 기본 꺼짐 */
    val passwordLogin: PasswordLoginConfig = PasswordLoginConfig(),
    /** /health/mcp-trace 노출 여부(env MCP_TRACE). null 이면 비밀번호 로그인이 켜진 테스트 서버에서만 켠다 */
    val mcpTrace: Boolean? = null,
    /** null 이면 oauth 패키지의 실제 구현(JDK HttpClient, SSRF 방어 포함). 테스트에서 가짜 주입용 */
    val cimdFetcher: ClientMetadataFetcher? = null,
    /** 자기 자신을 주기적으로 호출할 공개 주소(끝 슬래시 없음). null 이면 끈다. Render 무료 플랜의 15분 유휴 잠들기 방지용 */
    val selfPingUrl: String? = null,
    /** 자기 호출 간격(초). 최소 60 */
    val selfPingIntervalSec: Long = 600,
    /** 웹 앱(Flutter web)이 브라우저에서 /v1 하위 경로를 호출할 수 있게 허용할 Origin 목록(scheme://host[:port], 소문자). 비어 있으면 기능 꺼짐 */
    val webAllowedOrigins: List<String> = emptyList(),
    /** 웹 앱 빌드 결과물 폴더. 있으면 같은 서버가 / 에서 웹을 서빙한다(ops/WebStatic.kt). null 이면 끔 */
    val webStaticDir: String? = null,
    /** 관리자 아이디(비밀번호 계정) 또는 Google 이메일, 소문자(env ADMIN_USERNAMES, contracts/v1.5/account-admin.md) */
    val adminUsernames: Set<String> = emptySet(),
    /** v2.0: false 면 트레이너 기능은 관리자만 켠다(env TRAINER_SELF_ENABLE, 기본 true) */
    val trainerSelfEnable: Boolean = true,
    /** 카카오 로컬 API REST 키(env KAKAO_REST_API_KEY, 비밀). 없으면 장소 검색 꺼짐 */
    val kakaoRestApiKey: String? = null,
    /** 카카오 지도 JS 키(env KAKAO_JS_KEY, 공개 키). 없으면 /map-picker 가 404 */
    val kakaoJsKey: String? = null,
    /** null 이면 place 패키지의 카카오 구현. 테스트에서 가짜 주입용 */
    val placeSearchClientOverride: com.fitlog.place.PlaceSearchClient? = null,
) {
    /** Google ID 토큰 audience: GOOGLE_CLIENT_IDS ∪ GOOGLE_WEB_CLIENT_ID (공백 제거·중복 제거) */
    val googleAudience: List<String>
        get() = (googleClientIds + listOfNotNull(googleWebClientId)).map { it.trim() }.filter { it.isNotEmpty() }.distinct()

    /** 앱(serverClientId)·웹(GIS clientId)이 쓸 공개용 클라이언트 ID */
    val googlePublicClientId: String?
        get() = googleWebClientId?.trim()?.takeIf { it.isNotEmpty() } ?: googleClientIds.map { it.trim() }.firstOrNull { it.isNotEmpty() }

    /** /mcp 요청 추적 기록을 쌓고 /health/mcp-trace 로 보여줄지 */
    val mcpTraceEnabled: Boolean get() = mcpTrace ?: passwordLogin.enabled

    val engine: com.fitlog.engine.ProgramCalculator get() = calculator ?: com.fitlog.engine.ProgramEngine
    /** 장소 검색 클라이언트. REST 키가 없으면 null(꺼짐) */
    val placeSearchClient: com.fitlog.place.PlaceSearchClient? by lazy {
        kakaoRestApiKey?.takeIf { it.isNotBlank() }?.let { placeSearchClientOverride ?: com.fitlog.place.KakaoPlaceSearchClient(it) }
    }

    val importer: com.fitlog.importing.Importer get() = importerOverride ?: com.fitlog.importing.ImportPipeline

    companion object {
        /** DB_URL 이 있으면 그대로, 없고 DATABASE_URL 이 있으면 파싱한다. DB_USER/DB_PASSWORD 가 우선 */
        private fun dbFromEnv(env: Map<String, String>): DbConfig {
            val parsed = if (env.v("DB_URL") == null) env.v("DATABASE_URL")?.let {
                parseDatabaseUrl(it) ?: error("DATABASE_URL must look like postgres://user:pass@host[:port]/db")
            } else null
            return DbConfig(
                url = env.v("DB_URL") ?: parsed?.jdbcUrl ?: "jdbc:postgresql://localhost:5432/fitlog",
                user = env.v("DB_USER") ?: parsed?.user ?: "fitlog",
                password = env.v("DB_PASSWORD") ?: parsed?.password ?: "fitlog",
                maxPool = env.v("DB_MAX_POOL")?.toInt() ?: 10,
            )
        }

        fun fromEnv(env: Map<String, String> = System.getenv()): AppConfig = AppConfig(
            port = env.v("PORT")?.toInt() ?: 8080,
            host = env.v("HOST") ?: "0.0.0.0",
            db = dbFromEnv(env),
            jwt = JwtConfig(secret = env.v("JWT_SECRET") ?: error("JWT_SECRET is required")),
            googleClientIds = env.v("GOOGLE_CLIENT_IDS")?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() }
                ?: emptyList(),
            publicBaseUrl = normalizeBaseUrl(env.v("PUBLIC_BASE_URL") ?: env.v("RENDER_EXTERNAL_URL") ?: "http://localhost:8080"),
            googleWebClientId = env.v("GOOGLE_WEB_CLIENT_ID"),
            googleWebClientSecret = env.v("GOOGLE_WEB_CLIENT_SECRET"),
            rateLimits = RateLimitConfig.fromEnv(env),
            trustProxy = env.v("TRUST_PROXY")?.toBoolean() ?: false,
            integrity = IntegrityConfig.fromEnv(env),
            site = SiteConfig(
                contactEmail = env.v("CONTACT_EMAIL") ?: "privacy@example.invalid",
                effectiveDate = env.v("POLICY_EFFECTIVE_DATE") ?: "2026-12-01",
                backupRetentionDays = env.v("BACKUP_RETENTION_DAYS")?.toInt() ?: 30,
            ),
            maxBodyBytes = env.v("MAX_BODY_BYTES")?.toLong() ?: (5L * 1024 * 1024),
            passwordLogin = PasswordLoginConfig(
                enabled = env.v("PASSWORD_LOGIN_ENABLED")?.toBoolean() ?: false,
                signupCode = env.v("PASSWORD_SIGNUP_CODE"),
            ),
            mcpTrace = env.v("MCP_TRACE")?.toBoolean(),
            selfPingUrl = if (env.v("SELF_PING_ENABLED") == "false") null
            else (env.v("SELF_PING_URL") ?: env.v("RENDER_EXTERNAL_URL"))?.let(::normalizeBaseUrl),
            selfPingIntervalSec = (env.v("SELF_PING_INTERVAL_SEC")?.toLong() ?: 600L).coerceAtLeast(60L),
            webAllowedOrigins = parseWebOrigins(env.v("WEB_ALLOWED_ORIGINS")),
            webStaticDir = env.v("WEB_STATIC_DIR"),
            adminUsernames = parseAdminUsernames(env.v("ADMIN_USERNAMES")),
            trainerSelfEnable = env.v("TRAINER_SELF_ENABLE")?.toBoolean() ?: true,
            kakaoRestApiKey = env.v("KAKAO_REST_API_KEY"),
            kakaoJsKey = env.v("KAKAO_JS_KEY"),
        ).also { require(it.jwt.secret.length >= 32) { "JWT_SECRET must be at least 32 characters" } }
    }
}

/** contracts/v1.0/security.md 호출 제한. enabled=false 면 설치하지 않는다 */
data class RateLimitConfig(
    val enabled: Boolean = false,
    val authPerMinute: Int = 20,
    val apiPerMinute: Int = 300,
    val exportPer10Minutes: Int = 5,
    val mcpPerMinute: Int = 120,
) {
    companion object {
        fun fromEnv(env: Map<String, String>) = RateLimitConfig(
            enabled = env.v("RATE_LIMIT_ENABLED")?.toBoolean() ?: true,
            authPerMinute = env.v("RATE_LIMIT_AUTH_PER_MIN")?.toInt() ?: 20,
            apiPerMinute = env.v("RATE_LIMIT_API_PER_MIN")?.toInt() ?: 300,
            exportPer10Minutes = env.v("RATE_LIMIT_EXPORT_PER_10MIN")?.toInt() ?: 5,
            mcpPerMinute = env.v("RATE_LIMIT_MCP_PER_MIN")?.toInt() ?: 120,
        )
    }
}

enum class IntegrityMode { OFF, REPORT, ENFORCE }

data class IntegrityConfig(
    val mode: IntegrityMode = IntegrityMode.OFF,
    /** 허용 패키지 이름 */
    val packageNames: List<String> = listOf("com.fitlog.fitlog"),
    /** 서비스 계정 JSON 파일 경로(decodeIntegrityToken 호출용) */
    val credentialsPath: String? = null,
    /** 서비스 계정 JSON 내용(파일 마운트 없이 env 로 주입). 있으면 credentialsPath 보다 우선 */
    val credentialsJson: String? = null,
    /** 토큰 발급 시각 허용 오차 */
    val maxAgeSec: Long = 600,
) {
    companion object {
        fun fromEnv(env: Map<String, String>) = IntegrityConfig(
            mode = env.v("INTEGRITY_MODE")?.let { IntegrityMode.valueOf(it.uppercase()) } ?: IntegrityMode.OFF,
            packageNames = env.v("INTEGRITY_PACKAGE_NAMES")?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() }
                ?: listOf("com.fitlog.fitlog"),
            credentialsPath = env.v("PLAY_INTEGRITY_CREDENTIALS"),
            credentialsJson = env.v("PLAY_INTEGRITY_CREDENTIALS_JSON"),
        )
    }
}

data class SiteConfig(
    val contactEmail: String = "privacy@example.invalid",
    val effectiveDate: String = "2026-12-01",
    val backupRetentionDays: Int = 30,
)

/** 테스트용 아이디·비밀번호 로그인. signupCode 가 없으면 가입은 막히고 로그인만 된다 */
data class PasswordLoginConfig(
    val enabled: Boolean = false,
    val signupCode: String? = null,
)
