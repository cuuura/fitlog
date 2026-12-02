package com.fitlog.ai

import com.fitlog.core.GymLocations
import com.fitlog.core.ProgramInstances
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.lockUser
import com.fitlog.core.validation
import com.fitlog.location.loadLocation
import com.fitlog.location.requireOwnLocation
import com.fitlog.mcp.mcpInstanceView
import com.fitlog.engine.ProgramCalculator
import com.fitlog.records.strengthSummary
import com.fitlog.account.loadSettings
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.time.ZoneId
import java.util.UUID

// contracts/v1.2/ai-program-prompt.md 2절. 문구 원본은 resources/prompts/*.txt, 여기서는 조립만 한다.
// 자유 입력(avoidNote, note)은 저장도 로그도 하지 않는다.

const val PROMPT_MAX_CHARS = 2_500
private const val MACHINES_FULL = 25
private const val MACHINES_TRIMMED = 10

@Serializable
data class PromptInclude(val oneRm: Boolean = true, val gym: Boolean = true, val programs: Boolean = false)

/** POST /v1/ai/program-prompt 본문 */
@Serializable
data class ProgramPromptRequest(
    val mode: String? = null,
    val goal: String? = null,
    val daysPerWeek: Int? = null,
    val weeks: Int? = null,
    val minutesPerSession: Int? = null,
    val level: String? = null,
    val avoid: List<String>? = null,
    val avoidNote: String? = null,
    val note: String? = null,
    val include: PromptInclude? = null,
    val locationId: String? = null,
)

@Serializable
data class ProgramPromptResponse(val text: String, val version: String, val mode: String, val chars: Int, val included: PromptInclude)

@Serializable
data class ImportPromptResponse(val text: String, val version: String, val chars: Int)

/** 검증을 마친 입력 */
data class PromptSpec(
    val mode: String,
    val goal: String,
    val daysPerWeek: Int,
    /** null 또는 0 = 끝 없이 반복 */
    val weeks: Int?,
    val minutes: Int?,
    val level: String?,
    val avoid: List<String>,
    val avoidNote: String?,
    val note: String?,
    val include: PromptInclude,
    val locationId: UUID?,
)

val PROMPT_MODES = setOf("MCP", "JSON")
val PROMPT_GOALS = listOf("STRENGTH", "HYPERTROPHY", "BOTH", "GENERAL")
val PROMPT_LEVELS = listOf("BEGINNER", "NOVICE", "INTERMEDIATE", "ADVANCED")
val AVOID_PARTS = listOf("LOWER_BACK", "SHOULDER", "KNEE", "WRIST", "ELBOW", "HIP", "NECK", "ANKLE")

private val GOAL_TEXT = mapOf(
    "STRENGTH" to "근력 (최대 근력 향상, 3~6회 위주의 무거운 세트)",
    "HYPERTROPHY" to "근비대 (근육량, 6~15회 위주, 부위별 주당 10~20세트)",
    "BOTH" to "근력과 근비대 (무거운 주 운동 + 중간 반복 보조 운동)",
    "GENERAL" to "체력·건강 (전신 고르게, 무리 없는 강도)",
)
private val LEVEL_TEXT = mapOf(
    "BEGINNER" to "입문(6개월 미만)", "NOVICE" to "초급(6개월~2년)",
    "INTERMEDIATE" to "중급(2~5년)", "ADVANCED" to "상급(5년 이상)",
)
private val AVOID_TEXT = mapOf(
    "LOWER_BACK" to "허리", "SHOULDER" to "어깨", "KNEE" to "무릎", "WRIST" to "손목",
    "ELBOW" to "팔꿈치", "HIP" to "고관절", "NECK" to "목", "ANKLE" to "발목",
)
private val EQUIPMENT_TEXT = mapOf(
    "BARBELL" to "바벨", "RACK" to "랙", "BENCH" to "벤치", "DUMBBELL" to "덤벨", "CABLE" to "케이블", "MACHINE" to "머신",
    "SMITH" to "스미스 머신", "PULLUP_BAR" to "턱걸이 바", "DIP_BAR" to "딥 바", "KETTLEBELL" to "케틀벨", "BAND" to "밴드", "CARDIO" to "유산소 기구",
)
private val LIFT_TEXT = mapOf("SQUAT" to "스쿼트", "BENCH" to "벤치프레스", "DEADLIFT" to "데드리프트")

