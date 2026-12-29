# 분석 탭 개편: 예상치로 채운 한눈 화면 (v1.5, 2026-12-29)

사용자 결정(2026-12-29): 분석 탭 개선 1·2단계(빈칸 채우기·오류 수정·화면 재구성). 시안 `design/analysis/analysis-redesign.html`.
원칙
- 이 탭이 답할 질문은 "다음 프로그램을 어떻게 할까"다. 맨 위에 판단, 아래에 근거.
- 입력을 더 시키지 않는다. 비는 값은 (1) 다른 종목에서 유추(`currentOneRm`, start-weight-inference.md) (2) 진행 중 프로그램의 앞으로 계획으로 채운다.
- 예상치는 **저장하지 않는다**. 응답에서 `estimated`/`source` 로 실제 기록과 구분하고, 화면은 "약"·점선·빗금으로 구분한다. 유추값(INFERRED·PLAN)은 경고 판단에 쓰지 않는다.
- 표본이 모자라면 경고하지 않고 몇 번 더 하면 판단되는지 알려 준다.
- 서버는 코드와 숫자만, 문구는 앱(ARB). DB 변경 없음. MCP 도구 변경 없음.
- `GET /v1/analysis/dashboard` 는 옛 앱을 위해 그대로 둔다(6절 오류 수정만 반영). 새 앱은 부르지 않는다.

공통 규칙(주·tz·대상 세트·반올림·null 생략)은 analysis.md 0절과 같다.

## 1. `GET /v1/analysis/overview?weeks=12&tz=`

`weeks` 4~26(기본 12). 트레이너는 `/v1/trainer/members/{m}/analysis/overview`(기존 `{tool}` 경로에 `overview` 추가). 권한·호출 제한은 다른 도구와 같다. **회원이 신체 수치 공유를 껐으면(shareBody=false)** `body` 는 `{"status": "NOT_SHARED", "series": []}` 만 준다(3절 9번).

```json
{"weeks": 12, "generatedAt": "2026-12-29T06:00:00.000Z", "today": "2026-12-29",
 "program": {"instanceId": "…", "name": "Balanced Strength Powerbuilding V2", "startDate": "2026-12-14", "weekNo": 3, "totalWeeks": 12,
             "repeats": true, "completed": 10, "daysPerWeek": 4, "endsSoon": false},
 "decision": {"headline": "JUST_STARTED", "sessionsToJudge": 6, "changes": 1,
   "stats": {"setSuccessRate": 1.0, "attendanceRate": 1.0, "improving": 4, "tracked": 6},
   "items": [{"key": "VOLUME", "action": "ADD", "reason": "BELOW_TARGET", "muscles": ["HAMSTRINGS"], "sets": 4, "value": 6.0, "target": 10.0},
             {"key": "DELOAD", "action": "KEEP", "reason": "PLANNED_WEEK", "week": 8},
             {"key": "INTENSITY", "action": "KEEP", "reason": "SUCCESS_HIGH", "value": 1.0},
             {"key": "EXERCISE", "action": "KEEP", "reason": "NONE_STUCK"},
             {"key": "DAYS", "action": "KEEP", "reason": "ATTENDANCE_OK", "days": 4, "value": 1.0}]},
 "strength": {"totalKg": 318.68, "lowKg": 270.88, "highKg": 366.48, "estimated": true, "forecastTotalKg": 358.5,
   "forecastDate": "2027-03-07",
   "lifts": [{"key": "BENCH", "exerciseId": "…", "nameKo": "벤치프레스", "currentKg": 88.89, "source": "INFERRED", "estimated": true,
              "lowKg": 75.56, "highKg": 102.22,
              "basis": {"exerciseId": "…", "nameKo": "체스트 프레스 머신", "weightKg": 60.0, "reps": 10, "date": "2026-12-28", "ratio": 1.111},
              "status": "NEW",
              "series": [{"weekStart": "2026-12-14", "kg": 85.2}, {"weekStart": "2026-12-28", "kg": 88.89}],
              "forecast": {"kind": "PLAN", "date": "2027-03-07", "kg": 100.0, "lowKg": 85.0, "highKg": 115.0}}]},
 "exercises": [{"exerciseId": "…", "nameKo": "레그 컬", "meaning": "NORMAL", "sessions": 2, "status": "SAME",
                "baseline": {"date": "2026-12-15", "weightKg": 35.0, "reps": 12}, "baselineKind": "FIRST",
                "last": {"date": "2026-12-28", "weightKg": 35.0, "reps": 12}, "deltaKg": 0.0, "deltaReps": 0}],
 "muscles": [{"muscle": "CHEST", "done": 6.0, "planned": 4.0, "target": 10.0, "typical": 10.0},
             {"muscle": "BACK", "done": 3.0, "planned": 2.0, "target": 10.0, "typical": 5.0, "groupDone": 3.0, "groupPlanned": 4.0}],
 "musclesBasis": "PLAN",
 "body": {"status": "LOSING_MOSTLY_FAT", "weightKg": 91.0, "deltaKg": -1.3, "from": "2026-11-24", "to": "2026-12-28", "pctPerWeek": -0.29,
          "fatPct": 25.0,
          "composition": {"from": {"date": "2026-11-24", "weightKg": 92.3, "leanKg": 68.5, "fatKg": 23.8},
                          "to": {"date": "2026-12-28", "weightKg": 91.0, "leanKg": 68.25, "fatKg": 22.75}},
          "series": [{"weekStart": "2026-11-23", "kg": 92.3}]},
 "flow": {"weeks": [{"weekStart": "2026-12-14", "weekNo": 1, "done": 34, "planned": 0, "current": false, "light": false}],
          "currentDone": 22, "currentPlanned": 20, "weeksSinceLight": 2, "nextLightWeekNo": 8}}
```

