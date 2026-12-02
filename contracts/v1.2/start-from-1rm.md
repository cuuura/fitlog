# 시작 무게를 1RM 기준으로 (2026-12-01)

사용자 사례: AI(MCP)가 종목 1RM(104kg 등)을 `working`(작업 무게)에 그대로 넣어 "104kg × 6~8회"가 처방됨. 사용자 결정: 1RM을 기준으로 계산하고, 프로그램 의도(횟수·RIR)를 반영하며, 말이 안 되는 처방은 막는다.

모든 새 필드는 **선택**이다. 앱 DTO·옛 클라이언트는 없어도 동작해야 한다.

## 1. 시작 비율(start percent): 1RM → TM·작업 무게

키 하나(TM 또는 WORKING)의 시작 비율 `p`는 아래 순서로 정한다. `engine/StartWeights.kt`의 순수 함수 `startPercent(def, key, needs): Double`.

1. `lifts.<key>.startPercent`(새 필드, 0.3~1.0)가 있으면 그 값.
2. TM: `tmPercent`(기본 0.9). E1RM: 1.0.
3. WORKING: 프로그램 정의에 `workingPercent`가 **명시**돼 있으면 그 값. (`ProgramDefinition.workingPercent`를 `Double? = null`로 바꾸고, 기존에 0.8을 기대하던 곳은 `?: 0.8`.)
4. WORKING이고 명시가 없으면 **목표 횟수·RIR 역산**: 그 키를 WORKING 하중으로 쓰는 세트(워밍업·드롭 제외, 첫 주 기준 weekly[0] 적용)마다
   `limit = 1 / (1 + (R + rir) / 30) / value` (R = `repsMax ?: reps`, AMRAP이면 reps, rir = 세트의 `rir ?: 2`, value = `load.value`)
   를 구해 **가장 작은 값**을 쓴다. 0.5~0.9로 자른다(clamp). 해당 세트가 없으면(STAGES 등) 0.8.
   - 예: 탑세트 6~8회 RIR 3(value 1.0) → 1/(1+11/30) = 0.732. 1RM 104kg → 76.1 → 2.5 단위 75kg.
   - 예: 5×5(명시 없음) → 1/(1+7/30) = 0.811.

`SetSpec.rir`(새 필드, 정수 0~5): 그 세트의 목표 여유 횟수. 계산(4번)과 계획 응답(`PlannedSet.targetRir`)에 쓴다. RPE 하중(`load.type = RPE`)과는 별개다.

제안 API `GET /v1/programs/{id}/suggest`의 `percent`와 `suggestedKg`는 이 `p`를 쓴다(기존 TM·WORKING 고정 비율 대체).

## 2. 실행 가능성(feasibility)

`engine/StartWeights.kt`: `maxKgForReps(oneRmKg, reps): Double = oneRmKg / (1 + reps / 30.0)` (reps ≤ 1이면 oneRmKg).
세트가 **너무 무겁다**(tooHeavy) = 워밍업 아님 && 무게 있음 && 그 종목의 현재 1RM(`currentOneRm`, 실측·환산·추정·유추 모두)을 알고 && `targetWeightKg > maxKgForReps(1RM, targetReps) × 1.025`.

- 계획 응답(`GET /v1/program-instances/{id}/plan`, 그리고 인스턴스 상세에 계획이 실리는 곳)의 `PlannedSet`에 선택 필드:
  - `tooHeavy: true`(해당할 때만), `maxKgForReps: number`(그 횟수로 가능한 최대 추정 무게, 원판 단위로 내림)
  - `targetRir: number`(SetSpec.rir가 있을 때만)
- 엔진(순수 계산)은 1RM을 모르므로 **라우트 층에서 계획을 만든 뒤 덧붙인다**(공용 함수 하나, MCP도 같이 씀).

## 3. 가져오기·MCP: 1RM 입력과 결과 처방

