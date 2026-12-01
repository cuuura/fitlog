package com.fitlog.importing

import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

private const val BENCH = "019b76da-4000-7000-8000-000000000003"
private const val SQUAT = "019b76da-4000-7000-8000-000000000001"

private suspend fun HttpClient.imp(uid: UUID, bundle: String, extra: String = "", path: String = "/v1/imports"): HttpResponse =
    post(path) {
        auth(uid); jsonBody()
        setBody("""{"bundle":$bundle${if (extra.isEmpty()) "" else ",$extra"}}""")
    }

private suspend fun HttpClient.units(uid: UUID): Map<String, String> =
    get("/v1/me/settings") { auth(uid) }.obj()["exerciseUnits"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content }

private fun bundle(vararg parts: String) = "{" + (listOf(""""schemaVersion":1""") + parts).joinToString(",") + "}"

class ExerciseUnitImportTest {
    @Test
    fun exercise_unit_and_top_level_units_are_saved_with_import() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val newId = UUID.randomUUID().toString()
        val b = bundle(
            """"exercises":[{"id":"$newId","nameKo":"단위테스트 머신","type":"MACHINE","primaryMuscle":"BACK","unit":"LB"}]""",
            """"exerciseUnits":{"$BENCH":"LB","$SQUAT":"KG"}""",
        )
        // 미리보기는 쓰지 않는다
        assertEquals(HttpStatusCode.OK, c.imp(uid, b, path = "/v1/imports/preview").status)
        assertEquals(emptyMap(), c.units(uid))

        val r = c.imp(uid, b)
        assertEquals(HttpStatusCode.Created, r.status)
        assertEquals(mapOf(newId to "LB", BENCH to "LB"), c.units(uid))
        assertEquals(2, r.obj()["summary"]!!.jsonObject["exerciseUnits"]!!.jsonPrimitive.content.toInt())

        // 같은 묶음 다시: 바뀐 것이 없다(200)
        assertEquals(HttpStatusCode.OK, c.imp(uid, b).status)
        assertEquals(mapOf(newId to "LB", BENCH to "LB"), c.units(uid))

        // KG 로 되돌리면 키가 지워진다
        val back = bundle(""""exerciseUnits":{"$BENCH":"KG"}""")
        assertEquals(HttpStatusCode.Created, c.imp(uid, back).status)
        assertEquals(mapOf(newId to "LB"), c.units(uid))
    }

    @Test
    fun unit_applies_to_existing_exercise_matched_by_name() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val b = bundle(""""exercises":[{"nameKo":"벤치프레스","type":"BARBELL","primaryMuscle":"CHEST","unit":"LB"}]""")
        assertEquals(HttpStatusCode.Created, c.imp(uid, b).status)
        assertEquals(mapOf(BENCH to "LB"), c.units(uid))
    }

    @Test
    fun invalid_units_and_invisible_ids_are_validation_errors() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val stranger = UUID.randomUUID().toString()
        // 다른 사용자의 종목도 보이지 않는다
        val otherEx = UUID.randomUUID().toString()
        assertEquals(
            HttpStatusCode.Created,
            c.imp(other, bundle(""""exercises":[{"id":"$otherEx","nameKo":"남의 종목","type":"MACHINE","primaryMuscle":"BACK"}]""")).status,
        )
        val r = c.imp(
            uid,
            bundle(
                """"exercises":[{"nameKo":"좋은 종목","type":"MACHINE","primaryMuscle":"BACK","unit":"STONE"}]""",
                """"exerciseUnits":{"$stranger":"LB","$otherEx":"LB","not-a-uuid":"LB","$BENCH":"STONE"}""",
            ),
        )
        assertEquals(HttpStatusCode.BadRequest, r.status)
        val e = r.obj()["error"]!!.jsonObject
        assertEquals("VALIDATION_FAILED", e.str("code"))
        val paths = e["details"]!!.jsonArray.map { it.str("path")!! }
        assertTrue("/exercises/0/unit" in paths, paths.toString())
        assertTrue("/exerciseUnits/not-a-uuid" in paths, paths.toString())
        assertTrue("/exerciseUnits/$BENCH" in paths, paths.toString())
        assertEquals(emptyMap(), c.units(uid))

        // 스키마는 맞지만 보이지 않는 id
        val r2 = c.imp(uid, bundle(""""exerciseUnits":{"$stranger":"LB","$otherEx":"LB"}"""))
        assertEquals(HttpStatusCode.BadRequest, r2.status)
        val paths2 = r2.obj()["error"]!!.jsonObject["details"]!!.jsonArray.map { it.str("path")!! }
        assertEquals(setOf("/exerciseUnits/$stranger", "/exerciseUnits/$otherEx"), paths2.toSet())
        assertEquals(emptyMap(), c.units(other))
    }

    @Test
    fun units_are_not_saved_when_import_needs_resolution() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val b = bundle(
            """"exerciseUnits":{"$BENCH":"LB"}""",
            """"sessions":[{"startedAt":"2026-11-20T10:00:00+09:00","tz":"Asia/Seoul","exercises":[{"exercise":{"name":"없는운동이름"},"sets":[{"weightKg":50,"reps":5}]}]}]""",
        )
        val r = c.imp(uid, b)
        assertEquals(HttpStatusCode.Conflict, r.status)
        assertEquals(emptyMap(), c.units(uid))
        assertEquals(HttpStatusCode.OK, c.imp(uid, b, path = "/v1/imports/preview").status)
        assertEquals(emptyMap(), c.units(uid))

        val cid = "UNKNOWN_EXERCISE:/sessions/0/exercises/0/exercise"
        val ok = c.imp(uid, b, """"resolutions":{"$cid":{"action":"MAP_TO","exerciseId":"$SQUAT"}}""")
        assertEquals(HttpStatusCode.Created, ok.status)
        assertEquals(mapOf(BENCH to "LB"), c.units(uid))
    }
}