/** 요청 검증. 실패는 VALIDATION_FAILED(field 에 필드 경로) */
fun ProgramPromptRequest.validated(): PromptSpec {
    val m = mode ?: validation("mode is required", "mode")
    if (m !in PROMPT_MODES) validation("mode must be one of $PROMPT_MODES", "mode")
    val g = goal ?: validation("goal is required", "goal")
    if (g !in PROMPT_GOALS) validation("goal must be one of $PROMPT_GOALS", "goal")
    val d = daysPerWeek ?: validation("daysPerWeek is required", "daysPerWeek")
    if (d !in 1..7) validation("daysPerWeek must be 1..7", "daysPerWeek")
    if (weeks != null && weeks !in 0..52) validation("weeks must be 0..52", "weeks")
    if (minutesPerSession != null && minutesPerSession !in 20..180) validation("minutesPerSession must be 20..180", "minutesPerSession")
    if (level != null && level !in PROMPT_LEVELS) validation("level must be one of $PROMPT_LEVELS", "level")
    if (avoid != null && avoid.size > 8) validation("avoid must have at most 8 entries", "avoid")
    if (avoidNote != null && avoidNote.length > 300) validation("avoidNote must be at most 300 characters", "avoidNote")
    if (note != null && note.length > 500) validation("note must be at most 500 characters", "note")
    val loc = locationId?.let { s -> runCatching { UUID.fromString(s) }.getOrNull() ?: validation("locationId must be a uuid", "locationId") }
    return PromptSpec(
        mode = m, goal = g, daysPerWeek = d, weeks = weeks, minutes = minutesPerSession, level = level,
        // 모르는 값은 무시, 중복 제거
        avoid = avoid.orEmpty().filter { it in AVOID_PARTS }.distinct(),
        avoidNote = avoidNote.flat(), note = note.flat(),
        include = include ?: PromptInclude(), locationId = loc,
    )
}

/** 줄바꿈을 공백으로, 앞뒤 공백 제거. 비면 null */
internal fun String?.flat(): String? = this?.replace(Regex("[\\r\\n]+"), " ")?.trim()?.takeIf { it.isNotEmpty() }

// ---------------------------------------------------------------- 리소스

/** program-ko.txt 를 `@@이름` 블록으로 나눈다. 블록 내용 앞뒤 빈 줄은 뺀다 */
internal fun parseBlocks(text: String): Map<String, String> {
    val out = LinkedHashMap<String, StringBuilder>()
    var cur: StringBuilder? = null
    for (line in text.lines()) {
        if (line.startsWith("@@")) {
            cur = StringBuilder().also { out[line.substring(2).trim()] = it }
        } else cur?.append(line)?.append('\n')
    }
    return out.mapValues { it.value.toString().trim('\n') }
}

class PromptTemplates internal constructor(programText: String, importText: String) {
    private val blocks = parseBlocks(programText)
    val version: String = blocks["version"]?.trim() ?: error("program-ko.txt: @@version missing")
    fun block(name: String): String = blocks[name] ?: error("program-ko.txt: @@$name missing")

    /** import-ko.txt 줄들. 마지막 `내 요청:` 줄은 호출자가 다룬다 */
    private val importLines: List<String> = importText.trimEnd().lines()
    val importFull: String = importText.trimEnd()

    /** JSON 모드: 첫 줄(역할 문장)과 마지막 `내 요청:` 줄을 뺀 규칙 줄 */
    val importRules: String = importLines.drop(1).dropLastWhile { it.isBlank() || it.trim() == "내 요청:" }.joinToString("\n").trim('\n')

    companion object {
        val default: PromptTemplates by lazy {
            fun res(name: String) = PromptTemplates::class.java.getResourceAsStream("/prompts/$name")
                ?.use { it.readBytes().toString(Charsets.UTF_8) } ?: error("resource /prompts/$name missing")
            PromptTemplates(res("program-ko.txt"), res("import-ko.txt"))
        }
    }
}

/** import 문구의 자리표시자 채우기 */
fun PromptTemplates.fillImport(text: String, base: String, today: String, tz: String): String = text
    .replace("{SCHEMA_URL}", "$base/v1/public/schema/import.json")
    .replace("{PROGRAM_SCHEMA_URL}", "$base/v1/public/schema/program.json")
    .replace("{TODAY}", today).replace("{TZ}", tz).replace("{UNIT}", "kg")

// ---------------------------------------------------------------- 내 정보(JSON 모드)

data class LiftInfo(val key: String, val kg: Double, val source: String?, val measuredDate: String?)
data class MachineInfo(val name: String, val loadBasis: String?)
data class GymInfo(
    val name: String, val machines: List<MachineInfo>, val equipment: List<String>,
    val machinesStatus: String = "UNKNOWN", val equipmentStatus: String = "UNKNOWN",
)
data class ProgramInfo(val name: String, val week: Int)

