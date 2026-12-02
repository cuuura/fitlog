# AI 기구 등록 보완 (2026-12-02)

제안 https://claude.ai/artifact/EgHdgUfjbm6yBnKZxvw6if, 사용자 결정 "추천안대로 전부". 선행: gym-machine-stage1~5, location-uses-bundle1·2-3, precision-stage3(weightMeaning PER_HAND).
번호: Flyway **V29**(코디네이터 예약분). drift 변경 없음(앱은 서버 응답 캐시). 새 MCP 도구 없음(46).

## 1. DB V29
```sql
ALTER TABLE gym_location ADD COLUMN dumbbells_status text NOT NULL DEFAULT 'UNKNOWN'  -- COMPLETE | PARTIAL | UNKNOWN
  CHECK (dumbbells_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_location ADD COLUMN plates_status text NOT NULL DEFAULT 'UNKNOWN'
  CHECK (plates_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_machine ADD COLUMN brand text CHECK (brand IS NULL OR char_length(brand) BETWEEN 1 AND 40);
ALTER TABLE gym_machine ADD COLUMN model text CHECK (model IS NULL OR char_length(model) BETWEEN 1 AND 60);
ALTER TABLE gym_machine ADD COLUMN iso_lateral boolean NOT NULL DEFAULT false;
ALTER TABLE gym_machine ADD COLUMN source text;            -- USER | AI | IMPORT, null = 모름(V29 이전)
ALTER TABLE gym_machine ADD COLUMN verified_at timestamptz; -- 사용자가 앱에서 확인한 시각
```
기존 장소: 덤벨 목록이 있으면 dumbbells_status = 'COMPLETE'(지금 동작 유지), 원판 목록이 있으면 plates_status = 'COMPLETE'.

## 2. 덤벨 목록 상태와 처방 (가장 먼저)
- `COMPLETE`: 지금처럼 목록으로 내림.
- `PARTIAL`·`UNKNOWN`: 목록 **최솟값~최댓값 안**의 무게만 목록으로 내리고, 범위 밖(목록 최대보다 무거움·최소보다 가벼움)은 목록을 쓰지 않고 다음 순서(기본 반올림)로. stepSource 는 범위 안일 때만 LOCATION_DUMBBELLS.
- 앱 오프라인 계산(core/weight_steps.dart 의 덤벨 목록 사용처)도 같은 규칙.

## 3. 입력 개선
### 3-1. 덤벨 범위
REST·MCP 장소 입력에 `dumbbellRange?: { fromKg, toKg, stepKg, extra?: [kg] }` → 서버가 목록으로 펼쳐 `dumbbells` 를 통째로 교체(최대 60개, step 0.5~10). `dumbbells` 와 같이 오면 400. `dumbbellsStatus?` 입력(없으면: 범위로 넣었으면 COMPLETE, MCP 로 목록을 넣었으면 PARTIAL, 앱에서 넣었으면 COMPLETE).
### 3-2. 원판 장 수 선택
`plates[].pairs` 선택(null/생략 = 충분히 있음). 원판 조합 계산은 pairs null 이면 제한 없음. `platesStatus?` 입력(동일 기본 규칙). 원판이 비어 있으면 응답·앱 원판 안내에 `platesAssumed: "STANDARD"`(앱 문구 "표준 원판 기준").
### 3-3. 기구 칸
기구 입력·응답에 `brand?`, `model?`, `isoLateral?`, 응답에 `source`, `verified`(verified_at 있으면 true). MCP 로 만들거나 바꾼 기구는 source AI, verified_at 지움. 앱에서 만들거나 고치면 source USER, verified_at = now. REST `POST /v1/locations/{id}/machines/verify` 본문 `{ machineIds: [..] | all: true }` → 확인 처리.

