# 원판 장착 무게 보정 (2026-12-02)

사용자가 GPT 회신을 가져옴: 원판 장착형 기구(PLATE_LOADED·SMITH)는 보유 원판으로 좌우 대칭 구성 가능한 무게만 처방할 것(예: 원판 2.5·5·10·20, 양쪽 합계 기록이면 77.5 → 75). 이미 된 것은 확인만, 빠진 것만.
선행: `gym-equipment.md` 4절(단계 우선순위), `location-uses-bundle1.md` 1절(loadBasis), `gym-registration-fixes.md`(plates pairs·platesStatus·platesAssumed), `gym-registration-fixes2.md`(PER_ARM), `gym-machine-stage4-ratio.md`(applyRatio).
DB 변경 없음. 새 MCP 도구 없음.

## 0. 현재 상태 (코드 확인 결과)
| GPT 항목 | 지금 | 이 계약 |
| --- | --- | --- |
| 1 원판 종류·쌍 수로 구성 가능 무게 | 없음. 서버 처방은 원판을 안 씀(프로그램 roundingKg·가장 작은 원판 설정으로 '가장 가까운 배수'). 앱 plate_hint 는 표시용 조합만 | 2절 |
| 2 좌우 대칭 | 앱 표시만 | 1절 |
| 3 목표 이하 최대 | 기구 weightSteps 있으면 내림, 없으면 가장 가까운 값(77.5 그대로) | 2절 |
| 4 빈 무게·기록 기준 | loadBasis·emptyWeightKg 저장만, 계산엔 미사용 | 1절 |
| 5 한쪽·양쪽 합계·좌우 독립 | PER_SIDE·TOTAL·PER_ARM 표기 있음 | 1절 |
| 6 모든 계산 경로 | 단계 프로필은 엔진 weightRes→stepped 한 곳을 지남(워밍업·메인·백오프·증량·디로드·TM%·RPE), Fatigue 디로드도 프로필 사용 | 프로필로 넣으면 자동 |
| 7 MCP·앱 같은 엔진 | 처방은 서버 하나. 앱 오프라인 내림은 덤벨만 | 4절 공통 벡터 |
| 8 원판 미등록이면 미확인 | 없음(platesAssumed 표시만) | 3절 |
| 9 보정 전·후·근거·조합 | rawWeightKg·stepSource·stepLabel 있음, 조합 없음 | 3절 |
| 10 적절성 판단과 분리 | 단계 프로필은 이미 가드와 분리 | 순수 모듈 |

## 1. 계산기 (서버 `engine/PlateLoadout.kt`, 순수 함수, DB·가드 의존 없음)
입력 `PlateSpec(plates: List<{kg, pairs?}>, basis: TOTAL|PER_SIDE|PER_ARM, emptyKg: Double)`:
- 한쪽(또는 한 팔)에 끼울 수 있는 원판 = 각 원판 kg 를 `pairs` 장까지(null = 제한 없음, 계산은 한쪽 최대 20장). 좌우 대칭이므로 양쪽은 같은 조합.
- 한쪽 합 집합 S(0 포함, 0.25kg 격자, 한쪽 최대 300kg). 기록 무게:
  - `PER_SIDE` = 2·s (빈 무게 제외)
  - `TOTAL` = emptyKg + 2·s (바벨은 장소 barKg, 기구는 emptyWeightKg, 없으면 0)
  - `PER_ARM` = s (한 팔 원판, 빈 무게 제외)
- `values()` = 가능한 기록 무게 오름차순. `floor(x)` = x 이하 최대(없으면 최솟값), `ceil(x)`(보조 종목용), `combo(w)` = 한쪽 원판 목록(큰 것부터, 장 수 최소).
- 회귀(원판 2.5·5·10·20 충분, PER_SIDE): 77.5→75, 67.5→65, 42.5→40, 157.5→155, 80→80. TOTAL 빈 20: 77.5→75(20+2·27.5)·62.5→60. pairs 제한: 20kg 1쌍·10kg 1쌍·5·2.5 충분, PER_SIDE 100→ 2·(20+10+5+5+…)= 가능한 최대. PER_ARM: 27.5→27.5, 28→27.5.

