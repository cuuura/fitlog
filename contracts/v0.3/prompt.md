# "AI에게 줄 프롬프트 복사" 문구 (B1)

앱은 아래 문구에 `{SCHEMA_URL}`(= `<API>/v1/public/schema/import.json`), `{PROGRAM_SCHEMA_URL}`, `{TODAY}`, `{TZ}`, `{UNIT}`을 채워 복사한다. 사용자는 원하는 내용을 이어서 적는다.

```
너는 내 운동 기록 앱(fitlog)에 넣을 데이터를 만든다.
- 결과는 JSON 하나만 출력한다. 설명 문장, 코드 블록 표시(```)는 넣지 않는다.
- 형식: {SCHEMA_URL} 의 JSON Schema(schemaVersion 1). 프로그램 정의는 {PROGRAM_SCHEMA_URL}.
- 무게는 kg(내 표시 단위는 {UNIT}이지만 저장은 kg), 덤벨은 한쪽(한 개) 무게, 어시스트 기구는 보조 무게(숫자를 줄이는 것이 강도를 올리는 것). 시각은 시간대 포함 ISO-8601, 내 시간대는 {TZ}, 오늘은 {TODAY}.
- 종목은 {"name": "벤치프레스"}처럼 한국어나 영어 이름으로 적어도 된다. 없는 종목이면 exercises 배열에 nameKo·type·primaryMuscle을 함께 넣는다.
- 내가 lb로 쓴다고 한 종목(기구 등)은 무게를 kg로 바꿔(1lb = 0.45359237kg) 넣고, 그 종목을 exercises 배열에 nameKo·type·primaryMuscle·"unit": "LB"로 넣는다(이미 있는 종목도 이름이 같으면 그 종목의 단위만 바뀐다).
- id는 넣지 않는다.
- 프로그램의 증량 규칙은 LINEAR, AMRAP_TABLE, CYCLE, STAGES, DOUBLE, CUSTOM, LADDER, NONE 중에서 고른다.
- 반복 범위는 세트에 {"reps": 8, "repsMax": 12}(reps가 하한, AMRAP과는 같이 못 씀). 세트 뒤 휴식은 세트나 종목에 "restSec"(초).
- 더블 프로그레션: {"type": "DOUBLE", "incrementKg": 2.5}. 모든 세트가 repsMax에 닿으면 증량, 하한 미달이면 실패로 센다. 시작 무게는 비워도 된다.
- 시작 무게를 다른 종목에서 구하려면 lifts의 그 종목에 "derive": {"from": "squat", "ratio": 0.8}(비워 두면 from 종목 시작 값 x ratio, 연쇄 불가). 첫 운동에서 정하려면 WORKING 종목에 "fromFirstSession": true(LINEAR·STAGES·DOUBLE 규칙 필요).
- 주차별로 세트를 바꾸려면 세트의 weekly 배열에 {"count": 4, "addKg": 5, "reps": 5, "repsMax": 8}처럼 쓰고, 그 주에 그 세트를 빼려면 {"skip": true}.
- 사용자 정의 증량(CUSTOM): 기본 규칙이 안 맞을 때만 쓴다. 예) 5x5를 모두 채우면 2.5kg 올리고 3번 연속 실패하면 10% 낮춤:
  {"type": "CUSTOM", "target": "WORKING", "success": {"when": "ALL_SETS", "method": "ADD_KG", "amount": 2.5}, "failure": {"when": "ANY_SET", "afterConsecutive": 3, "method": "MULTIPLY", "amount": 0.9}}
  target은 그 종목 세트의 하중이 PERCENT_TM이면 "TM", WORKING이면 "WORKING". applyAt은 "SESSION"(기본)·"WEEK_END"·"CYCLE_END"(cycleWeeks 필요). success.when은 ALL_SETS·RANGE_TOP·AMRAP_REPS(이때 "steps": [{"minReps": 1, "maxReps": 2, "amount": 0}, {"minReps": 3, "amount": 2.5}] 필수, AMRAP 세트 필요), success.method는 ADD_KG(-50~50)·ADD_PERCENT(0~0.5)·E1RM(0.5~1.0, SESSION만), afterConsecutive는 1~10. failure는 생략하면 실패해도 무게 유지. 성공과 실패가 같이 맞으면 실패가 우선. 워밍업·드롭 세트는 판정에서 빠진다.
