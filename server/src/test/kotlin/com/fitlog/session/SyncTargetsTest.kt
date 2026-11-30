package com.fitlog.session

import com.fitlog.core.AppJson
import com.fitlog.core.ProgramInstances
import com.fitlog.engine.ProgramDefinition
import com.fitlog.program.instance.getInstance
import com.fitlog.program.instance.insertProgram
import com.fitlog.program.instance.linkedSessionJson
import com.fitlog.program.instance.objOf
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
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/sync-targets.md: 세트 목표 5필드 왕복·검증, 끝난 프로그램 결과 */
class SyncTargetsTest {
    private val t0 = "2026-11-26T10:00:00Z"
    private val fields = """"targetRpe":8.5,"targetDurationSec":45,"targetDurationMaxSec":60,"totalRepsMin":50,"totalRepsMax":100"""

    private fun check(s: JsonObject) {
        assertEquals("8.5", s.str("targetRpe")); assertEquals("45", s.str("targetDurationSec")); assertEquals("60", s.str("targetDurationMaxSec"))
        assertEquals("50", s.str("totalRepsMin")); assertEquals("100", s.str("totalRepsMax"))
    }

    @Test
    fun target_fields_roundtrip_via_put_sync_pull_and_export() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid)

        val sid = newId()
        val r = c.putSession(uid, sid, sessionJson(sid, exercises = listOf(exJson(exerciseId = ex, sets = listOf(setJson(extra = fields))))))
        assertEquals(HttpStatusCode.OK, r.status)
        check(r.obj()["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject)
        check(c.getSession(uid, sid).obj()["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject)

        val sid2 = newId(); val se = newId(); val set = newId()
        val res = c.push(
            uid,
            change("workout_session", sid2, "UPSERT", t0, payload = """{"startedAt":"2026-11-26T10:00:00Z","tz":"Asia/Seoul"}"""),
            change("session_exercise", se, "UPSERT", t0, parentId = sid2, payload = """{"exerciseId":"$ex","position":0}"""),
            change("workout_set", set, "UPSERT", t0, parentId = se, payload = """{"position":0,$fields}"""),
        ).obj()["results"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("applied", "applied", "applied"), res.map { it.str("status") })
        val pulled = c.pull(uid, 0).obj()["changes"]!!.jsonArray.map { it.jsonObject }
            .first { it.str("entity") == "workout_set" && it.str("id") == set }
        check(pulled["payload"]!!.jsonObject)

        val bundle = AppJson.parseToJsonElement(c.get("/v1/export.json") { auth(uid) }.bodyAsText()).jsonObject
        val sets = bundle["sessions"]!!.jsonArray.flatMap { s -> s.jsonObject["exercises"]!!.jsonArray.flatMap { it.jsonObject["sets"]!!.jsonArray } }
        assertEquals(2, sets.count { it.jsonObject["targetRpe"]?.jsonPrimitive?.content == "8.5" && it.jsonObject["totalRepsMax"] != null })
    }

    @Test
    fun sets_without_target_fields_omit_them_and_bad_values_are_400() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = insertExercise(uid)
        val sid = newId()
        val ok = c.putSession(uid, sid, sessionJson(sid, exercises = listOf(exJson(exerciseId = ex, sets = listOf(setJson())))))
        val s = ok.obj()["exercises"]!!.jsonArray[0].jsonObject["sets"]!!.jsonArray[0].jsonObject
        assertNull(s["targetRpe"]); assertNull(s["totalRepsMin"]); assertNull(s["targetDurationSec"])
        for (bad in listOf(
            """"targetRpe":8.3""", """"targetRpe":11""", """"targetDurationSec":0""", """"targetDurationSec":60,"targetDurationMaxSec":30""",
            """"totalRepsMin":0""", """"totalRepsMin":50,"totalRepsMax":10""",
        )) {
            val bid = newId()
            val r = c.putSession(uid, bid, sessionJson(bid, exercises = listOf(exJson(exerciseId = ex, sets = listOf(setJson(extra = bad))))))
            assertEquals(HttpStatusCode.BadRequest, r.status, bad)
        }
    }

    @Test
    fun finished_instance_result_has_start_end_values_and_session_count() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val squat = insertExercise(uid, "BARBELL")
        val def = AppJson.decodeFromString<ProgramDefinition>(
            """{"schemaVersion":1,"name":"P","roundingKg":2.5,"barKg":0,"durationWeeks":1,"onEnd":{"type":"FINISH"},
              "lifts":{"squat":{"exercise":{"id":"$squat"}}},"progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},
              "days":[{"key":"A","name":"A","exercises":[{"lift":"squat","sets":[{"count":1,"reps":5,"load":{"type":"WORKING"}}]}]}]}""",
        )
        val pid = insertProgram(uid, def)
        val id = newId()
        val started = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","programId":"$pid","startDate":"2026-11-02","tz":"Asia/Seoul","working":{"squat":100}}""")
        }
        assertEquals(HttpStatusCode.Created, started.status)
        assertNull(started.objOf()["result"])
        val sid = newId()
        assertEquals(HttpStatusCode.OK, c.putSession(uid, sid, linkedSessionJson(sid, id, 1, squat, reps = 5, sets = 1)).status)
        val done = c.getInstance(uid, id).objOf()
        assertEquals("FINISHED", done.str("status"))
        val result = done["result"]!!.jsonObject
        assertEquals("1", result.str("sessionsDone"))
        val lift = result["lifts"]!!.jsonArray.single().jsonObject
        assertEquals("squat", lift.str("key")); assertEquals("WORKING", lift.str("kind")); assertEquals(squat.toString(), lift.str("exerciseId"))
        assertEquals(100.0, lift["startKg"]!!.jsonPrimitive.content.toDouble())
        assertEquals(102.5, lift["endKg"]!!.jsonPrimitive.content.toDouble())
        // 정의 교체로 initial_state 가 바뀌어도 start_state(시작 값)는 그대로
        transaction {
            ProgramInstances.update({ ProgramInstances.id eq UUID.fromString(id) }) {
                it[initialState] = """{"working":{"squat":999}}"""
            }
        }
        val again = c.getInstance(uid, id).objOf()["result"]!!.jsonObject["lifts"]!!.jsonArray.single().jsonObject
        assertEquals(100.0, again["startKg"]!!.jsonPrimitive.content.toDouble())
        val list = AppJson.parseToJsonElement(c.get("/v1/program-instances") { auth(uid) }.bodyAsText()).jsonArray
        assertTrue(list.any { it.jsonObject.str("id") == id && it.jsonObject["result"] != null })
    }
}
