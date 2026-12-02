# 종목–기구 연동 1단계: 기반 (2026-12-02)

검토안: https://claude.ai/artifact/RqdYx94DtzJA7vcd5nWbNt (서버·앱·MCP·AI 4관점 종합). 사용자 결정 "추천안대로, 1단계부터".
전체 방향: 종목은 하나(랫풀다운), 헬스장마다 실제 기구(MAG 그립 머신 등)를 붙이고 운동 기록에 장소·기구를 남긴다. 기구마다 종목을 새로 만들지 않는다.

이 단계 목표: **데이터 기반만**. 운동 기록 화면 변화는 2단계. 옛 APK·옛 AI 호출은 그대로 동작해야 한다.

## 1. DB V24

```sql
CREATE TABLE gym_machine (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  location_id uuid NOT NULL REFERENCES gym_location(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
  kind text NOT NULL DEFAULT 'OTHER',          -- PIN|PLATE_LOADED|CABLE|SMITH|OTHER
  weight_steps jsonb,                          -- WeightStepProfile, null = 없음
  empty_weight_kg numeric(6,2) CHECK (empty_weight_kg IS NULL OR empty_weight_kg BETWEEN 0 AND 500),  -- 빈 무게(썰매·스미스 바)
  load_basis text,                             -- TOTAL(합계) | PER_SIDE(한쪽 원판만) | STACK(스택 숫자 그대로). null = 모름
  note text CHECK (note IS NULL OR char_length(note) <= 200),
  position int NOT NULL DEFAULT 0,             -- 장소 안 표시 순서
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);
CREATE INDEX gym_machine_loc_idx ON gym_machine(location_id) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX gym_machine_name_uq ON gym_machine(location_id, lower(name)) WHERE deleted_at IS NULL;

CREATE TABLE gym_machine_exercise (
  machine_id uuid NOT NULL REFERENCES gym_machine(id) ON DELETE CASCADE,
  exercise_id uuid NOT NULL REFERENCES exercise(id),
  PRIMARY KEY (machine_id, exercise_id)
);
CREATE INDEX gym_machine_exercise_ex_idx ON gym_machine_exercise(exercise_id);

-- 기존 gym_location.machines jsonb → 행으로 (id·순서 그대로), 그다음 컬럼 삭제
ALTER TABLE gym_location DROP COLUMN machines;

ALTER TABLE workout_session  ADD COLUMN location_id uuid;     -- 소프트 참조(FK 없음)
ALTER TABLE session_exercise ADD COLUMN machine_id uuid,      -- 소프트 참조
                             ADD COLUMN machine_name text;    -- 표시용 스냅샷(기구가 지워져도 기록에 남음), 1~40자
ALTER TABLE one_rm_measurement ADD COLUMN machine_id uuid;
```
jsonb → 행 옮기기는 SQL(jsonb_array_elements WITH ORDINALITY)로 같은 마이그레이션 안에서 한다. 삭제된 장소의 기구는 deleted_at 을 장소와 같게.

## 2. 규칙 바뀜

- **한 장소에서 한 종목에 기구 여러 개 허용**(지금의 "exercise already linked to machine" 400 삭제). 이름 중복(장소 안, 대소문자 무시)만 400.
- 처방 단계 선택(gym-equipment.md 4절 1번 갱신): 현재 장소에서 그 종목에 연결된 기구 중 `weight_steps`가 있는 기구가 여럿이면 → `user_settings.last_machine`(2단계에서 채움)에 그 장소·종목의 마지막 기구가 있으면 그것, 없으면 `position`이 가장 작은 기구. 1단계에선 last_machine 칸만 만든다: `user_settings.last_machine jsonb NOT NULL DEFAULT '{}'` (`{ "<locationId>": { "<exerciseId>": "<machineId>" } }`).

## 3. REST

### 기존 `/v1/locations` (호환 유지)
- 응답 `machines[]` 모양 그대로 + 선택 필드 `emptyWeightKg`, `loadBasis`, `position`. 이제 gym_machine 표에서 읽는다(삭제 안 된 것, position·created 순).
- `PUT`의 `machines`(통째 교체)도 그대로 동작: 보낸 id는 갱신, 새 id는 추가, 빠진 기구는 소프트 삭제. 없으면 그대로.

