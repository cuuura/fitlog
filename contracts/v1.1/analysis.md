# v1.1 분석·피로도·기구 계약 (STA-5, STA-7, LOG-6, FTG-1~3, EXR-3·4, PRG-9·10, LOG-5)

2026-11-28 작성. 사용자 결정이 없던 값은 아래 기본값으로 정했다(기능 정의서에 '기본값'으로 반영, 나중에 바꿀 수 있음).
원칙: 점수·추천·집계는 서버 계산(복제 방지), 앱은 결과만 보여 준다. 원판 괄호 표기(PRG-10)만 앱 순수 함수(비밀 아님, 오프라인 필요).
DB: V11 = 이 문서(V8 신체·근력, V9 단계, V10 종목별 단위는 다른 스레드).

## 1. 집계 (STA-5, STA-7, LOG-6)

공통: 사용자 tz(설정 또는 세션 tz) 기준, 주는 월요일 시작. 대상 세트 = 삭제·워밍업 아님, reps > 0(또는 duration > 0). 드롭 세트는 세트 수에 포함, 볼륨에도 포함.

### `GET /v1/stats/weekly-volume?weeks=8` (1~52)
```json
{"weeks": [{"weekStart": "2026-11-23", "muscles": [{"muscle": "CHEST", "sets": 12.5, "volumeKg": 8400.0}], "totalSets": 40.0, "totalVolumeKg": 23100.0, "sessions": 4}]}
```
- 세트 수: 주동근 1, 보조근(secondary_muscles) 0.5. 볼륨(무게×횟수)은 주동근에만. 덤벨은 기록 무게(한쪽) 그대로, 맨몸은 체중+추가 무게(체중 없으면 추가 무게만)
- 비어 있는 주도 0으로 포함, 최신 주가 마지막
- 상한 26→52(2026-12-01, 기록 탭 요약의 1년 기간). `sessions`(선택, 기본 0) = 그 주에 대상 세트가 있는 세션 수. 앱은 없어도 0으로 읽는다

### `GET /v1/stats/summary?period=WEEK|MONTH&date=yyyy-MM-dd`
date 가 든 주(월~일) 또는 달.
```json
{"from": "2026-11-23", "to": "2026-11-29", "sessions": 4, "totalSets": 72, "volumeKg": 23100.0,
 "durationMin": 260, "caloriesKcal": 1450, "prCount": 3,
 "oneRmChanges": [{"exerciseId": "...", "nameKo": "스쿼트", "fromKg": 130.0, "toKg": 135.0}],
 "bodyweight": {"fromKg": 80.2, "toKg": 79.6},
 "previous": {"sessions": 3, "volumeKg": 20500.0, "caloriesKcal": 1200}}
```
- oneRmChanges: 기간 안에 한 종목마다 최고 e1RM(현재 추정식)과 기간 시작 전 90일 최고를 비교, 둘 다 있고 다르면. 최대 10개, 변화량 큰 순
- bodyweight: 기간 안 첫·마지막 체중, 없으면 null
- prCount: 기간 안 세션에서 나온 PR 수(기존 STA-3 기준)

### 칼로리 추정 (LOG-6)
- 세션 칼로리 = MET × 체중(kg, 세션 날짜 기준 가장 가까운 이전 체중, 없으면 최신) × 시간(h). 시간 = endedAt − startedAt(최대 4시간), endedAt 없으면 계산 안 함
- MET: 근력 세션 5.0, 세션 시간의 절반 이상이 CARDIO 종목 세트(duration 합)면 7.0. 체중 없으면 null
- 세션 요약 응답(앱이 쓰는 세션 상세·요약 API)에 `caloriesKcal`(정수, null 가능)과 표시용 '추정' 라벨 기준 `caloriesEstimated: true`

## 2. 피로도·디로드 (FTG-1, FTG-2, FTG-3)

### 운동 전 컨디션 (FTG-2)
- `workout_session` 에 `readiness_sleep`, `readiness_energy`, `readiness_soreness` (smallint 1~5, NULL) 추가. 동기화 session payload 에 `readiness: {"sleep":4,"energy":3,"soreness":2}` (없으면 생략). 5가 가장 좋음, soreness 는 5 = 근육통 없음
- 설정 `readinessCheckEnabled` (기본 false). 켜면 앱이 프로그램 운동 시작 직전에 세 칸(각 1~5 칩, 건너뛰기 가능) 시트를 띄운다