최상위 `program`·`strength.totalKg` 등은 없으면 생략, 목록은 빈 배열. 기록이 전혀 없어도 200.

### 1-1. 대표 프로그램 `program`
- 후보 = ACTIVE 인스턴스. 여럿이면 최근 세션(plan_seq 있음)이 가장 늦은 것 → 시작일이 늦은 것 → 만든 시각이 늦은 것. ACTIVE 가 없으면 생략(PAUSED·FINISHED 는 대표가 아님).
- `totalWeeks` = `totalWeeksOf(def)`(없으면 생략). `repeats` = 끝 동작이 REPEAT(phases 기본값)이면 true.
- `weekNo` = 이번 달력 주의 주차. 다음 회차가 속한 프로그램 주(`state.weeksDone + 1`, 반복형은 % totalWeeks, 그 밖은 totalWeeks 로 자름)를 그 회차가 놓인 달력 주에 맞추고 거기서 달력으로 센다(이번 주 회차를 일찍 끝내도 다음 주로 넘어가지 않게). totalWeeks 가 없으면 첫 세션(없으면 첫 계획 회차)의 주가 1. 시작 전이거나 첫 회차가 다음 주 이후면 0.
- `completed` = 끝낸 서로 다른 plan_seq 수.
- `daysPerWeek` = `daysPerWeekOf(def)` 반올림(1~7). 단 끝난 주가 2주 이상 있고 그 주들의 실제 평균 세션 수 반올림값이 더 크면 그 값(A/B 처럼 날 수가 주당 횟수보다 적은 프로그램).
- `endsSoon` = totalWeeks 가 있고 `weekNo == totalWeeks`(반복형도 한 바퀴의 마지막 주면 다음을 정할 때다).