### 새 기구 단위 API (앱·웹이 앞으로 쓰는 것, 동시 편집 덮어쓰기 방지)
- `POST /v1/locations/{id}/machines` 본문 = 기구(id 선택) → 201 기구
- `PATCH /v1/locations/{id}/machines/{machineId}` 본문의 **있는 필드만** 바꿈. 추가 필드 `addExerciseIds`, `removeExerciseIds`(exerciseIds 와 같이 오면 400). `weightSteps: null`/`emptyWeightKg: null`/`loadBasis: null`/`note: null` = 지움.
- `DELETE /v1/locations/{id}/machines/{machineId}` → 204 (소프트 삭제)
- 기구 응답: `{ id, locationId, name, kind, exerciseIds[], weightSteps?, emptyWeightKg?, loadBasis?, note?, position, updatedAt }`

## 4. 세션·동기화: 새 칸 보존 규칙 (가장 중요)

`workout_session.location_id`, `session_exercise.machine_id`·`machine_name`:
- `PUT /v1/sessions/{id}`(전체 교체), sync push, import 경로 모두: 본문 JSON에 **키가 없으면 기존 값 유지**, 키가 있고 null이면 지움, 값이면 저장. (옛 APK는 키를 안 보내므로 지워지지 않는다.) 새 session_exercise 행을 만들 때 키가 없으면 null.
- machine_id 를 주면 서버가 그 기구가 내 기구인지 확인(아니면 400 `payload.machineId`). machine_name 이 없으면 기구 이름으로 채움. 삭제된 기구도 허용(지난 기록 수정).
- location_id 도 내 장소(삭제된 것 포함)인지 확인.
- sync pull·세션 응답에 세 필드를 선택 필드로 포함(null이면 생략).
- 회귀 테스트: 새 칸 있는 세션을 옛 모양 본문(키 없음)으로 PUT·push → 값 유지.

## 5. MCP (도구 수 그대로)

- `save_location` 기구 항목: `emptyWeightKg`, `loadBasis`, `addExerciseIds`, `removeExerciseIds` 추가(선택). 설명에서 "한 종목은 한 기구" 문구 삭제, "exerciseIds 는 통째 교체, 하나만 더하려면 addExerciseIds" 명시.
- `list_locations` 기구 출력에 `emptyWeightKg`, `loadBasis`. 입력 `compact?: bool`(true면 weightSteps·preview 생략).
- 1RM·기록 도구는 2·3단계.

## 6. 앱 (1단계 분)

- DTO: 기구 `emptyWeightKg?`, `loadBasis?`, `position?`; 세션·세션 종목 DTO와 로컬 DB는 2단계(지금은 새 필드를 모르므로 보존 규칙으로 안전).
- 기구 시트: 같은 장소에서 한 종목을 여러 기구에 연결 허용(지금의 막는 검사·스낵바 제거). '빈 무게'(선택, 종목 단위 표시)와 '무게 표기'(합계 / 한쪽 원판만 / 스택 숫자 그대로 / 모름) 칸 추가. 저장은 새 기구 단위 API(POST/PATCH/DELETE)로 바꾼다.
- 장소 상세 기구 카드에 빈 무게·표기 한 줄(있을 때만).

## 7. 테스트

| 경우 | 기대 |
| --- | --- |
| V23 jsonb 기구가 있는 DB에 V24 적용 | 같은 id·순서·단계·연결로 행 생성, 응답 동일 |
| 한 종목 두 기구 연결 | 허용. 처방은 position 작은 기구 단계 |
| last_machine 에 두 번째 기구 | 그 기구 단계 |
| 옛 PUT /sessions(키 없음) | location_id·machine_id·machine_name 유지 |
| machineId null 명시 | 지움 |
| 남의 기구 id | 400 |
| PATCH addExerciseIds | 기존 연결 유지 + 추가 |
| PUT /locations machines 통째(옛 앱) | 기존처럼 동작 |