/** DB 에서 읽은 내 정보. 값이 없으면 null·빈 목록 */
data class PersonalData(
    val bodyWeightKg: Double? = null,
    val sex: String? = null,
    val birthYear: Int? = null,
    val lifts: List<LiftInfo> = emptyList(),
    val gym: GymInfo? = null,
    val programs: List<ProgramInfo> = emptyList(),
)

data class BuiltPrompt(val text: String, val included: PromptInclude)

private fun fmtKg(x: Double): String = if (x == Math.rint(x)) x.toLong().toString() else "%.1f".format(x).trimEnd('0').trimEnd('.')

private fun oneLine(s: String, max: Int = 60): String = (s.flat() ?: "").take(max)

internal fun conditionLines(s: PromptSpec): String {
    val lines = mutableListOf("[조건]")
    lines += "- 목표: ${GOAL_TEXT.getValue(s.goal)}"
    val parts = mutableListOf("주당 ${s.daysPerWeek}회")
    s.minutes?.let { parts += "한 번에 ${it}분 이내" }
    parts += if (s.weeks != null && s.weeks > 0) "${s.weeks}주 (끝나면 멈춤)" else "기간 없이 반복"
    lines += "- " + parts.joinToString(", ")
    s.level?.let { lines += "- 경력: ${LEVEL_TEXT.getValue(it)}" }
    val avoid = buildList {
        if (s.avoid.isNotEmpty()) add(s.avoid.joinToString(", ") { AVOID_TEXT.getValue(it) })
        s.avoidNote?.let { add("자세히: $it") }
    }
    if (avoid.isNotEmpty()) lines += "- 피할 곳: " + avoid.joinToString(". ")
    s.note?.let { lines += "- 추가 요청: $it" }
    return lines.joinToString("\n")
}

private fun gymLine(g: GymInfo, machineLimit: Int): String {
    val shown = g.machines.take(machineLimit).joinToString(", ") { m ->
        oneLine(m.name) + when (m.loadBasis) { "PER_SIDE" -> "(양쪽 원판 합계 표기)"; "STACK" -> "(핀 숫자)"; "PER_ARM" -> "(한쪽 팔 무게)"; else -> "" }
    }
    val rest = g.machines.size - machineLimit
    val list = shown + if (rest > 0) ", 외 ${rest}개" else ""
    val eq = g.equipment.mapNotNull { EQUIPMENT_TEXT[it] }
    val complete = g.machinesStatus == "COMPLETE" && g.equipmentStatus == "COMPLETE"
    val note = if (g.machines.isEmpty() && eq.isEmpty()) "" else if (complete) " (이 목록이 전부)" else " (목록은 일부, 없는 기구도 있을 수 있음)"
    return "- 운동 장소 '${oneLine(g.name, 40)}' 기구: $list" + (if (eq.isNotEmpty()) " / 장비: " + eq.joinToString(", ") else "") + note
}

private fun infoBlock(s: PromptSpec, d: PersonalData, machineLimit: Int): Pair<String?, PromptInclude> {
    val lines = mutableListOf<String>()
    var oneRm = false
    var gym = false
    var programs = false
    if (s.include.oneRm) {
        val body = buildList {
            d.bodyWeightKg?.let { add("체중 ${fmtKg(it)}kg") }
            d.sex?.let { sx -> when (sx) { "MALE" -> "남성"; "FEMALE" -> "여성"; else -> null }?.let(::add) }
            d.birthYear?.let { add("${it}년생") }
        }
        if (body.isNotEmpty()) lines += "- " + body.joinToString(", ")
        val lifts = d.lifts.map { l ->
            val src = when (l.source) {
                "MEASURED" -> "실측" + (l.measuredDate?.let { ", $it" } ?: "")
                "CALCULATED" -> "환산"; "ESTIMATED" -> "기록 추정"; "INFERRED" -> "유추"; else -> null
            }
            "${LIFT_TEXT[l.key] ?: l.key} ${fmtKg(l.kg)}kg" + (src?.let { "($it)" } ?: "")
        }
        if (lifts.isNotEmpty()) { lines += "- 1RM: " + lifts.joinToString(", "); oneRm = true }
    }
    if (s.include.gym && d.gym != null && d.gym.machines.isNotEmpty()) {
        lines += gymLine(d.gym, machineLimit); gym = true
    }
    if (s.include.programs && d.programs.isNotEmpty()) {
        lines += "- 진행 중 프로그램: " + d.programs.take(3).joinToString(", ") { "${oneLine(it.name)}(${it.week}주차)" }
        programs = true
    }
    val text = if (lines.isEmpty()) null else "[내 정보]\n" + lines.joinToString("\n")
    return text to PromptInclude(oneRm, gym, programs)
}