### 1-2. 계획 읽기(공용, 한 번만)
- 대표 프로그램의 `plannedWorkouts(ProgramEngine, ic, ic.state, count, anchor, feasibility = false)`. anchor = max(AnalysisTools.programConflicts 의 anchor, 오늘 − 1일)(지난 예정일이 오늘에 몰리지 않게). `count` = totalWeeks 가 있으면 (totalWeeks − weekNo + 1) × daysPerWeek, 없으면 max(5, cycleWeeks + 2) × daysPerWeek, 1~`PLAN_MAX_COUNT`. 끝이 있는 프로그램은 엔진이 `finished` 에서 멈춘다. 단계(phases)가 반복되는 프로그램은 단계마다 주당 날 수가 달라 회차 수로 못 맞추므로, 첫 회차와 `cycle` 이 달라지는 회차부터 버린다(다음 바퀴가 섞이지 않게). 예외가 나면 빈 계획으로 보고 나머지는 계속 계산한다.
- 이미 세션(삭제 아님, 끝나지 않은 것 포함)이 있는 plan_seq 는 뺀다(기록과 이중으로 세지 않게).
- 회차 날짜 = `scheduledDate ?: expectedDate`, 없으면 직전 회차에서 `7 ÷ daysPerWeek` 일씩 뒤.
- `plan` 은 DOUBLE·CUSTOM 규칙의 무게를 그대로 두므로 1RM 예상(1-3 PLAN)에는 같은 회차 수의 `ProgramEngine.simulate(…, SimScenario.ALL_SUCCESS, …)`(planRows 의 scenario 인자)를 쓰고, 날짜는 planSeq 로 맞춘다.
- "온전한 계획 주" = 다음 주 이후이고 월~일이 모두 계획의 첫 날짜~마지막 날짜 주 안에 있으며, 마지막 계획 주가 아닌 주(끝이 있는 프로그램의 마지막 주와, 위에서 다음 바퀴를 버린 경우의 마지막 주는 포함).
- 세트는 워밍업 제외. 종목을 아직 안 고른 슬롯은 부위·e1RM 계산에서 빼되 세트 수(flow)에는 넣는다.
- 이번 주(일요일까지) 예정 운동(`scheduled_workout`, 삭제·건너뜀 아님, 세션 없음)의 세트도 `muscles.planned`·`flow` 의 이번 주 계획에 더한다.

### 1-3. 근력 `strength`
3대 각각(SQUAT·BENCH·DEADLIFT 순서, 항상 3개).
- `currentKg` 와 `source`: `currentOneRm(allowInfer = true)` 의 값과 source(MEASURED | CALCULATED | ESTIMATED | INFERRED). 없으면 계획에서 `PLAN`: 앞으로 7일 계획 중 그 종목(비율 1) 또는 그 종목을 유추 기준으로 하는 종목(비율 r, 1/4~4배 안, `1/r`)의 목표 무게 × (목표 횟수 + 여유)의 `wideE1rm`. 여유 = 세트 targetRir, 없고 targetRpe 가 있으면 10 − rpe, 둘 다 없으면 2. 합은 20회에서 자른다. 그 종목 자신 우선, 없으면 r 이 1 에 가장 가까운 것. 보조(ASSISTED)·목표 무게 없음은 제외. 그것도 없으면 source `NONE`, 값 생략.
- `estimated` = source 가 INFERRED·PLAN 이거나 confidence 가 LOW. `lowKg`/`highKg`: INFERRED·PLAN ±15%, 그 밖의 LOW ±10%, 나머지는 생략. (±폭은 근거 자료가 없는 어림이다.)
- `basis`: ESTIMATED 는 근거 세트(exerciseId·nameKo 생략, ratio 생략). INFERRED 는 `inferredFrom` 종목의 이름·비율과 그 종목 값의 근거 세트(측정값이면 weightKg = 측정 1RM, reps 1). PLAN 은 그 계획 종목·목표 세트. MEASURED 는 date(= measuredAt 날짜)·weightKg(측정값)·reps 1. CALCULATED 는 `one_rm_measurement` 행의 sourceWeightKg·reps·measuredAt 날짜.
- `series`: 최근 `weeks` 주의 주별 최고 e1RM(값 있는 주만). 자기 기록이 있으면 자기 것, INFERRED 면 원천 종목 것 × ratio. e1RM 은 1~10회, 그 창에 1~10회 세트가 하나도 없으면 11~20회까지(공용 `wideE1rm`: 새로 만드는 함수. 1~10회는 `ProgramEngine.estimateOneRm`, 11~20회는 Strength.kt `looseEstimated` 의 식. looseEstimated 도 이 함수를 쓰게 바꾼다). 마지막 점은 항상 이번 주 = `currentKg`(이번 주에 점이 있으면 바꾼다). PLAN·NONE 은 빈 배열.
- `status`: 자기 기록 기준 1-4 의 종목 상태와 같은 규칙(INFERRED 는 원천 종목 기준). 기록 없으면 NEW.
- `forecast`(없으면 생략)
  - `TREND`: 자기 기록이고 끝난 최근 8주(가벼운 주는 뺀다) 중 값 있는 주가 4개 이상이면 `fitLine` 기울기 b. 4주 뒤 = current + 4b, 주당 변화는 current 의 ±1% 로 자른다. status 가 STALLED 면 b = 0, UP 이면 b ≥ 0, DOWN 이면 b ≤ 0 으로 자른다(칩과 예상이 어긋나지 않게). 범위 = ± max(4 × SE, 2%).
  - `PLAN`: 위가 아니고 계획이 있으면. 창 폭 W = `cycleWeeks ?: 2` 주. 앞 창(지금부터 W 주)과 뒤 창(계획 마지막 W 주)에서 그 종목(또는 INFERRED 원천 종목, 또는 PLAN 원천)의 계획 e1RM 최고값 P0·P1(1-2 의 ALL_SUCCESS 시뮬레이션 기준). 둘 다 있고 두 창이 겹치지 않으며 P1 > P0 일 때만 kg = current × min(P1 ÷ P0, 1 + min(0.10, 0.01n))(n = 오늘부터 마지막 계획 주까지 주 수, 1 이상). 주당 1%·최대 10% 상한은 어림이다. totalWeeks 가 없는 프로그램은 4주 뒤까지. 범위는 estimated 면 ±15%, 아니면 ±5%. `date` = 마지막 계획 주의 일요일.