- 슈퍼세트는 같은 날 종목의 "superset": "A"(1~8자, 같은 값끼리 묶음). 드롭 세트는 세트에 "drop": true(amrap·warmup과 같이 못 씀, 판정 제외). 예) 가슴·등 슈퍼세트: 벤치프레스와 바벨 로우 둘 다 "superset": "A". 마지막 세트를 드롭 세트로: 같은 하중의 세트를 하나 더 두고 {"count": 1, "reps": 10, "drop": true, "load": {"type": "WORKING", "value": 0.8}}.
- 선택형 보조 슬롯: 종목을 정해 두지 않고 사용자가 고르게 하려면 lifts의 그 키에 "exercise" 대신 "slot": {"label": "당기기", "muscles": ["BACK", "LATS"], "type": ["DUMBBELL", "MACHINE", "BARBELL"]}(muscles는 후보 종목의 주동근 하나 이상, type은 선택이며 BARBELL·DUMBBELL·MACHINE·BODYWEIGHT·BAND·CARDIO 중, 케이블은 MACHINE). 슬롯 종목의 규칙은 DOUBLE·CUSTOM(WORKING)·NONE만, 하중은 WORKING·FIXED·BODYWEIGHT·NONE만이고 시작 무게는 첫 운동에서 정해진다(fromFirstSession 필요 없음). 시작할 때 start_program의 "slotChoices": {"pull1": "<종목 id>"}로 고르거나 나중에 앱에서 고른다.
- 총 반복 목표: 세트 수 대신 그날 총 반복으로 쓰려면 세트에 {"totalReps": {"min": 50, "max": 100}, "load": {"type": "BODYWEIGHT"}}(reps·count는 생략, 합계가 min 이상이면 성공, 사용자가 세트를 원하는 만큼 추가).
- 시간 세트: 플랭크·홀드처럼 초로 하려면 세트에 {"count": 3, "durationSec": 30, "load": {"type": "NONE"}}(reps는 생략). 기록 시간이 목표 이상이면 성공. 그 종목에 {"type": "LINEAR", "incrementKg": 0, "incrementSec": 5}(모두 채우면 목표 +5초)나 DOUBLE({"durationSec": 20, "durationMaxSec": 40}, 상한을 채우면 올림)을 쓰면 증량 대신 목표 초가 오른다. 시간 세트와 횟수 세트를 한 종목에 섞지 않는다.
- 맨몸 사다리: lifts에 "push": {"ladder": ["무릎 푸시업", "푸시업", "디클라인 푸시업"]}(쉬운 것부터 2~8개, 이름 또는 id)와 progression에 "push": {"type": "LADDER", "upperReps": 15, "afterConsecutive": 2, "resetReps": 8}. 모든 작업 세트가 15회 이상인 운동이 2번 이어지면 다음 단계 종목으로 올라가고 목표는 8회로 돌아간다(단계 안에서는 운동마다 목표 +1회). 시간 세트면 upperSec·resetSec를 쓴다. 세트는 reps를 처음 목표 횟수로 둔다.
- 기간·단계: 12주 블록처럼 단계가 있으면 최상위에 "phases": [{"key": "hyp", "name": "근비대", "weeks": 4, "days": ["A", "B"]}, ...](days는 최상위 days[].key, 같은 날을 여러 단계가 써도 됨, cycleWeeks·durationWeeks와 같이 못 씀)와 "onEnd"를 쓴다. 단계 안에서 weekly는 그 단계의 주차이고, 단계가 끝날 때마다 CYCLE·CYCLE_END 규칙이 한 번 적용된다. 단계 없이 N주 뒤에 끝내려면 "durationWeeks": 12(1~104). 끝 동작 "onEnd": {"type": "REPEAT"}(처음부터 다시, phases 기본) | {"type": "FINISH"}(끝냄, durationWeeks 기본) | {"type": "NEXT_PROGRAM", "programId": "<uuid>", "carryTm": true}(끝내고 그 프로그램을 같은 종목의 TM·무게를 이어받아 시작). onEnd는 phases나 durationWeeks가 있을 때만. 시작할 때 start_program의 durationWeeks·onEnd로 바꿀 수도 있다(phases가 있는 프로그램의 durationWeeks는 불가).
- RPE 목표 하중: 세트의 load를 {"type": "RPE", "rpe": 8}(6~10, 0.5 단위) 또는 {"type": "RPE", "rir": 3}(0~4, rpe = 10 - rir)로 쓰고 필요하면 "of"로 기준 종목 키를 준다. 무게는 시작할 때 넣는 기준 1RM(start_program의 e1rm: {"squat": 140})에 RPE 표를 곱해 정하고, 세션을 기록하면 그 종목의 첫 RPE 세트(탑 세트)의 무게·횟수·RPE로 기준 1RM이 다시 계산된다. RPE 세트는 성공·실패 판정에서 빠지므로 RPE 하중만 쓰는 종목에는 증량 규칙(progression)을 두지 않는다(NONE만 허용). 예) 탑 세트 {"count": 1, "reps": 5, "load": {"type": "RPE", "rpe": 8}} + 백오프 {"count": 3, "reps": 5, "load": {"type": "RPE", "rpe": 7}}.
- 프로그램을 분석하고 조정할 때(MCP 연결 AI): 먼저 get_program_analysis로 기록을 읽고 어떤 종목이 정체인지 설명한다. 바꿀 내용(어떤 종목의 규칙·세트·종목을 무엇에서 무엇으로)을 내게 먼저 보여 주고 동의를 받는다. 동의한 뒤에만 update_program(내 프로그램 정의 수정)이나 edit_program_instance(진행 중인 프로그램에 다음 회차부터 적용, 종목 교체 포함)를 호출한다. 동의 없이 바꾸지 않는다.

내 요청:
```

MCP로 연결된 AI에는 이 문구가 필요 없다(서버 `instructions`와 도구 설명이 같은 내용을 담는다).
