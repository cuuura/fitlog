# 장소 확장 묶음 1: 기록을 바르게 (2026-12-02)

검토안 https://claude.ai/artifact/L2PV52hYoxYeufPvVSwbYM 묶음 1. 사용자 결정 2026-12-02 "추천대로"(무게 표기 규칙 포함).
선행: `gym-machine-stage1.md`, `gym-machine-stage2.md`. 새 MCP 도구 없음(44개 그대로), 새 필드는 모두 선택(옛 앱·옛 AI 호출 그대로 동작).

## 1. 무게 표기 규칙 (가장 중요)

기록·처방의 `weightKg`는 그 세트의 기구(`machine`)의 `loadBasis`에 따라 뜻이 정해진다.

| loadBasis | weightKg 뜻 | 예 |
| --- | --- | --- |
| `TOTAL` | 빈 무게(봉·썰매)까지 포함한 합계. 바벨과 같은 방식 | 스미스(봉 15) + 한쪽 20 → 55 |
| `PER_SIDE` | **양쪽 원판 합계, 빈 무게 제외** | 레그프레스 한쪽 20×2 → 80 |
| `STACK` | 스택(핀) 숫자 그대로 | 핀 55 → 55 |
| 없음(null)·기구 없음 | 지금처럼 사용자가 말한 숫자 | |

- 저장값은 늘 kg(종목 단위가 LB면 lb→kg 환산, 기존 규칙).
- 종목 쪽 '무게 의미'(AI 처방 강화 3단계)는 한 손(PER_HAND)·보조(ASSISTED)만 다루고 이름도 loadBasis와 다르게 한다. '한쪽'은 기구 쪽에만 둔다.

### 1-1. MCP
- INSTRUCTIONS(McpRoutes)에 추가: "기구의 loadBasis 가 PER_SIDE 면 weightKg 는 양쪽 원판 합계(빈 무게 제외)입니다. '한쪽에 20 두 장'은 80. TOTAL 은 빈 무게 포함 합계, STACK 은 핀 숫자 그대로. 모르면 사용자가 말한 숫자를 그대로 쓰고 지어내지 마세요."
- `log_session`·`import_bundle`의 weightKg 설명에 같은 규칙 한 줄. `get_plan`의 targetWeightKg 설명에도.
- `log_session` 응답 `resolved[]` 항목에 기구가 있고 loadBasis가 있으면 `interpretedAs: { loadBasis, emptyWeightKg?, text }` 추가. text 예: "PER_SIDE: 80kg = 양쪽 원판 합계(한쪽 40kg), 썰매 50kg 제외". AI가 되읽어 확인할 수 있게.
- `list_exercise_machines`·`list_locations` 기구 항목 설명의 loadBasis 문구를 위 표와 같게.

### 1-2. 앱 원판 안내 (`features/session/plate_hint.dart`, `core/plates.dart`)
세트에 기구가 있으면 기구 기준으로 계산(없으면 지금 그대로):
- `TOTAL` + emptyWeightKg e: 한쪽 = (w − e) / 2 를 원판으로. 문구 "봉 e + 한쪽 …".
- `PER_SIDE`: 한쪽 = w / 2. 문구 "한쪽 20×2". 빈 무게는 문구에 "(썰매 50 별도)".
- `STACK`·null: 원판 안내 없음.
MACHINE 타입 종목도 기구가 PER_SIDE/TOTAL이면 안내를 보인다. 원판 목록은 장소 원판(없으면 기본).

## 2. 내보내기·가져오기 왕복 (서버)

### 2-1. JSON 내보내기 (`export/ExportRoutes.kt` buildBundle)
- 최상위 `locations[]`: 삭제 안 된 내 장소 `{ id, name, isDefault?, address?, barKg?, plates?, dumbbells?, equipment?, machines:[{ id, name, kind, exerciseIds[], weightSteps?, emptyWeightKg?, loadBasis?, note? }] }`. 좌표·placeId 는 넣는다(내 데이터 백업). 
- 세션 `location: { id, name }`(있을 때), 세션 종목 `machine: { id, name }`(있을 때, 삭제된 기구도 이름 스냅샷으로).
- schemaVersion 은 1 그대로(선택 필드 추가).

### 2-2. 가져오기 (`importing/*`, 공개 스키마 사본도)
- 최상위 `locations[]` 받기. 각 장소: id 가 내 장소면 그 장소 사용(내용 덮어쓰지 않음) → 아니면 이름(대소문자 무시) 같은 살아 있는 장소 사용 → 없으면 새로 만듦(기구 포함, 기구 exerciseIds 는 번들 종목 매핑을 거친 id). 새로 만든 장소·기구는 import 되돌리기 때 소프트 삭제(이번에 생긴 것만).
- 세션 `location.id`가 번들 locations[] 의 id 면 위에서 정해진 내 장소로 바꿔 끼움. `machine.id`도 같은 방식(새로 만든 기구 id로).
- 분석 단계 요약에 `locations: { reuse, create }`.