- 합계: 세 종목 모두 값이 있을 때만 `totalKg`. low/high 는 하나라도 범위가 있으면 (범위 없는 종목은 값 그대로) 합. `estimated` = 하나라도 estimated. `deltaKg` = 세 종목 모두 자기 기록(series 2점 이상)일 때 각 series 첫 점 대비 합의 변화. `forecastTotalKg`·`forecastDate` 는 세 forecast 의 kind·date 가 모두 같을 때만.

### 1-4. 종목별 진척 `exercises`
- 대상: 최근 `weeks` 주(최소 8주)에 작업 세트가 있는 종목. CARDIO 제외. 최대 20개.
- `meaning`: ASSISTED | BODYWEIGHT(무게 없는 횟수) | DURATION | NORMAL.
- 세션마다 최고 세트 하나: 점수 `score` 가 가장 큰 세트. score = NORMAL `w × (1 + reps/30)`, ASSISTED `max(0, 체중 − w) × (1 + reps/30)`(체중 = 최근 체중, 없으면 80), BODYWEIGHT `reps`, DURATION `durationSec`. reps 는 30 에서 자른다. 화면 비교용 점수일 뿐 1RM 으로 보여 주지 않는다.
- `last` = 마지막 세션의 최고 세트. `baseline`: 마지막 세션보다 21일 이상 앞선 세션이 있으면 그중 가장 최근 것(`baselineKind: WEEKS_AGO`), 없으면 첫 세션(`FIRST`). 가벼운 주(1-7) 세션은 다른 후보가 있으면 고르지 않는다. 세션이 1개면 baseline 생략.
- `deltaKg` = last − baseline 무게(둘 다 있을 때, ASSISTED 는 음수가 발전), `deltaReps` = 횟수 차이(DURATION 은 `deltaSec`).
- `status`
  - `NEW`: 세션 1개.
  - 세션 2~3개: last 와 baseline 의 score 비교. +0.5% 초과 `UP`, −3% 미만 `DOWN`, 그 사이 `SAME`. (경고 아님)
  - 세션 4개 이상: 최근 3세션 최고 score 와 그 전 최고 score 비교. +0.5% 초과 `UP`, −3% 미만 `DOWN`, 그 사이 `STALLED`. 가벼운 주(1-7 의 지난 light 주) 세션은 이 비교에서 뺀다(뺀 뒤 4개 미만이면 2~3개 규칙).
  - 비교하는 쪽의 score 가 0 이하이면 `SAME`.
- `stalledWeeks`(STALLED·DOWN 이고 세션 4개 이상): 최고 score 를 처음 낸 날부터 마지막 세션까지 주 수(내림). STALLED 인데 3주 미만이면 `SAME` 으로 내린다(시작 2주 만에 '정체'라고 하지 않게).
- 정렬: 판단(1-8) 항목에 이름이 나온 종목 → 경고(세션 4개 이상 DOWN → STALLED, 그 안에서 주요 종목 먼저, stalledWeeks 큰 순) → UP → SAME → NEW, 같은 상태 안에서는 최근 4주 세트 수 많은 순, 이름 순.

