package com.fitlog.body.ocr

import com.fitlog.body.BodyRanges
import java.text.Normalizer
import java.time.DateTimeException
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.util.regex.Pattern

/** 인식 신뢰도. HIGH: 라벨 바로 뒤 숫자·범위 안·교차 검증 통과, LOW: 그 밖(앱이 주황으로 표시) */
enum class OcrConfidence { HIGH, LOW }

data class OcrFieldValue(val value: Double, val raw: String, val confidence: OcrConfidence)

data class OcrWarningItem(val code: String, val message: String)

data class OcrParseResult(
    /** 못 찾은 항목은 빠진다. 키는 BodyMeasurement 필드 이름 */
    val fields: Map<String, OcrFieldValue>,
    val measuredAt: OffsetDateTime?,
    val bmi: Double?,
    val warnings: List<OcrWarningItem>,
)

/**
 * 인바디 결과지를 기기 OCR 로 읽은 글자에서 체성분 항목을 뽑는 순수 파서(contracts/v2.0/body-composition.md 4.1).
 * 부작용·로그·DB 접근 없음. 건강 정보이므로 입력 글자는 어디에도 남기지 않는다.
 *
 * 규칙 요약
 * - 라벨(한/영) 뒤 첫 숫자가 값. 괄호·`~` 로 된 표준 범위와 날짜·시각은 숫자 후보에서 뺀다.
 * - 같은 라벨이 여러 번 나오면(체성분 분석표 + 이력 표) 숫자를 얻은 첫 번째가 최종 값이다.
 * - lb 결과지는 kg 로 환산(CONVERTED_FROM_LB), 범위를 벗어나면 제외(OUT_OF_RANGE).
 */
object InBodyTextParser {
    const val NOTHING_FOUND = "NOTHING_FOUND"
    const val OUT_OF_RANGE = "OUT_OF_RANGE"
    const val FAT_PCT_MISMATCH = "FAT_PCT_MISMATCH"
    const val CONVERTED_FROM_LB = "CONVERTED_FROM_LB"

    private const val LB_TO_KG = 0.45359237
    private const val FAT_PCT_TOLERANCE = 1.5
    private const val MASS_SUM_TOLERANCE_KG = 1.0
    /** 라벨 뒤 숫자 사이에 낀 알 수 없는 글자가 이 길이 이하이면 LOW 후보, 넘으면 후보 아님 */
    private const val MAX_JUNK_GAP = 6

    private enum class Kind { KG, PCT, INT, BMI, HEIGHT }

    private class Spec(
        val key: String,
        val kind: Kind,
        val ko: String,
        val min: Double,
        val max: Double,
        val patterns: List<String>,
    )

    private fun ko(s: String) = s.map { Pattern.quote(it.toString()) }.joinToString("""\s*""")

