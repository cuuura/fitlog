# 종목–기구 연동 5단계: 종목 합치기 + 30일 되돌리기 (2026-12-02)

검토안 https://claude.ai/artifact/RqdYx94DtzJA7vcd5nWbNt 화면 4, 결정 5("30일 진짜 되돌리기, 옮긴 행 장부"). 사용자 결정 "추천안대로". 선행: gym-machine-stage1~3.md.
목적: 예전에 기구마다 따로 만든 내 종목(예: 'MAG 그립 랫풀다운')을 기본 종목(랫풀다운) + 기구로 합친다.
번호: Flyway **V27**, drift **v15**(코디네이터 배정). 4단계(환산 처방)는 이 단계와 무관.

## 1. 규칙
- **원본(from)** = 내가 만든 종목(owner_id = 나)만. 기본 제공 종목은 원본이 될 수 없다. **대상(into)** = 보이는 아무 종목(기본·내 것), 원본과 달라야 하고 type 이 같거나 둘 중 하나가 MACHINE 이면 허용(아니면 400 `TYPE_MISMATCH`).
- 선택 `machine`: `{ locationId, machineId? | name? }` — 옮긴 기록(session_exercise)에 붙일 기구. 없으면 그 장소에 이름으로 만들고 대상 종목을 연결. 생략하면 기구 없이 옮김(이미 machine_id 가 있던 행은 그대로).
- 운동 중(끝나지 않은 세션에 원본 종목이 있음)이면 409 `SESSION_IN_PROGRESS`.
- 합치면 원본 종목은 `merged_into_id = 대상`, `deleted_at` 설정(목록에서 숨김). 원본 이름은 대상의 **별칭**으로 남는다(검색·AI 이름 해석·가져오기 이름 일치에 쓰임).

## 2. 옮기는 것과 장부
한 번의 합치기 = `exercise_merge` 행 1개 + 바뀐 행마다 `exercise_merge_item`(entity, row_id, column, old_value, new_value). 옮기는 대상(코드에서 exercise id 를 참조하는 곳을 **전부** grep 해서 확인할 것):
1. `session_exercise.exercise_id` (machine 지정 시 machine_id·machine_name 도 — 원래 값 장부에)
2. `one_rm_measurement.exercise_id`
3. `gym_machine_exercise` (원본 연결 → 대상 연결, 중복이면 원본 연결만 삭제)
4. 내 프로그램 정의 JSON 의 lifts·슬롯·보조 exerciseId, 진행 중 인스턴스의 slot 선택·스왑(문자열 치환이 아니라 파싱해서 해당 키만). 프로그램은 program_revision(주체 SYSTEM, 사유 "종목 합치기")을 남긴다.
5. `scheduled_workout.items[].exerciseId`
6. `user_settings` 맵: exercise_units, exercise_weight_steps, exercise_weight_meanings(있으면), last_machine 의 원본 키 → 대상 키(대상에 이미 값 있으면 대상 유지, 원본 값은 장부에만)
7. `analysis_goal.exercise_id`, `exercise.inference_base_exercise_id` 가 원본을 가리키는 곳
8. 그 밖에 grep 으로 찾은 곳(예: 템플릿 오버라이드, 트레이너 배정)
모든 변경은 한 트랜잭션.

## 3. DB V27
```sql
ALTER TABLE exercise ADD COLUMN merged_into_id uuid REFERENCES exercise(id);
CREATE TABLE exercise_alias (exercise_id uuid NOT NULL REFERENCES exercise(id) ON DELETE CASCADE, user_id uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE, name text NOT NULL, merge_id uuid, PRIMARY KEY (user_id, exercise_id, name));
CREATE TABLE exercise_merge (
  id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  from_exercise_id uuid NOT NULL, into_exercise_id uuid NOT NULL, machine_id uuid,
  source text NOT NULL,               -- APP | AI
  status text NOT NULL,               -- PENDING(AI 요청 승인 대기) | DONE | UNDONE | REJECTED | EXPIRED
  counts jsonb NOT NULL DEFAULT '{}', -- {sessions, sets, oneRms, programs, scheduled, machines}
  connection_id uuid, client_name text, reason text,
  created_at timestamptz NOT NULL DEFAULT now(), decided_at timestamptz, done_at timestamptz, undone_at timestamptz,
  undo_until timestamptz              -- done_at + 30일
);
CREATE TABLE exercise_merge_item (merge_id uuid NOT NULL REFERENCES exercise_merge(id) ON DELETE CASCADE, seq int NOT NULL, entity text NOT NULL, row_id text NOT NULL, col text NOT NULL, old_value jsonb, new_value jsonb, PRIMARY KEY (merge_id, seq));
```
undo_until 지난 장부 항목은 매일 정리해도 된다(합치기 행은 남김).

