# AI 처방 검증 1단계: 막기·종목별 중량 단계·계산 근거 (2026-12-02)

배경: GPT가 제안한 서버·MCP 개선안 검토(https://claude.ai/artifact/Pun4o59DmWSXesKYqD7agi) 중 사용자가 승인한 1단계.
사용자 결정: (a) **AI(MCP) 쓰기만 차단**하고 override 사유로만 통과, 앱에서 직접 넣는 무게는 지금처럼 경고만 (b) 중량 단계는 **종목마다 하나** (헬스장별은 나중) (c) 어시스트·무게 의미(한 손·한쪽)는 3단계.

모든 새 필드는 **선택**이다. 옛 APK·옛 AI 호출이 그대로 동작해야 한다. 응답에 새 필드를 넣기 전에 앱 DTO가 모르는 필드를 무시하는지 확인한다.

선행 계약: `start-from-1rm.md`(1RM 역산·tooHeavy·nextSession), `weight-unit.md`(종목별 단위, 저장은 kg).

## 1. 종목별 중량 단계 (weight steps)

### 1-1. 저장

- DB V21: `user_settings.exercise_weight_steps jsonb NOT NULL DEFAULT '{}'`. 키 = 종목 id, 값 = 단계 프로필.
- 설정 API(`GET/PUT /v1/me/settings`)에 `exerciseWeightSteps` 맵. `exerciseUnits`와 같은 **merge-patch**(값 `null` = 그 종목 삭제, 보낸 키만 바뀜). 동기화 대상 아님(설정과 같음).

```json
{
  "unit": "KG",              // 아래 숫자들의 단위 KG|LB. 기본 = 그 종목 표시 단위
  "mode": "STEP",            // STEP | SEGMENTS | LIST
  "step": 5,                 // STEP: 증량 단위
  "min": 15,                 // 선택: 가장 가벼운 값(STEP·SEGMENTS). LIST는 목록 최솟값
  "max": 170,                // 선택: 가장 무거운 값
  "segments": [ {"from": 15, "to": 50, "step": 5}, {"from": 60, "to": 170, "step": 10} ],
  "values": [10, 12, 14, 16]  // LIST: 가능한 무게 목록(덤벨 등)
}
```

검증(400 VALIDATION, 필드 경로 포함): mode별 필수(STEP→step>0, SEGMENTS→1~10개·from<to·step>0·구간 겹침 없음·오름차순, LIST→1~60개 양수), min≤max, 숫자는 0~1000, 소수 둘째 자리까지.

유효 무게 집합 V:
- STEP: `min + k·step`(min 없으면 0 기준, 즉 step의 배수), max 이하.
- SEGMENTS: 각 구간 `from + k·step ≤ to`의 합집합.
- LIST: values.
- 이 값들은 프로필 unit 기준이고 비교는 kg로 바꿔 한다(lb면 `× 0.45359237`, 비교 허용 오차 0.01kg).

### 1-2. 처방에 적용 (엔진)

- `EngineSettings.weightSteps: Map<exerciseId, WeightStepProfile>`(Replay `engineSettings`가 채움).
- 프로필이 있는 종목은 계획 무게(본세트·워밍업·백오프·드롭·derive·디로드 후 회차 전부)를 **원래 반올림 대신** 아래로 정한다:
  - raw = 엔진이 반올림 전 계산한 kg(`base × value + add`, RPE 하중 포함).
  - 결과 = V에서 **raw 이하 중 가장 큰 값**(안전 쪽 내림). raw가 V의 최솟값보다 작으면 최솟값.
  - Fixed 하중(`load.kg`)과 맨몸(0)은 바꾸지 않는다.
  - 바벨 봉 무게 하한은 프로필이 있으면 적용하지 않는다(프로필이 우선).
- 프로필이 없는 종목은 **지금과 완전히 같다**(가까운 값 반올림, 최소 원판, lb 격자).
- 상태 값(TM·working·e1rm)과 증량 규칙(incrementKg)은 바꾸지 않는다. 예: 작업 무게 52.5, STEP 5 → 처방 50. 다음 증량으로 55가 되면 55.
- `PlannedSet.rawWeightKg`(선택): 프로필로 무게가 바뀐 세트만, 반올림 전 값(소수 둘째 자리).
- `Feasibility.floorToPlate`(maxKgForReps 내림)도 프로필이 있으면 V에서 내림.

### 1-3. MCP

- 새 도구 `set_exercise_weight_steps`: 입력 `{ steps: { "<exerciseId>": 프로필 | null } }`(merge-patch). 응답: 바뀐 종목 프로필과 각 종목 V의 앞 10개 값 미리보기. 설명: "기구마다 실제로 고를 수 있는 무게(핀 머신 5kg 단위, 구간별 단위, 덤벨 목록). 처방은 이 값 중 계산값 이하로 내림."
- `get_profile`(또는 설정을 돌려주는 곳)에 `exerciseWeightSteps` 포함.
- e2e/run.py에 호출 케이스 추가(규칙상 필수).

## 2. AI 쓰기 차단과 override

### 2-1. 대상

MCP `start_program`, `adjust_program_instance`, `edit_program_instance`. REST·앱은 대상 아님(지금처럼 경고만). `import_bundle`의 `startPrograms`는 1단계에서 제외(가져오기 충돌 구조가 달라 2단계에서 다룸).

### 2-2. 판정

저장 직전(같은 트랜잭션 안)에 바뀐 인스턴스의 **다음 회차부터 3회차**(get_plan과 같은 계산)를 만들고 Feasibility를 붙인다. 아래면 **차단**:

- tooHeavy 세트가 있고, 그 종목 현재 1RM 출처가 `MEASURED`·`CALCULATED`·`ESTIMATED` 중 하나(→ 신뢰 1RM). 출처가 `INFERRED`(3대 비율 유추)면 차단하지 않고 지금처럼 경고만.

차단하면 트랜잭션을 되돌리고(아무것도 저장 안 함) MCP 도구 오류(`isError: true`)를 돌려준다. structuredContent:

```json
{
  "error": "WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY",
  "message": "...(한국어 / English)",
  "violations": [{
    "liftKey": "chest_press", "exercise": "체스트 프레스", "session": 1, "setIndex": 0,
    "path": "/working/chest_press",
    "weightKg": 104, "reps": 8, "oneRmKg": 104, "oneRmSource": "ESTIMATED",
    "maxKgForReps": 80, "suggested": { "working": 75 }
  }],
  "howToFix": "oneRm 으로 1RM 을 넘기거나 suggested 값을 쓰세요. 사용자가 일부러 원하면 override: {reason} 를 함께 보내세요."
}
```

`suggested`: 그 키를 oneRm으로 넣었을 때 서버가 채울 tm/working 값(1RM × startPercent, 반올림 포함).

### 2-3. 입력 충돌

같은 키가 `oneRm`과 `tm`/`working`에 **둘 다** 있고, 명시값이 oneRm으로 계산한 값과 5% 넘게 다르면 → 차단 오류 `CONFLICTING_WEIGHT_INPUT`(`violations[{liftKey, path, given, fromOneRm}]`). 5% 이내면 명시값을 쓰고 지금처럼 진행.

### 2-4. override

네 도구에 선택 입력 `override: { reason: string(1~200) }`. 있으면 2-2·2-3 차단을 건너뛰고 저장한다. 응답 `warnings`는 그대로 싣고, 추가로 `overridden: { reason, codes: [...] }`를 넣는다. 사유는 서버 로그(INFO, 사용자 id·도구·코드·사유)에 남긴다(변경 이력 테이블은 2단계).

도구 설명에 "사용자가 명시적으로 원할 때만 override 를 쓰고, 그 사실을 사용자에게 말할 것"을 넣는다.

## 3. 계산 근거와 표시 무게

### 3-1. nextSession 세트

`nextSession.exercises[].sets[]`에 선택 필드:
- `displayWeight`(number), `displayUnit`("KG"|"LB"): 그 종목 표시 단위 값. LB면 `kg / 0.45359237`를 소수 첫째 자리로.
- `rawWeightKg`: 1-2의 값(있을 때만).

같은 필드를 MCP `get_plan` 응답 세트에도 넣는다.

### 3-2. basis (리프트 키별)

`start_program`·`adjust_program_instance` 응답에 `basis: [...]`(이번 호출에서 값이 정해진 키만):

```json
{
  "liftKey": "chest_press", "needs": "WORKING", "valueKg": 75,
  "oneRmKg": 104, "oneRmSource": "INPUT",          // INPUT(이번 oneRm) | MEASURED | CALCULATED | ESTIMATED | INFERRED | null
  "percent": 0.732, "percentSource": "REPS_RIR",    // LIFT_START_PERCENT | PROGRAM_WORKING_PERCENT | TM_PERCENT | REPS_RIR | CAPPED_TO_REPS_RIR | E1RM
  "formula": "EPLEY", "reps": 8, "rir": 3, "rirSource": "SET",   // SET | LIFT | PROGRAM | DEFAULT
  "rawKg": 76.13, "roundedKg": 75, "rounding": "STEP_PROFILE"    // NEAREST_PLATE | LB_GRID | STEP_PROFILE
}
```

`reps`는 역산에 쓴 값(범위면 윗값, AMRAP이면 reps). `CAPPED_TO_REPS_RIR`는 명시 비율이 한계를 넘어 무시된 경우(start-from-1rm.md 5절). 직접 입력(`working: {..}`)만 받은 키는 `oneRmKg` 등 없이 `valueKg`와 `percentSource: null`.

## 4. RIR 기본값과 공식

- `ProgramDefinition.defaultRir`(선택, 0~5)와 `Lift.rir`(선택, 0~5) 추가. 역산과 `PlannedSet.targetRir`에서 우선순위: **세트 rir > 리프트 rir > 프로그램 defaultRir > 기본 2**. 표시용 `targetRir`는 세트 rir가 없고 리프트·프로그램 값이 있으면 그 값을 넣는다.
- JSON 스키마(`contracts/v1.2/program.schema.json`, 서버 리소스 사본)와 검증기에 두 필드 추가.
- 역산·한계(`workingLimit`, `maxKgForReps`)는 **사용자 e1rm 공식**(EPLEY·BRZYCKI·LOMBARDI)의 역함수를 쓴다. 공식을 모르는 곳(순수 함수 기본값)은 EPLEY.
  - EPLEY: `1 / (1 + r/30)`, BRZYCKI: `(37 - r) / 36`(r ≥ 37이면 EPLEY로), LOMBARDI: `r^-0.1`. r ≤ 1이면 1.0.
- `programWarnings`도 같은 공식을 받는다(기본 EPLEY).

## 5. 앱

- 종목 기록 화면 앱바와 세션 운동 카드 메뉴에 **'중량 단계'** 시트: 모드(단위 / 구간 / 목록) 선택, 숫자 입력(종목 표시 단위), 미리보기 줄("15 · 20 · 25 … 50 · 60 · 70"), 저장·지우기. 저장은 설정 merge-patch `exerciseWeightSteps`.
- 무게 ± 버튼(−5 −1 −0.5 / +0.5 +1 +5)은 사용자 결정대로 **그대로** 둔다.
- 프로그램 회차 화면은 서버 계획 값을 그대로 쓰므로 추가 작업 없음. 다만 오프라인 대체 계산이 있으면 프로필을 반영하지 않아도 된다(다음 동기화 때 서버 값으로 맞춰짐).

## 6. 회귀 테스트

| 테스트 | 기대 |
| --- | --- |
| MCP start_program working 104, 1RM 104(ESTIMATED), 6~8회 | 오류 WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY, DB 변화 없음, suggested.working 있음 |
| 같은 호출 + override.reason | 저장, warnings TOO_HEAVY, overridden |
| 1RM이 INFERRED뿐 | 차단 없이 경고 |
| oneRm 104 + working 100 같은 키 | CONFLICTING_WEIGHT_INPUT / working 76 이면 통과 |
| REST(앱) 시작 같은 값 | 지금처럼 저장 + 경고 |
| 라잉 레그컬 SEGMENTS(15~50/5, 60~170/10), raw 57 | 50, rawWeightKg 57 |
| 랫풀다운 LB STEP 5 min 30 max 230, raw 59kg(130.07lb) | 130lb(58.97kg), displayWeight 130 LB |
| 덤벨 LIST [10,12,14], raw 13.6 / raw 8 | 12 / 10 |
| 프로필 없는 종목 | 기존 테스트 전부 그대로 통과 |
| RIR 우선순위 세트>리프트>프로그램>2 | 역산 percent 차이 확인 |
| BRZYCKI 사용자 역산 | (37-r)/36 사용 |
| set_exercise_weight_steps 잘못된 구간(겹침) | 400 + 경로 |
| e2e: set_exercise_weight_steps 호출 | 통과 |
