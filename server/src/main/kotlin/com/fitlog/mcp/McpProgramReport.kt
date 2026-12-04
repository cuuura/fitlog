package com.fitlog.mcp

import com.fitlog.core.Exercises
import com.fitlog.core.Times
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.PlannedSet
import com.fitlog.program.instance.Instance
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.PlannedWorkout
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.records.currentOneRm
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.select
import java.util.UUID

/*
 * contracts/v1.2/start-from-1rm.md 3절: start_program · adjust_program_instance · edit_program_instance 응답의
 * nextSession(다음 회차 1개의 세트별 처방)과 warnings(TOO_HEAVY · LOOKS_LIKE_ONE_RM). 경고는 막지 않는다.
 */

private const val LOOKS_LIKE_ONE_RM_RATIO = 0.97

internal class ProgramReport(val nextSession: JsonObject?, val warnings: List<JsonObject>, private val summary: String?) {
    /** 사람이 읽는 text 에 덧붙일 줄(세트별 처방 요약 + 경고). 없으면 빈 문자열 */
    fun text(): String = buildString {
        if (summary != null) append("\n").append(summary)
        if (warnings.isNotEmpty()) {
            append("\n경고:")
            warnings.forEach { append("\n- [").append(str(it, "code")).append("] ").append(str(it, "message")) }
        }
    }

    fun plusWarnings(extra: List<JsonObject>) = if (extra.isEmpty()) this else ProgramReport(nextSession, warnings + extra, summary)

    /** structured data 에 nextSession·warnings 를 더한다(없으면 키 자체를 넣지 않는다) */
    fun applyTo(data: JsonObject): JsonObject = JsonObject(
        data + buildMap<String, JsonElement> {
            nextSession?.let { put("nextSession", it) }
            if (warnings.isNotEmpty()) put("warnings", JsonArray(warnings))
        },
    )
}

private fun str(o: JsonObject, k: String) = (o[k] as? kotlinx.serialization.json.JsonPrimitive)?.content.orEmpty()

private fun fmt(d: Double): String = if (d == Math.floor(d) && !d.isInfinite()) d.toLong().toString() else d.toString().trimEnd('0').trimEnd('.')

/** 세트 하나의 짧은 표기: 75×6~8, 40×8(W), 맨몸×10, 60×5+(AMRAP), @RIR n */
internal fun setToken(s: PlannedSet): String = buildString {
    append(s.targetWeightKg?.let { fmt(it) } ?: "맨몸")
    append("×")
    if (s.targetDurationSec != null) {
        append(s.targetDurationSec).append("초")
        s.targetDurationMaxSec?.let { append("~").append(it).append("초") }
    } else {
        append(s.targetReps)
        s.targetRepsMax?.let { append("~").append(it) }
        if (s.isAmrap) append("+")
    }
    if (s.isWarmup) append("(W)")
    s.targetRir?.let { append("@RIR").append(it) }
}

/** 같은 표기가 이어지면 "65×8~10 ×2" 로 묶는다 */
internal fun setsSummary(sets: List<PlannedSet>): String {
    val out = ArrayList<String>()
    var i = 0
    while (i < sets.size) {
        val t = setToken(sets[i])
        var j = i + 1
        while (j < sets.size && setToken(sets[j]) == t) j++
        out += if (j - i > 1) "$t ×${j - i}" else t
        i = j
    }
    return out.joinToString(", ")
}

internal fun Transaction.exerciseNames(exercises: List<PlannedExercise>): Map<String, String> {
    val ids = exercises.mapNotNull { it.exerciseId }.mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }.distinct()
    if (ids.isEmpty()) return emptyMap()
    return Exercises.select(Exercises.id, Exercises.nameKo).where { Exercises.id inList ids }
        .associate { it[Exercises.id].toString() to it[Exercises.nameKo] }
}

private fun nextSessionJson(w: PlannedWorkout, names: Map<String, String>, lbIds: Set<String>): JsonObject =
    sessionJson(w.dayName, w.exercises, names, lbIds)

