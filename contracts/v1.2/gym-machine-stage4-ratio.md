# 종목–기구 연동 4단계: 기구별 환산 비율 처방 (2026-12-02)

검토안 https://claude.ai/artifact/RqdYx94DtzJA7vcd5nWbNt 결정 1("기구별 환산 비율"). 사용자 결정 "추천안대로". 선행: gym-machine-stage1~3·5, location-uses-bundle1(무게 표기).
원칙: **프로그램 상태(TM·작업 무게)는 종목 하나로 둔다.** 기구마다 '기준 기구 대비 몇 %'를 곱해 처방하고, 그 기구로 한 기록은 비율로 나눠 엔진에 넘긴다. 엔진 진행 규칙 코드와 Strength.kt 는 바꾸지 않는다(데이터 경로에서만 변환). **BARBELL 종목은 기구 비율을 쓰지 않는다.** 기구 없는 기록·옛 기록은 지금과 똑같이 동작.
번호: Flyway **V28**(코디네이터 배정). drift 변경 없음.

## 1. 정의
- **기준 기구** b(e): `user_settings.base_machine[exerciseId]`(사용자 지정)이 있으면 그것, 없으면 최근 180일 그 종목 완료 세션이 가장 많은 기구(동점이면 먼저 쓴 기구). 기구 기록이 하나도 없으면 없음 → 환산 안 함.
- **비율** r(m) (기구 m, 종목 e):
  1. `gym_machine.ratio_override`(0.30~3.00)가 있으면 그것 — source `MANUAL`
  2. m = b → 1.00 — source `BASE`
  3. 최근 90일 m 과 b 에서 각각 완료 세션 2회 이상이면 r = (m 최고 e1RM) / (b 최고 e1RM), 0.30~3.00 로 자르고 소수 둘째 자리 — source `AUTO`, `basis: {sessions: n}`
  4. 아니면 1.00 — source `UNKNOWN`(처음 쓰는/기록 적은 기구)
- 기준 기구가 없으면 모든 기구 r=1.00, source `UNKNOWN` 이 아닌 `NONE`(안내 없음).

## 2. DB V28
```sql
ALTER TABLE gym_machine ADD COLUMN ratio_override numeric(4,2) CHECK (ratio_override IS NULL OR ratio_override BETWEEN 0.30 AND 3.00);
ALTER TABLE session_exercise ADD COLUMN machine_ratio numeric(4,2);   -- 저장 시점 비율 스냅샷(엔진 역환산용)
ALTER TABLE user_settings ADD COLUMN base_machine jsonb NOT NULL DEFAULT '{}';  -- { exerciseId: machineId }
```

## 3. 서버

### 3-1. 처방(계획)
계획 생성(엔진 결과 → PlannedSet) 단계에서, 그 종목 카드의 기구 m(2단계 machine 선택 규칙)이 있고 종목이 BARBELL 이 아니면:
- `baseWeightKg` = 엔진 무게(지금 targetWeightKg 와 같은 값, 단계 내림 전)
- `targetWeightKg` = baseWeightKg × r(m) → 그 기구 중량 단계로 내림(1단계 규칙)
- PlannedExercise `machine` 에 `ratio: { value, source, basisSessions?, baseMachine?: {id,name} }`, `machineOptions[]` 각 항목에도 `ratio`(앱 오프라인 변경 계산용).
- source UNKNOWN 이면 PlannedExercise `machineNote: "FIRST_USE"`.
- Feasibility(불가능 처방 검사)는 baseWeightKg 기준 그대로(바꾸지 않음).

### 3-2. 기록 저장·역환산
- 세션 저장(PUT·sync push·import·log_session) 때 session_exercise 에 machine_id 가 있고 종목이 BARBELL 이 아니면 그 시점 r(m) 을 `machine_ratio` 로 저장(source BASE/NONE/UNKNOWN 이면 1.00, 다만 UNKNOWN 은 null 로 두어 나중에 계산되면 다시 채우지 않는다 — 단순화: UNKNOWN 은 1.00 저장). 키 보존 규칙: 본문에 `machineRatio` 키가 오면 그 값(앱이 보내지 않으면 서버가 채움), 기존 행의 machine_id 가 안 바뀌면 기존 스냅샷 유지.
- Replay(세션 → 엔진 이벤트) 에서 세트 무게 = 기록 무게 / machine_ratio(null 이면 1.0). 엔진은 '기준 기구 무게'로 진행을 본다.
- 기록·그래프·PR(3단계)은 실제 기록 무게 그대로(환산 안 함).

