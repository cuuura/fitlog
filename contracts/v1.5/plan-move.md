# v1.5 계획 12주 조회와 프로그램 날 옮기기 (웹 고도화 1단계 D1·D2)

2026-12-01 작성. 웹 계획 달력(`features/web/plan`)이 쓴다. 안드로이드 앱은 이 API 를 호출하지 않는다(8절).
공통 규칙은 `contracts/v0.1/conventions.md`(에러 형식, 인증), 계획·예정일 규칙은 `contracts/v0.2/engine.md`·`contracts/v1.1/program-start-ext.md`(FIXED_DATE 예정일)를 따른다.
DB: V17 = `program_plan_date` 한 테이블. 동기화 대상 아님(온라인 전용).

## 1. 계획 조회 상한 (D1)

`GET /v1/program-instances/{id}/plan?count=N` 의 `count` 상한을 **8 → 84** 로 올린다(1~84, 기본 3 그대로). 84 = 하루 최대 1회로 12주.
- 범위 밖·정수 아님: 400 `VALIDATION_FAILED`(field=`count`), 메시지 `count must be between 1 and 84`.
- 비용: 엔진 `plan()` 은 회차마다 상태를 한 번 더 굴리는 O(count) 계산이다. 5/3/1 템플릿 84회차가 5~11ms(로컬 측정). 응답 크기만 커지므로(회차당 수 KB) 앱 기본 호출(`count=3`, 계획 캐시 `count=3`, 홈 `count=1`)은 그대로 둔다.
- 프로그램에 끝이 있으면(`durationWeeks`·phases) 남은 회차만큼만 온다(84개보다 적을 수 있음). 이전과 같다.
- 인스턴스 DTO·앱 DTO 변경 없음. MCP `get_plan` 의 `count`(1~8)는 이번에 바꾸지 않는다.

## 2. 날짜 배치 규칙 (옮기기의 바탕)

- `scheduledDate`: **FIXED_DATE** 인스턴스만 엔진 계산값(첫 회차는 마지막 회차 이벤트 다음 날부터 그 날의 weekday, 다음 회차는 앞 예정일 다음 날부터). **SHIFT** 는 서버가 날짜를 모른다(null) — 웹은 오늘부터 순서대로 "예상" 날짜를 계산해 보여 준다(기존 그대로).
- **SHIFT 미래 시작(2026-12-01 추가)**: 아직 한 회차도 반영되지 않았고(`state.seq == 0`) `startDate` 가 인스턴스 `tz` 의 오늘보다 뒤면, **첫 회차(planSeq 1)만** `scheduledDate = startDate` 다(나머지 회차는 null). 시작일이 오늘이거나 지났거나 한 회차라도 기록·건너뛴 뒤에는 이전과 같이 null. 옮긴 날짜(3절)가 있으면 그것이 우선. 인스턴스 `next`, `GET /plan`, preview(`startDate` 있을 때), MCP `get_plan` 모두 같다. 웹의 SHIFT "예상" 날짜 계산은 이 경우 오늘이 아니라 이 `scheduledDate`(=startDate)부터 이어 가야 한다.
- 세션은 날짜가 아니라 `planSeq` 로 회차에 연결된다. 그래서 날짜를 옮겨도 기록·판정·진행(state)은 바뀌지 않는다.

## 3. 설계: 회차(planSeq)별 날짜 덮어쓰기

`program_plan_date(instance_id, plan_seq, date, created_at, updated_at)`, PK (instance_id, plan_seq), 인스턴스 삭제 시 CASCADE.
- 계획 계산 때 이 표를 읽어 해당 회차의 `scheduledDate` 를 **덮어쓴다**. 응답에 `moved: true` 를 달고, FIXED_DATE 면 `originalDate`(옮기기 전 계산된 날짜)도 준다.
- **뒤 회차의 날짜는 변하지 않는다**: FIXED_DATE 의 "앞 예정일 다음 날부터" 연쇄는 옮기기 전 계산값을 기준으로 이어 간다. 월요일 회차를 화요일로 옮겨도 목요일 회차는 목요일이다.
- SHIFT 인스턴스: 옮긴 회차만 `scheduledDate` 를 갖고 나머지는 null 그대로다(`originalDate` 없음).
- **FIXED_DATE 자동 건너뛰기**(`fillAutoSkips`)도 옮긴 날짜를 예정일로 쓴다. 원래 날짜가 지났어도 옮긴 날이 아직이면 건너뛰지 않고, 옮긴 날이 지나면 건너뛴 것으로 본다(`program_skip.skipped_on` = 옮긴 날).
- 이미 한 회차(`planSeq <= state.seq`)의 덮어쓰기는 계산에서 무시된다(계획에 나오지 않음).
- 같은 날에 여러 회차가 겹쳐도 된다(막지 않음). 앞 회차보다 앞선 날로 옮기는 것도 막지 않는다 — 실제 진행 순서는 여전히 planSeq 순서다.
- "이 날부터 이후 전부 N일 밀기"는 별도 이벤트 없이 **일괄 API(5절)로 회차별 덮어쓰기를 한 번에** 쓴다. 이유: 같은 표 하나로 끝나고, SHIFT 인스턴스는 서버가 현재 날짜를 몰라 서버 계산식(+N일)을 만들 수 없지만 클라이언트(웹)는 화면의 날짜를 알기 때문이다.

