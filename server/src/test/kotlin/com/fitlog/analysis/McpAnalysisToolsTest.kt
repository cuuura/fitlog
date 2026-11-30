package com.fitlog.analysis

import com.fitlog.core.Ids
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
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

    @Test
    fun get_fatigue_tool_returns_the_rest_shape_for_a_read_only_connection_and_rejects_foreign_instances() = a2Test {
        startApplication()
        val c = plainClient()
        val conn = c.connect(write = false)
        val sid = c.mcpInit(conn.access)
        val uid = conn.userId
        val iid = Ids.newId().toString()
        val started = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$iid","programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","startDate":"2026-11-02","tz":"Asia/Seoul",""" +
                    """"working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
            )
        }
        assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())

        val ok = c.mcpCall(conn.access, sid, "get_fatigue", """{"instanceId":"$iid"}""").result()
        assertFalse(ok["isError"]!!.jsonPrimitive.boolean)
        val sc = ok["structuredContent"]!!.jsonObject
        assertEquals(setOf("score", "level", "recommendDeload", "deloadPercent", "reasons", "suppressed"), sc.keys)
        assertEquals(0, sc["score"]!!.jsonPrimitive.int)
        assertEquals("LOW", sc["level"]!!.jsonPrimitive.content)
        assertFalse(sc["recommendDeload"]!!.jsonPrimitive.boolean)
        assertTrue(sc["reasons"]!!.jsonArray.isEmpty())

        assertTrue(c.mcpCall(conn.access, sid, "get_fatigue", """{"instanceId":"${Ids.newId()}"}""").result()["isError"]!!.jsonPrimitive.boolean)
        assertTrue(c.mcpCall(conn.access, sid, "get_fatigue", "{}").result()["isError"]!!.jsonPrimitive.boolean)
    }
}