### 점수 (FTG-1) `GET /v1/program-instances/{id}/fatigue?sleep=&energy=&soreness=`
쿼리의 컨디션은 선택(아직 세션 전이라 앱이 넘김).
```json
{"score": 55, "level": "HIGH", "recommendDeload": true, "deloadPercent": 0.1,
 "reasons": [{"code": "VOLUME_SPIKE", "text": "최근 7일 볼륨이 평소보다 42% 많아요"}],
 "suppressed": false}
```
신호(그 인스턴스에 속한 세션 기준, 컨디션만 오늘 값):
| code | 조건 | 점수 |
|---|---|---|
| VOLUME_SPIKE | 최근 7일 볼륨 ÷ 그 전 28일 주평균(2주 이상 기록 있을 때) ≥ 1.3 / ≥ 1.5 | 20 / 30 |
| REPS_DROP | 같은 종목·같은 무게(±0.01) 세트의 횟수가 직전 같은 무게 때보다 2회 이상 준 종목이 최근 2회차에 2개 이상 | 20 |
| FAIL_STREAK | state.failStreak 최댓값 ≥ 2 / ≥ 3 | 20 / 30 |
| RPE_RISE | 최근 2회차 본운동 작업 세트 평균 RPE − 그 전 4회차 평균 ≥ 1.0 (양쪽 각 3세트 이상 기록) | 15 |
| LOW_READINESS | (sleep + energy + soreness)/3 ≤ 2 / ≤ 2.5 | 20 / 10 |
- score = 합, 최대 100. level: < 30 LOW, < 50 MODERATE, ≥ 50 HIGH. recommendDeload = HIGH
- suppressed: 최근 7일 안에 그 인스턴스에서 디로드 결정(수락·거절)을 했으면 true, 그때 recommendDeload=false
- deloadPercent: 정의의 규칙 deloadPercent 중 본운동 키 첫 값, 없으면 0.1

### 디로드 결정 (FTG-3) `POST /v1/program-instances/{id}/deload-today`
`{"planSeq": 12, "accept": true}` → 수락이면 `{"workout": PlannedWorkout}`(그 회차 작업 세트 무게 × (1 − deloadPercent), 기존 roundWeight, 워밍업 제외), 거절이면 204.
- 새 테이블 `deload_decision(id, user_id, instance_id, plan_seq, accepted, percent, created_at)`, (instance_id, plan_seq) 유니크(다시 보내면 덮어씀)
- 엔진: `ProgramEvent.Completed` 에 `deload: Boolean = false` 추가. Replay 가 수락된 결정이 있는 planSeq 의 완료 이벤트에 true 를 넣는다. deload=true 회차는 판정(성공·실패·연속 횟수·e1rm 갱신)을 하지 않고 날·주만 넘긴다
- 피로도 점수와 결정 API 는 온라인 전용. 오프라인이면 앱은 배너를 띄우지 않는다
- MCP `get_fatigue`(instanceId) 읽기 도구 추가(e2e 케이스 필수). 결정은 앱에서만

## 3. 기구·장소 (EXR-3, EXR-4, PRG-10)

- 새 테이블 `gym_location(id, user_id, name, is_default, bar_kg numeric(5,2) default 20, plates jsonb default '[]', dumbbells jsonb default '[]', equipment text[] default '{}', created_at, updated_at, deleted_at)`
  - plates: `[{"kg": 20, "pairs": 2}]` (한 쌍 = 양쪽 한 장씩), dumbbells: `[2, 4, 6, ...]`(kg)
  - equipment 코드: BARBELL, RACK, BENCH, DUMBBELL, CABLE, MACHINE, SMITH, PULLUP_BAR, DIP_BAR, KETTLEBELL, BAND, CARDIO
- REST: `GET/POST /v1/locations`, `PUT/DELETE /v1/locations/{id}`. 사용자당 최대 10. is_default 는 하나만(새로 켜면 나머지 끔). 설정 `currentLocationId` (null 허용). 동기화 대상 아님(온라인, 앱은 마지막 응답 캐시)
- `exercise.equipment text[] NOT NULL DEFAULT '{}'`: 그 종목에 필요한 기구. 시드 갱신: 기본 종목 전부 지정(바벨 종목 BARBELL(+스쿼트·프레스류 RACK, 벤치류 BENCH), 덤벨 DUMBBELL(+벤치류 BENCH), 케이블 CABLE, 머신 MACHINE, 풀업·친업 PULLUP_BAR, 딥스 DIP_BAR, 맨몸 나머지 빈 배열, 밴드 BAND, 유산소 CARDIO). 사용자 종목은 빈 배열(필터에서 항상 보임), 종목 입력에 equipment 선택 필드
- EXR-4: 종목 검색 `GET /v1/exercises?locationId=` 이면 equipment ⊆ 장소 equipment 인 종목만. 장소 equipment 가 비어 있으면 필터 안 함. 응답 종목에 `equipment`
- PRG-10(앱): 바벨 무게 → 한쪽 원판 조합(큰 것부터 탐욕, 장소 plates 의 pairs 한도, 장소 없으면 25·20·15·10·5·2.5·1.25 무제한) 괄호 표기 '100kg (20+15+5)'. 정확히 못 만들면 가장 가까운 아래 무게와 '≈' 표시. 덤벨은 장소 dumbbells 중 가장 가까운 값 안내. 설정 '원판 표기' 기본 켬. 표시 단위는 설정 단위(lb 원판 목록은 다른 스레드의 단위 작업을 따른다)

