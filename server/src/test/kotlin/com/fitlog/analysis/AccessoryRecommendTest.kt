package com.fitlog.analysis

import com.fitlog.core.Ids
import com.fitlog.program.catalog.ProgramTemplates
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
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class AccessoryRecommendTest {
    private val squatId = "019b76da-4000-7000-8000-000000000001"
    private val benchId = "019b76da-4000-7000-8000-000000000003"
    private val deadliftId = "019b76da-4000-7000-8000-000000000006"
    private val rowId = "019b76da-4000-7000-8000-00000000000a"
    private val ohpId = "019b76da-4000-7000-8000-000000000009"

    private suspend fun HttpClient.startStronglifts(uid: UUID): String {
        val id = Ids.newId().toString()
        val res = post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$id","programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","startDate":"2026-11-02","tz":"Asia/Seoul",""" +
                    """"tm":{},"working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
            )
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
        return id
    }

    private suspend fun HttpClient.recs(uid: UUID, query: String = "limit=20"): HttpResponse =
        get("/v1/recommendations/accessories?$query") { auth(uid) }

    private suspend fun HttpClient.items(uid: UUID, query: String = "limit=20"): List<JsonObject> =
        recs(uid, query).json()["items"]!!.jsonArray.map { it.jsonObject }

    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content
    private fun ago(days: Long): Instant = Instant.now().minus(days, ChronoUnit.DAYS)

    @Test
    fun recommendations_skip_exercises_in_the_instance_definition_and_link_related_lifts() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val instance = c.startStronglifts(uid)
        val items = c.items(uid, "instanceId=$instance&limit=20")
        assertTrue(items.isNotEmpty())
        val ids = items.map { it.s("exerciseId") }
        for (lift in listOf(squatId, benchId, deadliftId, rowId, ohpId)) assertTrue(lift !in ids, "본운동 $lift 는 추천하지 않는다")
        // 같은 주동근(대퇴사두)이면 관련 본운동 squat, 본운동과 무관한 종아리는 없음
        assertTrue(items.filter { it.s("muscle") == "QUADS" }.all { it.s("relatedLift") == "squat" })
        assertTrue(items.filter { it.s("muscle") in setOf("CALVES", "ABS", "BICEPS") }.all { it["relatedLift"] == null })
        // 기록이 없으면 부족량은 주간 목표 그대로
        assertEquals(10.0, items.first { it.s("muscle") == "CHEST" }["deficitSets"]!!.jsonPrimitive.double)
        assertTrue(items.filter { it.s("muscle") in setOf("BICEPS", "TRICEPS", "REAR_DELTS", "CALVES", "ABS") }.all { it["deficitSets"]!!.jsonPrimitive.double == 6.0 })
        // 같은 근육은 최대 2개
        assertTrue(items.groupBy { it.s("muscle") }.all { it.value.size <= 2 })
    }

    @Test
    fun recommendations_use_last_seven_days_of_sets_for_deficit_and_reason() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val chest = seedExercise(uid, "CHEST")
        val curl = seedExercise(uid, "BICEPS")
        val row = seedExercise(uid, "BACK", secondary = listOf("BICEPS"))
        val ham = seedExercise(uid, "HAMSTRINGS")
        // 가슴 12세트(목표 10 초과) -> 추천에서 빠진다
        seedSession(uid, ago(1), AExSeed(chest, List(12) { w("60", 8) }))
        // 이두 직접 4세트 + 등 운동의 보조 3세트(1.5) = 5.5
        seedSession(uid, ago(2), AExSeed(curl, List(4) { w("20", 10) }), AExSeed(row, List(3) { w("60", 10) }))
        // 8일 전 기록은 최근 7일에 들지 않는다
        seedSession(uid, ago(8), AExSeed(ham, List(10) { w("60", 8) }))
        // 워밍업·미완료 세트는 세지 않는다
        seedSession(uid, ago(1), AExSeed(ham, listOf(ASetSeed(weight = "60", reps = 8, warmup = true), ASetSeed(weight = "60", reps = 8, completed = false))))

        val items = c.items(uid)
        assertTrue(items.none { it.s("muscle") == "CHEST" })
        val bi = items.first { it.s("muscle") == "BICEPS" }
        assertEquals(0.5, bi["deficitSets"]!!.jsonPrimitive.double)
        assertEquals("최근 7일 이두 5.5/6세트", bi.s("reason"))
        val hs = items.first { it.s("muscle") == "HAMSTRINGS" }
        assertEquals(10.0, hs["deficitSets"]!!.jsonPrimitive.double)
        assertEquals("최근 7일 햄스트링 0/10세트", hs.s("reason"))
    }

    @Test
    fun recommendations_rank_recently_done_exercises_first_within_a_muscle() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val mine = seedExercise(uid, "HAMSTRINGS", name = "내가 해온 햄스트링")
        seedSession(uid, ago(30), AExSeed(mine, listOf(w("50", 10))))
        val items = c.items(uid).filter { it.s("muscle") == "HAMSTRINGS" }
        assertEquals(2, items.size)
        assertEquals(mine.toString(), items[0].s("exerciseId")) // 90일 안에 한 종목 +2
        // 90일 밖이면 가산이 없다(이름순 등 다른 기준)
        val uid2 = createUser()
        val old = seedExercise(uid2, "HAMSTRINGS", name = "힝 오래전 햄스트링")
        seedSession(uid2, ago(120), AExSeed(old, listOf(w("50", 10))))
        val items2 = c.items(uid2).filter { it.s("muscle") == "HAMSTRINGS" }
        assertTrue(items2.none { it.s("exerciseId") == old.toString() })
    }

    @Test
    fun recommendations_filter_by_location_equipment_and_fall_back_to_current_location() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val loc = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"밴드뿐","equipment":["BAND"]}""") }.json()["id"]!!.jsonPrimitive.content
        val equipmentById = c.get("/v1/exercises") { auth(uid) }.jsonList().associate {
            it.jsonObject.s("id") to it.jsonObject["equipment"]!!.jsonArray.map { e -> e.jsonPrimitive.content }
        }
        val unfiltered = c.items(uid)
        assertTrue(unfiltered.any { !setOf("BAND").containsAll(equipmentById.getValue(it.s("exerciseId"))) })

        val filtered = c.items(uid, "limit=20&locationId=$loc")
        assertTrue(filtered.isNotEmpty())
        assertTrue(filtered.all { setOf("BAND").containsAll(equipmentById.getValue(it.s("exerciseId"))) })

        // locationId 를 생략하면 설정의 현재 장소
        c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"currentLocationId":"$loc"}""") }
        assertEquals(filtered.map { it.s("exerciseId") }, c.items(uid).map { it.s("exerciseId") })
        // 인자가 설정보다 우선: 기구 없는 장소는 필터 없음
        val open = c.post("/v1/locations") { auth(uid); jsonBody(); setBody("""{"name":"열린 곳"}""") }.json()["id"]!!.jsonPrimitive.content
        assertEquals(unfiltered.map { it.s("exerciseId") }, c.items(uid, "limit=20&locationId=$open").map { it.s("exerciseId") })
        assertEquals(HttpStatusCode.NotFound, c.recs(uid, "locationId=${Ids.newId()}").status)
    }

    @Test
    fun recommendations_validate_arguments_and_ownership() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val theirs = c.startStronglifts(other)
        assertEquals(HttpStatusCode.NotFound, c.recs(uid, "instanceId=$theirs").status)
        assertEquals(HttpStatusCode.NotFound, c.recs(uid, "instanceId=${Ids.newId()}").status)
        assertEquals(HttpStatusCode.BadRequest, c.recs(uid, "instanceId=zzz").status)
        assertEquals(HttpStatusCode.BadRequest, c.recs(uid, "limit=0").status)
        assertEquals(HttpStatusCode.BadRequest, c.recs(uid, "limit=21").status)
        assertEquals(1, c.items(uid, "limit=1").size)
        assertEquals(5, c.items(uid, "").size)
        assertNotNull(c.items(uid, "limit=3").first()["reason"])
        assertTrue(c.items(uid, "limit=20").all { it["relatedLift"] == null }) // 인스턴스가 없으면 관련 본운동도 없다
    }
}