## 4. 연결 후보 (서버)
- `location/MachineMatch.kt`: 기구 이름(+brand/model 제외한 낱말)에서 종목 후보 찾기. 순서: 종목 이름·별칭(exercise_alias) 포함 일치 → 영문 이름 일치 → 낱말 사전(서버 상수: low row/seated row→시티드 로우, lat pulldown→랫풀다운, chest press→체스트 프레스, shoulder press→숄더 프레스, leg press→레그 프레스, leg extension→레그 익스텐션, leg curl→레그 컬, pec deck/fly→펙덱 플라이, hack squat→핵 스쿼트, pulldown→랫풀다운, row→로우 계열 등, 내 사용자 종목 이름도 대상). 보이는 종목만, 최대 3.
- 연결 종목이 없는 기구 = `unlinked`.

## 5. 장소 점검 목록 (서버 계산)
`reviewItems: [{ code, message, machineId?, suggestions? }]` 를 장소 응답(REST GET 단건·목록, MCP list_locations·save_location)에 포함. code:
- `DUMBBELLS_PARTIAL`(목록이 PARTIAL/UNKNOWN 이고 비어 있지 않음, message 에 범위), `DUMBBELLS_EMPTY`(장비에 DUMBBELL 있는데 목록 없음)
- `PLATES_ASSUMED`(원판 비어 있음, 장비에 BARBELL/SMITH 또는 PER_SIDE·TOTAL 기구가 있을 때만)
- `MACHINE_UNLINKED`(machineId, suggestions[{exerciseId,name}])
- `MACHINES_UNVERIFIED`(source AI 이고 verified 아님, count)
- `ISO_LATERAL_NO_SINGLE`(isoLateral 기구인데 PER_HAND 종목 연결 없음 — 정보성)
MCP save_location 응답에 `unlinked: [{machineId, name, suggestions}]` 도 별도로.

## 6. 좌우 독립 규칙 (MCP 안내·앱 표시)
INSTRUCTIONS(McpRoutes, 다른 스레드와 공유 → 한 줄만): "좌우 독립(isoLateral) 기구: 두 팔을 같은 무게로 하면 평소처럼 합계(한쪽 원판 기구면 양쪽 합계), 한 팔씩이면 한 손(PER_HAND) 종목에 같은 기구를 연결해 그 팔 무게로, 좌우가 다르면 가벼운 쪽 + 메모. 제조사·모델·유형은 모르면 비우고 지어내지 마세요. 저장 후 reviewItems 를 사용자에게 알려 주세요."
save_location 설명에 dumbbellRange·plates pairs 생략 가능·brand/model/isoLateral 설명.

## 7. 앱 (4단계 앱 반영 뒤)
- 장소 상세 맨 위 '확인할 것 N개' 카드(reviewItems): 항목별 행동 — 덤벨 '범위로 채우기'(범위 시트), 원판 '원판 입력', 미연결 기구 후보 칩(눌러 addExerciseIds), 'AI가 추가한 기구 N개 · 한 번에 확인'(verify all, 목록 펼쳐 개별 확인도).
- 덤벨 편집: '범위로 추가' 시트(from/to/step + 추가 무게), 상태 표시(전부/일부).
- 원판 편집: 장 수 '모름' 허용.
- 기구 시트: 제조사·모델 칸, '좌우 독립' 스위치. 기구 카드에 '확인 필요' 배지(AI·미확인), 좌우 독립 작은 표시. 운동 카드 기구 칩 옆 '좌우 독립' 작은 표시.
- 원판 안내: platesAssumed 면 "표준 원판 기준".
- 오프라인 덤벨 내림 규칙(2절).

## 8. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 덤벨 [10,12,14] PARTIAL, 처방 20 | 20(기본 반올림), stepSource 덤벨 아님 |
| 같은 목록, 처방 13 | 12 |
| COMPLETE [10,12,14], 처방 20 | 14(지금과 같음) |
| V29 전 목록 있는 장소 | COMPLETE 로 이전 |
| dumbbellRange 2~40 step 2 + 45 | 21개, COMPLETE |
| plates pairs 생략 | 저장, 조합 제한 없음 |
| MCP 기구 생성 | source AI, verified false, reviewItems MACHINES_UNVERIFIED |
| verify all | verified true |
| 'TORQUE LINE Low Row' 연결 없음 | MACHINE_UNLINKED, 후보 시티드 로우 |
| 원판 비어 있음 + BARBELL | PLATES_ASSUMED |
| isoLateral 저장·응답 | 왕복 |
