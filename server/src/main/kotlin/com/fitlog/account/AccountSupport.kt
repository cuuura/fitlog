package com.fitlog.account

import com.fitlog.core.AiConnections
import com.fitlog.core.AppConfig
import com.fitlog.core.AppUsers
import com.fitlog.core.OAuthAuthCodes
import com.fitlog.core.OAuthTokens
import com.fitlog.core.PasswordCredentials
import com.fitlog.core.RefreshTokens
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.lockUser
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.deleteWhere
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inSubQuery
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

/**
 * 관리자 여부(contracts/v1.5/account-admin.md): DB role = ADMIN 이거나,
 * 비밀번호 계정이면 아이디, Google 계정이면 이메일이 ADMIN_USERNAMES 에 있다. 요청마다 판단한다.
 */
internal fun isEnvAdmin(config: AppConfig, username: String?, email: String): Boolean =
    config.adminUsernames.isNotEmpty() &&
        (if (username != null) username.lowercase() else email.trim().lowercase()) in config.adminUsernames

internal fun isAdminAccount(config: AppConfig, role: String, username: String?, email: String): Boolean =
    role == "ADMIN" || isEnvAdmin(config, username, email)

/** 그 사용자가 관리자인지(DB role·ADMIN_USERNAMES). 없는 사용자는 false */
internal fun Transaction.isAdminUser(config: AppConfig, uid: UUID): Boolean {
    val u = AppUsers.selectAll().where { AppUsers.id eq uid }.singleOrNull() ?: return false
    val username = PasswordCredentials.selectAll().where { PasswordCredentials.userId eq uid }.singleOrNull()?.get(PasswordCredentials.username)
    return isAdminAccount(config, u[AppUsers.role], username, u[AppUsers.email])
}

/** 사용자와 모든 데이터를 지운다(DELETE /v1/me 와 관리자 삭제가 함께 쓴다). 트랜잭션 안에서 호출 */
internal fun Transaction.deleteUserAndData(uid: UUID) {
    lockUser(uid)
    // session_exercise.exercise_id -> exercise 는 CASCADE 가 아니라서 user 삭제 시 cascade 순서에 따라
    // FK 위반이 날 수 있다. 세션(→종목·세트 cascade)을 먼저 지워 순서를 고정한다.
    WorkoutSessions.deleteWhere { userId eq uid }
    AppUsers.deleteWhere { id eq uid } // ON DELETE CASCADE 로 모든 데이터 삭제
}

/**
 * 그 사용자의 살아 있는 리프레시 토큰을 모두 폐기. 만료 시각도 지금으로 당겨, /v1/auth/refresh 의
 * "회전 직후 재시도" 유예(REFRESH_REUSE_GRACE_SEC)로 되살아나지 않게 한다.
 */
internal fun Transaction.revokeAllRefreshTokens(uid: UUID) {
    val now = Times.now()
    RefreshTokens.update({ (RefreshTokens.userId eq uid) and RefreshTokens.revokedAt.isNull() }) {
        it[revokedAt] = now
        it[expiresAt] = now
    }
}

/** 그 사용자의 AI 연동(OAuth) 연결·토큰·미사용 인가 코드를 모두 폐기(DELETE /v1/me/ai-connections/{id} 와 같은 효과) */
internal fun Transaction.revokeAllAiConnections(uid: UUID) {
    val now = Times.now()
    val connIds = AiConnections.select(AiConnections.id).where { AiConnections.userId eq uid }
    OAuthTokens.update({ (OAuthTokens.connectionId inSubQuery connIds) and OAuthTokens.revokedAt.isNull() }) {
        it[revokedAt] = now
    }
    OAuthAuthCodes.update({ (OAuthAuthCodes.connectionId inSubQuery connIds) and OAuthAuthCodes.usedAt.isNull() }) {
        it[usedAt] = now
    }
    AiConnections.update({ (AiConnections.userId eq uid) and AiConnections.revokedAt.isNull() }) {
        it[revokedAt] = now
    }
}
