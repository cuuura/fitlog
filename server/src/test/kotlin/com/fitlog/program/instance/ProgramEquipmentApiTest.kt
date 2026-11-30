package com.fitlog.program.instance

import com.fitlog.session.newId
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/templates-filters.md: ProgramSummary.equipment, 새 템플릿 2종 서버 동작 */
class ProgramEquipmentApiTest {
    private fun JsonObject.equipment(): List<String>? = this["equipment"]?.jsonArray?.map { it.jsonPrimitive.content }

    @Test
    fun summary_lists_union_of_required_equipment_without_slot_lifts() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val list = c.get("/v1/programs?source=TEMPLATE") { auth(uid) }.arrOf().map { it.jsonObject }
        fun eq(key: String) = list.first { it.str("templateKey") == key }.equipment()

        // 덤벨 홈 운동: 덤벨(+벤치 없음 가능), 바벨·랙 없음
        val home = eq("dumbbell-home-3day")!!
        assertTrue("DUMBBELL" in home && "BARBELL" !in home && "RACK" !in home, "$home")
        assertEquals(home.sorted(), home)
        // 5/3/1 SST: 바벨·랙·벤치 등 본운동 기구. 슬롯(밀기·당기기·다리)은 종목을 고른 뒤에만 정해져 기구에 안 들어간다
        val sst = eq("wendler-531-sst")!!
        assertTrue(sst.containsAll(listOf("BARBELL", "RACK")), "$sst")
        assertTrue("CABLE" !in sst && "MACHINE" !in sst, "$sst")
        // 맨몸 사다리: 철봉이 필요(풀업 사다리)하고 바벨은 없다
        val bw = eq("bodyweight-ladder-3day")!!
        assertTrue("PULLUP_BAR" in bw && "BARBELL" !in bw, "$bw")
        // 모든 템플릿에 필드가 있다(빈 배열일 수는 있음)
        assertTrue(list.all { it["equipment"] != null })
    }

    @Test
    fun summary_equipment_is_empty_for_custom_exercises_only_programs() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = com.fitlog.session.insertExercise(uid, "BARBELL")
        val def = com.fitlog.core.AppJson.decodeFromString<com.fitlog.engine.ProgramDefinition>(
            """{"schemaVersion":1,"name":"내것","roundingKg":2.5,"barKg":0,
              "lifts":{"squat":{"exercise":{"id":"$ex"}}},"progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},
              "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":{"type":"WORKING"}}]}]}]}""",
        )
        val pid = insertProgram(uid, def)
        val mine = c.get("/v1/programs?source=MINE") { auth(uid) }.arrOf().map { it.jsonObject }.first { it.str("id") == pid.toString() }
        assertEquals(emptyList(), mine.equipment())
    }

    @Test
    fun new_templates_are_listed_with_display_fields_and_start_without_slot_choices() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val list = c.get("/v1/programs?source=TEMPLATE") { auth(uid) }.arrOf().map { it.jsonObject }
        val iv = list.first { it.str("templateKey") == "rpe-fullbody-3day" }
        val sst = list.first { it.str("templateKey") == "wendler-531-sst" }
        assertEquals("019b76da-5000-7000-8000-00000000001a", iv.str("id"))
        assertEquals("019b76da-5000-7000-8000-00000000001b", sst.str("id"))
        for (t in listOf(iv, sst)) {
            assertNotNull(t["sessionMinutes"], t.str("name"))
            assertNotNull(t["rules"])
            assertNotNull(t.str("level"))
            assertNotNull(t.str("category"))
            assertTrue(t["aka"]!!.jsonArray.isNotEmpty())
        }
        assertEquals("wendler-531", sst.str("family"))
        assertNull(iv["totalWeeks"])

        // 4-4-8: 기준 1RM 4개만 넣으면 시작되고 계획에 RPE 목표가 나온다
        val e1 = """"e1rm":{"squat":140,"bench":100,"deadlift":180,"ohp":60}"""
        val id1 = newId()
        val r1 = c.post("/v1/program-instances") { auth(uid); jsonBody(); setBody("""{"id":"$id1","programId":"${iv.str("id")}","startDate":"2026-11-02","tz":"Asia/Seoul",$e1}""") }
        assertEquals(HttpStatusCode.Created, r1.status, r1.objOf().toString())
        val next = r1.objOf()["next"]!!.jsonObject["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertEquals(8.0, next["targetRpe"]!!.jsonPrimitive.content.toDouble())

        // SST: 슬롯을 비운 채 TM 4개만으로 시작된다. 계획의 보조 칸은 아직 안 고른 슬롯
        val tm = """"tm":{"squat":100,"bench":80,"deadlift":120,"ohp":50}"""
        val id2 = newId()
        val r2 = c.post("/v1/program-instances") { auth(uid); jsonBody(); setBody("""{"id":"$id2","programId":"${sst.str("id")}","startDate":"2026-11-02","tz":"Asia/Seoul",$tm}""") }
        assertEquals(HttpStatusCode.Created, r2.status, r2.objOf().toString())
        val exs = r2.objOf()["next"]!!.jsonObject["exercises"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("squat", "push", "pull", "legcore"), exs.map { it.str("key") })
        assertNull(exs[1]["exerciseId"])
        assertEquals("밀기", exs[1]["slot"]!!.jsonObject.str("label"))
    }
}
