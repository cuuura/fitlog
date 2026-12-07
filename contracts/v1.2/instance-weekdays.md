# 진행 중 프로그램의 요일 바꾸기·요일 고정 (2026-12-02)

사용자 사례: AI가 만든 주 4회 프로그램이 월·수·금·일로 잡혔고, 사용자는 월·화·목·금을 원함. 진행 중 인스턴스에서 앱은 정책(SHIFT/FIXED_DATE) 전환만 되고 요일은 못 바꾸며, MCP는 정의 전체를 다시 보내야 요일이 바뀌고 정책은 못 바꾼다.

DB 변경 없음. 엔진(`engine/`) 변경 없음. 모든 새 필드는 선택이다.

## 1. REST `PATCH /v1/program-instances/{id}`

`PatchInstance`에 선택 필드 `weekdays`(날 키 → `MON`~`SUN`)를 추가한다. 시작 때의 `weekdays`와 같은 뜻이다.

- 인스턴스 정의 사본의 `days[].weekday`만 바꾼다(`applyWeekdays` 재사용). 안 준 날은 그대로. 원본 프로그램은 바뀌지 않는다.
- 검증: 모르는 날 키·잘못된 요일 400 `weekdays.<key>`, 바꾼 뒤 같은 요일 중복 400 `weekdays`.
- 중복 판정 범위(2026-12-03 보강, 시작·preview·MCP 공통 `applyWeekdays`): 단계(`phases`)가 있으면 **같은 단계 안에서만** 겹치면 안 된다(단계마다 날 키가 달라 같은 요일을 쓰는 게 정상). 어느 단계에도 없는 날은 따로 한 묶음, 단계가 없으면 전체가 한 묶음. 앱도 같은 규칙(`program_phase.dart` `weekdayGroups`).
- `skipPolicy`와 함께 올 수 있다. 순서는 **요일 먼저 적용 → 정책 검사**. 결과 정책이 FIXED_DATE인데 요일 없는 날이 남으면 지금과 같은 400.
- 지난 회차·기록은 다시 판정하지 않는다. 진행 중(끝나지 않은) 회차가 있어도 허용한다(세트·무게는 그대로이고 예정일만 달라진다).
- FIXED_DATE에서 다음 예정일은 기존 규칙 그대로(마지막 반영일 다음 날부터 그 날의 요일을 찾음). 요일을 바꾼 것 때문에 과거 날짜가 새로 '자동 건너뜀'으로 생기면 안 된다. 옮긴 날짜(plan-move) 중 아직 지나지 않은 회차의 것은 지운다(요일을 새로 정했으므로).
- 변경 이력(program-history.md): 정의가 실제로 바뀌었으면 `DEFINITION` 종류로 한 건 남기고(되돌리기 가능, 기존 정의 교체와 같은 방식), 정책이 바뀌었으면 기존대로 `STATUS` 한 건.
- 응답은 지금과 같은 `Instance`(바뀐 `definition`, `next`의 예정일 포함).

## 2. MCP `edit_program_instance`

새 입력 두 개: `weekdays`(날 키 → 요일), `skipPolicy`(`SHIFT`|`FIXED_DATE`).

- 호출 모양은 셋 중 하나: `definition` / `swap` / **일정만**(`weekdays`·`skipPolicy` 중 하나 이상). `definition`과 `weekdays`·`skipPolicy`는 함께 줄 수 있다(정의 적용 뒤 요일·정책 적용). `swap`과는 함께 못 쓴다.
- 일정만 바꿀 때는 무게 검사(처방 차단)를 하지 않는다(무게가 안 바뀐다).
- 응답 structured에 선택 필드 `schedule`: `{ skipPolicy, weekdays: { A: "MON", … }, upcoming: [{ date?, dayKey, dayName }] }`(다음 4회차, SHIFT면 date 없음). text에도 "요일: A 월 · B 화 … / 요일 고정(또는 밀기) / 다음 예정: 12/3(목) A …"를 넣는다.
- 도구 설명에 추가: "요일만 바꾸려면 weekdays, 정해진 요일에 고정하려면 skipPolicy FIXED_DATE. SHIFT(기본)는 날짜를 고정하지 않고 운동한 순서대로 다음 회차가 나온다(요일은 표시일 뿐). 사용자가 '월·화·목·금에 한다'처럼 요일을 정했으면 weekdays + FIXED_DATE."
- `start_program` 설명과 서버 안내문(INSTRUCTIONS), `resources/prompts/program-ko.txt`에도 한 줄: 사용자가 요일을 말했으면 프로그램 `days[].weekday`를 그 요일로 적고 시작할 때 `skipPolicy: FIXED_DATE`를 쓸 것, 임의로 다른 요일을 고르지 말 것.
- `list_program_instances`·`get_plan` 응답에 `skipPolicy`와 날별 요일이 보이는지 확인하고, 안 보이면 넣는다.
- `e2e/run.py`에 일정만 바꾸는 호출 케이스 추가(쓰기 한도 분당 20 주의).

