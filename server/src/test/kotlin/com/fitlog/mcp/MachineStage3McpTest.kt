package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.support.auth
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage3.md 2절(MCP) */
class MachineStage3McpTest {
    private val latEx = "019b76da-4000-7000-8000-000000000001"

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        suspend fun rest(path: String) = Json.parseToJsonElement(c.get(path) { auth(uid) }.bodyAsText())
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.text() = this["content"]!!.jsonArray[0].jsonObject.str("text")

    private suspend fun Ctx.gym(vararg names: String): Map<String, String> {
        val ms = names.joinToString(",") { """{"name":"$it","kind":"PLATE_LOADED","exerciseIds":["$latEx"]}""" }
        val r = call("save_location", """{"name":"짐박스","makeCurrent":true,"machines":[$ms]}""")
        assertFalse(r.isError(), r.toString())
        return r.sc()["location"]!!.jsonObject.arr("machines").associate { it.str("name") to it.str("id") }
    }

    private suspend fun Ctx.log(hoursAgo: Long, machine: String?, w: Int) {
        val m = machine?.let { ""","machine":{"name":"$it"}""" } ?: ""
        val r = call(
            "log_session",
            """{"session":{"startedAt":"${Instant.now().minus(hoursAgo, ChronoUnit.HOURS)}"},"exercises":[]}""".let {
                """{"session":{"startedAt":"${Instant.now().minus(hoursAgo, ChronoUnit.HOURS)}","exercises":[{"exercise":{"id":"$latEx"}$m,"sets":[{"weightKg":$w,"reps":8}]}]}}"""
            },
        )
        assertEquals("SAVED", r.sc().str("status"), r.toString())
    }

