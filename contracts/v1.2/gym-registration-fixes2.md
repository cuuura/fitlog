# AI 기구 등록 보완 2: 한쪽 팔 무게(PER_ARM)·장비/기구 목록 상태 (2026-12-02)

사용자가 GPT 재검증 결과를 가져옴(6: MTS 같은 좌우 독립 기구의 한쪽 무게를 PER_SIDE 와 섞지 말 것, 7: 장비 정보가 불완전한 헬스장에서 '미등록'과 '실제 미보유' 구분). 코디네이터 진행 지시.
선행: `gym-registration-fixes.md`(V29, 덤벨·원판 상태, isoLateral), `location-uses-bundle1.md` 1절(loadBasis), `location-uses-bundle2-3.md` 1-4(시작 전 경고 LocationCheck).
번호: Flyway **V30**. drift 변경 없음. 새 MCP 도구 없음(46). PlanMachines.kt·preview_program·엔진은 건드리지 않는다.

## 1. PER_ARM (기구 무게 표기 추가)
- `loadBasis` 값에 `PER_ARM` 추가: **한쪽 팔에 걸린 무게**. 팔마다 스택이 따로 있으면 그 팔 핀 숫자, 팔마다 원판을 끼우면 그 팔 원판 합계(빈 무게 제외). 두 팔로 하든 한 팔로 하든 숫자는 한쪽 무게("양쪽 40씩" = 40).
- DB 변경 없음(load_basis 는 text). `LOAD_BASES` 에 추가.
- 기구 `weightSteps` 는 한쪽 팔 기준 단계로 입력한다(엔진은 기구 단계를 그대로 쓰므로 계산 변경 없음). 볼륨·1RM 은 숫자 그대로(PER_HAND 와 같은 방침, 과거 기록 재해석 없음).
- 권장: isoLateral 기구는 PER_ARM. PER_SIDE 는 양쪽이 같이 움직이는 원판 기구용으로 남긴다. 이렇게 하면 한 팔(PER_HAND) 종목을 같은 기구에 연결해도 무게 단계가 어긋나지 않는다.
- 점검 목록 새 code `ISO_LATERAL_BASIS`(정보성): isoLateral 이고 loadBasis 가 PER_SIDE 또는 TOTAL 이면 "좌우 독립 기구는 한쪽 무게(PER_ARM)로 적는 것을 권장" + machineId.
- 문구 갱신:
  - MCP INSTRUCTIONS 무게 표기 줄에 "PER_ARM 은 한쪽 팔 무게(양쪽 40씩 = 40)" 추가, 좌우 독립 줄은 "좌우 독립 기구는 loadBasis PER_ARM 으로 저장하고 두 팔·한 팔 모두 한쪽 무게로 적으세요. 좌우가 다르면 가벼운 쪽 + 메모"로 교체(제조사·reviewItems 문장은 유지).
  - McpLocationTools(loadBasis·isoLateral 설명), McpWriteTools·McpTools 의 weightKg 표기 설명에 PER_ARM 한 마디.
  - ai/ProgramPrompt.kt 기구 표기 `PER_ARM -> "(한쪽 팔 무게)"`.
  - importing/ImportAnalyzer.kt 되읽기 문장에 PER_ARM.
- 앱: `LoadBasis.PER_ARM`, 기구 시트 표기 선택지 '한쪽 팔', 무게 옆 표기, 원판 안내(plate_hint)는 PER_ARM 이면 그 팔 원판 조합(PER_SIDE 의 한쪽과 같은 계산: 숫자 전체를 한쪽에). 옛 APK 는 모르는 값을 null 로 읽음(깨지지 않음).

