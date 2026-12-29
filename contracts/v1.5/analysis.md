# v1.5 웹 분석 API 계약 (패키지 C)

2026-11-30 작성. 근거: 웹 목업 `design/web/web-mockup.html` 의 분석 탭(대시보드 + 상세 a0~a7).
원칙은 v1.1 과 같다: 점수·추천·집계는 서버 계산, 클라이언트는 결과만 그린다. 응답은 camelCase, 문구는 내리지 않고 **기계가 읽는 코드**만 내린다(앱이 문구를 만든다). null 필드는 응답에서 생략된다(`explicitNulls=false`, 시리즈 배열 안의 null 은 그대로).
공통 규칙은 `contracts/v0.1/conventions.md`(무게 kg, 시각 UTC ISO, 에러 형식), e1RM·RPE 의미는 `contracts/v1.2/phases-rpe.md`, 단위는 `contracts/v1.2/weight-unit.md`(저장·전송은 항상 kg, lb 변환은 앱) 를 따른다.
DB: V15 = `analysis_goal` 한 테이블뿐(목표 저장). MCP 도구는 이번 범위가 아니다.
2026-12-29: 새 화면은 `GET /v1/analysis/overview`(`analysis-overview.md`)를 쓴다. 아래 도구의 규칙 수정(보조 종목·표본·경고 조건·신체 수치 비공유)도 그 문서 3절을 따른다.
a0 근력 추이 상세는 새 엔드포인트가 없다: `GET /v1/exercises/{id}/progress`, `GET /v1/stats/weekly-volume`, `GET /v1/stats/summary` 를 그대로 쓰고, 대시보드 칸만 이 문서 1절이 준다.

## 0. 공통

- 모두 `GET`(목표 저장 제외), 인증 필요, 기존 API 호출 제한(Bucket.API)을 그대로 쓴다. 모두 `/v1` 아래.
- 쿼리 `tz`(IANA, 선택): 주·날짜 경계 시간대. 없으면 가장 최근 세션의 tz, 그것도 없으면 `Asia/Seoul` (`/v1/stats/*` 와 같음). 세션의 날짜는 세션 자기 tz 의 시작 날짜. 잘못된 tz 는 400.
- 주 = 월요일 시작, `weekStart` 는 `yyyy-MM-dd`. **현재 주는 아직 끝나지 않은 부분 주**다. 기울기·원인 비교처럼 부분 주가 값을 왜곡하는 계산은 **끝난 주만** 쓰고, 시리즈에는 현재 주를 `partial: true` 로 표시해 같이 준다.
- 대상 세트 = 삭제·워밍업 아님 + 끝낸(completedAt) 세트 + (reps > 0 또는 duration > 0). 종목·세션이 삭제된 것은 제외. 기록은 최근 1100일(약 3년)까지만 읽는다.
- e1RM: 사용자 설정 공식(기본 EPLEY), 세트의 weight_kg > 0 이고 reps 1~10 인 세트만 계산(`ProgramEngine.estimateOneRm`, 기존 /stats 와 같음). 덤벨은 한쪽 무게 그대로, 맨몸(추가 무게만 있는 세트)은 e1RM 대상 아님.
- 보조(ASSISTED) 종목(유효 무게 의미 기준)은 무게가 도움 무게라 e1RM 을 계산하지 않는다(정체·강도·근력·목표에서 빠지고, 피로도 강도는 RPE 또는 기본값).
- 트레이너 경로에서 회원이 신체 수치 공유를 껐으면(`shareBody=false`) `dashboard` 의 `BODY` 칸은 `NO_DATA`(value·series 생략, items 빈 배열), `GOAL_FORECAST` 칸·`goals`·`goal-forecast` 에서 `BODY_WEIGHT` 목표를 뺀다.
- RPE: 세트의 `rpe`, 없고 `rir` 만 있으면 `10 − rir`. 둘 다 없으면 없음.
- 반올림: kg 소수 2자리, 비율·성공률·점유율 소수 3자리, 퍼센트 소수 2자리.
- 오류: 쿼리 범위 밖·정수 아님 → 400 `VALIDATION_FAILED`(field=쿼리 이름). 인증 없음 401.
- 표본이 부족하면 필드를 생략하거나 항목을 뺀다. "데이터 없음" 은 빈 배열 또는 생략이지 오류가 아니다.

## 1. 대시보드 `GET /v1/analysis/dashboard?weeks=12`

`weeks` 4~26(기본 12): 근력·강도·체중 시리즈의 길이. 나머지 도구는 각자의 기본 기간(아래 절)을 쓴다.

