package com.fitlog.mcp

import com.fitlog.core.ImportItems
import com.fitlog.core.OneRmMeasurements
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.core.validation
import com.fitlog.records.strengthSummary
import com.fitlog.records.tmSuggestions
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

private val idS = S.str("UUID", format = "uuid")

private inline fun <reified T> enc(v: T): JsonElement = com.fitlog.core.AppJson.encodeToJsonElement(v)

internal const val TM_NOTICE = "TM 은 앱에서 수락해야 바뀝니다. 서버는 진행 중인 프로그램의 TM 을 바꾸지 않습니다."

/** 신체 측정 쓰기 도구 하나(새 이름과 옛 이름 log_body_weight 가 같은 동작을 한다) */
private fun bodyTool(name: String, title: String, description: String) = Tool(
    name = name, title = title, description = description,
    write = true,
    input = S.obj(
        "measuredAt" to S.str("ISO-8601 시각(시간대 포함). 생략하면 지금", format = "date-time"),
        "weightKg" to S.num("체중 20~300", 20.0, 300.0),
        "bodyFatPct" to S.num("체지방률(%) 3~60", 3.0, 60.0),
        "skeletalMuscleKg" to S.num("골격근량(kg) 10~80", 10.0, 80.0),
        "bodyFatMassKg" to S.num("체지방량(kg) 1~150 (인바디 결과지 수치)", 1.0, 150.0),
        "leanBodyMassKg" to S.num("제지방량(kg) 10~150 (인바디 결과지 수치)", 10.0, 150.0),
        "totalBodyWaterKg" to S.num("체수분(kg) 5~100 (인바디 결과지 수치)", 5.0, 100.0),
        "proteinKg" to S.num("단백질량(kg) 1~40 (인바디 결과지 수치)", 1.0, 40.0),
        "mineralKg" to S.num("무기질량(kg) 0.5~15 (인바디 결과지 수치)", 0.5, 15.0),
        "boneMassKg" to S.num("골량(kg) 0.5~15", 0.5, 15.0),
        "visceralFatLevel" to S.int("내장지방 레벨 1~30 (인바디 결과지 수치)", 1, 30),
        "bmrKcal" to S.int("기초대사량(kcal) 500~5000 (인바디 결과지 수치)", 500, 5000),
        "inbodyScore" to S.int("인바디 점수 0~120 (인바디 결과지 수치)", 0, 120),
        "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
    ),
    output = writeOut,
    run = { ctx, a ->
        val at = a.str("measuredAt") ?: Times.format(Times.now())
        Times.parse(at, "measuredAt")
        val w = a.num("weightKg")
        val fat = a.num("bodyFatPct")
        val muscle = a.num("skeletalMuscleKg")
        val fatMass = a.num("bodyFatMassKg")
        val lean = a.num("leanBodyMassKg")
        val water = a.num("totalBodyWaterKg")
        val protein = a.num("proteinKg")
        val mineral = a.num("mineralKg")
        val bone = a.num("boneMassKg")
        val visceral = a.int("visceralFatLevel", 1, 30)
        val bmr = a.int("bmrKcal", 500, 5000)
        val score = a.int("inbodyScore", 0, 120)
        if (listOf(w, fat, muscle, fatMass, lean, water, protein, mineral, bone, visceral, bmr, score).all { it == null }) {
            validation("at least one measurement value is required (weightKg, bodyFatPct, skeletalMuscleKg, InBody items)", "weightKg")
        }
        val m = buildJsonObject {
            put("measuredAt", at)
            w?.let { put("weightKg", it) }
            fat?.let { put("bodyFatPct", it) }
            muscle?.let { put("skeletalMuscleKg", it) }
            fatMass?.let { put("bodyFatMassKg", it) }
            lean?.let { put("leanBodyMassKg", it) }
            water?.let { put("totalBodyWaterKg", it) }
            protein?.let { put("proteinKg", it) }
            mineral?.let { put("mineralKg", it) }
            bone?.let { put("boneMassKg", it) }
            visceral?.let { put("visceralFatLevel", it) }
            bmr?.let { put("bmrKcal", it) }
            score?.let { put("inbodyScore", it) }
        }
        importBundle(ctx, a, bundleOf(a, "bodyMeasurements" to JsonArray(listOf(m))))
    },
)

