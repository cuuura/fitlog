package com.fitlog.analysis

import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.program.catalog.ProgramTemplates
import com.fitlog.records.Big3
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonBody
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** `GET /v1/analysis/overview` (contracts/v1.5/analysis-overview.md) API 테스트 */
class OverviewApiTest {
    private val seoul = ZoneId.of("Asia/Seoul")
    private fun ago(days: Long): Instant = Instant.now().minus(days, ChronoUnit.DAYS)

    private suspend fun HttpClient.getJson(uid: UUID, path: String): JsonObject {
        val res = get(path) { auth(uid) }
        assertEquals(HttpStatusCode.OK, res.status, res.bodyAsText())
        return res.json()
    }

    private suspend fun HttpClient.overview(uid: UUID) = getJson(uid, "/v1/analysis/overview")

    private fun JsonObject.obj(k: String) = getValue(k).jsonObject
    private fun JsonObject.arr(k: String) = getValue(k).jsonArray.map { it.jsonObject }
    private fun JsonObject.str(k: String) = getValue(k).jsonPrimitive.content
    private fun JsonObject.num(k: String) = getValue(k).jsonPrimitive.double
    private fun JsonObject.int(k: String) = getValue(k).jsonPrimitive.int
    private fun JsonObject.lift(key: String) = obj("strength").arr("lifts").first { it.str("key") == key }
    private fun JsonObject.item(key: String) = obj("decision").arr("items").first { it.str("key") == key }

