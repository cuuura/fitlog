package com.fitlog.account

import com.fitlog.auth.AuthTokens
import com.fitlog.auth.PasswordHasher
import com.fitlog.auth.RefreshRequest
import com.fitlog.auth.RefreshTokenService
import com.fitlog.core.AccessTokens
import com.fitlog.core.AppConfig
import com.fitlog.core.AppUsers
import com.fitlog.core.Consents
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.PasswordCredentials
import com.fitlog.core.UserStatus
import com.fitlog.core.dbQuery
import com.fitlog.core.unauthenticated
import com.fitlog.core.userId
import com.fitlog.core.validation
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import kotlinx.serialization.json.JsonObject
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.update
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import com.fitlog.security.Bucket
import com.fitlog.security.withRateLimit
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.util.UUID

/** 필수 동의 종류와 현재 버전 */
val REQUIRED_CONSENT_KINDS = listOf("TERMS", "PRIVACY", "HEALTH_DATA")
const val CURRENT_CONSENT_VERSION = "2026-11-01"
val CURRENT_CONSENT_VERSIONS: Map<String, String> = REQUIRED_CONSENT_KINDS.associateWith { CURRENT_CONSENT_VERSION }

@Serializable
data class Me(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val email: String,
    val displayName: String? = null,
    val role: String,
    val consentsRequired: List<String>,
    /** PASSWORD | GOOGLE (v1.5 계정 관리) */
    val loginKind: String = "GOOGLE",
    val username: String? = null,
    val isAdmin: Boolean = false,
    val mustChangePassword: Boolean = false,
    /** v2.0: 트레이너 기능을 켰는지 */
    val trainerEnabled: Boolean = false,
    /** v2.0: 본인이 트레이너 기능을 켤 수 있는지(설정의 켜기 버튼 노출 여부. 관리자는 항상 true) */
    val trainerSelfEnable: Boolean = true,
)

@Serializable
data class PatchMeRequest(val displayName: String? = null)

@Serializable
data class ChangePasswordRequest(val currentPassword: String, val newPassword: String)

@Serializable
data class ConsentInput(val kind: String, val version: String, val granted: Boolean)

@Serializable
data class Consent(
    val kind: String,
    val version: String,
    val granted: Boolean,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant? = null,
)

private fun Transaction.latestConsents(userId: UUID): List<Consent> =
    Consents.selectAll().where { Consents.userId eq userId }
        .orderBy(Consents.createdAt to SortOrder.DESC, Consents.id to SortOrder.DESC)
        .toList()
        .distinctBy { it[Consents.kind] }
        .map { Consent(it[Consents.kind], it[Consents.version], it[Consents.granted], it[Consents.createdAt]) }
        .sortedBy { REQUIRED_CONSENT_KINDS.indexOf(it.kind) }

private fun validateSettings(s: Settings) {
    s.weightUnit?.let { if (it !in setOf("KG", "LB")) validation("weightUnit must be KG or LB", "weightUnit") }
    s.exerciseUnits?.forEach { (k, v) ->
        if (runCatching { UUID.fromString(k) }.isFailure) validation("exerciseUnits key must be an exercise id (UUID)", "exerciseUnits")
        if (v !in setOf("KG", "LB")) validation("exerciseUnits value must be KG or LB (or null to remove)", "exerciseUnits.$k")
    }
    s.minPlateStepKg?.let { if (MIN_PLATE_STEPS_KG.none { st -> kotlin.math.abs(st - it) < 1e-9 }) validation("minPlateStepKg must be one of 0.5, 1, 1.25, 2.5, 5", "minPlateStepKg") }
    s.sex?.let { if (it !in setOf("MALE", "FEMALE")) validation("sex must be MALE or FEMALE", "sex") }
    s.defaultRestSec?.let { if (it !in 0..3600) validation("defaultRestSec must be 0..3600", "defaultRestSec") }
    s.birthYear?.let { if (it !in 1900..2100) validation("birthYear must be 1900..2100", "birthYear") }
    s.e1rmFormula?.let { if (it !in setOf("EPLEY", "BRZYCKI", "LOMBARDI")) validation("e1rmFormula must be EPLEY, BRZYCKI or LOMBARDI", "e1rmFormula") }
    s.heightCm?.let { if (!it.isFinite() || it < 50.0 || it > 300.0) validation("heightCm must be 50..300", "heightCm") }
}

private fun Transaction.loadMe(config: AppConfig, uid: UUID): Me? {
    val u = AppUsers.selectAll().where { AppUsers.id eq uid }.singleOrNull() ?: return null
    val cred = PasswordCredentials.selectAll().where { PasswordCredentials.userId eq uid }.singleOrNull()
    val username = cred?.get(PasswordCredentials.username)
    val latest = latestConsents(uid).associateBy { it.kind }
    val required = REQUIRED_CONSENT_KINDS.filter { kind ->
        val c = latest[kind]
        !(c != null && c.granted && c.version == CURRENT_CONSENT_VERSIONS.getValue(kind))
    }
    val admin = isAdminAccount(config, u[AppUsers.role], username, u[AppUsers.email])
    return Me(
        uid, u[AppUsers.email], u[AppUsers.displayName], u[AppUsers.role], required,
        loginKind = if (cred != null) "PASSWORD" else "GOOGLE",
        username = username,
        isAdmin = admin,
        mustChangePassword = cred?.get(PasswordCredentials.mustChangePassword) ?: false,
        trainerEnabled = u[AppUsers.trainerEnabled],
        trainerSelfEnable = config.trainerSelfEnable || admin,
    )
}

