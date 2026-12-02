# AI 처방 프롬프트 도우미 (2026-12-02)

검토 https://claude.ai/artifact/D4zZe11i9RJVvmJ5RXKABS. 사용자 결정(2026-12-02): **B안** = 문구는 서버가 만들고, 앱·웹은 고르는 화면과 복사·공유만. 같은 문구를 MCP `prompts` 기능으로도 내보낸다. DB 변경 없음, MCP 도구 수 변경 없음.

원칙
- 문구 원본은 서버 리소스 한곳(`server/src/main/resources/prompts/`). 앱에는 문구를 박아 두지 않는다(오프라인 폴백 1개만 예외, 3절).
- 서버는 입력을 **저장하지 않는다**(부상·통증은 건강 정보). 로그에도 자유 입력 문자열은 남기지 않는다(길이만).
- 새 응답 필드·값은 모두 앱이 모르는 값이 와도 깨지지 않게(관용 파싱).

## 1. REST

### 1-1. `POST /v1/ai/program-prompt` (인증 필요, API 버킷)

요청
```json
{
  "mode": "MCP",                 // 필수. MCP(연결된 AI가 도구로 읽고 저장) | JSON(결과 JSON을 앱에 붙여 넣기)
  "goal": "STRENGTH",            // 필수. STRENGTH | HYPERTROPHY | BOTH | GENERAL
  "daysPerWeek": 3,              // 필수. 1~7
  "weeks": 12,                   // 선택. 0 또는 생략 = 끝 없이 반복, 1~52
  "minutesPerSession": 60,       // 선택. 20~180
  "level": "NOVICE",             // 선택. BEGINNER(6개월 미만) | NOVICE(6개월~2년) | INTERMEDIATE(2~5년) | ADVANCED(5년 이상)
  "avoid": ["SHOULDER"],         // 선택. 최대 8개. LOWER_BACK | SHOULDER | KNEE | WRIST | ELBOW | HIP | NECK | ANKLE (모르는 값은 무시)
  "avoidNote": "OHP 때 오른쪽 어깨 통증", // 선택. 300자 이하
  "note": "턱걸이 꼭 넣어 줘",      // 선택. 500자 이하
  "include": { "oneRm": true, "gym": true, "programs": false }, // 선택. 기본 위 값. JSON 모드에서만 내 데이터를 문구에 넣음
  "locationId": "uuid"           // 선택. 기구를 넣을 장소. 생략 = 현재 장소(없으면 기구 줄 생략)
}
```
검증 실패는 기존 `VALIDATION_FAILED`(400, details에 필드 경로).

응답 200
```json
{
  "text": "…복사할 문구 전체…",
  "version": "2026-12-02.1",     // 문구 원본 버전(리소스 파일 맨 위 `@@version`)
  "mode": "MCP",
  "chars": 1234,
  "included": { "oneRm": true, "gym": true, "programs": false } // 실제로 넣은 것(데이터가 없으면 false)
}
```

### 1-2. `GET /v1/ai/import-prompt` (인증 필요)

지금 앱 `import_prompt.dart`가 박아 둔 "AI에게 줄 프롬프트 복사" 문구를 서버로 옮긴다. 쿼리 `tz`(IANA, 선택, 기본 UTC), `today`(YYYY-MM-DD, 선택, 기본 서버가 tz로 계산).
응답 `{ "text", "version", "chars" }`. 문구 = `contracts/v0.3/prompt.md`의 코드 블록 전체(지금 계약이 앱보다 최신)에 `{SCHEMA_URL}`·`{PROGRAM_SCHEMA_URL}`(= `PUBLIC_BASE_URL` 기준 `/v1/public/schema/import.json`·`program.json`)·`{TODAY}`·`{TZ}`·`{UNIT}`(= `kg`)을 채운 것. 끝은 `내 요청:`.

## 2. 문구 구성 (서버 `ai/ProgramPrompt.kt`)