### 1-5. 부위별 세트 `muscles`
- `WEEKLY_SET_TARGETS` 의 12부위를 그 순서로 항상 모두. 크레딧은 주동근 1, 보조근 0.5(`muscleCredits`).
- `done` = 이번 주(월~오늘) 기록, `planned` = 이번 주 남은 계획(1-2), `target` = 주간 목표.
- 등은 광배근(LATS)과 한 부위로도 센다: 주동근이 BACK 이나 LATS 면 1, 보조근에만 있으면 0.5(둘 다 있어도 한 번). `BACK` 행에만 `groupDone`·`groupPlanned` 로 주고, 판단에도 이 값을 쓴다(로우 3세트 + 풀다운 4세트 = 등 7세트).
- `typical` = 판단에 쓰는 보통 한 주. 계획값 = 앞으로 3주의 온전한 계획 주 중 총 세트가 가장 많은 주의 크레딧, 기록값 = 최근 끝난 4주 중 세트가 있는 주의 평균. 둘 다 있으면 부위별 큰 쪽(프로그램 밖에서 늘 하는 운동을 놓치지 않게). `musclesBasis` = 계획값이 있으면 `PLAN`, 기록값만 있으면 `RECENT`, 둘 다 없으면 typical 생략하고 `NONE`.

### 1-6. 몸 `body`
- 체중: 창(`weeks` 주) 안 측정. `weightKg` = 가장 최근, `deltaKg` = 가장 최근 − 창 첫 값(2개 이상이고 7일 이상 벌어졌을 때), `pctPerWeek` = deltaKg ÷ 첫 값 × 100 ÷ (두 측정 사이 일수 ÷ 7), 사이가 14일 미만이면 생략. `series` = 주별 평균(값 있는 주만). 창 안에 없으면 가장 최근 값 하나만.
- 구성: 한 측정의 지방량 = `bodyFatMassKg`, 없으면 체중 × 체지방률. 제지방 = `leanBodyMassKg`, 없으면 체중 − 지방량. 체지방률만 있는 측정은 3일 안의 가장 가까운 체중을 쓴다. `composition.to` = 가장 최근, `from` = 창 안에서 to 보다 14일 이상 앞선 가장 오래된 것(없으면 생략).
- `status`: `NO_DATA`(체중 없음) / `SINGLE`(deltaKg 없음) / `FAST_LOSS`(pctPerWeek ≤ −1.0) / from·to 가 다 있고 |체중 변화| ≥ 0.5 면 줄었을 때 지방 감소가 전체의 절반 이상 `LOSING_MOSTLY_FAT` 아니면 `LOSING_LEAN`, 늘었을 때 제지방 증가가 절반 이상 `GAINING_MOSTLY_LEAN` 아니면 `GAINING_FAT` / 구성이 없으면 `WEIGHT_DOWN`·`WEIGHT_UP`(±0.5kg) / 나머지 `STABLE`. 앞의 조건이 먼저. 앱이 모르는 값·`NOT_SHARED` 는 각각 빈 문구·공유 안 함 안내.

### 1-7. 프로그램 흐름 `flow`
- `weeks`: 대표 프로그램이 있으면 첫 운동 주(없으면 시작 주)부터 마지막 계획 주(totalWeeks 가 없으면 이번 주 + 4주)까지, 없으면 최근 min(weeks, 12) 주. 16주를 넘으면 지난 주를 최대 8주까지 남기고, 그래도 넘으면 뒤를 자른다. 목록은 날짜순, 이번 주는 `current: true`.
- `done` = 그 주 작업 세트 수(프로그램 밖 포함), `planned` = 그 주 남은 계획 세트 수. `weekNo` 는 `program.weekNo` 와 같은 규칙(1 미만, totalWeeks 초과, 첫 운동 주 이전, 프로그램 없음이면 생략, 반복형은 한 바퀴 단위로 돈다).
- `light`(회복주): 아래 둘 중 하나면 true. 지난 주는 기록끼리, 앞으로의 주는 계획끼리 견준다.
  - **양**: 세트 수가 중앙값 × 0.65 이하이고 0 초과. 지난 주 = 최근 26주의 끝난 주 중 세트 있는 주들(4주 이상일 때만), 앞으로의 주 = 온전한 계획 주들(4주 이상일 때만). 단 이런 주가 **3주 이상 이어지면 회복주가 아니다**(피킹처럼 양을 줄이는 단계이거나 오래 쉰 것). 이어짐을 셀 때는 판정하지 않는 주(이번 주, 온전한 계획 주가 4주 미만일 때의 앞으로의 주)도 세트 수가 경계 이하이면 이어 준다. 경계는 온전한 계획 주의 것, 없으면 지난 주의 것.
  - **강도**: 주요 종목(대표 프로그램에서 보조가 아닌 종목, 프로그램이 없으면 3대·오버헤드 프레스)마다 그 주의 최고 e1RM(여유 횟수는 넣지 않은 무게 × 횟수) ÷ 바로 앞 3주의 최고 e1RM 을 구해 평균이 0.85 이하. 5/3/1 의 4주차처럼 세트 수는 같고 무게만 내리는 회복주를 잡는다. 견줄 수 있는 종목이 2개 이상(주요 종목이 1개뿐이면 1개)일 때만. 앞으로의 주는 온전하지 않은 주에도 적용하고, 앞 3주에는 기록과 계획 중 큰 값을 쓴다. 앞의 회복주는 견주는 대상에서 뺀다. 이것도 3주 이상 이어지면 회복주로 보지 않는다.
  - 이번 주는 강도 규칙만(기록과 남은 계획의 최고값으로) 적용한다.
