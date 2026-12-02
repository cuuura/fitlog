package com.fitlog.mcp

import com.fitlog.core.UserSettingsTable
import com.fitlog.core.validation
import com.fitlog.engine.EngineSettings
import com.fitlog.engine.Needs
import com.fitlog.engine.PlannedExercise
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.startPercentInfo
import com.fitlog.engine.Load
import com.fitlog.engine.WeightUnits
import com.fitlog.program.instance.InstanceCtx
import com.fitlog.program.instance.convertOneRm
import com.fitlog.program.instance.engineSettings
import com.fitlog.program.instance.loadInstanceRow
import com.fitlog.records.currentOneRm
import com.fitlog.records.roundSuggestion
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import org.slf4j.LoggerFactory
import java.math.BigDecimal
import java.math.RoundingMode
import java.util.UUID
import kotlin.math.abs

/*
 * contracts/v1.2/prescription-guard.md 2·3절. MCP 쓰기 도구(start_program·adjust_program_instance·edit_program_instance)만의 차단.
 * 저장 직후 같은 트랜잭션 안에서 다음 3회차를 만들어 검사하고, 막아야 하면 [ToolBlocked] 를 던져 트랜잭션을 되돌린다.
 * REST·앱·import_bundle 은 이 검사를 거치지 않는다(경고만).
 */

private val log = LoggerFactory.getLogger("com.fitlog.mcp.PrescriptionGuard")

const val CODE_TOO_HEAVY = "WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY"
const val CODE_CONFLICT = "CONFLICTING_WEIGHT_INPUT"

/** 신뢰할 수 있는 1RM 출처. INFERRED(3대 비율 유추)는 차단하지 않고 경고만 한다 */
private val TRUSTED_SOURCES = setOf("MEASURED", "CALCULATED", "ESTIMATED")

/** oneRm 과 tm/working 이 같은 키에서 이 비율 넘게 다르면 충돌 */
private const val CONFLICT_RATIO = 0.05

private const val GUARD_SESSIONS = 3
private const val MAX_VIOLATIONS = 30

/** 도구가 막혔을 때(isError 결과 + structuredContent). 던지면 감싼 dbQuery 트랜잭션이 되돌려진다 */
internal class ToolBlocked(val text: String, val data: JsonObject, val resultCode: String) : RuntimeException(text)

/** 입력 `override: {reason}`(1~200자). 없으면 null */
internal fun Args.overrideReason(): String? {
    val o = obj("override") ?: return null
    val p = o["reason"] as? JsonPrimitive
    val reason = p?.takeIf { it.isString }?.content?.trim()
    if (reason.isNullOrEmpty() || reason.length > 200) validation("override.reason must be a string of 1 to 200 characters", "override.reason")
    return reason
}

internal val overrideS = S.obj(
    "reason" to S.str("차단을 넘기는 이유(1~200자). 사용자가 명시적으로 원할 때만"),
    required = listOf("reason"),
    desc = "사용자가 명시적으로 원할 때만 쓰세요. 서버가 막은 처방(1RM 초과·입력 충돌)을 그대로 저장합니다. 쓰면 사용자에게 그 사실을 말하세요 / Use only when the user explicitly wants it; tell the user",
)

/** 이번 호출에서 사용자가 넘긴 값 */
internal class GivenWeights(
    val oneRm: Map<String, Double> = emptyMap(),
    val tm: Map<String, Double> = emptyMap(),
    val working: Map<String, Double> = emptyMap(),
    val e1rm: Map<String, Double> = emptyMap(),
)

internal fun GivenWeights.hasWeights() = oneRm.isNotEmpty() || tm.isNotEmpty() || working.isNotEmpty() || e1rm.isNotEmpty()

internal data class Quad<A, B, C, D>(val a: A, val b: B, val c: C, val d: D)

private fun r2(d: Double): Double = BigDecimal.valueOf(d).setScale(2, RoundingMode.HALF_UP).toDouble()

/** 종목 표시 단위가 LB 인 종목 id 집합(user_settings.exercise_units) */
internal fun Transaction.lbExerciseIds(uid: UUID): Set<String> =
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.exerciseUnits)?.let { com.fitlog.account.parseExerciseUnits(it) }.orEmpty()
        .filterValues { it == "LB" }.keys