/** 회차 한 개의 세트별 처방 JSON(nextSession 모양). [wouldBlock] (종목 인덱스, 세트 인덱스) 가 true 면 세트에 wouldBlock 표시(preview_program) */
internal fun sessionJson(
    dayName: String, exercises: List<PlannedExercise>, names: Map<String, String>, lbIds: Set<String>,
    wouldBlock: (Int, Int) -> Boolean = { _, _ -> false },
): JsonObject = buildJsonObject {
    put("dayName", dayName)
    put("exercises", buildJsonArray {
        exercises.forEachIndexed { exIdx, e ->
            val lb = e.exerciseId in lbIds
            add(buildJsonObject {
                put("name", e.exerciseId?.let { names[it] } ?: e.key)
                e.machine?.let { m ->
                    put("machine", buildJsonObject { put("id", m.id); put("name", m.name); put("source", m.source) })
                }
                put("sets", buildJsonArray {
                    e.sets.forEachIndexed { setIdx, s ->
                        add(buildJsonObject {
                            s.targetWeightKg?.let {
                                put("weightKg", it)
                                val (v, u) = displayWeightOf(it, lb)
                                put("displayWeight", v); put("displayUnit", u)
                            }
                            s.rawWeightKg?.let { put("rawWeightKg", it) }
                            s.stepSource?.let { put("stepSource", it) }
                            s.stepLabel?.let { put("stepLabel", it) }
                            s.plateLoadout?.let { pl ->
                                put("plateLoadout", buildJsonObject {
                                    put("perSideKg", kotlinx.serialization.json.JsonArray(pl.perSideKg.map { kotlinx.serialization.json.JsonPrimitive(it) }))
                                    put("basis", pl.basis); put("emptyKg", pl.emptyKg)
                                })
                            }
                            s.stepWarning?.let { put("stepWarning", it) }
                            put("reps", s.targetReps)
                            s.targetRepsMax?.let { put("repsMax", it) }
                            if (s.isWarmup) put("warmup", true)
                            s.targetRir?.let { put("rir", it) }
                            if (s.tooHeavy == true) put("tooHeavy", true)
                            s.maxKgForReps?.let { put("maxKgForReps", it) }
                            if (wouldBlock(exIdx, setIdx)) put("wouldBlock", true)
                        })
                    }
                })
            })
        }
    })
}

/**
 * [inst] 는 방금 만들거나 바꾼 인스턴스(next 에 첫 회차, 세트에 tooHeavy 가 이미 붙어 있다).
 * [given] 은 이번 호출에서 사용자가 명시한 {"tm": {...}, "working": {...}} (oneRm 으로 채운 값은 넣지 않는다).
 */
internal fun Transaction.programReport(uid: UUID, inst: Instance, given: Map<String, Map<String, Double>>): ProgramReport {
    val next = inst.next
    val names = if (next != null) exerciseNames(next.exercises) else emptyMap()
    val warnings = ArrayList<JsonObject>()
    if (next != null) {
        next.exercises.forEach { e ->
            val heavy = e.sets.firstOrNull { it.tooHeavy == true } ?: return@forEach
            val name = e.exerciseId?.let { names[it] } ?: e.key
            warnings += buildJsonObject {
                put("code", "TOO_HEAVY")
                put("liftKey", e.key)
                put("exercise", name)
                put(
                    "message",
                    "$name ${setToken(heavy)} 는 현재 1RM 기준 너무 무겁습니다" +
                        (heavy.maxKgForReps?.let { " (이 횟수로는 약 ${fmt(it)}kg까지)" } ?: "") +
                        ". 시작 무게를 낮추거나 oneRm 으로 다시 넘기세요.",
                )
            }
        }
    }
    val row = loadInstanceRow(uid, inst.id)
    if (row != null && given.values.any { it.isNotEmpty() }) {
        val ctx = InstanceCtx(row)
        val formula = userFormula(uid)
        val now = Times.now()
        for ((kind, values) in given) for ((key, v) in values) {
            val exId = ctx.definition.lifts[key]?.exercise?.id?.let { runCatching { UUID.fromString(it) }.getOrNull() } ?: continue
            val oneRm = currentOneRm(uid, exId, formula, now)?.oneRmKg ?: continue
            if (v >= oneRm * LOOKS_LIKE_ONE_RM_RATIO) {
                val name = Exercises.select(Exercises.nameKo).where { Exercises.id eq exId }.firstOrNull()?.get(Exercises.nameKo) ?: key
                val label = if (kind == "tm") "TM" else "작업 무게"
                warnings += buildJsonObject {
                    put("code", "LOOKS_LIKE_ONE_RM")
                    put("liftKey", key)
                    put("exercise", name)
                    put(
                        "message",
                        "$name $label ${fmt(v)}kg 는 현재 1RM(${fmt(oneRm)}kg)의 97% 이상입니다. $kind 는 1RM 이 아닙니다" +
                            "(working 은 첫 본세트에 실제로 드는 무게, tm 은 1RM 의 약 90%). 1RM 이면 oneRm 으로 넘기세요.",
                    )
                }
            }
        }
    }
    val summary = next?.let { w ->
        buildString {
            append("다음 회차: ").append(w.dayName)
            w.exercises.forEach { e ->
                append("\n- ").append(e.exerciseId?.let { names[it] } ?: e.key)
                e.machine?.let { append(" [기구 ").append(it.name).append("]") }
                append(": ").append(setsSummary(e.sets))
            }
        }
    }
    return ProgramReport(next?.let { nextSessionJson(it, names, lbExerciseIds(uid)) }, warnings, summary)
}