- `weeksSinceLight` = 최근 26주에서 지난주부터 거꾸로, light 도 아니고 세트가 0 도 아닌 끝난 주가 이어진 수. `nextLightWeekNo` = 이번 주를 포함해 앞으로의 첫 light 주 번호(없으면 생략). 판단의 '앞으로 3주 안에 light 주'도 이번 주를 포함한다.

### 1-8. 판단 `decision`
세트 성공률·출석은 대표 프로그램(없으면 최근 4주 전체 목표 세트) 기준.
- `stats.setSuccessRate` = 최근 28일 목표 세트 성공률(10세트 이상일 때), `attendanceRate` = 프로그램 회고의 출석률(계획 6회 이상이고 시작 14일 이상일 때), `improving` = UP 종목 수, `tracked` = 세션 2개 이상 종목 수.
- `items` 는 항상 5개, `action` 이 KEEP·WAIT 이 아닌 것을 앞에, 같은 묶음 안에서는 아래 순서.

| key | 조건(위에서부터) | action · reason · 값 |
|---|---|---|
| `DELOAD` | 끝낸 주 2주 미만(전체 기록) | WAIT · NEED_WEEKS |
| | 이번 주나 다음 주가 light | KEEP · PLANNED_WEEK, `week` |
| | `computeFatigue(…).recommendDeload`(대표 프로그램. lockUser 가 동기화를 막지 않게 **별도 짧은 dbQuery** 로 먼저 불러 결과만 넘긴다. 실패하면 false) | DELOAD · FATIGUE_SIGNALS |
| | weeksSinceLight ≥ 6 이고 앞으로 3주 안에 light 주 없음 | DELOAD · WEEKS_WITHOUT_LIGHT, `count` = weeksSinceLight |
| | nextLightWeekNo 있음 | KEEP · PLANNED_WEEK, `week` |
| | 나머지 | KEEP · NOT_NEEDED, `count` |
| `INTENSITY` | 최근 28일 목표 세트 20 미만 | WAIT · NEED_SETS, `count` = 모자란 세트 |
| | 성공률 < 0.8 | LOWER · SUCCESS_LOW, `value` |
| | 주요 종목(3대·오버헤드 프레스) 중 최근 28일 목표 세트 6 이상·성공률 < 0.7 (가장 낮은 것) | LOWER · LIFT_SUCCESS_LOW, 종목, `value` |
| | 주요 종목 중 STALLED·DOWN 이고 stalledWeeks ≥ 3 | CHANGE_REPS · STALLED, `exerciseId`·`nameKo`·`weeks`(가장 오래된 것) |
| | 성공률 ≥ 0.95 | KEEP · SUCCESS_HIGH, `value` |
| | 나머지 | KEEP · SUCCESS_OK, `value` |
| `EXERCISE` | 주요 종목이 아니면서 최근 28일 목표 세트 6 이상·성공률 < 0.7 (가장 낮은 것) | REPLACE · SUCCESS_LOW, 종목, `value` |
| | 주요 종목이 아니면서 STALLED·DOWN 이고 stalledWeeks ≥ 4 | REPLACE · STALLED, 종목, `weeks` |
| | 세션 4개 이상 종목이 없음 | WAIT · NEED_SESSIONS |
| | 나머지 | KEEP · NONE_STUCK |
| `VOLUME` | musclesBasis NONE | WAIT · NEED_WEEKS |
| | 판단 부위 중 typical < 목표의 70% 인데 DELOAD 가 FATIGUE_SIGNALS 이거나 INTENSITY 가 LOWER 이거나 DAYS 가 REDUCE | KEEP · HOLD_FOR_RECOVERY, `muscles` |
| | 판단 부위 중 typical < 목표의 70% | ADD · BELOW_TARGET, `muscles`(부족분 큰 순 최대 2), `sets` = min(4, 올림(가장 큰 부족분)), `value`·`target` = 첫 부위의 것 |
| | 판단 부위 중 typical 이 20 초과 | REDUCE · ABOVE_RANGE, `muscles`, `value` |
| | 나머지 | KEEP · IN_RANGE |
| `DAYS` | 대표 프로그램 없음 | KEEP · NO_PROGRAM, `days` = 최근 끝난 4주 중 기록 있는 주의 평균 세션 수 반올림. 그런 주가 없으면 WAIT · NEED_WEEKS |
| | 출석 표본 부족(위 기준) | KEEP · ATTENDANCE, `days`, `count` = 완료, `target` = 지금까지 계획 수(완료보다 작으면 완료) |
| | 출석률 < 0.7 | REDUCE · ATTENDANCE_LOW, `days` = max(1, min(daysPerWeek − 1, 실제 주 평균 반올림)), `value`. daysPerWeek 가 1 이면 KEEP · ATTENDANCE_OK |
| | 나머지 | KEEP · ATTENDANCE_OK, `days`, `value` |

