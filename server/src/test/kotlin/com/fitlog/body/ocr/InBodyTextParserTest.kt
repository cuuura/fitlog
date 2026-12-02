package com.fitlog.body.ocr

import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class InBodyTextParserTest {
    private val seoul = ZoneId.of("Asia/Seoul")

    private fun parse(text: String, zone: ZoneId = seoul) = InBodyTextParser.parse(text, zone)

    private fun OcrParseResult.v(key: String) = fields[key]?.value
    private fun OcrParseResult.conf(key: String) = fields[key]?.confidence
    private fun OcrParseResult.codes() = warnings.map { it.code }

    /** InBody 270 계열 한글 결과지(표준 범위가 괄호로 붙는다) */
    private val ko270 = """
        InBody270
        ID 홍길동   신장 175cm   나이 35세   성별 남성
        2026.11.30 09:12
        체성분 분석
        체수분 (L)        40.2 (36.6~44.8)
        단백질 (kg)       10.8 (9.8~12.0)
        무기질 (kg)       3.71 (3.38~4.14)
        체지방량 (kg)     17.6 (7.8~15.6)
        골격근·지방 분석
        체중 (kg)         72.3 (55.0~74.4)
        골격근량 (kg)     33.1 (28.4~34.7)
        체지방량 (kg)     17.6 (7.8~15.6)
        비만 분석
        BMI (kg/m²)       23.6 (18.5~25.0)
        체지방률 (%)      24.3 (10.0~20.0)
        제지방량 (kg)     54.7 (43.0~55.0)
        기초대사량        1,650 kcal
        내장지방레벨 Level 7
        인바디점수        78/100점
    """.trimIndent()

    @Test
    fun korean_sheet_extracts_all_items_and_drops_normal_ranges() {
        val r = parse(ko270)
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(17.6, r.v("bodyFatMassKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(54.7, r.v("leanBodyMassKg"))
        assertEquals(40.2, r.v("totalBodyWaterKg"))
        assertEquals(10.8, r.v("proteinKg"))
        assertEquals(3.71, r.v("mineralKg"))
        assertEquals(7.0, r.v("visceralFatLevel"))
        assertEquals(1650.0, r.v("bmrKcal"))
        assertEquals(78.0, r.v("inbodyScore"))
        assertEquals(23.6, r.bmi)
        r.fields.forEach { (k, f) -> assertEquals(OcrConfidence.HIGH, f.confidence, k) }
        assertTrue(r.warnings.isEmpty(), r.warnings.toString())
    }

    @Test
    fun raw_keeps_label_and_value_with_unit() {
        val r = parse(ko270)
        assertEquals("체중 (kg) 72.3", r.fields["weightKg"]!!.raw)
        assertEquals("기초대사량 1,650 kcal", r.fields["bmrKcal"]!!.raw)
    }

    @Test
    fun measured_at_uses_given_zone() {
        assertEquals("2026-11-30T09:12+09:00", parse(ko270).measuredAt.toString())
        val utc = parse(ko270, ZoneId.of("UTC"))
        assertEquals("2026-11-30T09:12Z", utc.measuredAt.toString())
        val la = parse("체중 72.3 kg\n2026.11.30 09:12", ZoneId.of("America/Los_Angeles"))
        assertEquals("2026-11-30T09:12-08:00", la.measuredAt.toString())
    }

    @Test
    fun measured_at_date_formats() {
        fun at(s: String) = parse("체중 70.0\n$s").measuredAt?.toLocalDateTime().toString()
        assertEquals("2026-11-30T09:12", at("2026.11.30 09:12"))
        assertEquals("2026-11-30T09:12", at("2026-11-30 09:12:44"))
        assertEquals("2026-11-30T09:12", at("2026/11/30 09:12"))
        assertEquals("2026-11-30T21:12", at("2026.11.30 오후 9:12"))
        assertEquals("2026-11-30T00:05", at("2026.11.30 오전 12:05"))
        assertEquals("2026-11-30T21:12", at("2026.11.30 9:12 PM"))
        assertEquals("2026-11-30T09:12", at("2026년 11월 30일 09시 12분"))
        assertEquals("2026-11-30T09:12", at("2026. 11. 30. 09:12"))
        // 날짜만 있으면 정오
        assertEquals("2026-11-30T12:00", at("2026-11-30"))
        assertEquals("2026-01-05T12:00", at("2026/1/5"))
    }

    @Test
    fun measured_at_missing_or_invalid_is_omitted() {
        assertNull(parse("체중 72.3 kg").measuredAt)
        assertNull(parse("체중 72.3\n2026.13.45 09:12").measuredAt)
        assertNull(parse("체중 72.3\n2026.02.30").measuredAt)
    }

    @Test
    fun birth_date_line_is_not_measured_at() {
        val r = parse("생년월일 2005.03.01\n체중 60.0\n2026.11.30 08:00")
        assertEquals("2026-11-30T08:00+09:00", r.measuredAt.toString())
        assertNull(parse("생년월일 2005.03.01\n체중 60.0").measuredAt)
    }

    @Test
    fun date_with_time_is_preferred_over_earlier_date_only() {
        val r = parse("체중 70.0\n출력일 2026.12.01\n측정일시 2026.11.30 09:12")
        assertEquals("2026-11-30T09:12+09:00", r.measuredAt.toString())
    }

    @Test
    fun date_and_time_digits_are_not_taken_as_values() {
        val r = parse("체중 2026.11.30 09:12 72.3 kg")
        assertEquals(72.3, r.v("weightKg"))
    }

    @Test
    fun english_sheet() {
        val r = parse(
            """
            InBody570
            Height 175.0 cm   Age 35   Gender Male
            Test Date / Time 2026.11.30 09:12
            Total Body Water 40.2 L (36.6~44.8)
            Protein 10.8 kg (9.8~12.0)
            Minerals 3.71 kg (3.38~4.14)
            Body Fat Mass 17.6 kg (7.8~15.6)
            Weight 72.3 kg (55.0~74.4)
            Skeletal Muscle Mass 33.1 kg (28.4~34.7)
            Fat Free Mass 54.7 kg (43.0~55.0)
            BMI 23.6 kg/m2 (18.5~25.0)
            Percent Body Fat 24.3 % (10.0~20.0)
            Basal Metabolic Rate 1650 kcal
            Visceral Fat Level Level 7
            InBody Score 78/100
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(17.6, r.v("bodyFatMassKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(54.7, r.v("leanBodyMassKg"))
        assertEquals(40.2, r.v("totalBodyWaterKg"))
        assertEquals(10.8, r.v("proteinKg"))
        assertEquals(3.71, r.v("mineralKg"))
        assertEquals(1650.0, r.v("bmrKcal"))
        assertEquals(7.0, r.v("visceralFatLevel"))
        assertEquals(78.0, r.v("inbodyScore"))
        assertEquals(23.6, r.bmi)
        assertEquals("2026-11-30T09:12+09:00", r.measuredAt.toString())
        assertTrue(r.warnings.isEmpty(), r.warnings.toString())
    }

    @Test
    fun english_abbreviations_and_bilingual_labels() {
        val r = parse(
            """
            체중 Weight 72.3 (55.0~74.4)
            골격근량 SMM 33.1
            체수분 Total Body Water 40.2
            체지방률 PBF 24.3
            기초대사량 BMR 1650
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(40.2, r.v("totalBodyWaterKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(1650.0, r.v("bmrKcal"))
        r.fields.forEach { (k, f) -> assertEquals(OcrConfidence.HIGH, f.confidence, k) }
    }

    @Test
    fun labels_ignore_case_and_inner_spaces() {
        val r = parse("체 중 72.3\n골 격 근 량 33.1\nWEIGHT 72.3\nskeletal muscle mass 33.1\nSkeletalMuscleMass 33.1")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
    }

    @Test
    fun lb_sheet_is_converted_to_kg_with_warning() {
        val r = parse(
            """
            InBody 570
            Weight 159.4 lb (121.3~164.0)
            Skeletal Muscle Mass 73.0 lb (62.6~76.5)
            Body Fat Mass 38.8 lb
            Percent Body Fat 24.3 %
            Basal Metabolic Rate 1650 kcal
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.11, r.v("skeletalMuscleKg"))
        assertEquals(17.6, r.v("bodyFatMassKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(1650.0, r.v("bmrKcal"))
        assertTrue(InBodyTextParser.CONVERTED_FROM_LB in r.codes())
        assertEquals(1, r.codes().count { it == InBodyTextParser.CONVERTED_FROM_LB })
    }

    @Test
    fun lb_sheet_with_unit_only_in_header_is_converted() {
        val r = parse("Body Composition (lb)\nWeight 159.4\nSkeletal Muscle Mass 73.0")
        assertEquals(72.3, r.v("weightKg"))
        assertTrue(InBodyTextParser.CONVERTED_FROM_LB in r.codes())
    }

    @Test
    fun kg_sheet_is_never_converted() {
        val r = parse("체중 72.3 kg\nWeight 72.3 kg")
        assertEquals(72.3, r.v("weightKg"))
        assertTrue(InBodyTextParser.CONVERTED_FROM_LB !in r.codes())
    }

    @Test
    fun comma_decimal_is_corrected() {
        val r = parse("체중 72,3 kg\n골격근량 33,1 kg\n체지방률 24,3 %")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(OcrConfidence.HIGH, r.conf("weightKg"))
    }

    @Test
    fun thousands_separator_in_bmr() {
        assertEquals(1650.0, parse("기초대사량 1,650 kcal").v("bmrKcal"))
        assertEquals(1650.0, parse("기초대사량 1.650 kcal").v("bmrKcal"))
        assertEquals(1650.0, parse("기초대사량 1650").v("bmrKcal"))
    }

    @Test
    fun letter_o_and_l_confusions_are_corrected_but_low() {
        val r = parse("체중 7O.3 kg\n골격근량 3l.1 kg\n체지방률 2O.O %\n내장지방레벨 l0")
        assertEquals(70.3, r.v("weightKg"))
        assertEquals(31.1, r.v("skeletalMuscleKg"))
        assertEquals(20.0, r.v("bodyFatPct"))
        assertEquals(10.0, r.v("visceralFatLevel"))
        r.fields.forEach { (k, f) -> assertEquals(OcrConfidence.LOW, f.confidence, k) }
    }

    @Test
    fun word_with_o_or_l_letters_is_not_a_number() {
        // "Level" 의 l, "Mass" 근처 글자가 숫자로 읽히면 안 된다
        val r = parse("내장지방레벨 Level 7\n체중 Weight Ol 72.3")
        assertEquals(7.0, r.v("visceralFatLevel"))
        assertEquals(72.3, r.v("weightKg"))
    }

    @Test
    fun split_digits_are_not_merged_and_marked_low() {
        val r = parse("체중 7 2.3 kg")
        // 보정하지 않으므로 7 은 체중 범위 밖 → 제외
        assertNull(r.v("weightKg"))
        assertTrue(InBodyTextParser.OUT_OF_RANGE in r.codes())

        val p = parse("단백질 1 0.8 kg")
        assertEquals(1.0, p.v("proteinKg"))
        assertEquals(OcrConfidence.LOW, p.conf("proteinKg"))
    }

    @Test
    fun missing_fields_are_omitted() {
        val r = parse("체중 72.3 kg\n체지방률 24.3 %")
        assertEquals(setOf("weightKg", "bodyFatPct"), r.fields.keys)
        assertNull(r.bmi)
        assertNull(r.measuredAt)
        assertTrue(InBodyTextParser.NOTHING_FOUND !in r.codes())
    }

    @Test
    fun nothing_found_gives_empty_fields_and_warning() {
        for (t in listOf("", "   \n  ", "안녕하세요 오늘 날씨가 좋네요", "Hello world 12345", "InBody 270\n홍길동 35세")) {
            val r = parse(t)
            assertTrue(r.fields.isEmpty(), t)
            assertEquals(listOf(InBodyTextParser.NOTHING_FOUND), r.codes(), t)
        }
    }

    @Test
    fun history_table_uses_first_block() {
        val r = parse(
            """
            체성분 분석
            체중 (kg)    72.3 (55.0~74.4)
            골격근량 (kg) 33.1 (28.4~34.7)
            체지방률 (%) 24.3 (10.0~20.0)
            체중 이력
            체중 71.8 71.5 70.9
            골격근량 32.7 32.5
            체지방률 25.1 25.4
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
    }

    @Test
    fun history_rows_with_dates_do_not_leak_date_digits() {
        val r = parse(
            """
            체중 이력
            체중 2026.10.30 71.8 2026.09.30 70.9
            """.trimIndent(),
        )
        assertEquals(71.8, r.v("weightKg"))
    }

    @Test
    fun history_block_is_not_used_when_first_value_is_out_of_range() {
        // 첫 블록 값이 범위 밖이면 이력 표 값으로 대신하지 않는다
        val r = parse("체중 7.2 kg\n체중 이력\n체중 71.8")
        assertNull(r.v("weightKg"))
        assertTrue(InBodyTextParser.OUT_OF_RANGE in r.codes())
    }

    @Test
    fun weight_control_and_target_weight_are_not_weight() {
        val r = parse(
            """
            체중조절 -3.2 kg
            적정체중 68.0 kg
            Target Weight 68.0 kg
            Weight Control -3.2 kg
            체중 72.3 kg
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
    }

    @Test
    fun visceral_fat_area_is_not_level() {
        val r = parse("내장지방면적 85.3 cm2\nVisceral Fat Area 85.3 cm2\n내장지방레벨 Level 8")
        assertEquals(8.0, r.v("visceralFatLevel"))
        val onlyArea = parse("내장지방면적 85.3 cm2")
        assertNull(onlyArea.v("visceralFatLevel"))
    }

    @Test
    fun ecw_tbw_ratio_and_bone_minerals_are_not_confused() {
        val r = parse(
            """
            세포외수분비율 ECW/TBW 0.380
            체수분비 0.55
            골무기질량 2.80 kg
            Bone Mineral Content 2.80 kg
            체수분 40.2 L
            무기질 3.71 kg
            """.trimIndent(),
        )
        assertEquals(40.2, r.v("totalBodyWaterKg"))
        assertEquals(3.71, r.v("mineralKg"))
    }

    @Test
    fun values_on_next_line_are_low() {
        val r = parse("체중\n72.3 kg\n골격근량\n33.1")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(OcrConfidence.LOW, r.conf("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(OcrConfidence.LOW, r.conf("skeletalMuscleKg"))
    }

    @Test
    fun next_line_that_is_another_label_is_not_a_value() {
        val r = parse("체중\n골격근량 33.1")
        assertNull(r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
    }

    @Test
    fun label_header_followed_by_values_pairs_in_order_as_low() {
        val r = parse("체중 체지방률 골격근량 72.3 24.3 33.1")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        r.fields.forEach { (k, f) -> assertEquals(OcrConfidence.LOW, f.confidence, k) }
    }

    @Test
    fun separated_value_is_low() {
        val r = parse("체중 측정값은 72.3 kg")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(OcrConfidence.LOW, r.conf("weightKg"))
    }

    @Test
    fun far_away_number_is_not_taken() {
        val r = parse("체중 은 아래 표에서 확인하세요 이번 측정은 72.3 입니다")
        assertNull(r.v("weightKg"))
    }

    @Test
    fun out_of_range_values_are_dropped_with_warning() {
        val r = parse(
            """
            체중 372.3 kg
            골격근량 3.1 kg
            체지방률 75.0 %
            체지방량 0.5 kg
            제지방량 5.0 kg
            체수분 150.0
            단백질 41.0
            무기질 0.2
            내장지방레벨 31
            기초대사량 450
            인바디점수 130
            """.trimIndent(),
        )
        assertTrue(r.fields.isEmpty(), r.fields.toString())
        assertEquals(11, r.codes().count { it == InBodyTextParser.OUT_OF_RANGE })
        // 항목이 하나도 없으므로 NOTHING_FOUND 도 함께 나온다
        assertTrue(InBodyTextParser.NOTHING_FOUND in r.codes())
    }

    @Test
    fun boundary_values_are_accepted() {
        val r = parse(
            """
            체중 20.0
            골격근량 80.0
            체지방률 3.0
            체지방량 150.0
            제지방량 10.0
            체수분 5.0
            단백질 40.0
            무기질 0.5
            내장지방레벨 30
            기초대사량 5000
            인바디점수 0
            """.trimIndent(),
        )
        assertEquals(11, r.fields.size)
        assertTrue(r.warnings.none { it.code == InBodyTextParser.OUT_OF_RANGE }, r.warnings.toString())
    }

    @Test
    fun fat_pct_mismatch_lowers_fat_items() {
        // 17.6/72.3 = 24.3% 인데 체지방률이 30.0 으로 읽힘
        val r = parse("체중 72.3 kg\n체지방량 17.6 kg\n체지방률 30.0 %")
        assertEquals(OcrConfidence.LOW, r.conf("bodyFatMassKg"))
        assertEquals(OcrConfidence.LOW, r.conf("bodyFatPct"))
        assertEquals(OcrConfidence.HIGH, r.conf("weightKg"))
        assertTrue(InBodyTextParser.FAT_PCT_MISMATCH in r.codes())
    }

    @Test
    fun fat_pct_within_tolerance_stays_high() {
        val r = parse("체중 72.3 kg\n체지방량 17.6 kg\n체지방률 25.5 %")
        assertEquals(OcrConfidence.HIGH, r.conf("bodyFatPct"))
        assertTrue(InBodyTextParser.FAT_PCT_MISMATCH !in r.codes())
    }

    @Test
    fun weight_not_matching_fat_plus_lean_is_low() {
        val r = parse("체중 72.3 kg\n체지방량 17.6 kg\n제지방량 50.0 kg")
        assertEquals(OcrConfidence.LOW, r.conf("weightKg"))
        assertEquals(OcrConfidence.LOW, r.conf("bodyFatMassKg"))
        assertEquals(OcrConfidence.LOW, r.conf("leanBodyMassKg"))
        // 위 불일치는 별도 경고 코드가 없다
        assertTrue(r.warnings.isEmpty(), r.warnings.toString())
    }

    @Test
    fun weight_matching_fat_plus_lean_within_one_kg_is_high() {
        val r = parse("체중 72.3 kg\n체지방량 17.6 kg\n제지방량 55.2 kg")
        assertEquals(OcrConfidence.HIGH, r.conf("weightKg"))
        assertEquals(OcrConfidence.HIGH, r.conf("leanBodyMassKg"))
    }

    @Test
    fun bmi_is_computed_from_height_when_label_missing() {
        val r = parse("신장 175cm\n체중 72.3 kg")
        assertEquals(23.6, r.bmi)
        assertNull(parse("체중 72.3 kg").bmi)
        // 라벨이 있으면 라벨 값
        assertEquals(24.0, parse("신장 175cm\n체중 72.3\nBMI 24.0").bmi)
    }

    @Test
    fun bmi_out_of_plausible_range_is_ignored() {
        assertNull(parse("체중 72.3\nBMI 234").bmi)
    }

    @Test
    fun ranges_without_value_are_not_taken_as_value() {
        val r = parse("체중 (55.0~74.4)\n골격근량 (28.4-34.7)")
        assertTrue(r.fields.isEmpty(), r.fields.toString())
    }

    @Test
    fun fullwidth_and_nbsp_characters_are_normalized() {
        val r = parse("体중".replace("体", "체") + " ７２．３ ｋｇ\n골격근량\t３３.１")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
    }

    @Test
    fun windows_line_breaks_work() {
        val r = parse("체중 72.3 kg\r\n골격근량 33.1 kg\r\n")
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
    }

    @Test
    fun score_ignores_denominator() {
        assertEquals(78.0, parse("InBody Score 78 / 100").v("inbodyScore"))
        assertEquals(85.0, parse("인바디 점수 85점").v("inbodyScore"))
        assertEquals(85.0, parse("체성분점수 85").v("inbodyScore"))
    }

    @Test
    fun field_order_and_keys_are_stable() {
        val r = parse(ko270)
        assertEquals(
            listOf(
                "weightKg", "skeletalMuscleKg", "bodyFatMassKg", "bodyFatPct", "leanBodyMassKg", "totalBodyWaterKg", "proteinKg",
                "mineralKg", "visceralFatLevel", "bmrKcal", "inbodyScore",
            ),
            r.fields.keys.toList(),
        )
        assertNotNull(r.measuredAt)
    }

    @Test
    fun noisy_ocr_text_with_garbage_lines_still_extracts() {
        val r = parse(
            """
            ||| InBody270 |||
            ~~~~ ----
            체 중  ( kg )   :  72.3   ( 55.0 ~ 74.4 )
            골 격 근 량 ( kg ) : 33.1 ( 28.4 ~ 34.7 )
            ##@@
            체 지 방 률 ( % ) : 24.3
            """.trimIndent(),
        )
        assertEquals(72.3, r.v("weightKg"))
        assertEquals(33.1, r.v("skeletalMuscleKg"))
        assertEquals(24.3, r.v("bodyFatPct"))
        r.fields.forEach { (k, f) -> assertEquals(OcrConfidence.HIGH, f.confidence, k) }
    }

    @Test
    fun very_long_text_is_parsed_without_blowup() {
        val noise = "가나다 abc 12 34 ".repeat(1000)
        val r = parse("$noise\n체중 72.3 kg\n$noise")
        assertEquals(72.3, r.v("weightKg"))
    }
}
