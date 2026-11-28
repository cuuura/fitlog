package com.fitlog.analysis

import com.fitlog.core.Ids
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class LocationApiTest {
    private fun locBody(
        name: String = "집",
        isDefault: Boolean = false,
        equipment: String = "[\"BARBELL\",\"RACK\"]",
        plates: String = "[{\"kg\":20,\"pairs\":2},{\"kg\":10,\"pairs\":2}]",
        dumbbells: String = "[4,2,6,2]",
        barKg: String = "20",
    ) = """{"name":"$name","isDefault":$isDefault,"barKg":$barKg,"plates":$plates,"dumbbells":$dumbbells,"equipment":$equipment}"""

    private suspend fun HttpClient.create(uid: UUID, body: String = locBody()): HttpResponse =
        post("/v1/locations") { auth(uid); jsonBody(); setBody(body) }

    private suspend fun HttpClient.list(uid: UUID) = get("/v1/locations") { auth(uid) }.jsonList()

    private suspend fun HttpClient.putSettings(uid: UUID, body: String): HttpResponse =
        put("/v1/me/settings") { auth(uid); jsonBody(); setBody(body) }

    @Test
    fun location_crud_roundtrip_normalizes_plates_and_dumbbells() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val res = c.create(uid)
        assertEquals(HttpStatusCode.Created, res.status)
        val loc = res.json()
        assertEquals("집", loc["name"]!!.jsonPrimitive.content)
        assertEquals(20.0, loc["barKg"]!!.jsonPrimitive.double)
        // 원판은 큰 것부터, 덤벨은 중복 없이 오름차순
        assertEquals(listOf(20.0, 10.0), loc["plates"]!!.jsonArray.map { it.jsonObject["kg"]!!.jsonPrimitive.double })
        assertEquals(2, loc["plates"]!!.jsonArray[0].jsonObject["pairs"]!!.jsonPrimitive.int)
        assertEquals(listOf(2.0, 4.0, 6.0), loc["dumbbells"]!!.jsonArray.map { it.jsonPrimitive.double })
        assertEquals(listOf("BARBELL", "RACK"), loc["equipment"]!!.jsonArray.map { it.jsonPrimitive.content })
        val id = loc["id"]!!.jsonPrimitive.content
        assertEquals(1, c.list(uid).size)

        val upd = c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody(locBody(name = "회사", equipment = "[]", plates = "[]", dumbbells = "[]", barKg = "15")) }
        assertEquals(HttpStatusCode.OK, upd.status)
        val u = upd.json()
        assertEquals("회사", u["name"]!!.jsonPrimitive.content)
        assertEquals(15.0, u["barKg"]!!.jsonPrimitive.double)
        assertTrue(u["plates"]!!.jsonArray.isEmpty() && u["equipment"]!!.jsonArray.isEmpty())

        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/$id") { auth(uid) }.status)
        assertTrue(c.list(uid).isEmpty())
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/locations/$id") { auth(uid) }.status) // 멱등
        assertEquals(HttpStatusCode.NotFound, c.put("/v1/locations/$id") { auth(uid); jsonBody(); setBody(locBody()) }.status)
    }

    @Test
    fun location_belongs_to_its_owner_only() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val owner = createUser()
        val other = createUser()
        val id = c.create(owner).json()["id"]!!.jsonPrimitive.content
        assertTrue(c.list(other).isEmpty())
        assertEquals(HttpStatusCode.NotFound, c.put("/v1/locations/$id") { auth(other); jsonBody(); setBody(locBody()) }.status)
        assertEquals(HttpStatusCode.NotFound, c.delete("/v1/locations/$id") { auth(other) }.status)
        assertEquals(1, c.list(owner).size)
    }

    @Test
    fun only_one_default_location_per_user() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val a = c.create(uid, locBody(name = "A", isDefault = true)).json()["id"]!!.jsonPrimitive.content
        val b = c.create(uid, locBody(name = "B", isDefault = true)).json()["id"]!!.jsonPrimitive.content
        var defaults = c.list(uid).map { it.jsonObject }.filter { it["isDefault"]!!.jsonPrimitive.boolean }
        assertEquals(listOf(b), defaults.map { it["id"]!!.jsonPrimitive.content })
        // 수정으로 다른 곳을 기본으로 바꾸면 이전 기본은 꺼진다
        c.put("/v1/locations/$a") { auth(uid); jsonBody(); setBody(locBody(name = "A", isDefault = true)) }
        defaults = c.list(uid).map { it.jsonObject }.filter { it["isDefault"]!!.jsonPrimitive.boolean }
        assertEquals(listOf(a), defaults.map { it["id"]!!.jsonPrimitive.content })
    }

    @Test
    fun at_most_ten_locations_per_user_and_deleted_ones_do_not_count() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val ids = (1..10).map { c.create(uid, locBody(name = "L$it")).also { r -> assertEquals(HttpStatusCode.Created, r.status) }.json()["id"]!!.jsonPrimitive.content }
        assertEquals(HttpStatusCode.Conflict, c.create(uid, locBody(name = "L11")).status)
        c.delete("/v1/locations/${ids[0]}") { auth(uid) }
        assertEquals(HttpStatusCode.Created, c.create(uid, locBody(name = "L11")).status)
        assertEquals(10, c.list(uid).size)
    }

    @Test
    fun location_input_validation() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(name = " ")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(equipment = "[\"TREADMILL\"]")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(plates = "[{\"kg\":20,\"pairs\":0}]")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(plates = "[{\"kg\":-5,\"pairs\":1}]")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(plates = "[{\"kg\":20,\"pairs\":1},{\"kg\":20,\"pairs\":2}]")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(dumbbells = "[0]")).status)
        assertEquals(HttpStatusCode.BadRequest, c.create(uid, locBody(barKg = "-1")).status)
        val dup = Ids.newId().toString()
        assertEquals(HttpStatusCode.Created, c.create(uid, """{"id":"$dup","name":"x"}""").status)
        assertEquals(HttpStatusCode.Conflict, c.create(uid, """{"id":"$dup","name":"y"}""").status)
        assertTrue(c.list(uid).first().jsonObject["equipment"]!!.jsonArray.isEmpty())
    }

    @Test
    fun settings_current_location_can_be_set_cleared_and_must_be_own() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val mine = c.create(uid).json()["id"]!!.jsonPrimitive.content
        val theirs = c.create(other).json()["id"]!!.jsonPrimitive.content

        assertTrue(c.get("/v1/me/settings") { auth(uid) }.json()["currentLocationId"] == null)
        assertEquals(mine, c.putSettings(uid, """{"currentLocationId":"$mine"}""").json()["currentLocationId"]!!.jsonPrimitive.content)
        assertEquals(HttpStatusCode.BadRequest, c.putSettings(uid, """{"currentLocationId":"$theirs"}""").status)
        assertEquals(HttpStatusCode.BadRequest, c.putSettings(uid, """{"currentLocationId":"${Ids.newId()}"}""").status)
        assertEquals(HttpStatusCode.BadRequest, c.putSettings(uid, """{"currentLocationId":"not-a-uuid"}""").status)
        // 다른 설정만 바꿔도 현재 장소는 유지
        assertEquals(mine, c.putSettings(uid, """{"defaultRestSec":90}""").json()["currentLocationId"]!!.jsonPrimitive.content)
        // null 로 비움
        val cleared = c.putSettings(uid, """{"currentLocationId":null}""").json()
        assertTrue(cleared["currentLocationId"] == null || cleared["currentLocationId"] is JsonNull)

        // 장소를 지우면 현재 장소도 비워진다
        c.putSettings(uid, """{"currentLocationId":"$mine"}""")
        c.delete("/v1/locations/$mine") { auth(uid) }
        assertTrue(c.get("/v1/me/settings") { auth(uid) }.json()["currentLocationId"] == null)
        assertEquals(HttpStatusCode.BadRequest, c.putSettings(uid, """{"currentLocationId":"$mine"}""").status)
    }

    // ------------------------------------------------------------ 종목 기구

    private suspend fun HttpClient.exercises(uid: UUID, query: String = ""): List<kotlinx.serialization.json.JsonObject> =
        get("/v1/exercises$query") { auth(uid) }.jsonList().map { it.jsonObject }

    private fun List<kotlinx.serialization.json.JsonObject>.ids() = map { it["id"]!!.jsonPrimitive.content }.toSet()

    @Test
    fun exercise_search_filters_by_location_equipment_and_empty_means_no_filter() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val dumbbell = seedExercise(uid, "BICEPS", type = "DUMBBELL", equipment = listOf("DUMBBELL"))
        val dumbbellBench = seedExercise(uid, "CHEST", type = "DUMBBELL", equipment = listOf("DUMBBELL", "BENCH"))
        val barbell = seedExercise(uid, "BACK", equipment = listOf("BARBELL"))
        val free = seedExercise(uid, "ABS", type = "BODYWEIGHT")

        val gym = c.create(uid, locBody(name = "홈짐", equipment = "[\"DUMBBELL\",\"BENCH\"]")).json()["id"]!!.jsonPrimitive.content
        val unspecified = c.create(uid, locBody(name = "미지정", equipment = "[]")).json()["id"]!!.jsonPrimitive.content

        val filtered = c.exercises(uid, "?locationId=$gym").ids()
        assertTrue(dumbbell.toString() in filtered && dumbbellBench.toString() in filtered)
        assertTrue(free.toString() in filtered, "사용자 종목(기구 없음)은 항상 보인다")
        assertFalse(barbell.toString() in filtered)
        // 기본 종목도 거른다: 스쿼트(BARBELL+RACK)는 빠지고 푸시업(기구 없음)은 남는다
        assertFalse("019b76da-4000-7000-8000-000000000001" in filtered)
        assertTrue("019b76da-4000-7000-8000-00000000003f" in filtered)

        val all = c.exercises(uid, "?locationId=$unspecified").ids()
        assertTrue(barbell.toString() in all && "019b76da-4000-7000-8000-000000000001" in all)
        assertEquals(c.exercises(uid).ids(), all)

        assertEquals(HttpStatusCode.NotFound, c.get("/v1/exercises?locationId=${Ids.newId()}") { auth(uid) }.status)
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/exercises?locationId=zzz") { auth(uid) }.status)
    }

    @Test
    fun built_in_exercises_have_equipment_seeded() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        // 다른 테스트가 만든 owner=null 종목이 섞일 수 있으니 V2 시드 id 만 본다
        val builtIn = c.exercises(uid).filter { it["id"]!!.jsonPrimitive.content.startsWith("019b76da-4000-7000-8000-") }
        assertTrue(builtIn.size >= 77)
        fun eq(id: String) = builtIn.first { it["id"]!!.jsonPrimitive.content == id }["equipment"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet()
        assertEquals(setOf("BARBELL", "RACK"), eq("019b76da-4000-7000-8000-000000000001")) // 스쿼트
        assertEquals(setOf("BARBELL", "RACK", "BENCH"), eq("019b76da-4000-7000-8000-000000000003")) // 벤치프레스
        assertEquals(setOf("BARBELL"), eq("019b76da-4000-7000-8000-000000000006")) // 데드리프트
        assertEquals(setOf("DUMBBELL", "BENCH"), eq("019b76da-4000-7000-8000-000000000013")) // 덤벨 프레스
        assertEquals(setOf("CABLE"), eq("019b76da-4000-7000-8000-000000000028")) // 랫 풀다운
        assertEquals(setOf("MACHINE"), eq("019b76da-4000-7000-8000-000000000025")) // 레그 프레스
        assertEquals(setOf("SMITH"), eq("019b76da-4000-7000-8000-000000000031")) // 스미스 스쿼트
        assertEquals(setOf("PULLUP_BAR"), eq("019b76da-4000-7000-8000-00000000003c")) // 풀업
        assertEquals(setOf("DIP_BAR"), eq("019b76da-4000-7000-8000-00000000003e")) // 딥스
        assertEquals(emptySet(), eq("019b76da-4000-7000-8000-00000000003f")) // 푸시업
        assertEquals(setOf("BAND"), eq("019b76da-4000-7000-8000-000000000047"))
        assertEquals(setOf("CARDIO"), eq("019b76da-4000-7000-8000-00000000004a"))
        // 바벨·덤벨·머신·밴드·유산소 종목은 모두 기구가 지정돼 있다
        val missing = builtIn.filter { it["type"]!!.jsonPrimitive.content != "BODYWEIGHT" && it["equipment"]!!.jsonArray.isEmpty() }
        assertTrue(missing.isEmpty(), missing.joinToString { it["nameKo"]!!.jsonPrimitive.content })
    }

    @Test
    fun user_exercise_equipment_input_is_validated_and_kept_when_omitted() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = Ids.newId()
        fun body(equipment: String?) =
            """{"id":"$id","nameKo":"내 종목","type":"BARBELL","primaryMuscle":"CHEST"${if (equipment != null) ",\"equipment\":$equipment" else ""}}"""
        assertEquals(HttpStatusCode.BadRequest, c.post("/v1/exercises") { auth(uid); jsonBody(); setBody(body("[\"LASER\"]")) }.status)
        val created = c.post("/v1/exercises") { auth(uid); jsonBody(); setBody(body("[\"BENCH\",\"BENCH\",\"BARBELL\"]")) }
        assertEquals(HttpStatusCode.Created, created.status)
        assertEquals(listOf("BENCH", "BARBELL"), created.json()["equipment"]!!.jsonArray.map { it.jsonPrimitive.content })
        // 수정에서 equipment 를 생략하면 유지, 주면 교체
        assertEquals(listOf("BENCH", "BARBELL"), c.put("/v1/exercises/$id") { auth(uid); jsonBody(); setBody(body(null)) }.json()["equipment"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(listOf("CABLE"), c.put("/v1/exercises/$id") { auth(uid); jsonBody(); setBody(body("[\"CABLE\"]")) }.json()["equipment"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertTrue(c.put("/v1/exercises/$id") { auth(uid); jsonBody(); setBody(body("[]")) }.json()["equipment"]!!.jsonArray.isEmpty())
        // 등록 때 생략하면 빈 배열
        val id2 = Ids.newId()
        val plain = c.post("/v1/exercises") { auth(uid); jsonBody(); setBody("""{"id":"$id2","nameKo":"맨몸","type":"BODYWEIGHT","primaryMuscle":"ABS"}""") }
        assertTrue(plain.json()["equipment"]!!.jsonArray.isEmpty())
    }
}