    private suspend fun HttpClient.start(
        uid: UUID, template: String, startDate: LocalDate, working: String = """{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}""",
        tm: String = "{}",
    ): UUID {
        val id = Ids.newId()
        val res = post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$id","programId":"${ProgramTemplates.idOf(template)}","startDate":"$startDate","tz":"Asia/Seoul","tm":$tm,"working":$working}""",
            )
        }
        assertEquals(HttpStatusCode.Created, res.status, res.bodyAsText())
        return id
    }

    private fun exerciseNamed(name: String): UUID = transaction { Exercises.selectAll().where { Exercises.nameKo eq name }.first()[Exercises.id] }

    @Test
    fun brand_new_user_gets_a_complete_empty_overview() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.Unauthorized, c.get("/v1/analysis/overview").status)
        val o = c.overview(uid)
        assertNull(o["program"])
        assertEquals("NO_RECORD", o.obj("decision").str("headline"))
        assertEquals(5, o.obj("decision").arr("items").size)
        assertEquals(listOf("SQUAT", "BENCH", "DEADLIFT"), o.obj("strength").arr("lifts").map { it.str("key") })
        assertTrue(o.obj("strength").arr("lifts").all { it.str("source") == "NONE" && it["currentKg"] == null && it.arr("series").isEmpty() })
        assertNull(o.obj("strength")["totalKg"])
        assertTrue(o.arr("exercises").isEmpty())
        assertEquals(12, o.arr("muscles").size)
        assertEquals("NONE", o.str("musclesBasis"))
        assertEquals("NO_DATA", o.obj("body").str("status"))
        assertEquals(12, o.obj("flow").arr("weeks").size)
        assertEquals(0, o.obj("flow").int("weeksSinceLight"))
    }

    @Test
    fun weeks_must_be_within_the_dashboard_range() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        for (q in listOf("weeks=3", "weeks=27", "weeks=x", "tz=Nope")) {
            assertEquals(HttpStatusCode.BadRequest, c.get("/v1/analysis/overview?$q") { auth(uid) }.status, q)
        }
        assertEquals(4, c.getJson(uid, "/v1/analysis/overview?weeks=4").int("weeks"))
        assertEquals(26, c.getJson(uid, "/v1/analysis/overview?weeks=26&tz=UTC").int("weeks"))
    }

    @Test
    fun machine_only_user_gets_inferred_big_lifts_with_their_basis() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val press = exerciseNamed("체스트 프레스 머신")
        seedSession(uid, ago(1), AExSeed(press, listOf(w("60", 10))))
        val o = c.overview(uid)
        val bench = o.lift("BENCH")
        assertEquals("INFERRED", bench.str("source"))
        assertTrue(bench.getValue("estimated").jsonPrimitive.boolean)
        assertEquals(88.89, bench.num("currentKg")) // 80 ÷ 0.9
        assertEquals(75.56, bench.num("lowKg"))
        assertEquals("NEW", bench.str("status"))
        val basis = bench.obj("basis")
        assertEquals(press.toString(), basis.str("exerciseId"))
        assertEquals(60.0, basis.num("weightKg"))
        assertEquals(10, basis.int("reps"))
        assertEquals(1.111, basis.num("ratio"))
        assertEquals(88.89, bench.arr("series").last().num("kg"))
        assertEquals("NONE", o.lift("SQUAT").str("source"))
        assertNull(o.obj("strength")["totalKg"])
        assertEquals("NO_PROGRAM", o.obj("decision").str("headline"))
        assertEquals("NEW", o.arr("exercises").single().str("status"))
    }

    @Test
    fun bench_is_inferred_from_the_closest_ratio_among_recent_sources() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val press = exerciseNamed("체스트 프레스 머신")
        seedSession(uid, ago(5), AExSeed(press, listOf(w("60", 10))))
        seedSession(uid, ago(1), AExSeed(exerciseNamed("펙덱 플라이"), listOf(w("40", 10))))
        assertEquals(press.toString(), c.overview(uid).lift("BENCH").obj("basis").str("exerciseId"))
    }

    @Test
    fun back_row_counts_rows_and_pulldowns_together() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        seedSession(
            uid, ago(0),
            AExSeed(seedExercise(uid, "BACK", name = "로우"), List(3) { w("50", 8) }),
            AExSeed(seedExercise(uid, "LATS", name = "풀다운"), List(4) { w("50", 8) }),
        )
        val muscles = c.overview(uid).arr("muscles")
        val back = muscles.first { it.str("muscle") == "BACK" }
        assertEquals(3.0, back.num("done"))
        assertEquals(7.0, back.num("groupDone"))
        assertEquals(0.0, back.num("groupPlanned"))
        assertNull(muscles.first { it.str("muscle") == "LATS" }["groupDone"])
    }

    @Test
    fun started_program_without_records_is_filled_from_the_plan() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.start(uid, "stronglifts-5x5", LocalDate.now(seoul))
        val o = c.overview(uid)
        val p = o.obj("program")
        assertEquals(inst.toString(), p.str("instanceId"))
        assertEquals(1, p.int("weekNo"))
        assertEquals(0, p.int("completed"))
        val squat = o.lift("SQUAT")
        assertEquals("PLAN", squat.str("source"))
        assertEquals(126.42, squat.num("currentKg")) // 7일 안 두 번째 스쿼트 102.5 × (1 + (5 + 2) / 30)
        assertTrue(squat.arr("series").isEmpty())
        assertEquals(Big3.SQUAT.toString(), squat.obj("basis").str("exerciseId"))
        assertNull(squat.obj("basis")["ratio"])
        // 선형 증량이라 계획 끝이 지금보다 높다
        assertEquals("PLAN", squat.obj("forecast").str("kind"))
        assertTrue(squat.obj("forecast").num("kg") > squat.num("currentKg"))
        assertEquals("PLAN", o.str("musclesBasis"))
        assertTrue(o.arr("muscles").first { it.str("muscle") == "QUADS" }.num("typical") > 0)
        assertEquals("JUST_STARTED", o.obj("decision").str("headline"))
        assertTrue(o.obj("flow").arr("weeks").sumOf { it.int("planned") } > 0)
        assertEquals(1, o.obj("flow").arr("weeks").first { it.getValue("current").jsonPrimitive.boolean }.int("weekNo"))
    }

    @Test
    fun program_starting_later_and_inactive_programs_are_handled() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val inst = c.start(uid, "stronglifts-5x5", LocalDate.now(seoul).plusWeeks(3))
        val o = c.overview(uid)
        assertEquals(0, o.obj("program").int("weekNo"))
        assertEquals("NONE", o.lift("SQUAT").str("source")) // 7일 안에 계획이 없다
        assertEquals(0, o.obj("flow").int("currentPlanned"))
        for (status in listOf("PAUSED", "FINISHED")) {
            transaction { ProgramInstances.update({ ProgramInstances.id eq inst }) { it[ProgramInstances.status] = status } }
            assertNull(c.overview(uid)["program"], status)
        }
    }

    @Test
    fun phased_repeating_program_reports_total_weeks_and_future_light_weeks() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val tm = """{"squat":100,"bench":80,"deadlift":120,"ohp":50}"""
        c.start(uid, "block-periodization-12week", LocalDate.now(seoul), working = "{}", tm = tm)
        val o = c.overview(uid)
        assertEquals(12, o.obj("program").int("totalWeeks"))
        assertTrue(o.obj("program").getValue("repeats").jsonPrimitive.boolean)
        assertFalse(o.obj("program").getValue("endsSoon").jsonPrimitive.boolean)
        assertTrue(o.obj("flow").arr("weeks").size in 11..16)
        // 다음 바퀴의 회차는 계획에 넣지 않는다: 마지막 흐름 주는 12주차(테스트·디로드)
        val nos = o.obj("flow").arr("weeks").mapNotNull { it["weekNo"]?.jsonPrimitive?.int }
        assertEquals(12, nos.last())
        assertEquals(nos.size, nos.distinct().size)
    }

    private fun JsonObject.flowWeek(no: Int) = obj("flow").arr("weeks").first { it["weekNo"]?.jsonPrimitive?.int == no }
    private fun JsonObject.isLight() = getValue("light").jsonPrimitive.boolean

    @Test
    fun recovery_weeks_of_the_templates() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val tm = """{"squat":100,"bench":80,"deadlift":120,"ohp":50}"""
        val phul = """{"bench":60,"incline_db":20,"row":50,"pulldown":50,"ohp":40,"curl":25,"skull":25,"squat":100,"deadlift":120,""" +
            """"leg_press":150,"leg_curl_p":40,"calf":60,"incline_bb":50,"fly":15,"cable_row":50,"db_row":25,"lateral":8,""" +
            """"incline_curl":10,"tri_ext":20,"front_squat":60,"lunge":20,"leg_ext":40,"leg_curl_h":35}"""
        suspend fun run(template: String, working: String, tms: String): JsonObject {
            val uid = createUser()
            // 다음 월요일 시작: 프로그램 주와 달력 주가 맞는다(오늘 요일과 무관)
            c.start(uid, template, LocalDate.now(seoul).with(java.time.temporal.TemporalAdjusters.next(java.time.DayOfWeek.MONDAY)), working = working, tm = tms)
            return c.overview(uid)
        }
        val wendler = run("wendler-531-bbb", "{}", tm)
        assertEquals(listOf(false, false, false, true), (1..4).map { wendler.flowWeek(it).isLight() })
        assertEquals(4, wendler.obj("flow").int("nextLightWeekNo"))

        val block = run("block-periodization-12week", "{}", tm)
        for (n in 9..11) assertFalse(block.flowWeek(n).isLight(), "week $n")
        // 전체 주 수를 넘는 달력 주에는 번호를 붙이지 않는다
        assertTrue(block.obj("flow").arr("weeks").all { (it["weekNo"]?.jsonPrimitive?.int ?: 0) <= 12 })

        for ((template, working) in listOf(
            "stronglifts-5x5" to """{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}""",
            "phul-4day" to phul,
        )) {
            val o = run(template, working, "{}")
            assertTrue(o.obj("flow").arr("weeks").none { it.isLight() }, template)
            assertNull(o.obj("flow")["nextLightWeekNo"], template)
        }
    }

    /** 15주 동안 월·수·금 3대 + 벤치 + 컬(목표 있음), 체중 두 번 */
    private suspend fun HttpClient.seedFifteenWeeks(uid: UUID): UUID {
        val inst = start(uid, "stronglifts-5x5", LocalDate.now(seoul).minusWeeks(15))
        val curl = seedExercise(uid, "BICEPS", name = "컬")
        var seq = 0
        for (weeksAgo in 14 downTo 0) for (d in listOf(5L, 3L, 1L)) {
            val kg = 100 + (14 - weeksAgo)
            val sid = seedSession(
                uid, ago(weeksAgo * 7L + d),
                AExSeed(Big3.SQUAT, List(5) { w("$kg", 5) }), AExSeed(Big3.BENCH, List(3) { w("${kg - 30}", 5) }),
                AExSeed(Big3.DEADLIFT, listOf(w("${kg + 30}", 5))), AExSeed(curl, List(3) { w("15", 12) }),
            )
            seq++
            transaction {
                com.fitlog.core.WorkoutSessions.update({ com.fitlog.core.WorkoutSessions.id eq sid }) {
                    it[programInstanceId] = inst
                    it[planSeq] = seq
                }
            }
        }
        seedBodyWeight(uid, ago(40), "92.3")
        seedBodyWeight(uid, ago(1), "91.0")
        return inst
    }

    @Test
    fun fifteen_weeks_of_records_give_trends_statuses_and_flow() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.seedFifteenWeeks(uid)
        val o = c.overview(uid)
        assertEquals(45, o.obj("program").int("completed"))
        assertEquals(3, o.obj("program").int("daysPerWeek"))
        val squat = o.lift("SQUAT")
        assertEquals("ESTIMATED", squat.str("source"))
        assertEquals("UP", squat.str("status"))
        assertEquals("TREND", squat.obj("forecast").str("kind"))
        val s = o.obj("strength")
        assertNotNull(s["totalKg"])
        assertTrue(s.num("deltaKg") > 0)
        assertTrue(s.num("forecastTotalKg") > s.num("totalKg"))
        // 컬은 11회 이상이라 근력에는 없지만 진척에는 정체로 나온다
        val curl = o.arr("exercises").first { it.str("nameKo") == "컬" }
        assertEquals("STALLED", curl.str("status"))
        assertEquals("컬", o.arr("exercises").first().str("nameKo"))
        assertEquals("REPLACE", o.item("EXERCISE").str("action"))
        assertEquals("WEIGHT_DOWN", o.obj("body").str("status"))
        assertEquals(-1.3, o.obj("body").num("deltaKg"))
        assertEquals(4, o.obj("decision").obj("stats").int("tracked"))
        assertTrue(o.obj("flow").int("weeksSinceLight") >= 6)
        assertTrue(o.obj("flow").arr("weeks").size <= 16)
    }

    @Test
    fun trainer_sees_no_body_numbers_when_the_member_does_not_share_them() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val trainer = createUser()
        val member = createUser()
        suspend fun send(uid: UUID, method: String, path: String, body: String) = when (method) {
            "PUT" -> c.put(path) { auth(uid); jsonBody(); setBody(body) }
            "PATCH" -> c.patch(path) { auth(uid); jsonBody(); setBody(body) }
            else -> c.post(path) { auth(uid); jsonBody(); setBody(body) }
        }
        send(trainer, "PUT", "/v1/me/trainer", """{"enabled":true}""")
        val code = send(trainer, "POST", "/v1/trainer/invites", "{}").json().str("code")
        val link = send(member, "POST", "/v1/trainer-invites/$code/accept", """{"shareBody":false}""").json().str("linkId")
        seedBodyWeight(member, ago(20), "92")
        seedBodyWeight(member, ago(1), "90")
        assertEquals(HttpStatusCode.OK, send(member, "PUT", "/v1/analysis/goals", """{"type":"BODY_WEIGHT","targetKg":85}""").status)
        assertEquals(HttpStatusCode.OK, send(member, "PUT", "/v1/analysis/goals", """{"type":"BIG3_TOTAL","targetKg":400}""").status)
        val base = "/v1/trainer/members/$member/analysis"

        val o = c.getJson(trainer, "$base/overview")
        assertEquals("NOT_SHARED", o.obj("body").str("status"))
        assertEquals(setOf("status", "series"), o.obj("body").keys)
        val tiles = c.getJson(trainer, "$base/dashboard").arr("tiles")
        val body = tiles.first { it.str("key") == "BODY" }
        assertEquals("NO_DATA", body.str("status"))
        assertNull(body["value"])
        assertNull(body["series"])
        assertTrue(body.arr("items").isEmpty())
        assertEquals(listOf("BIG3_TOTAL"), tiles.first { it.str("key") == "GOAL_FORECAST" }.arr("items").map { it.str("key") })
        for (tool in listOf("goals", "goal-forecast")) {
            assertEquals(listOf("BIG3_TOTAL"), c.getJson(trainer, "$base/$tool").arr("goals").map { it.str("type") }, tool)
        }
        // 본인은 그대로, 공유를 켜면 트레이너도 본다
        assertEquals(2, c.getJson(member, "/v1/analysis/goals").arr("goals").size)
        assertEquals("WEIGHT_DOWN", c.overview(member).obj("body").str("status"))
        send(member, "PATCH", "/v1/me/trainers/$link", """{"shareBody":true}""")
        assertEquals("WEIGHT_DOWN", c.getJson(trainer, "$base/overview").obj("body").str("status"))
        assertEquals(2, c.getJson(trainer, "$base/goals").arr("goals").size)
    }

    @Test
    fun assisted_exercise_has_no_strength_numbers_and_the_weakest_cell_needs_a_gap() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val pull = exerciseNamed("어시스트 풀업 머신")
        for (i in 0..5) seedSession(uid, ago(7L * (5 - i) + 1), AExSeed(pull, List(5) { w("${40 - i}", 8) }))
        assertTrue(c.getJson(uid, "/v1/analysis/plateau").arr("exercises").isEmpty())
        val o = c.overview(uid)
        assertEquals("ASSISTED", o.arr("exercises").single().str("meaning"))
        assertEquals("UP", o.arr("exercises").single().str("status"))
        val tile = c.getJson(uid, "/v1/analysis/dashboard").arr("tiles").first { it.str("key") == "SUCCESS_PATTERNS" }
        assertTrue(tile.arr("items").none { it.str("key") == "WEAKEST_CELL" })
    }
}
