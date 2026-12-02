package com.fitlog.records

import com.fitlog.engine.Day
import com.fitlog.engine.DayExercise
import com.fitlog.engine.EngineSettings
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Lift
import com.fitlog.engine.Load
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.Rule
import com.fitlog.engine.SetSpec
import com.fitlog.program.instance.convertOneRm
import com.fitlog.session.exJson
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/precision-stage3.md 1절: 종목 무게 의미(설정 덮어쓰기·종목 응답·기록 최고·1RM 제외) */
class WeightMeaningApiTest {
    private fun parse(text: String) = Json.parseToJsonElement(text)

    private suspend fun HttpClient.exercises(uid: UUID): List<JsonObject> =
        parse(get("/v1/exercises") { auth(uid) }.bodyAsText()).jsonArray.map { it.jsonObject }

    private suspend fun HttpClient.putSettings(uid: UUID, body: String): JsonObject {
        val r = put("/v1/me/settings") { auth(uid); jsonBody(); setBody(body) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return parse(r.bodyAsText()).jsonObject
    }

    private fun done(w: String, r: String, position: Int) =
        setJson(position = position, weightKg = w, reps = r, completed = false, extra = """"completedAt":"2026-11-20T10:05:00Z"""")

    @Test
    fun dumbbell_seed_is_per_hand_and_normal_override_changes_effective_value_only() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val all = c.exercises(uid)
        val db = all.first { it["type"]!!.jsonPrimitive.content == "DUMBBELL" && it["builtIn"]!!.jsonPrimitive.content == "true" }
        val dbId = db["id"]!!.jsonPrimitive.content
        assertEquals("PER_HAND", db["weightMeaning"]!!.jsonPrimitive.content)
        // 어시스트 풀업 머신 시드
        val assistedSeed = all.first { it["id"]!!.jsonPrimitive.content == "019b76da-4000-7000-8000-00000000003b" }
        assertEquals("ASSISTED", assistedSeed["weightMeaning"]!!.jsonPrimitive.content)
        // 바벨 종목은 보통(필드 없음)
        assertNull(all.first { it["type"]!!.jsonPrimitive.content == "BARBELL" }["weightMeaning"])

        // 기록(숫자)은 그대로: 세션을 먼저 넣어 둔다
        val sid = newId()
        val res = c.putSession(uid, sid, sessionJson(id = sid, startedAt = "2026-11-20T10:00:00Z", endedAt = "2026-11-20T11:00:00Z",
            exercises = listOf(exJson(exerciseId = UUID.fromString(dbId), sets = listOf(done("20", "10", 0))))))
        assertEquals(HttpStatusCode.OK, res.status)

        // 설정 NORMAL 덮어쓰기 → 유효 값이 바뀐다
        val s1 = c.putSettings(uid, """{"exerciseWeightMeanings":{"$dbId":"NORMAL"}}""")
        assertEquals("NORMAL", s1["exerciseWeightMeanings"]!!.jsonObject[dbId]!!.jsonPrimitive.content)
        assertNull(c.exercises(uid).first { it["id"]!!.jsonPrimitive.content == dbId }["weightMeaning"])
        // 다른 사용자는 영향 없음
        assertEquals("PER_HAND", c.exercises(createUser()).first { it["id"]!!.jsonPrimitive.content == dbId }["weightMeaning"]!!.jsonPrimitive.content)
        // 기록 숫자는 그대로
        val rec = parse(c.get("/v1/exercises/$dbId/records") { auth(uid) }.bodyAsText()).jsonObject
        assertEquals(20.0, rec["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.double)
        // merge-patch: 다른 키만 보내면 유지, null 이면 기본값으로 복귀
        c.putSettings(uid, """{"keepScreenOn":false}""")
        assertNull(c.exercises(uid).first { it["id"]!!.jsonPrimitive.content == dbId }["weightMeaning"])
        c.putSettings(uid, """{"exerciseWeightMeanings":{"$dbId":null}}""")
        assertEquals("PER_HAND", c.exercises(uid).first { it["id"]!!.jsonPrimitive.content == dbId }["weightMeaning"]!!.jsonPrimitive.content)
        // 검증 400
        val bad = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"exerciseWeightMeanings":{"$dbId":"PER_SIDE"}}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        // 사용자 덮어쓰기로 ASSISTED 지정도 된다
        c.putSettings(uid, """{"exerciseWeightMeanings":{"$dbId":"ASSISTED"}}""")
        assertEquals("ASSISTED", c.exercises(uid).first { it["id"]!!.jsonPrimitive.content == dbId }["weightMeaning"]!!.jsonPrimitive.content)
    }

    @Test
    fun create_and_update_my_exercise_with_weight_meaning() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = UUID.randomUUID()
        val create = c.post("/v1/exercises") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","nameKo":"내 보조 풀업","type":"MACHINE","primaryMuscle":"LATS","weightMeaning":"ASSISTED"}""")
        }
        assertEquals(HttpStatusCode.Created, create.status, create.bodyAsText())
        assertEquals("ASSISTED", parse(create.bodyAsText()).jsonObject["weightMeaning"]!!.jsonPrimitive.content)
        // 수정 때 생략하면 유지, NORMAL 이면 보통으로
        val keep = c.put("/v1/exercises/$id") {
            auth(uid); jsonBody(); setBody("""{"id":"$id","nameKo":"내 보조 풀업 2","type":"MACHINE","primaryMuscle":"LATS"}""")
        }
        assertEquals("ASSISTED", parse(keep.bodyAsText()).jsonObject["weightMeaning"]!!.jsonPrimitive.content)
        val clear = c.put("/v1/exercises/$id") {
            auth(uid); jsonBody(); setBody("""{"id":"$id","nameKo":"내 보조 풀업 2","type":"MACHINE","primaryMuscle":"LATS","weightMeaning":"NORMAL"}""")
        }
        assertNull(parse(clear.bodyAsText()).jsonObject["weightMeaning"])
        val bad = c.post("/v1/exercises") {
            auth(uid); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","nameKo":"이상","type":"MACHINE","primaryMuscle":"LATS","weightMeaning":"PER_SIDE"}""")
        }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
    }

    @Test
    fun assisted_records_use_lowest_assistance_lower_is_better_and_no_one_rm() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = UUID.fromString("019b76da-4000-7000-8000-00000000003b")
        val sid = newId()
        // 보조 40×8, 30×6, 25×5(가장 낮은 보조), 35×10
        val res = c.putSession(uid, sid, sessionJson(id = sid, startedAt = "2026-11-20T10:00:00Z", endedAt = "2026-11-20T11:00:00Z",
            exercises = listOf(exJson(exerciseId = ex, sets = listOf(done("40", "8", 0), done("30", "6", 1), done("25", "5", 2), done("35", "10", 3))))))
        assertEquals(HttpStatusCode.OK, res.status)
        val rec = parse(c.get("/v1/exercises/$ex/records") { auth(uid) }.bodyAsText()).jsonObject
        assertEquals(true, rec["lowerIsBetter"]!!.jsonPrimitive.content.toBoolean())
        val best = rec["bestWeight"]!!.jsonObject
        assertEquals(25.0, best["weightKg"]!!.jsonPrimitive.double)
        assertNull(best["e1rmKg"])
        assertNull(rec["bestE1rm"])
        assertNull(rec["currentOneRm"])
        // 반복수별 기록도 e1RM 없이 가장 낮은 무게
        assertTrue(rec["byReps"]!!.jsonArray.all { it.jsonObject["point"]!!.jsonObject["e1rmKg"] == null })
        // 보통 종목은 lowerIsBetter 없음
        val bench = UUID.fromString("019b76da-4000-7000-8000-000000000003")
        val sid2 = newId()
        c.putSession(uid, sid2, sessionJson(id = sid2, startedAt = "2026-11-21T10:00:00Z", endedAt = "2026-11-21T11:00:00Z",
            exercises = listOf(exJson(exerciseId = bench, sets = listOf(done("60", "5", 0))))))
        val benchRec = parse(c.get("/v1/exercises/$bench/records") { auth(uid) }.bodyAsText()).jsonObject
        assertNull(benchRec["lowerIsBetter"])
        assertNotNull(benchRec["bestE1rm"])
    }

    @Test
    fun one_rm_input_for_assisted_key_is_an_error_for_that_key_only() {
        val def = ProgramDefinition(
            schemaVersion = 1, name = "t", roundingKg = 2.5,
            lifts = mapOf("pull" to Lift(ExerciseRef(id = "ex")), "row" to Lift(ExerciseRef(id = "rw"))),
            progression = mapOf("pull" to Rule.Linear(2.5), "row" to Rule.Linear(2.5)),
            days = listOf(Day("A", "A", null, listOf(
                DayExercise("pull", sets = listOf(SetSpec(count = 3, reps = 8, load = Load.Working()))),
                DayExercise("row", sets = listOf(SetSpec(count = 3, reps = 8, load = Load.Working()))),
            ))),
        )
        val settings = EngineSettings(assistedExerciseIds = setOf("ex"))
        val out = convertOneRm(def, settings, mapOf("pull" to 100.0, "row" to 100.0), emptyMap(), emptyMap(), emptyMap())
        assertTrue(out.errors.getValue("pull").contains("보조"), out.errors.toString())
        assertEquals(setOf("pull"), out.errors.keys)
        assertTrue("row" in out.working && "pull" !in out.working)
    }

    @Test
    fun assisted_progress_pr_is_lower_assistance_and_volume_is_zero() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ex = UUID.fromString("019b76da-4000-7000-8000-00000000003b")
        fun at(day: Int) = "2026-11-${day}T10:05:00Z"
        suspend fun log(day: Int, w: String) {
            val sid = newId()
            val r = c.putSession(uid, sid, sessionJson(id = sid, startedAt = "2026-11-${day}T10:00:00Z", endedAt = "2026-11-${day}T11:00:00Z",
                exercises = listOf(exJson(exerciseId = ex, sets = listOf(setJson(position = 0, weightKg = w, reps = "8", completed = false, extra = """"completedAt":"${at(day)}"""")))))) 
            assertEquals(HttpStatusCode.OK, r.status)
        }
        log(10, "40"); log(12, "45"); log(14, "30")
        val prog = parse(c.get("/v1/exercises/$ex/progress?from=2026-11-01T00:00:00Z&to=2026-11-30T00:00:00Z") { auth(uid) }.bodyAsText()).jsonObject
        assertEquals(true, prog["lowerIsBetter"]!!.jsonPrimitive.content.toBoolean())
        val pts = prog["points"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf(true, false, true), pts.map { it["isWeightPr"]!!.jsonPrimitive.content.toBoolean() })
        assertTrue(pts.all { it["isE1rmPr"]!!.jsonPrimitive.content == "false" && it["bestE1rmKg"] == null && it["volumeKg"]!!.jsonPrimitive.double == 0.0 })
        assertEquals(30.0, prog["bestWeight"]!!.jsonObject["weightKg"]!!.jsonPrimitive.double)
        assertNull(prog["bestE1rm"])
    }
}
