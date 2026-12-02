package com.fitlog.account

import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** contracts/v1.2/prescription-guard.md 1-1: 설정 API exerciseWeightSteps (merge-patch + 검증) */
class ExerciseWeightStepsApiTest {
    private suspend fun HttpClient.put(uid: UUID, body: String): Pair<HttpStatusCode, JsonObject> {
        val r = put("/v1/me/settings") { auth(uid); jsonBody(); setBody(body) }
        return r.status to Json.parseToJsonElement(r.bodyAsText()).jsonObject
    }

    @Test
    fun weight_steps_merge_patch_and_validation() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val a = UUID.randomUUID().toString()
        val b = UUID.randomUUID().toString()

        // 처음에는 빈 객체
        assertEquals(emptySet(), c.get("/v1/me/settings") { auth(uid) }.bodyAsText().let { Json.parseToJsonElement(it).jsonObject["exerciseWeightSteps"]!!.jsonObject.keys })

        val (s1, o1) = c.put(uid, """{"exerciseWeightSteps":{"$a":{"mode":"STEP","step":5,"min":15}}}""")
        assertEquals(HttpStatusCode.OK, s1)
        val pa = o1["exerciseWeightSteps"]!!.jsonObject[a]!!.jsonObject
        assertEquals("STEP", pa["mode"]!!.jsonPrimitive.content)
        assertEquals("KG", pa["unit"]!!.jsonPrimitive.content) // unit 을 비우면 종목 표시 단위(기본 KG)

        // 같은 요청에서 단위를 LB 로 바꾸면 비운 unit 은 LB 로 채워진다
        val (s2, o2) = c.put(uid, """{"exerciseUnits":{"$b":"LB"},"exerciseWeightSteps":{"$b":{"mode":"LIST","values":[12,10,10]}}}""")
        assertEquals(HttpStatusCode.OK, s2)
        val pb = o2["exerciseWeightSteps"]!!.jsonObject[b]!!.jsonObject
        assertEquals("LB", pb["unit"]!!.jsonPrimitive.content)
        assertEquals(listOf("10.0", "12.0"), (pb["values"] as kotlinx.serialization.json.JsonArray).map { it.jsonPrimitive.content })
        assertEquals(setOf(a, b), o2["exerciseWeightSteps"]!!.jsonObject.keys)

        // 설정의 다른 키만 보내면 유지, null 이면 그 종목만 삭제
        assertEquals(setOf(a, b), c.put(uid, """{"keepScreenOn":false}""").second["exerciseWeightSteps"]!!.jsonObject.keys)
        assertEquals(setOf(b), c.put(uid, """{"exerciseWeightSteps":{"$a":null}}""").second["exerciseWeightSteps"]!!.jsonObject.keys)

        // 검증 400: 필드 경로 포함, 아무것도 바뀌지 않는다
        val overlap = """{"exerciseWeightSteps":{"$a":{"mode":"SEGMENTS","segments":[{"from":15,"to":50,"step":5},{"from":40,"to":90,"step":10}]}}}"""
        val (s3, o3) = c.put(uid, overlap)
        assertEquals(HttpStatusCode.BadRequest, s3)
        assertTrue(o3.toString().contains("segments[1].from"), o3.toString())
        for (bad in listOf(
            """{"exerciseWeightSteps":{"$a":{"mode":"STEP"}}}""",
            """{"exerciseWeightSteps":{"$a":{"mode":"STEP","step":0}}}""",
            """{"exerciseWeightSteps":{"$a":{"mode":"STEP","step":2.555}}}""",
            """{"exerciseWeightSteps":{"$a":{"mode":"NOPE","step":5}}}""",
            """{"exerciseWeightSteps":{"$a":{"mode":"STEP","step":5,"min":50,"max":10}}}""",
            """{"exerciseWeightSteps":{"$a":{"mode":"LIST","values":[]}}}""",
            """{"exerciseWeightSteps":{"not-a-uuid":{"mode":"STEP","step":5}}}""",
            """{"exerciseWeightSteps":[1]}""",
            """{"exerciseWeightSteps":{"$a":5}}""",
        )) assertEquals(HttpStatusCode.BadRequest, c.put(uid, bad).first, bad)
        assertEquals(setOf(b), c.put(uid, "{}").second["exerciseWeightSteps"]!!.jsonObject.keys)
    }
}