- `startPrograms[]`(import 스키마)와 MCP `start_program`: 새 선택 필드 `oneRm`(리프트 키 → 1RM kg). 서버가 키의 needs에 맞춰 `round(1RM × p)`(사용자 최소 원판 단위, lb 종목은 lb 격자)로 `tm`/`working`을 채운다. E1RM 키면 `e1rm`에 그대로. 같은 키가 `tm`/`working`에도 있으면 **명시한 값이 우선**.
- MCP `adjust_program_instance`: 같은 `oneRm` 필드. 같은 변환.
- 값 검사: `working`/`tm`으로 들어온 값이 그 종목 현재 1RM의 97% 이상이면 경고 `LOOKS_LIKE_ONE_RM`(막지는 않음).
- MCP `start_program`·`adjust_program_instance`·`edit_program_instance` 응답(structured)에 선택 필드:
  - `nextSession`: `{ dayName, exercises: [{ name, sets: [{ weightKg, reps, repsMax?, warmup?, rir?, tooHeavy?, maxKgForReps? }] }] }` (다음 회차 1개)
  - `warnings`: `[{ code: "TOO_HEAVY" | "LOOKS_LIKE_ONE_RM", liftKey, exercise, message }]`
  - 사람이 읽는 text에도 세트별 처방 요약과 경고를 넣는다.
- 도구 설명·AI 안내문: `working` = "첫 본세트에 실제로 드는 무게, **1RM이 아님**. 1RM을 알면 `oneRm`으로 넘길 것. 응답의 nextSession으로 세트별 무게를 확인할 것." 프로그램 작성 안내: 작업 무게 기준 종목은 `lifts.<key>.startPercent` 또는 세트 `rir`로 의도를 적을 것.
- `adjust`(REST·MCP): 프로그램이 요구하는 키(requiredInputs)인데 상태에 아직 값이 없는 키(첫 운동에서 정하기로 비워 둔 WORKING 등)도 조정으로 **새로 넣을 수 있다**. 그 외 모르는 키는 400 + 쓸 수 있는 키 목록을 메시지에 넣는다.

## 4. 앱

- 회차 화면(현재 회차 카드·다음 회차·운동 시작 미리보기): `tooHeavy` 세트에 경고 아이콘 + "1RM 기준 이 횟수로는 약 N kg까지" 문구. `targetRir`가 있으면 "RIR n" 표시.
- 진행 중 프로그램 '기준 무게 조정' 시트: 줄마다 시작 화면과 같은 **1RM 입력 → 비율 계산**(suggest의 `percent`·`oneRmKg` 사용), 그리고 "내 1RM으로 다시 계산" 버튼(제안값이 있는 줄을 한 번에 채움). 직접 입력은 그대로 가능.

## 5. 명시 비율의 한계와 주의 사항 (2026-12-02)

(개정: 한계를 넘는 명시값은 한계로 낮추지 않고 **무시하고 자동 계산(기본 rir 2)** 한다. 예: workingPercent 1.0, 6~8회 → 0.75.)

사용자 사례: AI가 프로그램에 `workingPercent: 1.0`을 적어 1RM 100%가 시작 무게가 됨.

- WORKING의 명시 비율(`lifts.<key>.startPercent` 또는 `workingPercent`)은 **그 키 세트를 목표 횟수(+세트 rir, 없으면 0)로 해낼 수 있는 한계** `workingLimit(def, key, 0)`를 넘으면 한계값으로 낮춰 쓴다. 예: 6~8회 → 0.789, 6~8회 rir 3 → 0.732.
- `programWarnings(def)`(저장은 막지 않음): (a) 명시 비율이 한계를 넘음 → `/workingPercent` 또는 `/lifts/<key>/startPercent` (b) 설명에 RIR/RPE가 있는데 세트에 `rir`·RPE 하중이 하나도 없음 → `/description`.
- MCP `validate_program` 응답 `warnings[{path, message}]`, `create_program` 응답 `programWarnings[{path, message}]`와 text의 "주의 N건".
