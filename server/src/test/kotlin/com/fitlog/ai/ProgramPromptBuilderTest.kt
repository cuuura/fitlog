package com.fitlog.ai

import com.fitlog.core.ApiException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** contracts/v1.2/ai-program-prompt.md 2절·5절 서버 단위(DB 없음) */
class ProgramPromptBuilderTest {
    private val t = PromptTemplates.default

    private fun req(
        mode: String = "MCP", goal: String = "STRENGTH", days: Int = 3, weeks: Int? = 12, minutes: Int? = 60, level: String? = "NOVICE",
        avoid: List<String>? = null, avoidNote: String? = null, note: String? = null, include: PromptInclude? = null,
    ) = ProgramPromptRequest(mode, goal, days, weeks, minutes, level, avoid, avoidNote, note, include)

    private fun build(r: ProgramPromptRequest, d: PersonalData? = null) =
        buildProgramPrompt(t, r.validated(), d, "https://x.test", "2026-12-02", "Asia/Seoul")

    @Test
    fun conditions_reflect_goal_period_level_and_avoid() {
        val c = conditionLines(req(goal = "HYPERTROPHY", days = 4, weeks = 8, minutes = 45, level = "ADVANCED", avoid = listOf("SHOULDER", "KNEE", "NOPE"), avoidNote = "OHP 때\n오른쪽 어깨 통증", note = " 턱걸이 꼭 ").validated())
        assertTrue("- 목표: 근비대 (근육량, 6~15회 위주, 부위별 주당 10~20세트)" in c, c)
        assertTrue("- 주당 4회, 한 번에 45분 이내, 8주 (끝나면 멈춤)" in c, c)
        assertTrue("- 경력: 상급(5년 이상)" in c, c)
        assertTrue("- 피할 곳: 어깨, 무릎. 자세히: OHP 때 오른쪽 어깨 통증" in c, c)
        assertTrue(c.endsWith("- 추가 요청: 턱걸이 꼭"), c)
    }

    @Test
    fun missing_items_drop_their_lines_and_zero_weeks_means_repeat() {
        val c = conditionLines(req(goal = "GENERAL", weeks = 0, minutes = null, level = null).validated())
        assertTrue("체력·건강" in c)
        assertTrue("- 주당 3회, 기간 없이 반복" in c, c)
        assertFalse("경력" in c || "피할 곳" in c || "추가 요청" in c || "분 이내" in c)
        assertTrue("기간 없이 반복" in conditionLines(req(weeks = null).validated()))
        assertTrue("근력과 근비대" in conditionLines(req(goal = "BOTH").validated()))
    }

    @Test
    fun mcp_mode_block_order_and_programs_block() {
        val b = build(req())
        val s = b.text
        val order = listOf("너는 내 근력 운동 프로그램을", "[조건]", "[fitlog 도구 사용 순서]", "[안전]", "먼저 설계 요약")
        val idx = order.map { s.indexOf(it) }
        assertTrue(idx.all { it >= 0 } && idx == idx.sorted(), idx.toString())
        assertTrue("validate_program" in s && "preview_program" in s)
        assertFalse("list_program_instances" in s)
        assertFalse("[내 정보]" in s)
        assertEquals(PromptInclude(false, false, false), b.included)
        val withPrograms = build(req(include = PromptInclude(programs = true)))
        assertTrue("7. list_program_instances" in withPrograms.text)
        assertTrue(withPrograms.text.indexOf("7. list") < withPrograms.text.indexOf("[안전]"))
        assertTrue(withPrograms.included.programs)
    }

    @Test
    fun json_mode_orders_info_json_rules_safety_and_ends_with_request() {
        val data = PersonalData(
            bodyWeightKg = 78.0, sex = "MALE", birthYear = 1990,
            lifts = listOf(LiftInfo("SQUAT", 120.0, "MEASURED", "2026-11-20"), LiftInfo("BENCH", 85.0, "ESTIMATED", null), LiftInfo("DEADLIFT", 150.0, "CALCULATED", "2026-11-01")),
            gym = GymInfo("동네 헬스장", listOf(MachineInfo("레그프레스", "PER_SIDE"), MachineInfo("랫풀다운", "STACK"), MachineInfo("체스트프레스", null)), listOf("BARBELL", "DUMBBELL")),
            programs = listOf(ProgramInfo("5x5 초급", 6)),
        )
        val b = build(req(mode = "JSON", include = PromptInclude(programs = true)), data)
        val s = b.text
        val order = listOf("너는 내 근력 운동 프로그램을", "[조건]", "[내 정보]", "[출력]", "- 결과는 JSON 하나만 출력한다.", "[안전]")
        val idx = order.map { s.indexOf(it) }
        assertTrue(idx.all { it >= 0 } && idx == idx.sorted(), idx.toString())
        assertTrue("- 체중 78kg, 남성, 1990년생" in s)
        assertTrue("- 1RM: 스쿼트 120kg(실측, 2026-11-20), 벤치프레스 85kg(기록 추정), 데드리프트 150kg(환산)" in s, s)
        assertTrue("- 운동 장소 '동네 헬스장' 기구: 레그프레스(양쪽 원판 합계 표기), 랫풀다운(핀 숫자), 체스트프레스 / 장비: 바벨, 덤벨" in s, s)
        assertTrue("- 진행 중 프로그램: 5x5 초급(6주차)" in s)
        assertEquals(PromptInclude(true, true, true), b.included)
        // import 규칙: 역할 문장·`내 요청:` 줄은 빠지고 자리표시자는 채워진다
        assertFalse("너는 내 운동 기록 앱(fitlog)에 넣을" in s)
        assertFalse(Regex("^내 요청:$", RegexOption.MULTILINE).containsMatchIn(s))
        assertTrue("https://x.test/v1/public/schema/import.json" in s && "https://x.test/v1/public/schema/program.json" in s)
        assertTrue("오늘은 2026-12-02" in s && "Asia/Seoul" in s)
        assertFalse(Regex("\\{(SCHEMA_URL|PROGRAM_SCHEMA_URL|TODAY|TZ|UNIT)\\}").containsMatchIn(s))
        assertTrue(s.endsWith("내 요청: 위 조건으로 프로그램을 만들어 줘."))
        assertFalse("먼저 설계 요약" in s) // JSON 모드는 closing 안 씀
    }

