package com.fitlog.program.instance

import com.fitlog.core.AppJson
import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.Times
import com.fitlog.engine.ProgramDefinition
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.session.str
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
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.transactions.transaction
import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/slots-timed.md 5절 서버 항목: slotChoices 시작·swap 슬롯 검사·slot-candidates·시간 세트·사다리 */
class SlotsTimedInstanceTest {
    private class World(val uid: UUID, val back: UUID, val back2: UUID, val chest: UUID, val barbellBack: UUID, val cableBack: UUID)

    private fun insertEx(owner: UUID, name: String, type: String, muscle: String, equipment: List<String> = emptyList()): UUID {
        val id = Ids.newId()
        transaction {
            Exercises.insert {
                it[Exercises.id] = id
                it[ownerId] = owner
                it[nameKo] = name
                it[Exercises.type] = type
                it[primaryMuscle] = muscle
                it[secondaryMuscles] = emptyList()
                it[Exercises.equipment] = equipment
                it[createdAt] = Times.now()
                it[updatedAt] = Times.now()
                it[serverSeq] = ChangeSeq.next
            }
        }
        return id
    }

    private fun world(): World {
        val uid = createUser()
        return World(
            uid,
            back = insertEx(uid, "슬롯후보B", "DUMBBELL", "BACK"),
            back2 = insertEx(uid, "슬롯후보A", "DUMBBELL", "LATS"),
            chest = insertEx(uid, "슬롯가슴", "DUMBBELL", "CHEST"),
            barbellBack = insertEx(uid, "슬롯후보C", "BARBELL", "BACK"),
            cableBack = insertEx(uid, "슬롯후보D", "MACHINE", "BACK", listOf("CABLE")),
        )
    }

    private val slotJson = """{"label":"당기기","muscles":["BACK","LATS"],"type":["DUMBBELL","MACHINE"]}"""

    private fun slotProgram(w: World, name: String = "슬롯 프로그램"): UUID {
        val def = AppJson.decodeFromString<ProgramDefinition>(
            """{"schemaVersion":1,"name":"$name","roundingKg":2.5,"barKg":0,
              "lifts":{"pull1":{"slot":$slotJson},"fixed":{"exercise":{"id":"${w.chest}"}}},
              "progression":{"pull1":{"type":"DOUBLE","incrementKg":2.5},"fixed":{"type":"NONE"}},
              "days":[{"key":"A","name":"A","exercises":[
                 {"lift":"pull1","sets":[{"count":3,"reps":8,"repsMax":12,"load":{"type":"WORKING"}}]},
                 {"lift":"fixed","sets":[{"count":2,"reps":10,"load":{"type":"BODYWEIGHT"}}]}]}]}""",
        )
        return insertProgram(w.uid, def)
    }