    private val SPECS: List<Spec> = listOf(
        Spec(
            "weightKg", Kind.KG, "체중", 20.0, 300.0,
            listOf(
                """(?<!적정)(?<!표준)${ko("체중")}(?!\s*조\s*절)(?!\s*관\s*리)""",
                """(?<![A-Za-z])(?<!target\s)(?<!ideal\s)(?<!standard\s)Weight(?!\s*control)""",
            ),
        ),
        Spec(
            "skeletalMuscleKg", Kind.KG, "골격근량", 10.0, 80.0,
            listOf(ko("골격근량"), """Skeletal\s*Muscle\s*Mass""", """(?<![A-Za-z])SMM(?![A-Za-z])"""),
        ),
        Spec(
            "bodyFatMassKg", Kind.KG, "체지방량", BodyRanges.BODY_FAT_MASS.start, BodyRanges.BODY_FAT_MASS.endInclusive,
            listOf(ko("체지방량"), """Body\s*Fat\s*Mass""", """(?<![A-Za-z])BFM(?![A-Za-z])"""),
        ),
        Spec(
            "bodyFatPct", Kind.PCT, "체지방률", 3.0, 60.0,
            listOf(
                ko("체지방률"), """Percent\s*Body\s*Fat""", """Body\s*Fat\s*(?:Percentage|%)""", """(?<![A-Za-z])PBF(?![A-Za-z])""",
            ),
        ),
        Spec(
            "leanBodyMassKg", Kind.KG, "제지방량", BodyRanges.LEAN_BODY_MASS.start, BodyRanges.LEAN_BODY_MASS.endInclusive,
            listOf(ko("제지방량"), """Fat\s*Free\s*Mass""", """Lean\s*Body\s*Mass""", """(?<![A-Za-z])(?:FFM|LBM)(?![A-Za-z])"""),
        ),
        Spec(
            "totalBodyWaterKg", Kind.KG, "체수분", BodyRanges.TOTAL_BODY_WATER.start, BodyRanges.TOTAL_BODY_WATER.endInclusive,
            listOf("""${ko("체수분")}(?!\s*비)""", """Total\s*Body\s*Water""", """(?<![A-Za-z/])TBW(?![A-Za-z/])"""),
        ),
        Spec(
            "proteinKg", Kind.KG, "단백질", BodyRanges.PROTEIN.start, BodyRanges.PROTEIN.endInclusive,
            listOf(ko("단백질"), """(?<![A-Za-z])Protein"""),
        ),
        Spec(
            "mineralKg", Kind.KG, "무기질", BodyRanges.MINERAL.start, BodyRanges.MINERAL.endInclusive,
            listOf("""(?<!골)${ko("무기질")}""", """(?<![A-Za-z])(?<!bone\s)Minerals?(?![A-Za-z])"""),
        ),
        Spec(
            "visceralFatLevel", Kind.INT, "내장지방 레벨", BodyRanges.VISCERAL_FAT.first.toDouble(), BodyRanges.VISCERAL_FAT.last.toDouble(),
            listOf(
                """${ko("내장지방")}(?:\s*레\s*벨)?(?!\s*면\s*적)""",
                """Visceral\s*Fat(?:\s*Level)?(?!\s*Area)""",
            ),
        ),
        Spec(
            "bmrKcal", Kind.INT, "기초대사량", BodyRanges.BMR.first.toDouble(), BodyRanges.BMR.last.toDouble(),
            listOf(ko("기초대사량"), """Basal\s*Metabolic\s*Rate""", """(?<![A-Za-z])BMR(?![A-Za-z])"""),
        ),
        Spec(
            "inbodyScore", Kind.INT, "인바디 점수", BodyRanges.INBODY_SCORE.first.toDouble(), BodyRanges.INBODY_SCORE.last.toDouble(),
            listOf(ko("인바디점수"), ko("체성분점수"), """InBody\s*Score"""),
        ),
        Spec("bmi", Kind.BMI, "BMI", 8.0, 80.0, listOf("""(?<![A-Za-z])BMI(?![A-Za-z])""", ko("체질량지수"))),
        Spec("heightCm", Kind.HEIGHT, "신장", 100.0, 230.0, listOf(ko("신장"), """(?<![A-Za-z])Height""")),
    )

    private val SPEC_BY_KEY = SPECS.associateBy { it.key }
    private val LABELS: List<Pair<Spec, Regex>> = SPECS.flatMap { s -> s.patterns.map { s to Regex(it, RegexOption.IGNORE_CASE) } }

    // ---------------------------------------------------------------- 숫자·단위

    /** 숫자 한 개(OCR 혼동 글자 O o I l | 포함). 진짜 숫자가 하나는 있어야 쓴다 */
    private val NUM_PATTERN = """(?<![A-Za-z0-9])[0-9OoIl|]{1,5}(?:[.,][0-9OoIl]{1,3})?(?![0-9])"""
    private val NUM = Regex(NUM_PATTERN)
    private val RANGE = Regex(
        """[(\[]?\s*$NUM_PATTERN\s*[~～∼]\s*$NUM_PATTERN\s*[)\]]?|[(\[]\s*$NUM_PATTERN\s*[-–]\s*$NUM_PATTERN\s*[)\]]""",
    )
    private val DATE_TIME_MASK = Regex(
        """\d{4}\s*[.\-/년]\s*\d{1,2}\s*[.\-/월]\s*\d{1,2}\s*일?\.?|\d{1,2}\s*:\s*\d{2}(?:\s*:\s*\d{2})?""",
    )
    private val UNIT_AFTER = Regex("""^\s*\(?\s*(kg|㎏|lbs?|kcal|㎉|%|ℓ|L(?![A-Za-z])|점|cm)""", RegexOption.IGNORE_CASE)
    private val LB_TOKEN = Regex("""(?<![A-Za-z])lbs?(?![A-Za-z])""", RegexOption.IGNORE_CASE)
    private val KG_TOKEN = Regex("""(?<![A-Za-z])kg(?![A-Za-z/])|㎏""", RegexOption.IGNORE_CASE)

