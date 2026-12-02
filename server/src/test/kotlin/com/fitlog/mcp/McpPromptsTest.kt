package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.json
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.mcpPost
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** contracts/v1.2/ai-program-prompt.md 3절 */
class McpPromptsTest {
    private fun getBody(name: String, args: String? = null) =
        """{"jsonrpc":"2.0","id":5,"method":"prompts/get","params":{"name":"$name"${if (args != null) ""","arguments":$args""" else ""}}}"""

    private fun JsonObject.promptText() =
        result()["messages"]!!.jsonArray[0].jsonObject["content"]!!.jsonObject["text"]!!.jsonPrimitive.content

    @Test
    fun initialize_advertises_prompts_and_keeps_tools() = a2Test {
        val c = plainClient()
        val conn = c.connect()
        val r = c.mcpPost(conn.access, null, """{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}""").json().result()
        val caps = r["capabilities"]!!.jsonObject
        assertTrue(caps.containsKey("tools"))
        assertFalse(caps["prompts"]!!.jsonObject["listChanged"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun prompts_list_has_make_program_with_seven_optional_arguments() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = false) // 읽기 권한이면 충분
        val sid = c.mcpInit(conn.access)
        val res = c.mcpPost(conn.access, sid, """{"jsonrpc":"2.0","id":2,"method":"prompts/list"}""")
        assertEquals(HttpStatusCode.OK, res.status)
        val p = res.json().result()["prompts"]!!.jsonArray.single().jsonObject
        assertEquals("make_program", p["name"]!!.jsonPrimitive.content)
        assertEquals("운동 프로그램 만들기", p["title"]!!.jsonPrimitive.content)
        val args = p["arguments"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("goal", "days_per_week", "weeks", "minutes", "level", "avoid", "note"), args.map { it["name"]!!.jsonPrimitive.content })
        assertTrue(args.none { it["required"]!!.jsonPrimitive.boolean })
    }

    @Test
    fun prompts_get_builds_mcp_text_from_lenient_arguments() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = false)
        val sid = c.mcpInit(conn.access)
        val full = c.mcpPost(
            conn.access, sid,
            getBody("make_program", """{"goal":"근비대","days_per_week":"4","weeks":"8","minutes":"75","level":"초급","avoid":"어깨, knee 허리통증 오른쪽","note":"턱걸이 꼭"}"""),
        ).json()
        val text = full.promptText()
        assertEquals("user", full.result()["messages"]!!.jsonArray[0].jsonObject["role"]!!.jsonPrimitive.content)
        assertTrue("validate_program" in text && "preview_program" in text)
        assertTrue("- 목표: 근비대" in text, text)
        assertTrue("주당 4회, 한 번에 75분 이내, 8주 (끝나면 멈춤)" in text, text)
        assertTrue("- 경력: 초급(6개월~2년)" in text)
        assertTrue("- 피할 곳: 어깨, 무릎, 허리. 자세히: 어깨, knee 허리통증 오른쪽" in text, text)
        assertTrue("- 추가 요청: 턱걸이 꼭" in text)
        assertFalse("[내 정보]" in text)

        // 영어 목표, 범위 밖 숫자는 기본값, 인자 없이도 동작
        val eng = c.mcpPost(conn.access, sid, getBody("make_program", """{"goal":"HYPERTROPHY","days_per_week":"9","weeks":99,"minutes":"5"}""")).json().promptText()
        assertTrue("근비대" in eng && "주당 3회, 기간 없이 반복" in eng, eng)
        assertFalse("분 이내" in eng)
        val none = c.mcpPost(conn.access, sid, getBody("make_program")).json().promptText()
        assertTrue("- 목표: 근력" in none && "주당 3회" in none)
        for ((raw, expect) in listOf("둘 다" to "근력과 근비대", "체력" to "체력·건강", "both" to "근력과 근비대", "general" to "체력·건강", "엉뚱한 값" to "근력 (")) {
            val t = c.mcpPost(conn.access, sid, getBody("make_program", """{"goal":"$raw"}""")).json().promptText()
            assertTrue("- 목표: $expect" in t, "$raw -> $t")
        }
    }

    @Test
    fun unknown_prompt_is_invalid_params_and_missing_name_too() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = false)
        val sid = c.mcpInit(conn.access)
        val unknown = c.mcpPost(conn.access, sid, getBody("nope")).json()
        assertEquals(-32602, unknown["error"]!!.jsonObject["code"]!!.jsonPrimitive.content.toInt())
        val noName = c.mcpPost(conn.access, sid, """{"jsonrpc":"2.0","id":3,"method":"prompts/get","params":{}}""").json()
        assertEquals(-32602, noName["error"]!!.jsonObject["code"]!!.jsonPrimitive.content.toInt())
        assertNotNull(unknown["error"])
    }

    @Test
    fun prompts_calls_share_the_tool_rate_limit() = a2Test {
        val c = plainClient()
        val conn = c.connect(write = false)
        val sid = c.mcpInit(conn.access)
        var limited = false
        repeat(70) {
            val j = c.mcpPost(conn.access, sid, """{"jsonrpc":"2.0","id":9,"method":"prompts/list"}""").json()
            if (j["error"]?.jsonObject?.get("code")?.jsonPrimitive?.content == "-32029") limited = true
        }
        assertTrue(limited)
    }

    @Test
    fun argument_parsing_helpers() {
        assertEquals(listOf("SHOULDER", "KNEE", "LOWER_BACK", "NECK"), parseAvoid("어깨, knee 허리통증 neck 모름"))
        assertEquals(listOf("LOWER_BACK"), parseAvoid("lower back"))
        assertEquals(emptyList(), parseAvoid(null))
        assertEquals(listOf("ELBOW", "WRIST", "HIP", "ANKLE"), parseAvoid("팔꿈치/손목·고관절 발목"))
    }
}
