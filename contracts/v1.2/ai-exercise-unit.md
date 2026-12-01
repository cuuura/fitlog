# AI 등록 시 종목 단위(lb) 지정 (2026-12-01)

문제: AI(MCP·JSON 가져오기)로 종목·운동을 등록하면 lb 로 쓰는 기구도 kg 로 보인다. 종목별 단위(`user_settings.exercise_units`, `weight-unit.md`)를 앱 토글·`PUT /v1/me/settings` 로만 바꿀 수 있었기 때문이다.

## 1. 원칙
- 값은 계속 **항상 kg**. 단위(KG|LB)는 표시·입력용 설정이다. 사용자가 어떤 종목을 lb 로 말하면 AI 는 무게를 kg 로 바꿔(1lb = 0.45359237kg) 넣고 그 종목 단위를 LB 로 지정한다.
- 저장 위치·병합 규칙은 `weight-unit.md` §1 과 같다(merge-patch, KG 는 키 삭제와 같음).

## 2. 가져오기 묶음 (JSON 가져오기·MCP `import_bundle`·`log_session` 등 공통)
- `exercises[].unit`: `"KG"|"LB"` (선택). 묶음 종목이 최종 확정된 id(새로 만든 id, 같은 이름의 기존 종목으로 재사용된 id, ID_EXISTS 해결 REPLACE·KEEP_BOTH 로 정해진 id)에 단위를 지정한다. SKIP 된 종목은 무시한다. 충돌 해결(`resolutions`)의 `CREATE`/`MAP_TO` 로 만들어지는 종목에는 단위를 줄 수 없다(`exerciseUnits` 나 `set_exercise_units` 를 쓴다).
- 최상위 `exerciseUnits`: `{ "<종목 UUID>": "KG"|"LB" }` (선택). 키는 사용자에게 보이는 종목(기본 종목·내 종목, 삭제 안 됨) 또는 이 묶음 `exercises[].id` 에 명시한 id 여야 한다. 아니면 `VALIDATION_FAILED`(경로 `/exerciseUnits/<id>`). 값이 KG|LB 가 아니거나 키가 UUID 가 아니어도 같다. `exercises[].unit` 과 겹치면 최상위 값이 이긴다.
- 저장: 가져오기와 **같은 DB 트랜잭션**에서 현재 단위에 병합한다. 충돌로 저장하지 않으면(NEEDS_RESOLUTION, 409) 단위도 바뀌지 않는다. 미리보기(`/v1/imports/preview`)는 쓰지 않는다.
- 이미 같은 단위면 바뀐 것으로 치지 않는다(같은 묶음 재전송은 200, 변경 없음). 바뀐 개수는 미리보기 `counts.exerciseUnits`(KG/LB 별)와 저장 `summary.exerciseUnits` 에 나온다.
- **가져오기 되돌리기(revert)는 단위를 되돌리지 않는다**(설정이라 항목 이력에 없음).
- 스키마: `contracts/v0.3/import.schema.json`(서버 resources 사본과 동일).

## 3. MCP
- `create_exercise` 에 `unit`(KG|LB, 선택) 입력. 묶음 `exercises[0].unit` 로 그대로 들어간다.
- 새 쓰기 도구 `set_exercise_units`(`fitlog.write`, 제목 "종목 단위 지정"): 입력 `{ units: { "<종목 id>": "KG"|"LB"|null } }`(필수, 1~200개). merge-patch: null 은 키 삭제(=KG), 적지 않은 종목은 그대로. 보이는 종목(기본·내 종목)만 허용, 아니면 도구 오류(VALIDATION_FAILED). 출력 `{ exerciseUnits: 변경 뒤 전체 맵, message }`, 텍스트는 "벤치프레스 머신 → lb" 형태 요약. 기록된 무게(kg)는 바뀌지 않는다.
- 안내문(instructions)과 `get_profile`·`import_bundle`·`log_session`·`schedule_workout`·`create_program` 설명에 "lb 로 말한 종목은 kg 로 바꿔 넣고 단위를 LB 로 지정" 을 넣는다.

## 4. 앱 (다른 스레드)
- 설정(exerciseUnits)을 앱 시작·포그라운드 복귀·가져오기 후에도 서버에서 다시 읽는다. 서버는 변경 없음.
