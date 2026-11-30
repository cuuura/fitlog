# v1.2 3차 — 선택형 보조 슬롯(PRG-20), 시간 세트·맨몸 사다리(PRG-21), 잔여 정리

2026-11-30 작성. 근거 `templates/TEMPLATE-PLAN.md`(프로젝트 파일) R6·R7·R10. 원칙: 새 필드는 모두 선택, 템플릿 회귀 골든 불변, AI 스키마(`contracts/v1.2/program.schema.json`·`contracts/v0.3/prompt.md`)·e2e 같이 갱신. DB: V13(필요할 때만).

## 1. 선택형 보조 슬롯 (PRG-20)

정의의 lift 에 `exercise` 대신 `slot` 을 둘 수 있다.
```json
"lifts": {
  "pull1": {"slot": {"label": "당기기", "muscles": ["BACK", "LATS"], "type": ["DUMBBELL", "CABLE", "MACHINE", "BARBELL"]}}
}
```
- `muscles`: 후보 종목의 주동근(하나 이상), `type`: 종목 type 필터(선택). 사용자 현재 장소 기구 필터는 후보 조회 때 적용
- 세트에 `totalReps: {"min": 50, "max": 100}` (선택): 세트 수·횟수 대신 그날 총 반복 목표. 있으면 그 운동은 `count` 무시, 앱은 남은 반복을 보여 주고 사용자가 세트를 원하는 만큼 추가. 판정: 합계 ≥ min 이면 성공
- 고른 종목은 인스턴스 정의 사본의 `lifts.<key>.exercise` 에 들어간다(슬롯은 남겨 둠 → 다시 고르기 가능). 고르는 곳: 시작 요청 `slotChoices: {liftKey: exerciseId}`, 진행 중에는 기존 `POST /program-instances/{id}/swap`(liftKey 가 슬롯이면 같은 검사: 주동근이 muscles 안). 시작 때 비워도 된다
- 아직 안 고른 슬롯: `PlannedExercise.exerciseId` 생략 + `slot` 객체 포함. 앱은 그 운동 자리에 '종목 고르기' 버튼(후보 = 서버 `GET /v1/program-instances/{id}/slot-candidates?liftKey=` → `{items:[{exerciseId,nameKo,primaryMuscle,type,recent:boolean}]}`, 장소 필터·최근 한 것 먼저). 고르면 swap(앞으로 계속) 호출
- 시작 무게: 슬롯 lift 는 항상 fromFirstSession 처럼 동작(기록 없으면 첫 운동에서 정함). 규칙은 DOUBLE·NONE·CUSTOM 만 허용(검증기)
- 맞추기 화면: '보조 종목' 카드에 슬롯 줄을 추가(라벨 + 고르기/나중에), MCP start_program·import 에 slotChoices

## 2. 시간 세트 (PRG-21 앞부분)

- SetSpec `durationSec`(1~3600): 있으면 그 세트는 시간 목표(reps 는 0 으로 둬도 됨, 검증기는 durationSec 가 있으면 reps 요구 안 함). `PlannedSet.targetDurationSec`
- 판정: 기록 durationSec ≥ 목표면 그 세트 성공. LINEAR·DOUBLE·CUSTOM 에서 '횟수' 대신 '초'로 같은 규칙(DOUBLE 은 `durationMaxSec` 를 범위 위 끝으로, 증량 대신 +`incrementSec`(규칙 필드, 기본 5초))
- 앱: 목표 '45초', 세트 완료 버튼 대신 시작/정지 타이머(직접 입력도 가능), 기록은 durationSec

## 3. 맨몸 사다리 (PRG-21 뒷부분)

```json
"lifts": {"push": {"ladder": ["<무릎 푸시업 id>", "<푸시업 id>", "<디클라인 푸시업 id>"]}}
"progression": {"push": {"type": "LADDER", "upperReps": 15, "afterConsecutive": 2, "resetReps": 8}}
```
- `ladder`(2~8개 종목, 쉬운 것부터)가 있으면 `exercise` 는 현재 단계 종목. 상태 `ladderIndex[key]`(기본 0, 생략 직렬화)
- LADDER: 그 lift 의 모든 작업 세트가 upperReps(또는 시간 세트면 `upperSec`) 이상인 회차가 afterConsecutive 번 이어지면 다음 단계로(마지막이면 그대로), 그 회차 목표 횟수는 resetReps 로. 단계 안에서는 회차마다 목표 횟수 +1(upperReps 까지). 실패 판정·디로드 없음
- 계획에 `PlannedExercise.ladder = {"index": 1, "count": 3}`. 앱은 '푸시업 · 2/3단계' 표시, 다음 단계로 오르면 세션 요약에 '다음엔 디클라인 푸시업' 한 줄
- 템플릿 예시 1개: '맨몸 사다리 전신 3일'(푸시·로우·스쿼트·플랭크 시간 세트), 종목 시드에 없는 변형은 V13 에서 시드 추가(무릎 푸시업, 디클라인 푸시업, 인버티드 로우, 피스톨 박스 스쿼트 등, 고정 id 다음 번호)