## 2. 처방 적용 (서버)
- `location/GymMachines.kt effectiveWeightSteps` 우선순위: 기구 weightSteps > 종목별 단계 > **장소 원판(새)** > 덤벨 > 기본.
- 장소 원판 대상(장소 plates 가 비어 있지 않을 때):
  - 연결 기구(계획의 machine, `mc.choose`)가 weightSteps 없음 && (kind PLATE_LOADED 또는 SMITH, 또는 loadBasis PER_SIDE·TOTAL·PER_ARM) → basis = 기구 loadBasis(없으면 PLATE_LOADED 는 PER_SIDE, SMITH 는 TOTAL), emptyKg = 기구 emptyWeightKg ?: 0.
  - 연결 기구 없는 BARBELL 종목 → basis TOTAL, emptyKg = 장소 barKg.
- 프로필 = `WeightStepProfile(mode LIST, values = PlateLoadout.values())`(내부 생성, 사용자 입력 검증 한도 적용 안 함). StepSource `LOCATION_PLATES`(기구면 machineId·이름 포함). 이렇게 넣으면 엔진 stepped 경로(내림, 보조 종목 올림)와 Fatigue 디로드, 4단계 applyRatio 가 그대로 따른다.
- `platesStatus` PARTIAL·UNKNOWN 이고 pairs 가 없는 원판은 '충분'으로 본다(입력한 종류만 씀). 종류 자체를 추측하지 않는다.
- LB 종목은 적용하지 않는다(지금 동작 유지).

## 3. 응답 (PlannedSet, 엔진 Model.kt 끝에 선택 필드 추가)
- `plateLoadout?: { perSideKg: [kg...], basis, emptyKg }` — stepSource LOCATION_PLATES 인 세트(보정이 없어도 조합은 줌).
- `stepWarning?: "PLATES_UNKNOWN"` — 원판 기구 대상(2절 조건, 바벨 종목 제외: 바벨은 원판 미등록이면 조용히 기본 반올림)인데 장소 plates 가 비어 있어 원판 보정을 못 한 세트. 무게는 지금처럼 기본 반올림(구성 가능하다고 단정하지 않음).
- 기존 `rawWeightKg`(보정 전, 바뀐 경우만)·`targetWeightKg`(보정 후)·`stepSource`·`stepLabel`(예: "원판 기준 · 2.5·5·10·20") 그대로.
- MCP get_plan·preview_program 출력 스키마에 두 필드와 stepSource enum `LOCATION_PLATES`, 설명 한 줄.

## 4. 앱 (같은 계산)
- `core/plate_loadout.dart`: 1절과 같은 계산기(Dart). 공통 벡터 `contracts/v1.2/plate-loadout-vectors.json` 를 서버·앱 테스트가 모두 읽어 같은 결과를 확인.
- 서버 PlannedSet 의 `plateLoadout`·`stepWarning` 파싱. 운동 화면 원판 안내(plate_hint)는 서버 조합이 있으면 그것을, 없으면 지금처럼 계산.
- 오프라인 기구 변경 내림(`weight_steps.dart`·session_controller)에 원판 프로필 추가(2절 조건 같은 규칙).
- `stepWarning == PLATES_UNKNOWN` 이면 세트 옆 작은 회색 "원판 미등록 · 확인 필요".

## 5. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 벡터 파일 전부 | 서버·앱 동일 |
| PLATE_LOADED 기구(단계 없음, PER_SIDE) + 장소 원판 2.5·5·10·20, TM% 로 77.5 | 75, rawWeightKg 77.5, stepSource LOCATION_PLATES, plateLoadout [20,10,5,2.5] |
| 같은 기구에 weightSteps 있음 | 기구 단계 우선(지금과 같음) |
| 원판 없는 장소 | 기본 반올림 + stepWarning PLATES_UNKNOWN |
| 워밍업·백오프·디로드·증량 회차 | 모두 구성 가능한 값 |
| 보조(ASSISTED) 종목 | 올림 |
| BARBELL 종목, 장소 bar 20 + 원판 | TOTAL 규칙 |
| e2e: get_plan 에 LOCATION_PLATES·plateLoadout | 통과 |