## 4. REST
- `POST /v1/exercises/{fromId}/merge/preview` 본문 `{ intoExerciseId, machine? }` → `{ counts, warnings[] }` (DB 안 바꿈). warnings 예: 대상에 같은 날 같은 세션 기록이 겹침, 진행 중 프로그램 n개.
- `POST /v1/exercises/{fromId}/merge` 같은 본문 → 200 `ExerciseMerge`(id, from{id,name}, into{id,name}, machine?, counts, status DONE, undoUntil).
- `POST /v1/exercise-merges/{id}/undo` → 30일 안이고 이후 그 행들이 다시 바뀌지 않았으면 장부대로 되돌림(원본 종목 되살림, 별칭 삭제, 합치기 때 만든 기구는 기록이 없으면 소프트 삭제). 이후 바뀐 행이 있으면 그 행만 건너뛰고 `skipped` 수를 돌려줌(사용자에게 알림). 30일 지나면 410.
- `GET /v1/exercise-merges?status=` 목록. `POST /v1/exercise-merges/{id}/approve` · `/reject` (AI 요청 PENDING 만).
- 동기화: pull 에 종목 `mergedIntoId`. **push 에 원본 종목 id 로 온 세션·1RM(오프라인 폰)은 서버가 대상 id 로 바꿔 저장**(합치기 DONE 인 동안). 응답은 바뀐 id.

## 5. MCP (도구 44 → 46)
- `request_exercise_merge` (쓰기): 입력 `{ fromExerciseId|fromExerciseName, intoExerciseId|intoExerciseName, machine?: {locationId?|location?, id?|name?}, reason }` → PENDING 요청 + preview counts. **AI는 바로 합치지 못하고 앱 승인 필요**(삭제 요청과 같은 원칙). 같은 원본에 PENDING 이 있으면 그것을 돌려줌. 7일 후 EXPIRED.
- `list_merge_requests` (읽기): 내 합치기 요청·완료 목록(status, counts, undoUntil).
- INSTRUCTIONS 한 줄: "예전에 기구별로 따로 만든 종목이 보이면 request_exercise_merge 로 기본 종목 + 기구로 합치자고 제안하세요. 사용자가 앱에서 승인해야 합쳐집니다."
- 이름 해석(log_session 등): 별칭 이름도 대상 종목으로 일치(matchedBy "ALIAS").
- e2e: 두 도구 호출 케이스 필수. **push 직전 rebase 해서 다른 스레드의 도구 설명·prompts 변경과 e2e 케이스를 둘 다 살린다.**

## 6. 앱
- 진입: 종목 고르기의 내 종목 행 ⋮ '다른 종목에 합치기', 종목 기록 화면 ⋮, 장소 상세의 기구 카드 ⋮ '예전 종목 합치기'(그 기구를 미리 채움), 홈 한 번짜리 안내(기구 이름이 들어간 내 종목이 있고 기구가 등록돼 있을 때, 닫으면 다시 안 뜸).
- 합치기 화면(검토안 화면 4): 원본 → 대상 고르기 → 기구·장소(선택) → 미리보기 counts("운동 기록 23회 · 69세트, 1RM 2건, 진행 중 프로그램 1개") → '합치기'(확인창 confirmAction). 운동 중이거나 오프라인이면 버튼 비활성 + 사유.
- 완료 후 스낵바 "합쳤어요 · 되돌리기"(되돌리기 = undo API). 설정 > 데이터 > '합친 종목'에서 30일 안 되돌리기.
- AI 요청 승인: 기존 삭제 요청 승인 화면과 같은 목록에 '합치기 요청' 카드(미리보기 counts, 승인·거절).
- 로컬 DB(drift v15): 종목 mergedIntoId. 합치기·되돌리기 후 전체 동기화 pull 로 로컬 반영. 로컬에 원본 id 로 남은 미전송 기록은 push 때 서버가 바꿔 받으므로 앱은 따로 바꾸지 않아도 되지만, pull 후 로컬 원본 id 행을 대상 id 로 고친다.

## 7. 테스트 요점
| 경우 | 기대 |
| --- | --- |
| 원본 기록 23세션·1RM 2·프로그램 1 합치기 | 전부 대상 id, counts 일치, 원본 숨김, 별칭 생김 |
| machine 이름 지정 | 기구 생성·연결, 옮긴 session_exercise 에 machine_id |
| 기본 제공 종목을 원본으로 | 400 |
| 운동 중 | 409 SESSION_IN_PROGRESS |
| undo 30일 안 | 모든 행 원래대로, 원본 되살림 |
| undo 후 그 사이 고친 세션 1개 | 그 행만 건너뜀, skipped 1 |
| undo 31일 | 410 |
| 합친 뒤 옛 id 로 sync push | 대상 id 로 저장 |
| log_session 원본 이름 | 대상 종목(matchedBy ALIAS) |
| MCP request_exercise_merge | PENDING, DB 그대로, 앱 approve 후 DONE |
| 설정 맵(단위·단계) | 원본 키 → 대상 키(대상 값 있으면 유지) |
| 앱 합치기 흐름 | 미리보기 counts, 합치기, 되돌리기 스낵바 |
