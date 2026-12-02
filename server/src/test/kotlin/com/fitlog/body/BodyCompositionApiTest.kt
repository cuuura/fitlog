package com.fitlog.body

import com.fitlog.oauth.a2Test
import com.fitlog.oauth.connect
import com.fitlog.oauth.mcpCall
import com.fitlog.oauth.mcpInit
import com.fitlog.oauth.plainClient
import com.fitlog.oauth.result
import com.fitlog.session.arr
import com.fitlog.session.change
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.pull
import com.fitlog.session.push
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
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** v2.0 체성분(인바디) 확장 항목: REST·sync·export·MCP·결과지 글자 해석 라우트 */
class BodyCompositionApiTest {
    private val t0 = "2026-11-30T00:12:00Z"
    private val t1 = "2026-11-30T01:00:00Z"

    private suspend fun HttpClient.postRaw(uid: UUID, json: String): HttpResponse =
        post("/v1/body/measurements") { auth(uid); jsonBody(); setBody(json) }

    private suspend fun HttpClient.list(uid: UUID) = get("/v1/body/measurements") { auth(uid) }.arr()

    private val full = """
        "bodyFatMassKg":17.6,"leanBodyMassKg":54.7,"totalBodyWaterKg":40.2,"proteinKg":10.8,"mineralKg":3.71,"boneMassKg":2.8,
        "visceralFatLevel":7,"bmrKcal":1650,"inbodyScore":78,"externalKey":"HEALTH_CONNECT:2026-11-30T00:12"
    """.trimIndent().replace("\n", "")

