package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.exJson
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
import io.ktor.client.HttpClient
import io.ktor.http.HttpStatusCode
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
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/precision-stage3.md 1절: MCP 무게 의미(set_exercise_units meanings, create_exercise, 응답, 안내문, 요약) */
class McpWeightMeaningTest {
    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    private val pullupMachine = "019b76da-4000-7000-8000-00000000003b"

    private suspend fun Ctx.meaningOf(id: String): String? =
        call("search_exercises", """{"limit":100}""").sc()["exercises"]!!.jsonArray
            .map { it.jsonObject }.firstOrNull { it["id"]!!.jsonPrimitive.content == id }?.get("weightMeaning")?.jsonPrimitive?.content

    @Test
    fun meanings_are_set_via_set_exercise_units_and_show_in_profile_and_search() = a2Test {
        val ctx = plainClient().ctx()
        val bench = "019b76da-4000-7000-8000-000000000003"
        assertEquals("ASSISTED", ctx.call("search_exercises", """{"query":"어시스트","limit":100}""").sc()["exercises"]!!.jsonArray
            .map { it.jsonObject }.first { it["id"]!!.jsonPrimitive.content == pullupMachine }["weightMeaning"]!!.jsonPrimitive.content)

        val r = ctx.call("set_exercise_units", """{"meanings":{"$pullupMachine":"NORMAL","$bench":"ASSISTED"}}""")
        assertFalse(r.isError(), r.toString())
        val out = r.sc()["exerciseWeightMeanings"]!!.jsonObject
        assertEquals("NORMAL", out[pullupMachine]!!.jsonPrimitive.content)
        assertEquals("ASSISTED", out[bench]!!.jsonPrimitive.content)
        assertNull(ctx.meaningOf(pullupMachine))
        assertEquals("ASSISTED", ctx.meaningOf(bench))
        assertEquals(setOf(pullupMachine, bench), ctx.call("get_profile").sc()["exerciseWeightMeanings"]!!.jsonObject.keys)

        // merge-patch: null 은 기본값으로 복귀, units 와 같이 보내도 된다
        val back = ctx.call("set_exercise_units", """{"units":{"$bench":"LB"},"meanings":{"$pullupMachine":null,"$bench":null}}""")
        assertFalse(back.isError(), back.toString())
        assertEquals(emptySet(), back.sc()["exerciseWeightMeanings"]!!.jsonObject.keys)
        assertEquals("LB", back.sc()["exerciseUnits"]!!.jsonObject[bench]!!.jsonPrimitive.content)
        assertEquals("ASSISTED", ctx.meaningOf(pullupMachine))

        // 잘못된 값·빈 입력은 오류
        for (bad in listOf(
            """{"meanings":{"$bench":"PER_SIDE"}}""", """{"meanings":{"nope":"ASSISTED"}}""",
            """{"meanings":{"${UUID.randomUUID()}":"ASSISTED"}}""", """{}""", """{"units":{},"meanings":{}}""",
        )) assertTrue(ctx.call("set_exercise_units", bad).isError(), bad)
    }

    @Test
    fun create_exercise_accepts_weight_meaning_and_instructions_mention_it() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val r = ctx.call("create_exercise", """{"nameKo":"내 보조 딥","type":"MACHINE","primaryMuscle":"TRICEPS","weightMeaning":"ASSISTED"}""")
        assertFalse(r.isError(), r.toString())
        val found = ctx.call("search_exercises", """{"query":"내보조딥"}""").sc()["exercises"]!!.jsonArray.map { it.jsonObject }
        assertEquals("ASSISTED", found.single()["weightMeaning"]!!.jsonPrimitive.content)
        assertTrue(INSTRUCTIONS.contains("PER_HAND") && INSTRUCTIONS.contains("ASSISTED"))
        val bad = ctx.call("create_exercise", """{"nameKo":"이상한 종목","type":"MACHINE","primaryMuscle":"TRICEPS","weightMeaning":"PER_SIDE"}""")
        assertTrue(bad.isError(), bad.toString())
    }

    private fun done(w: String, r: String, position: Int) =
        setJson(position = position, weightKg = w, reps = r, completed = false, extra = """"completedAt":"2026-11-20T10:05:00Z"""")

    @Test
    fun training_summary_excludes_assisted_volume_and_uses_lowest_assistance() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val bench = "019b76da-4000-7000-8000-000000000003"
        val sid = newId()
        val res = c.putSession(
            ctx.conn.userId, sid,
            sessionJson(
                id = sid, startedAt = "2026-11-20T10:00:00Z", endedAt = "2026-11-20T11:00:00Z",
                exercises = listOf(
                    exJson(exerciseId = UUID.fromString(pullupMachine), sets = listOf(done("40", "8", 0), done("25", "5", 1), done("30", "6", 2))),
                    exJson(exerciseId = UUID.fromString(bench), sets = listOf(done("60", "5", 0))),
                ),
            ),
        )
        assertEquals(HttpStatusCode.OK, res.status)
        val sum = ctx.call("get_training_summary", """{"from":"2026-11-01","to":"2026-11-30"}""").sc()["exercises"]!!.jsonArray.map { it.jsonObject }
        val pull = sum.first { it["exerciseId"]!!.jsonPrimitive.content == pullupMachine }
        assertEquals(0.0, pull["volumeKg"]!!.jsonPrimitive.double)
        assertEquals(25.0, pull["maxWeightKg"]!!.jsonPrimitive.double)
        assertEquals(true, pull["lowerIsBetter"]!!.jsonPrimitive.boolean)
        assertNull(pull["bestE1rmKg"])
        val b = sum.first { it["exerciseId"]!!.jsonPrimitive.content == bench }
        assertEquals(300.0, b["volumeKg"]!!.jsonPrimitive.double)
        assertNull(b["lowerIsBetter"])
        // 보조 종목 기록 요약
        val rec = ctx.call("get_exercise_records", """{"exerciseId":"$pullupMachine"}""").sc()["records"]!!.jsonObject
        assertEquals(25.0, rec["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.double)
        assertEquals(true, rec["lowerIsBetter"]!!.jsonPrimitive.boolean)
    }
}