```json
{"weeks": 12, "generatedAt": "2026-11-30T03:00:00.000Z",
 "tiles": [{"key": "STRENGTH_TREND", "group": "STRENGTH", "value": 437.5, "unit": "KG", "delta": 22.5,
            "series": [415.0, 418.0, null, 423.0], "warn": false, "status": "RISING", "reason": "STRENGTH_UP",
            "items": [{"key": "SQUAT", "nameKo": "스쿼트", "exerciseId": "…", "value": 160.0, "secondary": 12.5}]}]}
```

모든 칸이 같은 모양(`Tile`)이고 항상 9개, 순서는 목업 그대로. 필드: `key`, `group`(STRENGTH | RECOVERY | BALANCE | HABIT), `value`(핵심 숫자), `unit`(KG | PERCENT_FRACTION | COUNT | SCORE | WEEKS | RATIO | KG_PER_WEEK), `delta`(기간 변화), `series`(스파크라인, null 은 빈 주), `warn`(주황 테두리), `status`(도구별 코드), `reason`(짧은 코드 하나), `count`(칩의 개수), `date`(yyyy-MM-dd), `items`(보조 막대·목록: `key`, `nameKo`, `exerciseId`, `value`, `secondary`, `status`, `date`).

| key | group | value | series | warn / status / reason |
|---|---|---|---|---|
| `STRENGTH_TREND` | STRENGTH | 3대 e1RM 합(kg, 로그 기반) | 주별 합 `weeks` 개(세 종목이 모두 있는 주만 값, 빈 주는 앞 값을 최대 3주 이어 씀) | status RISING(delta ≥ +0.5%) / FLAT / FALLING(≤ −0.5%) / NO_DATA. reason STRENGTH_UP·STRENGTH_FLAT·STRENGTH_DOWN·NO_DATA. warn = FALLING. `delta` = 시리즈 첫 값→끝 값(kg). items = 세 종목(key SQUAT·BENCH·DEADLIFT, value 현재 e1RM, secondary 기간 변화) |
| `PLATEAU` | STRENGTH | 가장 오래 정체된 종목의 `stalledWeeks`(unit WEEKS) | 그 종목의 주별 e1RM | count = STALLED·FALLING 종목 수, warn = count > 0, status STALLED/FALLING/OK/NO_DATA, reason PLATEAU_FOUND·PLATEAU_NONE·NO_DATA. items = 해당 종목 최대 3(value 주당 %, secondary stalledWeeks, status) |
| `GOAL_FORECAST` | STRENGTH | (없음) | (없음) | `date` = ON_TRACK 목표 중 예측일이 가장 빠른 것. count = 목표 수. items = 목표마다(key = goal key, value = 달성률 current/target, date = 예측일, status). status ON_TRACK/NO_TREND/REACHED/NO_GOALS, reason GOALS_ON_TRACK·GOAL_NO_TREND·ALL_REACHED·NO_GOALS. warn false |
| `MUSCLE_FATIGUE` | RECOVERY | 지금 가장 높은 부위 점수(unit SCORE) | 그 부위의 14일 일별 점수 | count = `upcomingConflicts` 수, warn = count > 0. status HIGH(≥ 65)/MODERATE(≥ 45)/LOW/NO_DATA, reason UPCOMING_CONFLICT·HIGH_FATIGUE(top ≥ 70)·OK·NO_DATA. items = 상위 4 부위(key 근육 코드, value 점수) |
| `INTENSITY` | RECOVERY | 세트가 10개 이상인 가장 최근 주의 90% 이상 세트 점유율(unit PERCENT_FRACTION, 0~1) | 주별 90% 이상 점유율(세트 없는 주 null) | status RISING(최근 4주 평균 − 처음 4주 평균 ≥ +0.04, weeks ≥ 8 일 때만)/FALLING(≤ −0.04)/STABLE/NO_DATA, reason HEAVY_HIGH(점유율 ≥ 0.15)·HEAVY_RISING·HEAVY_FALLING·STABLE·NO_DATA, warn = HEAVY_HIGH |
| `BALANCE` | BALANCE | 밀기:당기기 값(= 당기기 ÷ 밀기, unit RATIO) | (없음) | count = 범위 밖(LOW·HIGH) 비율 수, warn = count > 0, status OUT_OF_RANGE/BALANCED/NO_DATA, reason 같은 이름. items = 6개 비율(key, value, status) |
| `BODY` | BALANCE | 최근 체중(kg) | 주별 평균 체중 | delta = 기간 변화, status DOWN(≤ −0.5kg)/UP(≥ +0.5kg)/FLAT/NO_DATA, reason WEIGHT_DOWN·WEIGHT_UP·WEIGHT_FLAT·NO_DATA. items = [{key BODY_FAT_PCT, value 최근 체지방률}] (없으면 빈 목록) |
| `SUCCESS_PATTERNS` | HABIT | 전체 세트 성공률(unit PERCENT_FRACTION) | (없음) | items = 쉰 날 구간(REST_0·REST_1·REST_2PLUS, value 성공률) + 가장 약한 칸(key WEAKEST_CELL, exerciseId, nameKo, value 성공률, secondary 요일 1=월~7=일; 그 칸의 성공률이 1 미만이고 전체 성공률보다 0.05 이상 낮을 때만 넣는다). status OK/NO_DATA, reason WEAKEST_CELL·OK·NO_DATA |
| `PROGRAM_REVIEW` | HABIT | 진행 중(없으면 가장 최근) 프로그램의 주당 증가(unit KG_PER_WEEK) | (없음) | count = 전체 프로그램 수. items = 최근 4개(key 인스턴스 id, nameKo 프로그램 이름, value 주당 증가, secondary 출석률). status ACTIVE/ENDED/NONE, reason LOW_ATTENDANCE(대표 프로그램 출석 < 0.7 이고 계획 6회 이상·시작 14일 이상)·OK·NONE |