    @Test
    fun records_and_progress_by_machine_name_and_id() = a2Test {
        val ctx = plainClient().ctx()
        val ms = ctx.gym("MAG 랫풀다운", "해머 랫풀다운")
        ctx.log(100, "MAG 랫풀다운", 60)
        ctx.log(50, "해머 랫풀다운", 75)
        ctx.log(10, "MAG 랫풀다운", 62)

        var r = ctx.call("get_exercise_records", """{"exerciseId":"$latEx"}""")
        assertFalse(r.isError(), r.toString())
        val rec = r.sc()["records"]!!.jsonObject
        val machines = rec.arr("machines")
        assertEquals(setOf("MAG 랫풀다운", "해머 랫풀다운"), machines.map { it.str("machineName") }.toSet())
        assertTrue(r.text().contains("기구별"), r.text())

        // 정확 일치 아님 → 부분 일치 하나('해머')
        r = ctx.call("get_exercise_records", """{"exerciseId":"$latEx","machineName":"해머"}""")
        val ham = r.sc()["records"]!!.jsonObject
        assertEquals(75.0, ham["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.content.toDouble())
        assertEquals("해머 랫풀다운", ham["bestWeight"]!!.jsonObject.str("machineName"))
        assertNull(r.sc()["note"])
        // 대소문자 무시('mag')와 machineId
        r = ctx.call("get_exercise_records", """{"exerciseId":"$latEx","machineName":"mag"}""")
        assertEquals(62.0, r.sc()["records"]!!.jsonObject["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.content.toDouble())
        r = ctx.call("get_exercise_records", """{"exerciseId":"$latEx","machineId":"${ms.getValue("해머 랫풀다운")}"}""")
        assertEquals(75.0, r.sc()["records"]!!.jsonObject["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.content.toDouble())
        // 못 찾음: 빈 결과 + note(후보 이름)
        r = ctx.call("get_exercise_records", """{"exerciseId":"$latEx","machineName":"없는기구"}""")
        assertFalse(r.isError(), r.toString())
        assertNull(r.sc()["records"]!!.jsonObject["bestWeight"])
        assertTrue(r.sc().str("note").contains("MAG 랫풀다운") && r.sc().str("note").contains("해머 랫풀다운"), r.sc().toString())
        // 둘 다 주면 오류
        assertTrue(ctx.call("get_exercise_records", """{"exerciseId":"$latEx","machineName":"mag","machineId":"none"}""").isError())

        // progress: 점마다 machineName, PR 은 기구 안에서
        r = ctx.call("get_exercise_progress", """{"exerciseId":"$latEx"}""")
        val pts = r.sc()["progress"]!!.jsonObject.arr("points")
        assertEquals(listOf("MAG 랫풀다운", "해머 랫풀다운", "MAG 랫풀다운"), pts.map { it.str("machineName") })
        assertEquals(listOf(true, true, true), pts.map { it["isWeightPr"]!!.jsonPrimitive.boolean })
        assertTrue(r.text().contains("기구별") && r.text().contains("해머 랫풀다운"), r.text())
        r = ctx.call("get_exercise_progress", """{"exerciseId":"$latEx","machineName":"해머"}""")
        assertEquals(1, r.sc()["progress"]!!.jsonObject.arr("points").size)
        r = ctx.call("get_exercise_progress", """{"exerciseId":"$latEx","machineName":"zzz"}""")
        assertEquals(0, r.sc()["progress"]!!.jsonObject.arr("points").size)
        assertNotNull(r.sc()["note"])
    }

    @Test
    fun log_one_rm_with_machine_name_unknown_machine_and_create() = a2Test {
        val ctx = plainClient().ctx()
        val ms = ctx.gym("MAG 랫풀다운", "해머 랫풀다운")
        var r = ctx.call("log_one_rm", """{"exerciseId":"$latEx","weightKg":120,"machine":{"name":"해머"}}""")
        assertEquals("SAVED", r.sc().str("status"), r.toString())
        val res = r.sc().arr("resolved")[0]
        assertEquals(ms.getValue("해머 랫풀다운"), res["machine"]!!.jsonObject.str("id"))
        assertEquals("NAME", res.str("matchedBy"))
        val list = ctx.rest("/v1/exercises/$latEx/one-rm").jsonArray[0].jsonObject
        assertEquals(ms.getValue("해머 랫풀다운"), list.str("machineId"))
        assertEquals("해머 랫풀다운", list.str("machineName"))
        // currentOneRm 은 기구와 무관
        val rec = ctx.rest("/v1/exercises/$latEx/records").jsonObject
        assertEquals(120.0, rec["currentOneRm"]!!.jsonObject["oneRmKg"]!!.jsonPrimitive.content.toDouble())

        // 못 찾음 → UNKNOWN_MACHINE 충돌(저장 안 함)
        r = ctx.call("log_one_rm", """{"exerciseId":"$latEx","weightKg":130,"machine":{"name":"스카이"}}""")
        assertEquals("NEEDS_RESOLUTION", r.sc().str("status"), r.toString())
        val conflict = r.sc().arr("conflicts").first { it.str("code") == "UNKNOWN_MACHINE" }
        assertTrue(conflict["allowed"]!!.jsonArray.map { it.jsonPrimitive.content }.containsAll(listOf("MAP_TO", "CREATE_MACHINE", "NO_MACHINE")))
        assertEquals(1, ctx.rest("/v1/exercises/$latEx/one-rm").jsonArray.size)

        // CREATE_MACHINE 로 해결: 기구 생성·연결, matchedBy CREATED
        r = ctx.call(
            "log_one_rm",
            """{"exerciseId":"$latEx","weightKg":130,"machine":{"name":"스카이"},"resolutions":{"${conflict.str("conflictId")}":{"action":"CREATE_MACHINE"}}}""",
        )
        assertEquals("SAVED", r.sc().str("status"), r.toString())
        assertEquals("CREATED", r.sc().arr("resolved")[0].str("matchedBy"))
        // 기구 없이 쓰면 기구 칸은 비어 있다
        r = ctx.call("log_one_rm", """{"exerciseId":"$latEx","weightKg":100}""")
        assertEquals("SAVED", r.sc().str("status"), r.toString())
        assertTrue(ctx.rest("/v1/exercises/$latEx/one-rm").jsonArray.any { it.jsonObject["machineId"] == null })
    }

    @Test
    fun instructions_mention_per_machine_records_and_tool_count_stays() = a2Test {
        assertTrue(INSTRUCTIONS.contains("기록·PR·추이는 기구별입니다(get_exercise_records.machines)"))
        assertTrue(INSTRUCTIONS.contains("서로 다른 기구의 무게를 비교하거나 합쳐 말하지 마세요"))
    }
}
