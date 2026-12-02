# 종목–기구 연동 3단계: 기구별 보기 (2026-12-02)

선행: `gym-machine-stage1.md`, `gym-machine-stage2.md`, `location-uses-bundle1.md`(무게 표기 규칙). 검토안 https://claude.ai/artifact/RqdYx94DtzJA7vcd5nWbNt 화면 3. 사용자 결정 "추천안대로".

원칙
- 한 종목 안에서 **기구별로** 기록·그래프·PR을 본다. 기구가 다르면 무게를 직접 비교하지 않는다.
- 기구 묶음 키 = `session_exercise.machine_id`(null = '기구 미지정'). 이름은 `machine_name` 스냅샷(삭제된 기구도 표시).
- **처방·TM·현재 1RM(currentOneRm) 계산은 바꾸지 않는다**(4단계 몫). 1RM 측정에 기구를 붙일 수 있게만 한다.
- 새 필드는 모두 선택. 옛 앱·옛 AI 호출 그대로.

## 1. 서버

### 1-1. 세트 조회에 기구
`loadDoneSets` 등 기록 계산용 세트에 `machineId?`, `machineName?`(그 세트가 속한 session_exercise 값). `RecordPoint`·`ProgressPoint`에 `machineId?`, `machineName?`.

### 1-2. `GET /v1/exercises/{id}/records`
- 선택 쿼리 `machineId`(uuid 또는 `none`=기구 미지정). 주면 그 묶음 세트만으로 bestWeight·bestE1rm·byReps 계산. `currentOneRm`·`latestMeasured`는 쿼리와 무관하게 지금과 같게.
- 응답에 `machines: [{ machineId?, machineName, locationName?, bestWeight?, bestE1rm?, lastAt, sessionCount }]` — 그 종목 기록에 등장한 기구 묶음 전부(기구 미지정 포함, 기록 있는 것만). lastAt 최근 순.

### 1-3. `GET /v1/exercises/{id}/progress`
- 선택 쿼리 `machineId`(`none` 포함).
- 점 단위: (세션, 기구) 하나당 점 하나. 한 세션에서 같은 종목을 두 기구로 했으면 점 두 개(2단계 '남은 세트만' 분리). 쿼리 없을 때도 이 규칙(기구 없는 옛 기록은 세션당 하나로 지금과 같음).
- `isWeightPr`·`isE1rmPr`는 **같은 기구 묶음 안에서** 판정.

### 1-4. PR 판정 규칙 통일
PR = 같은 종목 + 같은 기구 묶음(machine_id, null끼리 한 묶음) 안의 이전 기록을 넘은 세트. 서버 `countPrs`(stats/AnalysisStats.kt)와 진행 점 판정, 앱 `core/pr_calc.dart` 모두 이 규칙. 기구 없는 종목(3대 등)은 지금과 결과 같음.

### 1-5. 세션 비교 (`GET /v1/sessions/{id}/comparison`)
종목마다 이전 세션 찾을 때 **같은 기구 묶음**의 직전 세션을 우선, 없으면 지금처럼 직전 세션 + 항목에 `machineDiffers: true`, `previousMachineName?`.

### 1-6. 1RM 측정에 기구
- `OneRmMeasurement`에 `machineId?`, `machineName?`(응답 시 기구 이름). POST·PUT·sync push/pull·import 에서 받고 저장(보존 규칙: 키 없으면 유지, null 이면 지움). 내 기구인지 확인(아니면 400 `machineId`), 삭제된 기구 허용.
- `currentOneRm`·TM 제안·처방은 지금처럼(기구 무시). 4단계에서 환산 비율로 다룸.
- 내보내기 JSON 1RM에 `machine{id,name}`, CSV one_rm 끝에 `machine` 열.

## 2. MCP (도구 수 44 그대로)
- `get_exercise_records`: 입력 `machineId?` | `machineName?`(장소 무관, 그 종목 기록에 나온 기구 이름 대소문자 무시 정확 → 부분 일치 하나), 출력 `machines[]`(1-2), 점마다 machineName. 못 찾으면 빈 결과 + `note`(후보 이름들).
- `get_exercise_progress`: 같은 입력, 점마다 `machineName?`. 텍스트 요약은 기구별로 나눠 말함.
- `log_one_rm`: 입력 `machine?: {id}|{name}`, `location?`(log_session 과 같은 해석·UNKNOWN_MACHINE 충돌·resolved).
- INSTRUCTIONS 한 줄 보강: "기록·PR·추이는 기구별입니다(get_exercise_records.machines). 서로 다른 기구의 무게를 비교하거나 합쳐 말하지 마세요."
- e2e: get_exercise_records machines·machineName 필터, log_one_rm machine 이름.

## 3. 앱

### 3-1. 종목 기록 화면(그래프·PR)
- 위쪽 칩: `전체` / 기구들(최근 순) / `기구 미지정`(있을 때). 기구가 하나도 없는 종목은 칩 줄 없음(지금과 같음).
- `전체`: 한 선, 점 색 = 기구(범례 "● MAG 78"), 아래 한 줄 "기구가 다르면 무게를 바로 비교할 수 없어요".
- 기구 칩: 그 기구 점만, PR·반복수별 기록도 그 기구 기준.
- PR 영역: 기구별 카드(기구 이름 · 최고 무게 × 횟수 · 장소 이름).
- 데이터: 지금 화면이 쓰는 출처를 그대로 쓰되(서버 API 또는 로컬 DB) machineId 로 거른다. 오프라인이면 로컬 계산.

### 3-2. PR 별·개수
`core/pr_calc.dart` 를 1-4 규칙으로. 기록 목록·달력·홈·요약의 PR 수가 서버와 같아야 함(기존 대조 테스트 갱신).

### 3-3. 비교·정체·TM 제안 주의 문구
- 세션 비교 화면: `machineDiffers`면 그 종목 줄에 "기구 다름(지난번 ○○)" 회색 표시.
- 정체 보기(`analysis/plateau_view.dart`)·TM 제안 시트(`records/tm_suggestion_sheet.dart`): 근거 기록에 기구가 둘 이상 섞였으면 "여러 기구 기록이 섞여 있어요" 한 줄.

### 3-4. 1RM 입력
1RM 입력 시트에 선택 '기구' 칩(현재 장소에서 그 종목에 연결된 기구 + '지정 안 함', 기본 지정 안 함). 1RM 목록에 기구 이름. 로컬 DB 1RM 표에 machineId·machineName(drift +1), 동기화 키 항상 보냄.

### 3-5. 웹
웹 종목 추이·기록 화면도 3-1 칩·점 색(같은 위젯이면 자동).

## 4. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 랫풀다운 MAG 60×8, 해머 75×8 | records.machines 두 개, 각 best |
| records?machineId=MAG | best 60 |
| records?machineId=none | 기구 없는 옛 기록만 |
| 같은 세션 두 기구 | progress 점 두 개 |
| 해머 75 다음 MAG 62 | MAG 62 는 PR(같은 기구 기준) |
| 3대 바벨(기구 없음) | PR·점 결과 전과 같음 |
| 비교: 지난번 다른 기구 | machineDiffers true, previousMachineName |
| 1RM 에 machineId | 저장·조회, currentOneRm 은 변화 없음 |
| 옛 1RM PUT(키 없음) | machineId 유지 |
| MCP get_exercise_records machineName '해머' | 해머 기준 |
| 앱 PR 개수 | 서버 countPrs 와 같음 |
| 앱 기록 화면 칩 | 칩마다 점·PR 바뀜 |