internal val STRENGTH_TOOLS: List<Tool> = listOf(
    bodyTool(
        name = "log_body_measurement", title = "신체 측정 기록 추가",
        description = "체중(kg)·체지방률(%)·골격근량(kg)과 인바디 결과지 수치(체지방량·제지방량·체수분·단백질·무기질·골량·내장지방 레벨·기초대사량·인바디 점수) 중 하나 이상을 한 건으로 기록합니다. / Log one body measurement: weight, body fat %, skeletal muscle mass and/or InBody sheet values (fat mass, lean mass, body water, protein, minerals, bone mass, visceral fat level, BMR, InBody score); at least one.",
    ),
    bodyTool(
        name = "log_body_weight", title = "체중 기록 추가",
        description = "log_body_measurement 의 옛 이름입니다(같은 동작). / Old name of log_body_measurement (same behavior).",
    ),
    Tool(
        name = "log_one_rm", title = "1RM 기록 추가",
        description = "1RM 한 건을 기록합니다. 실측(TESTED)은 weightKg, 환산(CALCULATED)은 reps(1~10)+sourceWeightKg 를 주면 사용자 추정식으로 계산합니다. 응답에 TM 변경 제안이 같이 옵니다(TM 은 앱에서 수락해야 바뀝니다). 기구를 쓴 1RM 이면 machine({name} 또는 {id})을 주세요(현재 1RM·TM 계산은 기구를 구분하지 않습니다). / Log one 1RM: TESTED with weightKg, or CALCULATED with reps + sourceWeightKg (computed with the user's e1RM formula). The response includes TM suggestions; TM changes only when accepted in the app.",
        write = true,
        input = S.obj(
            "exerciseId" to idS, "exerciseName" to S.str("종목 이름(exerciseId 대신)"),
            "weightKg" to S.num("1RM 1~500", 1.0, 500.0),
            "reps" to S.int("환산 근거 횟수 1~10", 1, 10),
            "sourceWeightKg" to S.num("환산 근거 무게(kg) 1~500", 1.0, 500.0),
            "method" to S.str("생략하면 reps 가 있으면 CALCULATED, 없으면 TESTED", enum = listOf("TESTED", "CALCULATED")),
            "measuredAt" to S.str("ISO-8601 시각(시간대 포함). 생략하면 지금", format = "date-time"),
            "machine" to S.anyObj("이 1RM 을 잰 기구: {id} 또는 {name}(장소 안에서 이름 해석). 모르면 생략하고 지어내지 말 것. 못 찾거나 여럿이면 UNKNOWN_MACHINE 충돌(MAP_TO | CREATE_MACHINE | NO_MACHINE). 응답의 resolved 에 쓰인 기구가 나옴"),
            "location" to S.anyObj("기구 이름을 찾을 장소: {id} 또는 {name}. 생략하면 현재 장소"),
            "onConflict" to onConflictS, "resolutions" to resolutionsS, "note" to noteS,
        ),
        output = writeOut,
        run = run@{ ctx, a ->
            val exId = a.str("exerciseId")
            val exName = a.str("exerciseName", max = 60)
            if ((exId == null) == (exName == null)) validation("exactly one of exerciseId or exerciseName is required", "exerciseId")
            exId?.let { com.fitlog.core.Ids.parse(it, "exerciseId") }
            val at = a.str("measuredAt") ?: Times.format(Times.now())
            Times.parse(at, "measuredAt")
            val reps = a.int("reps", 1, 10)
            val method = a.enum("method", listOf("TESTED", "CALCULATED")) ?: if (reps != null) "CALCULATED" else "TESTED"
            val w = a.num("weightKg")
            val src = a.num("sourceWeightKg")
            if (method == "TESTED" && w == null) validation("weightKg is required for TESTED", "weightKg")
            if (method == "CALCULATED" && (reps == null || src == null)) validation("reps and sourceWeightKg are required for CALCULATED", "reps")
            val rec = buildJsonObject {
                exId?.let { put("exerciseId", it) }
                exName?.let { put("exerciseName", it) }
                put("measuredAt", at)
                put("method", method)
                w?.let { put("weightKg", it) }
                if (method == "CALCULATED") { reps?.let { put("reps", it) }; src?.let { put("sourceWeightKg", it) } }
                a.str("note", max = 500)?.let { put("note", it) }
                a.obj("machine")?.let { put("machine", it) }
                a.obj("location")?.let { put("location", it) }
            }
            val out = importBundle(ctx, a, bundleOf(a, "oneRmMeasurements" to JsonArray(listOf(rec))))
            val batchId = (out.data["importBatchId"] as? JsonPrimitive)?.content?.let(UUID::fromString)
            if (out.code != "OK" || batchId == null) return@run out
            val tm = dbQuery {
                val ids = ImportItems.selectAll().where {
                    (ImportItems.batchId eq batchId) and (ImportItems.entity eq "one_rm_measurement") and (ImportItems.action eq "CREATED")
                }.map { it[ImportItems.entityId] }
                val exerciseIds = if (ids.isEmpty()) emptyList() else
                    OneRmMeasurements.selectAll().where { OneRmMeasurements.id inList ids }.map { it[OneRmMeasurements.exerciseId] }.distinct()
                exerciseIds.firstOrNull()?.let { tmSuggestions(ctx.userId, it, null) }
            }
            if (tm == null) return@run out
            val extra: Map<String, JsonElement> = mapOf(
                "tmSuggestions" to enc(tm),
                "tmNotice" to JsonPrimitive(TM_NOTICE),
            )
            ToolOutput(
                out.text + (if (tm.suggestions.isNotEmpty()) " TM 변경 제안 ${tm.suggestions.size}건이 있습니다. $TM_NOTICE" else ""),
                JsonObject(out.data + extra), out.code,
            )
        },
    ),
    Tool(
        name = "get_strength_summary", title = "근력 요약",
        description = "3대 운동(스쿼트·벤치프레스·데드리프트)의 현재 1RM과 출처(MEASURED 실측·CALCULATED 환산·ESTIMATED 기록 추정), 신뢰도(confidence)·값의 나이(ageDays)·최근 추정(recentEstimateKg)·최고 기록(bestEverKg)·오래된 값 경고(staleWarning STALE_ONE_RM), 합계, 체중 배수를 조회합니다(REST /v1/me/strength-summary와 같음). / Get current 1RM per big-3 lift with source, total and bodyweight multiple.",
        write = false, input = S.obj(),
        output = S.obj("summary" to S.anyObj("lifts[](key, exerciseId, oneRmKg, source, measuredAt, ageDays, confidence HIGH|MEDIUM|LOW, recentEstimateKg, bestEverKg, basis, staleWarning), totalKg, totalIncludesEstimate, bodyweightKg, bodyweightMultiple"), required = listOf("summary")),
        run = { ctx, _ ->
            val s = dbQuery { strengthSummary(ctx.userId) }
            ToolOutput(
                "3대 합계 " + (s.totalKg?.let { "${it}kg" + (if (s.totalIncludesEstimate) "(추정 포함)" else "") } ?: "미정(값이 없는 종목이 있음)") +
                    (s.bodyweightMultiple?.let { ", 체중의 ${it}배" } ?: ""),
                JsonObject(mapOf("summary" to enc(s))),
            )
        },
    ),
)