## 4. 잔여 정리

- R10 템플릿 슈퍼세트·드롭 표기: `DayExercise.superset`·`SetSpec.drop` 은 이미 있음 → 템플릿 중 보디빌딩 계열 2종 이상에 실제로 쓰기(근거 있는 곳만), AI 안내에 예시
- 운동 알림을 누르면 항상 홈(오늘 탭)으로 열기(지금은 앱만 열림): 앱이 떠 있을 때·꺼져 있을 때 모두
- 편집기 문구 `editor_text.dart` 상수를 ARB 로 옮기기(ko·en)

## 5. 테스트 기준

엔진: 슬롯 미선택 계획(exerciseId 생략), totalReps 판정, 시간 세트 판정(LINEAR·DOUBLE 초), LADDER 단계 오름·resetReps·마지막 단계, 회귀 골든 불변, 검증 400(슬롯 규칙 제한, ladder 길이, durationSec 범위). 서버: slotChoices 시작, swap 슬롯 검사, slot-candidates 장소 필터, MCP start_program slotChoices e2e 케이스. 앱: 고르기 버튼→swap, totalReps 남은 반복, 시간 세트 타이머, 사다리 표시, 알림 탭→홈, 편집기 ARB.

## 6. 서버 구현 메모(계약 보충)

- 슬롯 `type` 필터 값은 종목 type(`BARBELL`·`DUMBBELL`·`MACHINE`·`BODYWEIGHT`·`BAND`·`CARDIO`)이다. 예시의 `CABLE` 은 종목 type 이 아니라(케이블 종목은 `MACHINE`) 검증에서 400 이다
- 고른 뒤에도 계획의 `PlannedExercise.slot` 은 계속 나온다(다시 고르기용). 슬롯 lift 는 하중 `PERCENT_TM`·`RPE`, `tmFrom`·`derive`·`fromFirstSession` 을 쓸 수 없다(시작 무게는 첫 운동에서). 슬롯 종목을 다른 종목으로 바꾸면 이전 종목의 working·연속 기록은 비워진다(swap 의 `working` 이 있으면 그 값)
- 총 반복 세트는 계획에 세트 하나로 나온다: `PlannedSet {targetReps: min, totalReps: {min, max?}}`. 판정 합계 = 그 lift 의 그 회차 기록 세트(계획 밖 추가 세트 포함, 워밍업·드롭 제외)의 횟수 합. DOUBLE 이면 max 가 상한
- 시간 세트: `PlannedSet {targetReps: 0, targetDurationSec, targetDurationMaxSec?}`. 시간 세트만 있는 lift 의 LINEAR·DOUBLE·CUSTOM(SESSION·ADD_KG·ALL_SETS/RANGE_TOP)은 증량 대신 목표 초를 `incrementSec`(규칙 필드, 기본 5)만큼 올린다(상태 `durationAdd`). 실패 감량은 누적 증가분에 적용. 한 종목에 시간 세트와 횟수 세트를 섞으면 규칙을 둘 수 없다. 기록 세트는 BODYWEIGHT·BAND 종목에서 `reps` 대신 `durationSec` 만 있어도 된다
- 사다리: `ladder` 항목은 종목 id 또는 이름. `exercise` 를 생략하면 `ladder[0]`. 상태 `ladderIndex`·`ladderTarget`(단계 안 현재 목표, 횟수 또는 초). LADDER 규칙은 `upperReps`+`resetReps`(횟수 세트) 또는 `upperSec`+`resetSec`(시간 세트)를 함께 준다. 사다리 lift 는 swap 불가
- 시작 응답·preview·import `startPrograms` 모두 `slotChoices` 를 받는다. 후보 조회 `GET /v1/program-instances/{id}/slot-candidates?liftKey=&locationId=`(locationId 생략하면 설정의 현재 장소)
