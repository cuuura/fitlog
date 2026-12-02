package com.fitlog.admin

import com.fitlog.account.deleteUserAndData
import com.fitlog.account.ensureSettings
import com.fitlog.account.isAdminAccount
import com.fitlog.account.isEnvAdmin
import com.fitlog.account.revokeAllAiConnections
import com.fitlog.account.revokeAllRefreshTokens
import com.fitlog.auth.PasswordHasher
import com.fitlog.auth.USERNAME_RE
import com.fitlog.auth.normalizeUsername
import com.fitlog.trainer.setTrainerEnabled
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppUsers
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.PasswordCredentials
import com.fitlog.core.RefreshTokens
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.UserStatus
import com.fitlog.core.dbQuery
import com.fitlog.core.forbidden
import com.fitlog.core.notFound
import com.fitlog.core.unauthenticated
import com.fitlog.core.userId
import com.fitlog.core.validation
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import org.jetbrains.exposed.exceptions.ExposedSQLException
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.LikePattern
import org.jetbrains.exposed.sql.andWhere
import org.jetbrains.exposed.sql.max
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.like
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.lowerCase
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.security.SecureRandom
import java.time.Instant
import java.util.UUID

@Serializable
data class AdminUser(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val loginKind: String,
    val username: String? = null,
    val email: String,
    val displayName: String? = null,
    val isAdmin: Boolean,
    val adminByEnv: Boolean,
    val disabled: Boolean,
    val mustChangePassword: Boolean,
    val locked: Boolean,
    /** v2.0: 트레이너 기능 켬 */
    val trainerEnabled: Boolean = false,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    @Serializable(with = InstantSerializer::class) val lastLoginAt: Instant? = null,
)

@Serializable
data class AdminUserList(val items: List<AdminUser>)

@Serializable
data class AdminCredentialResult(val user: AdminUser, val temporaryPassword: String)

@Serializable
data class AdminCreateUserRequest(val username: String, val displayName: String? = null, val password: String? = null)

@Serializable
data class AdminPasswordResetRequest(val password: String? = null)

/** 헷갈리는 글자(0 O o I l 1)를 뺀 영문 대소문자+숫자 12자. 대문자·소문자·숫자를 각각 하나 이상 포함한다 */
internal object TempPassword {
    private const val UPPER = "ABCDEFGHJKLMNPQRSTUVWXYZ"
    private const val LOWER = "abcdefghijkmnpqrstuvwxyz"
    private const val DIGIT = "23456789"
    private const val ALL = UPPER + LOWER + DIGIT
    private const val LENGTH = 12
    private val random = SecureRandom()

    fun generate(): String {
        while (true) {
            val pw = String(CharArray(LENGTH) { ALL[random.nextInt(ALL.length)] })
            if (pw.any { it in UPPER } && pw.any { it in LOWER } && pw.any { it in DIGIT }) return pw
        }
    }
}

private fun validateDisplayName(raw: String): String {
    val name = raw.trim()
    if (name.length !in 1..40) validation("displayName must be 1-40 characters", "displayName")
    return name
}

private fun validateUsername(raw: String): String {
    val username = normalizeUsername(raw)
    if (!USERNAME_RE.matches(username)) {
        validation("username must be 3-32 characters of a-z, 0-9, '.', '_', '-'", "username")
    }
    return username
}

private fun validatePassword(password: String) {
    if (password.length !in 8..128) validation("password must be 8-128 characters", "password")
}

private fun conflictUsername(): Nothing = throw ApiException(ErrorCode.CONFLICT, "username already taken", "username")

/** 사용자 행들(+비밀번호 자격 조인)을 AdminUser 로 바꾼다. 마지막 로그인은 리프레시 토큰의 최신 발급 시각 */
private fun Transaction.toAdminUsers(config: AppConfig, rows: List<ResultRow>): List<AdminUser> {
    if (rows.isEmpty()) return emptyList()
    val ids = rows.map { it[AppUsers.id] }
    val maxCreated = RefreshTokens.createdAt.max()
    val lastLogin: Map<UUID, Instant?> = RefreshTokens.select(RefreshTokens.userId, maxCreated)
        .where { RefreshTokens.userId inList ids }
        .groupBy(RefreshTokens.userId)
        .associate { it[RefreshTokens.userId] to it[maxCreated] }
    val now = Times.now()
    return rows.map { r ->
        val username = r.getOrNull(PasswordCredentials.username)
        val email = r[AppUsers.email]
        val byEnv = isEnvAdmin(config, username, email)
        val locked = r.getOrNull(PasswordCredentials.lockedUntil)
        AdminUser(
            id = r[AppUsers.id],
            loginKind = if (username != null) "PASSWORD" else "GOOGLE",
            username = username,
            email = email,
            displayName = r[AppUsers.displayName],
            isAdmin = isAdminAccount(config, r[AppUsers.role], username, email),
            adminByEnv = byEnv,
            disabled = r[AppUsers.disabledAt] != null,
            mustChangePassword = r.getOrNull(PasswordCredentials.mustChangePassword) ?: false,
            locked = locked != null && locked.isAfter(now),
            trainerEnabled = r[AppUsers.trainerEnabled],
            createdAt = r[AppUsers.createdAt],
            lastLoginAt = lastLogin[r[AppUsers.id]],
        )
    }
}

