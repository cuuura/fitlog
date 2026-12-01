package com.fitlog.core

import org.jetbrains.exposed.sql.selectAll
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * 사용자 비활성 여부 캐시(contracts/v1.5/account-admin.md). 액세스 토큰 검증마다 DB 를 치지 않도록
 * 최대 [TTL_MS] 동안 기억하고, 비활성·재활성화·삭제 때 [invalidate] 로 즉시 비운다.
 * 없는 사용자는 활성으로 본다(기존 동작 유지: 삭제된 사용자는 각 핸들러가 처리).
 */
object UserStatus {
    const val TTL_MS = 30_000L
    private const val MAX_ENTRIES = 10_000

    private class Entry(val disabled: Boolean, val at: Long)

    private val cache = ConcurrentHashMap<UUID, Entry>()

    suspend fun isDisabled(userId: UUID, now: Long = System.currentTimeMillis()): Boolean {
        cache[userId]?.let { if (now - it.at < TTL_MS) return it.disabled }
        val disabled = dbQuery {
            AppUsers.selectAll().where { AppUsers.id eq userId }.singleOrNull()?.get(AppUsers.disabledAt) != null
        }
        if (cache.size >= MAX_ENTRIES) cache.clear()
        cache[userId] = Entry(disabled, now)
        return disabled
    }

    fun invalidate(userId: UUID) {
        cache.remove(userId)
    }
}