## 3. 앱 (`features/programs/instance_detail_page.dart`)

- '건너뛴 날 처리'(정책) 구역에 '운동 요일' 줄: 지금 요일 요약("A 월 · B 화 · C 목 · D 금", 없으면 "정해지지 않음")과 [요일 바꾸기](키 `instance-weekdays-edit`).
- 누르면 공통 입력 시트(`showFormSheet`): 날마다 요일 칩 한 줄(시작 화면 일정 카드의 요일 칩과 같은 모양, 키 `instance-weekday-<dayKey>-<MON..SUN>`), 같은 요일을 두 날이 쓰면 저장 버튼 비활성 + 안내 문구. 저장은 `PATCH`의 `weekdays`(바뀐 날만). 실패는 시트 안에 표시.
- 요일이 하나도 없는 프로그램에서 '요일 고정'을 고르면(지금은 비활성) 요일 시트를 먼저 띄우고, 저장할 때 `weekdays`와 `skipPolicy: FIXED_DATE`를 한 번에 보낸다.
- 저장 뒤 인스턴스·계획·목록·달력 provider를 새로 고친다.
- `InstancePatch`에 `weekdays`(비면 안 보냄). 웹(`features/web/`)은 이번 범위 아님.

## 4. 요일과 '원본이 바뀜'·최신 정의 적용 (2026-12-03)

사용자 사례: 요일만 바꾼 진행에 '원본 프로그램이 바뀌었어요'가 뜨고, '최신 정의 적용'을 누르면 오류가 나거나 요일이 원본 요일로 돌아감.

- 요일(`days[].weekday`)은 진행마다 따로 정하는 일정이다. '원본과 같은가'(`definitionRevision`·`stale`) 비교에서 요일 차이는 무시한다. 요일만 바꾼 진행은 `definitionRevision`이 그대로이고 `stale`이 아니다.
- 최신 정의 적용(보낸 정의가 원본 프로그램의 현재 정의 그대로일 때, `update_program`의 `applyToInstances` 포함): 이 진행에서 따로 정한 요일을 새 정의에 다시 얹는다. 따로 정한 요일 = 진행의 요일이 그 진행이 따르던 revision의 원본 요일과 다른 날(그 revision을 모르면 진행의 요일 전부). 새 정의에 없는 날 키는 버리고, 얹은 결과가 요일 규칙에 어긋나면 새 정의를 그대로 쓴다.
- 정의를 직접 보내는 수정(원본과 다른 정의)과 되돌리기는 보낸·저장된 정의의 요일을 그대로 쓴다.
- 예외(2026-12-04, 사용자 사례: GPT가 요일을 정한 뒤 요일 없는 정의를 다시 보내 요일이 통째로 사라짐): AI(MCP)가 보낸 정의에서 요일을 안 적은 날은 '지움'이 아니라 '그대로'다(같은 날 키의 진행 요일 유지). 최신 정의 적용도 같다. 요일을 지우려는 뜻이면 앱·웹 편집기에서 한다(사람이 보낸 정의는 그대로 따름).
- 날 키가 통째로 바뀌어 같은 키가 하나도 없고 새 정의에 요일이 전혀 없으면, 진행의 요일 개수가 새 정의의 묶음(단계)마다 날 수와 같을 때 묶음 안 순서대로 옮긴다(A·B·C·D 월·화·목·금 → 단계마다 첫째 날 월 … 넷째 날 금). 안 맞으면 옮기지 않는다.

## 5. 밀기(SHIFT) 회차의 예상 날짜 (2026-12-04, 앱 표시 규칙)

- 서버는 SHIFT 회차에 날짜를 주지 않는다(옮긴 날짜·미래 시작일 제외). 앱·웹 달력은 예상 날짜를 직접 붙인다(`app/lib/features/calendar/plan_dates.dart` `datedPlan`, 웹 `programEntries`와 같은 규칙).
- 회차의 요일은 계획 응답의 `PlannedWorkout.weekday`(진행에서 바꾼 요일 포함)를 먼저 쓰고, 없으면 인스턴스 정의 사본의 `days[].weekday`. 목록 응답의 Instance에는 정의가 없으므로 `weekday`가 기준이다.
- 요일이 있으면 직전 회차 다음 날(첫 회차는 오늘)부터 그 요일을 찾는다. 요일이 없으면 주당 회차 수(계획의 사이클·주·단계별 회차 수, 모르면 정의의 날 수)에 맞춰 한 주에 고르게 띄운다(주 4회면 0·1·3·5일째). 단계마다 날 키가 달라도 날 키 개수로 나누지 않는다. 예상 날짜는 오늘보다 앞서지 않고, 화면에 '예상'으로 표시한다.