/** 표시 무게: LB 면 kg / 0.45359237 을 소수 첫째 자리로 */
internal fun displayWeightOf(kg: Double, lb: Boolean): Pair<Double, String> =
    if (lb) BigDecimal.valueOf(WeightUnits.toLb(kg)).setScale(1, RoundingMode.HALF_UP).toDouble() to "LB" else kg to "KG"

/** get_plan 응답(PlannedWorkout 배열 JSON)의 세트마다 displayWeight·displayUnit 을 덧붙인다 */
internal fun withDisplayWeights(plan: JsonElement, lbIds: Set<String>): JsonElement {
    if (plan !is JsonArray) return plan
    return JsonArray(plan.map { w ->
        if (w !is JsonObject) return@map w
        val exs = w["exercises"] as? JsonArray ?: return@map w
        JsonObject(w + ("exercises" to JsonArray(exs.map { e ->
            if (e !is JsonObject) return@map e
            val lb = (e["exerciseId"] as? JsonPrimitive)?.content in lbIds
            val sets = e["sets"] as? JsonArray ?: return@map e
            JsonObject(e + ("sets" to JsonArray(sets.map { s ->
                val kg = ((s as? JsonObject)?.get("targetWeightKg") as? JsonPrimitive)?.content?.toDoubleOrNull() ?: return@map s
                val (v, u) = displayWeightOf(kg, lb)
                JsonObject(s + mapOf("displayWeight" to JsonPrimitive(v), "displayUnit" to JsonPrimitive(u)))
            })))
        })))
    })
}

/** get_plan 응답의 machineOptions 에서 단계(weightSteps)를 뺀다(이름 위주로 짧게. 단계는 list_exercise_machines·list_locations) */
internal fun withoutMachineSteps(plan: JsonElement): JsonElement {
    if (plan !is JsonArray) return plan
    return JsonArray(plan.map { w ->
        if (w !is JsonObject) return@map w
        val exs = w["exercises"] as? JsonArray ?: return@map w
        JsonObject(w + ("exercises" to JsonArray(exs.map { e ->
            val opts = (e as? JsonObject)?.get("machineOptions") as? JsonArray ?: return@map e
            JsonObject(e + ("machineOptions" to JsonArray(opts.map { o -> if (o is JsonObject) JsonObject(o - "weightSteps") else o })))
        })))
    })
}

private fun exerciseIndexOf(setKey: String?): Int? =
    setKey?.substringBeforeLast('.', "")?.substringAfterLast('.', "")?.toIntOrNull()

/** 처방이 의존하는 상태 키와 종류. 첫 본세트의 하중이 WORKING·PERCENT_TM 일 때만 */
private fun controlling(def: ProgramDefinition, dayKey: String, e: PlannedExercise): Pair<String, Needs>? {
    val idx = exerciseIndexOf(e.sets.firstOrNull()?.plannedSetKey) ?: return null
    val de = def.days.firstOrNull { it.key == dayKey }?.exercises?.getOrNull(idx) ?: return null
    for (spec in de.sets) {
        if (spec.warmup || spec.drop) continue
        when (val l = spec.load) {
            is Load.Working -> return ProgramEngine.stateKey(def, de.lift, l.of) to Needs.WORKING
            is Load.PercentTm -> return ProgramEngine.stateKey(def, de.lift, l.of) to Needs.TM
            else -> {}
        }
    }
    return null
}

private fun pathOf(key: String, needs: Needs) = when (needs) {
    Needs.WORKING -> "/working/$key"
    Needs.TM -> "/tm/$key"
    Needs.E1RM -> "/e1rm/$key"
}

private fun needsField(needs: Needs) = when (needs) { Needs.WORKING -> "working"; Needs.TM -> "tm"; Needs.E1RM -> "e1rm" }

/**
 * 저장 직후(같은 트랜잭션) 검사. [overrideReason] 이 없고 막을 것이 있으면 [ToolBlocked] 를 던진다.
 * 있으면 막지 않고, 막았을 코드 목록을 돌려준다(응답 overridden.codes). 호출자는 lockUser 를 이미 했다.
 */