대시보드는 각 상세 응답과 같은 계산 함수를 쓰므로 숫자가 어긋나지 않는다.

## 2. 정체 구간 `GET /v1/analysis/plateau?weeks=8` (a1)

`weeks` 8~26(기본 8). 창 = 현재 주 포함 `weeks` 개 주. 끝난 주 = 현재 주를 뺀 `weeks − 1` 개.

```json
{"exercises": [{
  "exerciseId": "…", "nameKo": "벤치프레스", "sessions": 14,
  "series": [{"weekStart": "2026-10-05", "e1rmKg": 98.0, "partial": false}],
  "bestE1rmKg": 104.5, "bestWeekStart": "2026-10-26",
  "slopePctPerWeek": 0.12, "slopeKgPerWeek": 0.13, "status": "STALLED", "stalledWeeks": 3,
  "causes": {
    "recent":   {"weeklySets": 12.0, "avgRpe": 8.7, "sessionsPerWeek": 2.0},
    "previous": {"weeklySets": 18.0, "avgRpe": 8.1, "sessionsPerWeek": 2.0},
    "delta":    {"weeklySets": -6.0, "avgRpe": 0.6, "sessionsPerWeek": 0.0},
    "codes": ["SETS_DOWN", "RPE_UP"]}}]}
```

(`PlateauResult` 는 `weeks` 필드도 가진다.)
- 대상 종목: 창 안에서 e1RM 계산 가능한 세트가 있는 **세션이 4개 이상**(`sessions`)이고, 최근 4개 끝난 주 중 값이 있는 주가 2개 이상. 창 안에 1~10회 세트가 있는 세션이 4개 미만인 종목은 11~20회까지 넣은 e1RM(1~10회는 설정 공식 그대로, 11~20회는 같은 식을 늘려 씀)으로 다시 세고 계산하며, 그때 항목에 `wideReps: true`(아니면 생략).
- `series`: 창의 모든 주(값 없는 주는 `e1rmKg` 생략). 주별 값 = 그 주 그 종목의 최고 e1RM(kg).
- `slopePctPerWeek`: 최근 4개 끝난 주 중 값이 있는 주들(x = 주 번호 0~3)의 최소제곱 기울기(kg/주) ÷ 그 값들의 평균 × 100. `slopeKgPerWeek` 는 같은 기울기(kg).
- `status`: `RISING`(≥ +0.5) / `FALLING`(≤ −0.5) / `STALLED`(그 사이). 경계값은 포함.
- `bestWeekStart`: 창 안(현재 주 포함) 최고 e1RM 의 주(같은 값이면 가장 이른 주). `stalledWeeks` = 마지막 끝난 주 − `bestWeekStart` (주 수, 최고가 현재 주 또는 마지막 끝난 주면 0).
- `causes`: 끝난 주만. recent = 마지막 3개 끝난 주, previous = 그 앞 3개 끝난 주. `weeklySets` = 그 종목 작업 세트 수 ÷ 3, `avgRpe` = RPE 가 있는 세트의 평균(없으면 생략), `sessionsPerWeek` = 그 종목을 한 세션 수 ÷ 3. `delta` = recent − previous(RPE 는 양쪽 다 있을 때만). previous 구간에 세트가 0 이면 `causes` 생략.
- `causes.codes`(status 가 STALLED·FALLING 일 때만, 해당하는 것 모두): `SETS_DOWN`(previous 세트 > 0 이고 변화율 ≤ −20%), `RPE_UP`(RPE 변화 ≥ +0.5), `FREQUENCY_DOWN`(주당 세션 수 변화 ≤ −0.5), 하나도 없으면 `NO_CLEAR_CAUSE`. RISING 이면 빈 배열.
- 정렬: FALLING → STALLED → RISING 순, 같으면 `stalledWeeks` 큰 순, 이름 순.

