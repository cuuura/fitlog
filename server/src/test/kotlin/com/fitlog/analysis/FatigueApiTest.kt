package com.fitlog.analysis

import com.fitlog.core.DeloadDecisions
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.SessionExercises
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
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
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.1/analysis.md 2절(FTG-1~3) 서버 테스트 */
class FatigueApiTest {
    private fun ago(days: Long): Instant = Instant.now().minus(days, ChronoUnit.DAYS)

    private suspend fun HttpClient.startStronglifts(uid: UUID, squat: String = "100", bench: String = "60"): UUID {
        val id = Ids.newId()
        val res = post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$id","programId":"${ProgramTemplates.idOf("stronglifts-5x5")}","startDate":"2026-11-02","tz":"Asia/Seoul",""" +
                    """"tm":{},"working":{"squat":$squat,"bench":$bench,"row":50,"ohp":40,"deadlift":120}}""",
            )
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
        return id
    }

    private suspend fun HttpClient.fatigueRes(uid: UUID, inst: UUID, query: String = ""): HttpResponse =
        get("/v1/program-instances/$inst/fatigue$query") { auth(uid) }

    private suspend fun HttpClient.fatigue(uid: UUID, inst: UUID, query: String = ""): JsonObject {
        val res = fatigueRes(uid, inst, query)
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        return res.json()
    }

    private fun JsonObject.codes(): List<String> = this["reasons"]!!.jsonArray.map { it.jsonObject["code"]!!.jsonPrimitive.content }
    private fun JsonObject.score(): Int = this["score"]!!.jsonPrimitive.int
    private fun JsonObject.level(): String = this["level"]!!.jsonPrimitive.content

    /** 인스턴스에 속한 끝난 세션을 DB 에 직접 만든다. rpe 가 있으면 모든 세트에 넣는다 */
    private fun seed(uid: UUID, inst: UUID, startedAt: Instant, vararg ex: AExSeed, rpe: String? = null): UUID {
        val sid = seedSession(uid, startedAt, *ex)
        transaction {
            WorkoutSessions.update({ WorkoutSessions.id eq sid }) { it[programInstanceId] = inst }
            if (rpe != null) {
                val seIds = SessionExercises.selectAll().where { SessionExercises.sessionId eq sid }.map { it[SessionExercises.id] }
                WorkoutSets.update({ WorkoutSets.sessionExerciseId inList seIds }) { it[WorkoutSets.rpe] = BigDecimal(rpe) }
            }
        }
        return sid
    }

    private fun setFailStreak(inst: UUID, key: String, n: Int) {
        transaction {
            val row = ProgramInstances.selectAll().where { ProgramInstances.id eq inst }.single()
            val st = kotlinx.serialization.json.Json.parseToJsonElement(row[ProgramInstances.state]).jsonObject
            val fs = JsonObject(((st["failStreak"] as? JsonObject)?.toMap() ?: emptyMap()) + (key to kotlinx.serialization.json.JsonPrimitive(n)))
            val next = JsonObject(st.toMap() + ("failStreak" to fs))
            ProgramInstances.update({ ProgramInstances.id eq inst }) { it[state] = next.toString() }
        }
    }

    @Test
    fun fatigue_without_records_is_zero_low_with_default_deload_percent() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val f = c.fatigue(uid, inst)
        assertEquals(0, f.score())
        assertEquals("LOW", f.level())
        assertFalse(f["recommendDeload"]!!.jsonPrimitive.boolean)
        assertFalse(f["suppressed"]!!.jsonPrimitive.boolean)
        assertEquals(0.1, f["deloadPercent"]!!.jsonPrimitive.double)
        assertTrue(f["reasons"]!!.jsonArray.isEmpty())
    }

    @Test
    fun volume_spike_scores_20_at_130_percent_and_30_at_150_percent_of_the_prior_weekly_average() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val ex = seedExercise(uid, "CHEST")
        // 그 전 28일: 두 주에 1000kg 씩 -> 주평균 500
        seed(uid, inst, ago(10), AExSeed(ex, listOf(w("100", 10))))
        seed(uid, inst, ago(17), AExSeed(ex, listOf(w("100", 10))))
        // 최근 7일 600 -> 1.2배: 신호 없음
        val s1 = seed(uid, inst, ago(1), AExSeed(ex, listOf(w("60", 10))))
        assertEquals(0, c.fatigue(uid, inst).score())
        // 660 -> 1.32배
        transaction { WorkoutSets.update({ WorkoutSets.sessionExerciseId inList SessionExercises.selectAll().where { SessionExercises.sessionId eq s1 }.map { it[SessionExercises.id] } }) { it[weightKg] = BigDecimal("66") } }
        val f20 = c.fatigue(uid, inst)
        assertEquals(20, f20.score())
        assertEquals(listOf("VOLUME_SPIKE"), f20.codes())
        assertEquals("최근 7일 볼륨이 평소보다 32% 많아요", f20["reasons"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive.content)
        // 760 -> 1.52배
        transaction { WorkoutSets.update({ WorkoutSets.sessionExerciseId inList SessionExercises.selectAll().where { SessionExercises.sessionId eq s1 }.map { it[SessionExercises.id] } }) { it[weightKg] = BigDecimal("76") } }
        assertEquals(30, c.fatigue(uid, inst).score())
    }

    @Test
    fun volume_spike_needs_records_in_at_least_two_prior_weeks_and_only_this_instance() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val other = c.startStronglifts(uid)
        val ex = seedExercise(uid, "CHEST")
        seed(uid, inst, ago(10), AExSeed(ex, listOf(w("100", 10)))) // 이전 기록은 한 주뿐
        seed(uid, inst, ago(1), AExSeed(ex, listOf(w("200", 10))))
        assertEquals(0, c.fatigue(uid, inst).score())
        // 다른 인스턴스의 기록은 세지 않는다
        seed(uid, other, ago(17), AExSeed(ex, listOf(w("100", 10))))
        assertEquals(0, c.fatigue(uid, inst).score())
        // 이 인스턴스의 둘째 주 기록이 생기면 신호가 켜진다: 주평균 500, 최근 2000
        seed(uid, inst, ago(17), AExSeed(ex, listOf(w("100", 10))))
        assertEquals(30, c.fatigue(uid, inst).score())
    }

    @Test
    fun reps_drop_needs_two_exercises_with_two_fewer_reps_at_the_same_weight() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val a = seedExercise(uid, "CHEST")
        val b = seedExercise(uid, "BACK")
        seed(uid, inst, ago(9), AExSeed(a, listOf(w("100", 8))), AExSeed(b, listOf(w("50", 10))))
        // 종목 하나만 2회 줄면 신호 없음(다른 하나는 1회만 줌)
        seed(uid, inst, ago(5), AExSeed(a, listOf(w("100", 6))), AExSeed(b, listOf(w("50", 9))))
        seed(uid, inst, ago(2), AExSeed(a, listOf(w("100", 6))), AExSeed(b, listOf(w("50", 9))))
        assertEquals(emptyList(), c.fatigue(uid, inst).codes())
        // 무게가 다르면 비교 대상이 아니다
        val uid2 = createUser()
        val inst2 = c.startStronglifts(uid2)
        val a2 = seedExercise(uid2, "CHEST")
        val b2 = seedExercise(uid2, "BACK")
        seed(uid2, inst2, ago(9), AExSeed(a2, listOf(w("100", 8))), AExSeed(b2, listOf(w("50", 10))))
        seed(uid2, inst2, ago(2), AExSeed(a2, listOf(w("90", 3))), AExSeed(b2, listOf(w("55", 3))))
        assertEquals(emptyList(), c.fatigue(uid2, inst2).codes())
        // 두 종목 모두 2회 이상 줄면 20점
        val uid3 = createUser()
        val inst3 = c.startStronglifts(uid3)
        val a3 = seedExercise(uid3, "CHEST")
        val b3 = seedExercise(uid3, "BACK")
        seed(uid3, inst3, ago(9), AExSeed(a3, listOf(w("100", 8))), AExSeed(b3, listOf(w("50", 10))))
        seed(uid3, inst3, ago(5), AExSeed(a3, listOf(w("100", 6))), AExSeed(b3, listOf(w("50", 8))))
        val f = c.fatigue(uid3, inst3)
        assertEquals(listOf("REPS_DROP"), f.codes())
        assertEquals(20, f.score())
    }

    @Test
    fun fail_streak_scores_20_at_two_and_30_at_three_or_more() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        setFailStreak(inst, "squat", 1)
        assertEquals(0, c.fatigue(uid, inst).score())
        setFailStreak(inst, "squat", 2)
        val f2 = c.fatigue(uid, inst)
        assertEquals(20, f2.score())
        assertEquals(listOf("FAIL_STREAK"), f2.codes())
        assertEquals("LOW", f2.level())
        setFailStreak(inst, "bench", 3) // 최댓값을 쓴다
        val f3 = c.fatigue(uid, inst)
        assertEquals(30, f3.score())
        assertEquals("MODERATE", f3.level())
        assertFalse(f3["recommendDeload"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun rpe_rise_compares_last_two_sessions_with_the_four_before_and_needs_three_sets_each() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val ex = seedExercise(uid, "CHEST")
        for (d in listOf(30L, 25L, 20L, 15L)) seed(uid, inst, ago(d), AExSeed(ex, List(3) { w("60", 5) }), rpe = "7")
        seed(uid, inst, ago(3), AExSeed(ex, List(2) { w("60", 4) }), rpe = "8.5")
        // 최근 쪽 세트가 2개뿐: 신호 없음
        val one = c.fatigue(uid, inst)
        assertEquals(emptyList(), one.codes())
        val s2 = seed(uid, inst, ago(1), AExSeed(ex, List(2) { w("60", 4) }), rpe = "8.5")
        val f = c.fatigue(uid, inst)
        assertEquals(listOf("RPE_RISE"), f.codes())
        assertEquals(15, f.score())
        // 차이가 1.0 미만이면 신호 없음: 최근 평균 (8.5*2+7.0*2)/4 = 7.75, 이전 7.0
        transaction {
            val seIds = SessionExercises.selectAll().where { SessionExercises.sessionId eq s2 }.map { it[SessionExercises.id] }
            WorkoutSets.update({ WorkoutSets.sessionExerciseId inList seIds }) { it[WorkoutSets.rpe] = BigDecimal("7.0") }
        }
        assertEquals(emptyList(), c.fatigue(uid, inst).codes())
    }

    @Test
    fun low_readiness_scores_by_average_and_validates_query_values() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        assertEquals(20, c.fatigue(uid, inst, "?sleep=2&energy=2&soreness=2").score())
        val f10 = c.fatigue(uid, inst, "?sleep=2&energy=2&soreness=3") // 평균 2.33
        assertEquals(10, f10.score())
        assertEquals(listOf("LOW_READINESS"), f10.codes())
        assertEquals(10, c.fatigue(uid, inst, "?sleep=2&energy=3&soreness=2").score())
        assertEquals(0, c.fatigue(uid, inst, "?sleep=3&energy=3&soreness=2").score()) // 평균 2.67
        assertEquals(0, c.fatigue(uid, inst).score())
        for (bad in listOf("?sleep=0", "?energy=6", "?soreness=abc", "?sleep=2.5")) {
            assertEquals(HttpStatusCode.BadRequest, c.fatigueRes(uid, inst, bad).status, bad)
        }
    }

    @Test
    fun signals_add_up_to_high_and_recommend_deload_unless_suppressed_within_seven_days() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val ex = seedExercise(uid, "CHEST")
        seed(uid, inst, ago(10), AExSeed(ex, listOf(w("100", 10))))
        seed(uid, inst, ago(17), AExSeed(ex, listOf(w("100", 10))))
        seed(uid, inst, ago(1), AExSeed(ex, listOf(w("76", 10)))) // 30
        setFailStreak(inst, "squat", 2) // 20
        val f = c.fatigue(uid, inst)
        assertEquals(50, f.score())
        assertEquals("HIGH", f.level())
        assertTrue(f["recommendDeload"]!!.jsonPrimitive.boolean)
        assertEquals(listOf("VOLUME_SPIKE", "FAIL_STREAK"), f.codes())
        // 컨디션까지 더하면 70
        assertEquals(70, c.fatigue(uid, inst, "?sleep=1&energy=1&soreness=1").score())

        // 거절해도 7일 동안은 추천하지 않는다(suppressed)
        // (API 로 거절하면 replay 가 state 를 다시 계산해 위에서 심은 failStreak 가 지워지므로 결정 행을 직접 넣는다)
        transaction {
            DeloadDecisions.insert {
                it[DeloadDecisions.id] = Ids.newId(); it[userId] = uid; it[instanceId] = inst; it[planSeq] = 1
                it[accepted] = false; it[percent] = BigDecimal("0.100"); it[createdAt] = ago(2)
            }
        }
        val s = c.fatigue(uid, inst)
        assertEquals(50, s.score())
        assertEquals("HIGH", s.level())
        assertTrue(s["suppressed"]!!.jsonPrimitive.boolean)
        assertFalse(s["recommendDeload"]!!.jsonPrimitive.boolean)
        // 8일 전 결정은 억제하지 않는다
        transaction { DeloadDecisions.update({ DeloadDecisions.instanceId eq inst }) { it[createdAt] = ago(8) } }
        val again = c.fatigue(uid, inst)
        assertFalse(again["suppressed"]!!.jsonPrimitive.boolean)
        assertTrue(again["recommendDeload"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun deload_percent_comes_from_the_first_rule_with_one_else_ten_percent() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        // 스트롱리프트(LINEAR) 기본 0.1 이 아니도록 정의를 바꿔 본다: 템플릿 정의의 첫 규칙 값을 그대로 쓴다
        val inst = c.startStronglifts(uid)
        val def = c.get("/v1/program-instances/$inst") { auth(uid) }.json()["definition"]!!.jsonObject
        val first = def["progression"]!!.jsonObject.values.map { it.jsonObject }.first { "deloadPercent" in it || it["type"]!!.jsonPrimitive.content == "LINEAR" }
        val expected = first["deloadPercent"]?.jsonPrimitive?.double ?: 0.1
        assertEquals(expected, c.fatigue(uid, inst)["deloadPercent"]!!.jsonPrimitive.double)
    }

    @Test
    fun fatigue_and_deload_are_owner_only() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val other = createUser()
        val theirs = c.startStronglifts(other)
        assertEquals(HttpStatusCode.NotFound, c.fatigueRes(uid, theirs).status)
        assertEquals(HttpStatusCode.NotFound, c.fatigueRes(uid, Ids.newId()).status)
        val res = c.post("/v1/program-instances/$theirs/deload-today") { auth(uid); jsonBody(); setBody("""{"planSeq":1,"accept":true}""") }
        assertEquals(HttpStatusCode.NotFound, res.status)
    }

    // ------------------------------------------------------------ deload-today

    private suspend fun HttpClient.deload(uid: UUID, inst: UUID, planSeq: Int, accept: Boolean): HttpResponse =
        post("/v1/program-instances/$inst/deload-today") { auth(uid); jsonBody(); setBody("""{"planSeq":$planSeq,"accept":$accept}""") }

    private suspend fun HttpClient.plan(uid: UUID, inst: UUID): JsonObject =
        get("/v1/program-instances/$inst/plan?count=1") { auth(uid) }.jsonList()[0].jsonObject

    private fun JsonObject.setWeights(key: String): List<Double> =
        this["exercises"]!!.jsonArray.map { it.jsonObject }.first { it["key"]!!.jsonPrimitive.content == key }["sets"]!!.jsonArray
            .map { it.jsonObject["targetWeightKg"]!!.jsonPrimitive.double }

    @Test
    fun deload_accept_scales_working_sets_with_existing_rounding_and_resend_overwrites() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid, squat = "102.5", bench = "62.5")
        val plan = c.plan(uid, inst)
        assertEquals(102.5, plan.setWeights("squat")[0])

        val res = c.deload(uid, inst, 1, true)
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        val body = res.json()
        assertEquals(setOf("workout"), body.keys)
        val w = body["workout"]!!.jsonObject
        assertEquals(1, w["planSeq"]!!.jsonPrimitive.int)
        assertEquals(inst.toString(), w["instanceId"]!!.jsonPrimitive.content)
        // 102.5 × 0.9 = 92.25 -> 2.5 단위 반올림 92.5, 62.5 × 0.9 = 56.25 -> 동률은 내림 55.0
        assertTrue(w.setWeights("squat").all { it == 92.5 })
        assertEquals(5, w.setWeights("squat").size)
        // 계획의 다른 필드는 그대로
        assertEquals(plan["dayKey"], w["dayKey"])
        assertEquals(plan["exercises"]!!.jsonArray.size, w["exercises"]!!.jsonArray.size)
        // 모든 작업 세트는 (1-0.1) 배 근처이고 원래 값보다 작다
        val base = plan["exercises"]!!.jsonArray.map { it.jsonObject }.associateBy { it["key"]!!.jsonPrimitive.content }
        for (ex in w["exercises"]!!.jsonArray.map { it.jsonObject }) {
            val before = base.getValue(ex["key"]!!.jsonPrimitive.content)["sets"]!!.jsonArray.map { it.jsonObject }
            ex["sets"]!!.jsonArray.map { it.jsonObject }.forEachIndexed { i, s ->
                val b = before[i]["targetWeightKg"]?.jsonPrimitive?.double ?: return@forEachIndexed
                val a = s["targetWeightKg"]!!.jsonPrimitive.double
                if (s["isWarmup"]!!.jsonPrimitive.boolean) assertEquals(b, a) else assertTrue(a <= b * 0.9 + 1.25 && a >= b * 0.9 - 1.25, "$b -> $a")
            }
        }

        // 다시 보내면 덮어쓴다: 거절 -> 204, 한 행만 남고 accepted=false
        assertEquals(HttpStatusCode.NoContent, c.deload(uid, inst, 1, false).status)
        val rows = transaction { DeloadDecisions.selectAll().where { DeloadDecisions.instanceId eq inst }.toList() }
        assertEquals(1, rows.size)
        assertFalse(rows[0][DeloadDecisions.accepted])
        assertEquals(HttpStatusCode.OK, c.deload(uid, inst, 1, true).status)
        val rows2 = transaction { DeloadDecisions.selectAll().where { DeloadDecisions.instanceId eq inst }.toList() }
        assertEquals(1, rows2.size)
        assertTrue(rows2[0][DeloadDecisions.accepted])
        assertEquals(BigDecimal("0.100"), rows2[0][DeloadDecisions.percent])
    }

    @Test
    fun deload_today_requires_the_next_plan_seq_and_an_unfinished_instance() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        assertEquals(HttpStatusCode.Conflict, c.deload(uid, inst, 2, true).status)
        assertEquals(HttpStatusCode.BadRequest, c.deload(uid, inst, 0, true).status)
        val bad = c.post("/v1/program-instances/$inst/deload-today") { auth(uid); jsonBody(); setBody("""{"accept":true}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        assertEquals(HttpStatusCode.OK, c.deload(uid, inst, 1, true).status)
    }

    private fun sessionBody(sid: UUID, inst: UUID, plan: JsonObject, reps: Int = 5, readiness: String? = null): String = buildJsonObject {
        put("id", sid.toString())
        put("startedAt", "2026-11-03T01:00:00Z")
        put("endedAt", "2026-11-03T02:00:00Z")
        put("tz", "Asia/Seoul")
        put("programInstanceId", inst.toString())
        put("planSeq", plan["planSeq"]!!.jsonPrimitive.int)
        put("planDayKey", plan["dayKey"]!!.jsonPrimitive.content)
        put("exercises", buildJsonArray {
            plan["exercises"]!!.jsonArray.forEachIndexed { ei, e ->
                val ex = e.jsonObject
                add(buildJsonObject {
                    put("id", UUID.nameUUIDFromBytes("$sid-$ei".toByteArray()).toString())
                    put("exerciseId", ex["exerciseId"]!!.jsonPrimitive.content)
                    put("position", ei)
                    put("liftKey", ex["key"]!!.jsonPrimitive.content)
                    put("accessory", ex["accessory"]!!)
                    put("sets", buildJsonArray {
                        ex["sets"]!!.jsonArray.forEachIndexed { si, s ->
                            val ps = s.jsonObject
                            add(buildJsonObject {
                                put("id", UUID.nameUUIDFromBytes("$sid-$ei-$si".toByteArray()).toString())
                                put("position", si)
                                ps["targetWeightKg"]?.let { put("weightKg", it) }
                                put("reps", reps)
                                put("completedAt", "2026-11-03T02:00:00Z")
                                put("plannedSetKey", ps["plannedSetKey"]!!.jsonPrimitive.content)
                                put("targetReps", ps["targetReps"]!!.jsonPrimitive.int)
                            })
                        }
                    })
                })
            }
        })
    }.toString().let { json ->
        if (readiness == null) json else json.dropLast(1) + ""","readiness":$readiness}"""
    }

    @Test
    fun accepted_deload_turn_is_excluded_from_judgement_in_replay_while_the_day_advances() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val deloaded = c.startStronglifts(uid)
        val normal = c.startStronglifts(uid)

        // 같은 계획을 성공으로 수행: 보통은 +2.5, 디로드 수락 회차는 그대로
        assertEquals(HttpStatusCode.OK, c.deload(uid, deloaded, 1, true).status)
        for ((inst, sid) in listOf(deloaded to Ids.newId(), normal to Ids.newId())) {
            val plan = c.plan(uid, inst)
            val res = c.put("/v1/sessions/$sid") { auth(uid); jsonBody(); setBody(sessionBody(sid, inst, plan)) }
            assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        }
        val dState = c.get("/v1/program-instances/$deloaded") { auth(uid) }.json()["state"]!!.jsonObject
        val nState = c.get("/v1/program-instances/$normal") { auth(uid) }.json()["state"]!!.jsonObject
        assertEquals(100.0, dState["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        assertEquals(102.5, nState["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double)
        // 날·회차는 같이 넘어간다
        assertEquals(nState["seq"], dState["seq"])
        assertEquals(nState["nextDayIndex"], dState["nextDayIndex"])
        assertEquals("B", c.plan(uid, deloaded)["dayKey"]!!.jsonPrimitive.content)

        // 거절로 바꿔 다시 보내려 해도 이미 지난 회차라 409. 결정 행을 거절로 고치면 replay 가 판정에 넣는다
        assertEquals(HttpStatusCode.Conflict, c.deload(uid, deloaded, 1, false).status)
        transaction { DeloadDecisions.update({ DeloadDecisions.instanceId eq deloaded }) { it[accepted] = false } }
        val sid2 = Ids.newId()
        val plan2 = c.plan(uid, deloaded)
        c.put("/v1/sessions/$sid2") { auth(uid); jsonBody(); setBody(sessionBody(sid2, deloaded, plan2)) }
        val replayed = c.get("/v1/program-instances/$deloaded") { auth(uid) }.json()["state"]!!.jsonObject
        assertTrue(replayed["working"]!!.jsonObject["squat"]!!.jsonPrimitive.double > 100.0)
    }

    @Test
    fun session_readiness_round_trips_through_rest_and_validates_range() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.startStronglifts(uid)
        val plan = c.plan(uid, inst)
        val sid = Ids.newId()
        val ok = c.put("/v1/sessions/$sid") { auth(uid); jsonBody(); setBody(sessionBody(sid, inst, plan, readiness = """{"sleep":4,"energy":3,"soreness":2}""")) }
        assertEquals(HttpStatusCode.OK, ok.status, ok.bodyAsText())
        val got = c.get("/v1/sessions/$sid") { auth(uid) }.json()
        assertEquals(4, got["readiness"]!!.jsonObject["sleep"]!!.jsonPrimitive.int)
        assertEquals(3, got["readiness"]!!.jsonObject["energy"]!!.jsonPrimitive.int)
        assertEquals(2, got["readiness"]!!.jsonObject["soreness"]!!.jsonPrimitive.int)
        // 컨디션 없이 저장한 세션은 필드를 생략한다
        val inst2 = c.startStronglifts(uid)
        val sid2 = Ids.newId()
        assertEquals(HttpStatusCode.OK, c.put("/v1/sessions/$sid2") { auth(uid); jsonBody(); setBody(sessionBody(sid2, inst2, c.plan(uid, inst2))) }.status)
        // 범위 밖은 400
        val sid3 = Ids.newId()
        val inst3 = c.startStronglifts(uid)
        val bad = c.put("/v1/sessions/$sid3") { auth(uid); jsonBody(); setBody(sessionBody(sid3, inst3, c.plan(uid, inst3), readiness = """{"sleep":6,"energy":3,"soreness":2}""")) }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        assertNull(c.get("/v1/sessions/$sid2") { auth(uid) }.json()["readiness"])
    }

    @Test
    fun readiness_check_setting_defaults_to_false_and_can_be_toggled() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertFalse(c.get("/v1/me/settings") { auth(uid) }.json()["readinessCheckEnabled"]!!.jsonPrimitive.boolean)
        val put = c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"readinessCheckEnabled":true}""") }
        assertEquals(HttpStatusCode.OK, put.status)
        assertTrue(put.json()["readinessCheckEnabled"]!!.jsonPrimitive.boolean)
        // 다른 설정을 바꿔도 유지된다
        c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"defaultRestSec":90}""") }
        assertTrue(c.get("/v1/me/settings") { auth(uid) }.json()["readinessCheckEnabled"]!!.jsonPrimitive.boolean)
        assertEquals(HttpStatusCode.BadRequest, c.put("/v1/me/settings") { auth(uid); jsonBody(); setBody("""{"readinessCheckEnabled":"yes"}""") }.status)
    }
}