### 2-3. 장소 생략 시 규칙 정정 (log_session·import_bundle)
세션 `location`이 없으면: 세션 시작이 **지금부터 36시간 이내**일 때만 현재 장소, 그보다 오래된 기록은 장소 없음. (지난 기록을 한꺼번에 넣을 때 현재 장소가 잘못 붙지 않게.) 앱 CSV 가져오기·Health Connect 가져오기는 장소를 붙이지 않는다.

### 2-4. CSV (`kind=sets`)
머리 끝에 `location,machine` 두 열 추가(이름, 없으면 빈칸). 기존 열 순서 그대로.

## 3. 기록 목록·상세에 장소

### 3-1. 서버
- `SessionSummary`에 `locationId?`, `locationName?`, `locationDeleted?`(삭제된 장소면 true). 이름은 삭제된 장소도 풀어 준다.
- `GET /v1/sessions`에 선택 쿼리 `locationId`(그 장소 세션만). `none`이면 장소 없는 세션만.
- 세션 상세 응답에도 `locationName?`, `locationDeleted?`.
- 장소 소프트 삭제 시 `user_settings.last_machine`에서 그 장소 키 삭제.

### 3-2. 앱·웹
- 기록 목록 행·달력 날짜 시트·세션 상세 머리에 📍 장소 이름(삭제된 장소는 회색 "이름(삭제됨)"). 상세 종목 줄의 기구 이름은 2단계에서 이미 표시.
- 기록 목록에 장소 필터 칩(전체 / 장소들 / 장소 없음). 기기 로컬 DB로 거름(오프라인 가능).
- 웹 기록 표(`web/table/web_table_logic.dart`): `장소`, `기구` 열과 필터, CSV 열.

## 4. 기록 수정에서 장소·기구 고치기 (앱)
`history/session_edit_page.dart`(입력 통일 규칙: 표 + 시트):
- 머리에 '장소' 줄 → 장소 고르기 시트(내 장소들 + '장소 없음').
- 종목 머리에 기구 칩 → 2단계 기구 고르기 시트 재사용(그 세션 장소의 기구, '기구 지정 안 함'). 장소를 바꾸면 그 장소에 없는 기구는 "기구 지정 안 함"으로 바꿀지 묻지 않고 그대로 두되 칩에 '다른 헬스장' 표시.
- 무게는 자동으로 바꾸지 않는다.
- 저장은 기존 PUT(키 항상 보냄). 서버 last_machine 규칙(더 최근 세션만)은 그대로.

## 5. AI가 현재 장소를 알게 (MCP)
- `get_profile` 출력에 `currentLocation?: { id, name, machineCount, equipment[], hasDumbbells }`, `locationCount`. 좌표·주소 없음.
- `list_sessions` 입력 `locationId?`·`locationName?`(이름은 대소문자 무시 정확 일치, 없으면 빈 결과+`note`), 출력 세션마다 `locationName?`.
- `get_session` 출력 `locationName?`, 종목마다 `machineName?`(있으면).
- INSTRUCTIONS 추가: "기록·처방 전에 get_profile.currentLocation 으로 지금 장소를 확인하세요. 사용자가 다른 곳에서 했다고 하면 log_session 에 location 을 넣고, 잠깐 들른 곳이면 save_location 의 makeCurrent 를 쓰지 마세요."
- `save_location` 응답에 makeCurrent 로 바뀌었으면 `previousCurrentLocationId`.

## 6. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| PER_SIDE 기구로 log_session 80 | 저장 80, resolved.interpretedAs.loadBasis PER_SIDE |
| 내보내기 → 새 계정 가져오기 | 장소·기구 생성, 세션 location·machine 이 새 id로 연결 |
| 같은 계정 재가져오기 | 장소 재사용, 새로 안 만듦 |
| 가져오기 되돌리기 | 이번에 만든 장소·기구만 소프트 삭제 |
| log_session 3일 전 세션, location 생략 | 장소 없음 |
| log_session 오늘, location 생략 | 현재 장소 |
| GET /sessions?locationId= / none | 그 장소만 / 장소 없는 것만 |
| 삭제된 장소 세션 | locationName + locationDeleted true |
| 장소 삭제 | last_machine 에서 그 키 사라짐 |
| get_profile | currentLocation 요약, 좌표 없음 |
| CSV sets | 마지막 두 열 location,machine |
| 앱 원판 안내 PER_SIDE 80 | "한쪽 20×2" |
| 앱 기록 수정 장소 변경 | PUT 에 locationId, 무게 그대로 |