리소스
- `prompts/import-ko.txt`: 1-2 문구 원본(위 prompt.md 코드 블록을 그대로 옮김). 이후 원본은 이 파일이고, prompt.md는 "원문은 server/src/main/resources/prompts/import-ko.txt" 한 줄로 바꾼다(처방 3단계가 prompt.md를 먼저 고친 뒤 rebase하며 반영).
- `prompts/program-ko.txt`: 아래 블록들. 줄 맨 앞 `@@이름`이 블록 시작. `@@version` 블록은 한 줄(버전 문자열).

조립 순서 (`text`)
1. `@@intro`
2. 조건 줄(코드가 만든다, 2-1)
3. MCP 모드: `@@mcp` (+ include.programs면 `@@mcp_programs`) → `@@safety`
4. JSON 모드: 내 정보(코드, 2-2) → `@@json` → `import-ko.txt` 본문 중 첫 줄(역할 문장)과 마지막 `내 요청:` 줄을 뺀 규칙 줄 → `@@safety`
5. 마지막 줄 `@@closing`

### 2-1. 조건 줄
```
[조건]
- 목표: 근력 (최대 근력 향상, 낮은 반복·높은 강도 위주)
- 주당 3회, 한 번에 60분 이내, 12주 (끝나면 멈춤)   ← weeks 0이면 "기간 없이 반복"
- 경력: 초급(6개월~2년)
- 피할 곳: 어깨. 자세히: …avoidNote… 
- 추가 요청: …note…
```
목표 설명: STRENGTH "근력 (최대 근력 향상, 3~6회 위주의 무거운 세트)", HYPERTROPHY "근비대 (근육량, 6~15회 위주, 부위별 주당 10~20세트)", BOTH "근력과 근비대 (무거운 주 운동 + 중간 반복 보조 운동)", GENERAL "체력·건강 (전신 고르게, 무리 없는 강도)". 부위 이름: 허리·어깨·무릎·손목·팔꿈치·고관절·목·발목. 없는 항목의 줄은 뺀다. avoidNote·note는 줄바꿈을 공백으로 바꾸고 앞뒤 공백 제거.

### 2-2. 내 정보 (JSON 모드만, include에 따라)
```
[내 정보]
- 체중 78kg, 남성, 1990년생                              ← get_profile과 같은 원천, 없는 값은 생략
- 1RM: 스쿼트 120kg(실측, 2026-11-20), 벤치프레스 85kg(기록 추정), 데드리프트 150kg(환산)   ← strengthSummary(uid)의 lifts, 값 없는 종목 생략
- 운동 장소 '동네 헬스장' 기구: 레그프레스(양쪽 원판 합계 표기), 랫풀다운, …(최대 25개, 넘으면 "외 N개") / 장비: 바벨, 덤벨 …
- 진행 중 프로그램: 5x5 초급(6주차) …                     ← ACTIVE 인스턴스 이름·주차, 최대 3개
```
기구 줄: 장소 이름, 기구 이름(loadBasis가 PER_SIDE면 "(양쪽 원판 합계 표기)", STACK이면 "(핀 숫자)"), 장소가 가진 장비 코드가 있으면 한국어 이름으로. 장소가 없거나 기구가 0개면 기구 줄 생략, `included.gym=false`.
2,500자를 넘으면 기구 목록을 먼저 줄인다(10개 + "외 N개").

### 2-3. `program-ko.txt` 블록 원문 (구현은 이 문장을 그대로 쓴다)