- 판단 부위: CHEST, 등(BACK 과 LATS 를 합쳐 센 값, 목표 10, 코드는 BACK), SHOULDERS, QUADS, HAMSTRINGS, BICEPS, TRICEPS. 둔근 등은 보조근으로만 자극되는 일이 많아 막대만 보여 주고 판단에서는 뺀다.
- 근력 `status`·stalledWeeks 가 INFERRED·PLAN 에서 온 것은 판단에 쓰지 않는다(종목별 진척의 실제 종목만 쓴다).
- `changes` = action 이 KEEP·WAIT 이 아닌 수.
- `sessionsToJudge` = 대표 프로그램이 있을 때 max(0, daysPerWeek × 4 − completed)(완료가 4주 분량이면 0). 0 이면 생략.
- `headline`: 기록도 프로그램도 없음 `NO_RECORD` / 프로그램 없음 `NO_PROGRAM` / endsSoon `FINISHING`(changes > 0)·`FINISHING_KEEP` / sessionsToJudge 있음 `JUST_STARTED` / changes > 0 `ADJUST` / `KEEP_GOING`.

## 2. 앱 화면 (웹 /analysis, 트레이너 회원 분석 공용)

- 첫 화면 `AnalysisDashboardPage` 를 새 배치로 바꾼다(경로·클래스 이름 유지). 위에서부터: 제목 줄(프로그램 이름·주차, 기간 메뉴, 범례 '실제 기록'/'예상·계획') → 판단 카드 → [3대 근력 7 : (종목별 진척 + 몸의 변화) 5] → [부위별 이번 주 세트 6 : 프로그램 흐름 6] → '자세히 보기' 도구 칩 8개.
- 넓이 960 이상 2열, 그 아래 1열. 360px 폭에서도 넘치지 않는다. 라이트·다크 모두 `AppColors` 토큰만 쓴다. 색은 의미에만: 초록 정상, 호박 주의(STALLED), 주황빨강 경고(세션 4개 이상 DOWN), 나머지는 중립.
- 예상치 구분: 근력 값이 estimated 면 "약 89 kg", 선은 점선·점은 속 빈 원, 막대는 빗금. 범위는 옅은 띠. 그래프에 마우스를 올리면(터치는 누르면) 값이 보인다.
- 큰 숫자는 정수(합계·1RM) 또는 소수 1자리(체중)까지만. 단위는 기존 `analysisUnit`·`fmtKg` 규칙(종목별 단위).
- 카드마다 마지막에 뜻을 말하는 한 줄. 해당 상세로 가는 '자세히'(근력 추이·정체 구간·부위 균형·프로그램 회고). 회원 분석이면 회원 경로.
- 비어 있는 칸은 "–" 대신 무엇을 하면 채워지는지 쓴다(예: "스쿼트나 레그 프레스를 하면 채워져요").
- 판단 카드의 버튼은 대표 프로그램이 있고 본인 화면일 때 '진행 중 프로그램 보기'(`Routes.instanceDetail(program.instanceId)`) 하나. 다음 프로그램 만들기 연결은 3단계(이번 범위 아님).
- 근력 추이 상세: '3대 1RM 측정 기록' 카드는 overview 의 strength 로(추정이면 '약'과 근거), 신체 수치 카드는 새 몸의 변화 카드로 바꾼다(BMI 뺌).
- 앱에서 dashboard API·DTO·칸 문구는 더 쓰지 않으므로 지운다(서버 경로는 남김).