## 4. 응답 필드 (PlannedWorkout 에 더함)

| 필드 | 타입 | 뜻 |
|---|---|---|
| `moved` | boolean | 날짜를 옮긴 회차면 true (항상 내려옴, 기본 false) |
| `originalDate` | `yyyy-MM-dd`, 생략 가능 | 옮겼고 FIXED_DATE 일 때만, 옮기기 전 예정일 |

`scheduledDate` 는 옮겼으면 옮긴 날짜다. `GET /plan`, 인스턴스 `next`, preview 가 아닌 모든 `PlannedWorkout`(MCP get_plan 포함)에 같이 반영된다. 앱 DTO 는 모르는 필드를 무시한다.

## 5. 엔드포인트 (모두 `/v1/program-instances/{id}` 아래, 인증, 내 인스턴스만)

| 메서드·경로 | 본문 | 응답 |
|---|---|---|
| `PUT /plan/{planSeq}/date` | `{"date":"yyyy-MM-dd"}` | 200 `PlannedWorkout`(그 회차) |
| `DELETE /plan/{planSeq}/date` | 없음 | 204 (덮어쓰기가 없어도 204) |
| `PUT /plan/dates` | `{"moves":[{"planSeq":2,"date":"2026-11-06"}, …]}` (1~84개, planSeq 중복 불가) | 200 `PlannedWorkout[]`(planSeq 오름차순). **전부 맞을 때만 적용**(하나라도 틀리면 아무것도 쓰지 않음) |
| `DELETE /plan/dates` | 없음 | 204. 이 인스턴스의 덮어쓰기 전부 삭제 |

검증:
- 남의 인스턴스·없는 인스턴스: 404.
- `date` 형식이 `yyyy-MM-dd` 가 아니거나 없는 날짜: 400 (field `date`, 일괄은 `moves[i].date`).
- `date` 범위: 인스턴스 `tz` 기준 **오늘 이상, 오늘+365일 이하**. 벗어나면 400.
- `planSeq < 1`: 400. 이미 한(세션 있음) 또는 건너뛴 회차(`planSeq <= state.seq`): 409. 계획에 없는 회차(프로그램 끝 이후, 현재 회차+84 이후): 404.
- 인스턴스가 `FINISHED`: 409. `PAUSED` 는 허용(재개하면 그대로 적용).
- 같은 회차에 다시 PUT 하면 덮어쓴다.
- FIXED_DATE 인스턴스도 weekday 가 아닌 날로 옮길 수 있다(옮긴 회차만 요일 규칙을 벗어남).

## 6. 웹 동작 (D2)

- 계획 달력의 프로그램 회차 칩을 다른 날 칸으로 끌어 놓기(데스크톱 PC). 예정 운동 끌기와 같은 방식이고, 놓은 날이 오늘 이전이면 막는다.
- 오른쪽 상세에 `다른 날로`(날짜 선택)와 옮긴 회차의 `원래대로`(되돌리기, 덮어쓰기 삭제). 옮긴 회차는 칩과 상세에 `옮김` 표시.
- 이번 주 화면도 같은 계획 데이터를 쓰므로 옮긴 날짜로 표시된다.
- SHIFT 의 '예상'(오늘부터 추정) 날짜 규칙은 그대로이고, 옮긴 회차는 '예상'이 아닌 확정 날짜로 보인다.

## 7. 동기화(sync) 대상인가

아니다. 근거:
- 덮어쓰기는 **서버가 계획을 계산할 때만** 쓰이고, 앱은 계획을 `GET plan` 결과(계획 캐시)로 받는다. 앱이 이 값을 만들거나 오프라인에서 바꾸지 않는다.
- 웹 전용 기능(안드로이드 화면에 옮기기 없음)이라 `sync` 엔티티·`server_seq`·충돌 규칙을 늘릴 이유가 없다. 인스턴스를 지우면 FK 연쇄로 같이 지워진다.

## 8. 앱(안드로이드)과의 정합성

- 앱의 예정 날짜 표시(홈 `next.scheduledDate`, 인스턴스 상세 계획 목록, 달력 `next`, 리마인더의 `planDates`)는 모두 서버 `plan`/`instance` 응답의 `scheduledDate` 를 그대로 쓴다. 따라서 **웹에서 옮긴 날짜가 앱에도 그대로 보인다** — 어긋나지 않는다.
- 단, 앱은 계획을 `plan_cache`(count=3)에 저장해 두므로, 앱이 오프라인이거나 아직 갱신(앱 시작·포그라운드 복귀·동기화 직후)하지 않았다면 옮기기 전 날짜를 잠시 보여 준다(기존 캐시 갱신 규칙 그대로, 알려진 한계). 리마인더도 다음 재예약 때 반영된다.
- SHIFT 인스턴스에서 옮긴 회차만 `scheduledDate` 가 생겨 앱의 홈/달력이 그 날짜를 보여 준다(옮긴 회차가 `next` 일 때만). 앱은 `moved` 를 몰라도 동작한다.
