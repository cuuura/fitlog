# 종목–기구 연동 2단계: 기록에 기구 (2026-12-02)

선행: `gym-machine-stage1.md`(gym_machine 표, 세션 location_id·session_exercise machine_id/machine_name 칸과 보존 규칙, user_settings.last_machine). 검토안 https://claude.ai/artifact/RqdYx94DtzJA7vcd5nWbNt 화면 1·2·2-1, 결정 2·3·4·7.

## 1. 서버

### 1-1. 마지막 기구 기억
세션 저장(PUT·sync push·import)으로 `session_exercise.machine_id`가 값으로 저장되고 그 세션에 `location_id`가 있으면, `user_settings.last_machine[locationId][exerciseId] = machineId`로 갱신(세션 시작 시각이 더 최근일 때만). 기구를 지정 안 함(null)으로 저장해도 지우지 않는다.

### 1-2. 계획 응답에 기구
`PlannedExercise`(계획·nextSession·MCP get_plan 공통)에 선택 필드:
- `machine`: `{ id, name, source: "LAST_USED" | "ONLY" | "FIRST" }` — 현재(또는 요청) 장소에서 그 종목에 연결된 기구 중 last_machine → 하나뿐이면 ONLY → position 가장 작은 FIRST. 연결 기구 없으면 생략.
- `machineOptions`: `[{ id, name, weightSteps?, emptyWeightKg?, loadBasis? }]` — 그 장소에서 그 종목에 연결된 기구 전부(앱이 오프라인으로 바꿀 때 단계 내림 계산용). 없으면 생략.
- 처방 단계는 `machine`으로 고른 기구의 단계(1단계 규칙과 같음).
계획 API(`GET /v1/program-instances/{id}/plan` 등 계획을 돌려주는 곳)에 선택 쿼리 `locationId`: 주면 현재 장소 대신 그 장소로 계산(설정은 바꾸지 않음).

### 1-3. 운동 기록 검증
세션 저장 시 machine_id가 있는데 그 기구의 연결 종목에 그 session_exercise 종목이 없으면 → 저장은 하되 연결을 **자동 추가하지 않는다**(사용자가 다른 종목에 잠깐 쓴 경우). 경고 없음.

## 2. 앱

### 2-1. 로컬 DB·동기화
drift schema +1: Sessions.locationId, SessionExercises.machineId·machineName(모두 nullable). 동기화·PUT 본문에 **항상 키를 보낸다**(새 앱은 null도 명시). 서버 응답·pull에서 받음. 1단계 서버의 보존 규칙 때문에 옛 앱과 섞여도 안전.

### 2-2. 운동 화면
- 앱바에 📍 장소 칩(현재 장소 이름, 없으면 '장소'). 누르면 기존 장소 고르기(`pickSessionLocation`). 세션 시작 때 현재 장소를 세션 locationId로 저장, 운동 중 바꾸면 세션 locationId도 바꾸고 아직 기구를 안 고른 카드는 새 장소 기준으로 다시 자동 선택.
- 종목 카드 제목 아래 기구 칩: `기구 <이름> ▾`. 연결 기구 없으면 점선 칩 '기구 선택'. 장소가 없으면 칩 대신 '장소를 정하면 기구를 고를 수 있어요'.
- 자동 선택: 프로그램 회차면 계획의 `machine`, 아니면 그 장소·종목의 마지막 기구(앱 캐시 또는 서버 last_machine을 설정 응답으로 받아 사용 — 설정 GET에 `lastMachine` 포함), 하나뿐이면 그것.
- 기구 칩 아래 "지난번 이 기구: 55 kg × 10, 10, 9"(로컬 DB에서 같은 종목·같은 machineId의 마지막 완료 세션).
- 기구 고르기 시트(FormSheet, 라디오): 이 장소 기구들(단계 요약·최근 무게) / '기구 지정 안 함' / '＋ 이 헬스장에 기구 추가'(온라인만, 오프라인이면 비활성+사유) / 접힌 '다른 헬스장 기구'(고르면 "장소를 ○○로 바꿀까요?").
- 운동 중 변경(끝낸 세트가 있을 때, 화면 2-1): '남은 세트만 새 기구로'(기본: 같은 종목 카드를 바로 아래에 새로 만들고 남은 세트를 옮김, 같은 슈퍼세트 그룹 유지) / '전체를 새 기구로'. 무게: 새 기구로 이 종목 지난 기록이 있으면 그 작업 무게, 없으면 현재 목표를 새 기구 단계로 **앱에서 내림**(core/weight_steps.dart), 미리보기 "55 → 50 kg". 실행 취소(undo.dart).
- 끝낸 세트가 없으면 바로 바꾸고 남은 세트 무게만 위 규칙으로 조정.
- 기존 단계 출처 한 줄(step_note)은 기구 칩과 겹치므로, 기구가 정해진 카드에선 "계산 57 → 50kg"만 남기고 장소·기구 이름은 뺀다.
- 종목 바꾸기(swap) 시 기구는 새 종목 기준으로 다시 자동 선택.
- 세션 요약·지난 기록 상세에 기구 이름(machineName) 표시.

