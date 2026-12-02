package com.fitlog.ai

import com.fitlog.core.UserSettingsTable
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** contracts/v1.2/ai-program-prompt.md 1절 REST */
class AiPromptRoutesTest {
    private suspend fun HttpResponse.obj(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject
    private val squat = "019b76da-4000-7000-8000-000000000001"

    private suspend fun HttpClient.prompt(uid: UUID, body: String): HttpResponse =
        post("/v1/ai/program-prompt") { auth(uid); jsonBody(); setBody(body) }

    @Test
    fun requires_auth() = fitlogTest {
        startApplication()
        val c = jsonClient()
        assertEquals(HttpStatusCode.Unauthorized, c.post("/v1/ai/program-prompt") { jsonBody(); setBody("{}") }.status)
        assertEquals(HttpStatusCode.Unauthorized, c.get("/v1/ai/import-prompt").status)
    }

    @Test
    fun mcp_mode_returns_text_without_personal_data() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val r = c.prompt(uid, """{"mode":"MCP","goal":"STRENGTH","daysPerWeek":3,"weeks":12,"avoid":["SHOULDER"],"avoidNote":"비밀 통증 메모"}""")
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val o = r.obj()
        val text = o["text"]!!.jsonPrimitive.content
        assertTrue("validate_program" in text && "비밀 통증 메모" in text)
        assertEquals("MCP", o["mode"]!!.jsonPrimitive.content)
        assertEquals(text.length, o["chars"]!!.jsonPrimitive.int)
        assertTrue(o["version"]!!.jsonPrimitive.content.isNotEmpty())
        val inc = o["included"]!!.jsonObject
        assertFalse(inc["oneRm"]!!.jsonPrimitive.boolean || inc["gym"]!!.jsonPrimitive.boolean || inc["programs"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun json_mode_inserts_profile_one_rm_gym_and_programs_only_when_present() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val body = """{"mode":"JSON","goal":"BOTH","daysPerWeek":4,"include":{"oneRm":true,"gym":true,"programs":true}}"""

        // 데이터가 없으면 빠지고 included 는 모두 false
        val empty = c.prompt(uid, body).obj()
        assertFalse("[내 정보]" in empty["text"]!!.jsonPrimitive.content)
        assertFalse(empty["included"]!!.jsonObject["oneRm"]!!.jsonPrimitive.boolean)
        assertFalse(empty["included"]!!.jsonObject["gym"]!!.jsonPrimitive.boolean)
        assertFalse(empty["included"]!!.jsonObject["programs"]!!.jsonPrimitive.boolean)

        // 체중·프로필·1RM·헬스장·진행 프로그램
        assertEquals(HttpStatusCode.Created, c.post("/v1/body/measurements") { auth(uid); jsonBody(); setBody("""{"id":"${UUID.randomUUID()}","measuredAt":"2026-11-20T01:00:00Z","weightKg":78}""") }.status)
        assertEquals(HttpStatusCode.OK, c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"sex":"MALE","birthYear":1990}""") }.status)
        val one = c.post("/v1/exercises/$squat/one-rm") { auth(uid); jsonBody(); setBody("""{"id":"${UUID.randomUUID()}","weightKg":120,"measuredAt":"2026-11-20T03:00:00Z"}""") }
        assertEquals(HttpStatusCode.Created, one.status, one.bodyAsText())
        val loc = c.post("/v1/locations") {
            auth(uid); jsonBody()
            setBody("""{"name":"동네 헬스장","equipment":["BARBELL"],"machines":[{"name":"레그프레스","loadBasis":"PER_SIDE"},{"name":"랫풀다운","loadBasis":"STACK"}]}""")
        }
        assertEquals(HttpStatusCode.Created, loc.status, loc.bodyAsText())
        val locId = loc.obj()["id"]!!.jsonPrimitive.content
        val started = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","programId":"${com.fitlog.program.catalog.ProgramTemplates.idOf("wendler-531-bbb")}","startDate":"2026-11-02","tz":"Asia/Seoul","tm":{"squat":125,"bench":80,"deadlift":150,"ohp":50},"working":{}}""")
        }
        assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())

        // 현재 장소가 없으면 기구 줄 생략
        val noCur = c.prompt(uid, body).obj()
        assertFalse(noCur["included"]!!.jsonObject["gym"]!!.jsonPrimitive.boolean)
        assertFalse("운동 장소" in noCur["text"]!!.jsonPrimitive.content)