    private val GAP_UNITS = Regex(
        """\(\s*(?:kg/m[²2]|kg|lbs?|㎏|ℓ|l|kcal|㎉|%|cm[²2]?|점)\s*\)|(?<![A-Za-z])(?:kg/m[²2]|kg|lbs?|kcal|level|lv)(?![A-Za-z])|레\s*벨|점수?|[ℓ㎏㎉]""",
        RegexOption.IGNORE_CASE,
    )
    private val GAP_SEPARATORS = Regex("""[\s:：.·…|_/\-=~(){}\[\]*>,]+""")

    private fun cleanGap(s: String) = GAP_SEPARATORS.replace(GAP_UNITS.replace(DATE_TIME_MASK.replace(s, ""), ""), "")

    private class Num(val start: Int, val end: Int, val text: String)

    /** 줄에서 숫자 후보(범위·날짜·시각 안의 숫자는 뺀다) */
    private fun numbersOf(line: String): List<Num> {
        val masked = mutableListOf<IntRange>()
        RANGE.findAll(line).forEach { masked += it.range }
        DATE_TIME_MASK.findAll(line).forEach { masked += it.range }
        return NUM.findAll(line)
            .filter { m -> m.value.any { it in '0'..'9' } && masked.none { m.range.first >= it.first && m.range.last <= it.last } }
            .map { Num(it.range.first, it.range.last + 1, it.value) }
            .toList()
    }

    private class Parsed(val value: Double, val letterFixed: Boolean)

    /** `72,3` → 72.3, `1,650` → 1650(소수 아님: 쉼표 뒤가 정확히 3자리면 천 단위), O→0, l/I→1 */
    private fun parseNumber(tok: String, thousandsOk: Boolean): Parsed? {
        var letterFixed = false
        val sb = StringBuilder()
        for (c in tok) {
            when (c) {
                'O', 'o' -> { sb.append('0'); letterFixed = true }
                'I', 'l', '|' -> { sb.append('1'); letterFixed = true }
                else -> sb.append(c)
            }
        }
        var s = sb.toString()
        val sep = s.indexOfFirst { it == ',' || it == '.' }
        if (sep >= 0) {
            val frac = s.substring(sep + 1)
            s = if (thousandsOk && frac.length == 3) s.removeRange(sep, sep + 1) else s.replace(',', '.')
        }
        val v = s.toDoubleOrNull() ?: return null
        return Parsed(v, letterFixed)
    }

    // ---------------------------------------------------------------- 라벨 찾기

    private class LabelHit(val spec: Spec, val start: Int, var end: Int)

    private fun labelsOf(line: String): List<LabelHit> {
        val all = LABELS.flatMap { (spec, re) -> re.findAll(line).map { LabelHit(spec, it.range.first, it.range.last + 1) }.toList() }
            .sortedWith(compareBy({ it.start }, { -(it.end - it.start) }))
        val out = mutableListOf<LabelHit>()
        for (h in all) if (out.isEmpty() || h.start >= out.last().end) out += h
        // 같은 항목의 한/영 라벨이 붙어 있으면("체수분 Total Body Water") 하나로 합친다
        val merged = mutableListOf<LabelHit>()
        for (h in out) {
            val prev = merged.lastOrNull()
            if (prev != null && prev.spec.key == h.spec.key && cleanGap(line.substring(prev.end, h.start)).isEmpty()) prev.end = h.end else merged += h
        }
        return merged
    }

    private class Candidate(
        val spec: Spec,
        val num: Num?,
        val line: String,
        val labelStart: Int,
        val low: Boolean,
        /** 값이 다음 줄에서 왔을 때의 줄 */
        val nextLine: String? = null,
    )

