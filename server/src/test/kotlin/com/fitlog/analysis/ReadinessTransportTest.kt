package com.fitlog.analysis

import com.fitlog.session.change
import com.fitlog.session.getSession
import com.fitlog.session.obj
import com.fitlog.session.pull
import com.fitlog.session.push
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
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** 세션 readiness 가 동기화·내보내기·가져오기를 오간다(contracts/v1.1/analysis.md 2절) */
class ReadinessTransportTest {
    private val t0 = "2026-11-26T10:00:00Z"

    private fun payload(extra: String = "") = """{"startedAt":"2026-11-26T09:00:00Z","endedAt":"2026-11-26T10:00:00Z","tz":"Asia/Seoul"$extra}"""

    @Test
    fun sync_push_stores_readiness_and_pull_returns_it_and_omits_it_when_absent() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val sid = newId()
        val res = c.push(uid, change("workout_session", sid, at = t0, payload = payload(""","readiness":{"sleep":4,"energy":3,"soreness":2}"""))).obj()
        assertEquals("applied", res["results"]!!.jsonArray[0].str("status"))
        val got = c.getSession(uid, sid).obj()
        assertEquals(4, got["readiness"]!!.jsonObject["sleep"]!!.jsonPrimitive.content.toInt())

        val pulled = c.pull(uid, 0).obj()["changes"]!!.jsonArray.single().jsonObject["payload"]!!.jsonObject
        val r = pulled["readiness"]!!.jsonObject
        assertEquals(listOf("4", "3", "2"), listOf("sleep", "energy", "soreness").map { r[it]!!.jsonPrimitive.content })

        // 다음 push 에서 readiness 를 빼면 지워진다(없으면 생략)
        val t1 = "2026-11-26T10:05:00Z"
        c.push(uid, change("workout_session", sid, at = t1, payload = payload()))
        assertNull(c.getSession(uid, sid).obj()["readiness"])
        assertNull(c.pull(uid, 0).obj()["changes"]!!.jsonArray.last().jsonObject["payload"]!!.jsonObject["readiness"])
    }

    @Test
    fun sync_push_rejects_out_of_range_readiness() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val sid = newId()
        val res = c.push(uid, change("workout_session", sid, at = t0, payload = payload(""","readiness":{"sleep":0,"energy":3,"soreness":2}"""))).obj()
        assertEquals("rejected", res["results"]!!.jsonArray[0].str("status"))
        assertEquals(HttpStatusCode.NotFound, c.getSession(uid, sid).status)
    }

    @Test
    fun export_includes_readiness_and_import_restores_it() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val sid = newId()
        val ex = seedExercise(uid, "CHEST")
        c.push(uid, change("workout_session", sid, at = t0, payload = payload(""","readiness":{"sleep":5,"energy":4,"soreness":1}""")))
        val se = newId()
        c.push(uid, change("session_exercise", se, at = t0, parentId = sid, payload = """{"exerciseId":"$ex","position":0}"""))
        c.push(uid, change("workout_set", newId(), at = t0, parentId = se, payload = """{"position":0,"weightKg":60,"reps":5,"completedAt":"$t0"}"""))

        val exported = c.get("/v1/export.json") { auth(uid) }
        assertEquals(HttpStatusCode.OK, exported.status)
        val bundle = Json.parseToJsonElement(exported.bodyAsText()).jsonObject
        val sj = bundle["sessions"]!!.jsonArray.single().jsonObject
        assertEquals(listOf("5", "4", "1"), listOf("sleep", "energy", "soreness").map { sj["readiness"]!!.jsonObject[it]!!.jsonPrimitive.content })

        // 다른 계정에 가져오면 같은 컨디션이 붙는다
        val other = createUser()
        val imp = c.post("/v1/imports") { auth(other); jsonBody(); setBody("""{"bundle":$bundle}""") }
        assertEquals(HttpStatusCode.Created, imp.status, imp.bodyAsText())
        val sessions = c.get("/v1/sessions") { auth(other) }.bodyAsText()
        val importedId = Json.parseToJsonElement(sessions).let { (it as? kotlinx.serialization.json.JsonArray ?: it.jsonObject["items"]!!.jsonArray) }
            .first().jsonObject["id"]!!.jsonPrimitive.content
        val back = c.getSession(other, importedId).obj()
        assertEquals(5, back["readiness"]!!.jsonObject["sleep"]!!.jsonPrimitive.content.toInt())
        assertTrue(back["readiness"]!!.jsonObject["soreness"]!!.jsonPrimitive.content == "1")

        // 범위 밖 컨디션이 든 묶음은 통째로 거절한다
        val bad = bundle.toString().replace(""""sleep":5""", """"sleep":9""")
        val badRes = c.post("/v1/imports") { auth(createUser()); jsonBody(); setBody("""{"bundle":$bad}""") }
        assertTrue(badRes.status.value in 400..499, badRes.bodyAsText())
    }
}
