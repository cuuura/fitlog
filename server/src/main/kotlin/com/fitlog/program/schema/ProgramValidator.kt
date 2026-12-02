package com.fitlog.program.schema

import com.fitlog.core.ApiException
import com.fitlog.core.ErrorCode
import com.fitlog.core.ErrorDetail
import com.fitlog.engine.ApplyAt
import com.fitlog.engine.CustomApplyAt
import com.fitlog.engine.CustomFailure
import com.fitlog.engine.CustomStep
import com.fitlog.engine.CustomSuccess
import com.fitlog.engine.CustomTarget
import com.fitlog.engine.FailureMethod
import com.fitlog.engine.FailureWhen
import com.fitlog.engine.SuccessMethod
import com.fitlog.engine.SuccessWhen
import com.fitlog.engine.Day
import com.fitlog.engine.Derive
import com.fitlog.engine.Needs
import com.fitlog.engine.OnEnd
import com.fitlog.engine.OnEndType
import com.fitlog.engine.Phase
import com.fitlog.engine.SlotSpec
import com.fitlog.engine.TotalReps
import com.fitlog.exercise.EXERCISE_TYPES
import com.fitlog.exercise.MUSCLES
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.DayExercise
import com.fitlog.engine.ExerciseRef
import com.fitlog.engine.Lift
import com.fitlog.engine.Load
import com.fitlog.engine.ProgramDefinition
import com.fitlog.engine.ProgramRules
import com.fitlog.engine.Rule
import com.fitlog.engine.SetSpec
import com.fitlog.engine.Stage
import com.fitlog.engine.TableRow
import com.fitlog.engine.WeeklyOverride
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** 종목 참조 풀기 결과 */
sealed interface ResolveResult {
    data class Found(val exerciseId: String) : ResolveResult
    data class Failed(val message: String) : ResolveResult
}

/** DB 조회를 검증기 밖에 두기 위한 함수. ref 는 id 또는 name 중 하나만 채워져 있다 */
typealias ExerciseResolver = (ExerciseRef) -> ResolveResult

sealed interface ValidationResult {
    data class Valid(val definition: ProgramDefinition) : ValidationResult
    data class Invalid(val errors: List<ErrorDetail>) : ValidationResult
}

/** 실패면 400 VALIDATION_FAILED(details = 에러 목록)로 던진다 */
fun ValidationResult.orThrow(): ProgramDefinition = when (this) {
    is ValidationResult.Valid -> definition
    is ValidationResult.Invalid ->
        throw ApiException(ErrorCode.VALIDATION_FAILED, "program definition is invalid", details = errors)
}

/**
 * program.schema.json 검증기(순수). 모든 에러를 모아서 돌려준다. 경로는 JSON 포인터.
 * 성공하면 이름 종목 참조가 id 로 풀린 [ProgramDefinition] 을 준다.
 */
object ProgramValidator {
    fun validate(json: JsonElement, resolver: ExerciseResolver): ValidationResult {
        val v = Run(resolver)
        val def = v.program(json)
        return if (v.errors.isEmpty() && def != null) ValidationResult.Valid(def)
        else ValidationResult.Invalid(v.errors.toList())
    }

    /** 이름 비교용: 모든 공백 제거 + 소문자 */
    fun normalizeName(s: String): String = s.filter { !it.isWhitespace() }.lowercase()
}

private val KEY_RE = Regex("^[a-z][a-z0-9_]{0,31}$")
private val DAY_KEY_RE = Regex("^[A-Za-z0-9_]{1,16}$")
private val UUID_RE = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
private val PROGRAM_CATEGORIES = listOf("BODYBUILDING", "POWERBUILDING", "POWERLIFTING", "GENERAL_STRENGTH", "BODYWEIGHT")
private val PROGRAM_LEVELS = listOf("BEGINNER", "INTERMEDIATE", "ADVANCED")
private val FAMILY_RE = Regex("^[a-z0-9-]{1,40}$")
private val ROUNDING = listOf(0.5, 1.0, 1.25, 2.5, 5.0)
private val WEEKDAYS = listOf("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")

private fun esc(k: String) = k.replace("~", "~0").replace("/", "~1")

private class SetInfo(val exPath: String, val lift: String, val index: Int, val amrap: Boolean, val load: Load, val warmup: Boolean, val drop: Boolean = false, val timed: Boolean = false, val total: Boolean = false)

private class Run(val resolver: ExerciseResolver) {
    val errors = mutableListOf<ErrorDetail>()
    var cycleWeeks: Int? = null
    var hasPhases = false
    var phaseMaxWeeks: Int? = null
    var liftKeys: Set<String> = emptySet()
    var liftTmFrom: Map<String, String?> = emptyMap()
    val setInfos = mutableListOf<SetInfo>()
    val dayKeys = mutableMapOf<String, Int>()

    fun err(path: String, msg: String) {
        errors += ErrorDetail(path, msg)
    }

    // ------------------------------------------------------------ 기본형

    fun obj(el: JsonElement?, path: String): JsonObject? {
        if (el is JsonObject) return el
        err(path, "must be an object")
        return null
    }

    fun checkKeys(o: JsonObject, path: String, allowed: Set<String>, required: Set<String>) {
        for (k in o.keys) if (k !in allowed) err("$path/${esc(k)}", "unknown property")
        for (k in required) if (k !in o) err(path, "missing required property '$k'")
    }

    fun str(o: JsonObject, key: String, path: String, min: Int = 0, max: Int = Int.MAX_VALUE, pattern: Regex? = null): String? {
        val el = o[key] ?: return null
        val p = "$path/$key"
        if (el !is JsonPrimitive || !el.isString) { err(p, "must be a string"); return null }
        val s = el.content
        if (s.length < min) { err(p, "must be at least $min characters"); return null }
        if (s.length > max) { err(p, "must be at most $max characters"); return null }
        if (pattern != null && !pattern.matches(s)) { err(p, "must match pattern ${pattern.pattern}"); return null }
        return s
    }

    fun bool(o: JsonObject, key: String, path: String): Boolean? {
        val el = o[key] ?: return null
        val p = el as? JsonPrimitive
        if (p == null || p.isString || p.content != "true" && p.content != "false") {
            err("$path/$key", "must be a boolean"); return null
        }
        return p.content == "true"
    }

    private fun numberOrNull(el: JsonElement?): Double? =
        (el as? JsonPrimitive)?.takeIf { !it.isString && it !is JsonNull }?.content?.toDoubleOrNull()
            ?.takeIf { !it.isNaN() && !it.isInfinite() }

    fun num(o: JsonObject, key: String, path: String, min: Double? = null, max: Double? = null, exclMin: Double? = null): Double? {
        val el = o[key] ?: return null
        val p = "$path/$key"
        val d = numberOrNull(el)
        if (d == null) { err(p, "must be a number"); return null }
        if (exclMin != null && d <= exclMin) { err(p, "must be greater than ${fmt(exclMin)}"); return null }
        if (min != null && d < min) { err(p, "must be at least ${fmt(min)}"); return null }
        if (max != null && d > max) { err(p, "must be at most ${fmt(max)}"); return null }
        return d
    }

