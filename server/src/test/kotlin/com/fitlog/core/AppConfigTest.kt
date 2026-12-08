package com.fitlog.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AppConfigTest {
    private val base = mapOf("JWT_SECRET" to "x".repeat(40))

    @Test
    fun blankValuesBehaveLikeUnset() {
        val cfg = AppConfig.fromEnv(
            base + mapOf(
                "PORT" to "", "HOST" to " ", "DB_URL" to "", "GOOGLE_CLIENT_IDS" to "",
                "GOOGLE_WEB_CLIENT_ID" to "", "PUBLIC_BASE_URL" to "", "CONTACT_EMAIL" to "",
                "BACKUP_RETENTION_DAYS" to "", "INTEGRITY_MODE" to "", "INTEGRITY_PACKAGE_NAMES" to "",
                "PLAY_INTEGRITY_CREDENTIALS" to "", "PLAY_INTEGRITY_CREDENTIALS_JSON" to "",
                "RATE_LIMIT_AUTH_PER_MIN" to "", "TRUST_PROXY" to "", "MAX_BODY_BYTES" to "",
            ),
        )
        assertEquals(8080, cfg.port)
        assertEquals("0.0.0.0", cfg.host)
        assertEquals("jdbc:postgresql://localhost:5432/fitlog", cfg.db.url)
        assertEquals(emptyList(), cfg.googleClientIds)
        assertNull(cfg.googleWebClientId)
        assertEquals("http://localhost:8080", cfg.publicBaseUrl)
        assertEquals(30, cfg.site.backupRetentionDays)
        assertEquals(IntegrityMode.OFF, cfg.integrity.mode)
        assertEquals(listOf("com.fitlog.fitlog"), cfg.integrity.packageNames)
        assertNull(cfg.integrity.credentialsPath)
        assertNull(cfg.integrity.credentialsJson)
        assertEquals(20, cfg.rateLimits.authPerMinute)
        assertEquals(false, cfg.trustProxy)
        assertEquals(5L * 1024 * 1024, cfg.maxBodyBytes)
    }

    @Test
    fun webClientIdAloneIsAudienceAndPublicId() {
        val cfg = AppConfig.fromEnv(base + mapOf("GOOGLE_WEB_CLIENT_ID" to " web.apps "))
        assertEquals(listOf("web.apps"), cfg.googleAudience)
        assertEquals("web.apps", cfg.googlePublicClientId)
    }

    @Test
    fun noGoogleSettingsMeansEmptyAudience() {
        val cfg = AppConfig.fromEnv(base)
        assertEquals(emptyList(), cfg.googleAudience)
        assertNull(cfg.googlePublicClientId)
    }

    @Test
    fun audienceIsDeduplicatedUnion() {
        val cfg = AppConfig.fromEnv(base + mapOf("GOOGLE_CLIENT_IDS" to "a, web ,b", "GOOGLE_WEB_CLIENT_ID" to "web"))
        assertEquals(listOf("a", "web", "b"), cfg.googleAudience)
        assertEquals("web", cfg.googlePublicClientId)
        val onlyIds = AppConfig.fromEnv(base + mapOf("GOOGLE_CLIENT_IDS" to "a,b"))
        assertEquals("a", onlyIds.googlePublicClientId)
    }

    @Test
    fun hostPortAndCredentialsJsonAreRead() {
        val cfg = AppConfig.fromEnv(
            base + mapOf("HOST" to "127.0.0.1", "PORT" to "9090", "PLAY_INTEGRITY_CREDENTIALS_JSON" to "{\"a\":1}"),
        )
        assertEquals("127.0.0.1", cfg.host)
        assertEquals(9090, cfg.port)
        assertEquals("{\"a\":1}", cfg.integrity.credentialsJson)
    }

    @Test
    fun parseDatabaseUrlHandlesRenderStyleUrls() {
        val p = parseDatabaseUrl("postgresql://u%40x:p%2Fw%3Ad@dpg-abc.singapore-postgres.render.com/fitlog?sslmode=require")!!
        assertEquals("jdbc:postgresql://dpg-abc.singapore-postgres.render.com:5432/fitlog?sslmode=require", p.jdbcUrl)
        assertEquals("u@x", p.user)
        assertEquals("p/w:d", p.password)
        val q = parseDatabaseUrl("postgres://fitlog:secret@db:6543/app")!!
        assertEquals("jdbc:postgresql://db:6543/app", q.jdbcUrl)
        assertEquals("secret", q.password)
        assertNull(parseDatabaseUrl("mysql://a:b@h/db"))
        assertNull(parseDatabaseUrl("not a url"))
    }

    @Test
    fun parseDatabaseUrlHandlesSupabaseSessionPoolerUrl() {
        val p = parseDatabaseUrl(
            "postgresql://postgres.abcdefgh:p%40ss@aws-0-ap-southeast-1.pooler.supabase.com:5432/postgres?sslmode=require",
        )!!
        assertEquals("jdbc:postgresql://aws-0-ap-southeast-1.pooler.supabase.com:5432/postgres?sslmode=require", p.jdbcUrl)
        assertEquals("postgres.abcdefgh", p.user)
        assertEquals("p@ss", p.password)
        val cfg = AppConfig.fromEnv(
            base + mapOf("DATABASE_URL" to "postgresql://postgres.abcdefgh:p%40ss@aws-0-ap-southeast-1.pooler.supabase.com:5432/postgres?sslmode=require"),
        )
        assertEquals("postgres.abcdefgh", cfg.db.user)
        assertEquals("p@ss", cfg.db.password)
    }

    @Test
    fun databaseUrlIsUsedOnlyWithoutDbUrl() {
        val du = "postgres://ru:rp@host1/rdb"
        val a = AppConfig.fromEnv(base + mapOf("DATABASE_URL" to du))
        assertEquals(DbConfig("jdbc:postgresql://host1:5432/rdb", "ru", "rp"), a.db)
        val b = AppConfig.fromEnv(base + mapOf("DATABASE_URL" to du, "DB_USER" to "o", "DB_PASSWORD" to "op"))
        assertEquals("o", b.db.user)
        assertEquals("op", b.db.password)
        assertEquals("jdbc:postgresql://host1:5432/rdb", b.db.url)
        val c = AppConfig.fromEnv(base + mapOf("DATABASE_URL" to du, "DB_URL" to "jdbc:postgresql://x:1/y"))
        assertEquals(DbConfig("jdbc:postgresql://x:1/y", "fitlog", "fitlog"), c.db)
    }

    @Test
    fun publicBaseUrlFallsBackToRenderExternalUrl() {
        assertEquals("https://r.onrender.com", AppConfig.fromEnv(base + mapOf("RENDER_EXTERNAL_URL" to "https://r.onrender.com/")).publicBaseUrl)
        assertEquals(
            "https://mine.example",
            AppConfig.fromEnv(base + mapOf("PUBLIC_BASE_URL" to "https://mine.example", "RENDER_EXTERNAL_URL" to "https://r.onrender.com")).publicBaseUrl,
        )
    }

    @Test
    fun publicBaseUrlIsNormalizedAndRenderFallbackWorks() {
        assertEquals("https://fitlog.onrender.com", AppConfig.fromEnv(base + ("PUBLIC_BASE_URL" to "fitlog.onrender.com/")).publicBaseUrl)
        assertEquals("https://a.test", AppConfig.fromEnv(base + ("PUBLIC_BASE_URL" to " https://a.test/ ")).publicBaseUrl)
        assertEquals("https://r.onrender.com", AppConfig.fromEnv(base + ("RENDER_EXTERNAL_URL" to "https://r.onrender.com")).publicBaseUrl)
        // PUBLIC_BASE_URL 이 RENDER_EXTERNAL_URL 보다 우선
        assertEquals(
            "https://mine.test",
            AppConfig.fromEnv(base + mapOf("PUBLIC_BASE_URL" to "https://mine.test", "RENDER_EXTERNAL_URL" to "https://r.onrender.com")).publicBaseUrl,
        )
    }

    @Test
    fun dbPoolSizeIsConfigurableAndPoolWaitsForSlowDatabase() {
        assertEquals(5, AppConfig.fromEnv(base + ("DB_MAX_POOL" to "5")).db.maxPool)
        assertEquals(10, AppConfig.fromEnv(base).db.maxPool)
        val hc = hikariConfig(DbConfig("jdbc:postgresql://h/db", "u", "p", maxPool = 5))
        // 부팅 때 DB 가 아직 안 깨어났어도 바로 죽지 않는다
        assertEquals(60_000, hc.initializationFailTimeout)
        assertEquals(2, hc.minimumIdle)
        assertEquals(120_000, hc.keepaliveTime)
        // 끊긴 연결의 트랜잭션이 사용자 잠금을 오래 쥐지 못하게
        assertTrue(hc.connectionInitSql!!.contains("idle_in_transaction_session_timeout"))
        assertTrue(hc.connectionInitSql!!.contains("lock_timeout"))
        assertEquals("300", hc.dataSourceProperties.getProperty("socketTimeout"))
    }

    @Test
    fun selfPingUsesRenderUrlAndNormalizes() {
        assertEquals("https://x.onrender.com", AppConfig.fromEnv(base + mapOf("RENDER_EXTERNAL_URL" to "https://x.onrender.com/")).selfPingUrl)
        assertEquals("https://x.onrender.com", AppConfig.fromEnv(base + mapOf("RENDER_EXTERNAL_URL" to "x.onrender.com")).selfPingUrl)
    }

    @Test
    fun selfPingCanBeDisabledOrOverridden() {
        val render = base + mapOf("RENDER_EXTERNAL_URL" to "https://x.onrender.com")
        assertNull(AppConfig.fromEnv(render + mapOf("SELF_PING_ENABLED" to "false")).selfPingUrl)
        assertEquals("https://y.example.com", AppConfig.fromEnv(render + mapOf("SELF_PING_URL" to "https://y.example.com")).selfPingUrl)
    }

    @Test
    fun selfPingOffByDefaultAndIntervalHasFloor() {
        val none = AppConfig.fromEnv(base)
        assertNull(none.selfPingUrl)
        assertEquals(600L, none.selfPingIntervalSec)
        assertEquals(60L, AppConfig.fromEnv(base + mapOf("SELF_PING_INTERVAL_SEC" to "5")).selfPingIntervalSec)
        assertEquals(300L, AppConfig.fromEnv(base + mapOf("SELF_PING_INTERVAL_SEC" to "300")).selfPingIntervalSec)
    }

    @Test
    fun adminUsernamesAreTrimmedAndLowercased() {
        assertEquals(emptySet(), AppConfig.fromEnv(base).adminUsernames)
        assertEquals(emptySet(), AppConfig.fromEnv(base + mapOf("ADMIN_USERNAMES" to " ")).adminUsernames)
        assertEquals(
            setOf("jaesung", "me@example.com"),
            AppConfig.fromEnv(base + mapOf("ADMIN_USERNAMES" to " JaeSung , ,Me@Example.com")).adminUsernames,
        )
    }
}