internal val nextSessionS = S.obj(
    "dayName" to S.str("다음 회차의 날 이름"),
    "exercises" to S.arr(
        S.obj(
            "name" to S.str("종목 이름"),
            "machine" to S.obj(
                "id" to S.str(format = "uuid"), "name" to S.str(), "source" to S.str("LAST_USED | ONLY | FIRST", enum = listOf("LAST_USED", "ONLY", "FIRST")),
                required = listOf("id", "name", "source"), desc = "이 장소에서 쓸 기구(처방 단계는 이 기구 기준). 연결 기구가 없으면 생략",
            ),
            "sets" to S.arr(
                S.obj(
                    "weightKg" to S.num("목표 무게(kg). 맨몸이면 생략"),
                    "displayWeight" to S.num("그 종목 표시 단위의 무게(LB 종목은 lb, 소수 첫째 자리). 사용자에게 말할 때는 이 값과 displayUnit 을 쓰세요"),
                    "displayUnit" to S.str(enum = listOf("KG", "LB")), "reps" to S.int("목표 횟수(범위면 아래 끝)"),
                    "repsMax" to S.int("범위 위 끝(6~8회의 8)"), "warmup" to S.bool("워밍업이면 true"),
                    "rir" to S.int("목표 여유 횟수(정의에 있을 때만)"),
                    "tooHeavy" to S.bool("현재 1RM 기준 이 횟수로는 너무 무거우면 true"),
                    "maxKgForReps" to S.num("tooHeavy 일 때 그 횟수로 가능한 최대 추정 무게(kg)"),
                    "rawWeightKg" to S.num("종목 중량 단계로 내림하기 전 값(kg). 단계 때문에 바뀐 세트만"),
                    "stepSource" to S.str("단계 출처(rawWeightKg 가 있을 때)", enum = listOf("LOCATION_MACHINE", "EXERCISE", "LOCATION_DUMBBELLS", "LOCATION_PLATES")),
                    "plateLoadout" to S.obj(
                        "perSideKg" to S.arr(S.num("원판 한 장 kg")),
                        "basis" to S.str("TOTAL(빈 무게+양쪽 합계)|PER_SIDE(양쪽 원판 합계)|PER_ARM(한 팔 원판)", enum = listOf("TOTAL", "PER_SIDE", "PER_ARM")),
                        "emptyKg" to S.num("TOTAL 일 때 더해진 빈 무게(바벨·기구), 아니면 0"),
                        required = listOf("perSideKg", "basis", "emptyKg"),
                        desc = "이 무게를 만드는 실제 원판 조합(한쪽, 큰 것부터). 원판 장착 종목(stepSource LOCATION_PLATES)의 세트. weightKg 는 장소 원판으로 구성 가능한 값으로 이미 보정됨(보정 전 값은 rawWeightKg)",
                    ),
                    "stepWarning" to S.str("PLATES_UNKNOWN = 원판 장착 종목인데 장소에 원판이 미등록이라 구성 가능 여부를 확인 못 함(기본 반올림). 사용자에게 원판을 물어보세요", enum = listOf("PLATES_UNKNOWN")),
                    "stepLabel" to S.str("사람이 읽는 출처. 예 \"짐박스 강남 · 라잉 레그컬\". 사용자에게 보여 줄 때 쓰세요"),
                    required = listOf("reps"),
                ),
            ),
            required = listOf("name", "sets"),
        ),
    ),
    required = listOf("dayName", "exercises"),
    desc = "다음 회차 1개의 세트별 처방. 사용자에게 무게가 말이 되는지 확인해 주세요",
)