        // 현재 장소로 지정하면 들어간다
        transaction { UserSettingsTable.update({ UserSettingsTable.userId eq uid }) { it[currentLocationId] = UUID.fromString(locId) } }
        val full = c.prompt(uid, body).obj()
        val text = full["text"]!!.jsonPrimitive.content
        assertTrue("체중 78kg, 남성, 1990년생" in text, text)
        assertTrue("스쿼트 120kg" in text && "실측" in text, text)
        assertTrue("'동네 헬스장' 기구: 레그프레스(양쪽 원판 합계 표기), 랫풀다운(핀 숫자)" in text && "장비: 바벨" in text, text)
        assertTrue("진행 중 프로그램:" in text && "주차)" in text, text)
        val inc = full["included"]!!.jsonObject
        assertTrue(inc["oneRm"]!!.jsonPrimitive.boolean && inc["gym"]!!.jsonPrimitive.boolean && inc["programs"]!!.jsonPrimitive.boolean)

        // locationId 로 직접 지정, 남의 장소는 400
        val byId = c.prompt(uid, body.replace("\"include\"", "\"locationId\":\"$locId\",\"include\"")).obj()
        assertTrue(byId["included"]!!.jsonObject["gym"]!!.jsonPrimitive.boolean)
        val other = createUser()
        val theirs = c.post("/v1/locations") { auth(other); jsonBody(); setBody("""{"name":"남의 곳"}""") }.obj()["id"]!!.jsonPrimitive.content
        val bad = c.prompt(uid, body.replace("\"include\"", "\"locationId\":\"$theirs\",\"include\""))
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        assertEquals("locationId", bad.obj()["error"]!!.jsonObject["field"]!!.jsonPrimitive.content)

        // include 로 끄면 빠진다
        val off = c.prompt(uid, body.replace("\"oneRm\":true,\"gym\":true,\"programs\":true", "\"oneRm\":false,\"gym\":false,\"programs\":false")).obj()
        assertFalse("[내 정보]" in off["text"]!!.jsonPrimitive.content)
    }

    @Test
    fun validation_failures_are_400_with_field() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        suspend fun field(body: String): String? {
            val r = c.prompt(uid, body)
            assertEquals(HttpStatusCode.BadRequest, r.status, body)
            val e = r.obj()["error"]!!.jsonObject
            assertEquals("VALIDATION_FAILED", e["code"]!!.jsonPrimitive.content)
            return e["field"]?.jsonPrimitive?.content
        }
        assertEquals("mode", field("""{"goal":"STRENGTH","daysPerWeek":3}"""))
        assertEquals("goal", field("""{"mode":"MCP","goal":"X","daysPerWeek":3}"""))
        assertEquals("daysPerWeek", field("""{"mode":"MCP","goal":"STRENGTH","daysPerWeek":8}"""))
        assertEquals("weeks", field("""{"mode":"MCP","goal":"STRENGTH","daysPerWeek":3,"weeks":60}"""))
        assertEquals("note", field("""{"mode":"MCP","goal":"STRENGTH","daysPerWeek":3,"note":"${"x".repeat(501)}"}"""))
        // 모르는 부위는 무시되고 통과
        assertEquals(HttpStatusCode.OK, c.prompt(uid, """{"mode":"MCP","goal":"STRENGTH","daysPerWeek":3,"avoid":["TOE"]}""").status)
    }

    @Test
    fun import_prompt_fills_placeholders_and_validates_query() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val r = c.get("/v1/ai/import-prompt?tz=Asia/Seoul&today=2026-12-02") { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        val o = r.obj()
        val text = o["text"]!!.jsonPrimitive.content
        assertTrue(text.endsWith("내 요청:"))
        assertTrue("/v1/public/schema/import.json" in text && "/v1/public/schema/program.json" in text)
        assertTrue("오늘은 2026-12-02" in text && "Asia/Seoul" in text)
        assertFalse("{SCHEMA_URL}" in text || "{TODAY}" in text || "{UNIT}" in text)
        assertEquals(text.length, o["chars"]!!.jsonPrimitive.int)
        assertTrue(o["version"]!!.jsonPrimitive.content.isNotEmpty())
        // 기본값
        assertEquals(HttpStatusCode.OK, c.get("/v1/ai/import-prompt") { auth(uid) }.status)
        val badTz = c.get("/v1/ai/import-prompt?tz=Mars/Base") { auth(uid) }
        assertEquals(HttpStatusCode.BadRequest, badTz.status)
        assertEquals("tz", badTz.obj()["error"]!!.jsonObject["field"]!!.jsonPrimitive.content)
        assertEquals("today", c.get("/v1/ai/import-prompt?today=12-02") { auth(uid) }.obj()["error"]!!.jsonObject["field"]!!.jsonPrimitive.content)
    }
}