## 6. 다시 시작할 때 요일 이어받기 (2026-12-04)

사용자 사례: AI가 같은 프로그램으로 진행을 새로 만들면서(요일 입력 없음) 예전 진행에서 정해 둔 월·화·목·금이 사라짐.

- 시작(REST `prepareStart`와 MCP `start_program`·가져오기 `startPrograms`의 `ImportAnalyzer`, 둘 다 `inheritWeekdays`)에서 `weekdays` 입력이 없고 프로그램 정의에도 요일이 하나도 없으면, 같은 사용자·같은 프로그램의 가장 최근 진행(끝났거나 지운 것 포함, 최근 5개 중 요일이 있는 첫 진행)의 요일을 날 키가 같은 날에 이어받는다.
- 요일 규칙에 어긋나면 이어받지 않는다. `skipPolicy`는 이어받지 않는다(입력대로, 기본 SHIFT).
- 다음 프로그램 자동 시작(`InstanceEnd.startNext`, NEXT_PROGRAM)도 같은 이어받기를 쓴다.

## 7. 프로그램 기본 요일로도 저장 (2026-12-04, 사용자 결정 "원본에도 저장 선택지")

진행별 요일 변경은 그대로 두고, 고르면 원본 프로그램 정의에도 반영해 다시 시작해도 요일이 따라오게 한다.

- REST `PATCH /v1/program-instances/{id}`: 선택 필드 `saveWeekdaysToProgram`(기본 false). true면 `weekdays` 적용 뒤 이 진행의 요일을 원본 프로그램 `days[].weekday`(날 키가 같은 날)에 저장한다(프로그램 새 revision, 변경 이력 한 건). `weekdays` 없이 이 필드만 보내도 된다(지금 요일을 원본에 저장).
- 내 프로그램이 아니거나(기본 템플릿), 원본의 요일 규칙에 어긋나면 원본은 그대로 두고 오류 없이 넘어간다.
- 요일만 다른 revision이라, 이전 revision을 따르던 그 프로그램의 진행들은 `definitionRevision`을 새 revision으로 옮겨 '원본이 바뀜'이 뜨지 않게 한다. 다른 진행의 요일은 바꾸지 않는다.
- MCP `edit_program_instance`: 선택 입력 `saveToProgram`(boolean). 일정만 호출·definition 호출 모두에서 쓸 수 있고 단독으로도 된다.
- 앱 요일 시트: 체크박스 '프로그램 기본 요일로도 저장'(키 `instance-weekdays-to-program`, 기본 켜짐). 켜져 있으면 바뀐 날이 없어도 저장할 수 있다. 웹 편집기는 웹 스레드 담당.

## 8. SHIFT 회차의 서버 계산 예상 날짜 `expectedDate` (2026-12-04)

사용자 사례: 클라이언트마다 SHIFT 예상 날짜를 따로 어림해(웹 2일 간격, 앱 7÷날 키 수 = 8키면 매일) 서로 다른 날짜가 보임. 이제 서버가 한 함수(`estimateShiftDates`)로 계산해 계획 응답에 싣는다.

- `PlannedWorkout.expectedDate`(선택, yyyy-MM-dd): SHIFT 진행의 계획 회차마다 채운다. 날짜가 이미 있는 회차(옮긴 날짜·미래 시작일)는 `scheduledDate`와 같다. FIXED_DATE는 null(생략). REST `GET /v1/program-instances/{id}/plan`, 트레이너 조회, `next`, MCP `get_plan`·`edit_program_instance`(일정 요약, "예상" 표시)가 같은 값을 쓴다. MCP `preview_program`의 SHIFT `estimatedDate`도 같은 함수다(기록이 없으니 기준일 = 시작일).
- 기준일 `from` = max(진행 시간대의 오늘, 마지막 운동일 + 1일, 시작일). 마지막 운동일은 이 진행에 연결된 지우지 않은 세션 중 가장 최근 날짜(진행 시간대). 어떤 예상 날짜도 `from`보다 앞서지 않는다.
- 계산은 항상 다음 회차(첫 예정 회차)부터 이어서 하므로 count가 달라도 같은 회차는 같은 날짜다.
- 규칙(5절과 같음): 회차는 계획 순서로 직전 회차 날짜(`prev`)를 따라간다. 날짜가 있는 회차는 그대로 쓰고 `prev`로 삼는다. 그 날에 요일이 있으면 `prev`+1일(첫 회차는 `from`)부터 그 요일의 첫 날. 요일이 없으면 주당 회차 수(단계가 있는 정의는 그 회차 단계의 `days` 개수, 없으면 정의의 `days` 개수, 1~7)로 고르게 띄운다: 요일 없이 어림한 k번째(0부터) 회차는 `prev` 뒤 floor(k×7/주당) − floor((k−1)×7/주당)일(최소 1일), 첫 회차는 `prev` 다음 날 또는 `from`. 날짜가 이미 있는 회차(옮긴 날짜·미래 시작일)는 간격 계산의 첫 회차 자리로 보고 k를 1부터 다시 센다. 주 4회면 0·1·3·5일째이며 매일이 아니다.
- 클라이언트는 `expectedDate`가 있으면 그 값을 그대로 보여 주고('예상' 표시), 필드가 없을 때(옛 서버)만 자체 어림을 쓴다.

