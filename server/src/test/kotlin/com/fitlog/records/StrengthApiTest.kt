package com.fitlog.records

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.session.arr
import com.fitlog.session.change
import com.fitlog.session.exJson
import com.fitlog.session.get
import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.pull
import com.fitlog.session.push
import com.fitlog.session.putSession
import com.fitlog.session.sessionJson
import com.fitlog.session.setJson
import com.fitlog.session.str
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import com.fitlog.core.OneRmMeasurements
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StrengthApiTest {
    private val squat = Big3.SQUAT
    private val bench = Big3.BENCH
    private val deadlift = Big3.DEADLIFT
    private val frontSquat = UUID.fromString("019b76da-4000-7000-8000-000000000002")

    private fun ago(days: Long) = Instant.now().minus(days, ChronoUnit.DAYS).truncatedTo(ChronoUnit.SECONDS).toString()

    private suspend fun HttpClient.oneRm(uid: UUID, ex: UUID, w: String, at: String, extra: String = "", id: String = newId()): HttpResponse =
        post("/v1/exercises/$ex/one-rm") {
            auth(uid); jsonBody(); setBody("""{"id":"$id","weightKg":$w,"measuredAt":"$at"$extra}""")
        }

    private suspend fun HttpClient.current(uid: UUID, ex: UUID): JsonObject? =
        get("/v1/exercises/$ex/records") { auth(uid) }.obj()["currentOneRm"]?.jsonObject

    private suspend fun HttpResponse.obj(): JsonObject = kotlinx.serialization.json.Json.parseToJsonElement(bodyAsText()).jsonObject

    private suspend fun HttpClient.doneSession(uid: UUID, ex: UUID, w: String, reps: String, daysAgo: Long) {
        val sid = newId()
        val at = ago(daysAgo)
        val set = setJson(position = 0, weightKg = w, reps = reps, completed = false, extra = """"completedAt":"$at"""")
        val res = putSession(uid, sid, sessionJson(id = sid, startedAt = at, endedAt = at, exercises = listOf(exJson(exerciseId = ex, sets = listOf(set)))))
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
    }

    @Test
    fun one_rm_rest_validates_range_and_calculated_inputs_and_returns_method() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        for (w in listOf("0.5", "501", "0", "-3")) {
            val r = c.oneRm(uid, squat, w, ago(1))
            assertEquals(HttpStatusCode.BadRequest, r.status, w)
            assertEquals("weightKg", r.obj()["error"]!!.str("field"))
        }
        assertEquals("reps", c.oneRm(uid, squat, "100", ago(1), ""","method":"CALCULATED","sourceWeightKg":90""").obj()["error"]!!.str("field"))
        assertEquals("reps", c.oneRm(uid, squat, "100", ago(1), ""","method":"CALCULATED","reps":11,"sourceWeightKg":90""").obj()["error"]!!.str("field"))
        assertEquals("sourceWeightKg", c.oneRm(uid, squat, "100", ago(1), ""","method":"CALCULATED","reps":5""").obj()["error"]!!.str("field"))
        assertEquals("method", c.oneRm(uid, squat, "100", ago(1), ""","method":"X"""").obj()["error"]!!.str("field"))

        val tested = c.oneRm(uid, squat, "140", ago(1))
        assertEquals(HttpStatusCode.Created, tested.status)
        assertEquals("TESTED", tested.obj().str("method"))
        val calc = c.oneRm(uid, squat, "112.5", ago(2), ""","method":"CALCULATED","reps":5,"sourceWeightKg":100""")
        assertEquals(HttpStatusCode.Created, calc.status)
        assertEquals("CALCULATED", calc.obj().str("method"))
        assertEquals("5", calc.obj().str("reps"))
        assertEquals(100.0, calc.obj()["sourceWeightKg"]!!.jsonPrimitive.double)
        val list = c.get("/v1/exercises/$squat/one-rm") { auth(uid) }.arr()
        assertEquals(2, list.size)
    }

    @Test
    fun current_one_rm_priority_tested_calculated_estimated_inferred() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        // 기록이 없고 기준(스쿼트)도 없으면 없음
        assertNull(c.current(uid, frontSquat))
        // 자동 추정(최근 90일 세트)
        c.doneSession(uid, squat, "100", "5", 5)
        assertEquals("ESTIMATED", c.current(uid, squat)!!.str("source"))
        // 3대에서 유추: 프런트 스쿼트 = 스쿼트 현재 × 0.8 (본인 기록이 없을 때만)
        val inf = c.current(uid, frontSquat)!!
        assertEquals("INFERRED", inf.str("source"))
        assertEquals(squat.toString(), inf.str("inferredFrom"))
        assertEquals(0.8, inf["inferenceRatio"]!!.jsonPrimitive.double)
        val estimated = c.current(uid, squat)!!["oneRmKg"]!!.jsonPrimitive.double
        assertEquals(Math.round(estimated * 0.8 * 100) / 100.0, inf["oneRmKg"]!!.jsonPrimitive.double, 0.011)
        // 환산이 자동 추정을 이긴다
        c.oneRm(uid, squat, "120", ago(3), ""","method":"CALCULATED","reps":3,"sourceWeightKg":110""")
        assertEquals("CALCULATED", c.current(uid, squat)!!.str("source"))
        // 실측이 환산을 이긴다(더 오래됐어도)
        val testedId = newId()
        c.oneRm(uid, squat, "130", ago(40), id = testedId)
        val cur = c.current(uid, squat)!!
        assertEquals("MEASURED", cur.str("source"))
        assertEquals(130.0, cur["oneRmKg"]!!.jsonPrimitive.double)
        // 같은 종류에서는 최근 값
        c.oneRm(uid, squat, "135", ago(10))
        assertEquals(135.0, c.current(uid, squat)!!["oneRmKg"]!!.jsonPrimitive.double)
        // 프런트 스쿼트는 이제 스쿼트 실측 135 기준 108
        assertEquals(108.0, c.current(uid, frontSquat)!!["oneRmKg"]!!.jsonPrimitive.double)
        // 본인 기록이 생기면 유추하지 않는다
        c.oneRm(uid, frontSquat, "90", ago(1))
        val own = c.current(uid, frontSquat)!!
        assertEquals("MEASURED", own.str("source"))
        // 비율이 없는 종목(내 종목)은 유추하지 않는다
        val custom = insertExercise(uid, "BARBELL")
        assertNull(c.current(uid, custom))
        // 삭제하면 사라진다
        assertEquals(HttpStatusCode.NoContent, c.delete("/v1/one-rm/$testedId") { auth(uid) }.status)
    }

    @Test
    fun suggest_reports_inferred_source() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.oneRm(uid, bench, "100", ago(2))
        val ohp = UUID.fromString("019b76da-4000-7000-8000-000000000009")
        assertEquals(65.0, c.current(uid, ohp)!!["oneRmKg"]!!.jsonPrimitive.double)
    }

    @Test
    fun strength_summary_total_estimate_flag_and_empty_values() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val empty = c.get("/v1/me/strength-summary") { auth(uid) }.obj()
        assertEquals(3, empty["lifts"]!!.jsonArray.size)
        assertEquals("SQUAT", empty["lifts"]!!.jsonArray[0].str("key"))
        assertNull(empty["totalKg"])
        assertFalse(empty["totalIncludesEstimate"]!!.jsonPrimitive.boolean)
        assertNull(empty["bodyweightKg"])

        c.oneRm(uid, squat, "140", ago(1))
        c.oneRm(uid, bench, "100", ago(1), ""","method":"CALCULATED","reps":5,"sourceWeightKg":87""")
        val partial = c.get("/v1/me/strength-summary") { auth(uid) }.obj()
        assertNull(partial["totalKg"])
        assertNull(partial["bodyweightMultiple"])
        assertEquals("MEASURED", partial["lifts"]!!.jsonArray[0].str("source"))
        assertEquals("CALCULATED", partial["lifts"]!!.jsonArray[1].str("source"))
        assertNull(partial["lifts"]!!.jsonArray[2]["oneRmKg"])

        // CALCULATED 만 섞이면 추정 아님
        c.oneRm(uid, deadlift, "180", ago(1))
        c.post("/v1/body/measurements") { auth(uid); jsonBody(); setBody("""{"id":"${newId()}","measuredAt":"${ago(1)}","weightKg":80}""") }
        val full = c.get("/v1/me/strength-summary") { auth(uid) }.obj()
        assertEquals(420.0, full["totalKg"]!!.jsonPrimitive.double)
        assertFalse(full["totalIncludesEstimate"]!!.jsonPrimitive.boolean)
        assertEquals(80.0, full["bodyweightKg"]!!.jsonPrimitive.double)
        assertEquals(5.25, full["bodyweightMultiple"]!!.jsonPrimitive.double)

        // 체지방만 있는 최신 측정은 체중으로 쓰이지 않는다
        c.post("/v1/body/measurements") { auth(uid); jsonBody(); setBody("""{"id":"${newId()}","measuredAt":"${Instant.now()}","bodyFatPct":18.5}""") }
        assertEquals(80.0, c.get("/v1/me/strength-summary") { auth(uid) }.obj()["bodyweightKg"]!!.jsonPrimitive.double)

        // 자동 추정이 섞이면 표시
        val uid2 = createUser()
        c.oneRm(uid2, squat, "140", ago(1))
        c.oneRm(uid2, bench, "100", ago(1))
        c.doneSession(uid2, deadlift, "150", "3", 4)
        val est = c.get("/v1/me/strength-summary") { auth(uid2) }.obj()
        assertTrue(est["totalIncludesEstimate"]!!.jsonPrimitive.boolean)
        assertEquals("ESTIMATED", est["lifts"]!!.jsonArray[2].str("source"))
        assertTrue(est["totalKg"] != null)
    }

    @Test
    fun body_measurement_accepts_partial_values_and_validates_ranges() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        suspend fun post(body: String) = c.post("/v1/body/measurements") { auth(uid); jsonBody(); setBody(body) }
        val at = ago(1)
        val ok = post("""{"id":"${newId()}","measuredAt":"$at","bodyFatPct":18.46,"skeletalMuscleKg":34.2}""")
        assertEquals(HttpStatusCode.Created, ok.status, ok.bodyAsText())
        assertEquals("18.5", ok.obj().str("bodyFatPct"))
        assertNull(ok.obj()["weightKg"])
        assertEquals("weightKg", post("""{"id":"${newId()}","measuredAt":"$at"}""").obj()["error"]!!.str("field"))
        assertEquals("bodyFatPct", post("""{"id":"${newId()}","measuredAt":"$at","bodyFatPct":2.9}""").obj()["error"]!!.str("field"))
        assertEquals("bodyFatPct", post("""{"id":"${newId()}","measuredAt":"$at","bodyFatPct":60.1}""").obj()["error"]!!.str("field"))
        assertEquals("skeletalMuscleKg", post("""{"id":"${newId()}","measuredAt":"$at","skeletalMuscleKg":9}""").obj()["error"]!!.str("field"))
        assertEquals("skeletalMuscleKg", post("""{"id":"${newId()}","measuredAt":"$at","skeletalMuscleKg":80.5}""").obj()["error"]!!.str("field"))
    }

    @Test
    fun sync_one_rm_push_pull_lww_validation_and_foreign_exercise() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val id = newId()
        val t1 = "2026-11-20T10:00:00.000Z"
        val t2 = "2026-11-20T10:05:00.000Z"
        fun payload(w: String, extra: String = "") = """{"exerciseId":"$squat","weightKg":$w,"measuredAt":"2026-11-20T01:00:00Z"$extra}"""
        val r1 = c.push(uid, change("one_rm_measurement", id, at = t1, payload = payload("140"))).obj()["results"]!!.jsonArray[0]
        assertEquals("applied", r1.str("status"))
        // 더 새로운 변경이 이기고, 옛 변경은 conflict
        assertEquals("applied", c.push(uid, change("one_rm_measurement", id, at = t2, payload = payload("142.5", ""","method":"CALCULATED","reps":4,"sourceWeightKg":125"""))).obj()["results"]!!.jsonArray[0].str("status"))
        val old = c.push(uid, change("one_rm_measurement", id, at = t1, payload = payload("100"))).obj()["results"]!!.jsonArray[0]
        assertEquals("conflict", old.str("status"))
        assertEquals("142.5", old["server"]!!["payload"]!!.str("weightKg"))

        val pulled = c.pull(uid, 0).obj()["changes"]!!.jsonArray.filter { it.str("entity") == "one_rm_measurement" }
        assertEquals(1, pulled.size)
        val p = pulled[0]["payload"]!!
        assertEquals("CALCULATED", p.str("method"))
        assertEquals("4", p.str("reps"))
        assertEquals(125.0, p["sourceWeightKg"]!!.jsonPrimitive.double)
        assertEquals(squat.toString(), p.str("exerciseId"))

        // 검증 실패 / 다른 사용자 종목
        suspend fun status(body: String, at: String = t2) =
            c.push(uid, change("one_rm_measurement", newId(), at = at, payload = body))
        for (bad in listOf(payload("0.5"), payload("501"), payload("100", ""","method":"CALCULATED""""), payload("100", ""","method":"Z""""))) {
            val raw = status(bad).bodyAsText(); val res = obj(raw)["results"]?.jsonArray?.get(0) ?: error(raw)
            assertEquals("rejected", res.str("status"), bad)
            assertEquals("VALIDATION_FAILED", res.str("code"), bad)
        }
        val foreign = insertExercise(other, "BARBELL")
        val fr = c.push(uid, change("one_rm_measurement", newId(), at = t2, payload = """{"exerciseId":"$foreign","weightKg":100,"measuredAt":"2026-11-20T01:00:00Z"}""")).obj()["results"]!!.jsonArray[0]
        assertEquals("rejected", fr.str("status"))
        assertEquals("FORBIDDEN", fr.str("code"))
        // 남의 행 id 는 FORBIDDEN
        assertEquals("FORBIDDEN", c.push(other, change("one_rm_measurement", id, at = "2026-11-21T00:00:00Z", payload = payload("1"))).obj()["results"]!!.jsonArray[0].str("code"))

        // REST 로 쓴 행도 pull 에 나온다
        val restId = newId()
        assertEquals(HttpStatusCode.Created, c.oneRm(uid, bench, "100", ago(1), id = restId).status)
        val after = c.pull(uid, 0).obj()["changes"]!!.jsonArray.filter { it.str("entity") == "one_rm_measurement" }
        assertTrue(after.any { it.str("id") == restId })
        // 삭제 op
        assertEquals("applied", c.push(uid, change("one_rm_measurement", id, "DELETE", "2026-11-22T00:00:00.000Z")).obj()["results"]!!.jsonArray[0].str("status"))
        val del = c.pull(uid, 0).obj()["changes"]!!.jsonArray.first { it.str("id") == id }
        assertEquals("DELETE", del.str("op"))
        // 옛 앱처럼 weightKg 만 보낸 신체 측정
        val bid = newId()
        assertEquals("applied", c.push(uid, change("body_measurement", bid, at = t2, payload = """{"measuredAt":"2026-11-20T01:00:00Z","weightKg":70}""")).obj()["results"]!!.jsonArray[0].str("status"))
        val bid2 = newId()
        assertEquals("applied", c.push(uid, change("body_measurement", bid2, at = t2, payload = """{"measuredAt":"2026-11-20T02:00:00Z","bodyFatPct":20.1,"skeletalMuscleKg":33}""")).obj()["results"]!!.jsonArray[0].str("status"))
        val badBody = c.push(uid, change("body_measurement", newId(), at = t2, payload = """{"measuredAt":"2026-11-20T02:00:00Z"}""")).obj()["results"]!!.jsonArray[0]
        assertEquals("VALIDATION_FAILED", badBody.str("code"))
    }

    private suspend fun HttpClient.startWendler(uid: UUID, id: String, tm: String): HttpResponse =
        post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$id","programId":"${ProgramTemplates.idOf("wendler-531-bbb")}","startDate":"2026-11-02","tz":"Asia/Seoul","tm":$tm,"working":{}}""")
        }

    @Test
    fun tm_suggestions_map_keys_round_skip_same_and_exclude_finished() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val a = newId()
        val started = c.startWendler(uid, a, """{"squat":125,"bench":80,"deadlift":150,"ohp":50}""")
        assertEquals(HttpStatusCode.Created, started.status, started.bodyAsText())
        suspend fun sug(q: String) = c.get("/v1/program-instances/tm-suggestions?$q") { auth(uid) }.obj()

        // 현재 1RM 이 없고 oneRmKg 도 없으면 빈 제안
        val none = sug("exerciseId=$bench")
        assertNull(none["oneRmKg"])
        assertEquals(0, none["suggestions"]!!.jsonArray.size)

        val s = sug("exerciseId=$bench&oneRmKg=100")
        assertEquals(100.0, s["oneRmKg"]!!.jsonPrimitive.double)
        val row = s["suggestions"]!!.jsonArray.single()
        assertEquals(a, row.str("instanceId"))
        assertEquals("bench", row.str("liftKey"))
        assertEquals(80.0, row["currentTmKg"]!!.jsonPrimitive.double)
        assertEquals(90.0, row["suggestedTmKg"]!!.jsonPrimitive.double)
        assertEquals(0.9, row["tmPercent"]!!.jsonPrimitive.double)
        assertTrue(row.str("programName")!!.isNotEmpty())

        // 2.5 단위 반올림: 80 * 0.9 = 72 -> 72.5
        assertEquals(72.5, sug("exerciseId=$bench&oneRmKg=80")["suggestions"]!!.jsonArray.single()["suggestedTmKg"]!!.jsonPrimitive.double)
        // 저장된 현재 1RM 을 쓴다(실측 100)
        c.oneRm(uid, bench, "100", ago(1))
        assertEquals(90.0, sug("exerciseId=$bench")["suggestions"]!!.jsonArray.single()["suggestedTmKg"]!!.jsonPrimitive.double)
        // TM 이 이미 같으면 뺀다
        c.patch("/v1/program-instances/$a") { auth(uid); jsonBody(); setBody("""{"adjust":{"tm":{"bench":90}}}""") }
        assertEquals(0, sug("exerciseId=$bench&oneRmKg=100")["suggestions"]!!.jsonArray.size)
        // 다른 종목은 다른 키로 매핑
        assertEquals("squat", sug("exerciseId=$squat&oneRmKg=200")["suggestions"]!!.jsonArray.single().str("liftKey"))
        // 끝난 인스턴스는 제외
        assertEquals(HttpStatusCode.OK, c.patch("/v1/program-instances/$a") { auth(uid); jsonBody(); setBody("""{"status":"FINISHED"}""") }.status)
        assertEquals(0, sug("exerciseId=$squat&oneRmKg=200")["suggestions"]!!.jsonArray.size)
        // 입력 검증
        assertEquals(HttpStatusCode.BadRequest, c.get("/v1/program-instances/tm-suggestions?exerciseId=$squat&oneRmKg=0") { auth(uid) }.status)
    }

    @Test
    fun import_and_export_and_deletion_request_cover_one_rm_and_body_fields() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val at = "2026-11-20T01:00:00Z"
        suspend fun import(bundle: String) = c.post("/v1/imports") { auth(uid); jsonBody(); setBody("""{"bundle":$bundle}""") }
        val first = import(
            """{"schemaVersion":1,"bodyMeasurements":[{"measuredAt":"$at","bodyFatPct":18.5,"skeletalMuscleKg":34}],""" +
                """"oneRmMeasurements":[{"exerciseId":"$squat","weightKg":140,"measuredAt":"$at"},""" +
                """{"exerciseName":"벤치프레스","method":"CALCULATED","reps":5,"sourceWeightKg":87.5,"measuredAt":"$at"}]}""",
        )
        assertEquals(HttpStatusCode.Created, first.status, first.bodyAsText())
        val batchId = first.obj().str("id")!!
        val rows = c.get("/v1/exercises/$bench/one-rm") { auth(uid) }.arr()
        assertEquals(1, rows.size)
        assertEquals("CALCULATED", rows[0].str("method"))
        val calc = rows[0]["weightKg"]!!.jsonPrimitive.double
        assertTrue(calc > 87.5 && calc < 110, "calculated $calc")
        val bodyList = c.get("/v1/body/measurements") { auth(uid) }.arr()
        assertEquals("18.5", bodyList.single().str("bodyFatPct"))
        assertNull(bodyList.single()["weightKg"])

        // 같은 종목·시각·무게를 다른 묶음으로 다시 보내면 충돌
        val dup = import("""{"schemaVersion":1,"note":"again","oneRmMeasurements":[{"exerciseId":"$squat","weightKg":140,"measuredAt":"$at"}]}""")
        assertEquals(HttpStatusCode.Conflict, dup.status)
        val dupText = dup.bodyAsText()
        assertTrue(dupText.contains("ONE_RM_DUPLICATE"), dupText)
        // 범위·필수 검증
        assertEquals(HttpStatusCode.BadRequest, import("""{"schemaVersion":1,"oneRmMeasurements":[{"exerciseId":"$squat","weightKg":501,"measuredAt":"$at"}]}""").status)
        assertEquals(HttpStatusCode.BadRequest, import("""{"schemaVersion":1,"oneRmMeasurements":[{"exerciseId":"$squat","measuredAt":"$at"}]}""").status)
        assertEquals(HttpStatusCode.BadRequest, import("""{"schemaVersion":1,"bodyMeasurements":[{"measuredAt":"$at"}]}""").status)

        // 내보내기
        val json = c.get("/v1/export.json") { auth(uid) }.obj()
        assertEquals(2, json["oneRmMeasurements"]!!.jsonArray.size)
        assertEquals("18.5", json["bodyMeasurements"]!!.jsonArray[0].str("bodyFatPct"))
        val csv = c.get("/v1/export.csv?kind=one_rm") { auth(uid) }.bodyAsText().removePrefix("﻿")
        assertTrue(csv.startsWith("date,exercise_ko,exercise_en,weight_kg,method,reps,source_weight_kg,note,machine\n"), csv)
        assertEquals(3, csv.trim().lines().size)
        val bcsv = c.get("/v1/export.csv?kind=body") { auth(uid) }.bodyAsText().removePrefix("﻿")
        assertTrue(bcsv.contains("body_fat_pct,skeletal_muscle_kg"), bcsv)

        // 묶음을 되돌리면 1RM 기록도 사라진다
        assertEquals(HttpStatusCode.OK, c.post("/v1/imports/$batchId/revert") { auth(uid) }.status)
        assertEquals(0, c.get("/v1/exercises/$squat/one-rm") { auth(uid) }.arr().size)
        assertEquals(0, c.get("/v1/exercises/$bench/one-rm") { auth(uid) }.arr().size)
    }

    @Test
    fun mcp_log_one_rm_body_measurement_summary_and_deletion_request() = a2Test {
        val c = plainClient()
        val conn = c.connect()
        val sid = c.mcpInit(conn.access)
        val uid = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
        fun JsonObject.err() = this["isError"]!!.jsonPrimitive.boolean

        val b = call("log_body_measurement", """{"weightKg":80,"bodyFatPct":18.2,"measuredAt":"2026-11-01T07:00:00+09:00"}""")
        assertFalse(b.err(), b.toString())
        assertEquals("SAVED", b.sc().str("status"))
        assertTrue(call("log_body_measurement", "{}").err())
        assertFalse(call("log_body_weight", """{"measuredAt":"2026-11-02T07:00:00+09:00","weightKg":80.5}""").err())
        val list = call("get_body_measurements").sc()["measurements"]!!.jsonArray
        assertEquals(2, list.size)
        assertEquals("18.2", list.first { it.str("bodyFatPct") != null }.str("bodyFatPct"))

        // 환산: 100x5 -> 추정식 결과
        val r = call("log_one_rm", """{"exerciseName":"스쿼트","reps":5,"sourceWeightKg":100,"measuredAt":"2026-11-10T07:00:00+09:00"}""")
        assertFalse(r.err(), r.toString())
        assertEquals("SAVED", r.sc().str("status"))
        assertTrue(r.sc().str("tmNotice")!!.contains("TM"))
        assertTrue(r.sc()["tmSuggestions"] != null)
        val t = call("log_one_rm", """{"exerciseId":"$bench","weightKg":100}""")
        assertFalse(t.err(), t.toString())
        assertTrue(call("log_one_rm", """{"weightKg":100}""").err())
        assertTrue(call("log_one_rm", """{"exerciseId":"$bench"}""").err())
        assertTrue(call("log_one_rm", """{"exerciseId":"$bench","weightKg":900}""").err())

        val sum = call("get_strength_summary").sc()["summary"]!!.jsonObject
        assertEquals("CALCULATED", sum["lifts"]!!.jsonArray[0].str("source"))
        assertEquals("MEASURED", sum["lifts"]!!.jsonArray[1].str("source"))
        assertEquals(80.5, sum["bodyweightKg"]!!.jsonPrimitive.double)

        // 삭제 요청 대상에 1RM 기록
        val rows = transaction {
            OneRmMeasurements.selectAll().where { OneRmMeasurements.userId eq uid }.map { it[OneRmMeasurements.id] }
        }
        val del = call("request_deletion", """{"entity":"one_rm_measurement","id":"${rows.first()}","reason":"잘못 입력했습니다"}""")
        assertFalse(del.err(), del.toString())
        assertEquals("one_rm_measurement", del.sc()["request"]!!.jsonObject.str("entity"))
        assertTrue(del.sc()["request"]!!.jsonObject.str("label")!!.contains("1RM"))
        // 앱에서 승인하면 삭제된다
        val reqId = del.sc()["request"]!!.jsonObject.str("id")
        val approve = c.post("/v1/deletion-requests/$reqId/approve") { auth(uid) }
        assertEquals(HttpStatusCode.OK, approve.status, approve.bodyAsText())
        val left = transaction {
            OneRmMeasurements.selectAll().where { (OneRmMeasurements.id eq rows.first()) and OneRmMeasurements.deletedAt.isNull() }.count()
        }
        assertEquals(0L, left)
    }
}