    @Test
    fun json_mode_without_data_omits_lines_and_flags_false() {
        val b = build(req(mode = "JSON"), PersonalData())
        assertFalse("[내 정보]" in b.text)
        assertEquals(PromptInclude(false, false, false), b.included)
        // 기구가 0개인 장소도 기구 줄 생략
        val empty = build(req(mode = "JSON"), PersonalData(gym = GymInfo("빈 곳", emptyList(), listOf("BARBELL"))))
        assertFalse("운동 장소" in empty.text)
        assertFalse(empty.included.gym)
        // include 를 끄면 데이터가 있어도 안 넣는다
        val off = build(req(mode = "JSON", include = PromptInclude(oneRm = false, gym = false, programs = false)), PersonalData(bodyWeightKg = 70.0, lifts = listOf(LiftInfo("SQUAT", 100.0, "MEASURED", null))))
        assertFalse("[내 정보]" in off.text || "- 1RM:" in off.text || "체중" in off.text)
    }

    @Test
    fun long_variable_part_trims_machine_list_first() {
        val names = (1..30).map { MachineInfo("기구-%02d-".format(it) + "가".repeat(50), null) }
        val gym = GymInfo("큰 헬스장", names, emptyList())
        val lifts = listOf(LiftInfo("SQUAT", 120.0, "MEASURED", "2026-11-20"))
        // 짧으면 25개까지 + 외 5개
        val short = build(req(mode = "JSON", level = null), PersonalData(lifts = lifts, gym = GymInfo("큰 헬스장", names.map { MachineInfo(it.name.take(8), null) }, emptyList())))
        assertTrue("외 5개" in short.text, short.text)
        // 길면 10개 + 외 20개
        val long = build(req(mode = "JSON", avoid = listOf("SHOULDER"), avoidNote = "가".repeat(300), note = "나".repeat(500), include = PromptInclude(programs = true)),
            PersonalData(bodyWeightKg = 78.0, sex = "MALE", birthYear = 1990, lifts = lifts, gym = gym, programs = List(3) { ProgramInfo("프로그램-$it-" + "다".repeat(50), 6) }))
        assertTrue("외 20개" in long.text, long.text)
        assertTrue("기구-10-" in long.text && "기구-11-" !in long.text)
        // 가변 부분(조건 + 내 정보)은 2,500자 이하
        val cond = long.text.substringAfter("[조건]").substringBefore("[출력]")
        assertTrue(cond.length <= PROMPT_MAX_CHARS + 20, cond.length.toString())
    }

    @Test
    fun validation_fails_with_field_paths() {
        fun field(r: ProgramPromptRequest) = assertFailsWith<ApiException> { r.validated() }.field
        val ok = req()
        assertEquals("mode", field(ok.copy(mode = null)))
        assertEquals("mode", field(ok.copy(mode = "XML")))
        assertEquals("goal", field(ok.copy(goal = null)))
        assertEquals("goal", field(ok.copy(goal = "SPEED")))
        assertEquals("daysPerWeek", field(ok.copy(daysPerWeek = null)))
        assertEquals("daysPerWeek", field(ok.copy(daysPerWeek = 0)))
        assertEquals("daysPerWeek", field(ok.copy(daysPerWeek = 8)))
        assertEquals("weeks", field(ok.copy(weeks = 53)))
        assertEquals("weeks", field(ok.copy(weeks = -1)))
        assertEquals("minutesPerSession", field(ok.copy(minutesPerSession = 19)))
        assertEquals("minutesPerSession", field(ok.copy(minutesPerSession = 181)))
        assertEquals("level", field(ok.copy(level = "GOD")))
        assertEquals("avoid", field(ok.copy(avoid = List(9) { "KNEE" })))
        assertEquals("avoidNote", field(ok.copy(avoidNote = "x".repeat(301))))
        assertEquals("note", field(ok.copy(note = "x".repeat(501))))
        assertEquals("locationId", field(ok.copy(locationId = "not-a-uuid")))
        // 경계값은 통과
        assertNotNull(ok.copy(daysPerWeek = 7, weeks = 52, minutesPerSession = 180, avoidNote = "x".repeat(300), note = "x".repeat(500), avoid = List(8) { "NECK" }).validated())
    }

    @Test
    fun import_prompt_text_fills_all_placeholders_and_ends_with_request_label() {
        val text = t.fillImport(t.importFull, "https://x.test", "2026-12-02", "UTC")
        assertTrue(text.startsWith("너는 내 운동 기록 앱(fitlog)에 넣을 데이터를 만든다."))
        assertTrue(text.endsWith("내 요청:"))
        assertFalse(Regex("\\{(SCHEMA_URL|PROGRAM_SCHEMA_URL|TODAY|TZ|UNIT)\\}").containsMatchIn(text))
        assertTrue("https://x.test/v1/public/schema/import.json" in text && "오늘은 2026-12-02" in text && "표시 단위는 kg" in text)
        assertTrue(Regex("^@@version\n").containsMatchIn("@@version\n${t.version}\n") && Regex("\\d{4}-\\d{2}-\\d{2}\\.\\d+").matches(t.version))
    }
}