## 2. 장비·기구 목록 상태 (미등록 vs 미보유)
### 2-1. DB V30
```sql
ALTER TABLE gym_location ADD COLUMN equipment_status text NOT NULL DEFAULT 'UNKNOWN'
  CHECK (equipment_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_location ADD COLUMN machines_status text NOT NULL DEFAULT 'UNKNOWN'
  CHECK (machines_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
UPDATE gym_location SET equipment_status = 'COMPLETE' WHERE cardinality(equipment) > 0;  -- 지금 동작 유지(컬럼 타입에 맞게)
UPDATE gym_location l SET machines_status = 'COMPLETE' WHERE EXISTS (SELECT 1 FROM gym_machine m WHERE m.location_id = l.id AND m.deleted_at IS NULL);  -- 삭제 컬럼 있으면
```
### 2-2. 입력·응답
- 장소 응답(REST·MCP)에 `equipmentStatus`, `machinesStatus` 항상.
- 입력 `equipmentStatus?`·`machinesStatus?`. 없으면(덤벨 규칙과 같은 방식): MCP 가 equipment 를 보내면 PARTIAL, MCP 가 machines 를 하나라도 upsert 하면 machinesStatus 가 COMPLETE 가 아닐 때 PARTIAL(COMPLETE 는 유지), 앱(REST)은 보낸 값, 안 보내면 그대로. 새 장소 기본 UNKNOWN. copyFromLocationId 는 상태도 복사.
- 의미: COMPLETE = 목록에 없으면 실제로 없음. PARTIAL = 목록은 일부, 없는 것도 있을 수 있음. UNKNOWN = 모름.
### 2-3. 시작 전 경고(LocationCheck)
- 지금: equipment 가 있고 맞지 않고 기구 연결도 없으면 reason `NO_EQUIPMENT`.
- 바뀜: equipmentStatus 가 COMPLETE 일 때만 `NO_EQUIPMENT`. 그 밖이면 reason **`NOT_REGISTERED`**(등록 안 됨, 확인 필요). 항목 형태 동일. 앱 카드는 NOT_REGISTERED 를 회색·"이 장소에 등록되지 않음(있으면 장비에 추가)"으로 약하게, 대안은 그대로.
- 규칙 A(정렬·표시)는 그대로. 필터에 쓰지 않는다.
### 2-4. 점검 목록
- `EQUIPMENT_PARTIAL`(equipmentStatus PARTIAL/UNKNOWN 이고 equipment 비어 있지 않음): "장비 목록이 일부일 수 있습니다. 확인 후 '전부'로 표시하세요."
- `MACHINES_PARTIAL`(machinesStatus PARTIAL/UNKNOWN 이고 기구 1개 이상): 같은 취지.
### 2-5. AI 프롬프트
- ProgramPrompt 헬스장 블록: machinesStatus/equipmentStatus 가 COMPLETE 가 아니면 "(목록은 일부, 없는 기구도 있을 수 있음)" 한 줄. COMPLETE 면 "(이 목록이 전부)".
- save_location 설명: "장비·기구를 다 모르면 equipmentStatus/machinesStatus 를 PARTIAL 로 두고, 사용자가 전부라고 확인하면 COMPLETE".
### 2-6. 앱
- 장소 시트 장비 칸 옆 전부/일부 토글(덤벨과 같은 모양), 기구 목록 머리에 전부/일부 토글(PUT 로 machinesStatus).
- '확인할 것' 카드: EQUIPMENT_PARTIAL → 장소 시트 열기, MACHINES_PARTIAL → "목록이 전부예요" 버튼(machinesStatus COMPLETE 저장).
- location_check_card: NOT_REGISTERED 약한 표시.

## 3. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| loadBasis PER_ARM 저장·응답 | 왕복, 다른 값 400 그대로 |
| isoLateral + PER_SIDE | reviewItems ISO_LATERAL_BASIS |
| V30 기존 장소 equipment 있음 | equipmentStatus COMPLETE |
| MCP save_location equipment 보냄(상태 없음) | PARTIAL |
| MCP 기구 upsert, 장소 machinesStatus COMPLETE | COMPLETE 유지 |
| 시작 전 경고, 장비 PARTIAL·없는 장비 종목 | reason NOT_REGISTERED |
| 같은 경우 COMPLETE | NO_EQUIPMENT(지금과 같음) |
| EQUIPMENT_PARTIAL·MACHINES_PARTIAL | 조건대로 |
| e2e: save_location equipmentStatus·loadBasis PER_ARM 왕복 | 통과 |
| 앱: PER_ARM 파싱·시트 선택·원판 안내, 상태 토글 PUT, NOT_REGISTERED 카드 | 통과 |