## 3. 부위·근력 균형 `GET /v1/analysis/balance?weeks=4` (a2)

`weeks` 1~12(기본 4). 창 = 현재 주 포함 `weeks` 개 주(부분 주 포함).

```json
{"weeks": 4, "ratios": [
  {"key": "PUSH_PULL", "kind": "SETS", "base": 24.5, "other": 18.0, "value": 0.735, "rangeMin": 1.0, "rangeMax": 1.2,
   "status": "LOW", "lackingMuscles": ["BACK", "LATS", "REAR_DELTS", "BICEPS"]}],
 "suggestions": [{"exerciseId": "…", "nameKo": "시티드 케이블 로우", "muscle": "BACK", "reason": "최근 7일 등 3/10세트", "deficitSets": 7.0, "relatedLift": null}]}
```

세트 수 = 근육 크레딧: 주동근 1, 보조근 0.5(`/stats/weekly-volume` 과 같음). 값 = `other ÷ base`(목업의 "1 : 값").

| key | kind | base (분모) | other (분자) | 권장 범위 |
|---|---|---|---|---|
| `PUSH_PULL` | SETS | CHEST + SHOULDERS + TRICEPS | BACK + LATS + REAR_DELTS + BICEPS | 1.0 ~ 1.2 |
| `CHEST_BACK` | SETS | CHEST | BACK + LATS | 1.0 ~ 1.3 |
| `QUADS_HAMSTRINGS` | SETS | QUADS | HAMSTRINGS | 0.6 ~ 1.0 |
| `FRONT_REAR_DELT` | SETS | SHOULDERS(전면·측면) | REAR_DELTS | 0.8 ~ 1.2 |
| `SQUAT_DEADLIFT` | E1RM | 데드리프트 e1RM | 스쿼트 e1RM | 0.80 ~ 0.90 |
| `BENCH_SQUAT` | E1RM | 스쿼트 e1RM | 벤치프레스 e1RM | 0.65 ~ 0.75 |

- TRAPS·FOREARMS·LOWER_BACK 등은 어느 쪽에도 넣지 않는다(보조근 크레딧이 반대편 종목에서 새는 것을 막기 위해).
- E1RM 종류: 기본 종목 3대(스쿼트·벤치·데드, `Big3` 고정 id)의 현재 1RM = `records.currentOneRm`(실측 > 환산 > 최근 90일 기록 추정, 유추 제외)과 같은 값.
- `status`: `IN`(min ≤ 값 ≤ max) / `LOW`(< min) / `HIGH`(> max) / `NO_DATA`. SETS 종류에서 base + other < max(8, 5 × weeks) 세트(기본 4주면 20세트)면 `NO_DATA`(value 생략). base = 0 이고 other > 0 이면 value 생략, status `HIGH`. other = 0 이고 표본이 충분하면 value 0, `LOW`. E1RM 종류에서 한 종목이라도 1RM 이 없으면 NO_DATA.
- `lackingMuscles`(SETS 종류, 범위 밖일 때): LOW 면 other 쪽 근육, HIGH 면 base 쪽 근육. 범위 안이면 빈 배열.
- `suggestions`: 범위 밖인 SETS 비율의 `lackingMuscles` 합집합에 대해 기존 `recommendations/accessories` 로직(`accessoryRecommendations`)의 상위 20개 중 그 근육 항목을 최대 5개(원래 순서). 그 모듈은 최근 7일 주간 목표 세트 대비 부족한 근육만 추천하므로, 4주 평균으로는 낮지만 지난주엔 채운 근육은 빠질 수 있다.
- 권장 범위는 기본값이다. 앱이 설정에서 바꾸면 `value` 로 직접 다시 판정하면 된다(서버는 범위를 저장하지 않는다).

## 4. 강도 분포 `GET /v1/analysis/intensity?weeks=12` (a3)

`weeks` 4~26(기본 12).

```json
{"weeks": [{"weekStart": "2026-09-28", "buckets": [8, 15, 18, 13, 6], "total": 60, "heavySets": 19,
            "heavyShare": 0.1, "deload": false, "partial": false}],
 "bucketEdges": [0.6, 0.7, 0.8, 0.9]}
```

