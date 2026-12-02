package com.fitlog.location

import com.fitlog.core.GymMachines
import com.fitlog.core.SessionExercises
import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.change
import com.fitlog.session.newId
import com.fitlog.session.push
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.program.instance.loadReplayData
import com.fitlog.support.auth
import com.fitlog.support.jsonBody
import io.ktor.client.HttpClient
import io.ktor.client.request.get
import io.ktor.client.request.patch
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import org.jetbrains.exposed.sql.update
import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** contracts/v1.2/gym-machine-stage4-ratio.md 5절: 기구별 환산 비율(처방·기록 스냅샷·역환산·REST·MCP) */
class MachineRatioTest {
    private val latEx = "019b76da-4000-7000-8000-000000000028" // 랫 풀다운(MACHINE)
    private val squatEx = "019b76da-4000-7000-8000-000000000001" // 스쿼트(BARBELL)
    private val step25 = """{"mode":"STEP","step":2.5}"""
    private val step5 = """{"mode":"STEP","step":5}"""

    private class Ctx(val c: HttpClient, val conn: com.fitlog.oauth.Connected, val sid: String) {
        val uid get() = conn.userId
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        suspend fun settings() = Json.parseToJsonElement(c.get("/v1/me/settings") { auth(uid) }.bodyAsText()).jsonObject
    }

    private suspend fun HttpClient.ctx(): Ctx {
        val conn = connect(write = true)
        return Ctx(this, conn, mcpInit(conn.access))
    }

    private fun JsonObject.sc() = this["structuredContent"]!!.jsonObject
    private fun JsonObject.isError() = this["isError"]!!.jsonPrimitive.boolean
    private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.arr(k: String) = this[k]!!.jsonArray.map { it.jsonObject }
    private fun JsonObject.num(k: String) = this[k]!!.jsonPrimitive.double

    private suspend fun Ctx.gym(name: String, current: Boolean, machines: List<Triple<String, String?, String>>): Pair<String, Map<String, String>> {
        val ms = machines.joinToString(",") { (n, st, ex) ->
            """{"name":"$n","kind":"PIN","exerciseIds":["$ex"]""" + (st?.let { ""","weightSteps":$it""" } ?: "") + "}"
        }
        val r = call("save_location", """{"name":"$name","makeCurrent":$current,"machines":[$ms]}""")
        assertFalse(r.isError(), r.toString())
        val loc = r.sc()["location"]!!.jsonObject
        return loc.str("id") to loc.arr("machines").associate { it.str("name") to it.str("id") }
    }

    private fun daysAgo(n: Long): String = Instant.now().minus(n, ChronoUnit.DAYS).truncatedTo(ChronoUnit.SECONDS).toString()