## 4. 보조운동 추천 (PRG-9) `GET /v1/recommendations/accessories?instanceId=&locationId=&limit=5`
```json
{"items": [{"exerciseId": "...", "nameKo": "루마니안 데드리프트", "muscle": "HAMSTRINGS",
  "reason": "이번 주 햄스트링 3/10세트", "deficitSets": 7.0, "relatedLift": "deadlift"}]}
```
- 주간 목표 세트(기본): CHEST·BACK·LATS·SHOULDERS·QUADS·HAMSTRINGS·GLUTES 10, BICEPS·TRICEPS·REAR_DELTS·CALVES·ABS 6. 최근 7일 세트 수(1절 계산)와의 차이 = 부족량
- 후보: 부족 큰 근육 순으로, 주동근이 그 근육이고 장소 기구로 가능하며 그 인스턴스 정의에 없는 종목. 점수 = 부족량 + 본인이 90일 안에 한 종목 +2 + 본운동과 같은 기본 동작 계열(inference_base_exercise_id 가 본운동 종목이거나 같은 주동근) +1
- locationId 생략 시 설정 currentLocationId, 그것도 없으면 기구 필터 없음
- MCP `recommend_accessories` 읽기 도구(e2e 케이스 필수)

## 5. 밴드·유산소 기록 (LOG-5 나머지)

DB 열은 이미 있다(duration_sec, distance_m, band_level). 앱 기록 화면에서 종목 type 별 입력:
- BAND: 밴드 강도 칩(XL 아주 약함·L 약함·M 중간·H 강함·XH 아주 강함 → band_level 'XL'..'XH') + 횟수
- CARDIO: 시간(분:초) + 거리(km, 선택) — 무게·횟수 칸 대신. 휴식 타이머 기본 끔
- 맨몸 시간 세트(플랭크 등, 종목에 기록 유형이 시간이면): 시간만. (PRG-21 시간 세트의 기록 쪽 토대)
- 동기화·가져오기·내보내기는 이미 열이 있으니 앱 DTO 에 빠진 필드만 채운다. 볼륨·e1RM 계산에서는 제외

## 6. 앱 화면

- 기록 탭 위 또는 MY 탭: '주간·월간 요약' 카드(세션 수·볼륨·시간·칼로리 추정·PR, 지난 기간 대비 ▲▼), 눌러서 요약 화면(주/월 전환, 1RM 변화 목록, 체중 변화)과 '부위별 볼륨' 화면(최근 8주 막대, 근육별 이번 주 세트 vs 목표 막대). 그래프는 기존 fl_chart·색 토큰
- 세션 요약: 칼로리 '약 320kcal (추정)'
- 운동 시작 흐름(start_program_flow): readinessCheckEnabled 면 컨디션 시트 → fatigue 호출 → recommendDeload 면 운동 화면 맨 위 배너 '피로가 쌓였어요 · 오늘 무게 10% 낮추기' [낮추기][그대로]. 낮추기 → deload-today accept, 받은 계획으로 아직 안 한 세트 목표 무게 교체. 그대로 → accept:false. 이유 한 줄 펼쳐 보기. 설정에 '운동 전 컨디션 묻기' 토글
- MY 탭 '운동 장소': 목록(기본 표시, ⋮ 수정·삭제), 추가·수정은 전체 시트(이름, 기구 칩, 빈 봉, 원판 쌍 수 스텝퍼, 덤벨 목록). 운동 화면 앱바에서 현재 장소 바꾸기. 종목 고르기 화면 '이 장소에서 가능한 것만' 칩(기본 켬, 장소가 있을 때)
- 세트 무게 옆 원판 괄호 표기(바벨), 덤벨 가까운 값
- 프로그램 인스턴스 상세·보조 종목 추가 시트: '추천 보조운동' 구역(이유 한 줄, 누르면 추가)
- 기존 ui-consistency 규칙 준수

## 7. 테스트 기준

서버: 주 경계·tz, 보조근 0.5, 맨몸 체중, 빈 주, summary 이전 기간 비교·oneRmChanges, 칼로리(체중 없음 null, 유산소 MET), 피로도 신호 각각과 합·수준·suppressed, deload-today 무게·재전송 덮어쓰기, deload 회차 판정 제외(엔진 단위 + replay), 장소 CRUD·기본 하나·10개 제한, 기구 필터(빈 장소=필터 없음), 추천 순서·제외, MCP 2개 e2e.
앱: 요약·볼륨 화면 렌더, 컨디션 시트 on/off, 배너 낮추기→목표 무게 교체, 원판 조합(정확·근사·pairs 한도·lb), 장소 시트 검증, 종목 필터 칩, 밴드·유산소 입력 저장.
