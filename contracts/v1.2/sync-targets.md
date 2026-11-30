# v1.2 W1 — 기기에만 남던 값의 서버 동기화 (sync-targets)

2026-11-30. 로드맵 '알려진 제한' 3개 해소. 원칙: 새 필드는 모두 선택, 구버전 앱·서버가 서로 깨지지 않는다. DB 는 V14 하나.

## 1. 세트 목표 값 (workout_set)

기존에 앱 로컬 세트에만 있던 계획 필드 5개를 서버에 둔다. (이미 서버에 있던 `targetReps`·`targetWeightKg`·`targetRepsMax`·`targetRir`·`targetRestSec`·`plannedSetKey`·`isAmrap`·`setType`은 변경 없음.)

| 필드(JSON·앱) | 컬럼(V14) | 타입·검증 | 뜻 |
| --- | --- | --- | --- |
| `targetRpe` | `target_rpe` numeric(3,1) | 1~10, 0.5 단위 | RPE 하중 세트의 목표 RPE (운동 화면 'RPE 8' 칩) |
| `targetDurationSec` | `target_duration_sec` int | 1~3600 | 시간 세트 목표(초). DOUBLE 이면 하한 |
| `targetDurationMaxSec` | `target_duration_max_sec` int | `targetDurationSec` 이상, 3600 이하 | 시간 세트 목표 상한(DOUBLE) |
| `totalRepsMin` | `total_reps_min` int | 1~1000 | 총 반복 목표 최소('남은 반복' 칩) |
| `totalRepsMax` | `total_reps_max` int | `totalRepsMin` 이상, 1000 이하 | 총 반복 목표 최대 |

- 어디에 실리나: `PUT /v1/sessions/{id}` 와 `GET` 세트 객체, 동기화 push·pull 의 `workout_set` payload(같은 Session DTO 세트 객체), 내보내기 JSON(`/v1/export` 의 세트 객체). 값이 없으면 키를 생략한다.
- 내보내기 JSON 세트에는 위 5개를 값이 있을 때만 싣는다. 내보내기 JSON 은 가져오기 스키마(`contracts/v0.3/import.schema.json`)를 통과해야 하므로 스키마 `set` 에 같은 5개를 선택 필드로 추가했다(범위 검사만 하고 가져올 때는 쓰지 않는다 — 기록 가져오기이지 계획 복원이 아님). 기존 목표 필드(`plannedSetKey`·`targetReps` 등)는 예전처럼 내보내지 않는다. CSV 는 변하지 않는다.
- 검증 실패는 기존 세트 검증과 같이 400(`/exercises/i/sets/j/<필드>`).
- **구버전 앱 → 새 서버**: 새 필드를 안 보내면 null 로 저장, 아무 일도 없다. **새 서버 → 구버전 앱**: 구버전 DTO 는 모르는 키를 무시한다(앱 `WorkoutSet.fromJson` 은 키별 읽기). **새 앱 → 구버전 서버**: 구버전 서버는 모르는 키를 무시(ignoreUnknownKeys)하고 로컬 값은 남는다. **구버전 서버 → 새 앱**: 응답에 키가 없으면 앱은 로컬에 있던 값을 지우지 않는다(null 은 덮어쓰지 않음).
- 앱은 로컬 값을 서버 값으로 덮을 때 서버가 null 이면 기존 로컬 값을 유지한다(모르는 서버 보호). 목표는 기록이 아니라 계획이므로 충돌 해소는 기존 세트 LWW 를 그대로 따른다.

## 2. 맨몸 사다리 단계 표시

서버 변경 없음. `PlannedExercise.ladder {index, count}` 는 계획 API 가 이미 준다. 앱이 시작 때의 단계 맵(세션 id → lift 키 → ladder)을 메모리에만 두어 재시작 때 사라졌으므로, 앱 로컬 저장소(SharedPreferences, 최근 20개 세션)에 함께 저장하고 필요할 때 읽는다. 이유: 계획 캐시는 세션이 끝나면 다음 회차로 넘어가 '시작 때의 단계'를 잃고, 서버에 세션별 단계를 새로 두면 마이그레이션·동기화 대상만 늘어난다. 세션 요약의 '다음엔 …' 비교도 같은 값으로 재시작 뒤에도 동작한다. 다른 기기에서는 단계 표시가 없을 수 있다(그 기기에서 시작한 세션만 표시, 알려진 한계).

## 3. 끝난 프로그램 결과 (Instance.result)

- `program_instance.start_state jsonb` (V14): 인스턴스를 만들 때(시작·NEXT_PROGRAM 이어서 시작) 초기 상태(tm·working·e1rm 포함)를 그대로 저장. 기존 행은 `initial_state` 로 채움(정의 교체한 인스턴스는 교체 시점 값이 시작 값이 되는 한계). 정의 교체는 이 값을 건드리지 않는다.
- `Instance.result` (선택, **status 가 FINISHED 이고 finishedAt 이 있을 때만**; 목록·단건·MCP 공통):
```json
"result": {
  "sessionsDone": 24,
  "lifts": [
    {"key": "squat", "exerciseId": "…", "kind": "TM", "startKg": 100.0, "endKg": 120.0}
  ]
}
```
  - `sessionsDone`: 이 인스턴스에 연결된 종료·미삭제 세션의 서로 다른 planSeq 수(건너뛴 회차 제외, 정의 교체 전 회차 포함)
  - `lifts`: 정의의 lifts 순서. `kind` TM(끝 상태 tm 에 있는 키)·E1RM(e1rm 에 있는 키)·WORKING(working 에만 있는 키). `startKg` 는 시작 상태에 그 키가 없으면 생략. `exerciseId` 는 정의 `lifts[key].exercise.id`(슬롯 미선택이면 생략)
  - 기간은 기존 `startDate`·`finishedAt`, 주 수는 `weeksDone`·`totalWeeks`
  - 계산은 서버(로드맵 0절 계산은 서버 원칙). 앱은 표시만 한다.
- 구버전 앱은 `result` 를 무시하고 끝 값만 보인다. 새 앱 + 구버전 서버(`result` 없음)는 기존 표시(끝 값만)로 대체한다.

## 4. 앱 화면

- 끝난 프로그램 타일: 종목별 '스쿼트 TM 100 → 120kg' 줄(변화 있으면 '+20'), 기간 'M.d ~ M.d', 'N주', '완료 N회'.
- 문구는 ARB `gapW1*` 접두어. 실기기 확인 51~55(`app/README.md`).