private val userJoin
    get() = AppUsers.join(PasswordCredentials, JoinType.LEFT, AppUsers.id, PasswordCredentials.userId)

private fun Transaction.loadAdminUser(config: AppConfig, id: UUID): AdminUser? =
    toAdminUsers(config, userJoin.selectAll().where { AppUsers.id eq id }.toList()).singleOrNull()

private fun escapeLike(s: String) = s.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")

/** 관리자만 통과. 요청마다 DB role·ADMIN_USERNAMES 로 판단한다(재시작 없이 반영) */
private suspend fun requireAdmin(config: AppConfig, uid: UUID) {
    val admin = dbQuery {
        val r = userJoin.selectAll().where { AppUsers.id eq uid }.singleOrNull() ?: return@dbQuery null
        isAdminAccount(config, r[AppUsers.role], r.getOrNull(PasswordCredentials.username), r[AppUsers.email])
    } ?: unauthenticated("user no longer exists")
    if (!admin) forbidden("admin only")
}

/** contracts/v1.5/account-admin.md. authenticate 블록 안에서 /v1 아래에 등록한다 */
fun Route.adminRoutes(config: AppConfig) {
    route("/admin/users") {
        get {
            requireAdmin(config, call.userId)
            val q = call.request.queryParameters["query"]?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
            val limit = (call.request.queryParameters["limit"]?.toIntOrNull() ?: 200).coerceIn(1, 500)
            val items = dbQuery {
                val query = userJoin.selectAll()
                if (q != null) {
                    val p = LikePattern("%${escapeLike(q)}%", '\\')
                    query.andWhere {
                        (PasswordCredentials.username.lowerCase() like p) or (AppUsers.email.lowerCase() like p) or
                            (AppUsers.displayName.lowerCase() like p)
                    }
                }
                toAdminUsers(
                    config,
                    query.orderBy(AppUsers.createdAt to SortOrder.DESC, AppUsers.id to SortOrder.DESC).limit(limit).toList(),
                )
            }
            call.respond(AdminUserList(items))
        }

        post {
            requireAdmin(config, call.userId)
            val req = call.receive<AdminCreateUserRequest>()
            val username = validateUsername(req.username)
            val display = req.displayName?.takeIf { it.isNotBlank() }?.let(::validateDisplayName) ?: username
            val given = req.password
            if (given != null) validatePassword(given)
            val temp = given ?: TempPassword.generate()
            val hash = withContext(Dispatchers.Default) { PasswordHasher.hash(temp) }
            val userId = Ids.newId()
            val user = try {
                dbQuery {
                    val now = Times.now()
                    if (PasswordCredentials.selectAll().where { PasswordCredentials.username eq username }.any()) conflictUsername()
                    AppUsers.insert {
                        it[id] = userId
                        it[googleSub] = "pw:$userId"
                        it[email] = "$username@password.local"
                        it[displayName] = display
                        it[role] = "MEMBER"
                        it[createdAt] = now
                        it[updatedAt] = now
                    }
                    PasswordCredentials.insert {
                        it[PasswordCredentials.userId] = userId
                        it[PasswordCredentials.username] = username
                        it[passwordHash] = hash
                        it[failedCount] = 0
                        it[mustChangePassword] = true
                        it[createdAt] = now
                        it[updatedAt] = now
                    }
                    ensureSettings(userId)
                    loadAdminUser(config, userId)!!
                }
            } catch (e: ExposedSQLException) {
                if (e.sqlState == "23505") conflictUsername()
                throw e
            }
            call.respond(HttpStatusCode.Created, AdminCredentialResult(user, temp))
        }

        patch("/{id}") {
            val me = call.userId
            requireAdmin(config, me)
            val id = Ids.parse(call.parameters["id"])
            val body = call.receive<JsonObject>()
            fun str(key: String): String? = body[key]?.let {
                (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content ?: validation("$key must be a string", key)
            }
            fun bool(key: String): Boolean? = body[key]?.let {
                (it as? JsonPrimitive)?.booleanOrNull ?: validation("$key must be a boolean", key)
            }
            val displayName = str("displayName")?.let(::validateDisplayName)
            val username = str("username")?.let(::validateUsername)
            val disabled = bool("disabled")
            val isAdmin = bool("isAdmin")
            if (disabled == true && id == me) validation("you cannot disable your own account", "disabled")
            if (isAdmin == false && id == me) validation("you cannot remove your own admin role", "isAdmin")

            val user = try {
                dbQuery {
                    val row = userJoin.selectAll().where { AppUsers.id eq id }.singleOrNull() ?: notFound("user not found")
                    val curUsername = row.getOrNull(PasswordCredentials.username)
                    val now = Times.now()
                    if (isAdmin == false && isEnvAdmin(config, curUsername, row[AppUsers.email])) {
                        validation("admin set by ADMIN_USERNAMES cannot be removed here", "isAdmin")
                    }
                    if (username != null) {
                        if (curUsername == null) validation("account has no username", "username")
                        if (username != curUsername) {
                            if (PasswordCredentials.selectAll().where { PasswordCredentials.username eq username }.any()) {
                                conflictUsername()
                            }
                            PasswordCredentials.update({ PasswordCredentials.userId eq id }) {
                                it[PasswordCredentials.username] = username
                                it[updatedAt] = now
                            }
                            AppUsers.update({ AppUsers.id eq id }) { it[email] = "$username@password.local" }
                        }
                    }
                    if (displayName != null) AppUsers.update({ AppUsers.id eq id }) { it[AppUsers.displayName] = displayName }
                    if (isAdmin != null) AppUsers.update({ AppUsers.id eq id }) { it[role] = if (isAdmin) "ADMIN" else "MEMBER" }
                    if (disabled == true && row[AppUsers.disabledAt] == null) {
                        AppUsers.update({ AppUsers.id eq id }) { it[disabledAt] = now }
                        // 비활성화하면 로그인 세션과 AI 연동 토큰을 모두 끊는다(다시 활성화해도 되살리지 않음)
                        revokeAllRefreshTokens(id)
                        revokeAllAiConnections(id)
                    } else if (disabled == false) {
                        AppUsers.update({ AppUsers.id eq id }) { it[disabledAt] = null }
                    }
                    AppUsers.update({ AppUsers.id eq id }) { it[updatedAt] = now }
                    loadAdminUser(config, id)!!
                }
            } catch (e: ExposedSQLException) {
                if (e.sqlState == "23505") conflictUsername()
                throw e
            } finally {
                UserStatus.invalidate(id)
            }
            call.respond(user)
        }

        // v2.0 트레이너 기능 켜기·끄기(TRAINER_SELF_ENABLE=false 일 때 관리자만 켤 수 있다)
        put("/{id}/trainer") {
            requireAdmin(config, call.userId)
            val id = Ids.parse(call.parameters["id"])
            val enabled = call.receive<com.fitlog.trainer.SetRoleRequest>().enabled
            val user = dbQuery {
                setTrainerEnabled(id, enabled)
                loadAdminUser(config, id)!!
            }
            call.respond(user)
        }

        post("/{id}/password-reset") {
            requireAdmin(config, call.userId)
            val id = Ids.parse(call.parameters["id"])
            val req = call.receive<AdminPasswordResetRequest>()
            req.password?.let(::validatePassword)
            val temp = req.password ?: TempPassword.generate()
            val hash = withContext(Dispatchers.Default) { PasswordHasher.hash(temp) }
            val user = dbQuery {
                if (!AppUsers.selectAll().where { AppUsers.id eq id }.any()) notFound("user not found")
                val updated = PasswordCredentials.update({ PasswordCredentials.userId eq id }) {
                    it[passwordHash] = hash
                    it[mustChangePassword] = true
                    it[failedCount] = 0
                    it[lockedUntil] = null
                    it[updatedAt] = Times.now()
                }
                if (updated == 0) validation("account has no password")
                revokeAllRefreshTokens(id)
                loadAdminUser(config, id)!!
            }
            call.respond(AdminCredentialResult(user, temp))
        }

        delete("/{id}") {
            val me = call.userId
            requireAdmin(config, me)
            val id = Ids.parse(call.parameters["id"])
            if (id == me) validation("you cannot delete your own account here", "id")
            try {
                dbQuery {
                    if (!AppUsers.selectAll().where { AppUsers.id eq id }.any()) notFound("user not found")
                    deleteUserAndData(id)
                }
            } finally {
                UserStatus.invalidate(id)
            }
            call.respond(HttpStatusCode.NoContent)
        }
    }
}