    /** 끝낸 세션 하나(종목 한 줄, 같은 무게·횟수 세트 [sets]개)를 PUT 한다. [extraEx] 는 종목 줄에 더할 JSON 조각 */
    private suspend fun Ctx.put(
        sid: String, startedAt: String, exerciseId: String, locationId: String?, machineId: String?, weight: Double, reps: Int,
        sets: Int = 2, link: String = "", liftKey: String? = null, extraEx: String = "",
    ): String {
        val loc = locationId?.let { ""","locationId":"$it"""" } ?: ""
        val mac = machineId?.let { ""","machineId":"$it"""" } ?: ""
        val lk = liftKey?.let { ""","liftKey":"$it"""" } ?: ""
        val setJson = (0 until sets).joinToString(",") { i ->
            """{"id":"${UUID.randomUUID()}","position":$i,"weightKg":$weight,"reps":$reps,"completedAt":"$startedAt","plannedSetKey":"A.0.$i","targetReps":5,"isAmrap":false}"""
        }
        val r = c.put("/v1/sessions/$sid") {
            auth(uid); jsonBody()
            setBody(
                """{"id":"$sid","startedAt":"$startedAt","endedAt":"${Instant.parse(startedAt).plusSeconds(3000)}","tz":"Asia/Seoul"$loc$link,"exercises":[{"id":"${UUID.nameUUIDFromBytes(sid.toByteArray())}","exerciseId":"$exerciseId","position":0$mac$lk$extraEx,"sets":[$setJson]}]}""",
            )
        }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return r.bodyAsText()
    }

    private suspend fun Ctx.startLatProgram(working: Double = 50.0): String {
        val pid = UUID.randomUUID().toString()
        val def = """{"schemaVersion":1,"name":"랫 프로그램","description":"d",
            "lifts":{"lat":{"exercise":{"id":"$latEx"}}},
            "progression":{"lat":{"type":"LINEAR","incrementKg":2.5}},
            "days":[{"key":"A","name":"Day A","exercises":[{"lift":"lat","sets":[{"count":2,"reps":5,"load":{"type":"WORKING"}}]}]}]}"""
        val r = c.post("/v1/programs") { auth(uid); jsonBody(); setBody("""{"id":"$pid","definition":$def}""") }
        assertEquals(HttpStatusCode.Created, r.status, r.bodyAsText())
        val iid = UUID.randomUUID().toString()
        val s = c.post("/v1/program-instances") {
            auth(uid); jsonBody()
            setBody("""{"id":"$iid","programId":"$pid","startDate":"${LocalDate.now()}","tz":"Asia/Seoul","tm":{},"working":{"lat":$working}}""")
        }
        assertEquals(HttpStatusCode.Created, s.status, s.bodyAsText())
        return iid
    }

    private suspend fun Ctx.plan(iid: String, locationId: String? = null): JsonObject {
        val r = c.get("/v1/program-instances/$iid/plan?count=1" + (locationId?.let { "&locationId=$it" } ?: "")) { auth(uid) }
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        return Json.parseToJsonElement(r.bodyAsText()).jsonArray[0].jsonObject.arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content == latEx }
    }

    private suspend fun restLoc(ctx: Ctx, id: String): JsonObject =
        Json.parseToJsonElement(ctx.c.get("/v1/locations") { auth(ctx.uid) }.bodyAsText()).jsonArray.map { it.jsonObject }.first { it.str("id") == id }

    private fun JsonObject.workSet() = arr("sets").first { !it["isWarmup"]!!.jsonPrimitive.boolean }

    private suspend fun Ctx.listMachines(ex: String = latEx, loc: String? = null): JsonObject {
        val r = call("list_exercise_machines", """{"exerciseId":"$ex"${loc?.let { ""","locationId":"$it"""" } ?: ""}}""")
        assertFalse(r.isError(), r.toString())
        return r.sc()
    }

    private fun JsonObject.machine(name: String) = arr("machines").first { it.str("name") == name }

    /** MAG(기준: 먼저 쓴 기구) 2회 50×6(e1RM 60), 해머 2회 60×6(e1RM 72) → 해머 AUTO 1.20 */
    private suspend fun Ctx.seedHistory(loc: String, ms: Map<String, String>) {
        put(UUID.randomUUID().toString(), daysAgo(30), latEx, loc, ms.getValue("MAG"), 50.0, 6)
        put(UUID.randomUUID().toString(), daysAgo(20), latEx, loc, ms.getValue("MAG"), 50.0, 6)
        put(UUID.randomUUID().toString(), daysAgo(10), latEx, loc, ms.getValue("해머"), 60.0, 6)
        put(UUID.randomUUID().toString(), daysAgo(5), latEx, loc, ms.getValue("해머"), 60.0, 6)
    }

    @Test
    fun auto_ratio_plan_conversion_first_use_override_and_base_machine() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("MAG", step25, latEx), Triple("해머", step5, latEx)))
        ctx.seedHistory(loc, ms)

