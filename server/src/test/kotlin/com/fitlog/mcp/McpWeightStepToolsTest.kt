package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.insertExercise
import io.ktor.client.HttpClient
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** contracts/v1.2/prescription-guard.md 1-3: set_exercise_weight_steps */
class McpWeightStepToolsTest {
    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    @Test
    fun set_exercise_weight_steps_saves_previews_merges_and_validates() = a2Test {
        val ctx = plainClient().ctx()
        val other = plainClient().ctx()
        val bench = "019b76da-4000-7000-8000-000000000003"
        val mine = insertExercise(ctx.conn.userId, "MACHINE").toString()
        val foreign = insertExercise(other.conn.userId, "MACHINE").toString()

        val r = ctx.call(
            "set_exercise_weight_steps",
            """{"steps":{"$mine":{"mode":"SEGMENTS","segments":[{"from":15,"to":50,"step":5},{"from":60,"to":170,"step":10}]},"$bench":{"mode":"LIST","unit":"LB","values":[10,12,14]}}}""",
        )
        assertFalse(r.isError(), r.toString())
        val changed = r.sc()["changed"]!!.jsonObject
        assertEquals(listOf(15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 60.0, 70.0), changed[mine]!!.jsonObject["preview"]!!.jsonArray.map { it.jsonPrimitive.double })
        assertEquals("KG", changed[mine]!!.jsonObject["unit"]!!.jsonPrimitive.content)
        assertEquals("LB", changed[bench]!!.jsonObject["unit"]!!.jsonPrimitive.content)
        assertEquals(listOf(10.0, 12.0, 14.0), changed[bench]!!.jsonObject["preview"]!!.jsonArray.map { it.jsonPrimitive.double })

        val profile = ctx.call("get_profile").sc()["exerciseWeightSteps"]!!.jsonObject
        assertEquals(setOf(mine, bench), profile.keys)

        // 병합: null 은 삭제, 적지 않은 종목은 그대로
        val del = ctx.call("set_exercise_weight_steps", """{"steps":{"$bench":null}}""")
        assertTrue(del.sc()["changed"]!!.jsonObject[bench]!!.jsonObject["deleted"]!!.jsonPrimitive.boolean)
        assertEquals(setOf(mine), del.sc()["exerciseWeightSteps"]!!.jsonObject.keys)

        // 검증 오류: 겹치는 구간, 보이지 않는 종목, 잘못된 id, 빈 객체. 아무것도 바뀌지 않는다
        for (bad in listOf(
            """{"steps":{"$mine":{"mode":"SEGMENTS","segments":[{"from":15,"to":50,"step":5},{"from":40,"to":90,"step":10}]}}}""",
            """{"steps":{"$foreign":{"mode":"STEP","step":5}}}""",
            """{"steps":{"${UUID.randomUUID()}":{"mode":"STEP","step":5}}}""",
            """{"steps":{"nope":{"mode":"STEP","step":5}}}""",
            """{"steps":{"$mine":{"mode":"STEP"}}}""",
            """{"steps":{}}""", """{}""",
        )) assertTrue(ctx.call("set_exercise_weight_steps", bad).isError(), bad)
        assertEquals(setOf(mine), ctx.call("get_profile").sc()["exerciseWeightSteps"]!!.jsonObject.keys)
        assertEquals(emptySet(), other.call("get_profile").sc()["exerciseWeightSteps"]!!.jsonObject.keys)
    }
}