```
@@version
2026-12-02.1
@@intro
너는 내 근력 운동 프로그램을 짜 주는 코치다. 결과는 내 운동 기록 앱 fitlog에 들어간다. 아래 조건에 맞춰 프로그램을 설계하고, 모르는 정보는 지어내지 말고 나에게 물어본다.
@@mcp
[fitlog 도구 사용 순서]
1. get_profile, get_strength_summary, list_locations(compact: true)로 내 체중·1RM·현재 헬스장 기구를 먼저 읽는다.
2. 종목은 search_exercises로 찾는다. 같은 동작의 기구·그립 차이는 새 종목이 아니다. 현재 헬스장에 없는 기구가 필요한 종목은 쓰지 않는다.
3. 프로그램 정의를 만들면 validate_program으로 검증하고, preview_program(locationId 포함)으로 앞 6회차 처방을 계산한다. locationCheck.unavailable에 종목이 있으면 alternatives에서 골라 바꾼다.
4. 저장하기 전에 주별 표(요일, 종목, 세트×횟수, 무게와 그 근거)를 나에게 보여 주고 동의를 받는다. 동의 없이 저장하지 않는다.
5. 동의하면 create_program으로 저장하고 start_program으로 시작한다. 내 1RM을 알면 oneRm으로 넘겨 서버가 무게를 계산하게 한다. 작업 무게는 1RM이 아니다.
6. 무게가 막히면(WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY 등) override를 쓰지 말고 이유를 설명한 뒤 나에게 묻는다.
@@mcp_programs
7. list_program_instances로 진행 중인 프로그램을 확인하고, 요일과 부위가 겹치지 않게 하거나 바꿀지 나에게 묻는다.
@@json
[출력]
- 결과는 fitlog 가져오기용 JSON 하나로 낸다. 형식 규칙은 아래와 같다.
- 내 1RM이 있으면 작업 무게 종목은 lifts.<key>.startPercent 또는 세트의 rir로 의도를 적는다. 1RM을 작업 무게로 쓰지 않는다.
- 위 기구 목록에 없는 기구가 필요한 종목은 쓰지 않는다.
@@safety
[안전]
- 피할 곳이 있으면 그 부위에 통증을 줄 수 있는 동작은 빼고 대체 종목을 쓰며, 무엇을 왜 바꿨는지 짧게 알려 준다.
- 진단이나 치료 조언은 하지 않는다. 통증이 계속되면 전문가 상담을 권한다.
@@closing
먼저 설계 요약(주당 일정, 단계, 증량 방식)을 짧게 보여 줘.
```
JSON 모드의 `@@closing`은 쓰지 않는다(가져오기 규칙이 "JSON 하나만 출력"이므로). 대신 끝에 `내 요청: 위 조건으로 프로그램을 만들어 줘.`

## 3. MCP `prompts`

- `initialize` capabilities에 `"prompts": { "listChanged": false }` 추가(기존 `tools` 유지). **INSTRUCTIONS는 고치지 않는다**(처방 3단계 소유).
- `prompts/list` → `{ "prompts": [ { "name": "make_program", "title": "운동 프로그램 만들기", "description": "목표·주당 횟수·기간·피할 곳을 받아 Fitlog에 맞는 프로그램을 설계하고, 검증·미리보기 후 동의를 받아 저장하는 순서를 안내합니다. / Design a program for Fitlog: validate, preview, confirm, then save.", "arguments": [...] } ] }`
  - arguments(모두 문자열, MCP 사양): `goal`(필수 아님, 설명 "근력|근비대|둘 다|체력 또는 STRENGTH|HYPERTROPHY|BOTH|GENERAL, 기본 근력"), `days_per_week`("1~7, 기본 3"), `weeks`("0=반복, 1~52"), `minutes`, `level`("입문|초급|중급|상급"), `avoid`("피할 부위·통증, 자유 입력"), `note`("추가 요청").
- `prompts/get` `{name:"make_program", arguments}` → `{ "description": "...", "messages": [ { "role": "user", "content": { "type": "text", "text": <MCP 모드 문구> } } ] }`.
  - 인자는 관대하게: goal은 한국어·영어 둘 다, 숫자는 범위 밖이면 기본값, `avoid`는 쉼표·공백으로 나눠 아는 부위(허리·어깨·무릎·손목·팔꿈치·고관절·목·발목 및 영어)는 `avoid`로, 전체 원문은 `avoidNote`로.
  - 없는 name → JSON-RPC `-32602`.