internal fun Transaction.checkPrescription(
    engine: ProgramCalculator, uid: UUID, instanceId: UUID, tool: String, given: GivenWeights, overrideReason: String?,
): List<String> {
    val row = loadInstanceRow(uid, instanceId) ?: return emptyList()
    val ctx = InstanceCtx(row)
    val def = ctx.definition
    val settings = engineSettings(uid, def)
    val codes = LinkedHashSet<String>()

    // 1) 입력 충돌: 같은 키가 oneRm 과 tm/working 에 모두 있고 5% 넘게 다르다
    val conflicts = ArrayList<JsonObject>()
    if (given.oneRm.isNotEmpty()) {
        val conv = convertOneRm(def, settings, given.oneRm, emptyMap(), emptyMap(), emptyMap())
        fun cmp(kind: String, explicit: Map<String, Double>, derived: Map<String, Double>) {
            for ((key, v) in explicit) {
                if (key !in given.oneRm) continue
                val from = derived[key] ?: continue
                if (from > 0 && abs(v - from) / from > CONFLICT_RATIO) conflicts += buildJsonObject {
                    put("liftKey", key); put("path", "/$kind/$key"); put("given", v); put("fromOneRm", from)
                }
            }
        }
        cmp("tm", given.tm, conv.tm)
        cmp("working", given.working, conv.working)
    }
    if (conflicts.isNotEmpty()) codes += CODE_CONFLICT

    // 2) 다음 3회차에 신뢰 1RM 기준 너무 무거운 세트
    val violations = ArrayList<JsonObject>()
    val plan = mcpPlan(engine, uid, instanceId, GUARD_SESSIONS)
    val names = exerciseNames(plan.flatMap { it.exercises })
    val sources = HashMap<String, com.fitlog.records.CurrentOneRm?>()
    val lbIds = settings.lbExerciseIds
    plan.forEachIndexed { si, w ->
        for (e in w.exercises) {
            if (e.key.startsWith("acc:")) continue
            val exId = e.exerciseId ?: continue
            val setIdx = e.sets.indexOfFirst { it.tooHeavy == true }
            if (setIdx < 0) continue
            val cur = sources.getOrPut(exId) {
                runCatching { UUID.fromString(exId) }.getOrNull()?.let { currentOneRm(uid, it, settings.e1rmFormula) }
            } ?: continue
            // confidence LOW(오래된 값·유추)면 막지 않고 경고만(precision-stage3.md 2절)
            if (cur.source !in TRUSTED_SOURCES || cur.confidence == "LOW") continue
            if (violations.size >= MAX_VIOLATIONS) break
            val s = e.sets[setIdx]
            val ctl = controlling(def, w.dayKey, e)
            violations += buildJsonObject {
                put("liftKey", e.key)
                put("exercise", names[exId] ?: e.key)
                put("session", si + 1)
                put("setIndex", setIdx)
                if (ctl != null) put("path", pathOf(ctl.first, ctl.second))
                s.targetWeightKg?.let { put("weightKg", it) }
                put("reps", s.targetRepsMax ?: s.targetReps)
                put("oneRmKg", cur.oneRmKg)
                put("oneRmSource", cur.source)
                cur.ageDays?.let { put("oneRmAgeDays", it) }
                cur.confidence?.let { put("confidence", it) }
                s.maxKgForReps?.let { put("maxKgForReps", it) }
                if (ctl != null) {
                    val value = roundSuggestion(
                        cur.oneRmKg * startPercentInfo(def, ctl.first, ctl.second, settings.e1rmFormula).percent,
                        def, exId in lbIds, settings.minStepKg,
                        if (ctl.second == Needs.WORKING) settings.weightSteps[exId] else null,
                    )
                    putJsonObject("suggested") { put(needsField(ctl.second), value) }
                }
            }
        }
    }
    if (violations.isNotEmpty()) codes += CODE_TOO_HEAVY

    if (codes.isEmpty()) return emptyList()
    if (overrideReason != null) {
        log.info("mcp prescription guard overridden: user={} tool={} codes={} reason={}", uid, tool, codes.joinToString(","), overrideReason)
        return codes.toList()
    }
    if (conflicts.isNotEmpty()) {
        val msg = "oneRm 과 tm/working 이 같은 키에서 5% 넘게 달라 저장하지 않았습니다. 하나만 보내거나 값을 맞추세요. " +
            "/ oneRm and tm/working for the same key differ by more than 5%; nothing was saved."
        throw ToolBlocked(
            msg + conflicts.joinToString("") { "\n- ${str(it, "path")}: given ${str(it, "given")} vs from oneRm ${str(it, "fromOneRm")}" },
            buildJsonObject {
                put("error", CODE_CONFLICT)
                put("message", msg)
                put("violations", JsonArray(conflicts))
                put("howToFix", "같은 키는 oneRm 하나만 보내거나(서버가 tm/working 을 계산), fromOneRm 값에 맞추세요. 사용자가 일부러 원하면 override: {reason} 를 함께 보내세요. / Send only oneRm for the key (the server derives tm/working) or use the fromOneRm value; pass override: {reason} only if the user explicitly wants it.")
            },
            CODE_CONFLICT,
        )
    }
    val msg = "계획된 작업 무게가 현재 1RM 기준 그 횟수로 가능한 한계를 넘어 저장하지 않았습니다(다음 ${GUARD_SESSIONS}회차 검사). " +
        "/ The planned working weight exceeds what the user's current 1RM allows for those reps; nothing was saved."
    throw ToolBlocked(
        msg + violations.joinToString("") { v ->
            "\n- ${str(v, "exercise")} 회차${str(v, "session")} 세트${str(v, "setIndex")}: ${str(v, "weightKg")}kg×${str(v, "reps")} " +
                "(1RM ${str(v, "oneRmKg")}kg ${str(v, "oneRmSource")}, 최대 약 ${str(v, "maxKgForReps")}kg)" +
                (((v["suggested"]) as? JsonObject)?.let { " → 제안 $it" } ?: "")
        },
        buildJsonObject {
            put("error", CODE_TOO_HEAVY)
            put("message", msg)
            put("violations", JsonArray(violations))
            put("howToFix", "oneRm 으로 1RM 을 넘기거나 suggested 값을 쓰세요. 사용자가 일부러 원하면 override: {reason} 를 함께 보내세요. / Pass the 1RM as oneRm or use the suggested values; add override: {reason} only if the user explicitly wants this weight.")
        },
        CODE_TOO_HEAVY,
    )
}