## 3. 기존 도구 오류 수정(서버)

1. **보조(ASSISTED) 종목**: `ASetRow.assisted` 를 두고(유효 무게 의미 기준) e1RM 계산에서 뺀다. 정체·강도·근력·목표에서 빠지고, 피로도 강도는 RPE 또는 기본값. 성공 판정은 목표 무게 **이하**(+0.01)면 성공.
2. **가장 약한 칸**: 대시보드 `WEAKEST_CELL` 은 rate < 1 이고 전체 성공률보다 0.05 이상 낮을 때만. 아니면 reason `OK`.
3. **균형 표본**: SETS 비율은 base + other < max(8, 5 × weeks) 세트면 `NO_DATA`(기본 4주면 20세트).
4. **출석 경고**: 대시보드 `LOW_ATTENDANCE` 는 계획 6회 이상이고 시작 14일 이상일 때만.
5. **고반복 종목 정체**: `/plateau` 는 창 안 1~10회 세트가 있는 세션이 4개 미만인 종목이면 11~20회까지 넣은 e1RM(`wideE1rm`, Strength.kt looseEstimated 와 같은 식)으로 계산하고 `wideReps: true` 를 준다.
6. **회고 초보 효과**: `highlights.bestGain` 에 `lowStart: true`(그 프로그램의 big3.startKg 가 비교 대상 중 최고 startKg 의 90% 미만). 앱은 "시작 무게가 낮을 때라 빨리 늘었을 수 있어요"를 덧붙인다.
7. **끝날 때 피로도**: 마지막 세션 직후가 아니라 **마지막 3개 세션 각각을 시작하기 직전**의 상위 3부위 평균을 다시 평균한 값(쌓인 피로). 직전 = 그 세션 첫 세트 `at` − 1ms, 모델에 부위가 없으면 그 세션은 0. 세션이 하나도 없으면 생략. 세션 직후 값은 항상 높게 나와 5신호 점수와 어긋났다. 앱 문구는 "마지막 주 쌓인 피로".
8. **근력 상세 3대 표**: 2절.
9. **트레이너에게 신체 수치 노출**: 회원이 공유를 껐는데도(trainer.md 10행) 트레이너의 `/analysis/dashboard` 가 체중·체지방을, `goals`·`goal-forecast` 가 BODY_WEIGHT 목표를 내려 준다. `analysisRead(uid, tool, q, includeBody = true)` 로 바꾸고 트레이너 경로는 `ctx.shareBody` 를 넘긴다. false 면 dashboard 의 BODY 칸은 NO_DATA(값·시리즈·items 없음), GOAL_FORECAST 칸·goals·goal-forecast 에서 BODY_WEIGHT 는 뺀다. overview 의 score 계산용 체중도 80 을 쓴다.

analysis.md 의 해당 절(1·2·3·5·8)도 함께 고친다.

## 4. 테스트

- 서버: 순수 함수(상태·판단·흐름·구성)는 단위 테스트, `/overview` 는 API 테스트(빈 사용자, 머신만 한 사용자의 3대 유추, 계획만 있고 기록 0, 15주 기록, 트레이너 경로, weeks 범위 400). 3절 1~7·9 회귀 테스트. 규칙이 바뀌어 고칠 기존 테스트(의도된 변경): AnalysisPureTest `balance_flags_low_and_high…`·`balance_with_no_push_sets…`·`review_end_fatigue…`, AnalysisApiTest `balance_flags_missing_pull_volume…`.
- 앱: DTO 파싱(모르는 코드·빠진 필드에 안전), 판단 문구 조합, 빈 상태·예상·실제 세 상태 위젯 테스트(폭 1360·700·360 넘침 없음, 라이트·다크), 회원 모드에서 버튼 숨김.