        // 해머 AUTO 1.20(근거 2회), MAG 는 기준 기구
        var list = ctx.listMachines()
        assertEquals(ms.getValue("MAG"), list["baseMachine"]!!.jsonObject.str("id"))
        val hammer = list.machine("해머")["ratio"]!!.jsonObject
        assertEquals(1.2, hammer.num("value")); assertEquals("AUTO", hammer.str("source")); assertEquals(2, hammer.num("basisSessions").toInt())
        assertEquals("BASE", list.machine("MAG")["ratio"]!!.jsonObject.str("source"))
        assertEquals(1.0, list.machine("MAG")["ratio"]!!.jsonObject.num("value"))

        // 엔진 무게 50, 해머 카드(마지막 사용): baseWeightKg 50, target 60
        val iid = ctx.startLatProgram(50.0)
        var e = ctx.plan(iid)
        assertEquals(ms.getValue("해머"), e["machine"]!!.jsonObject.str("id"))
        var set = e.workSet()
        assertEquals(50.0, set.num("baseWeightKg")); assertEquals(60.0, set.num("targetWeightKg"))
        val ratio = e["machine"]!!.jsonObject["ratio"]!!.jsonObject
        assertEquals(1.2, ratio.num("value")); assertEquals("AUTO", ratio.str("source"))
        assertEquals("MAG", ratio["baseMachine"]!!.jsonObject.str("name"))
        assertNull(e["machineNote"])
        assertEquals(listOf(1.0, 1.2), e.arr("machineOptions").sortedBy { it.str("name") }.map { it["ratio"]!!.jsonObject.num("value") }.sorted())
        // MCP get_plan 에도 같은 필드와 설명 텍스트
        val mp = ctx.call("get_plan", """{"instanceId":"$iid","count":1}""")
        assertTrue(mp["content"]!!.jsonArray.joinToString { it.jsonObject.str("text") }.contains("MAG 기준 120% → 60kg"), mp.toString())
        val mset = mp.sc().arr("plan")[0].arr("exercises").first { it["exerciseId"]?.jsonPrimitive?.content == latEx }.workSet()
        assertEquals(50.0, mset.num("baseWeightKg"))

        // 처음 쓰는 기구: 다른 장소에 케이블만 연결 → UNKNOWN 1.00, FIRST_USE, 환산 없음
        val (loc2, _) = ctx.gym("다른 곳", false, listOf(Triple("케이블", step25, latEx)))
        e = ctx.plan(iid, loc2)
        assertEquals("UNKNOWN", e["machine"]!!.jsonObject["ratio"]!!.jsonObject.str("source"))
        assertEquals("FIRST_USE", e.str("machineNote"))
        set = e.workSet()
        assertEquals(50.0, set.num("targetWeightKg")); assertEquals(50.0, set.num("baseWeightKg"))

        // ratioOverride 0.9(MCP) → MANUAL 0.90, 50×0.9=45 → 해머 단계 5 로 내림 45
        val sv = ctx.call("save_location", """{"id":"$loc","machines":[{"name":"해머","ratioOverride":0.9}]}""")
        assertFalse(sv.isError(), sv.toString())
        assertEquals(0.9, sv.sc()["location"]!!.jsonObject.arr("machines").first { it.str("name") == "해머" }.num("ratioOverride"))
        list = ctx.listMachines()
        assertEquals("MANUAL", list.machine("해머")["ratio"]!!.jsonObject.str("source"))
        assertEquals(0.9, list.machine("해머")["ratio"]!!.jsonObject.num("value"))
        set = ctx.plan(iid).workSet()
        assertEquals(50.0, set.num("baseWeightKg")); assertEquals(45.0, set.num("targetWeightKg"))
        // REST 기구 응답: ratioOverride 와 계산 ratios
        val rest = restLoc(ctx, loc)
        val rm = rest.arr("machines").first { it.str("name") == "해머" }
        assertEquals(0.9, rm.num("ratioOverride"))
        assertEquals("MANUAL", rm.arr("ratios").single().str("source"))
        // 지움(null) → 다시 AUTO
        val clr = ctx.call("save_location", """{"id":"$loc","machines":[{"name":"해머","ratioOverride":null}]}""")
        assertFalse(clr.isError(), clr.toString())
        assertEquals("AUTO", ctx.listMachines().machine("해머")["ratio"]!!.jsonObject.str("source"))
        // 범위 밖은 400(REST PATCH·MCP)
        val bad = ctx.c.patch("/v1/locations/$loc/machines/${ms.getValue("해머")}") { auth(ctx.uid); jsonBody(); setBody("""{"ratioOverride":3.5}""") }
        assertEquals(HttpStatusCode.BadRequest, bad.status)
        assertTrue(ctx.call("save_location", """{"id":"$loc","machines":[{"name":"해머","ratioOverride":0.1}]}""").isError())
        val ok = ctx.c.patch("/v1/locations/$loc/machines/${ms.getValue("해머")}") { auth(ctx.uid); jsonBody(); setBody("""{"ratioOverride":1.1}""") }
        assertEquals(HttpStatusCode.OK, ok.status, ok.bodyAsText())
        assertEquals(1.1, Json.parseToJsonElement(ok.bodyAsText()).jsonObject.num("ratioOverride"))
        val un = ctx.c.patch("/v1/locations/$loc/machines/${ms.getValue("해머")}") { auth(ctx.uid); jsonBody(); setBody("""{"ratioOverride":null}""") }
        assertNull(Json.parseToJsonElement(un.bodyAsText()).jsonObject["ratioOverride"])