private fun str(o: JsonObject, k: String): String = (o[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content.orEmpty()

/** 응답에 덧붙일 overridden */
internal fun overriddenJson(reason: String, codes: List<String>): JsonObject = buildJsonObject {
    put("reason", reason)
    put("codes", buildJsonArray { codes.forEach { add(JsonPrimitive(it)) } })
}

internal val overriddenS = S.obj(
    "reason" to S.str(), "codes" to S.arr(S.str(enum = listOf(CODE_TOO_HEAVY, CODE_CONFLICT))),
    required = listOf("reason", "codes"), desc = "override 로 차단을 넘겼을 때만. 넘긴 사유와 막았을 코드",
)

internal val basisS = S.arr(
    S.obj(
        "liftKey" to S.str(), "needs" to S.str(enum = listOf("TM", "WORKING", "E1RM")), "valueKg" to S.num("이번 호출에서 정해진 값(kg)"),
        "oneRmKg" to S.num(), "oneRmSource" to S.str("INPUT(이번 oneRm)", enum = listOf("INPUT", "MEASURED", "CALCULATED", "ESTIMATED", "INFERRED")),
        "percent" to S.num("1RM 대비 시작 비율"),
        "percentSource" to S.str(enum = listOf("LIFT_START_PERCENT", "PROGRAM_WORKING_PERCENT", "TM_PERCENT", "REPS_RIR", "CAPPED_TO_REPS_RIR", "E1RM")),
        "formula" to S.str(enum = listOf("EPLEY", "BRZYCKI", "LOMBARDI")), "reps" to S.int("역산에 쓴 횟수(범위면 윗값)"),
        "rir" to S.int(), "rirSource" to S.str(enum = listOf("SET", "LIFT", "PROGRAM", "DEFAULT")),
        "rawKg" to S.num("반올림 전 값"), "roundedKg" to S.num(), "rounding" to S.str(enum = listOf("NEAREST_PLATE", "LB_GRID", "STEP_PROFILE")),
        required = listOf("liftKey", "needs", "valueKg"),
    ),
    "이번 호출에서 값이 정해진 키별 계산 근거. 직접 넣은 값(tm·working)만 있는 키는 valueKg 만",
)

/**
 * contracts/v1.2/prescription-guard.md 3-2. 이번 호출로 값이 정해진 키마다 계산 근거.
 * 호출자는 이미 oneRm 변환·검증을 마쳤다(알 수 없는 키는 건너뛴다).
 */
internal fun Transaction.basisFor(uid: UUID, instanceId: UUID, given: GivenWeights): JsonArray {
    val row = loadInstanceRow(uid, instanceId) ?: return JsonArray(emptyList())
    val def = InstanceCtx(row).definition
    return basisFor(def, engineSettings(uid, def), given)
}

internal fun basisFor(def: ProgramDefinition, settings: EngineSettings, given: GivenWeights): JsonArray {
    val needs = ProgramEngine.requiredInputs(def)
    val e1rmKeys = ProgramEngine.requiredE1rm(def)
    val out = ArrayList<JsonObject>()
    val seen = HashSet<String>()
    val conv = convertOneRm(def, settings, given.oneRm, emptyMap(), emptyMap(), emptyMap())
    for ((key, kg) in given.oneRm) {
        val n = needs[key] ?: continue
        if (key in conv.errors) continue
        seen += key
        val lb = def.lifts[key]?.exercise?.id?.let { it in settings.lbExerciseIds } ?: false
        val explicit = when (n) { Needs.TM -> given.tm[key]; Needs.WORKING -> given.working[key]; Needs.E1RM -> given.e1rm[key] }
        out += buildJsonObject {
            put("liftKey", key)
            put("needs", n.name)
            when (n) {
                Needs.E1RM -> {
                    put("valueKg", explicit ?: given.e1rm[key] ?: kg)
                    put("oneRmKg", kg); put("oneRmSource", "INPUT")
                    put("percent", 1.0); put("percentSource", "E1RM")
                }
                else -> {
                    val info = startPercentInfo(def, key, n, settings.e1rmFormula)
                    val derived = (if (n == Needs.TM) conv.tm[key] else conv.working[key]) ?: 0.0
                    put("valueKg", explicit ?: derived)
                    put("oneRmKg", kg); put("oneRmSource", "INPUT")
                    put("percent", info.percent); put("percentSource", info.source.name)
                    if (info.reps != null && info.rir != null) {
                        put("formula", settings.e1rmFormula.name)
                        put("reps", info.reps); put("rir", info.rir)
                        info.rirSource?.let { put("rirSource", it.name) }
                    }
                    put("rawKg", r2(kg * info.percent))
                    put("roundedKg", derived)
                    val stepped = n == Needs.WORKING && def.lifts[key]?.exercise?.id?.let { it in settings.weightSteps } == true
                    put("rounding", if (stepped) "STEP_PROFILE" else if (lb) "LB_GRID" else "NEAREST_PLATE")
                }
            }
        }
    }
    fun direct(kind: Needs, m: Map<String, Double>) {
        for ((key, v) in m) {
            if (key in seen) continue
            out += buildJsonObject {
                put("liftKey", key); put("needs", kind.name); put("valueKg", v); put("percentSource", JsonNull)
            }
        }
    }
    direct(Needs.TM, given.tm)
    direct(Needs.WORKING, given.working)
    for ((key, v) in given.e1rm) {
        if (key in given.oneRm) continue
        out += buildJsonObject { put("liftKey", key); put("needs", "E1RM"); put("valueKg", v); put("percentSource", JsonNull) }
    }
    return JsonArray(out)
}
