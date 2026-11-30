package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.core.Ids
import com.fitlog.core.dbQuery
import com.fitlog.recommend.accessoryRecommendations
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.encodeToJsonElement

private val idS = S.str("UUID", format = "uuid")

/** v1.1 분석 읽기 도구 (contracts/v1.1/analysis.md 4절) */
internal val ANALYSIS_TOOLS: List<Tool> = listOf(
    Tool(
        name = "recommend_accessories", title = "보조운동 추천",
        description = "최근 7일 부위별 세트 수가 주간 목표에 모자란 근육의 보조운동을 추천합니다(REST /v1/recommendations/accessories와 같음). 장소를 주면 그 장소 기구로 할 수 있는 종목만, 프로그램 인스턴스를 주면 이미 정의에 있는 종목은 뺍니다. / Recommend accessory exercises for muscles below the weekly set target, optionally filtered by gym location equipment and excluding exercises already in a program instance.",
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
                else "보조운동 ${rec.items.size}개: " + rec.items.joinToString(", ") { "${it.nameKo}(${it.reason})" },
                JsonObject(mapOf("items" to AppJson.encodeToJsonElement(rec.items), "count" to JsonPrimitive(rec.items.size))),
            )
        },
    ),
)