### 3-3. REST
- 기구 응답·POST/PATCH 에 `ratioOverride?`(null = 지움). 기구 응답에 계산값 `ratios: [{ exerciseId, value, source, basisSessions? }]`(그 기구에 연결된 종목마다).
- 설정 GET/PATCH `baseMachine` 맵(merge-patch, null 값 = 그 종목 지정 해제).
- 계획 응답은 3-1 필드.

### 3-4. MCP (도구 수 46 그대로)
- `list_exercise_machines` machines[] 에 `ratio{value,source,basisSessions?}`, 응답에 `baseMachine{id,name}?`.
- `save_location` 기구 항목 `ratioOverride?`(null 지움). 설명: "사용자가 '이 기구는 기준 기구보다 10% 가볍게 느껴진다'면 0.90".
- `get_plan` 세트에 `baseWeightKg`, 종목에 `machine.ratio`. 텍스트에 "MAG 기준 85% → 47.5kg".
- set_settings 류(설정 쓰기 도구가 있으면) `baseMachine`. 없으면 save_location 기구 항목 `makeBase?: bool`(그 기구를 연결 종목들의 기준 기구로).
- INSTRUCTIONS 한 줄: "기구가 다르면 처방은 기준 기구 대비 비율로 자동 환산됩니다(list_exercise_machines.ratio). 비율을 사용자에게 설명하고, 사용자가 바꾸고 싶어 하면 ratioOverride 를 쓰세요."
- e2e: list_exercise_machines ratio, save_location ratioOverride.

## 4. 앱
- 운동 카드: 기구가 기준이 아니면 기구 칩 옆 "기준 대비 85%" 작은 글씨(MANUAL 이면 "직접 85%"). FIRST_USE 면 "처음 쓰는 기구예요 · 첫 세트로 무게를 확인하세요" 한 줄.
- 운동 중 기구 변경(2단계 화면 2-1): 새 기구 무게 = (그 종목 baseWeightKg) × 새 기구 ratio → 단계 내림. 미리보기 "55 → 47.5 kg (비율 85%)". 새 기구로 지난 기록이 있으면 지금처럼 그 기록 우선은 **제거**하고 비율 계산을 우선(비율이 UNKNOWN 일 때만 지난 기록 사용).
- 장소 상세 기구 카드: 연결 종목마다 "랫풀다운 · 기준 대비 85% (자동, 기록 4회)" / "기준 기구" / "비율 모름". 누르면 비율 시트(FormSheet): ± 0.05 / ± 0.01 (QuickStep 공통 부품, 퍼센트 표시), '자동으로 되돌리기', '이 기구를 기준 기구로'.
- 기구 고르기 시트 각 행에 비율 표시.
- 세션 저장 본문에 machineRatio 는 보내지 않는다(서버가 채움). 키를 보내지 않으므로 보존 규칙상 안전.

## 5. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 랫풀다운 MAG(기준) 60 e1RM, 해머 기록 2회 e1RM 72 | 해머 ratio AUTO 1.20 |
| 엔진 무게 50, 해머 카드 | baseWeightKg 50, target 60(단계 내림) |
| 해머 기록 1회뿐 | UNKNOWN 1.00, machineNote FIRST_USE |
| ratioOverride 0.9 | MANUAL 0.90 |
| baseMachine 지정 | 그 기구 BASE |
| 바벨 스쿼트에 기구 | 비율 없음, 지금과 같음 |
| 해머로 60×8 성공 기록(ratio 1.2) 후 replay | 엔진은 50 성공으로 봄 |
| 옛 기록(machine_ratio null) | /1.0, 지금과 같음 |
| ratio 가 나중에 바뀜 | 지난 세션 replay 는 스냅샷 사용, 변화 없음 |
| MCP list_exercise_machines | ratio 필드 |
| 앱 기구 변경 미리보기 | 50 × 0.85 → 42.5 → 단계 내림 |
