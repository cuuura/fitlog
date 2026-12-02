# 장소 확장 묶음 2·3: 시작 전에 장소 맞추기 + 정리 (2026-12-02)

검토안 https://claude.ai/artifact/L2PV52hYoxYeufPvVSwbYM 묶음 2·3. 사용자 결정 "추천대로". 선행: location-uses-bundle1.md, gym-machine-stage1~3.md.
새 MCP 도구 없음(44), 새 필드는 모두 선택. 처방 계산·엔진·Strength.kt 는 바꾸지 않는다(다른 스레드 영역).

'이 장소에서 가능' 판정(공통 규칙 A)
- 종목이 그 장소에서 **가능** = 그 장소에 이 종목이 연결된 기구가 있음(`atLocation: "MACHINE"`) 또는 종목 equipment 가 모두 장소 equipment 에 있음(`"EQUIPMENT"`). 장소 equipment 가 비어 있으면 판정 안 함(`null`, 모름).
- 기구 등록은 덜 됐을 수 있으므로 **거르지 않고 정렬·표시만** 한다(막지 않음).

## 1. 묶음 2

### 1-1. 홈·시작 미리보기 장소 칩 (앱)
- 홈 오늘 카드 위(`home/home_page.dart`)와 시작 미리보기 시트(`session/start_preview_sheet.dart`)에 📍 칩(현재 장소 이름, 없으면 '장소'). 누르면 기존 장소 고르기 → `setCurrentLocation`(계획 다시 읽음). 장소가 0개면 칩 대신 숨김.
- 미리보기 시트는 바뀐 장소 기준 처방으로 즉시 갱신.

### 1-2. '지난번 값' 같은 장소·기구 우선 (앱)
`session_controller` 의 지난 기록 채우기(`lastSessionForDay`, `previous_match.dart`, 참고 앱 A '지난번' 칩): 후보 순서 = 같은 종목·같은 machineId → 같은 장소(locationId) → 지금과 같음(아무 곳). 로컬 DB만(오프라인 가능). 다른 장소 기록을 쓸 때는 '지난번' 칩 옆에 작은 "다른 장소" 표시.

### 1-3. 후보에 "이 헬스장에 있음" (서버·앱·MCP)
- 서버: 보조운동 추천(`recommend/AccessoryRecommend.kt`), 슬롯 후보(`program/instance/SlotChoice.kt`), 종목 목록·검색(`exercise/ExerciseRoutes.kt` ~:145)이 현재(또는 `locationId` 쿼리) 장소 기준 규칙 A 로 `atLocation: "MACHINE"|"EQUIPMENT"|null` 를 각 항목에 넣고, 정렬 동점일 때 MACHINE > EQUIPMENT > null 순으로 올린다(기존 점수 우선). `machineNames?: [..]`(그 장소 연결 기구 이름, 최대 3).
- MCP `search_exercises`·`recommend_accessories`: 입력 `locationId?`(생략=현재 장소), 출력 항목 `atLocation`, `machineNames`. 텍스트에 "이 헬스장에 있음".
- 앱: 보조 추천·슬롯 후보·종목 고르기(`exercise_picker_page.dart`) 행에 배지 '이 헬스장'(MACHINE) / '장비 있음'(EQUIPMENT). `locations_logic.dart exerciseAvailableAt` 을 규칙 A 로(기구 연결도 가능으로).

### 1-4. 프로그램 시작 전 '여기서 못 하는 종목' (서버·앱·MCP)
- 서버 시작 미리보기(`InstanceRoutes.kt` ~:369, 이미 `locationId` 받음)와 MCP `preview_program`·`validate_program`·`start_program`: 입력 `locationId?`(생략=현재 장소), 출력 `locationCheck?: { locationId, locationName, unavailable: [{ liftKey?, exerciseId, exerciseName, reason: "NO_EQUIPMENT", missing: [codes], alternatives: [{exerciseId, name, atLocation}] }] }`. 판정은 규칙 A 가 false 인 종목만(null=모름은 넣지 않음). alternatives 는 같은 주동근·가능한 종목 최대 3.
- `start_program` 은 막지 않는다. `warnings` 에 `NOT_AVAILABLE_HERE`(종목 이름들) 추가.
- 처방 3단계의 `scenario`(preview_program)와 같은 함수이므로 **입력·출력 필드만 더하고 기존 계산 경로는 건드리지 않는다**.
- 앱: 프로그램 시작 화면에 장소 줄과 "이 헬스장에 없을 수 있는 종목 2개" 카드 → 펼치면 종목별 대체 후보(누르면 그 슬롯/종목 교체, 기존 교체 흐름 재사용). `program_start_page.dart`·`start_cards.dart` 에는 **새 위젯 파일을 한 줄로 끼운다**.
- INSTRUCTIONS 한 줄: "다른 헬스장에서 할 프로그램이면 preview_program 에 locationId 를 넣어 locationCheck.unavailable 를 사용자에게 알려 주세요."

## 2. 묶음 3

### 2-1. 장소 복제
- REST `POST /v1/locations/{id}/copy` 본문 `{ name, makeCurrent? }` → 201 새 장소(지도 위치·주소는 비움, 원판·덤벨·장비·기구 전부 새 id 로 복사, 기구 종목 연결 유지). 장소 개수 한도 그대로.
- MCP `save_location` 입력 `copyFromLocationId?`(새 장소 만들 때만, 이름 필수).
- 앱: 장소 상세 앱바 ⋮ '복제' → 이름 입력 시트(FormSheet) → 새 장소 상세로 이동.

### 2-2. AI 장소 저장 다듬기 (MCP)
- `save_location.equipment` 스키마에 enum(EQUIPMENT_CODES) 과 한국어 뜻 목록.
- `provider` 설명을 search_gyms 안내와 맞춤("search_gyms 결과로 저장할 땐 KAKAO 와 placeId 를 그대로").
- 설명에 "잠깐 들르는 곳이면 makeCurrent 쓰지 말고 log_session.location 만".

### 2-3. 이미 끝난 것
장소 삭제 시 last_machine 정리, 가져온 옛 기록 장소 규칙(36시간)은 묶음 1에서 완료. 비교·정체 주의 문구는 기구 3단계에서 완료.

## 3. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 기구 연결된 종목 추천 | atLocation MACHINE, 동점에서 위 |
| 장소 equipment 비어 있음 | atLocation null, 순서 전과 같음 |
| preview_program 덤벨만 장소 + 바벨 스쿼트 | unavailable 에 스쿼트, alternatives |
| start_program 같은 상황 | 시작됨, warnings NOT_AVAILABLE_HERE |
| preview_program scenario 와 locationId 같이 | 두 결과 모두 |
| 장소 복제 | 기구 새 id, 연결 유지, 원본 그대로 |
| save_location copyFromLocationId | 같음 |
| 앱 '지난번' 같은 기구 기록 우선 | 다른 장소 최신 기록보다 같은 기구 기록 |
| 앱 홈 장소 칩 변경 | 현재 장소 바뀜, 미리보기 무게 갱신 |
| 앱 시작 화면 못 하는 종목 카드 | 대체 누르면 교체 |
