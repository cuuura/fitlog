package com.fitlog.location

import com.fitlog.session.change
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.push
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** contracts/v1.2/gym-machine-stage2.md 1-1절: sync push 로 저장한 세션도 마지막 기구를 기억한다(시작 시각이 더 최근일 때만) */
class MachineStage2SyncTest {
    private suspend fun HttpClient.settings(uid: UUID) = Json.parseToJsonElement(get("/v1/me/settings") { auth(uid) }.bodyAsText()).jsonObject

    private suspend fun HttpClient.loc(uid: UUID, name: String, vararg machines: Pair<String, String>): Pair<String, Map<String, String>> {
        val ms = machines.joinToString(",") { (n, ex) -> """{"name":"$n","exerciseIds":["$ex"]}""" }
        val r = post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"$name","machines":[$ms]}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val o = Json.parseToJsonElement(r.bodyAsText()).jsonObject
        return o["id"]!!.jsonPrimitive.content to
            o["machines"]!!.let { m -> (m as kotlinx.serialization.json.JsonArray).associate { it.jsonObject["name"]!!.jsonPrimitive.content to it.jsonObject["id"]!!.jsonPrimitive.content } }
    }

    @Test
    fun sync_push_updates_last_machine_only_when_session_is_newer_and_old_shape_keeps_it() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid, "MACHINE").toString()
        val (loc, ms) = c.loc(uid, "짐박스", "A" to ex, "B" to ex)
        assertNull(c.settings(uid)["lastMachine"]?.jsonObject?.get(loc))

        fun sCh(sid: String, at: String, startedAt: String, extra: String) =
            change("workout_session", sid, "UPSERT", at, payload = """{"startedAt":"$startedAt","tz":"Asia/Seoul"$extra}""")
        fun eCh(se: String, sid: String, at: String, extra: String) =
            change("session_exercise", se, "UPSERT", at, parentId = sid, payload = """{"exerciseId":"$ex","position":0$extra}""")

        val s1 = newId(); val e1 = newId()
        c.push(uid, sCh(s1, "2026-11-20T10:00:00Z", "2026-11-20T09:00:00Z", ""","locationId":"$loc""""), eCh(e1, s1, "2026-11-20T10:00:00Z", ""","machineId":"${ms.getValue("B")}""""))
        assertEquals(ms.getValue("B"), c.settings(uid)["lastMachine"]!!.jsonObject[loc]!!.jsonObject[ex]!!.jsonPrimitive.content)

        // 더 오래된 세션(A)은 기억을 바꾸지 않는다
        val s0 = newId(); val e0 = newId()
        c.push(uid, sCh(s0, "2026-11-21T10:00:00Z", "2026-11-10T09:00:00Z", ""","locationId":"$loc""""), eCh(e0, s0, "2026-11-21T10:00:00Z", ""","machineId":"${ms.getValue("A")}""""))
        assertEquals(ms.getValue("B"), c.settings(uid)["lastMachine"]!!.jsonObject[loc]!!.jsonObject[ex]!!.jsonPrimitive.content)

        // 더 최근 세션(A)은 바꾼다
        val s2 = newId(); val e2 = newId()
        c.push(uid, sCh(s2, "2026-11-26T10:00:00Z", "2026-11-26T09:00:00Z", ""","locationId":"$loc""""), eCh(e2, s2, "2026-11-26T10:00:00Z", ""","machineId":"${ms.getValue("A")}""""))
        assertEquals(ms.getValue("A"), c.settings(uid)["lastMachine"]!!.jsonObject[loc]!!.jsonObject[ex]!!.jsonPrimitive.content)

        // 옛 모양(키 없음)으로 다시 push 해도 세션 값·기억이 그대로
        c.push(uid, sCh(s2, "2026-11-26T10:05:00Z", "2026-11-26T09:00:00Z", ""","note":"n""""), eCh(e2, s2, "2026-11-26T10:05:00Z", ""","note":"m""""))
        assertEquals(ms.getValue("A"), c.settings(uid)["lastMachine"]!!.jsonObject[loc]!!.jsonObject[ex]!!.jsonPrimitive.content)
        // 기구를 지우는 push(null)도 기억을 지우지 않는다
        c.push(uid, sCh(s2, "2026-11-26T10:10:00Z", "2026-11-26T09:00:00Z", ""","locationId":"$loc""""), eCh(e2, s2, "2026-11-26T10:10:00Z", ""","machineId":null,"machineName":null"""))
        assertEquals(ms.getValue("A"), c.settings(uid)["lastMachine"]!!.jsonObject[loc]!!.jsonObject[ex]!!.jsonPrimitive.content)
    }
}