## 3. MCP (도구 43 → 44)

### 3-1. `list_exercise_machines` (읽기, 새 도구)
입력 `{ exerciseId? | exerciseName?, locationId? }`(둘 중 하나 필수, 장소 생략=현재 장소). 출력 `{ exercise{id,name}, location{id,name}|null, machines:[{ id, name, kind, preview(앞 10개), emptyWeightKg?, loadBasis?, isLastUsed, last?: {date, weightKg, reps} }], otherLocations:[{locationId, locationName, machines:[{id,name}]}] }`.

### 3-2. `log_session`·`import_bundle` 세션
- 세션에 `location?: { id } | { name }`, 종목 줄에 `machine?: { id } | { name }`(선택).
- 장소 생략 → 현재 장소. 기구 이름은 그 장소 안에서 대소문자 무시 정확 일치 → 없으면 공백·대소문자 무시 부분 일치가 **하나**일 때만.
- 못 찾음/여럿 → 충돌 `UNKNOWN_MACHINE`(기존 NEEDS_RESOLUTION 틀): `candidates[{id,name}]`, `allowed: ["MAP_TO","CREATE_MACHINE","NO_MACHINE"]`. CREATE_MACHINE은 그 장소에 이름 그대로 기구를 만들고 그 종목을 연결(같은 쓰기 안에서).
- 장소 이름 못 찾음 → `UNKNOWN_LOCATION`(allowed MAP_TO, NO_LOCATION).
- 응답에 `resolved: [{ exercise, machine?: {id,name,locationName}, matchedBy: "ID"|"NAME"|"CREATED" }]`.

### 3-3. 종목 생성 가드
`create_exercise`, `log_session`/`import_bundle`의 새 종목 생성(CREATE) 경로: 새 종목 이름이 **보이는 기존 종목 이름을 포함**하고(공백 무시) 앞뒤에 다른 낱말이 붙었거나, 알려진 브랜드·기구 낱말(해머, hammer, 사이벡스, cybex, 라이프피트니스, life fitness, 테크노짐, technogym, 매트릭스, matrix, 프리코, precor, 너틸러스, nautilus, MAG, 머신, machine, 스미스 제외 아님 등 서버 상수 목록)이 있으면 → 저장하지 않고 충돌 `EXERCISE_LOOKS_LIKE_MACHINE`: `suggested{exerciseId, exerciseName, machineName}`, `allowed: ["USE_EXISTING_WITH_MACHINE","CREATE_ANYWAY"]`. USE_EXISTING_WITH_MACHINE은 기존 종목으로 기록하고 기구를 현재 장소에 만들어(또는 같은 이름 기구 재사용) 연결. 앱(REST) 종목 생성은 대상 아님.

### 3-4. `get_plan`
입력 `locationId?`(설정 안 바꿈). 출력 종목마다 1-2의 `machine`·`machineOptions`(이름만, 단계 생략). 텍스트에 기구 이름.

### 3-5. 안내문(McpRoutes INSTRUCTIONS)
"(기구 등)" 같은 종목=기구 암시 문구를 고치고 추가: "기구·브랜드·그립이 다른 것은 새 종목이 아닙니다. 기본 종목 + machine 으로 기록하세요(list_exercise_machines). 기구를 모르면 machine 을 비우고 지어내지 마세요. 장소를 말하면 location 을 넣고, 안 말하면 현재 장소입니다. 기구가 다르면 무게를 직접 비교하지 마세요."

### 3-6. e2e
list_exercise_machines 호출, log_session 에 machine 이름(성공·UNKNOWN_MACHINE·CREATE_MACHINE), create_exercise '해머 랫풀다운' → EXERCISE_LOOKS_LIKE_MACHINE. 쓰기 한도 주의(별도 연결).

## 4. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 세션에 machine 저장 | last_machine 갱신, 계획 machine.source LAST_USED |
| 계획 locationId=다른 장소 | 그 장소 기구·단계, 설정 currentLocationId 그대로 |
| log_session machine 이름 '해머' 가 두 기구에 부분 일치 | UNKNOWN_MACHINE, 후보 2 |
| CREATE_MACHINE | 기구 생성·연결, resolved.matchedBy CREATED |
| create_exercise '해머 랫풀다운' | EXERCISE_LOOKS_LIKE_MACHINE, suggested 랫풀다운 |
| CREATE_ANYWAY | 종목 생성 |
| 앱: 2세트 끝내고 기구 변경 '남은 세트만' | 카드 둘, 앞 카드 machine 그대로, 새 카드 남은 1세트 |
| 앱: 오프라인 기구 변경 | 단계 내림 무게, 동기화 시 machineId 전송 |