- 각 작업 세트의 강도 = `weightKg ÷ (그 날짜까지 그 종목의 최고 e1RM)`. 최고 e1RM 은 **그 세트의 날짜(세션 로컬 날짜) 당일 기록 포함, 전체 이력(1100일) 누적 최대**. 그 시점에 종목의 e1RM 이 없으면(계산 가능한 세트가 아직 없음) 세트를 건너뛴다. weight ≤ 0·null 이거나 reps 없는 세트도 건너뛴다. 워밍업 제외. reps > 10 세트는 e1RM 에는 못 쓰지만 강도 구간에는 들어간다.
- `buckets` 는 5칸: `< 60%`, `60~70`, `70~80`, `80~90`, `≥ 90`(`[0.6,0.7)` 형식, 아래 경계 포함). `heavySets` = 80% 이상(마지막 두 칸), `heavyShare` = `buckets[4] ÷ total`(total 0 이면 생략). 세트 없는 주도 0 으로 포함, 최신 주가 마지막, 현재 주는 `partial: true`.
- `deload`: 현재 주가 아닌 주에 대해, 직전 최대 4개 주 중 세트가 있는 주가 2개 이상이고 그 `heavySets` 평균(baseline)이 6 이상이며 이번 주 `total ≥ 1` 이고 `heavySets ≤ baseline ÷ 3` 이면 true, 그때 `deloadBaselineHeavySets` = baseline(소수 1자리, 아니면 생략). 세트가 아예 없는 주(휴식)는 디로드가 아니다. 현재 주는 항상 false.

## 5. 프로그램 회고 `GET /v1/analysis/program-review?limit=20` (a4)

`limit` 1~50(기본 20). 삭제되지 않은 모든 인스턴스(진행 중·일시정지·끝남), 시작일 최신순.

```json
{"programs": [{
  "instanceId": "…", "programId": "…", "name": "nSuns 5/3/1 LP 4일", "status": "ACTIVE",
  "startDate": "2026-09-22", "weeks": 10,
  "attendance": {"completed": 36, "skipped": 2, "planned": 40, "rate": 0.9},
  "setSuccess": {"sets": 420, "successes": 382, "rate": 0.91},
  "big3": {"startKg": 415.0, "endKg": 437.5, "gainPerWeekKg": 2.25},
  "endFatigue": {"score": 38, "level": "MODERATE"},
  "mostFailedExercise": {"exerciseId": "…", "nameKo": "오버헤드 프레스", "sets": 40, "successRate": 0.74}}],
 "highlights": {"bestGain": {"instanceId": "…", "gainPerWeekKg": 3.5}, "mostConsistent": {"instanceId": "…", "rate": 0.96},
                "mostFailedExercise": {"exerciseId": "…", "nameKo": "…", "sets": 120, "successRate": 0.74}}}
```

- `endDate`: FINISHED 면 `finishedAt` 의 인스턴스 tz 날짜, 아니면 생략. 기간의 끝 기준일 `endRef` = endDate(끝남) / 오늘(ACTIVE) / 마지막 활동일(PAUSED: 마지막 세션·건너뛰기, 없으면 시작일). `weeks` = `ceil((endRef − startDate + 1) ÷ 7)`(최소 1).
- `attendance`: `completed` = 그 인스턴스의 끝난 세션(plan_seq 있음)의 서로 다른 plan_seq 수, `skipped` = 건너뛰기(program_skip) 중 completed 에 없는 plan_seq 수, `planned` = `round(주당 날 수 × (endRef − startDate + 1) ÷ 7)`(주당 날 수 = phases 가 있으면 단계별 days 수의 주 가중 평균, 없으면 정의의 days 수). `rate = completed ÷ max(planned, completed + skipped)`, 최대 1. 분모가 0 이면 `rate` 생략.
- `setSuccess`: 그 인스턴스 세션의 작업 세트 중 `target_reps > 0` 인 세트(드롭 세트 `set_type=DROP` 제외). 성공 = `reps ≥ target_reps` 이고 (목표 무게가 있으면 기록 무게 ≥ 목표 무게 − 0.01, 보조(ASSISTED) 종목은 기록 무게 ≤ 목표 무게 + 0.01). 목표 세트가 없으면 `rate` 생략.
- `big3`: 스냅샷 = 그 기간의 세 종목 각각의 최고 e1RM. 시작 = `[시작일 − 21일, 시작일 + 6일]`, 끝 = `[endRef − 27일, endRef]`(둘 다 28일 폭, 로컬 날짜). 세 종목이 모두 있어야 값(합계 kg)이 나온다. `gainPerWeekKg = (end − start) ÷ ((endRef − startDate + 1) ÷ 7)`, 기간이 28일 미만이면 생략.
- `endFatigue`: 끝날 때 **쌓인 부위 피로도**. 그 인스턴스의 마지막 3개 세션 각각을 시작하기 직전(그 세션 첫 세트 `at` − 1ms)에 9절 모델을 계산해 점수가 높은 3개 부위 평균을 내고(부위가 없으면 0), 그 값들을 다시 평균한다. 기존 5신호 점수(`/program-instances/{id}/fatigue`)와 다른 값이다. level: < 30 LOW, < 50 MODERATE, ≥ 50 HIGH. 세션이 없으면 생략.
- `mostFailedExercise`: 그 인스턴스에서 목표 세트가 6개 이상인 종목 중 성공률이 가장 낮은 것(1.0 미만일 때만; 같으면 세트 많은 순). `highlights.mostFailedExercise` 는 응답에 든 프로그램들의 목표 세트를 합쳐 같은 규칙. `bestGain` = `gainPerWeekKg` 최대, `mostConsistent` = 출석 `rate` 최대(둘 다 `weeks ≥ 4` 인 프로그램만). 후보 없으면 생략. `bestGain.lowStart: true` = 그 프로그램의 `big3.startKg` 가 비교 대상 중 최고 `startKg` 의 90% 미만(시작 무게가 낮아 빨리 늘었을 수 있음, 아니면 생략).
- 프로그램 판정 문구("잘 맞음" 등)는 내리지 않는다.

