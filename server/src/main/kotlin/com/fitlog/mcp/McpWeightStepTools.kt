package com.fitlog.mcp

import com.fitlog.account.parseWeightStepProfile
import com.fitlog.account.patchExerciseWeightSteps
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.validation
import com.fitlog.engine.WeightStepProfile
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

private val stepNum = S.num(min = 0.0, max = 1000.0)

private val profileS = S.obj(
    "unit" to S.str("아래 숫자들의 단위. 비우면 그 종목 표시 단위(set_exercise_units)", enum = listOf("KG", "LB")),
    "mode" to S.str("STEP=일정 간격(step) / SEGMENTS=구간별 간격(segments) / LIST=가능한 무게 목록(values, 덤벨 등)", enum = listOf("STEP", "SEGMENTS", "LIST")),
    "step" to S.num("STEP: 증량 단위(>0)", min = 0.0, max = 1000.0),
    "min" to S.num("가장 가벼운 값(STEP·SEGMENTS, 선택)", min = 0.0, max = 1000.0),
    "max" to S.num("가장 무거운 값(선택)", min = 0.0, max = 1000.0),
    "segments" to S.arr(S.obj("from" to stepNum, "to" to stepNum, "step" to stepNum, required = listOf("from", "to", "step")), "SEGMENTS: 1~10개, 오름차순·겹침 없음. 예 [{from:15,to:50,step:5},{from:60,to:170,step:10}]"),
    "values" to S.arr(stepNum, "LIST: 가능한 무게 1~60개. 예 [10,12,14,16]"),
    required = listOf("mode"),
    desc = "종목의 실제 선택 가능 무게. 숫자는 0~1000, 소수 둘째 자리까지",
)

/** 종목별 중량 단계 도구(contracts/v1.2/prescription-guard.md 1-3) */
internal val WEIGHT_STEP_TOOLS: List<Tool> = listOf(
    Tool(
        name = "set_exercise_weight_steps", title = "종목별 중량 단계",
        description = "기구마다 실제로 고를 수 있는 무게(핀 머신 5kg 단위, 구간별 단위, 덤벨 목록)를 종목별로 지정합니다. 처방은 이 값 중 계산값 이하로 내립니다(안전 쪽). 값이 null 이면 그 종목 프로필 삭제(기본 반올림으로 복귀). 병합(merge-patch): 적지 않은 종목은 그대로. 보이는 종목(기본·내 종목)만 가능하고 기록된 무게는 바뀌지 않습니다. 사용자가 기구의 무게 단계를 말했을 때(예: 라잉 레그컬 15~50은 5kg, 60~170은 10kg) 쓰세요. 응답에 종목별 앞 10개 값 미리보기가 있으니 사용자에게 확인하세요. / Set per-exercise selectable weights (pin machine 5 kg steps, segmented steps, dumbbell list). Prescriptions are floored to the largest valid value at or below the computed weight. null deletes a profile. Merge-patch; only visible exercises. Response shows the first 10 valid values per exercise (in each profile's unit).",
        write = true,
        input = S.obj(
            "steps" to S.map(profileS, "종목 id → 프로필 또는 null(삭제)"),
            required = listOf("steps"),
        ),
        output = S.obj(
            "changed" to S.map(
                S.obj(
                    "profile" to S.anyObj("저장된 프로필(삭제면 없음)"), "unit" to S.str(), "preview" to S.arr(S.num(), "앞 10개 유효 값(프로필 단위)"),
                    "deleted" to S.bool(),
                ),
                "바뀐 종목별 결과",
            ),
            "exerciseWeightSteps" to S.map(S.anyObj(), "변경 뒤 전체 프로필"),
            "message" to S.str(), required = listOf("changed"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val steps = a.obj("steps", required = true)!!
            if (steps.isEmpty()) validation("steps must not be empty", "steps")
            if (steps.size > 200) validation("steps must have at most 200 entries", "steps")
            val patch = linkedMapOf<UUID, WeightStepProfile?>()
            steps.forEach { (k, v) ->
                val id = Ids.parse(k, "steps.$k")
                patch[id] = if (v is JsonNull) null else parseWeightStepProfile(v, "steps.$k")
            }
            val (merged, names) = dbQuery {
                lockUser(ctx.userId)
                val rows = Exercises.selectAll().where {
                    (Exercises.id inList patch.keys.toList()) and Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq ctx.userId))
                }.associate { it[Exercises.id] to it[Exercises.nameKo] }
                patch.keys.firstOrNull { it !in rows }?.let { validation("unknown exercise (must be a built-in or your own exercise)", "steps.$it") }
                patchExerciseWeightSteps(ctx.userId, patch.mapKeys { it.key.toString() }) to rows
            }
            val changed = buildJsonObject {
                for (id in patch.keys) {
                    val p = merged[id.toString()]
                    put(id.toString(), buildJsonObject {
                        if (p == null) put("deleted", true) else {
                            put("profile", com.fitlog.core.AppJson.encodeToJsonElement(WeightStepProfile.serializer(), p))
                            put("unit", p.unit ?: "KG")
                            put("preview", JsonArray(p.previewValues(10).map { JsonPrimitive(it) }))
                        }
                    })
                }
            }
            val text = patch.keys.joinToString("\n") { id ->
                val p = merged[id.toString()]
                val name = names[id] ?: id.toString()
                if (p == null) "$name: 중량 단계 삭제" else "$name: ${p.previewValues(10).joinToString(" · ") { fmt(it) }} ${(p.unit ?: "KG").lowercase()} …"
            }
            ToolOutput(
                "종목 중량 단계를 저장했습니다.\n$text",
                buildJsonObject {
                    put("changed", changed)
                    put("exerciseWeightSteps", buildJsonObject {
                        merged.toSortedMap().forEach { (k, v) -> put(k, com.fitlog.core.AppJson.encodeToJsonElement(WeightStepProfile.serializer(), v)) }
                    })
                    put("message", "종목 중량 단계를 저장했습니다. 이후 프로그램 처방 무게는 이 값 중 계산값 이하로 내려집니다.")
                },
            )
        },
    ),
)

private fun fmt(x: Double): String = if (x == Math.rint(x)) x.toLong().toString() else x.toString()
