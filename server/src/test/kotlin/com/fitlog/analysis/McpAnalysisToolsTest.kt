package com.fitlog.analysis

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class McpAnalysisToolsTest {
    @Test
    fun recommend_accessories_tool_returns_items_and_validates_limit() = a2Test {
        startApplication()
        val c = plainClient()
        val conn = c.connect(write = false) // 읽기 전용 연결로도 호출할 수 있다
        val sid = c.mcpInit(conn.access)

        val ok = c.mcpCall(conn.access, sid, "recommend_accessories", """{"limit":3}""").result()
        assertFalse(ok["isError"]!!.jsonPrimitive.boolean)
        val sc = ok["structuredContent"]!!.jsonObject
        assertEquals(3, sc["count"]!!.jsonPrimitive.int)
        val items = sc["items"]!!.jsonArray.map { it.jsonObject }
        assertEquals(3, items.size)
        assertTrue(items.all { it["reason"]!!.jsonPrimitive.content.startsWith("최근 7일") && it["exerciseId"] != null })

        val bad = c.mcpCall(conn.access, sid, "recommend_accessories", """{"limit":99}""").result()
        assertTrue(bad["isError"]!!.jsonPrimitive.boolean)
        val unknown = c.mcpCall(conn.access, sid, "recommend_accessories", """{"locationId":"019b76da-4000-7000-8000-0000000000ff"}""").result()
        assertTrue(unknown["isError"]!!.jsonPrimitive.boolean)
    }
}
