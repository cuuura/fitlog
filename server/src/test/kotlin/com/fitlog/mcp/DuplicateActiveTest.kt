package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.session.newId
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Instance.sameProgramActive and the MCP start_program DUPLICATE_ACTIVE warning */
class DuplicateActiveTest {
    private val working = """"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120"""

    private fun sameActive(o: JsonObject) = o["sameProgramActive"]!!.jsonArray.map { it.jsonPrimitive.content }

    @Test
    fun rest_same_program_started_twice_lists_each_other_and_skips_finished() = a2Test {
        val c: HttpClient = plainClient()
        val uid = c.connect(write = true).userId
        val pid = ProgramTemplates.idOf("stronglifts-5x5")
        suspend fun start(id: String) {
            val r = c.post("/v1/program-instances") {
                auth(uid); jsonBody()
                setBody("""{"id":"$id","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{$working}}""")
            }
            assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        }
        suspend fun get(id: String) = Json.parseToJsonElement(c.get("/v1/program-instances/$id") { auth(uid) }.bodyAsText()).jsonObject

        val first = newId().toString()
        start(first)
        assertEquals(emptyList(), sameActive(get(first)))
        val second = newId().toString()
        start(second)
        assertEquals(listOf(first), sameActive(get(second)))
        assertEquals(listOf(second), sameActive(get(first)))

        // FINISHED instances are not listed
        val fin = c.patch("/v1/program-instances/$first") { auth(uid); jsonBody(); setBody("""{"status":"FINISHED"}""") }
        assertEquals(HttpStatusCode.OK, fin.status, fin.bodyAsText())
        assertEquals(emptyList(), sameActive(get(second)))
        assertEquals(emptyList(), sameActive(get(first)))
    }

    @Test
    fun mcp_start_program_twice_warns_duplicate_active() = a2Test {
        val c: HttpClient = plainClient()
        val conn = c.connect(write = true)
        val sid = c.mcpInit(conn.access)
        suspend fun call(tool: String, args: String) = c.mcpCall(conn.access, sid, tool, args).result()
        // a different startDate: an identical request would be an idempotent replay of the same import batch
        fun args(date: String) = """{"program":{"templateKey":"stronglifts-5x5"},"startDate":"$date","tz":"Asia/Seoul","working":{$working}}"""

        val r1 = call("start_program", args("2026-11-02"))
        assertFalse(r1["isError"]!!.jsonPrimitive.boolean, r1.toString())
        val id1 = r1["structuredContent"]!!.jsonObject["instanceId"]!!.jsonPrimitive.content
        fun codes(r: JsonObject) = r["structuredContent"]!!.jsonObject["warnings"]?.jsonArray.orEmpty().map { it.jsonObject["code"]!!.jsonPrimitive.content }
        assertFalse("DUPLICATE_ACTIVE" in codes(r1))

        val r2 = call("start_program", args("2026-11-09"))
        assertFalse(r2["isError"]!!.jsonPrimitive.boolean, r2.toString())
        val sc = r2["structuredContent"]!!.jsonObject
        val id2 = sc["instanceId"]!!.jsonPrimitive.content
        assertTrue(id1 != id2, "second start should create a new instance: $sc")
        val w = sc["warnings"]!!.jsonArray.map { it.jsonObject }.first { it["code"]!!.jsonPrimitive.content == "DUPLICATE_ACTIVE" }
        assertEquals(listOf(id1), w["instanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertTrue(w["message"]!!.jsonPrimitive.content.contains(id1))

        val list = call("list_program_instances", """{"status":"ACTIVE"}""")["structuredContent"]!!.jsonObject["instances"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf(id1), sameActive(list.first { it["id"]!!.jsonPrimitive.content == id2 }))
        assertEquals(listOf(id2), sameActive(list.first { it["id"]!!.jsonPrimitive.content == id1 }))
    }
}