- 읽기 권한이면 충분. 호출 한도는 tools와 같은 `callLimiter`. trace의 tool 칸에 `prompt:make_program`.
- 데이터는 문구에 넣지 않는다(MCP 모드는 AI가 도구로 읽음).

## 4. 앱·웹 (Flutter, 웹 빌드 공용)

- 새 화면 `features/ai_prompt/program_prompt_page.dart`(+ 필요하면 같은 폴더 파일들), 경로 `Routes.aiProgramPrompt = '/ai/program-prompt'`.
- 폼: 넣는 방식(MCP 연결 / JSON 붙여넣기), 목표(4), 주당 횟수(1~7, 기본 3), 기간(4·8·12주·반복, 기본 12), 한 번 시간(45·60·75·90분, 기본 60), 경력, 피할 곳(8개 칩) + 자세히, 추가 요청, 넣을 내 정보(JSON 모드에서만: 1RM·현재 헬스장 기구·진행 중 프로그램). core/ui 공통 부품과 `ui-consistency` 규칙을 따른다.
- 넣는 방식 기본값: AI 연결이 1개 이상이면 MCP, 없으면 JSON.
- 값이 바뀌면 0.4초 뒤 서버에 다시 요청해 미리보기(글자 수 함께). 오프라인·오류면 "서버에 연결되면 만들 수 있어요" + 다시 시도.
- 버튼: 복사(스낵바), 공유(share_plus, 웹에서는 숨김). 폼 위에 한 줄 안내 "복사한 내용은 내가 쓰는 AI 서비스로 보내져요. 피할 곳은 원할 때만 적어 주세요."
- MCP 모드 결과 아래 안내: "Claude·Gemini에서는 Fitlog 연결의 'make_program' 프롬프트로도 불러올 수 있어요." JSON 모드: "AI가 준 JSON은 [JSON 붙여넣기로 가져오기]에 붙여 넣으세요"(그 화면으로 가는 링크).
- 입구 3곳(각 한 줄): AI 연동 화면(`ai_hub_page.dart`) 타일 "AI에게 프로그램 만들어 달라기", 프로그램 추가 시트(`program_add_sheet.dart`) 한 줄, (웹은 같은 프로그램 화면을 쓰므로 추가 시트 입구로 충분).
- 가져오기 화면의 프롬프트 복사: `GET /v1/ai/import-prompt`를 먼저 쓰고, 실패하면 지금 `import_prompt.dart` 문구로 복사(폴백). `import_prompt.dart`의 문구 갱신은 하지 않는다(처방 3단계 뒤 정리).
- 메모리 저장소(테스트용)는 간단한 고정 문구를 돌려준다. drift 변경 없음.

## 5. 테스트

- 서버 단위: 목표·기간·피할 곳 조합별 조건 줄, MCP/JSON 블록 순서, include 데이터 없을 때 생략·included=false, 2,500자 줄이기, 검증 실패, prompts/list·get(인자 관대 파싱, 모르는 name -32602), import-prompt 채움.
- e2e `run.py`: initialize capabilities.prompts 확인, prompts/list, prompts/get make_program(문구에 `validate_program`·`preview_program` 포함), REST 두 개.
- 앱: 위젯 테스트(기본 모드 선택, 요청 본문, 복사), 계약 상수 테스트가 있으면 경로 추가.

## 6. 겹치는 파일

`mcp/McpRoutes.kt`(처방 3단계가 먼저), `contracts/v0.3/prompt.md`·`import_prompt.dart`(처방 3단계 뒤 정리), `Application.kt`(라우트 한 줄), `e2e/run.py`, `core/routes.dart`, `l10n/*.arb`, `api_client.dart`·저장소 파일(끝에 추가), `program_add_sheet.dart`(한 줄).