    private fun candidatesOf(lines: List<String>, idx: Int): List<Candidate> {
        val line = lines[idx]
        val hits = labelsOf(line)
        if (hits.isEmpty()) return emptyList()
        val nums = numbersOf(line)
        val out = mutableListOf<Candidate>()
        val pending = mutableListOf<LabelHit>()
        for ((i, h) in hits.withIndex()) {
            val segEnd = hits.getOrNull(i + 1)?.start ?: line.length
            val own = nums.filter { it.start >= h.end && it.start < segEnd }
            if (own.isEmpty()) {
                pending += h
                continue
            }
            if (pending.isNotEmpty() && own.size > pending.size) {
                // "체중 체지방률 72.3 24.3" 처럼 라벨이 먼저 줄지어 나오고 값이 뒤에 나오는 줄: 순서대로 짝짓되 LOW
                pending.forEachIndexed { k, p -> out += Candidate(p.spec, own[k], line, p.start, low = true) }
                out += Candidate(h.spec, own[pending.size], line, h.start, low = true)
            } else {
                val first = own.first()
                val junk = cleanGap(line.substring(h.end, first.start))
                if (junk.length <= MAX_JUNK_GAP) out += Candidate(h.spec, first, line, h.start, low = junk.isNotEmpty())
            }
            pending.clear()
        }
        // 한 줄에 라벨 하나뿐이고 값이 없으면 다음 줄 맨 앞 숫자를 LOW 로 쓴다(표를 열 단위로 읽은 경우)
        if (hits.size == 1 && pending.size == 1) {
            val next = lines.drop(idx + 1).firstOrNull { it.isNotBlank() }
            if (next != null && labelsOf(next).isEmpty()) {
                val first = numbersOf(next).firstOrNull()
                if (first != null && cleanGap(next.substring(0, first.start)).isEmpty()) {
                    out += Candidate(pending[0].spec, first, line, pending[0].start, low = true, nextLine = next)
                }
            }
        }
        return out
    }

    // ---------------------------------------------------------------- 파싱 본체

    private fun normalize(text: String): List<String> =
        Normalizer.normalize(text, Normalizer.Form.NFKC)
            .replace(' ', ' ')
            .replace('\t', ' ')
            .split('\n', '\r')
            .map { it.trim() }

    /**
     * @param text 기기 OCR 이 읽은 전체 글자(줄바꿈 유지)
     * @param zone 측정 일시를 해석할 시간대(사용자 시간대, 없으면 Asia/Seoul)
     */
    fun parse(text: String, zone: ZoneId): OcrParseResult {
        val lines = normalize(text)
        val warnings = mutableListOf<OcrWarningItem>()

        val lbMarks = LB_TOKEN.findAll(text).count()
        val kgMarks = KG_TOKEN.findAll(text).count()
        val sheetLb = lbMarks > kgMarks
        var converted = false

        val taken = mutableMapOf<String, OcrFieldValue>()
        val seen = mutableSetOf<String>()
        var bmiLabel: Double? = null
        var heightCm: Double? = null

        for (i in lines.indices) {
            for (c in candidatesOf(lines, i)) {
                val spec = c.spec
                if (!seen.add(spec.key)) continue // 첫 번째 블록 우선
                val num = c.num ?: continue
                val src = c.nextLine ?: c.line
                val p = parseNumber(num.text, thousandsOk = spec.key == "bmrKcal") ?: continue
                var low = c.low || p.letterFixed
                var value = p.value
                val unit = UNIT_AFTER.find(src.substring(num.end))?.groupValues?.get(1)?.lowercase()

                // 숫자 사이 공백("7 2.3")은 보정하지 않고 LOW
                if (spec.kind == Kind.KG || spec.kind == Kind.PCT) {
                    val rest = src.substring(num.end)
                    if (!num.text.contains('.') && !num.text.contains(',') && num.text.length <= 2 &&
                        Regex("""^ [0-9][0-9]*[.,][0-9]""").containsMatchIn(rest)
                    ) low = true
                }

                if (spec.kind == Kind.KG) {
                    val lb = unit == "lb" || unit == "lbs" || (unit == null && sheetLb)
                    if (lb) {
                        value = Math.round(value * LB_TO_KG * 100.0) / 100.0
                        converted = true
                    }
                }
                if (spec.kind == Kind.INT && value != Math.rint(value)) {
                    value = Math.rint(value)
                    low = true
                }

                val raw = rawOf(c, num, src)
                when (spec.kind) {
                    Kind.BMI -> if (value in spec.min..spec.max) bmiLabel = value
                    Kind.HEIGHT -> if (value in spec.min..spec.max) heightCm = value
                    else -> {
                        if (value < spec.min || value > spec.max) {
                            warnings += OcrWarningItem(OUT_OF_RANGE, "${spec.ko} 값이 정상 범위를 벗어나 제외했어요")
                        } else {
                            taken[spec.key] = OcrFieldValue(value, raw, if (low) OcrConfidence.LOW else OcrConfidence.HIGH)
                        }
                    }
                }
            }
        }
        if (converted) warnings += OcrWarningItem(CONVERTED_FROM_LB, "lb 단위 결과지라 kg 로 바꿨어요")

        val fields = taken.toMutableMap()
        fun lower(vararg keys: String) {
            for (k in keys) fields[k]?.let { fields[k] = it.copy(confidence = OcrConfidence.LOW) }
        }

        // 교차 검증
        val w = fields["weightKg"]?.value
        val fm = fields["bodyFatMassKg"]?.value
        val pct = fields["bodyFatPct"]?.value
        val lean = fields["leanBodyMassKg"]?.value
        if (w != null && fm != null && pct != null && Math.abs(fm / w * 100.0 - pct) > FAT_PCT_TOLERANCE) {
            lower("bodyFatMassKg", "bodyFatPct")
            warnings += OcrWarningItem(FAT_PCT_MISMATCH, "체지방률이 체지방량/체중과 맞지 않아요")
        }
        if (w != null && fm != null && lean != null && Math.abs(w - (fm + lean)) > MASS_SUM_TOLERANCE_KG) {
            lower("weightKg", "bodyFatMassKg", "leanBodyMassKg")
        }

        val bmi = bmiLabel ?: if (w != null && heightCm != null) {
            Math.round(w / ((heightCm / 100.0) * (heightCm / 100.0)) * 10.0) / 10.0
        } else null

        if (fields.isEmpty()) warnings += OcrWarningItem(NOTHING_FOUND, "결과지에서 항목을 찾지 못했어요")

        // 응답 순서를 고정한다
        val ordered = LinkedHashMap<String, OcrFieldValue>()
        for (s in SPECS) fields[s.key]?.let { ordered[s.key] = it }
        return OcrParseResult(ordered, findMeasuredAt(lines, zone), bmi, warnings)
    }

