package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.insertExercise
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** contracts/v1.2/gym-registration-fixes2.md: PER_ARM, 장비·기구 목록 상태(equipmentStatus·machinesStatus), 점검 목록 */
class GymListStatusTest {
    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        val uid: UUID get() = conn.userId
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.loc() = this["structuredContent"]!!.jsonObject["location"]!!.jsonObject
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.items(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.review(code: String) = items("reviewItems").filter { it.str("code") == code }
    private fun JsonObject.machine(name: String) = items("machines").first { it.str("name") == name }
    private suspend fun HttpResponse.obj(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject

    @Test
    fun per_arm_roundtrip_other_values_still_400_and_iso_lateral_basis_review() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val ex = insertExercise(ctx.uid, "MACHINE").toString()
        val r = ctx.call(
            "save_location",
            """{"name":"짐","machines":[{"name":"MTS","kind":"PLATE_LOADED","isoLateral":true,"loadBasis":"PER_ARM","exerciseIds":["$ex"]},""" +
                """{"name":"해머","isoLateral":true,"loadBasis":"PER_SIDE"},{"name":"TL","isoLateral":true,"loadBasis":"TOTAL"},{"name":"일반","loadBasis":"PER_SIDE"}]}""",
        )
        assertFalse(r.isError(), r.toString())
        assertEquals("PER_ARM", r.loc().machine("MTS").str("loadBasis"))
        val basis = r.loc().review("ISO_LATERAL_BASIS")
        assertEquals(setOf(r.loc().machine("해머").str("id"), r.loc().machine("TL").str("id")), basis.map { it.str("machineId") }.toSet())
        assertTrue(basis.all { "PER_ARM" in it.str("message") })

        // REST 왕복, 다른 값은 400
        val id = r.loc().str("id")
        val m = c.put("/v1/locations/$id") {
            auth(ctx.uid); jsonBody(); setBody("""{"name":"짐","machines":[{"name":"MTS","loadBasis":"PER_ARM"}]}""")
        }
        assertEquals(HttpStatusCode.OK, m.status, m.bodyAsText())
        assertEquals("PER_ARM", m.obj().machine("MTS").str("loadBasis"))
        val bad = c.put("/v1/locations/$id") { auth(ctx.uid); jsonBody(); setBody("""{"name":"짐","machines":[{"name":"MTS","loadBasis":"PER_LEG"}]}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
    }

    @Test
    fun mcp_equipment_defaults_partial_and_rest_keeps_sent_or_existing_status() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        // 새 장소 기본 UNKNOWN, 응답에 항상 두 필드
        val bare = ctx.call("save_location", """{"name":"빈 곳"}""")
        assertEquals("UNKNOWN", bare.loc().str("equipmentStatus"))
        assertEquals("UNKNOWN", bare.loc().str("machinesStatus"))
        // MCP 가 equipment 를 보내면 PARTIAL, 안 보낸 호출은 유지
        val id = bare.loc().str("id")
        assertEquals("PARTIAL", ctx.call("save_location", """{"id":"$id","equipment":["BARBELL","RACK"]}""").loc().str("equipmentStatus"))
        assertEquals("PARTIAL", ctx.call("save_location", """{"id":"$id","name":"이름만"}""").loc().str("equipmentStatus"))
        // 명시하면 그 값
        assertEquals("COMPLETE", ctx.call("save_location", """{"id":"$id","equipment":["BARBELL"],"equipmentStatus":"COMPLETE"}""").loc().str("equipmentStatus"))
        // 이미 COMPLETE 인데 MCP 가 장비를 다시 보내면 PARTIAL(AI 가 바꾼 목록은 사용자가 다시 확인)
        assertEquals("PARTIAL", ctx.call("save_location", """{"id":"$id","equipment":["BARBELL","BENCH"]}""").loc().str("equipmentStatus"))

        // REST: 보낸 값 / 안 보내면 그대로
        val made = c.post("/v1/locations") { auth(ctx.uid); jsonBody(); setBody("""{"name":"앱","equipment":["BARBELL"],"equipmentStatus":"COMPLETE","machinesStatus":"PARTIAL"}""") }.obj()
        assertEquals("COMPLETE", made.str("equipmentStatus"))
        assertEquals("PARTIAL", made.str("machinesStatus"))
        val put = c.put("/v1/locations/${made.str("id")}") { auth(ctx.uid); jsonBody(); setBody("""{"name":"앱","equipment":["BARBELL","RACK"]}""") }.obj()
        assertEquals("COMPLETE", put.str("equipmentStatus"))
        assertEquals("PARTIAL", put.str("machinesStatus"))
        assertEquals(HttpStatusCode.BadRequest, c.put("/v1/locations/${made.str("id")}") { auth(ctx.uid); jsonBody(); setBody("""{"name":"앱","equipmentStatus":"ALL"}""") }.status)
    }

    @Test
    fun mcp_machine_upsert_sets_partial_but_keeps_complete_and_copy_copies_statuses() = a2Test {
        val c = plainClient()
        val ctx = c.ctx()
        val made = ctx.call("save_location", """{"name":"A","machines":[{"name":"기구1"}]}""")
        val id = made.loc().str("id")
        assertEquals("PARTIAL", made.loc().str("machinesStatus"))
        // 사용자가 전부라고 확인(COMPLETE) 후 MCP 가 기구를 upsert 해도 COMPLETE 유지
        assertEquals("COMPLETE", ctx.call("save_location", """{"id":"$id","machinesStatus":"COMPLETE"}""").loc().str("machinesStatus"))
        assertEquals("COMPLETE", ctx.call("save_location", """{"id":"$id","machines":[{"name":"기구2"}]}""").loc().str("machinesStatus"))
        // 기구를 안 건드리면 그대로
        assertEquals("COMPLETE", ctx.call("save_location", """{"id":"$id","name":"A2"}""").loc().str("machinesStatus"))

        // 복제는 상태도 복사
        ctx.call("save_location", """{"id":"$id","equipment":["BARBELL"],"equipmentStatus":"COMPLETE"}""")
        val copy = ctx.call("save_location", """{"name":"B","copyFromLocationId":"$id"}""")
        assertEquals("COMPLETE", copy.loc().str("machinesStatus"))
        assertEquals("COMPLETE", copy.loc().str("equipmentStatus"))
        // list_locations 에도 필드가 있다
        val listed = ctx.call("list_locations")["structuredContent"]!!.jsonObject.items("locations").first { it.str("id") == id }
        assertEquals("COMPLETE", listed.str("machinesStatus"))
        assertEquals("COMPLETE", listed.str("equipmentStatus"))
    }

    @Test
    fun equipment_and_machines_partial_review_items_follow_status() = a2Test {
        val ctx = plainClient().ctx()
        val r = ctx.call("save_location", """{"name":"짐","equipment":["BARBELL"],"machines":[{"name":"기구1"}]}""")
        assertEquals(1, r.loc().review("EQUIPMENT_PARTIAL").size)
        assertEquals(1, r.loc().review("MACHINES_PARTIAL").size)
        val id = r.loc().str("id")
        val done = ctx.call("save_location", """{"id":"$id","equipmentStatus":"COMPLETE","machinesStatus":"COMPLETE"}""")
        assertTrue(done.loc().review("EQUIPMENT_PARTIAL").isEmpty())
        assertTrue(done.loc().review("MACHINES_PARTIAL").isEmpty())
        // UNKNOWN 도 항목을 만든다. 장비·기구가 비어 있으면 만들지 않는다
        val unk = ctx.call("save_location", """{"id":"$id","equipmentStatus":"UNKNOWN","machinesStatus":"UNKNOWN"}""")
        assertEquals(1, unk.loc().review("EQUIPMENT_PARTIAL").size)
        assertEquals(1, unk.loc().review("MACHINES_PARTIAL").size)
        val empty = ctx.call("save_location", """{"name":"빈"}""")
        assertTrue(empty.loc().review("EQUIPMENT_PARTIAL").isEmpty())
        assertTrue(empty.loc().review("MACHINES_PARTIAL").isEmpty())
    }
}