## 9. 같은 프로그램 중복 진행 표시 (2026-12-04, 막지 않고 보이게만)

사용자 사례: AI가 같은 프로그램의 새 진행을 시작하면서 이전 진행을 끝내지 않아, 같은 프로그램이 둘 다 ACTIVE로 돌고 있었는데 아무도 몰랐다. 같은 프로그램을 일부러 두 번 돌릴 수도 있으므로 시작을 막지 않는다.

- `Instance.sameProgramActive: string[]`(항상 존재, 기본 `[]`): 같은 사용자의 **다른** 진행 중 `programId`가 같고 상태가 ACTIVE 또는 PAUSED이며 지워지지 않은 인스턴스 id(오래된 순). FINISHED·삭제는 넣지 않고, 이 진행 자신이 FINISHED면 빈 배열이다. 단건·목록·`POST /v1/program-instances` 응답·MCP `list_program_instances` 모두 같은 값이고 서로를 가리킨다(A에 B가 있으면 B에도 A가 있다). 트레이너 조회에도 그대로 나온다. DB 변경 없음.
- MCP `start_program`: 저장에 성공했고 새(또는 같은 id로 다시 보낸) 진행의 `sameProgramActive`가 비어 있지 않으면 `warnings`에 `{code:"DUPLICATE_ACTIVE", instanceIds:[...], message}`를 더한다(`liftKey`·`exercise`는 빈 문자열). message는 한국어+영어로 AI에게 "같은 프로그램이 이미 진행 중이니 사용자가 일부러 둘을 돌리는 게 아니면 물어보라"고 안내한다. MCP `edit_program_instance`의 status는 ACTIVE·PAUSED만 되어 끝낼(FINISHED) 수 없으므로, 끝내려면 사용자에게 앱에서 이전 진행을 끝내 달라고 안내하게 한다(일시정지는 가능하지만 PAUSED도 목록에 남는다).
- `import_bundle`의 `startPrograms`에는 아직 이 경고를 넣지 않는다(출력에 경고 자리가 없음). 가져온 진행도 `list_program_instances`·REST의 `sameProgramActive`로는 보인다.

## 10. 미래 시작일의 첫 회차는 첫 운동 요일에 맞춘다 (2026-12-05, 사용자 결정)

- SHIFT 진행을 오늘보다 뒤 날짜로 시작하면 첫 회차 날짜(`scheduledDate`)는 시작일이 아니라 **시작일부터 그 회차 날의 요일이 처음 오는 날**이다(시작일 포함). 그 날에 요일이 없으면 지금처럼 시작일.
- 예: 첫 날 UPPER_A=월, 시작일 2026-12-12(토) → 첫 회차 2026-12-14(월). 시작일이 월요일이면 그날.
- `expectedDate`(8절)는 이 날짜를 따라간다. 앱 시작 화면의 '첫 운동' 표시(`firstWorkoutDate`)도 SHIFT·FIXED_DATE 구분 없이 같은 규칙.

## 11. 요일 없는 밀기 회차의 간격은 마지막 운동일부터 이어 센다 (2026-12-08)

- 8절 계산에서 이 진행으로 기록한 마지막 운동일(`lastDone`)이 있으면 그날을 간격 계산의 0일째로 보고 k=1부터 센다. 기준일(`from`)보다 앞선 날짜는 `from`으로 당긴다.
- 예: 주 4회, 월요일에 운동, 오늘 화요일 → 화·목·토·월(예전엔 화·수·금·일이라 월·화·수 3일 연속으로 보였음). 요일이 있는 진행은 영향 없음.