    private fun rawOf(c: Candidate, num: Num, src: String): String {
        val tail = UNIT_AFTER.find(src.substring(num.end))?.let { it.range.last + 1 } ?: 0
        val body = if (c.nextLine != null) {
            c.line.substring(c.labelStart).trim() + " " + src.substring(num.start, num.end + tail).trim()
        } else {
            src.substring(c.labelStart, num.end + tail).trim()
        }
        return body.replace(Regex("""\s+"""), " ").take(80)
    }

    // ---------------------------------------------------------------- 측정 일시

    private val DATE = Regex(
        """(?<!\d)(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})\s*일?\.?""",
    )
    private val TIME_COLON = Regex("""^[\sT,]*(?:(오전|오후|AM|PM)\s*)?(\d{1,2})\s*:\s*(\d{2})(?:\s*:\s*\d{2})?\s*(AM|PM)?""", RegexOption.IGNORE_CASE)
    private val TIME_KO = Regex("""^[\sT,]*(\d{1,2})\s*시\s*(\d{1,2})\s*분""")
    private val BIRTH = Regex("""생\s*년\s*월\s*일|Birth|DOB""", RegexOption.IGNORE_CASE)

    private fun findMeasuredAt(lines: List<String>, zone: ZoneId): OffsetDateTime? {
        var firstDateOnly: LocalDate? = null
        for (line in lines) {
            if (BIRTH.containsMatchIn(line)) continue
            for (m in DATE.findAll(line)) {
                val date = try {
                    LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt())
                } catch (_: DateTimeException) {
                    continue
                }
                val after = line.substring(m.range.last + 1)
                val time = parseTime(after)
                if (time != null) return LocalDateTime.of(date, time).atZone(zone).toOffsetDateTime()
                if (firstDateOnly == null) firstDateOnly = date
            }
        }
        // 날짜만 있으면 하루의 한가운데(12:00)로 둔다(시간대 경계에서 날짜가 밀리지 않게)
        return firstDateOnly?.let { LocalDateTime.of(it, LocalTime.NOON).atZone(zone).toOffsetDateTime() }
    }

    private fun parseTime(after: String): LocalTime? {
        TIME_COLON.find(after)?.let { m ->
            var h = m.groupValues[2].toInt()
            val min = m.groupValues[3].toInt()
            val mer = (m.groupValues[1].ifEmpty { m.groupValues[4] }).uppercase()
            if (mer == "PM" || mer == "오후") { if (h < 12) h += 12 } else if (mer == "AM" || mer == "오전") { if (h == 12) h = 0 }
            return runCatching { LocalTime.of(h, min) }.getOrNull()
        }
        TIME_KO.find(after)?.let { m -> return runCatching { LocalTime.of(m.groupValues[1].toInt(), m.groupValues[2].toInt()) }.getOrNull() }
        return null
    }
}
