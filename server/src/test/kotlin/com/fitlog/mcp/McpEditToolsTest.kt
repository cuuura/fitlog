package com.fitlog.mcp

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** v1.2 AI-4 도구: get_program_analysis, update_program, edit_program_instance */
class McpEditToolsTest {
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject

    @Test
    fun analysis_update_and_edit_tools() = a2Test {
        val c: HttpClient = plainClient()
        val conn = c.connect(write = true)
        val sid = c.mcpInit(conn.access)
        suspend fun call(tool: String, args: String) = c.mcpCall(conn.access, sid, tool, args).result()
        val uid = conn.userId

        // 내 프로그램: 템플릿 정의를 복사해 만든다
        val tpl = Json.parseToJsonElement(c.get("/v1/programs/${ProgramTemplates.idOf("stronglifts-5x5")}") { auth(uid) }.bodyAsText()).jsonObject
        val def = JsonObject(tpl["definition"]!!.jsonObject.filterKeys { it != "family" && it != "variantLabel" })
        val pid = newId()
        val created = c.post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }
        assertEquals(HttpStatusCode.Created, created.status, created.bodyAsText())
        val iid = newId()
        val started = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
        }
        assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())

        val an = call("get_program_analysis", """{"instanceId":"$iid","sessions":3}""")
        assertFalse(an.isError(), an.toString())
        val a = an.sc()["analysis"]!!.jsonObject
        assertTrue(a["lifts"]!!.jsonArray.isNotEmpty())
        assertEquals(0, a["adherence"]!!.jsonObject["completed"]!!.jsonPrimitive.content.toInt())
        assertTrue(call("get_program_analysis", """{"instanceId":"${UUID.randomUUID()}"}""").isError())
        assertTrue(call("get_program_analysis", """{"instanceId":"$iid","sessions":99}""").isError())

        // update_program
        val renamed = call("update_program", """{"programId":"$pid","definition":$def,"name":"AI 수정본"}""")
        assertFalse(renamed.isError(), renamed.toString())
        assertEquals("AI 수정본", renamed.sc()["program"]!!.jsonObject["name"]!!.jsonPrimitive.content)
        assertEquals(listOf(iid), renamed.sc()["program"]!!.jsonObject["activeInstanceIds"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertTrue(call("update_program", """{"programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","definition":$def}""").isError())

        // edit_program_instance: definition / swap, 둘 다·둘 다 없음은 오류
        val newDef = JsonObject(def + ("name" to JsonPrimitive("진행 중 수정")))
        val edited = call("edit_program_instance", """{"instanceId":"$iid","definition":$newDef}""")
        assertFalse(edited.isError(), edited.toString())
        assertEquals("진행 중 수정", edited.sc()["instance"]!!.jsonObject["name"]!!.jsonPrimitive.content)
        // v1.2 start-from-1rm: 응답에 다음 회차 처방과 요약 text
        assertTrue(edited.sc()["nextSession"]!!.jsonObject["exercises"]!!.jsonArray.isNotEmpty())
        assertTrue(edited["content"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content.contains("다음 회차"))
        val ex = insertExercise(null, "BARBELL")
        val swapped = call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"squat","exerciseId":"$ex"}}""")
        assertFalse(swapped.isError(), swapped.toString())
        val squat = swapped.sc()["instance"]!!.jsonObject["next"]!!.jsonObject["exercises"]!!.jsonArray
            .map { it.jsonObject }.first { it["key"]!!.jsonPrimitive.content == "squat" }
        assertEquals(ex.toString(), squat["exerciseId"]!!.jsonPrimitive.content)
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid"}""").isError())
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","definition":$newDef,"swap":{"liftKey":"squat","exerciseId":"$ex"}}""").isError())
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","swap":{"liftKey":"nope","exerciseId":"$ex"}}""").isError())
    }

    @Test
    fun edit_program_instance_schedule_only_and_combined_shapes() = a2Test {
        val c: HttpClient = plainClient()
        val conn = c.connect(write = true)
        val sid = c.mcpInit(conn.access)
        suspend fun call(tool: String, args: String) = c.mcpCall(conn.access, sid, tool, args).result()
        val uid = conn.userId
        val tpl = Json.parseToJsonElement(c.get("/v1/programs/${ProgramTemplates.idOf("stronglifts-5x5")}") { auth(uid) }.bodyAsText()).jsonObject
        val def = JsonObject(tpl["definition"]!!.jsonObject.filterKeys { it != "family" && it != "variantLabel" })
        val pid = newId()
        assertEquals(HttpStatusCode.Created, c.post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }.status)
        val iid = newId()
        val started = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
        }
        assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())

        // 일정만: 요일 + 정책
        val s1 = call("edit_program_instance", """{"instanceId":"$iid","weekdays":{"A":"MON","B":"THU"},"skipPolicy":"FIXED_DATE"}""")
        assertFalse(s1.isError(), s1.toString())
        val sch = s1.sc()["schedule"]!!.jsonObject
        assertEquals("FIXED_DATE", sch["skipPolicy"]!!.jsonPrimitive.content)
        assertEquals("MON", sch["weekdays"]!!.jsonObject["A"]!!.jsonPrimitive.content)
        assertEquals("THU", sch["weekdays"]!!.jsonObject["B"]!!.jsonPrimitive.content)
        val up = sch["upcoming"]!!.jsonArray.map { it.jsonObject }
        assertEquals(4, up.size)
        assertTrue(up.all { it["date"] != null && it["dayKey"] != null && it["dayName"] != null })
        val text = s1["content"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content
        assertTrue(text.contains("요일: A 월 · B 목") && text.contains("요일 고정") && text.contains("다음 예정:"), text)
        assertEquals("FIXED_DATE", s1.sc()["instance"]!!.jsonObject["skipPolicy"]!!.jsonPrimitive.content)

        // list_program_instances 에 정책과 날별 요일이 보인다
        val listed = call("list_program_instances", "{}").sc()["instances"]!!.jsonArray.map { it.jsonObject }.first { it["id"]!!.jsonPrimitive.content == iid }
        assertEquals("FIXED_DATE", listed["skipPolicy"]!!.jsonPrimitive.content)
        assertEquals("MON", listed["weekdays"]!!.jsonObject["A"]!!.jsonPrimitive.content)

        // 일정만: SHIFT 로 돌리면 date 없음
        val s2 = call("edit_program_instance", """{"instanceId":"$iid","skipPolicy":"SHIFT"}""")
        assertFalse(s2.isError(), s2.toString())
        assertTrue(s2.sc()["schedule"]!!.jsonObject["upcoming"]!!.jsonArray.all { it.jsonObject["date"] == null })

        // 잘못된 요일·중복·모르는 날 키
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","weekdays":{"A":"THU"}}""").isError())
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","weekdays":{"Z":"TUE"}}""").isError())
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","weekdays":{"A":"MONDAY"}}""").isError())

        // swap 과는 함께 못 쓴다
        val ex = insertExercise(null, "BARBELL")
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","weekdays":{"A":"TUE"},"swap":{"liftKey":"squat","exerciseId":"$ex"}}""").isError())
        assertTrue(call("edit_program_instance", """{"instanceId":"$iid","skipPolicy":"SHIFT","swap":{"liftKey":"squat","exerciseId":"$ex"}}""").isError())

        // definition + weekdays + skipPolicy 한 번에
        val both = call("edit_program_instance", """{"instanceId":"$iid","definition":$def,"weekdays":{"A":"TUE","B":"FRI"},"skipPolicy":"FIXED_DATE"}""")
        assertFalse(both.isError(), both.toString())
        val bs = both.sc()["schedule"]!!.jsonObject
        assertEquals("FIXED_DATE", bs["skipPolicy"]!!.jsonPrimitive.content)
        assertEquals("TUE", bs["weekdays"]!!.jsonObject["A"]!!.jsonPrimitive.content)
        assertEquals("FRI", bs["weekdays"]!!.jsonObject["B"]!!.jsonPrimitive.content)
        assertTrue(both.sc()["nextSession"]!!.jsonObject["exercises"]!!.jsonArray.isNotEmpty())
        // AI 가 요일을 안 적은 정의를 보내도 진행의 요일은 지워지지 않는다(instance-weekdays.md 4절)
        fun stripped(rename: Boolean) = JsonObject(def + ("days" to kotlinx.serialization.json.JsonArray(def["days"]!!.jsonArray.map { d ->
            JsonObject(d.jsonObject.filterKeys { it != "weekday" }.mapValues { (k, v) ->
                if (rename && k == "key") kotlinx.serialization.json.JsonPrimitive(v.jsonPrimitive.content + "1") else v
            })
        })))
        val kept = call("edit_program_instance", """{"instanceId":"$iid","definition":${stripped(false)}}""")
        assertFalse(kept.isError(), kept.toString())
        val l2 = call("list_program_instances", "{}").sc()["instances"]!!.jsonArray.map { it.jsonObject }.first { it["id"]!!.jsonPrimitive.content == iid }
        assertEquals("TUE", l2["weekdays"]!!.jsonObject["A"]!!.jsonPrimitive.content)
        assertEquals("FRI", l2["weekdays"]!!.jsonObject["B"]!!.jsonPrimitive.content)
        // 같은 프로그램(요일 없음)을 요일 없이 다시 시작하면 직전 진행의 요일을 이어받는다
        assertFalse(call("update_program", """{"programId":"$pid","definition":${stripped(false)}}""").isError())
        val iid2 = newId()
        val again = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$iid2","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
        }
        assertEquals(HttpStatusCode.Created, again.status, again.bodyAsText())
        val w2 = Json.parseToJsonElement(again.bodyAsText()).jsonObject["weekdays"]!!.jsonObject
        assertEquals("TUE", w2["A"]!!.jsonPrimitive.content)
        assertEquals("FRI", w2["B"]!!.jsonPrimitive.content)
        // MCP start_program 도 같은 규칙(가져오기 경로)
        val st = call("start_program", """{"program":{"id":"$pid"},"startDate":"2026-11-02","working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""")
        assertFalse(st.isError(), st.toString())
        val newest = call("list_program_instances", "{}").sc()["instances"]!!.jsonArray.map { it.jsonObject }
            .filter { it["id"]!!.jsonPrimitive.content !in setOf(iid, iid2) }
        assertTrue(newest.isNotEmpty() && newest.all { it["weekdays"]!!.jsonObject["A"]?.jsonPrimitive?.content == "TUE" }, newest.toString())
        // saveToProgram: 원본의 기본 요일로도 저장 → 원본 정의에 요일이 들어가고 진행은 '원본이 바뀜'이 되지 않는다
        val saved = call("edit_program_instance", """{"instanceId":"$iid2","weekdays":{"A":"WED","B":"SAT"},"saveToProgram":true}""")
        assertFalse(saved.isError(), saved.toString())
        assertEquals(false, saved.sc()["instance"]!!.jsonObject["stale"]!!.jsonPrimitive.content.toBoolean())
        val pd = Json.parseToJsonElement(c.get("/v1/programs/$pid") { auth(uid) }.bodyAsText()).jsonObject["definition"]!!.jsonObject["days"]!!.jsonArray
        assertEquals(listOf("WED", "SAT"), pd.map { it.jsonObject["weekday"]!!.jsonPrimitive.content })
        // 날 키가 통째로 바뀌어도(A·B → A1·B1) 순서대로 옮겨진다
        val renamed = call("edit_program_instance", """{"instanceId":"$iid","definition":${stripped(true)}}""")
        assertFalse(renamed.isError(), renamed.toString())
        val l3 = call("list_program_instances", "{}").sc()["instances"]!!.jsonArray.map { it.jsonObject }.first { it["id"]!!.jsonPrimitive.content == iid }
        assertEquals("TUE", l3["weekdays"]!!.jsonObject["A1"]!!.jsonPrimitive.content)
        assertEquals("FRI", l3["weekdays"]!!.jsonObject["B1"]!!.jsonPrimitive.content)
    }
}