internal val warningsS = S.arr(
    S.obj(
        "code" to S.str(enum = listOf("TOO_HEAVY", "LOOKS_LIKE_ONE_RM", "NOT_AVAILABLE_HERE", "DUPLICATE_ACTIVE")),
        "liftKey" to S.str(), "exercise" to S.str(), "message" to S.str(),
        "instanceIds" to S.arr(S.str(), "DUPLICATE_ACTIVE 일 때 이미 진행 중인 같은 프로그램 인스턴스 id"),
        required = listOf("code", "liftKey", "exercise", "message"),
    ),
    "경고(저장은 막지 않음): TOO_HEAVY 현재 1RM 기준 너무 무거운 세트, LOOKS_LIKE_ONE_RM working/tm 값이 현재 1RM 의 97% 이상, NOT_AVAILABLE_HERE 지금 장소에 없을 수 있는 종목(start_program 에 locationId 를 주면 그 장소 기준), DUPLICATE_ACTIVE 같은 프로그램이 이미 진행 중(instanceIds)",
)

/** 스키마 [base] 의 properties 에 [extra] 를 더한 사본 */
internal fun withProps(base: JsonObject, vararg extra: Pair<String, JsonElement>): JsonObject {
    val props = base["properties"] as? JsonObject ?: JsonObject(emptyMap())
    return JsonObject(base + ("properties" to JsonObject(props + extra)))
}

/** start_program: 같은 프로그램의 다른 ACTIVE·PAUSED 인스턴스가 있으면 막지 않고 경고만 더한다(contracts/v1.2/instance-weekdays.md) */
internal fun duplicateActiveWarnings(others: List<String>): List<JsonObject> {
    if (others.isEmpty()) return emptyList()
    val ids = others.joinToString(", ")
    return listOf(
        buildJsonObject {
            put("code", kotlinx.serialization.json.JsonPrimitive("DUPLICATE_ACTIVE"))
            put("liftKey", kotlinx.serialization.json.JsonPrimitive(""))
            put("exercise", kotlinx.serialization.json.JsonPrimitive(""))
            put("instanceIds", JsonArray(others.map { kotlinx.serialization.json.JsonPrimitive(it) }))
            put(
                "message",
                kotlinx.serialization.json.JsonPrimitive(
                    "같은 프로그램이 이미 진행 중입니다(인스턴스: $ids). 사용자가 일부러 두 개를 돌리려는 게 아니면 사용자에게 물어보세요. " +
                        "MCP 의 edit_program_instance 는 status 를 ACTIVE·PAUSED 로만 바꿀 수 있어 끝낼(FINISHED) 수 없습니다: 일시정지(PAUSED)는 가능하지만 중복 표시는 남으니, 끝내려면 사용자에게 앱에서 이전 진행을 끝내 달라고 안내하세요. " +
                        "The same program is already running (instances: $ids). If the user did not mean to run it twice, ask them. " +
                        "edit_program_instance can only set status to ACTIVE or PAUSED (not FINISHED); pausing works but the duplicate flag remains, so ask the user to end the old instance in the app.",
                ),
            )
        },
    )
}
