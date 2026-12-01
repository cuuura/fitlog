package com.fitlog.admin

import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.AppUsers
import com.fitlog.core.PasswordCredentials
import com.fitlog.core.PasswordLoginConfig
import com.fitlog.module
import com.fitlog.support.TestEnv
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.ApplicationTestBuilder
import io.ktor.server.testing.testApplication
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class AccountAdminTest {
    private val code = "letmein"
    private val adminName = "adm" + UUID.randomUUID().toString().replace("-", "").take(10)
    private val cfg: AppConfig = TestEnv.config.copy(
        passwordLogin = PasswordLoginConfig(enabled = true, signupCode = code),
        adminUsernames = setOf(adminName.uppercase(), "someone@example.com").map { it.lowercase() }.toSet(),
    )

    private fun adminTest(block: suspend ApplicationTestBuilder.() -> Unit) = testApplication {
        application { module(cfg) }
        block()
    }

    private suspend fun HttpResponse.obj(): JsonObject = AppJson.parseToJsonElement(bodyAsText()).jsonObject
    private suspend fun HttpResponse.errCode() = obj().getValue("error").jsonObject.getValue("code").jsonPrimitive.content
    private fun JsonObject.str(k: String) = getValue(k).jsonPrimitive.content
    private fun uname() = "u" + UUID.randomUUID().toString().replace("-", "").take(12)

    private class Session(var access: String, var refresh: String)

    private suspend fun HttpResponse.session() = obj().let { Session(it.str("accessToken"), it.str("refreshToken")) }

    private suspend fun HttpClient.register(username: String, password: String = "password123") =
        post("/v1/auth/password/register") {
            jsonBody()
            setBody("""{"username":"$username","password":"$password","signupCode":"$code"}""")
        }

    private suspend fun HttpClient.login(username: String, password: String) =
        post("/v1/auth/password/login") { jsonBody(); setBody("""{"username":"$username","password":"$password"}""") }

    private suspend fun HttpClient.refresh(token: String) =
        post("/v1/auth/refresh") { jsonBody(); setBody("""{"refreshToken":"$token"}""") }

    private fun io.ktor.client.request.HttpRequestBuilder.bearer(s: Session) =
        header(HttpHeaders.Authorization, "Bearer ${s.access}")

    private suspend fun HttpClient.me(s: Session) = get("/v1/me") { bearer(s) }

    private suspend fun HttpClient.newMember(password: String = "password123"): Pair<String, Session> {
        val name = uname()
        return name to register(name, password).session()
    }

    private suspend fun HttpClient.adminSession(): Session = register(adminName).let {
        if (it.status == HttpStatusCode.OK) it.session() else login(adminName, "password123").session()
    }

    @Test
    fun meExposesAccountFieldsForPasswordUser() = adminTest {
        val c = jsonClient()
        val (name, s) = c.newMember()
        val me = c.me(s).obj()
        assertEquals("PASSWORD", me.str("loginKind"))
        assertEquals(name, me.str("username"))
        assertFalse(me.getValue("isAdmin").jsonPrimitive.boolean)
        assertFalse(me.getValue("mustChangePassword").jsonPrimitive.boolean)
        assertEquals("MEMBER", me.str("role"))
    }

    @Test
    fun meForGoogleUserHasNoUsername() = adminTest {
        val c = jsonClient()
        val r = c.post("/v1/auth/google") { jsonBody(); setBody("""{"idToken":"test:sub-${UUID.randomUUID()}:g@example.com"}""") }
        val me = c.me(r.session()).obj()
        assertEquals("GOOGLE", me.str("loginKind"))
        assertTrue(me["username"] == null || me["username"] is kotlinx.serialization.json.JsonNull)
    }

    @Test
    fun patchMeChangesDisplayNameAndValidates() = adminTest {
        val c = jsonClient()
        val (_, s) = c.newMember()
        val ok = c.patch("/v1/me") { bearer(s); jsonBody(); setBody("""{"displayName":"  박재성 "}""") }
        assertEquals(HttpStatusCode.OK, ok.status)
        assertEquals("박재성", ok.obj().str("displayName"))
        assertEquals("박재성", c.me(s).obj().str("displayName"))
        for (bad in listOf("""{"displayName":"   "}""", """{"displayName":"${"x".repeat(41)}"}""", "{}")) {
            val r = c.patch("/v1/me") { bearer(s); jsonBody(); setBody(bad) }
            assertEquals(HttpStatusCode.BadRequest, r.status, bad)
            assertEquals("displayName", r.obj().getValue("error").jsonObject.str("field"))
        }
    }

    @Test
    fun changePasswordWrongCurrentIs400AndDoesNotCountAsLoginFailure() = adminTest {
        val c = jsonClient()
        val (name, s) = c.newMember()
        repeat(6) {
            val r = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"wrong-pass","newPassword":"newpassword1"}""") }
            assertEquals(HttpStatusCode.BadRequest, r.status)
            assertEquals("currentPassword", r.obj().getValue("error").jsonObject.str("field"))
        }
        assertEquals(HttpStatusCode.OK, c.login(name, "password123").status) // 잠기지 않음
        assertEquals(HttpStatusCode.OK, c.me(s).status) // 로그아웃 처리되지 않음
    }

    @Test
    fun changePasswordValidatesNewPassword() = adminTest {
        val c = jsonClient()
        val (_, s) = c.newMember()
        val same = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"password123","newPassword":"password123"}""") }
        assertEquals(HttpStatusCode.BadRequest, same.status)
        assertEquals("newPassword", same.obj().getValue("error").jsonObject.str("field"))
        val short = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"password123","newPassword":"short"}""") }
        assertEquals("newPassword", short.obj().getValue("error").jsonObject.str("field"))
    }

    @Test
    fun changePasswordRevokesOldRefreshAndReturnsNewTokens() = adminTest {
        val c = jsonClient()
        val (name, s) = c.newMember()
        val other = c.login(name, "password123").session() // 다른 기기
        val r = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"password123","newPassword":"newpassword1"}""") }
        assertEquals(HttpStatusCode.OK, r.status)
        val o = r.obj()
        assertFalse(o.getValue("isNewUser").jsonPrimitive.boolean)
        val fresh = Session(o.str("accessToken"), o.str("refreshToken"))
        assertEquals(HttpStatusCode.Unauthorized, c.refresh(s.refresh).status)
        assertEquals(HttpStatusCode.Unauthorized, c.refresh(other.refresh).status)
        assertEquals(HttpStatusCode.OK, c.me(fresh).status)
        assertEquals(HttpStatusCode.Unauthorized, c.login(name, "password123").status)
        assertEquals(HttpStatusCode.OK, c.login(name, "newpassword1").status)
    }

    @Test
    fun changePasswordForGoogleAccountIs400() = adminTest {
        val c = jsonClient()
        val s = c.post("/v1/auth/google") { jsonBody(); setBody("""{"idToken":"test:sub-${UUID.randomUUID()}:g2@example.com"}""") }.session()
        val r = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"x","newPassword":"newpassword1"}""") }
        assertEquals(HttpStatusCode.BadRequest, r.status)
        assertEquals("currentPassword", r.obj().getValue("error").jsonObject.str("field"))
    }

    @Test
    fun adminEndpointsAreForbiddenForNonAdmin() = adminTest {
        val c = jsonClient()
        val (_, s) = c.newMember()
        val id = UUID.randomUUID()
        for (r in listOf(
            c.get("/v1/admin/users") { bearer(s) },
            c.post("/v1/admin/users") { bearer(s); jsonBody(); setBody("""{"username":"abcdef"}""") },
            c.patch("/v1/admin/users/$id") { bearer(s); jsonBody(); setBody("""{"disabled":true}""") },
            c.post("/v1/admin/users/$id/password-reset") { bearer(s); jsonBody(); setBody("{}") },
            c.delete("/v1/admin/users/$id") { bearer(s) },
        )) {
            assertEquals(HttpStatusCode.Forbidden, r.status)
            assertEquals("FORBIDDEN", r.errCode())
        }
        assertEquals(HttpStatusCode.Unauthorized, c.get("/v1/admin/users").status)
    }

    @Test
    fun adminViaEnvAndViaDbRole() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val me = c.me(admin).obj()
        assertTrue(me.getValue("isAdmin").jsonPrimitive.boolean)
        assertEquals("MEMBER", me.str("role")) // role 은 저장값 그대로
        assertEquals(HttpStatusCode.OK, c.get("/v1/admin/users") { bearer(admin) }.status)

        // DB role 로 지정 (화면에서 isAdmin 지정) → 재시작 없이 반영
        val (name, s) = c.newMember()
        val id = c.me(s).obj().str("id")
        assertEquals(HttpStatusCode.Forbidden, c.get("/v1/admin/users") { bearer(s) }.status)
        val p = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"isAdmin":true}""") }
        assertEquals(HttpStatusCode.OK, p.status)
        assertTrue(p.obj().getValue("isAdmin").jsonPrimitive.boolean)
        assertFalse(p.obj().getValue("adminByEnv").jsonPrimitive.boolean)
        assertEquals("ADMIN", c.me(s).obj().str("role"))
        assertEquals(HttpStatusCode.OK, c.get("/v1/admin/users") { bearer(s) }.status)
        val off = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"isAdmin":false}""") }
        assertFalse(off.obj().getValue("isAdmin").jsonPrimitive.boolean)
        assertEquals(HttpStatusCode.Forbidden, c.get("/v1/admin/users") { bearer(s) }.status)
        assertNotNull(name)
    }

    @Test
    fun cannotRemoveEnvAdminOrSelfAdmin() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val adminId = c.me(admin).obj().str("id")
        val r = c.patch("/v1/admin/users/$adminId") { bearer(admin); jsonBody(); setBody("""{"isAdmin":false}""") }
        assertEquals(HttpStatusCode.BadRequest, r.status)
        assertEquals("VALIDATION_FAILED", r.errCode())
    }

    @Test
    fun createUserWithTempPasswordThenLoginForcesChange() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val name = uname()
        val created = c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":" ${name.uppercase()} ","displayName":"민수"}""") }
        assertEquals(HttpStatusCode.Created, created.status)
        val o = created.obj()
        val temp = o.str("temporaryPassword")
        assertEquals(12, temp.length)
        assertTrue(temp.none { it in "0OoIl1" }, temp)
        assertTrue(temp.all { it.isLetterOrDigit() && it.code < 128 })
        val u = o.getValue("user").jsonObject
        assertEquals(name, u.str("username"))
        assertEquals("$name@password.local", u.str("email"))
        assertEquals("민수", u.str("displayName"))
        assertEquals("PASSWORD", u.str("loginKind"))
        assertTrue(u.getValue("mustChangePassword").jsonPrimitive.boolean)
        assertFalse(u.getValue("disabled").jsonPrimitive.boolean)

        assertEquals(HttpStatusCode.Conflict, c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":"$name"}""") }.status)
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":"A!"}""") }.status)

        val s = c.login(name, temp).also { assertEquals(HttpStatusCode.OK, it.status) }.session()
        val me = c.me(s).obj()
        assertTrue(me.getValue("mustChangePassword").jsonPrimitive.boolean)
        // 기본 설정 행이 만들어져 있다
        assertEquals(HttpStatusCode.OK, c.get("/v1/me/settings") { bearer(s) }.status)

        val ch = c.post("/v1/me/password") { bearer(s); jsonBody(); setBody("""{"currentPassword":"$temp","newPassword":"mynewpass99"}""") }
        assertEquals(HttpStatusCode.OK, ch.status)
        assertFalse(c.me(ch.session()).obj().getValue("mustChangePassword").jsonPrimitive.boolean)
    }

    @Test
    fun createUserWithGivenPasswordEchoesItAndValidates() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val name = uname()
        val r = c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":"$name","password":"given-pass-1"}""") }
        assertEquals(HttpStatusCode.Created, r.status)
        assertEquals("given-pass-1", r.obj().str("temporaryPassword"))
        assertEquals(HttpStatusCode.OK, c.login(name, "given-pass-1").status)
        val short = c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":"${uname()}","password":"short"}""") }
        assertEquals("password", short.obj().getValue("error").jsonObject.str("field"))
    }

    @Test
    fun listSearchesByUsernameAndIncludesLastLogin() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, _) = c.newMember()
        val fresh = c.post("/v1/admin/users") { bearer(admin); jsonBody(); setBody("""{"username":"${uname()}"}""") }.obj().getValue("user").jsonObject
        val list = c.get("/v1/admin/users?query=${name.uppercase()}") { bearer(admin) }.obj().getValue("items").jsonArray
        assertEquals(1, list.size)
        val row = list[0].jsonObject
        assertEquals(name, row.str("username"))
        assertNotNull(row["lastLoginAt"]?.takeIf { it !is kotlinx.serialization.json.JsonNull })
        assertTrue(fresh["lastLoginAt"] == null || fresh["lastLoginAt"] is kotlinx.serialization.json.JsonNull)
        val none = c.get("/v1/admin/users?query=%25") { bearer(admin) }.obj().getValue("items").jsonArray
        assertEquals(0, none.size) // % 는 문자 그대로 검색
        val all: JsonArray = c.get("/v1/admin/users?limit=2") { bearer(admin) }.obj().getValue("items").jsonArray
        assertEquals(2, all.size)
    }

    @Test
    fun passwordResetIssuesTempPasswordRevokesTokensAndClearsLock() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, s) = c.newMember()
        val id = c.me(s).obj().str("id")
        repeat(5) { c.login(name, "bad-password") } // 잠금
        assertEquals(HttpStatusCode.TooManyRequests, c.login(name, "password123").status)
        val locked = c.get("/v1/admin/users?query=$name") { bearer(admin) }.obj().getValue("items").jsonArray[0].jsonObject
        assertTrue(locked.getValue("locked").jsonPrimitive.boolean)

        val r = c.post("/v1/admin/users/$id/password-reset") { bearer(admin); jsonBody(); setBody("{}") }
        assertEquals(HttpStatusCode.OK, r.status)
        val temp = r.obj().str("temporaryPassword")
        val u = r.obj().getValue("user").jsonObject
        assertTrue(u.getValue("mustChangePassword").jsonPrimitive.boolean)
        assertFalse(u.getValue("locked").jsonPrimitive.boolean)
        assertEquals(HttpStatusCode.Unauthorized, c.refresh(s.refresh).status)
        val s2 = c.login(name, temp).also { assertEquals(HttpStatusCode.OK, it.status) }.session()
        assertTrue(c.me(s2).obj().getValue("mustChangePassword").jsonPrimitive.boolean)

        val given = c.post("/v1/admin/users/$id/password-reset") { bearer(admin); jsonBody(); setBody("""{"password":"chosen-pass-9"}""") }
        assertEquals("chosen-pass-9", given.obj().str("temporaryPassword"))

        assertEquals(HttpStatusCode.NotFound, c.post("/v1/admin/users/${UUID.randomUUID()}/password-reset") { bearer(admin); jsonBody(); setBody("{}") }.status)
    }

    @Test
    fun passwordResetOnGoogleAccountIs400() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val g = c.post("/v1/auth/google") { jsonBody(); setBody("""{"idToken":"test:sub-${UUID.randomUUID()}:g3@example.com"}""") }.session()
        val gid = c.me(g).obj().str("id")
        val r = c.post("/v1/admin/users/$gid/password-reset") { bearer(admin); jsonBody(); setBody("{}") }
        assertEquals(HttpStatusCode.BadRequest, r.status)
        val rename = c.patch("/v1/admin/users/$gid") { bearer(admin); jsonBody(); setBody("""{"username":"abcdef"}""") }
        assertEquals(HttpStatusCode.BadRequest, rename.status)
    }

    @Test
    fun disableBlocksLoginRefreshAndExistingAccessThenEnableRestores() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, s) = c.newMember()
        val id = c.me(s).obj().str("id")
        assertEquals(HttpStatusCode.OK, c.me(s).status) // 캐시에 활성으로 올라간다

        val d = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"disabled":true}""") }
        assertEquals(HttpStatusCode.OK, d.status)
        assertTrue(d.obj().getValue("disabled").jsonPrimitive.boolean)

        // 비밀번호가 맞을 때만 403, 틀리면 401
        val l = c.login(name, "password123")
        assertEquals(HttpStatusCode.Forbidden, l.status)
        assertEquals("FORBIDDEN", l.errCode())
        assertEquals("account disabled", l.obj().getValue("error").jsonObject.str("message"))
        assertEquals(HttpStatusCode.Unauthorized, c.login(name, "wrong-password").status)
        // 리프레시 401, 기존 액세스 토큰 401(캐시 즉시 무효화)
        assertEquals(HttpStatusCode.Unauthorized, c.refresh(s.refresh).status)
        assertEquals(HttpStatusCode.Unauthorized, c.me(s).status)
        assertTrue(c.get("/v1/admin/users?query=$name") { bearer(admin) }.obj().getValue("items").jsonArray[0].jsonObject
            .getValue("disabled").jsonPrimitive.boolean)

        val e = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"disabled":false}""") }
        assertFalse(e.obj().getValue("disabled").jsonPrimitive.boolean)
        assertEquals(HttpStatusCode.Unauthorized, c.refresh(s.refresh).status) // 되살리지 않는다
        assertEquals(HttpStatusCode.OK, c.me(s).status) // 액세스 토큰은 만료 전이면 다시 유효
        assertEquals(HttpStatusCode.OK, c.login(name, "password123").status)
    }

    @Test
    fun disableRevokesAiConnectionTokens() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (_, s) = c.newMember()
        val id = UUID.fromString(c.me(s).obj().str("id"))
        val clientId = UUID.randomUUID()
        val connId = UUID.randomUUID()
        val tokenId = UUID.randomUUID()
        transaction {
            val now = com.fitlog.core.Times.now()
            com.fitlog.core.OAuthClients.insert {
                it[com.fitlog.core.OAuthClients.id] = clientId
                it[com.fitlog.core.OAuthClients.clientId] = "c-$clientId"
                it[clientName] = "Test"
                it[redirectUris] = listOf("http://localhost/cb")
                it[createdAt] = now
            }
            com.fitlog.core.AiConnections.insert {
                it[com.fitlog.core.AiConnections.id] = connId
                it[userId] = id
                it[com.fitlog.core.AiConnections.clientId] = clientId
                it[scopes] = listOf("fitlog.read")
                it[createdAt] = now
            }
            com.fitlog.core.OAuthTokens.insert {
                it[com.fitlog.core.OAuthTokens.id] = tokenId
                it[connectionId] = connId
                it[kind] = "ACCESS"
                it[tokenHash] = "h-$tokenId"
                it[familyId] = UUID.randomUUID()
                it[expiresAt] = now.plusSeconds(3600)
                it[createdAt] = now
            }
        }
        c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"disabled":true}""") }
        val revoked = transaction {
            com.fitlog.core.OAuthTokens.selectAll().where { com.fitlog.core.OAuthTokens.id eq tokenId }.single()[com.fitlog.core.OAuthTokens.revokedAt]
        }
        assertNotNull(revoked)
    }

    @Test
    fun selfDisableAndSelfDeleteAre400() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val id = c.me(admin).obj().str("id")
        val d = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"disabled":true}""") }
        assertEquals(HttpStatusCode.BadRequest, d.status)
        assertEquals(HttpStatusCode.BadRequest, c.delete("/v1/admin/users/$id") { bearer(admin) }.status)
        assertEquals(HttpStatusCode.OK, c.me(admin).status)
    }

    @Test
    fun patchRenamesUsernameAndDisplayName() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, s) = c.newMember()
        val (other, _) = c.newMember()
        val id = c.me(s).obj().str("id")
        val taken = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"username":"$other"}""") }
        assertEquals(HttpStatusCode.Conflict, taken.status)
        val fresh = uname()
        val r = c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"username":"${fresh.uppercase()}","displayName":"새 이름"}""") }
        assertEquals(HttpStatusCode.OK, r.status)
        assertEquals(fresh, r.obj().str("username"))
        assertEquals("$fresh@password.local", r.obj().str("email"))
        assertEquals("새 이름", r.obj().str("displayName"))
        assertEquals(HttpStatusCode.OK, c.login(fresh, "password123").status)
        assertEquals(HttpStatusCode.Unauthorized, c.login(name, "password123").status)
        assertEquals(HttpStatusCode.NotFound, c.patch("/v1/admin/users/${UUID.randomUUID()}") { bearer(admin); jsonBody(); setBody("""{"displayName":"x"}""") }.status)
    }

    @Test
    fun deleteRemovesUserAndData() = adminTest {
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, s) = c.newMember()
        val id = c.me(s).obj().str("id")
        c.post("/v1/me/consents") { bearer(s); jsonBody(); setBody("""{"kind":"TERMS","version":"2026-11-01","granted":true}""") }
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/admin/users/$id") { bearer(admin) }.status)
        assertEquals(HttpStatusCode.Unauthorized, c.me(s).status)
        assertEquals(HttpStatusCode.Unauthorized, c.login(name, "password123").status)
        val gone = transaction {
            AppUsers.selectAll().where { AppUsers.id eq UUID.fromString(id) }.count() +
                PasswordCredentials.selectAll().where { PasswordCredentials.username eq name }.count()
        }
        assertEquals(0L, gone)
        assertEquals(HttpStatusCode.NotFound, c.delete("/v1/admin/users/$id") { bearer(admin) }.status)
    }

    @Test
    fun disabledUserCannotUseOAuthPasswordLoginPage() = adminTest {
        // authenticatePassword 가 Disabled 를 돌려주는지(OAuth 로그인 페이지도 같은 함수를 쓴다)
        val c = jsonClient()
        val admin = c.adminSession()
        val (name, s) = c.newMember()
        val id = c.me(s).obj().str("id")
        c.patch("/v1/admin/users/$id") { bearer(admin); jsonBody(); setBody("""{"disabled":true}""") }
        val r = kotlinx.coroutines.runBlocking { com.fitlog.auth.authenticatePassword(name, "password123") }
        assertEquals(com.fitlog.auth.PasswordAuthResult.Disabled, r)
    }
}