    fun int(o: JsonObject, key: String, path: String, min: Int? = null, max: Int? = null): Int? {
        val el = o[key] ?: return null
        val p = "$path/$key"
        val d = numberOrNull(el)
        if (d == null || d != Math.floor(d) || d > Int.MAX_VALUE || d < Int.MIN_VALUE) {
            err(p, "must be an integer"); return null
        }
        val i = d.toInt()
        if (min != null && i < min) { err(p, "must be at least $min"); return null }
        if (max != null && i > max) { err(p, "must be at most $max"); return null }
        return i
    }

    fun enum(o: JsonObject, key: String, path: String, values: List<String>): String? {
        val el = o[key] ?: return null
        val s = (el as? JsonPrimitive)?.takeIf { it.isString }?.content
        if (s == null || s !in values) { err("$path/$key", "must be one of ${values.joinToString(", ")}"); return null }
        return s
    }

    fun arr(o: JsonObject, key: String, path: String, min: Int = 0, max: Int = Int.MAX_VALUE): JsonArray? {
        val el = o[key] ?: return null
        val p = "$path/$key"
        if (el !is JsonArray) { err(p, "must be an array"); return null }
        if (el.size < min) { err(p, "must have at least $min item(s)"); return null }
        if (el.size > max) { err(p, "must have at most $max item(s)"); return null }
        return el
    }

    private fun fmt(d: Double) = if (d == Math.floor(d)) d.toLong().toString() else d.toString()

    // ------------------------------------------------------------ 최상위

    fun program(json: JsonElement): ProgramDefinition? {
        val o = obj(json, "") ?: return null
        checkKeys(
            o, "",
            setOf("schemaVersion", "name", "description", "category", "level", "family", "variantLabel", "aka", "rules", "tmPercent", "workingPercent", "defaultRir", "roundingKg", "barKg", "cycleWeeks", "lifts", "progression", "days", "phases", "durationWeeks", "onEnd"),
            setOf("schemaVersion", "name", "lifts", "days"),
        )
        if ("schemaVersion" in o && numberOrNull(o["schemaVersion"]) != 1.0) err("/schemaVersion", "must be 1")
        val name = str(o, "name", "", 1, 80)
        val description = str(o, "description", "", 0, 2000)
        val category = enum(o, "category", "", PROGRAM_CATEGORIES)
        val level = enum(o, "level", "", PROGRAM_LEVELS)
        val family = str(o, "family", "", pattern = FAMILY_RE)
        val variantLabel = str(o, "variantLabel", "", 1, 30)
        if ("family" in o && "variantLabel" !in o) err("/variantLabel", "required when 'family' is present")
        val aka = aka(o)
        val rules = rules(o)
        val tmPercent = num(o, "tmPercent", "", exclMin = 0.0, max = 1.0)
        val workingPercent = num(o, "workingPercent", "", exclMin = 0.0, max = 1.0)
        val defaultRir = int(o, "defaultRir", "", 0, 5)
        val roundingKg = if ("roundingKg" in o) {
            val d = numberOrNull(o["roundingKg"])
            if (d == null || d !in ROUNDING) { err("/roundingKg", "must be one of 0.5, 1, 1.25, 2.5, 5"); null } else d
        } else null
        val barKg = num(o, "barKg", "", min = 0.0)
        cycleWeeks = int(o, "cycleWeeks", "", 1, 52)
        val durationWeeks = int(o, "durationWeeks", "", 1, 104)
        hasPhases = "phases" in o
        phaseMaxWeeks = ((o["phases"] as? JsonArray)?.mapNotNull { ((it as? JsonObject)?.get("weeks") as? JsonPrimitive)?.content?.toIntOrNull() })?.maxOrNull()
        if (hasPhases && "cycleWeeks" in o) err("/cycleWeeks", "cannot be used together with 'phases' (each phase has its own weeks)")
        if (hasPhases && "durationWeeks" in o) err("/durationWeeks", "cannot be used together with 'phases' (the phases' weeks decide the length)")

        // lifts 키 집합은 의미 검사용으로 먼저 모은다(형식이 틀린 키도 포함)
        val liftsEl = o["lifts"]
        if (liftsEl is JsonObject) liftKeys = liftsEl.keys.toSet()
        val lifts = lifts(o)
        liftTmFrom = lifts?.mapValues { it.value.tmFrom } ?: emptyMap()
        val progression = progression(o)
        val days = days(o)
        val phases = phases(o)
        val onEnd = onEnd(o, hasPhases || durationWeeks != null)
        crossChecks(progression)
        if (lifts != null) slotLadderTimedChecks(lifts, progression ?: emptyMap())
        if (errors.isEmpty() && lifts != null && days != null) deriveChecks(lifts, progression ?: emptyMap(), roundingKg, o, days)

        if (errors.isNotEmpty() || name == null || lifts == null || days == null) return null
        return ProgramDefinition(
            schemaVersion = 1,
            name = name,
            description = description,
            category = category,
            level = level,
            family = family,
            variantLabel = variantLabel,
            aka = aka,
            rules = rules,
            tmPercent = tmPercent ?: 0.9,
            workingPercent = workingPercent,
            defaultRir = defaultRir,
            roundingKg = roundingKg,
            barKg = barKg ?: 20.0,
            cycleWeeks = cycleWeeks,
            lifts = lifts,
            progression = progression ?: emptyMap(),
            days = days,
            phases = phases,
            durationWeeks = durationWeeks,
            onEnd = onEnd,
        )
    }

    // ------------------------------------------------------------ phases·onEnd (phases-rpe.md 1·2절)

    fun phases(top: JsonObject): List<Phase>? {
        val a = arr(top, "phases", "", 1, 12) ?: return null
        val seen = HashSet<String>()
        val out = a.mapIndexed { i, el -> phase(el, "/phases/$i", seen) }
        return if (out.all { it != null }) out.filterNotNull() else null
    }