## 6. 목표 저장 `/v1/analysis/goals` (a5)

테이블 `analysis_goal`(V15): `id`, `user_id`(ON DELETE CASCADE — 계정 삭제는 `app_user` 하드 삭제의 FK 연쇄로 함께 지워진다), `type`(EXERCISE | BIG3_TOTAL | BODY_WEIGHT), `exercise_id`(EXERCISE 일 때만, 종목 삭제 시 CASCADE), `target_kg numeric(6,2)`, `start_kg numeric(6,2)`(설정 시점 현재값, 없으면 null), `created_at`, `updated_at`. (user, type, exercise) 유니크. 동기화 대상 아님(온라인 전용).

- `GET /v1/analysis/goals` → `{"goals": [Goal]}` (생성 순)
- `PUT /v1/analysis/goals` 본문 `{"type": "EXERCISE", "exerciseId": "…", "targetKg": 110}` → 200 `Goal`. (type, exerciseId) 가 같으면 덮어쓴다(upsert, `startKg` 도 새로 잡는다). EXERCISE 가 아니면 `exerciseId` 를 보내면 400.
- `DELETE /v1/analysis/goals?type=EXERCISE&exerciseId=…` → 204. 없으면 404.
- `Goal` = `{"key": "EXERCISE:<uuid>" | "BIG3_TOTAL" | "BODY_WEIGHT", "type", "exerciseId", "nameKo", "targetKg", "startKg", "createdAt", "updatedAt"}`.
- 검증: EXERCISE·BIG3_TOTAL `targetKg` 1~1500, BODY_WEIGHT 20~400. EXERCISE 는 보이는 종목(기본 또는 내 종목)이어야 한다(아니면 404). 사용자당 최대 20개(새 목표가 넘으면 400 `goals`, 덮어쓰기는 무관).
- 방향: 근력 목표(EXERCISE·BIG3_TOTAL)는 항상 위(현재가 이미 목표 이상이면 REACHED). BODY_WEIGHT 만 `startKg` 가 있으면 `targetKg ≥ startKg` 면 위, 아니면 아래, `startKg` 가 없으면 위.

## 7. 목표 예측 `GET /v1/analysis/goal-forecast` (a5)

```json
{"goals": [{
  "key": "EXERCISE:…", "type": "EXERCISE", "exerciseId": "…", "nameKo": "벤치프레스", "targetKg": 110.0, "startKg": 100.0,
  "currentKg": 104.5, "status": "ON_TRACK", "sampleWeeks": 6,
  "slopeKgPerWeek": 0.6, "slopeStdErrKgPerWeek": 0.25,
  "predictedDate": "2027-02-10", "optimisticDate": "2027-01-27", "pessimisticDate": "2027-03-16",
  "series": [{"weekStart": "2026-10-05", "valueKg": 102.0, "excluded": false}]}]}
```

- 값의 종류: EXERCISE = 주별 최고 e1RM(kg), BIG3_TOTAL = 세 종목 주별 최고 e1RM 합(없는 주는 앞 값을 최대 3주 이어 쓰고, 세 종목이 모두 있는 주만 값), BODY_WEIGHT = 주별 평균 체중.
- `series` = 현재 주 포함 9개 주. 회귀 창 = 그중 끝난 8개 주(현재 주 제외). EXERCISE·BIG3_TOTAL 이면 **디로드 주를 회귀에서 뺀다**(`excluded: true`, 판정은 4절 `deload` 규칙을 전 종목 합산 세트 기준으로). BODY_WEIGHT 는 디로드와 무관해 빼지 않는다. 값이 없는 주는 `valueKg` 생략.
- `currentKg` = EXERCISE·BIG3_TOTAL 은 최근 4주(현재 주 포함) 값 중 최고, BODY_WEIGHT 는 가장 최근 값이 있는 주의 평균 체중.
- 회귀: 값이 있고 제외되지 않은 주 n 개가 4 이상이면 x = 주 번호(0~7)에 최소제곱. 기울기 b(kg/주), 잔차 분산 s² = SSE ÷ (n − 2), 표준오차 SE = √(s² ÷ Sxx). `sampleWeeks` = n.
- 상태:
  - `REACHED`: 위 방향 `currentKg ≥ targetKg`, 아래 방향 `currentKg ≤ targetKg`.
  - `NO_TREND`: n < 4(reason `INSUFFICIENT_DATA`), 또는 기울기가 목표 방향이 아니거나 `|b| < currentKg × 0.001`(reason `FLAT_OR_WRONG_DIRECTION`), 또는 예측이 104주를 넘음(reason `HORIZON_EXCEEDED`). 이때 날짜는 모두 생략.
  - `ON_TRACK`: 그 외. `predictedDate` = 오늘 + `(target − current) ÷ b` 주(반올림한 일 수). `optimisticDate` = 기울기 `b + SE`(아래 방향이면 `b − SE`), `pessimisticDate` = 기울기 `b − SE`(아래 방향이면 `b + SE`). 그 기울기가 목표 방향이 아니거나 0.1%/주 미만이거나 104주를 넘으면 생략 = 끝 열림.