        // 설정 baseMachine(merge-patch): 해머를 기준으로 → 해머 BASE, MAG 는 83%
        val put = ctx.c.put("/v1/me/settings") { auth(ctx.uid); jsonBody(); setBody("""{"baseMachine":{"$latEx":"${ms.getValue("해머")}"}}""") }
        assertEquals(HttpStatusCode.OK, put.status, put.bodyAsText())
        assertEquals(ms.getValue("해머"), ctx.settings()["baseMachine"]!!.jsonObject.str(latEx))
        list = ctx.listMachines()
        assertEquals("BASE", list.machine("해머")["ratio"]!!.jsonObject.str("source"))
        assertEquals(0.83, list.machine("MAG")["ratio"]!!.jsonObject.num("value"))
        assertEquals(ms.getValue("해머"), list["baseMachine"]!!.jsonObject.str("id"))
        // 내 기구가 아니면 400, null 은 지정 해제
        val badBase = ctx.c.put("/v1/me/settings") { auth(ctx.uid); jsonBody(); setBody("""{"baseMachine":{"$latEx":"${UUID.randomUUID()}"}}""") }
        assertEquals(HttpStatusCode.BadRequest, badBase.status)
        ctx.c.put("/v1/me/settings") { auth(ctx.uid); jsonBody(); setBody("""{"baseMachine":{"$latEx":null}}""") }
        assertTrue(ctx.settings()["baseMachine"]!!.jsonObject.isEmpty())
        // MCP makeBase: 해머를 기준으로
        val mb = ctx.call("save_location", """{"id":"$loc","machines":[{"name":"해머","makeBase":true}]}""")
        assertFalse(mb.isError(), mb.toString())
        assertEquals(ms.getValue("해머"), ctx.settings()["baseMachine"]!!.jsonObject.str(latEx))
    }

    @Test
    fun one_session_machine_is_unknown_and_barbell_never_gets_ratio() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("MAG", step25, latEx), Triple("해머", step5, latEx)))
        put(ctx, loc, ms.getValue("MAG"), 30, 50.0)
        put(ctx, loc, ms.getValue("MAG"), 20, 50.0)
        put(ctx, loc, ms.getValue("해머"), 5, 60.0) // 해머 기록 1회뿐
        val h = ctx.listMachines().machine("해머")["ratio"]!!.jsonObject
        assertEquals("UNKNOWN", h.str("source")); assertEquals(1.0, h.num("value"))

        // 바벨 스쿼트에 기구를 연결해도 비율 없음
        val (sloc, sms) = ctx.gym("스쿼트랙", false, listOf(Triple("스미스", step5, squatEx)))
        val body = ctx.put(UUID.randomUUID().toString(), daysAgo(3), squatEx, sloc, sms.getValue("스미스"), 100.0, 5)
        assertNull(Json.parseToJsonElement(body).jsonObject["exercises"]!!.jsonArray[0].jsonObject["machineRatio"])
        val sq = ctx.listMachines(squatEx, sloc)
        assertNull(sq.machine("스미스")["ratio"]); assertNull(sq["baseMachine"])
        val rest = restLoc(ctx, sloc)
        assertNull(rest.arr("machines").single()["ratios"])
        // 바벨 종목 기준 기구 지정도 비율에는 영향 없음
        ctx.c.put("/v1/me/settings") { auth(ctx.uid); jsonBody(); setBody("""{"baseMachine":{"$squatEx":"${sms.getValue("스미스")}"}}""") }
        assertNull(ctx.listMachines(squatEx, sloc).machine("스미스")["ratio"])
        // 기구 없는 세션·옛 기록은 비율 없음
        val noMachine = ctx.put(UUID.randomUUID().toString(), daysAgo(2), latEx, loc, null, 40.0, 8)
        assertNull(Json.parseToJsonElement(noMachine).jsonObject["exercises"]!!.jsonArray[0].jsonObject["machineRatio"])
    }

    private suspend fun put(ctx: Ctx, loc: String, machine: String, ago: Long, w: Double) =
        ctx.put(UUID.randomUUID().toString(), daysAgo(ago), latEx, loc, machine, w, 6)

    private fun replayWeights(iid: String): List<Double?> = transaction {
        val row = loadInstanceRow(UUID.fromString(ownerOf(iid)), UUID.fromString(iid))!!
        loadReplayData(InstanceCtx(row)).sessions.flatMap { s -> s.event.exercises.flatMap { it.sets.map { p -> p.weightKg } } }
    }

    private fun ownerOf(iid: String): String = transaction {
        com.fitlog.core.ProgramInstances.selectAll().where { com.fitlog.core.ProgramInstances.id eq UUID.fromString(iid) }.single()[com.fitlog.core.ProgramInstances.userId].toString()
    }

    private fun snapshotOf(sessionId: String): BigDecimal? = transaction {
        SessionExercises.selectAll().where { (SessionExercises.sessionId eq UUID.fromString(sessionId)) and SessionExercises.deletedAt.isNull() }.single()[SessionExercises.machineRatio]
    }

    @Test
    fun snapshot_is_saved_replay_divides_by_it_and_later_ratio_changes_do_not_touch_the_past() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("MAG", step25, latEx), Triple("해머", step5, latEx)))
        ctx.seedHistory(loc, ms)
        val iid = ctx.startLatProgram(50.0)
        val link = ""","programInstanceId":"$iid","planSeq":1,"planDayKey":"A""""

        // 해머로 60×8 성공 기록(ratio 1.2) → 스냅샷 1.20, 엔진은 50 으로 본다
        val s1 = UUID.randomUUID().toString()
        val saved = ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("해머"), 60.0, 8, link = link, liftKey = "lat")
        assertEquals(1.2, Json.parseToJsonElement(saved).jsonObject["exercises"]!!.jsonArray[0].jsonObject.num("machineRatio"))
        assertEquals(0, BigDecimal("1.20").compareTo(snapshotOf(s1)))
        assertEquals(listOf(50.0, 50.0), replayWeights(iid))

        // 나중에 비율이 바뀌어도(직접 0.9) 지난 세션 replay 는 스냅샷 그대로
        transaction { GymMachines.update({ GymMachines.id eq UUID.fromString(ms.getValue("해머")) }) { it[ratioOverride] = BigDecimal("0.90") } }
        assertEquals(listOf(50.0, 50.0), replayWeights(iid))
        // 같은 세션을 기구 그대로 다시 저장(키 보존): 스냅샷 유지
        ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("해머"), 60.0, 8, link = link, liftKey = "lat")
        assertEquals(0, BigDecimal("1.20").compareTo(snapshotOf(s1)))
        // 기구를 MAG(기준)로 바꿔 저장하면 그 시점 비율(1.00)로 다시 채움
        ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("MAG"), 50.0, 8, link = link, liftKey = "lat")
        assertEquals(0, BigDecimal("1.00").compareTo(snapshotOf(s1)))
        assertEquals(listOf(50.0, 50.0), replayWeights(iid))
        // 기구를 지우면 스냅샷도 지움 → 기록 무게 그대로
        ctx.put(s1, daysAgo(1), latEx, loc, null, 55.0, 8, link = link, liftKey = "lat", extraEx = ""","machineId":null""")
        assertNull(snapshotOf(s1))
        assertEquals(listOf(55.0, 55.0), replayWeights(iid))
        // 옛 기록(machine_ratio null, 기구는 있음)은 /1.0: 예전과 똑같이 동작
        ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("해머"), 60.0, 8, link = link, liftKey = "lat")
        transaction { SessionExercises.update({ SessionExercises.sessionId eq UUID.fromString(s1) }) { it[machineRatio] = null } }
        assertEquals(listOf(60.0, 60.0), replayWeights(iid))
        // 같은 기구로 다시 저장해도 옛 행의 null 은 그대로(기구가 안 바뀌었으니 다시 채우지 않음)
        ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("해머"), 60.0, 8, link = link, liftKey = "lat")
        assertNull(snapshotOf(s1))
        // 본문의 machineRatio 키는 그 값을 따른다
        ctx.put(s1, daysAgo(1), latEx, loc, ms.getValue("해머"), 60.0, 8, link = link, liftKey = "lat", extraEx = ""","machineRatio":1.5""")
        assertEquals(0, BigDecimal("1.50").compareTo(snapshotOf(s1)))
        assertEquals(listOf(40.0, 40.0), replayWeights(iid))
        val bad = ctx.c.put("/v1/sessions/${UUID.randomUUID()}") {
            auth(ctx.uid); jsonBody()
            setBody("""{"id":"${UUID.randomUUID()}","startedAt":"${daysAgo(1)}","tz":"UTC","exercises":[{"id":"${UUID.randomUUID()}","exerciseId":"$latEx","position":0,"machineId":"${ms.getValue("해머")}","machineRatio":9,"sets":[]}]}""")
        }
        assertEquals(HttpStatusCode.BadRequest, bad.status, bad.bodyAsText())
    }

    @Test
    fun sync_push_fills_snapshot_for_new_machine_row() = a2Test {
        val ctx = plainClient().ctx()
        val (loc, ms) = ctx.gym("짐박스", true, listOf(Triple("MAG", step25, latEx), Triple("해머", step5, latEx)))
        ctx.seedHistory(loc, ms)
        val sid = newId(); val se = newId()
        val r = ctx.c.push(
            ctx.uid,
            change("workout_session", sid, "UPSERT", "2026-12-02T10:00:00Z", payload = """{"startedAt":"${daysAgo(1)}","tz":"Asia/Seoul","locationId":"$loc"}"""),
            change("session_exercise", se, "UPSERT", "2026-12-02T10:00:00Z", parentId = sid, payload = """{"exerciseId":"$latEx","position":0,"machineId":"${ms.getValue("해머")}"}"""),
        )
        assertEquals(HttpStatusCode.OK, r.status, r.bodyAsText())
        assertEquals(0, BigDecimal("1.20").compareTo(snapshotOf(sid)))
        // 키를 안 보낸 옛 모양으로 다시 push 해도 유지
        val r2 = ctx.c.push(
            ctx.uid,
            change("session_exercise", se, "UPSERT", "2026-12-02T10:05:00Z", parentId = sid, payload = """{"exerciseId":"$latEx","position":0,"note":"x"}"""),
        )
        assertEquals(HttpStatusCode.OK, r2.status, r2.bodyAsText())
        assertEquals(0, BigDecimal("1.20").compareTo(snapshotOf(sid)))
    }
}