    @Test
    fun rest_post_stores_and_lists_all_extended_fields() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = newId()
        val res = c.postRaw(uid, """{"id":"$id","measuredAt":"$t0","weightKg":72.3,"source":"OCR",$full}""")
        assertEquals(HttpStatusCode.Created, res.status)
        val b = c.list(uid).single().jsonObject
        assertEquals(17.6, b["bodyFatMassKg"]!!.jsonPrimitive.double)
        assertEquals(54.7, b["leanBodyMassKg"]!!.jsonPrimitive.double)
        assertEquals(40.2, b["totalBodyWaterKg"]!!.jsonPrimitive.double)
        assertEquals(10.8, b["proteinKg"]!!.jsonPrimitive.double)
        assertEquals(3.71, b["mineralKg"]!!.jsonPrimitive.double)
        assertEquals(2.8, b["boneMassKg"]!!.jsonPrimitive.double)
        assertEquals("7", b.str("visceralFatLevel"))
        assertEquals("1650", b.str("bmrKcal"))
        assertEquals("78", b.str("inbodyScore"))
        assertEquals("HEALTH_CONNECT:2026-11-30T00:12", b.str("externalKey"))
    }

    @Test
    fun extended_only_record_is_valid_and_empty_record_is_rejected() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        assertEquals(HttpStatusCode.Created, c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","bmrKcal":1650}""").status)
        assertEquals(HttpStatusCode.Created, c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","inbodyScore":0}""").status)
        // externalKey 만으로는 측정 기록이 아니다
        val none = c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","externalKey":"x"}""")
        assertEquals(HttpStatusCode.BadRequest, none.status)
        assertEquals("VALIDATION_FAILED", none.obj()["error"]!!.str("code"))
    }

    @Test
    fun rest_out_of_range_extended_values_are_validation_errors() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val bad = listOf(
            "bodyFatMassKg" to "0.9", "bodyFatMassKg" to "150.1", "leanBodyMassKg" to "9.9", "leanBodyMassKg" to "150.5",
            "totalBodyWaterKg" to "4.9", "totalBodyWaterKg" to "100.1", "proteinKg" to "0.9", "proteinKg" to "40.1",
            "mineralKg" to "0.4", "mineralKg" to "15.1", "boneMassKg" to "0.4", "boneMassKg" to "15.1",
            "visceralFatLevel" to "0", "visceralFatLevel" to "31", "bmrKcal" to "499", "bmrKcal" to "5001",
            "inbodyScore" to "-1", "inbodyScore" to "121",
        )
        for ((field, v) in bad) {
            val res = c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","weightKg":70,"$field":$v}""")
            assertEquals(HttpStatusCode.BadRequest, res.status, "$field=$v")
            assertEquals("VALIDATION_FAILED", res.obj()["error"]!!.str("code"), "$field=$v")
            assertEquals(field, res.obj()["error"]!!.str("field"), "$field=$v")
        }
        val good = listOf(
            "bodyFatMassKg" to "1", "bodyFatMassKg" to "150", "leanBodyMassKg" to "10", "totalBodyWaterKg" to "100",
            "proteinKg" to "40", "mineralKg" to "0.5", "boneMassKg" to "15", "visceralFatLevel" to "30", "bmrKcal" to "5000", "inbodyScore" to "120",
        )
        for ((field, v) in good) {
            assertEquals(HttpStatusCode.Created, c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","weightKg":70,"$field":$v}""").status, "$field=$v")
        }
        val tooLong = c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","weightKg":70,"externalKey":"${"k".repeat(101)}"}""")
        assertEquals("externalKey", tooLong.obj()["error"]!!.str("field"))
    }

    @Test
    fun rest_post_missing_extended_key_keeps_value_and_null_clears() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = newId()
        c.postRaw(uid, """{"id":"$id","measuredAt":"$t0","weightKg":72.3,$full}""")
        // 옛 앱: 확장 키 없이 같은 id 로 다시 올림 → 확장 값 유지, 기존 항목(체중)은 새 값
        c.postRaw(uid, """{"id":"$id","measuredAt":"$t0","weightKg":71.0}""")
        var b = c.list(uid).single().jsonObject
        assertEquals(71.0, b["weightKg"]!!.jsonPrimitive.double)
        assertEquals("1650", b.str("bmrKcal"))
        assertEquals(17.6, b["bodyFatMassKg"]!!.jsonPrimitive.double)
        // 키가 있고 null 이면 지움, 나머지는 유지
        c.postRaw(uid, """{"id":"$id","measuredAt":"$t0","weightKg":71.0,"bmrKcal":null,"proteinKg":11.0}""")
        b = c.list(uid).single().jsonObject
        assertNull(b["bmrKcal"])
        assertEquals("11.0", b.str("proteinKg"))
        assertEquals("78", b.str("inbodyScore"))
    }

    @Test
    fun sync_push_missing_key_keeps_and_explicit_null_clears_and_pull_returns_fields() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = newId()
        val r1 = c.push(uid, change("body_measurement", id, "UPSERT", t0, payload = """{"measuredAt":"$t0","weightKg":72.3,"source":"HEALTH_CONNECT",$full}""")).obj()
        assertEquals("applied", r1["results"]!!.jsonArray[0].str("status"))
        val p1 = c.pull(uid, 0).obj()["changes"]!!.jsonArray.single { it.str("entity") == "body_measurement" }.jsonObject["payload"]!!.jsonObject
        assertEquals("1650", p1.str("bmrKcal"))
        assertEquals("40.2", p1.str("totalBodyWaterKg"))
        assertEquals("HEALTH_CONNECT:2026-11-30T00:12", p1.str("externalKey"))

        // 옛 앱의 push(확장 키 없음) 는 확장 값을 지우지 않는다
        c.push(uid, change("body_measurement", id, "UPSERT", t1, payload = """{"measuredAt":"$t0","weightKg":71.5,"source":"MANUAL"}"""))
        val rows = c.list(uid)
        assertEquals("71.5", rows.single().str("weightKg"))
        assertEquals("1650", rows.single().str("bmrKcal"))
        assertEquals("7", rows.single().str("visceralFatLevel"))

        // 명시 null 은 지움
        c.push(uid, change("body_measurement", id, "UPSERT", "2026-11-30T02:00:00Z", payload = """{"measuredAt":"$t0","weightKg":71.5,"bmrKcal":null,"inbodyScore":null}"""))
        val after = c.list(uid).single().jsonObject
        assertNull(after["bmrKcal"])
        assertNull(after["inbodyScore"])
        assertEquals("7", after.str("visceralFatLevel"))
    }

    @Test
    fun sync_push_rejects_out_of_range_extended_value_per_change() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val res = c.push(
            uid,
            change("body_measurement", newId(), "UPSERT", t0, payload = """{"measuredAt":"$t0","weightKg":70,"bmrKcal":99999}"""),
            change("body_measurement", newId(), "UPSERT", t0, payload = """{"measuredAt":"$t0","weightKg":70,"bmrKcal":1500}"""),
        ).obj()["results"]!!.jsonArray
        assertEquals("rejected", res[0].str("status"))
        assertEquals("VALIDATION_FAILED", res[0].str("code"))
        assertEquals("applied", res[1].str("status"))
    }

    @Test
    fun existing_fields_still_overwrite_when_key_is_missing() = fitlogTest {
        // 기존 weightKg·bodyFatPct·skeletalMuscleKg 의 동작(키가 없으면 null 로 덮어씀)을 고정해 둔다
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = newId()
        c.push(uid, change("body_measurement", id, "UPSERT", t0, payload = """{"measuredAt":"$t0","weightKg":72.3,"bodyFatPct":20.5,"skeletalMuscleKg":33.0}"""))
        c.push(uid, change("body_measurement", id, "UPSERT", t1, payload = """{"measuredAt":"$t0","weightKg":72.0}"""))
        val b = c.list(uid).single().jsonObject
        assertEquals(72.0, b["weightKg"]!!.jsonPrimitive.double)
        assertNull(b["bodyFatPct"])
        assertNull(b["skeletalMuscleKg"])
    }

    @Test
    fun export_json_and_csv_include_extended_fields() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.postRaw(uid, """{"id":"${newId()}","measuredAt":"$t0","weightKg":72.3,"source":"OCR",$full}""")
        val body = c.get("/v1/export.json") { auth(uid) }.obj()["bodyMeasurements"]!!.jsonArray.single().jsonObject
        assertEquals("17.6", body.str("bodyFatMassKg"))
        assertEquals("54.7", body.str("leanBodyMassKg"))
        assertEquals("1650", body.str("bmrKcal"))
        assertEquals("78", body.str("inbodyScore"))
        assertEquals("HEALTH_CONNECT:2026-11-30T00:12", body.str("externalKey"))
        val csv = c.get("/v1/export.csv?kind=body") { auth(uid) }.bodyAsText().removePrefix("﻿").lines()
        assertTrue(csv[0].endsWith("body_fat_mass_kg,lean_body_mass_kg,total_body_water_kg,protein_kg,mineral_kg,bone_mass_kg,visceral_fat_level,bmr_kcal,inbody_score,external_key"))
        assertTrue(csv[1].endsWith(",72.3,OCR,,,17.6,54.7,40.2,10.8,3.71,2.8,7,1650,78,HEALTH_CONNECT:2026-11-30T00:12") || csv[1].contains(",17.6,54.7,40.2,10.8,3.71,2.8,7,1650,78,"), csv[1])
    }

    @Test
    fun mcp_log_body_measurement_accepts_inbody_fields_and_lists_them() = a2Test {
        val c = plainClient()
        val conn = c.connect()
        val sid = c.mcpInit(conn.access)
        suspend fun call(tool: String, args: String = "{}") = c.mcpCall(conn.access, sid, tool, args).result()
        fun JsonObject.err() = this["isError"]!!.jsonPrimitive.boolean

        val ok = call(
            "log_body_measurement",
            """{"measuredAt":"2026-11-30T09:12:00+09:00","weightKg":72.3,"bodyFatMassKg":17.6,"leanBodyMassKg":54.7,"totalBodyWaterKg":40.2,"proteinKg":10.8,"mineralKg":3.71,"visceralFatLevel":7,"bmrKcal":1650,"inbodyScore":78}""",
        )
        assertFalse(ok.err(), ok.toString())
        assertEquals("SAVED", ok["structuredContent"]!!.str("status"))
        // 인바디 항목만으로도 기록된다
        assertFalse(call("log_body_measurement", """{"measuredAt":"2026-11-29T09:12:00+09:00","bmrKcal":1600}""").err())
        assertTrue(call("log_body_measurement", "{}").err())
        assertTrue(call("log_body_measurement", """{"bmrKcal":100}""").err())

        val list = call("get_body_measurements")["structuredContent"]!!.jsonObject["measurements"]!!.jsonArray
        assertEquals(2, list.size)
        val full = list.first { it.str("weightKg") != null }
        assertEquals("1650", full.str("bmrKcal"))
        assertEquals("17.6", full.str("bodyFatMassKg"))
        assertEquals("54.7", full.str("leanBodyMassKg"))
        assertEquals("7", full.str("visceralFatLevel"))
        assertEquals("78", full.str("inbodyScore"))
    }

    @Test
    fun import_bundle_body_measurement_carries_extended_fields_and_is_idempotent() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val id = newId()
        val bundle = """{"schemaVersion":1,"bodyMeasurements":[{"id":"$id","measuredAt":"$t0","bodyFatMassKg":17.6,"bmrKcal":1650}]}"""
        val first = c.post("/v1/imports") { auth(uid); jsonBody(); setBody("""{"bundle":$bundle}""") }
        assertEquals(HttpStatusCode.Created, first.status, first.bodyAsText())
        val b = c.list(uid).single().jsonObject
        assertEquals(17.6, b["bodyFatMassKg"]!!.jsonPrimitive.double)
        assertEquals("1650", b.str("bmrKcal"))
        // 같은 묶음을 다시 보내면 변화 없음, 값이 바뀌면 같은 id 로 갱신(충돌 규칙은 기존과 같다)
        val again = c.post("/v1/imports") { auth(uid); jsonBody(); setBody("""{"bundle":$bundle}""") }
        assertEquals(HttpStatusCode.OK, again.status, again.bodyAsText())
    }

    @Test
    fun dashboard_body_tile_lists_latest_extended_items_only_when_present() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        c.postRaw(uid, """{"id":"${newId()}","measuredAt":"${java.time.Instant.now()}","weightKg":72.3,"bodyFatMassKg":17.6,"bmrKcal":1650}""")
        val tile = c.get("/v1/analysis/dashboard") { auth(uid) }.obj()["tiles"]!!.jsonArray
            .first { it.str("key") == "BODY" }.jsonObject
        val keys = tile["items"]!!.jsonArray.map { it.str("key") }
        assertTrue("BODY_FAT_MASS_KG" in keys, keys.toString())
        assertTrue("BMR_KCAL" in keys, keys.toString())
        assertFalse("LEAN_BODY_MASS_KG" in keys)
        assertFalse("VISCERAL_FAT_LEVEL" in keys)
    }

    // ---------------------------------------------------------------- 결과지 글자 해석

    private suspend fun HttpClient.ocr(uid: UUID, json: String): HttpResponse =
        post("/v1/body/ocr/parse") { auth(uid); jsonBody(); setBody(json) }

    @Test
    fun ocr_parse_returns_fields_measured_at_in_default_tz_and_bmi() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val text = "신장 175cm\\n2026.11.30 09:12\\n체중 (kg) 72.3 (55.0~74.4)\\n골격근량 33.1\\n체지방량 17.6\\n체지방률 24.3\\n제지방량 54.7\\nBMI 23.6"
        val res = c.ocr(uid, """{"text":"$text","locale":"ko"}""")
        assertEquals(HttpStatusCode.OK, res.status)
        val o = res.obj()
        val f = o["fields"]!!.jsonObject
        assertEquals(72.3, f["weightKg"]!!.jsonObject["value"]!!.jsonPrimitive.double)
        assertEquals("HIGH", f["weightKg"]!!.jsonObject.str("confidence"))
        assertEquals("체중 (kg) 72.3", f["weightKg"]!!.jsonObject.str("raw"))
        assertEquals(33.1, f["skeletalMuscleKg"]!!.jsonObject["value"]!!.jsonPrimitive.double)
        assertEquals("2026-11-30T09:12:00+09:00", o.str("measuredAt"))
        assertEquals(23.6, o["bmi"]!!.jsonPrimitive.double)
        assertTrue(o["warnings"]!!.jsonArray.isEmpty())
    }

    @Test
    fun ocr_parse_uses_latest_session_tz_when_present() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val sid = newId()
        c.push(
            uid,
            change(
                "workout_session", sid, "UPSERT", t0,
                payload = """{"startedAt":"$t0","tz":"America/New_York","status":"COMPLETED","endedAt":"$t1"}""",
            ),
        )
        val res = c.ocr(uid, """{"text":"체중 72.3\n2026.11.30 09:12"}""").obj()
        assertEquals("2026-11-30T09:12:00-05:00", res.str("measuredAt"))
    }

    @Test
    fun ocr_parse_nothing_found_is_200_with_warning() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val res = c.ocr(uid, """{"text":"아무 글자나"}""")
        assertEquals(HttpStatusCode.OK, res.status)
        val o = res.obj()
        assertTrue(o["fields"]!!.jsonObject.isEmpty())
        assertEquals("NOTHING_FOUND", o["warnings"]!!.jsonArray.single().str("code"))
        assertNull(o["measuredAt"])
        assertNull(o["bmi"])
        assertEquals(HttpStatusCode.OK, c.ocr(uid, """{"text":""}""").status)
    }

    @Test
    fun ocr_parse_falls_back_to_lines_when_text_is_blank() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val o = c.ocr(uid, """{"text":"","lines":["체중 72.3 kg","골격근량 33.1 kg"]}""").obj()
        assertEquals(2, o["fields"]!!.jsonObject.size)
    }

    @Test
    fun ocr_parse_rejects_oversized_text_and_requires_auth() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val big = c.ocr(uid, """{"text":"${"a".repeat(20_001)}"}""")
        assertEquals(HttpStatusCode.BadRequest, big.status)
        assertEquals("text", big.obj()["error"]!!.str("field"))
        assertEquals(HttpStatusCode.OK, c.ocr(uid, """{"text":"${"a".repeat(20_000)}"}""").status)
        val anon = c.post("/v1/body/ocr/parse") { jsonBody(); setBody("""{"text":"체중 70"}""") }
        assertEquals(HttpStatusCode.Unauthorized, anon.status)
    }

    @Test
    fun ocr_parse_lb_sheet_reports_conversion_warning() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val uid = createUser()
        val o = c.ocr(uid, """{"text":"Weight 159.4 lb\nSkeletal Muscle Mass 73.0 lb"}""").obj()
        assertEquals(72.3, o["fields"]!!.jsonObject["weightKg"]!!.jsonObject["value"]!!.jsonPrimitive.double)
        assertEquals("CONVERTED_FROM_LB", o["warnings"]!!.jsonArray.single().str("code"))
    }
}