    private suspend fun HttpClient.start(uid: UUID, id: String, programId: UUID, extra: String = "", values: String = "") =
        post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","programId":"$programId","startDate":"2026-11-02","tz":"Asia/Seoul"$values$extra}""")
        }

    private suspend fun HttpClient.swap(uid: UUID, id: String, body: String): HttpResponse =
        post("/v1/program-instances/$id/swap") { auth(uid); jsonBody(); setBody(body) }

    private suspend fun HttpClient.candidates(uid: UUID, id: String, query: String): HttpResponse =
        get("/v1/program-instances/$id/slot-candidates?$query") { auth(uid) }

    private fun JsonObject.nextExercises() = this["next"]!!.jsonObject["exercises"]!!.jsonArray.map { it.jsonObject }

    // ------------------------------------------------------------ 시작·swap

    @Test
    fun start_without_choice_plans_an_unchosen_slot_and_with_choice_fills_the_instance_copy() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = slotProgram(w)

        val first = c.start(w.uid, newId(), pid)
        assertEquals(HttpStatusCode.Created, first.status)
        val slotEx = first.objOf().nextExercises().first { it.str("key") == "pull1" }
        assertNull(slotEx["exerciseId"])
        assertEquals("당기기", slotEx["slot"]!!.jsonObject.str("label"))
        assertNull(slotEx["sets"]!!.jsonArray[0].jsonObject["targetWeightKg"])

        val id = newId()
        val chosen = c.start(w.uid, id, pid, ""","slotChoices":{"pull1":"${w.back}"}""")
        assertEquals(HttpStatusCode.Created, chosen.status)
        val ex = chosen.objOf().nextExercises().first { it.str("key") == "pull1" }
        assertEquals(w.back.toString(), ex.str("exerciseId"))
        assertEquals("당기기", ex["slot"]!!.jsonObject.str("label"))
        val def = c.getInstance(w.uid, id).objOf()["definition"]!!.jsonObject["lifts"]!!.jsonObject["pull1"]!!.jsonObject
        assertEquals(w.back.toString(), def["exercise"]!!.jsonObject.str("id"))
        assertNotNull(def["slot"])
        // 같은 id 재전송은 멱등
        assertEquals(HttpStatusCode.Created, c.start(w.uid, id, pid, ""","slotChoices":{"pull1":"${w.back}"}""").status)
        // 내보내기에는 고른 슬롯 종목이 slotChoices 로 나온다(가져오기와 짝)
        val exported = com.fitlog.core.AppJson.parseToJsonElement(c.get("/v1/export.json") { auth(w.uid) }.bodyAsText()).jsonObject
        val sp = exported["startPrograms"]!!.jsonArray.map { it.jsonObject }.first { it.str("id") == id }
        assertEquals(w.back.toString(), sp["slotChoices"]!!.jsonObject["pull1"]!!.jsonPrimitive.content)
    }

    @Test
    fun start_rejects_choices_that_do_not_fit_the_slot() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val pid = slotProgram(w)
        fun field(r: JsonObject) = r["error"]!!.jsonObject.str("field")
        // 주동근 불일치(CHEST), type 불일치(BARBELL), 슬롯이 아닌 키, 없는 키, 없는 종목
        for ((key, ex) in listOf("pull1" to w.chest, "pull1" to w.barbellBack, "fixed" to w.back, "nope" to w.back, "pull1" to UUID.randomUUID())) {
            val r = c.start(w.uid, newId(), pid, ""","slotChoices":{"$key":"$ex"}""")
            assertEquals(HttpStatusCode.BadRequest, r.status, "$key $ex")
            assertEquals("slotChoices.$key", field(r.objOf()))
        }
        // 미리 계산(preview)도 같은 검사를 쓴다
        val prev = c.post("/v1/programs/$pid/preview") { auth(w.uid); jsonBody(); setBody("""{"slotChoices":{"pull1":"${w.chest}"}}""") }
        assertEquals(HttpStatusCode.BadRequest, prev.status)
        val ok = c.post("/v1/programs/$pid/preview") { auth(w.uid); jsonBody(); setBody("""{"slotChoices":{"pull1":"${w.back}"}}""") }
        assertEquals(HttpStatusCode.OK, ok.status)
        assertEquals(w.back.toString(), ok.objOf()["workouts"]!!.jsonArray[0].jsonObject["exercises"]!!.jsonArray[0].jsonObject.str("exerciseId"))
    }

    @Test
    fun swap_checks_the_slot_and_clears_the_old_exercise_weight() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        assertEquals(HttpStatusCode.Created, c.start(w.uid, id, slotProgram(w), ""","slotChoices":{"pull1":"${w.back}"}""").status)
        // 첫 운동: 무게를 기록하면 working 이 정해진다
        val sid = newId()
        val body = linkedSessionJson(sid, id, 1, w.back, liftKey = "pull1", reps = 12, sets = 3)
        assertEquals(HttpStatusCode.OK, c.putSession(w.uid, sid, body).status)
        val after = c.getInstance(w.uid, id).objOf()
        assertTrue(after["state"]!!.jsonObject["working"]!!.jsonObject.containsKey("pull1"))

        // 슬롯에 안 맞는 종목은 400, 맞는 다른 종목은 200 이고 이전 종목의 working 은 비워진다
        assertEquals(HttpStatusCode.BadRequest, c.swap(w.uid, id, """{"liftKey":"pull1","exerciseId":"${w.chest}"}""").status)
        assertEquals(HttpStatusCode.BadRequest, c.swap(w.uid, id, """{"liftKey":"pull1","exerciseId":"${w.barbellBack}"}""").status)
        val swapped = c.swap(w.uid, id, """{"liftKey":"pull1","exerciseId":"${w.back2}"}""")
        assertEquals(HttpStatusCode.OK, swapped.status)
        val o = swapped.objOf()
        assertFalse(o["state"]!!.jsonObject["working"]!!.jsonObject.containsKey("pull1"))
        assertEquals(w.back2.toString(), o["definition"]!!.jsonObject["lifts"]!!.jsonObject["pull1"]!!.jsonObject["exercise"]!!.jsonObject.str("id"))
        assertNotNull(o["definition"]!!.jsonObject["lifts"]!!.jsonObject["pull1"]!!.jsonObject["slot"])
        // working 을 같이 주면 그 값이 쓰인다
        val withWeight = c.swap(w.uid, id, """{"liftKey":"pull1","exerciseId":"${w.back}","working":30}""")
        assertEquals(30.0, withWeight.objOf().workingOf("pull1"))
        // 슬롯이 아닌 키는 기존 규칙대로(제한 없음)
        assertEquals(HttpStatusCode.OK, c.swap(w.uid, id, """{"liftKey":"fixed","exerciseId":"${w.back}"}""").status)
    }

    // ------------------------------------------------------------ 후보 조회

    @Test
    fun slot_candidates_filter_by_slot_and_location_and_put_recent_first() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val id = newId()
        assertEquals(HttpStatusCode.Created, c.start(w.uid, id, slotProgram(w)).status)
        // 최근 90일 안에 '슬롯후보B' 를 한 기록
        val sid = newId()
        val recentAt = Instant.now().minusSeconds(86_400).toString()
        assertEquals(HttpStatusCode.OK, c.putSession(w.uid, sid, linkedSessionJson(sid, null, null, w.back, liftKey = "free", startedAt = recentAt)).status)

        val all = c.candidates(w.uid, id, "liftKey=pull1")
        assertEquals(HttpStatusCode.OK, all.status)
        val items = all.objOf()["items"]!!.jsonArray.map { it.jsonObject }
        val mine = items.filter { it.str("nameKo")!!.startsWith("슬롯후보") }
        // BARBELL(type 불일치)·CHEST(주동근 불일치)는 빠지고, 최근에 한 B 가 먼저, 나머지는 이름순
        assertEquals(listOf("슬롯후보B", "슬롯후보A", "슬롯후보D"), mine.map { it.str("nameKo") })
        assertEquals(listOf(true, false, false), mine.map { it["recent"]!!.jsonPrimitive.content.toBoolean() })
        assertEquals(setOf("exerciseId", "nameKo", "primaryMuscle", "type", "recent"), mine.first().keys)
        // 기본 제공 종목도 조건에 맞으면 후보에 들어간다(주동근이 BACK·LATS, type 이 DUMBBELL·MACHINE)
        assertTrue(items.any { it.str("nameKo") == "랫 풀다운" })
        assertTrue(items.all { it.str("primaryMuscle") in setOf("BACK", "LATS") && it.str("type") in setOf("DUMBBELL", "MACHINE") })

        // 장소: 케이블이 없는 장소를 현재 장소로 두면 기구가 필요한 D 는 빠진다
        val loc = c.post("/v1/locations") {
            auth(w.uid); jsonBody()
            setBody("""{"name":"집","isDefault":false,"barKg":20,"plates":[],"dumbbells":[4,6],"equipment":["DUMBBELL"]}""")
        }.objOf().str("id")!!
        val byParam = c.candidates(w.uid, id, "liftKey=pull1&locationId=$loc").objOf()["items"]!!.jsonArray.map { it.jsonObject.str("nameKo") }
        assertTrue("슬롯후보D" !in byParam && "슬롯후보A" in byParam && "슬롯후보B" in byParam)
        assertEquals(HttpStatusCode.OK, c.put("/v1/me/settings") { auth(w.uid); jsonBody(); setBody("""{"currentLocationId":"$loc"}""") }.status)
        val bySetting = c.candidates(w.uid, id, "liftKey=pull1").objOf()["items"]!!.jsonArray.map { it.jsonObject.str("nameKo") }
        assertTrue("슬롯후보D" !in bySetting && "슬롯후보B" in bySetting)

        // 오류: 슬롯이 아닌 키·없는 키·키 누락은 400, 남의 인스턴스는 404
        assertEquals(HttpStatusCode.BadRequest, c.candidates(w.uid, id, "liftKey=fixed").status)
        assertEquals(HttpStatusCode.BadRequest, c.candidates(w.uid, id, "liftKey=nope").status)
        assertEquals(HttpStatusCode.BadRequest, c.candidates(w.uid, id, "").status)
        assertEquals(HttpStatusCode.NotFound, c.candidates(createUser(), id, "liftKey=pull1").status)
    }

    // ------------------------------------------------------------ 가져오기

    @Test
    fun import_start_programs_accepts_slot_choices() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val w = world()
        val iid = newId()
        val def = """{"schemaVersion":1,"name":"가져온 슬롯","roundingKg":2.5,
          "lifts":{"pull1":{"slot":$slotJson}},"progression":{"pull1":{"type":"NONE"}},
          "days":[{"key":"A","name":"A","exercises":[{"lift":"pull1","sets":[{"count":3,"reps":8,"load":{"type":"WORKING"}}]}]}]}"""
        fun bundle(choice: UUID) = """{"schemaVersion":1,"programs":[{"ref":"p1","definition":$def}],
          "startPrograms":[{"id":"$iid","program":{"ref":"p1"},"startDate":"2026-11-02","slotChoices":{"pull1":"$choice"}}]}"""
        val bad = c.post("/v1/imports") { auth(w.uid); jsonBody(); setBody("""{"bundle":${bundle(w.chest)}}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        val ok = c.post("/v1/imports") { auth(w.uid); jsonBody(); setBody("""{"bundle":${bundle(w.back)}}""") }
        assertEquals(HttpStatusCode.Created, ok.status)
        val inst = c.getInstance(w.uid, iid).objOf()
        assertEquals(w.back.toString(), inst.nextExercises().single().str("exerciseId"))
    }

    // ------------------------------------------------------------ 시간 세트·사다리(실제 엔진, DB 경유)

    @Test
    fun timed_sets_are_judged_by_recorded_duration_and_ladder_steps_up_through_sessions() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val plank = insertEx(uid, "테스트 플랭크", "BODYWEIGHT", "ABS")
        val easy = insertEx(uid, "쉬운 변형", "BODYWEIGHT", "CHEST")
        val hard = insertEx(uid, "어려운 변형", "BODYWEIGHT", "CHEST")
        val def = AppJson.decodeFromString<ProgramDefinition>(
            """{"schemaVersion":1,"name":"맨몸","roundingKg":1,
              "lifts":{"plank":{"exercise":{"id":"$plank"}},"push":{"ladder":["$easy","$hard"]}},
              "progression":{"plank":{"type":"LINEAR","incrementKg":0,"incrementSec":5},
                             "push":{"type":"LADDER","upperReps":8,"afterConsecutive":1,"resetReps":4}},
              "days":[{"key":"A","name":"A","exercises":[
                 {"lift":"plank","sets":[{"count":2,"durationSec":30,"load":{"type":"NONE"}}]},
                 {"lift":"push","sets":[{"count":2,"reps":8,"load":{"type":"BODYWEIGHT"}}]}]}]}""",
        )
        val pid = insertProgram(uid, def)
        val id = newId()
        val started = c.start(uid, id, pid)
        assertEquals(HttpStatusCode.Created, started.status)
        val ex = started.objOf().nextExercises()
        val plankSet = ex[0]["sets"]!!.jsonArray[0].jsonObject
        assertEquals(30, plankSet["targetDurationSec"]!!.jsonPrimitive.content.toInt())
        assertEquals(0, plankSet["targetReps"]!!.jsonPrimitive.content.toInt())
        assertEquals(easy.toString(), ex[1].str("exerciseId"))
        assertEquals(0, ex[1]["ladder"]!!.jsonObject["index"]!!.jsonPrimitive.content.toInt())
        assertEquals(2, ex[1]["ladder"]!!.jsonObject["count"]!!.jsonPrimitive.content.toInt())

        // 첫 운동: 플랭크 30초씩 + 푸시업 8회 -> 목표 35초, 다음 단계(어려운 변형) 목표 4회
        val sid = newId()
        val exId = newId()
        val at = "2026-11-02T01:00:00Z"
        val session = """{"id":"$sid","startedAt":"$at","tz":"Asia/Seoul","programInstanceId":"$id","planSeq":1,"planDayKey":"A",
          "endedAt":"2026-11-02T02:00:00Z","exercises":[
          {"id":"$exId","exerciseId":"$plank","position":0,"liftKey":"plank","accessory":false,"sets":[
            {"id":"${newId()}","position":0,"durationSec":30,"completedAt":"$at","plannedSetKey":"A.0.0"},
            {"id":"${newId()}","position":1,"durationSec":30,"completedAt":"$at","plannedSetKey":"A.0.1"}]},
          {"id":"${newId()}","exerciseId":"$easy","position":1,"liftKey":"push","accessory":false,"sets":[
            {"id":"${newId()}","position":0,"reps":8,"completedAt":"$at","plannedSetKey":"A.1.0"},
            {"id":"${newId()}","position":1,"reps":8,"completedAt":"$at","plannedSetKey":"A.1.1"}]}]}"""
        assertEquals(HttpStatusCode.OK, c.putSession(uid, sid, session).status)
        val next = c.getInstance(uid, id).objOf().nextExercises()
        assertEquals(35, next[0]["sets"]!!.jsonArray[0].jsonObject["targetDurationSec"]!!.jsonPrimitive.content.toInt())
        assertEquals(hard.toString(), next[1].str("exerciseId"))
        assertEquals(1, next[1]["ladder"]!!.jsonObject["index"]!!.jsonPrimitive.content.toInt())
        assertEquals(4, next[1]["sets"]!!.jsonArray[0].jsonObject["targetReps"]!!.jsonPrimitive.content.toInt())
    }
}
