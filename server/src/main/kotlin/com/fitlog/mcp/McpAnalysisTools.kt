package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.core.Ids
import com.fitlog.core.dbQuery
import com.fitlog.program.instance.computeFatigue
import com.fitlog.recommend.accessoryRecommendations
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.encodeToJsonElement

private val idS = S.str("UUID", format = "uuid")

/** v1.1 분석 읽기 도구 (contracts/v1.1/analysis.md 4절) */
internal val ANALYSIS_TOOLS: List<Tool> = listOf(
    Tool(
        name = "get_fatigue", title = "피로도·디로드 추천",
        description = "프로그램 인스턴스의 피로도 점수와 디로드 추천 여부를 조회합니다(REST /v1/program-instances/{id}/fatigue와 같음, 운동 전 컨디션 없이). 디로드 결정은 앱에서만 합니다. / Get the fatigue score and deload recommendation of a program instance (read-only; the deload decision is made in the app).",
        write = false,
        input = S.obj("instanceId" to idS, required = listOf("instanceId")),
        output = S.obj(
            "score" to S.int("0~100"), "level" to S.str("LOW | MODERATE | HIGH"), "recommendDeload" to S.bool(),
            "deloadPercent" to S.num("디로드 때 줄일 비율"),
            "reasons" to S.arr(S.obj("code" to S.str(), "text" to S.str(), required = listOf("code", "text"))),
            "suppressed" to S.bool("최근 7일 안에 디로드 결정을 했으면 true"),
            required = listOf("score", "level", "recommendDeload", "deloadPercent", "reasons", "suppressed"),
        ),
        run = { ctx, a ->
            val id = a.uuid("instanceId")
            val f = dbQuery { computeFatigue(ctx.userId, id, null) }
            ToolOutput(
                "피로도 ${f.score}점(${f.level})" +
                    (if (f.recommendDeload) ", 디로드 추천(${Math.round(f.deloadPercent * 100)}% 감량)" else "") +
                    (if (f.reasons.isNotEmpty()) ": " + f.reasons.joinToString(", ") { it.text } else ""),
                AppJson.encodeToJsonElement(f) as JsonObject,
            )
        },
    ),
    Tool(
        name = "recommend_accessories", title = "보조운동 추천",
        description = "최근 7일 부위별 세트 수가 주간 목표에 모자란 근육의 보조운동을 추천합니다(REST /v1/recommendations/accessories와 같음). 장소(생략하면 현재 장소)에 맞는 종목만 남기고 각 항목에 atLocation(MACHINE=이 헬스장에 기구 있음, EQUIPMENT=장비 있음)·machineNames 를 붙여 동점이면 먼저 보여줍니다, 프로그램 인스턴스를 주면 이미 정의에 있는 종목은 뺍니다. / Recommend accessory exercises for muscles below the weekly set target, optionally filtered by gym location equipment and excluding exercises already in a program instance.",
        write = false,
        input = S.obj(
            "instanceId" to S.str("프로그램 인스턴스 id(선택)", format = "uuid"),
            "locationId" to S.str("운동 장소 id(선택, 생략하면 설정의 현재 장소)", format = "uuid"),
            "limit" to S.int("기본 5, 최대 20", 1, 20),
        ),
        output = S.obj(
            "items" to S.arr(
                S.obj(
                    "exerciseId" to idS, "nameKo" to S.str(), "muscle" to S.str(), "reason" to S.str(),
                    "deficitSets" to S.num("목표 대비 부족 세트 수"), "relatedLift" to S.str("관련 본운동 키(있을 때)"),
                    "atLocation" to S.str("그 장소에서 가능한 정도. MACHINE=이 헬스장에 연결된 기구가 있음, EQUIPMENT=장비로 가능, 생략=모름", enum = listOf("MACHINE", "EQUIPMENT")),
                    "machineNames" to S.arr(S.str(), "그 장소에서 이 종목에 연결된 기구 이름(최대 3)"),
                    required = listOf("exerciseId", "nameKo", "muscle", "reason", "deficitSets"),
                ),
            ),
            "count" to S.int(),
            required = listOf("items", "count"),
        ),
        run = { ctx, a ->
            val instanceId = a.str("instanceId")?.let { Ids.parse(it, "instanceId") }
            val locationId = a.str("locationId")?.let { Ids.parse(it, "locationId") }
            val limit = a.int("limit", 1, 20)
            val rec = dbQuery { accessoryRecommendations(ctx.userId, instanceId, locationId, limit) }
            ToolOutput(
                if (rec.items.isEmpty()) "추천할 보조운동이 없습니다(주간 목표를 채웠거나 후보가 없음)."
                else "보조운동 ${rec.items.size}개: " + rec.items.joinToString(", ") {
                    "${it.nameKo}(${it.reason}" + when (it.atLocation) {
                        "MACHINE" -> ", 이 헬스장에 있음: ${it.machineNames.orEmpty().joinToString("·")})"
                        "EQUIPMENT" -> ", 이 헬스장 장비로 가능)"
                        else -> ")"
                    }
                },
                JsonObject(mapOf("items" to AppJson.encodeToJsonElement(rec.items), "count" to JsonPrimitive(rec.items.size))),
            )
        },
    ),
)
