package com.fitlog.mcp

import com.fitlog.core.AppJson
import com.fitlog.location.LocationCheck
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

/** contracts/v1.2/location-uses-bundle2-3.md 1-4: preview_program · validate_program · start_program 의 locationCheck */

internal val locationCheckS = S.obj(
    "locationId" to S.str(format = "uuid"), "locationName" to S.str(),
    "unavailable" to S.arr(
        S.obj(
            "liftKey" to S.str(), "exerciseId" to S.str(format = "uuid"), "exerciseName" to S.str(),
            "reason" to S.str("NO_EQUIPMENT(장비 목록이 전부인데 없음) | NOT_REGISTERED(장비 목록이 일부·모름이라 등록 안 됨, 확인 필요)", enum = listOf("NO_EQUIPMENT", "NOT_REGISTERED")),
            "missing" to S.arr(S.str(), "장소에 없는 기구 코드"),
            "alternatives" to S.arr(
                S.obj("exerciseId" to S.str(format = "uuid"), "name" to S.str(), "atLocation" to S.str(enum = listOf("MACHINE", "EQUIPMENT")), required = listOf("exerciseId", "name")),
                "같은 주동근·이 장소에서 가능한 종목(최대 3)",
            ),
            required = listOf("exerciseId", "exerciseName", "reason"),
        ),
        "장소 기구로는 할 수 없다고 확실한 종목만(모름은 넣지 않음)",
    ),
    required = listOf("locationId", "locationName", "unavailable"),
    desc = "장소 기준 못 하는 종목 점검. 장소가 없으면 생략. 사용자에게 알려 주세요",
)

internal fun locationCheckJson(c: LocationCheck): JsonElement = AppJson.encodeToJsonElement(LocationCheck.serializer(), c)

internal fun JsonObject.withLocationCheck(c: LocationCheck?): JsonObject =
    if (c == null) this else JsonObject(this + ("locationCheck" to locationCheckJson(c)))

/** 사람이 읽는 text 에 덧붙일 줄. 못 하는 종목이 없으면 빈 문자열 */
internal fun locationCheckText(c: LocationCheck?): String {
    if (c == null || c.unavailable.isEmpty()) return ""
    return "\n'${c.locationName}' 에 없을 수 있는 종목: " + c.unavailable.joinToString(", ") { u ->
        u.exerciseName + if (u.alternatives.isEmpty()) "" else "(대체: " + u.alternatives.joinToString("·") { it.name } + ")"
    }
}

/** start_program 은 막지 않고 warnings 에 더한다(다른 경고와 같은 모양) */
internal fun notAvailableHereWarnings(c: LocationCheck?): List<JsonObject> =
    c?.unavailable.orEmpty().map { u ->
        buildJsonObject {
            put("code", JsonPrimitive("NOT_AVAILABLE_HERE"))
            put("liftKey", JsonPrimitive(u.liftKey ?: u.exerciseId))
            put("exercise", JsonPrimitive(u.exerciseName))
            put(
                "message",
                JsonPrimitive(
                    "${u.exerciseName} 는 '${c!!.locationName}' 에 없을 수 있습니다(없는 기구: ${u.missing.joinToString(", ")})." +
                        if (u.alternatives.isEmpty()) "" else " 대체: " + u.alternatives.joinToString(", ") { it.name },
                ),
            )
        }
    }