- 목표가 없으면 빈 목록. 현재 값이 아예 없으면(기록 없음) `status: NO_TREND, reason: INSUFFICIENT_DATA`, `currentKg` 생략.

## 8. 성공 패턴 `GET /v1/analysis/success-patterns?weeks=26` (a6)

`weeks` 4~52(기본 26). 창 = 현재 주 포함 `weeks` 개 주.

```json
{"weeks": 26, "overall": {"sets": 1284, "successes": 1143, "rate": 0.89},
 "exercises": [{"exerciseId": "…", "nameKo": "스쿼트", "sets": 340}],
 "weekdayExercise": [{"weekday": 6, "exerciseId": "…", "sets": 28, "successes": 22, "rate": 0.786}],
 "restDays": [{"bucket": "0", "sets": 210, "successes": 160, "rate": 0.762}],
 "readiness": [{"bucket": "HIGH", "sets": 120, "successes": 112, "rate": 0.933}],
 "minSamples": {"cell": 5, "bucket": 10}}
```

- 대상 세트 = 0절 공통 대상 중 **목표(`target_reps > 0`)가 있는 작업 세트**(프로그램·예정 운동에서 복사된 목표; 자유 기록은 목표가 없어 제외), 드롭 세트 제외. 성공 판정은 5절 `setSuccess` 와 같다.
- `exercises`: 창 안 목표 세트가 가장 많은 상위 6개 종목(같으면 이름 순). `weekday`: ISO 요일 1=월 ~ 7=일(세션 로컬 날짜).
- `weekdayExercise`: 위 상위 6개 종목 × 요일. 표본 `sets < 5` 인 칸은 뺀다.
- `restDays`: 세션 전 쉰 날 수 = (그 세션 로컬 날짜 − 직전 세션 로컬 날짜 − 1), 구간 `"0"`, `"1"`, `"2PLUS"`. 직전 세션이 없으면(첫 기록) 제외. 직전 세션은 창 밖(이전 이력)에서도 찾는다. 표본 `sets < 10` 이면 구간을 뺀다.
- `readiness`: 세션의 운동 전 컨디션(세 항목 중 입력된 값의 평균, 없으면 제외) 구간 `LOW`(< 2.5, 1~2), `MID`(2.5 ≤ x < 3.5, 3), `HIGH`(≥ 3.5, 4~5). 표본 `sets < 10` 이면 뺀다. 컨디션을 쓰지 않으면 빈 배열.
- 모든 `rate` = successes ÷ sets. 목표 세트가 없으면 `overall = {sets: 0, successes: 0}`(rate 생략), 나머지 빈 배열.

## 9. 부위별 피로도 `GET /v1/analysis/muscle-fatigue` (a7)

```json
{"asOf": "2026-11-30T03:00:00.000Z",
 "muscles": [{"muscle": "CHEST", "score": 78, "rawLoad": 3.12, "referenceLoad": 4.0, "hoursToRecovered": 41,
              "series": [{"date": "2026-11-17", "score": 20}]}],
 "upcomingConflicts": [{"source": "SCHEDULED", "refId": "…", "title": "하체 A", "date": "2026-12-02", "dateEstimated": false,
                        "muscles": [{"muscle": "QUADS", "predictedScore": 62}]}],
 "model": {"halfLifeHours": {"LARGE": 48, "MEDIUM": 36, "SMALL": 24}, "recoveredBelow": 30, "conflictAtLeast": 50}}
```

