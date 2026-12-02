package com.fitlog.trainer

import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.Times
import com.fitlog.session.exJson
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.request
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpMethod
import io.ktor.http.HttpStatusCode
import io.ktor.server.testing.ApplicationTestBuilder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.transactions.transaction
import java.util.UUID
import kotlin.test.assertEquals

/** 트레이너 테스트 공용 도구 */

const val SQUAT_ID = "019b76da-4000-7000-8000-000000000001"

/** 스쿼트 한 종목짜리 최소 프로그램 정의 */
fun programDef(name: String = "Assigned Program", exercise: String = """{"id":"$SQUAT_ID"}""") = """
    {"schemaVersion":1,"name":"$name","description":"d",
     "lifts":{"squat":{"exercise":$exercise}},
     "progression":{"squat":{"type":"LINEAR","incrementKg":2.5}},
     "days":[{"key":"A","name":"Day A","exercises":[{"lift":"squat","sets":[{"count":5,"reps":5,"load":{"type":"WORKING"}}]}]}]}
""".trimIndent()

suspend fun HttpClient.call(method: HttpMethod, path: String, uid: UUID, body: String? = null): HttpResponse =
    request(path) {
        this.method = method
        auth(uid)
        if (body != null) {
            jsonBody()
            setBody(body)
        }
    }

suspend fun HttpClient.get(path: String, uid: UUID) = call(HttpMethod.Get, path, uid)
suspend fun HttpClient.post(path: String, uid: UUID, body: String = "{}") = call(HttpMethod.Post, path, uid, body)
suspend fun HttpClient.put(path: String, uid: UUID, body: String = "{}") = call(HttpMethod.Put, path, uid, body)
suspend fun HttpClient.patch(path: String, uid: UUID, body: String = "{}") = call(HttpMethod.Patch, path, uid, body)
suspend fun HttpClient.del(path: String, uid: UUID) = call(HttpMethod.Delete, path, uid)

/** 에러 응답의 code */
suspend fun HttpResponse.errCode(): String =
    Json.parseToJsonElement(bodyAsText()).jsonObject["error"]!!.jsonObject["code"]!!.jsonPrimitive.content

suspend fun HttpResponse.expect(status: HttpStatusCode, code: String? = null): HttpResponse {
    val text = bodyAsText()
    assertEquals(status, this.status, text)
    if (code != null) assertEquals(code, Json.parseToJsonElement(text).jsonObject["error"]!!.jsonObject["code"]!!.jsonPrimitive.content, text)
    return this
}

fun JsonElement.s(key: String): String = jsonObject.getValue(key).jsonPrimitive.content
fun JsonElement.o(key: String): JsonObject = jsonObject.getValue(key).jsonObject
fun JsonElement.a(key: String) = jsonObject.getValue(key).jsonArray

/** 트레이너(기능 켬)·회원 한 쌍과 연결 */
class Pair2(val c: HttpClient, val trainer: UUID, val member: UUID, val linkId: String, val inviteCode: String)

suspend fun HttpClient.enableTrainer(uid: UUID) {
    put("/v1/me/trainer", uid, """{"enabled":true}""").expect(HttpStatusCode.OK)
}

/** 트레이너가 초대를 만들고 [member] 가 수락한다. 코드 반환 */
suspend fun HttpClient.connect(trainer: UUID, member: UUID, shareBody: Boolean? = null): Pair<String, String> {
    val code = post("/v1/trainer/invites", trainer, "{}").expect(HttpStatusCode.Created).obj().s("code")
    val body = if (shareBody == null) "{}" else """{"shareBody":$shareBody}"""
    val link = post("/v1/trainer-invites/$code/accept", member, body).expect(HttpStatusCode.Created).obj().s("linkId")
    return code to link
}

suspend fun ApplicationTestBuilder.linkedPair(shareBody: Boolean? = null): Pair2 {
    startApplication()
    val c = jsonClient()
    val trainer = createUser()
    val member = createUser()
    c.enableTrainer(trainer)
    val (code, link) = c.connect(trainer, member, shareBody)
    return Pair2(c, trainer, member, link, code)
}

fun insertOwnExercise(owner: UUID, nameKo: String = "내 종목 ${UUID.randomUUID().toString().take(6)}", type: String = "BARBELL"): UUID {
    val id = Ids.newId()
    transaction {
        Exercises.insert {
            it[Exercises.id] = id
            it[ownerId] = owner
            it[Exercises.nameKo] = nameKo
            it[Exercises.type] = type
            it[primaryMuscle] = "CHEST"
            it[secondaryMuscles] = emptyList()
            it[createdAt] = Times.now()
            it[updatedAt] = Times.now()
            it[serverSeq] = ChangeSeq.next
        }
    }
    return id
}

/** 회원 세션 하나를 만든다(종목 1개·세트 2개). (sessionId, sessionExerciseId, setId) 반환 */
class SessionIds(val session: String, val exercise: String, val set: String)

suspend fun HttpClient.createMemberSession(member: UUID, startedAt: String = "2026-11-26T10:00:00Z"): SessionIds {
    val ex = insertOwnExercise(member)
    val sid = newId()
    val seId = newId()
    val setId = newId()
    val body = sessionJson(
        id = sid, startedAt = startedAt, endedAt = startedAt.replace("T10", "T11"),
        exercises = listOf(exJson(seId, ex, 0, listOf(setJson(setId), setJson(newId(), position = 1)))),
    )
    put("/v1/sessions/$sid", member, body).expect(HttpStatusCode.OK)
    return SessionIds(sid, seId, setId)
}
