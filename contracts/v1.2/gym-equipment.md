# 헬스장별 보유 기구·중량 단계 (2026-12-02)

배경: 사용자 요청 "운동 장소(헬스장)를 저장하고 그 헬스장 보유 기구를 추가, AI도 MCP로 저장·수정". 목업 https://claude.ai/artifact/DU9xW1mowuvWMeiuTvKWBz.
사용자 결정: **지도 API 키 없이 먼저**. 지도 검색(`search_gyms`)은 키가 정해지면 붙인다. 이번엔 주소·좌표 칸만 만든다.

선행: `prescription-guard.md` 1절(종목별 중량 단계 `WeightStepProfile`, 처방 내림), v1.1 `analysis.md` 3절(운동 장소 `gym_location`, `currentLocationId`).

모든 새 필드는 **선택**이다. 옛 APK의 `PUT /v1/locations/{id}`(새 필드 없음)가 주소·기구를 지우면 안 된다.

## 1. DB V23

```sql
ALTER TABLE gym_location
  ADD COLUMN address   text CHECK (address IS NULL OR char_length(address) BETWEEN 1 AND 200),
  ADD COLUMN lat       numeric(9,6) CHECK (lat IS NULL OR lat BETWEEN -90 AND 90),
  ADD COLUMN lng       numeric(9,6) CHECK (lng IS NULL OR lng BETWEEN -180 AND 180),
  ADD COLUMN place_provider text,     -- 나중 지도 연동: KAKAO|NAVER|GOOGLE|OSM|PUBLIC_DATA 등, 지금은 항상 null 허용
  ADD COLUMN place_id  text,          -- 그 제공자의 장소 id
  ADD COLUMN machines  jsonb NOT NULL DEFAULT '[]';
```
lat·lng는 둘 다 있거나 둘 다 없음(앱 로직 검증).

## 2. 기구(machine) 모양

```json
{
  "id": "uuid",                          // 선택: 없으면 서버가 만든다
  "name": "라잉 레그컬",                 // 1~40자, 같은 장소 안에서 대소문자 무시 중복 금지
  "kind": "PIN",                         // PIN(핀·스택) | PLATE_LOADED | CABLE | SMITH | OTHER. 기본 OTHER
  "exerciseIds": ["uuid", ...],          // 0~20개, 보이는 종목(기본·내 종목)만
  "weightSteps": { WeightStepProfile },  // 선택. prescription-guard.md 1-1과 같은 모양·검증. 없으면 단계 없음(연결만)
  "note": "해머스트렝스, 3번 줄"           // 선택 0~200자
}
```
- 한 장소 안에서 같은 종목이 **두 기구에 연결되면 400**(`machines[i].exerciseIds[j]`, "exercise already linked to machine '...'").
- 장소당 기구 최대 60개.
- `weightSteps.unit`을 비우면 연결된 첫 종목의 표시 단위, 종목이 없으면 KG로 채워 저장(종목별 단계와 같은 규칙).

## 3. REST (`/v1/locations`)

응답 `Location`에 선택 필드 추가: `address`, `lat`, `lng`, `placeProvider`, `placeId`, `machines`(항상 배열, 비면 []).

`LocationInput`(POST·PUT)에 선택 필드:
- `place`: `{ "address"?: string, "lat"?: number, "lng"?: number, "provider"?: string, "placeId"?: string }`. **필드 자체가 없으면 그대로 둔다**(PUT). 있으면 통째로 교체: 빈 객체 `{}`면 위치 정보를 지운다.
- `machines`: 배열. **없으면 그대로**(PUT), 있으면 통째로 교체. 보낸 기구에 id가 없으면 새로 만든다.
- POST에서 둘 다 없으면 빈 값.

`PUT /v1/locations/{id}`의 다른 필드(name·barKg·plates·dumbbells·equipment·isDefault)는 지금처럼 전체 교체다(앱은 항상 보냄). MCP는 4절처럼 부분 수정.

## 4. 처방 무게에 적용

`engineSettings(userId, def)`(program/instance/Replay.kt)가 `weightSteps`를 **유효 프로필**로 채운다. 대상 = 현재 장소(`user_settings.current_location_id`, 삭제됐거나 없으면 장소 없음).
종목 id별 우선순위:
1. 현재 장소의 기구 중 그 종목을 `exerciseIds`에 가진 기구의 `weightSteps`
2. 사용자 종목별 단계(`user_settings.exercise_weight_steps`)
3. 그 종목 `exercise.type = 'DUMBBELL'`이고 현재 장소 `dumbbells`가 비어 있지 않으면 `LIST`(kg, values = dumbbells)
4. 없음(기존 반올림)

`EngineSettings.weightStepSources: Map<exerciseId, StepSource>` 추가(엔진은 쓰지 않고 라우트 층 표시용). `StepSource(kind: "LOCATION_MACHINE"|"EXERCISE"|"LOCATION_DUMBBELLS", locationId?, locationName?, machineId?, machineName?)`.
`PlannedSet`에 선택 필드(`rawWeightKg`가 있는 세트에만, EncodeDefault NEVER):
- `stepSource`: 위 kind
- `stepLabel`: 사람이 읽는 출처. LOCATION_MACHINE → `"<장소 이름> · <기구 이름>"`, LOCATION_DUMBBELLS → `"<장소 이름> 덤벨"`, EXERCISE → null(생략)