    private fun phase(el: JsonElement, path: String, seen: MutableSet<String>): Phase? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("key", "name", "weeks", "days"), setOf("key", "name", "weeks", "days"))
        val key = str(o, "key", path, pattern = KEY_RE)
        if (key != null && !seen.add(key)) err("$path/key", "duplicate phase key '$key'")
        val name = str(o, "name", path, 1, 30)
        val weeks = int(o, "weeks", path, 1, 52)
        val days = arr(o, "days", path, 1, 14)?.mapIndexed { i, d ->
            val s = (d as? JsonPrimitive)?.takeIf { it.isString }?.content
            when {
                s == null -> { err("$path/days/$i", "must be a string"); null }
                s !in dayKeys -> { err("$path/days/$i", "'$s' is not a day key in days"); null }
                else -> s
            }
        }
        if (days != null && days.all { it != null }) {
            val ds = days.filterNotNull()
            if (ds.size != ds.toSet().size) err("$path/days", "must not repeat a day within a phase")
        }
        return if (key != null && name != null && weeks != null && days != null && days.all { it != null }) Phase(key, name, weeks, days.filterNotNull()) else null
    }

    private fun onEnd(top: JsonObject, hasEnd: Boolean): OnEnd? {
        val el = top["onEnd"] ?: return null
        val o = obj(el, "/onEnd") ?: return null
        checkKeys(o, "/onEnd", setOf("type", "programId", "carryTm"), setOf("type"))
        val type = enum(o, "type", "/onEnd", OnEndType.entries.map { it.name })?.let { OnEndType.valueOf(it) }
        val programId = str(o, "programId", "/onEnd")
        val carryTm = bool(o, "carryTm", "/onEnd")
        if (!hasEnd) err("/onEnd", "requires 'phases' or 'durationWeeks' (without them the program never ends)")
        if (type == OnEndType.NEXT_PROGRAM) {
            if (programId == null && "programId" !in o) err("/onEnd", "missing required property 'programId'")
            else if (programId != null && !UUID_RE.matches(programId)) err("/onEnd/programId", "must be a UUID")
        } else if (type != null) {
            if ("programId" in o) err("/onEnd/programId", "only allowed when type is NEXT_PROGRAM")
            if ("carryTm" in o) err("/onEnd/carryTm", "only allowed when type is NEXT_PROGRAM")
        }
        if (type == null || (programId != null && !UUID_RE.matches(programId)) || (type == OnEndType.NEXT_PROGRAM && programId == null)) return null
        return OnEnd(type, programId?.lowercase(), carryTm ?: true)
    }

    fun aka(o: JsonObject): List<String>? {
        val a = arr(o, "aka", "", 0, 5) ?: return null
        val out = mutableListOf<String>()
        a.forEachIndexed { i, el ->
            if (el !is JsonPrimitive || !el.isString) { err("/aka/$i", "must be a string"); return@forEachIndexed }
            if (el.content.length !in 1..40) { err("/aka/$i", "must be 1 to 40 characters"); return@forEachIndexed }
            out += el.content
        }
        return out
    }

    fun rules(o: JsonObject): ProgramRules? {
        val el = o["rules"] ?: return null
        val r = obj(el, "/rules") ?: return null
        checkKeys(r, "/rules", setOf("progress", "failure", "deload"), setOf("progress", "failure", "deload"))
        val progress = str(r, "progress", "/rules", 1, 120)
        val failure = str(r, "failure", "/rules", 1, 120)
        val deload = str(r, "deload", "/rules", 1, 120)
        if (progress == null || failure == null || deload == null) return null
        return ProgramRules(progress, failure, deload)
    }

    // ------------------------------------------------------------ lifts

    fun lifts(top: JsonObject): Map<String, Lift>? {
        val el = top["lifts"] ?: return null
        val m = obj(el, "/lifts") ?: return null
        if (m.isEmpty()) { err("/lifts", "must have at least 1 property"); return null }
        val out = linkedMapOf<String, Lift>()
        for ((k, v) in m) {
            val p = "/lifts/${esc(k)}"
            if (!KEY_RE.matches(k)) err(p, "key must match pattern ${KEY_RE.pattern}")
            lift(v, p)?.let { out[k] = it }
        }
        return out
    }

    fun lift(el: JsonElement, path: String): Lift? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("exercise", "tmFrom", "derive", "fromFirstSession", "slot", "ladder", "startPercent", "rir"), emptySet())
        if ("exercise" !in o && "slot" !in o && "ladder" !in o) err(path, "missing required property 'exercise'")
        if ("slot" in o && "ladder" in o) err(path, "'slot' and 'ladder' cannot be used together")
        val ex = o["exercise"]?.let { exerciseRef(it, "$path/exercise") }
        val tmFrom = str(o, "tmFrom", path)
        if (tmFrom != null && tmFrom !in liftKeys) err("$path/tmFrom", "'$tmFrom' is not a key in lifts")
        val derive = o["derive"]?.let { derive(it, "$path/derive") }
        val ffs = bool(o, "fromFirstSession", path)
        val startPercent = num(o, "startPercent", path, min = 0.3, max = 1.0)
        val rir = int(o, "rir", path, 0, 5)
        val slot = o["slot"]?.let { slot(it, "$path/slot") }
        val ladder = if ("ladder" in o) ladder(o, "$path/ladder") else null
        if ("slot" in o) {
            if ("tmFrom" in o) err("$path/tmFrom", "cannot be used together with 'slot'")
            if ("derive" in o) err("$path/derive", "cannot be used together with 'slot'")
            if ("fromFirstSession" in o) err("$path/fromFirstSession", "not needed with 'slot' (slot lifts always start from the first session)")
        }
        var exercise = ex
        if (ladder != null) {
            if (ex != null && ex.id !in ladder) err("$path/exercise", "must be one of the 'ladder' exercises")
            if ("exercise" !in o) exercise = ExerciseRef(id = ladder.first())
        }
        val exOk = if ("exercise" in o) ex != null else true
        val hasOne = "exercise" in o || "slot" in o || "ladder" in o
        val partsOk = (!o.containsKey("fromFirstSession") || ffs != null) && (!o.containsKey("derive") || derive != null) &&
            (!o.containsKey("slot") || slot != null) && (!o.containsKey("ladder") || ladder != null) && (!o.containsKey("startPercent") || startPercent != null) &&
            (!o.containsKey("rir") || rir != null)
        return if (hasOne && exOk && partsOk) Lift(exercise ?: ExerciseRef(), tmFrom, derive, ffs ?: false, slot, ladder, startPercent, rir) else null
    }

    fun slot(el: JsonElement, path: String): SlotSpec? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("label", "muscles", "type"), setOf("label", "muscles"))
        val label = str(o, "label", path, 1, 30)
        val before = errors.size
        fun names(key: String, allowed: Set<String>): List<String>? = arr(o, key, path, 1, 8)?.mapIndexed { i, e ->
            val v = (e as? JsonPrimitive)?.takeIf { it.isString }?.content
            if (v == null || v !in allowed) { err("$path/$key/$i", "must be one of ${allowed.joinToString(", ")}"); null } else v
        }?.filterNotNull()?.distinct()
        val muscles = names("muscles", MUSCLES)
        val type = if ("type" in o) names("type", EXERCISE_TYPES) else null
        return if (errors.size == before && label != null && muscles != null) SlotSpec(label, muscles, type) else null
    }

    /** 사다리: 종목 id(UUID) 또는 이름 문자열 2~8개를 종목 id 로 푼다 */
    fun ladder(top: JsonObject, path: String): List<String>? {
        val a = arr(top, "ladder", path.substringBeforeLast('/'), 2, 8) ?: return null
        val out = a.mapIndexed { i, e ->
            val v = (e as? JsonPrimitive)?.takeIf { it.isString }?.content
            if (v == null) { err("$path/$i", "must be a string (exercise id or name)"); return@mapIndexed null }
            val ref = if (UUID_RE.matches(v)) ExerciseRef(id = v.lowercase()) else ExerciseRef(name = v)
            when (val r = resolver(ref)) {
                is ResolveResult.Found -> r.exerciseId
                is ResolveResult.Failed -> { err("$path/$i", r.message); null }
            }
        }
        if (out.any { it == null }) return null
        val ids = out.filterNotNull()
        if (ids.size != ids.toSet().size) { err(path, "must not repeat an exercise"); return null }
        return ids
    }

    fun derive(el: JsonElement, path: String): Derive? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("from", "ratio"), setOf("from", "ratio"))
        val from = str(o, "from", path)
        if (from != null && from !in liftKeys) err("$path/from", "'$from' is not a key in lifts")
        val ratio = num(o, "ratio", path, 0.05, 2.0)
        return if (from != null && ratio != null) Derive(from, ratio) else null
    }

    fun exerciseRef(el: JsonElement, path: String): ExerciseRef? {
        val o = obj(el, path) ?: return null
        for (k in o.keys) if (k != "id" && k != "name") err("$path/${esc(k)}", "unknown property")
        val hasId = "id" in o
        val hasName = "name" in o
        if (hasId == hasName) {
            err(path, "exactly one of 'id' or 'name' is required")
            return null
        }
        val ref: ExerciseRef = if (hasId) {
            val id = str(o, "id", path) ?: return null
            if (!UUID_RE.matches(id)) { err("$path/id", "must be a UUID"); return null }
            ExerciseRef(id = id.lowercase())
        } else {
            val name = str(o, "name", path, min = 1) ?: return null
            ExerciseRef(name = name)
        }
        return when (val r = resolver(ref)) {
            is ResolveResult.Found -> ExerciseRef(id = r.exerciseId)
            is ResolveResult.Failed -> { err(path + if (hasId) "/id" else "/name", r.message); null }
        }
    }

    // ------------------------------------------------------------ progression

    fun progression(top: JsonObject): Map<String, Rule>? {
        val el = top["progression"] ?: return null
        val m = obj(el, "/progression") ?: return null
        val out = linkedMapOf<String, Rule>()
        for ((k, v) in m) {
            val p = "/progression/${esc(k)}"
            if (!KEY_RE.matches(k)) err(p, "key must match pattern ${KEY_RE.pattern}")
            else if (k !in liftKeys) err(p, "'$k' is not a key in lifts")
            rule(v, p)?.let { out[k] = it }
        }
        return out
    }

    private val ruleTypes = listOf("LINEAR", "AMRAP_TABLE", "CYCLE", "STAGES", "DOUBLE", "CUSTOM", "LADDER", "NONE")

    fun rule(el: JsonElement, path: String): Rule? {
        val o = obj(el, path) ?: return null
        if ("type" !in o) { err(path, "missing required property 'type'"); return null }
        val type = enum(o, "type", path, ruleTypes) ?: return null
        when (type) {
            "LINEAR" -> {
                checkKeys(o, path, setOf("type", "incrementKg", "failuresBeforeDeload", "deloadPercent", "incrementSec", "stepUp"), setOf("type", "incrementKg"))
                val inc = num(o, "incrementKg", path)
                val f = int(o, "failuresBeforeDeload", path, min = 1)
                val d = num(o, "deloadPercent", path, 0.0, 0.5)
                val sec = int(o, "incrementSec", path, 1, 300)
                val up = int(o, "stepUp", path, 1, 3)
                val ok = inc != null && (!o.containsKey("failuresBeforeDeload") || f != null) && (!o.containsKey("deloadPercent") || d != null) &&
                    (!o.containsKey("incrementSec") || sec != null) && (!o.containsKey("stepUp") || up != null)
                return if (ok) Rule.Linear(inc!!, f ?: 3, d ?: 0.1, sec ?: 5, up) else null
            }
            "AMRAP_TABLE" -> {
                checkKeys(o, path, setOf("type", "table", "applyAt", "failuresBeforeDeload", "deloadPercent"), setOf("type", "table"))
                val rows = arr(o, "table", path, min = 1)?.mapIndexed { i, r -> tableRow(r, "$path/table/$i") }
                val applyAt = enum(o, "applyAt", path, listOf("WEEK_END", "SESSION"))
                val f = int(o, "failuresBeforeDeload", path, min = 1)
                val d = num(o, "deloadPercent", path, 0.0, 0.5)
                val ok = rows != null && rows.all { it != null } && (!o.containsKey("applyAt") || applyAt != null) &&
                    (!o.containsKey("failuresBeforeDeload") || f != null) && (!o.containsKey("deloadPercent") || d != null)
                return if (ok) {
                    Rule.AmrapTable(rows!!.filterNotNull(), applyAt?.let { ApplyAt.valueOf(it) } ?: ApplyAt.WEEK_END, f ?: 2, d ?: 0.1)
                } else null
            }
            "DOUBLE" -> {
                checkKeys(o, path, setOf("type", "incrementKg", "failuresBeforeDeload", "deloadPercent", "incrementSec", "stepUp"), setOf("type", "incrementKg"))
                val inc = num(o, "incrementKg", path)
                val f = int(o, "failuresBeforeDeload", path, min = 1)
                val d = num(o, "deloadPercent", path, 0.0, 0.5)
                val sec = int(o, "incrementSec", path, 1, 300)
                val up = int(o, "stepUp", path, 1, 3)
                val ok = inc != null && (!o.containsKey("failuresBeforeDeload") || f != null) && (!o.containsKey("deloadPercent") || d != null) &&
                    (!o.containsKey("incrementSec") || sec != null) && (!o.containsKey("stepUp") || up != null)
                return if (ok) Rule.Double(inc!!, f ?: 3, d ?: 0.1, sec ?: 5, up) else null
            }
            "CYCLE" -> {
                checkKeys(o, path, setOf("type", "incrementKg", "deloadPercent"), setOf("type", "incrementKg"))
                val inc = num(o, "incrementKg", path)
                val d = num(o, "deloadPercent", path, 0.0, 0.5)
                return if (inc != null && (!o.containsKey("deloadPercent") || d != null)) Rule.Cycle(inc, d ?: 0.1) else null
            }
            "STAGES" -> {
                checkKeys(o, path, setOf("type", "incrementKg", "stages", "deloadPercent"), setOf("type", "incrementKg", "stages"))
                val inc = num(o, "incrementKg", path)
                val stages = arr(o, "stages", path, min = 1)?.mapIndexed { i, s -> stage(s, "$path/stages/$i") }
                val d = num(o, "deloadPercent", path, 0.0, 0.5)
                val ok = inc != null && stages != null && stages.all { it != null } && (!o.containsKey("deloadPercent") || d != null)
                return if (ok) Rule.Stages(inc!!, stages!!.filterNotNull(), d ?: 0.15) else null
            }
            "CUSTOM" -> return customRule(o, path)
            "LADDER" -> {
                checkKeys(o, path, setOf("type", "upperReps", "upperSec", "resetReps", "resetSec", "afterConsecutive", "incrementSec"), setOf("type"))
                val before = errors.size
                val ur = int(o, "upperReps", path, 1, 100)
                val us = int(o, "upperSec", path, 1, 3600)
                val rr = int(o, "resetReps", path, 1, 100)
                val rs = int(o, "resetSec", path, 1, 3600)
                val ac = int(o, "afterConsecutive", path, 1, 10)
                val inc = int(o, "incrementSec", path, 1, 300)
                if (ur != null && rr != null && rr > ur) err("$path/resetReps", "must not exceed upperReps")
                if (us != null && rs != null && rs > us) err("$path/resetSec", "must not exceed upperSec")
                if (("upperReps" in o) != ("resetReps" in o)) err(path, "'upperReps' and 'resetReps' go together")
                if (("upperSec" in o) != ("resetSec" in o)) err(path, "'upperSec' and 'resetSec' go together")
                if ("upperReps" !in o && "upperSec" !in o) err(path, "missing required property 'upperReps' (or 'upperSec' for timed sets)")
                return if (errors.size == before) Rule.Ladder(ur, us, rr, rs, ac ?: 2, inc ?: 5) else null
            }
            else -> {
                checkKeys(o, path, setOf("type"), setOf("type"))
                return Rule.NoRule
            }
        }
    }

    // ---- CUSTOM (v1.2 edit.md 1절·9.5)

    private fun customRule(o: JsonObject, path: String): Rule? {
        checkKeys(o, path, setOf("type", "target", "applyAt", "success", "failure", "steps", "incrementSec"), setOf("type", "success"))
        val before = errors.size
        val incSec = int(o, "incrementSec", path, 1, 300)
        val target = enum(o, "target", path, CustomTarget.entries.map { it.name })
        val applyAt = enum(o, "applyAt", path, CustomApplyAt.entries.map { it.name })
        val success = o["success"]?.let { customSuccess(it, "$path/success") }
        val failure = o["failure"]?.let { customFailure(it, "$path/failure") }
        val steps = arr(o, "steps", path, min = 1)?.mapIndexed { i, r -> customStep(r, "$path/steps/$i") }
        if (applyAt == "CYCLE_END" && cycleWeeks == null && !hasPhases) err("$path/applyAt", "CYCLE_END requires 'cycleWeeks' (or 'phases') on the program")
        if (success != null) {
            if (success.whenCond == SuccessWhen.AMRAP_REPS && steps == null && "steps" !in o) err("$path/steps", "required when success.when is AMRAP_REPS")
            if (success.whenCond != SuccessWhen.AMRAP_REPS && "steps" in o) err("$path/steps", "only allowed when success.when is AMRAP_REPS")
            if (success.method == SuccessMethod.E1RM && applyAt != null && applyAt != "SESSION") err("$path/applyAt", "success.method E1RM requires applyAt SESSION")
        }
        if (errors.size > before || success == null || (steps != null && steps.any { it == null })) return null
        return Rule.Custom(
            target = target?.let { CustomTarget.valueOf(it) } ?: CustomTarget.WORKING,
            applyAt = applyAt?.let { CustomApplyAt.valueOf(it) } ?: CustomApplyAt.SESSION,
            success = success,
            failure = failure,
            steps = steps?.filterNotNull(),
            incrementSec = incSec ?: 5,
        )
    }

    private fun customSuccess(el: JsonElement, path: String): CustomSuccess? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("when", "afterConsecutive", "method", "amount", "requireRir", "stepUp"), emptySet())
        val before = errors.size
        val requireRir = bool(o, "requireRir", path)
        val stepUp = int(o, "stepUp", path, 1, 3)
        val whenV = enumKey(o, "when", path, SuccessWhen.entries.map { it.name })
        val after = int(o, "afterConsecutive", path, 1, 10)
        val method = enum(o, "method", path, SuccessMethod.entries.map { it.name })
        val whenC = whenV?.let { SuccessWhen.valueOf(it) } ?: SuccessWhen.ALL_SETS
        val m = method?.let { SuccessMethod.valueOf(it) } ?: SuccessMethod.ADD_KG
        if (whenC == SuccessWhen.AMRAP_REPS && method != null && m != SuccessMethod.ADD_KG) {
            err("$path/method", "AMRAP_REPS supports only ADD_KG")
        }
        val amount: Double? = if (whenC == SuccessWhen.AMRAP_REPS) {
            if ("amount" in o) err("$path/amount", "not used with AMRAP_REPS (use steps)")
            0.0
        } else when (m) {
            SuccessMethod.ADD_KG -> num(o, "amount", path, -50.0, 50.0)
            SuccessMethod.ADD_PERCENT -> num(o, "amount", path, 0.0, 0.5)
            SuccessMethod.E1RM -> num(o, "amount", path, 0.5, 1.0)
        }
        if (amount == null && "amount" !in o) err(path, "missing required property 'amount'")
        if (errors.size > before || amount == null) return null
        if (stepUp != null && m != SuccessMethod.ADD_KG) { err("$path/stepUp", "stepUp is only for method ADD_KG"); return null }
        return CustomSuccess(whenC, after ?: 1, m, amount, requireRir ?: false, stepUp)
    }

    private fun customFailure(el: JsonElement, path: String): CustomFailure? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("when", "afterConsecutive", "method", "amount"), emptySet())
        val before = errors.size
        val whenV = enumKey(o, "when", path, FailureWhen.entries.map { it.name })
        val after = int(o, "afterConsecutive", path, 1, 10)
        val method = enum(o, "method", path, FailureMethod.entries.map { it.name })
        val m = method?.let { FailureMethod.valueOf(it) } ?: FailureMethod.MULTIPLY
        val amount: Double? = when (m) {
            FailureMethod.MULTIPLY -> num(o, "amount", path, 0.5, 1.0)
            FailureMethod.SUBTRACT_KG -> num(o, "amount", path, 0.0, 50.0)
            FailureMethod.NONE -> if ("amount" in o) num(o, "amount", path) else 1.0
        }
        if (amount == null && "amount" !in o) err(path, "missing required property 'amount'")
        if (errors.size > before || amount == null) return null
        return CustomFailure(whenV?.let { FailureWhen.valueOf(it) } ?: FailureWhen.ANY_SET, after ?: 3, m, amount)
    }

    /** 키 이름이 'when'(예약어 아님, 그냥 헬퍼 이름 충돌 방지) */
    private fun enumKey(o: JsonObject, key: String, path: String, values: List<String>) = enum(o, key, path, values)

    private fun customStep(el: JsonElement, path: String): CustomStep? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("minReps", "maxReps", "amount"), setOf("minReps", "amount"))
        val min = int(o, "minReps", path, min = 0)
        val max = int(o, "maxReps", path, min = 0)
        val amount = num(o, "amount", path, -50.0, 50.0)
        if (min != null && max != null && max < min) { err("$path/maxReps", "must be at least minReps"); return null }
        return if (min != null && amount != null && (!o.containsKey("maxReps") || max != null)) CustomStep(min, max, amount) else null
    }

    fun tableRow(el: JsonElement, path: String): TableRow? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("minReps", "maxReps", "incrementKg"), setOf("minReps", "incrementKg"))
        val min = int(o, "minReps", path, min = 0)
        val max = int(o, "maxReps", path, min = 0)
        val inc = num(o, "incrementKg", path)
        if (min != null && max != null && max < min) { err("$path/maxReps", "must be at least minReps"); return null }
        return if (min != null && inc != null && (!o.containsKey("maxReps") || max != null)) TableRow(min, max, inc) else null
    }

    fun stage(el: JsonElement, path: String): Stage? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("sets", "reps", "lastAmrap"), setOf("sets", "reps"))
        val sets = int(o, "sets", path, min = 1)
        val reps = int(o, "reps", path, min = 1)
        val last = bool(o, "lastAmrap", path)
        return if (sets != null && reps != null && (!o.containsKey("lastAmrap") || last != null)) Stage(sets, reps, last ?: false) else null
    }

    // ------------------------------------------------------------ days

    fun days(top: JsonObject): List<Day>? {
        val a = arr(top, "days", "", 1, 14) ?: return null
        val out = a.mapIndexed { i, d -> day(d, "/days/$i", i) }
        return if (out.all { it != null }) out.filterNotNull() else null
    }

    fun day(el: JsonElement, path: String, index: Int): Day? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("key", "name", "weekday", "exercises"), setOf("key", "name", "exercises"))
        val key = str(o, "key", path, pattern = DAY_KEY_RE)
        if (key != null) {
            val first = dayKeys[key]
            if (first != null) err("$path/key", "duplicate day key '$key' (also /days/$first/key)") else dayKeys[key] = index
        }
        val name = str(o, "name", path, 1, 40)
        val weekday = enum(o, "weekday", path, WEEKDAYS)
        val exs = arr(o, "exercises", path, 1, 20)?.mapIndexed { i, e -> dayExercise(e, "$path/exercises/$i") }
        val ok = key != null && name != null && exs != null && exs.all { it != null } && (!o.containsKey("weekday") || weekday != null)
        if (exs != null && exs.all { it != null }) {
            val dayExs = exs.filterNotNull()
            val weeks = dayExs.maxOf { de -> de.sets.maxOf { it.weekly?.size ?: 0 } }
            for (wi in 0 until weeks) {
                if (dayExs.all { de -> de.sets.all { it.weekly?.getOrNull(wi)?.skip == true } }) {
                    err("$path/exercises", "every exercise of this day is skipped in week ${wi + 1}")
                }
            }
        }
        return if (ok) Day(key!!, name!!, weekday, exs!!.filterNotNull()) else null
    }

    fun dayExercise(el: JsonElement, path: String): DayExercise? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("lift", "accessory", "amrapSet", "sets", "countsForProgression", "restSec", "superset"), setOf("lift", "sets"))
        val lift = str(o, "lift", path)
        if (lift != null && lift !in liftKeys) err("$path/lift", "'$lift' is not a key in lifts")
        val accessory = bool(o, "accessory", path)
        val counts = bool(o, "countsForProgression", path)
        val amrapSet = int(o, "amrapSet", path, min = 0)
        val restSec = int(o, "restSec", path, 0, 3600)
        val superset = str(o, "superset", path, 1, 8)
        val sets = arr(o, "sets", path, 1, 30)?.mapIndexed { i, s -> set(s, "$path/sets/$i", lift, i, path) }
        val allSets = sets != null && sets.all { it != null }
        if (amrapSet != null && allSets) {
            val total = sets!!.sumOf { it!!.count }
            if (amrapSet >= total) err("$path/amrapSet", "must be less than the expanded set count ($total)")
        }
        val ok = lift != null && allSets && (!o.containsKey("accessory") || accessory != null) &&
            (!o.containsKey("countsForProgression") || counts != null) && (!o.containsKey("amrapSet") || amrapSet != null) &&
            (!o.containsKey("restSec") || restSec != null) && (!o.containsKey("superset") || superset != null)
        return if (ok) DayExercise(lift!!, accessory ?: false, amrapSet, sets!!.filterNotNull(), counts ?: true, restSec, superset) else null
    }

    fun set(el: JsonElement, path: String, lift: String?, index: Int, exPath: String): SetSpec? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("count", "reps", "amrap", "warmup", "load", "weekly", "repsMax", "restSec", "drop", "durationSec", "durationMaxSec", "totalReps", "rir"), setOf("load"))
        // 시간 세트·총 반복 세트는 reps 를 생략해도 된다
        if ("reps" !in o && "durationSec" !in o && "totalReps" !in o) err(path, "missing required property 'reps'")
        val count = int(o, "count", path, 1, 20)
        val reps = int(o, "reps", path, 0, 100)
        val durationSec = int(o, "durationSec", path, 1, 3600)
        val durationMaxSec = int(o, "durationMaxSec", path, 1, 3600)
        val totalReps = o["totalReps"]?.let { totalReps(it, "$path/totalReps") }
        val amrap = bool(o, "amrap", path)
        val warmup = bool(o, "warmup", path)
        val repsMax = int(o, "repsMax", path, 1, 100)
        val restSec = int(o, "restSec", path, 0, 3600)
        val drop = bool(o, "drop", path)
        val rir = int(o, "rir", path, 0, 5)
        val load = o["load"]?.let { load(it, "$path/load") }
        val weekly = arr(o, "weekly", path)?.let { a ->
            val cw = cycleWeeks ?: phaseMaxWeeks
            if (cw != null && a.size > cw) err("$path/weekly", "must not have more items than cycleWeeks ($cw)")
            a.mapIndexed { i, w -> weeklyOverride(w, "$path/weekly/$i") }
        }
        val repsOk = if ("reps" in o) reps != null else ("durationSec" in o || "totalReps" in o)
        val ok = repsOk && load != null && (!o.containsKey("count") || count != null) &&
            (!o.containsKey("durationSec") || durationSec != null) && (!o.containsKey("durationMaxSec") || durationMaxSec != null) &&
            (!o.containsKey("totalReps") || totalReps != null) &&
            (!o.containsKey("amrap") || amrap != null) && (!o.containsKey("warmup") || warmup != null) &&
            (weekly == null || weekly.all { it != null }) &&
            (!o.containsKey("repsMax") || repsMax != null) && (!o.containsKey("restSec") || restSec != null) &&
            (!o.containsKey("drop") || drop != null) && (!o.containsKey("rir") || rir != null)
        if (!ok) return null
        val reps0 = reps ?: 0
        if (load is Load.Rpe && reps0 < 1) err("$path/reps", "must be at least 1 with an RPE load")
        if (durationMaxSec != null && durationSec == null) err("$path/durationMaxSec", "requires durationSec")
        if (durationSec != null && durationMaxSec != null && durationMaxSec < durationSec) err("$path/durationMaxSec", "must be at least durationSec ($durationSec)")
        if (durationSec != null) {
            if (amrap == true) err("$path/durationSec", "cannot be used together with amrap")
            if (repsMax != null) err("$path/durationSec", "cannot be used together with repsMax (use durationMaxSec)")
            if (totalReps != null) err("$path/durationSec", "cannot be used together with totalReps")
            if (load is Load.Rpe) err("$path/load", "an RPE load cannot be used with a timed set")
        }
        if (totalReps != null) {
            if (amrap == true) err("$path/totalReps", "cannot be used together with amrap")
            if (repsMax != null) err("$path/totalReps", "cannot be used together with repsMax (use totalReps.max)")
            if (warmup == true) err("$path/totalReps", "cannot be used together with warmup")
            if (drop == true) err("$path/totalReps", "cannot be used together with drop")
            if (load is Load.Rpe) err("$path/load", "an RPE load cannot be used with totalReps")
        }
        if (drop == true) {
            if (amrap == true) err("$path/drop", "cannot be used together with amrap")
            if (warmup == true) err("$path/drop", "cannot be used together with warmup")
            weekly?.forEachIndexed { i, w -> if (w?.amrap == true) err("$path/weekly/$i/amrap", "cannot be used together with drop") }
        }
        if (repsMax != null) {
            if (repsMax < reps0) err("$path/repsMax", "must be at least reps ($reps0)")
            if (amrap == true) err("$path/repsMax", "cannot be used together with amrap")
        }
        weekly?.forEachIndexed { i, w ->
            if (w == null || (w.reps == null && w.repsMax == null && w.amrap == null)) return@forEachIndexed
            val er = w.reps ?: reps0
            val em = w.repsMax ?: repsMax
            val ea = w.amrap ?: (amrap ?: false)
            if (em != null && em < er) err("$path/weekly/$i/${if (w.repsMax != null) "repsMax" else "reps"}", "repsMax ($em) must be at least reps ($er) in this week")
            if (em != null && ea && !(repsMax != null && amrap == true && w.amrap == null)) {
                err("$path/weekly/$i/${if (w.repsMax != null) "repsMax" else "amrap"}", "repsMax cannot be used together with amrap in this week")
            }
        }
        val spec = SetSpec(count ?: 1, reps0, amrap ?: false, warmup ?: false, load!!, weekly?.filterNotNull(), repsMax, restSec, drop ?: false, durationSec, durationMaxSec, totalReps, rir)
        if (lift != null) {
            val anyAmrap = spec.amrap || spec.weekly?.any { it.amrap == true } == true
            setInfos += SetInfo(exPath, lift, index, anyAmrap, spec.load, spec.warmup, spec.drop, durationSec != null, totalReps != null)
        }
        return spec
    }

    fun totalReps(el: JsonElement, path: String): TotalReps? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("min", "max"), setOf("min"))
        val min = int(o, "min", path, 1, 1000)
        val max = int(o, "max", path, 1, 1000)
        if (min != null && max != null && max < min) { err("$path/max", "must be at least min"); return null }
        return if (min != null && (!o.containsKey("max") || max != null)) TotalReps(min, max) else null
    }

    fun weeklyOverride(el: JsonElement, path: String): WeeklyOverride? {
        val o = obj(el, path) ?: return null
        checkKeys(o, path, setOf("reps", "amrap", "value", "repsMax", "count", "addKg", "skip"), emptySet())
        val reps = int(o, "reps", path, 0)
        val amrap = bool(o, "amrap", path)
        val value = num(o, "value", path, exclMin = 0.0, max = 1.5)
        val repsMax = int(o, "repsMax", path, 1, 100)
        val count = int(o, "count", path, 1, 20)
        val addKg = num(o, "addKg", path, -500.0, 500.0)
        val skip = bool(o, "skip", path)
        val ok = (!o.containsKey("reps") || reps != null) && (!o.containsKey("amrap") || amrap != null) &&
            (!o.containsKey("value") || value != null) && (!o.containsKey("repsMax") || repsMax != null) &&
            (!o.containsKey("count") || count != null) && (!o.containsKey("addKg") || addKg != null) &&
            (!o.containsKey("skip") || skip != null)
        return if (ok) WeeklyOverride(reps, amrap, value, repsMax, count, addKg, skip) else null
    }

    private val loadTypes = listOf("PERCENT_TM", "WORKING", "FIXED", "BODYWEIGHT", "NONE", "RPE")

    fun load(el: JsonElement, path: String): Load? {
        val o = obj(el, path) ?: return null
        if ("type" !in o) { err(path, "missing required property 'type'"); return null }
        val type = enum(o, "type", path, loadTypes) ?: return null
        fun of(): String? {
            val s = str(o, "of", path)
            if (s != null && s !in liftKeys) err("$path/of", "'$s' is not a key in lifts")
            return s
        }
        when (type) {
            "PERCENT_TM" -> {
                checkKeys(o, path, setOf("type", "value", "of"), setOf("type", "value"))
                val v = num(o, "value", path, exclMin = 0.0, max = 1.5)
                val of = of()
                return if (v != null && (!o.containsKey("of") || of != null)) Load.PercentTm(v, of) else null
            }
            "WORKING" -> {
                checkKeys(o, path, setOf("type", "value", "of"), setOf("type"))
                val v = num(o, "value", path, exclMin = 0.0, max = 1.5)
                val of = of()
                return if ((!o.containsKey("value") || v != null) && (!o.containsKey("of") || of != null)) Load.Working(v ?: 1.0, of) else null
            }
            "FIXED" -> {
                checkKeys(o, path, setOf("type", "kg"), setOf("type", "kg"))
                val kg = num(o, "kg", path, min = 0.0)
                return if (kg != null) Load.Fixed(kg) else null
            }
            "RPE" -> {
                checkKeys(o, path, setOf("type", "rpe", "rir", "of"), setOf("type"))
                val rpe = num(o, "rpe", path, 6.0, 10.0)
                if (rpe != null && Math.floor(rpe * 2) != rpe * 2) err("$path/rpe", "must be a multiple of 0.5")
                val rir = int(o, "rir", path, 0, 4)
                val of = of()
                if (("rpe" in o) == ("rir" in o)) { err(path, "exactly one of 'rpe' or 'rir' is required"); return null }
                val ok = (rpe != null || rir != null) && (rpe == null || Math.floor(rpe * 2) == rpe * 2) && (!o.containsKey("of") || of != null)
                return if (ok) Load.Rpe(rpe, rir, of) else null
            }
            "BODYWEIGHT" -> {
                checkKeys(o, path, setOf("type"), setOf("type"))
                return Load.Bodyweight
            }
            else -> {
                checkKeys(o, path, setOf("type"), setOf("type"))
                return Load.NoLoad
            }
        }
    }

    // ------------------------------------------------------------ derive·fromFirstSession 의미 검사

    /** 입력 요구·규칙을 알아야 해서 정의가 다 만들어진 뒤에 한다 */
    fun deriveChecks(lifts: Map<String, Lift>, progression: Map<String, Rule>, roundingKg: Double?, top: JsonObject, days: List<Day>) {
        if (lifts.values.none { it.derive != null || it.fromFirstSession }) return
        val tmp = ProgramDefinition(
            schemaVersion = 1, name = "x", roundingKg = roundingKg, lifts = lifts, progression = progression, days = days,
        )
        val required = ProgramEngine.requiredInputs(tmp)
        fun stateKeyOf(k: String): String {
            var key = k
            var guard = 0
            while (guard++ < 8) key = lifts[key]?.tmFrom ?: break
            return key
        }
        val firstRules = { k: String -> progression[k] is Rule.Linear || progression[k] is Rule.Stages || progression[k] is Rule.Double }
        // from 이 비워 시작할 수 있는 키인지(DOUBLE·fromFirstSession)
        fun emptyStart(k: String) = progression[k] is Rule.Double || lifts[k]?.fromFirstSession == true
        for ((key, lift) in lifts) {
            val p = "/lifts/${esc(key)}"
            val d = lift.derive
            if (d != null) {
                val dp = "$p/derive"
                val needs = required[key]
                when {
                    lift.tmFrom != null -> err("$p/tmFrom", "cannot be used together with 'derive' (this key already shares another key's TM)")
                    needs == null -> err(dp, "'$key' does not need a start value, so 'derive' has no effect")
                    needs == Needs.E1RM -> err(dp, "'$key' needs an E1RM value, which cannot be derived")
                    d.from == key -> err("$dp/from", "must not point to itself")
                    lifts[d.from]?.derive != null -> err("$dp/from", "'${d.from}' has its own 'derive' (chains are not allowed)")
                    else -> {
                        val fromKey = stateKeyOf(d.from)
                        when {
                            fromKey == key -> err("$dp/from", "'${d.from}' resolves to this key (circular)")
                            lifts[fromKey]?.derive != null -> err("$dp/from", "'${d.from}' resolves to a key with its own 'derive' (chains are not allowed)")
                            fromKey !in required -> err("$dp/from", "'${d.from}' does not need a start value")
                            emptyStart(fromKey) && (needs == Needs.TM || !firstRules(key)) ->
                                err("$dp/from", "'${d.from}' can start empty, so '$key' needs a LINEAR, STAGES or DOUBLE rule and a WORKING value")
                        }
                    }
                }
            }
            if (lift.fromFirstSession) {
                val fp = "$p/fromFirstSession"
                when {
                    lift.tmFrom != null -> err("$p/tmFrom", "cannot be used together with 'fromFirstSession'")
                    required[key] == null -> err(fp, "'$key' does not need a start value, so 'fromFirstSession' has no effect")
                    required[key] == Needs.E1RM -> err(fp, "'$key' needs an E1RM value, so 'fromFirstSession' has no effect")
                    required[key] == Needs.TM -> err(fp, "only WORKING keys can use 'fromFirstSession' ('$key' needs a TM)")
                    !firstRules(key) -> err(fp, "'$key' needs a LINEAR, STAGES or DOUBLE progression rule to set its weight from the first session")
                }
            }
        }
    }

    // ------------------------------------------------------------ 키 간 의미 검사

    fun crossChecks(progression: Map<String, Rule>?) {
        if (progression == null) return
        for ((key, rule) in progression) {
            val p = "/progression/${esc(key)}"
            when (rule) {
                is Rule.AmrapTable -> {
                    if (setInfos.none { it.lift == key && it.amrap }) {
                        err(p, "AMRAP_TABLE for '$key' requires at least one AMRAP set on that lift")
                    }
                }
                is Rule.Stages -> {
                    for (s in setInfos) {
                        if (s.lift == key && !s.warmup && s.load !is Load.Working) {
                            err("${s.exPath}/sets/${s.index}/load", "sets of a STAGES lift ('$key') must use a WORKING load")
                        }
                    }
                }
                is Rule.Double -> {
                    for (s in setInfos) {
                        if (s.lift == key && s.load is Load.PercentTm) {
                            err("${s.exPath}/sets/${s.index}/load", "sets of a DOUBLE lift ('$key') must not use a PERCENT_TM load")
                        }
                    }
                }
                is Rule.Custom -> customCross(key, rule, p)
                else -> {}
            }
            if (rule !is Rule.NoRule) {
                val own = setInfos.filter { it.lift == key && !it.warmup }
                if (own.isNotEmpty() && own.all { it.load is Load.Rpe }) {
                    err(p, "'$key' uses only RPE loads, so it cannot have a progression rule (its e1rm is updated from the logged top set)")
                }
            }
        }
    }

    /** v1.2 3차: 슬롯·사다리·시간 세트의 키 간 검사(slots-timed.md) */
    private fun slotLadderTimedChecks(lifts: Map<String, Lift>, progression: Map<String, Rule>) {
        val slotKeys = lifts.filter { it.value.slot != null }.keys
        for (s in setInfos) {
            val ref = when (val l = s.load) {
                is Load.PercentTm -> stateKeyOf(s.lift, l.of)
                is Load.Rpe -> stateKeyOf(s.lift, l.of)
                else -> continue
            }
            if (ref in slotKeys) err("${s.exPath}/sets/${s.index}/load", "a slot lift ('$ref') cannot use PERCENT_TM or RPE loads (its start weight is set in the first session)")
        }
        for ((key, rule) in progression) {
            val p = "/progression/${esc(key)}"
            val lift = lifts[key] ?: continue
            if (lift.slot != null) {
                val ok = rule is Rule.Double || rule is Rule.NoRule || (rule is Rule.Custom && rule.target == CustomTarget.WORKING)
                if (!ok) err(p, "a slot lift ('$key') can only use DOUBLE, CUSTOM (target WORKING) or NONE")
            }
            if (rule is Rule.Ladder) {
                if (lift.ladder == null) err(p, "LADDER requires 'ladder' on lifts/$key")
            } else if (lift.ladder != null && rule !is Rule.NoRule) {
                err(p, "a ladder lift ('$key') can only use the LADDER rule")
            }
            val own = setInfos.filter { it.lift == key && !it.warmup && !it.drop }
            val timed = own.any { it.timed }
            if (timed && own.any { !it.timed } && rule !is Rule.NoRule) err(p, "'$key' mixes timed and rep sets, so it cannot have a progression rule")
            if (timed) {
                val ok = rule is Rule.Linear || rule is Rule.Double || rule is Rule.Ladder || rule is Rule.NoRule ||
                    (rule is Rule.Custom && rule.applyAt == CustomApplyAt.SESSION && rule.success.method == SuccessMethod.ADD_KG &&
                        rule.success.whenCond != SuccessWhen.AMRAP_REPS && rule.failure?.whenCond != FailureWhen.AMRAP_BELOW)
                if (!ok) err(p, "timed sets of '$key' can only use LINEAR, DOUBLE, LADDER, NONE or a SESSION CUSTOM rule with ALL_SETS/RANGE_TOP and ADD_KG")
            }
            if (rule is Rule.Ladder) {
                if (own.any { it.total }) err(p, "a ladder lift ('$key') cannot use totalReps")
                if (timed && (rule.upperSec == null || rule.resetSec == null)) err(p, "timed sets of '$key' need upperSec and resetSec")
                if (!timed && own.isNotEmpty() && (rule.upperReps == null || rule.resetReps == null)) err(p, "rep sets of '$key' need upperReps and resetReps")
            }
        }
        for ((key, lift) in lifts) if (lift.ladder != null && progression[key] == null) {
            err("/progression", "ladder lift '$key' needs a LADDER rule (or NONE to step manually)")
        }
    }

    /** 하중이 가리키는 상태 키(of ?: 종목 키, tmFrom 따라감) */
    private fun stateKeyOf(lift: String, of: String?): String {
        var key = of ?: lift
        var guard = 0
        while (guard++ < 8) key = liftTmFrom[key] ?: break
        return key
    }

    private fun customCross(key: String, rule: Rule.Custom, p: String) {
        for (s in setInfos) {
            val load = s.load
            val ref = when (load) {
                is Load.PercentTm -> stateKeyOf(s.lift, load.of)
                is Load.Working -> stateKeyOf(s.lift, load.of)
                else -> continue
            }
            if (ref != key) continue
            if (load is Load.PercentTm && rule.target != CustomTarget.TM) {
                err("${s.exPath}/sets/${s.index}/load", "load of CUSTOM lift ('$key') is PERCENT_TM, so the rule target must be TM")
            }
            if (load is Load.Working && rule.target != CustomTarget.WORKING) {
                err("${s.exPath}/sets/${s.index}/load", "load of CUSTOM lift ('$key') is WORKING, so the rule target must be WORKING")
            }
        }
        val needsAmrap = rule.success.whenCond == SuccessWhen.AMRAP_REPS || rule.failure?.whenCond == FailureWhen.AMRAP_BELOW
        if (needsAmrap && setInfos.none { it.lift == key && it.amrap && !it.warmup && !it.drop }) {
            err(p, "CUSTOM rule for '$key' uses AMRAP and requires at least one AMRAP set on that lift")
        }
    }
}
