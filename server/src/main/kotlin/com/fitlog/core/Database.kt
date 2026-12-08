package com.fitlog.core

import com.zaxxer.hikari.HikariConfig
import com.zaxxer.hikari.HikariDataSource
import kotlinx.coroutines.Dispatchers
import org.flywaydb.core.Flyway
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.transactions.experimental.newSuspendedTransaction
import javax.sql.DataSource
import org.jetbrains.exposed.sql.Database as ExposedDb

/**
 * 커넥션 풀 설정. 무료 호스팅에서는 DB 가 앱과 같이(또는 조금 늦게) 깨어나므로 부팅 시 DB 가 아직 준비 안 됐어도
 * 바로 죽지 않고 최대 60초 기다린다(initializationFailTimeout). 유휴 연결은 프록시가 끊을 수 있어 keepalive 로 살린다.
 */
internal fun hikariConfig(cfg: DbConfig) = HikariConfig().apply {
    jdbcUrl = cfg.url
    username = cfg.user
    password = cfg.password
    maximumPoolSize = cfg.maxPool
    minimumIdle = minOf(2, cfg.maxPool)
    isAutoCommit = false
    transactionIsolation = "TRANSACTION_READ_COMMITTED"
    connectionTimeout = 20_000
    initializationFailTimeout = 60_000
    keepaliveTime = 120_000
    maxLifetime = 25 * 60_000L
    // 외부 DB(Supabase 풀러 등)로 가는 연결이 중간에 끊기면 트랜잭션이 사용자 잠금(lockUser)을 쥔 채 남아
    // 같은 사용자의 다른 요청이 끝없이 기다릴 수 있다. 오래 쥔 트랜잭션은 DB 가 끊고, 잠금 대기에도 한도를 둔다.
    connectionInitSql = "SET idle_in_transaction_session_timeout = '60s'; SET lock_timeout = '30s'"
    addDataSourceProperty("tcpKeepAlive", "true")
    addDataSourceProperty("socketTimeout", "300") // 초. 응답 없는 연결을 5분 뒤 포기
}

object Database {
    private var ds: HikariDataSource? = null

    val dataSource: DataSource get() = ds ?: error("Database not initialised")

    @Synchronized
    fun init(cfg: DbConfig) {
        if (ds != null) return
        val pool = HikariDataSource(hikariConfig(cfg))
        Flyway.configure().dataSource(pool).locations("classpath:db/migration")
            // 스레드마다 번호를 먼저 잡아 두므로(V8·V9 예약, V10 먼저 반영) 늦게 들어온 낮은 번호도 적용한다
            .outOfOrder(true).load().migrate()
        ExposedDb.connect(pool)
        ds = pool
    }

    /** 서버 종료 시 커넥션 풀을 닫는다(main 에서 ApplicationStopped 에 연결). 다시 init 하면 새 풀을 만든다 */
    @Synchronized
    fun close() {
        ds?.close()
        ds = null
    }
}

/** 모든 DB 접근은 이 함수로 한다 */
suspend fun <T> dbQuery(block: suspend Transaction.() -> T): T =
    newSuspendedTransaction(Dispatchers.IO) { block() }