계획(`plan`·`nextSession`·MCP `get_plan`·회차 화면)은 요청 시점의 현재 장소로 계산한다. 앱이 현재 장소를 바꾸면(설정 PATCH) 계획을 다시 읽는다. 기록·상태·증량 규칙은 장소와 무관(prescription-guard.md 1-2와 같음).

## 5. MCP

도구 2개 추가(도구 수 +2), 기존 `request_deletion`에 엔티티 `gym_location` 추가.

### `list_locations` (읽기)
입력 없음. 출력 `{ currentLocationId, locations: [Location + 각 기구의 연결 종목 이름 exerciseNames, 단계 미리보기 preview(앞 10개, 프로필 단위)] }`.

### `save_location` (쓰기, merge)
```json
{
  "id": "uuid",              // 있으면 수정, 없으면 새 장소(name 필수). 10개 한도 409
  "name": "짐박스 강남역점",
  "isDefault": false,
  "makeCurrent": true,       // true면 설정 currentLocationId를 이 장소로
  "place": { "address": "...", "lat": 37.49, "lng": 127.02 },   // 3절과 같은 규칙. 생략=그대로
  "barKg": 20, "plates": [...], "dumbbells": [...], "equipment": [...],  // 각각 생략=그대로
  "machines": [ { "id"?, "name", "kind"?, "exerciseIds"?, "weightSteps"? | null, "note"? } ],
  "removeMachines": ["<machine id 또는 이름>"]
}
```
- `machines`는 **upsert**: id가 맞거나(없으면) 이름이 같은(대소문자 무시) 기구가 있으면 그 기구에서 **보낸 필드만** 바꾼다(`weightSteps: null`은 단계 삭제). 없으면 추가.
- `removeMachines`가 먼저 적용되고 그다음 `machines`. 없는 id·이름은 400.
- 검증은 REST와 같다(2절). 응답: 저장된 장소(list_locations 항목 모양), `isCurrent`, 텍스트 요약(기구별 미리보기).
- 설명에 "사용자가 다니는 헬스장·보유 기구·기구별 무게 단계를 말하면 쓰세요. 장소 삭제는 request_deletion(entity gym_location). 주소·좌표는 사용자가 준 것만 넣고 지어내지 마세요."

### `request_deletion` entity `gym_location`
라벨 = 장소 이름. 승인 시 REST DELETE와 같은 처리(소프트 삭제, 현재 장소면 비움).

### e2e
`e2e/run.py`에 `list_locations`·`save_location`(새로 만들기 → 기구 upsert → 이름으로 수정 → removeMachines) 호출 케이스와 `request_deletion` gym_location. 쓰기 한도(토큰당 분당 20)를 넘지 않게 별도 연결이 필요하면 G 연결처럼 나눈다.

## 6. 앱

- 운동 장소 목록: 이름 아래 주소(있으면)·기구 수.
- 장소 시트(`location_sheet.dart`): 이름 아래 **주소** 입력(선택, 200자). 지도 버튼은 아직 없음.
- 장소 상세의 **보유 기구** 구역: 목록(이름·종류·연결 종목·단계 미리보기), '기구 추가'·누르면 수정·밀어서 삭제(공통 부품 `core/ui` 규칙). 기구 시트: 이름, 종류 칩, 연결 종목(종목 고르기 재사용, 여러 개), 중량 단계(`core/ui/weight_step_sheet.dart`의 편집 부분 재사용), 메모. 저장은 장소 PUT(`machines` 전체).
- 운동 중: 세트의 `stepLabel`이 있으면 운동 카드 아래 한 줄 "계산 57kg → 50kg · 짐박스 강남 · 라잉 레그컬". 현재 장소를 바꾸면 계획 다시 읽기.
- 웹(PC): 같은 화면을 넓은 폭에서 두 단(왼쪽 장소, 오른쪽 기구 목록)으로.
- 앱 DTO는 모르는 필드를 무시해야 하고, 새 필드는 전부 nullable.

## 7. 회귀 테스트

| 테스트 | 기대 |
| --- | --- |
| 현재 장소 기구 레그컬 SEGMENTS(15~50/5, 60~170/10), 종목 단계 STEP 2.5, raw 57 | 50, stepSource LOCATION_MACHINE, stepLabel "장소 · 기구" |
| 현재 장소 바꿈(기구 없음) | 종목 단계 STEP 2.5 → 55(내림), stepSource EXERCISE |
| 덤벨 종목, 장소 dumbbells [10,12,14], 프로필 없음, raw 13.6 | 12, LOCATION_DUMBBELLS |
| 현재 장소 없음 | 기존과 같음 |
| 옛 PUT(새 필드 없음) | 주소·기구 유지 |
| 한 종목 두 기구 연결 | 400 |
| MCP save_location 이름으로 upsert, weightSteps null | 그 기구 단계만 삭제 |
| request_deletion gym_location 승인 | 소프트 삭제, currentLocationId null |