const val JSON_MODE_REQUEST = "내 요청: 위 조건으로 프로그램을 만들어 줘."

/**
 * 문구 조립(2절). 2,500자 제한은 가변 부분(조건 줄 + 내 정보)에 적용한다.
 * 넘으면 기구 목록을 먼저 줄인다(25개 → 10개 + "외 N개").
 */
fun buildProgramPrompt(
    t: PromptTemplates, s: PromptSpec, d: PersonalData?, base: String, today: String, tz: String,
): BuiltPrompt {
    val cond = conditionLines(s)
    val json = s.mode == "JSON"
    var info: String? = null
    var included = PromptInclude(oneRm = false, gym = false, programs = false)
    if (json && d != null) {
        var r = infoBlock(s, d, MACHINES_FULL)
        if (cond.length + (r.first?.length ?: 0) > PROMPT_MAX_CHARS) r = infoBlock(s, d, MACHINES_TRIMMED)
        info = r.first; included = r.second
    }
    val sections = mutableListOf(t.block("intro"), cond)
    if (json) {
        info?.let { sections += it }
        sections += t.block("json")
        sections += t.fillImport(t.importRules, base, today, tz)
        sections += t.block("safety")
        sections += JSON_MODE_REQUEST
    } else {
        sections += t.block("mcp")
        if (s.include.programs) { sections[sections.lastIndex] = sections.last() + "\n" + t.block("mcp_programs"); included = included.copy(programs = true) }
        sections += t.block("safety")
        sections += t.block("closing")
    }
    return BuiltPrompt(sections.joinToString("\n\n"), included)
}

// ---------------------------------------------------------------- DB 읽기

private fun Transaction.currentLocId(uid: UUID): UUID? =
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()?.get(UserSettingsTable.currentLocationId)

/** 내 데이터 읽기(JSON 모드 전용). 읽기만 한다 */
internal fun Transaction.loadPersonalData(uid: UUID, s: PromptSpec, engine: ProgramCalculator, tz: ZoneId): PersonalData {
    val inc = s.include
    var bw: Double? = null; var sex: String? = null; var birth: Int? = null
    var lifts = emptyList<LiftInfo>()
    if (inc.oneRm) {
        val st = loadSettings(uid)
        sex = st.sex; birth = st.birthYear
        val sum = strengthSummary(uid)
        bw = sum.bodyweightKg
        lifts = sum.lifts.mapNotNull { l ->
            l.oneRmKg?.let { LiftInfo(l.key, it, l.source, l.measuredAt?.atZone(tz)?.toLocalDate()?.toString()) }
        }
    }
    var gym: GymInfo? = null
    if (inc.gym) {
        // 장소를 직접 지정했으면 내 장소여야 한다. 생략하면 현재 장소(지워졌으면 없음)
        val id = s.locationId?.also { requireOwnLocation(uid, it, "locationId") }
            ?: currentLocId(uid)?.takeIf { cur -> GymLocations.selectAll().where { (GymLocations.userId eq uid) and (GymLocations.id eq cur) and GymLocations.deletedAt.isNull() }.any() }
        if (id != null) {
            val loc = loadLocation(uid, id)
            gym = GymInfo(loc.name, loc.machines.map { MachineInfo(it.name, it.loadBasis) }, loc.equipment, loc.machinesStatus, loc.equipmentStatus)
        }
    } else if (s.locationId != null) requireOwnLocation(uid, s.locationId, "locationId")
    var programs = emptyList<ProgramInfo>()
    if (inc.programs) {
        lockUser(uid)
        programs = ProgramInstances.selectAll().where {
            (ProgramInstances.userId eq uid) and ProgramInstances.deletedAt.isNull() and (ProgramInstances.status eq "ACTIVE")
        }.orderBy(ProgramInstances.createdAt to org.jetbrains.exposed.sql.SortOrder.DESC, ProgramInstances.id to org.jetbrains.exposed.sql.SortOrder.DESC)
            .limit(3).toList().map { mcpInstanceView(engine, it, withNext = false) }
            .map { ProgramInfo(it.name, it.state.week) }
    }
    return PersonalData(bw, sex, birth, lifts, gym, programs)
}