/** A1 소유. 경로는 /v1 아래 상대 경로로 등록한다 (authenticate 블록 안) */
fun Route.accountRoutes(config: AppConfig) {
    val access = AccessTokens(config.jwt)

    // 현재 비밀번호를 PBKDF2 로 검증하므로 로그인과 같은 호출 제한(IP별)을 건다
    withRateLimit(config, Bucket.AUTH) {
        post("/me/password") {
            val uid = call.userId
            val req = call.receive<ChangePasswordRequest>()
            val cred = dbQuery { PasswordCredentials.selectAll().where { PasswordCredentials.userId eq uid }.singleOrNull() }
            if (cred == null) {
                if (dbQuery { AppUsers.selectAll().where { AppUsers.id eq uid }.any() }) {
                    validation("account has no password", "currentPassword")
                }
                unauthenticated("user no longer exists")
            }
            if (req.newPassword.length !in 8..128) validation("newPassword must be 8-128 characters", "newPassword")
            val currentOk = withContext(Dispatchers.Default) {
                PasswordHasher.verify(req.currentPassword, cred[PasswordCredentials.passwordHash])
            }
            if (!currentOk) validation("current password is incorrect", "currentPassword")
            if (req.newPassword == req.currentPassword) {
                validation("newPassword must differ from the current password", "newPassword")
            }
            val hash = withContext(Dispatchers.Default) { PasswordHasher.hash(req.newPassword) }
            val refresh = dbQuery {
                PasswordCredentials.update({ PasswordCredentials.userId eq uid }) {
                    it[passwordHash] = hash
                    it[mustChangePassword] = false
                    it[failedCount] = 0
                    it[lockedUntil] = null
                    it[updatedAt] = Times.now()
                }
                revokeAllRefreshTokens(uid)
                RefreshTokenService.issue(this, uid, config.jwt.refreshTtlSec)
            }
            call.respond(AuthTokens(access.issue(uid), refresh, access.ttlSec, false))
        }
    }

    // 계약상 logout 은 Bearer 가 필요하므로 여기(authenticate 블록)에 등록한다
    post("/auth/logout") {
        val uid = call.userId
        val req = call.receive<RefreshRequest>()
        RefreshTokenService.revokeOwn(uid, req.refreshToken)
        call.respond(HttpStatusCode.NoContent)
    }

    route("/me") {
        get {
            val uid = call.userId
            call.respond(dbQuery { loadMe(config, uid) } ?: unauthenticated("user no longer exists"))
        }

        patch {
            val uid = call.userId
            val name = call.receive<PatchMeRequest>().displayName?.trim()
            if (name == null || name.length !in 1..40) validation("displayName must be 1-40 characters", "displayName")
            val me = dbQuery {
                AppUsers.update({ AppUsers.id eq uid }) {
                    it[displayName] = name
                    it[updatedAt] = Times.now()
                }
                loadMe(config, uid)
            } ?: unauthenticated("user no longer exists")
            call.respond(me)
        }

        delete {
            val uid = call.userId
            dbQuery { deleteUserAndData(uid) }
            UserStatus.invalidate(uid)
            call.respond(HttpStatusCode.NoContent)
        }

        route("/settings") {
            get { call.respond(dbQuery { loadSettings(call.userId) }) }
            put {
                val uid = call.userId
                // JSON merge-patch: 키 없음 = 유지, null = 비움(heightCm·sex·birthYear 만)
                val patch = parseSettingsPatch(call.receive<JsonObject>())
                validateSettings(patch.asSettings())
                call.respond(dbQuery { patchSettings(uid, patch); loadSettings(uid) })
            }
        }

        route("/consents") {
            get { call.respond(dbQuery { latestConsents(call.userId) }) }
            post {
                val uid = call.userId
                val body = call.receive<ConsentInput>()
                if (body.kind !in REQUIRED_CONSENT_KINDS) validation("kind must be one of $REQUIRED_CONSENT_KINDS", "kind")
                if (body.version.isBlank() || body.version.length > 50) validation("version is required", "version")
                val created = dbQuery {
                    // 같은 밀리초에 쌓여도 "최신"이 모호하지 않도록 직전 기록보다 항상 늦게 둔다
                    val prev = Consents.selectAll()
                        .where { (Consents.userId eq uid) and (Consents.kind eq body.kind) }
                        .orderBy(Consents.createdAt to SortOrder.DESC).limit(1)
                        .singleOrNull()?.get(Consents.createdAt)
                    var at = Times.now()
                    if (prev != null && !at.isAfter(prev)) at = Instant.ofEpochMilli(prev.toEpochMilli() + 1)
                    Consents.insert {
                        it[id] = Ids.newId()
                        it[userId] = uid
                        it[kind] = body.kind
                        it[version] = body.version
                        it[granted] = body.granted
                        it[createdAt] = at
                    }
                    Consent(body.kind, body.version, body.granted, at)
                }
                call.respond(HttpStatusCode.Created, created)
            }
        }
    }
}
