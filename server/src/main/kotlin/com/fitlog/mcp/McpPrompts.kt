package com.fitlog.mcp

import com.fitlog.ai.AVOID_PARTS
import com.fitlog.ai.PROMPT_GOALS
import com.fitlog.ai.PROMPT_LEVELS
import com.fitlog.ai.PromptInclude
import com.fitlog.ai.PromptSpec
import com.fitlog.ai.PromptTemplates
import com.fitlog.ai.buildProgramPrompt
import com.fitlog.ai.flat
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// MCP prompts 기능(contracts/v1.2/ai-program-prompt.md 3절). 문구는 REST 와 같은 ai/ProgramPrompt 가 조립한다.
// MCP 모드 문구는 내 데이터를 넣지 않는다(AI 가 도구로 읽는다).

internal const val PROMPT_MAKE_PROGRAM = "make_program"
/** trace 의 tool 칸 */
internal const val PROMPT_TRACE_NAME = "prompt:make_program"

private const val PROMPT_DESCRIPTION =
    "목표·주당 횟수·기간·피할 곳을 받아 Fitlog에 맞는 프로그램을 설계하고, 검증·미리보기 후 동의를 받아 저장하는 순서를 안내합니다. / " +
        "Design a program for Fitlog: validate, preview, confirm, then save."

private fun argument(name: String, description: String): JsonObject = buildJsonObject {
    put("name", name)
    put("description", description)
    put("required", false)
}

internal val PROMPTS_LIST: JsonArray = buildJsonArray {
    add(buildJsonObject {
        put("name", PROMPT_MAKE_PROGRAM)
        put("title", "운동 프로그램 만들기")
        put("description", PROMPT_DESCRIPTION)
        put("arguments", buildJsonArray {
            add(argument("goal", "근력|근비대|둘 다|체력 또는 STRENGTH|HYPERTROPHY|BOTH|GENERAL, 기본 근력"))
            add(argument("days_per_week", "1~7, 기본 3"))
            add(argument("weeks", "0=반복, 1~52"))
            add(argument("minutes", "한 번에 걸리는 시간(분), 20~180"))
            add(argument("level", "입문|초급|중급|상급"))
            add(argument("avoid", "피할 부위·통증, 자유 입력"))
            add(argument("note", "추가 요청"))
        })
    })
}

internal fun promptsListResult(): JsonObject = buildJsonObject { put("prompts", PROMPTS_LIST) }

/** 인자는 문자열이 사양이지만 숫자·불리언도 받아 준다. 객체·배열·null 은 없는 것으로 */
private fun JsonObject?.arg(key: String): String? =
    (this?.get(key) as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.takeIf { it.isNotEmpty() }

private fun parseGoal(raw: String?): String {
    val s = raw?.lowercase()?.replace(Regex("[\\s·_/,+&]+"), "") ?: return "STRENGTH"
    PROMPT_GOALS.firstOrNull { it.lowercase() == s }?.let { return it }
    return when {
        s.startsWith("근비대") || s.startsWith("근육") || s == "hypertrophy" -> if ("근력" in s) "BOTH" else "HYPERTROPHY"
        s.startsWith("근력") -> if ("근비대" in s || "근육" in s) "BOTH" else "STRENGTH"
        s.startsWith("둘다") || s.startsWith("both") || s.startsWith("모두") -> "BOTH"
        s.startsWith("체력") || s.startsWith("건강") || s.startsWith("general") || s.startsWith("fitness") || s.startsWith("health") -> "GENERAL"
        s.startsWith("strength") -> "STRENGTH"
        else -> "STRENGTH"
    }
}

private fun parseLevel(raw: String?): String? {
    val s = raw?.lowercase()?.replace(Regex("[\\s_]+"), "") ?: return null
    PROMPT_LEVELS.firstOrNull { it.lowercase() == s }?.let { return it }
    return when {
        s.startsWith("입문") || s.startsWith("초보") || s.startsWith("beginner") -> "BEGINNER"
        s.startsWith("초급") || s.startsWith("novice") -> "NOVICE"
        s.startsWith("중급") || s.startsWith("intermediate") -> "INTERMEDIATE"
        s.startsWith("상급") || s.startsWith("고급") || s.startsWith("advanced") -> "ADVANCED"
        else -> null
    }
}

private val AVOID_WORDS: Map<String, String> = mapOf(
    "허리" to "LOWER_BACK", "어깨" to "SHOULDER", "무릎" to "KNEE", "손목" to "WRIST", "팔꿈치" to "ELBOW",
    "고관절" to "HIP", "목" to "NECK", "발목" to "ANKLE",
    "back" to "LOWER_BACK", "lowerback" to "LOWER_BACK", "shoulder" to "SHOULDER", "knee" to "KNEE", "wrist" to "WRIST",
    "elbow" to "ELBOW", "hip" to "HIP", "neck" to "NECK", "ankle" to "ANKLE",
)
private val AVOID_SUFFIXES = listOf("통증", "부위", "쪽", "이", "가", "은", "는", "을", "를", "도", "의")

/** 쉼표·공백 등으로 나눠 아는 부위만 코드로. 모르는 말은 무시(원문은 avoidNote 로 따로 간다) */
internal fun parseAvoid(raw: String?): List<String> {
    if (raw == null) return emptyList()
    val out = LinkedHashSet<String>()
    for (tok in raw.lowercase().split(Regex("[,，、/·+&;\\s]+")).filter { it.isNotEmpty() }) {
        val code = AVOID_WORDS[tok]
            ?: AVOID_SUFFIXES.firstOrNull { tok.length > it.length && tok.endsWith(it) && AVOID_WORDS.containsKey(tok.removeSuffix(it)) }
                ?.let { AVOID_WORDS[tok.removeSuffix(it)] }
        if (code != null) out += code
    }
    return out.filter { it in AVOID_PARTS }
}

/** prompts/get 인자 → 입력. 범위 밖 숫자는 기본값(days 3, 나머지는 없음) */
internal fun promptSpecFromArgs(args: JsonObject?): PromptSpec {
    val avoidRaw = args.arg("avoid")
    return PromptSpec(
        mode = "MCP",
        goal = parseGoal(args.arg("goal")),
        daysPerWeek = args.arg("days_per_week")?.toDoubleOrNull()?.toInt()?.takeIf { it in 1..7 } ?: 3,
        weeks = args.arg("weeks")?.toDoubleOrNull()?.toInt()?.takeIf { it in 0..52 },
        minutes = args.arg("minutes")?.toDoubleOrNull()?.toInt()?.takeIf { it in 20..180 },
        level = parseLevel(args.arg("level")),
        avoid = parseAvoid(avoidRaw).take(8),
        avoidNote = avoidRaw.flat()?.take(300),
        note = args.arg("note").flat()?.take(500),
        include = PromptInclude(oneRm = false, gym = false, programs = false),
        locationId = null,
    )
}

/** prompts/get 결과. 없는 name 이면 null(호출자가 -32602) */
internal fun promptGetResult(name: String, args: JsonObject?, publicBaseUrl: String): JsonObject? {
    if (name != PROMPT_MAKE_PROGRAM) return null
    val text = buildProgramPrompt(PromptTemplates.default, promptSpecFromArgs(args), null, publicBaseUrl, "", "").text
    return buildJsonObject {
        put("description", PROMPT_DESCRIPTION)
        put("messages", buildJsonArray {
            add(buildJsonObject {
                put("role", "user")
                put("content", buildJsonObject { put("type", "text"); put("text", text) })
            })
        })
    }
}