**부하 계산**
- 세트마다 부하 `L = 근육 계수 × 강도`. 근육 계수: 주동근 1.0, 보조근 0.5(주동근과 같은 코드·중복 제외). `CARDIO`·`FULL_BODY` 코드와 CARDIO 종목은 제외.
- 강도: RPE 가 있으면 `rpe ÷ 10`(0.1~1.0으로 자름), 없으면 `weightKg ÷ (그 날짜까지 그 종목 최고 e1RM)`(4절과 같은 방식, 0.3~1.0으로 자름), 둘 다 못 구하면 0.75.
- 시각 = 세트 `completedAt`(없으면 세션 시작).

**감쇠**: 부위 `m` 의 시각 t 부하 `raw_m(t) = Σ L_i × 0.5^((t − t_i) ÷ H_m)` (t_i ≤ t). 반감기 H: 큰 근육 48시간(QUADS, HAMSTRINGS, GLUTES, CHEST, BACK, LATS, LOWER_BACK), 중간 36시간(SHOULDERS, TRAPS, TRICEPS, ADDUCTORS, 그 밖의 모르는 코드), 작은 근육 24시간(BICEPS, REAR_DELTS, FOREARMS, CALVES, ABS, OBLIQUES).

**정규화**: `score = min(100, round(raw ÷ ref × 100))`. `ref(m) = max(P90, 4.0)`. P90 = 지난 56일 중 그 부위가 자극받은 날(그 날 세트 기여가 있는 날)마다의 일 최고 부하(그 날 시작 이월분과 그 날 세트 직후 값의 최대)를 모아 최근접 순위(nearest-rank, ⌈0.9n⌉ 번째) 백분위, 그런 날이 4일 미만이면 P90 을 쓰지 않고 4.0. 4.0 = "RPE 8 세트 5개 분량" 바닥값이라 처음 쓰는 사용자는 세트 하나로 100 이 되지 않는다.

**출력**
- `muscles`: 최근 14일 안에 부하가 있었던 부위만, `score` 내림차순. `score`(지금), `rawLoad`, `referenceLoad`.
- `hoursToRecovered`: 지금 점수가 30 미만(반올림 점수 기준, raw ÷ ref < 0.295)이면 0, 아니면 새 운동이 없다고 보고 그 값 아래로 내려갈 때까지의 시간(올림, 최대 336).
- `series`: 오늘 포함 최근 14일(오래된 날부터), 날짜별 **그 날 점수의 최고값**(그 날 시작 시점 이월 부하와 그 날 세트 직후 값 중 최대; 오늘은 지금까지). 같은 `referenceLoad` 로 정규화.
- `upcomingConflicts`: 앞으로 7일(오늘 포함) 예정 세션 중 그 세션 운동들의 **주동근**(primary_muscle) 가운데 예정 시각의 예측 점수가 50 이상인 부위가 있는 것(그 부위만 `muscles` 에, 점수 내림차순). 예측 = 지금까지 쌓인 부하를 예정 시각까지 감쇠만 시킨 값(다른 예정 세션의 부하는 더하지 않음). 예정 시각은 날짜의 현지 정오(오늘이고 정오가 지났으면 지금).
  - `SCHEDULED`: `scheduled_workout`(삭제·건너뜀 아님, 아직 세션이 없는 것), `date` = planned_date, `refId` = 예정 운동 id.
  - `PROGRAM`: ACTIVE 인스턴스의 다음 계획 회차들. FIXED_DATE 면 예정일이 오늘~+6일인 회차, SHIFT(날짜 없음)면 다음 한 회차만 "내일"로 가정(`dateEstimated: true`). 종목을 아직 고르지 않은 슬롯은 제외. `refId` = 인스턴스 id, `planSeq` 포함, `title` = 날 이름.
  - 날짜 오름차순, 같으면 SCHEDULED 먼저.
- 기록이 없으면 `muscles`, `upcomingConflicts` 모두 빈 배열.

## 10. 알려진 한계

- 값은 모두 로그에서 계산한 e1RM(실측 1RM 아님). `/v1/me/strength-summary`(실측 우선)와 숫자가 다를 수 있다.
- 강도 분포·피로도의 "그 날짜까지 최고 e1RM" 은 누적 최대라 오래 쉰 뒤에는 강도가 낮게 나온다.
- 균형 추천은 기존 추천 모듈의 최근 7일 부족분 기준이다.
- 프로그램 출석의 `planned` 는 정의의 주당 날 수 × 경과 주의 근사다(SHIFT 정책엔 예정일이 없다).
- 목표 예측은 선형 추세 가정이다. 프로그램 종료일과의 비교는 서버가 하지 않는다(앱이 `predictedDate` 와 인스턴스 `totalWeeks` 로 비교).
- 요청 한 번에 최근 1100일 세트를 모두 읽는다(대시보드는 한 번만 읽어 전 칸이 공유). 아주 많은 기록(수만 세트)에선 수백 ms 가 걸릴 수 있다.
