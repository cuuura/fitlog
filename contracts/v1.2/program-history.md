# AI 처방 검증 2단계: 프로그램 버전·변경 이력·되돌리기·미리보기 (2026-12-02)

검토: https://claude.ai/artifact/Pun4o59DmWSXesKYqD7agi (2단계). 1단계는 `prescription-guard.md`.
사용자 승인: "이어서 진행"(2026-12-02).

목표: AI·트레이너·사용자가 프로그램을 고친 기록을 남기고, 잘못 고친 것을 되돌리고, 저장 전에 미리 본다. **완료한 운동 기록(세션·세트)은 절대 바꾸지 않는다.**

모든 새 응답 필드는 선택이다(옛 APK가 모르는 필드는 무시). DB는 V22(`server/src/main/resources/db/migration/V22__program_history.sql`, 이미 main에 있음), 테이블은 `core/Tables.kt`의 `Programs.revision`, `ProgramInstances.definitionRevision`, `ProgramRevisions`, `ProgramInstanceChanges`.

## 0. 변경 주체(actor)

공용 값 `ChangeActor(kind: USER|AI|TRAINER|SYSTEM, label: String?, reason: String?)`(새 파일 `program/history/ChangeActor.kt`).
- 앱 REST: `USER`, label 없음.
- MCP: `AI`, label = `McpPrincipal.clientName`(최대 60자). override 사유가 있으면 reason.
- 트레이너 라우트(`trainer/*`): `TRAINER`, label = 트레이너 표시 이름(없으면 id).
- 서버가 스스로(템플릿 시드 등): `SYSTEM`. 기본 템플릿(owner 없음)은 이력을 남기지 않는다.
- 가져오기(import_bundle, CSV 등): 채널이 MCP면 AI, 앱이면 USER. 가져오기 되돌리기(import revert)는 SYSTEM, reason "import revert".

쓰기 함수에는 `actor: ChangeActor = ChangeActor.USER` 인자를 더해 호출자가 넘긴다(전역 상태 쓰지 않음).

## 1. 프로그램 revision과 스냅샷

- 내 프로그램 정의를 저장하는 **모든 경로**(REST 생성·PUT, `updateProgram`, MCP `create_program`·`update_program`, 트레이너 배정·수정, 가져오기 저장·덮어쓰기, 가져오기 되돌리기)에서:
  - 새로 만들면 `revision = 1`, 바꾸면 `revision + 1`. 정의와 이름이 **이전과 완전히 같으면** revision을 올리지 않고 이력도 남기지 않는다(재시도 중복 방지).
  - 그 직후 `program_revision`에 (program_id, 주인 user_id, revision, name, definition, actor…) 한 줄.
- V22 이전 프로그램은 스냅샷이 없다. 첫 변경 때 **바꾸기 전 정의**를 revision 1 스냅샷으로 먼저 남기고(actor SYSTEM, reason "baseline") 새 값을 revision 2로 남긴다.
- 프로그램 응답(`Program` DTO)에 `revision: Int`.
- 삭제(소프트)는 revision 그대로, 스냅샷은 남는다.

### 1-1. 동시 수정 검사 (expectedRevision)

- REST `PUT /v1/programs/{id}` 본문과 MCP `update_program` 입력에 선택 `expectedRevision: Int`. 주어졌는데 현재 revision과 다르면 **저장하지 않고** 409 `CONFLICT`(REST, 메시지에 현재 revision) / MCP 도구 오류 `REVISION_CONFLICT`(structured: `{error, currentRevision, expectedRevision}`).
- 없으면 지금처럼 바로 저장.

### 1-2. 변경 전후(diff)

`update_program` 응답(MCP)과 REST PUT 응답에 선택 필드:
- `revision`(새 값), `changed: Boolean`(revision이 올랐는지),
- `changes: [{path, before, after}]`: 정의 JSON의 달라진 **잎(leaf) 경로**(JSON Pointer). 배열은 인덱스로 비교. 최대 50개, 넘으면 `changesTruncated: true`. 순수 함수 `program/history/JsonDiff.kt`.

### 1-3. 진행 중 인스턴스에 한 번에 적용 (applyToInstances)

MCP `update_program`과 REST PUT에 선택 `applyToInstances: true | [instanceId…]`.
- true면 그 프로그램의 ACTIVE·PAUSED 인스턴스 전부, 배열이면 그중 지정한 것만(다른 프로그램 인스턴스면 400).
- 같은 트랜잭션에서 각 인스턴스에 `replaceInstanceDefinition`(edit_program_instance와 같은 함수, tm/working 없이)을 적용하고 `definition_revision`을 새 revision으로.
- MCP는 1단계 차단 검사(`McpPrescriptionGuard`)를 적용 인스턴스마다 돌린다. 막히면 **프로그램 수정까지 전부 되돌린다**. `override`도 이 도구에서 받는다.
- 응답 `appliedInstanceIds: [...]`, 그리고 첫 적용 인스턴스의 `nextSession`·`warnings`(1단계와 같은 모양).
- 적용하지 않으면 지금처럼 `activeInstanceIds`만.

### 1-4. 인스턴스가 옛 정의인지

- 시작할 때(모든 시작 경로) `definition_revision = 프로그램 revision`.
- 인스턴스 정의를 교체할 때(`replaceInstanceDefinition`) 그 정의가 프로그램 현재 정의와 같으면 현재 revision, 다르면 null로 둔다(인스턴스만 고친 것).
- 인스턴스 응답(`Instance` DTO, MCP list_program_instances 포함)에 `definitionRevision: Int?`, `programRevision: Int`(원본 현재 값), `stale: Boolean`(= definitionRevision != programRevision, 원본이 삭제됐거나 템플릿이면 false). 템플릿 인스턴스는 둘 다 생략.

## 2. 프로그램 되돌리기

- REST `GET /v1/programs/{id}/revisions` → `[{revision, name, actor, actorLabel, reason, restoredFrom, createdAt}]`(최신 먼저, 최대 100). `GET /v1/programs/{id}/revisions/{rev}` → 위 + `definition`.
- REST `POST /v1/programs/{id}/revisions/{rev}/restore` 본문 `{applyToInstances?, expectedRevision?}` → 그 스냅샷 정의로 **새 revision**을 만든다(`restoredFrom = rev`, reason "restore"). 이력은 지우지 않는다. 응답은 1-2·1-3과 같다.
- 권한: 프로그램 주인. 트레이너 라우트에서는 자기가 배정한 프로그램만(새 트레이너 엔드포인트는 이번에 만들지 않음).

## 3. 인스턴스 변경 이력과 되돌리기

`program_instance_change` 한 줄을 남기는 곳과 before/after:

| kind | 언제 | before / after |
| --- | --- | --- |
| START | 인스턴스 생성(모든 경로) | null / `{tm, working, e1rm}` 시작 값 |
| DEFINITION | `replaceInstanceDefinition`(REST·MCP·트레이너·applyToInstances·되돌리기) | `{definition, definitionRevision}` 교체 전 / 교체 후 |
| SWAP | `swapInstanceLift` | `{liftKey, exerciseId, definition}` / 같은 모양 |
| ADJUST | TM·작업 무게·e1rm 조정(REST PATCH adjust, MCP adjust_program_instance, 트레이너) | 그 시점 상태의 바뀐 키 값 `{tm:{k:v}, working:{…}, e1rm:{…}}` / 새 값 |
| STATUS | 일시중지·재개·건너뛰기 방식 변경 | `{status, skipPolicy}` / 같은 모양 |
| REVERT | 되돌리기 실행 | `{changeId}` / 되돌린 결과 요약 |

되돌리기 `POST /v1/program-instances/{id}/changes/{changeId}/revert`(REST)와 MCP:
- DEFINITION·SWAP: before의 definition으로 `replaceInstanceDefinition`.
- ADJUST: before 값으로 새 조정(program_adjustment) 한 줄(현재 회차 뒤에 적용). 그 사이 증량은 되돌리지 않는다는 것을 응답 message에 쓴다.
- STATUS: before 값으로.
- START·REVERT는 되돌릴 수 없음(400). 이미 되돌린 변경(`reverted_by` 있음)은 400.
- 원래 변경의 `reverted_by`를 새 REVERT 변경 id로. 완료 세션은 그대로.
- MCP 경로는 1단계 차단 검사를 적용(`override` 입력).
- 조회 `GET /v1/program-instances/{id}/changes` → `[{id, kind, actor, actorLabel, reason, before, after, revertedBy, createdAt}]`(최신 먼저, 최대 100).

## 4. MCP 도구 (새 3개, 도구 수 37 → 40)

1. `get_change_history`: 입력 `{programId}` 또는 `{instanceId}`(하나만), 선택 `limit`(1~50, 기본 20). 프로그램이면 revision 목록, 인스턴스면 변경 목록(2·3절 모양, definition 본문은 빼고 `changedPaths` 요약). 읽기 전용.
2. `restore_change`: 입력 `{programId, revision}` 또는 `{instanceId, changeId}`, 선택 `applyToInstances`(프로그램), `expectedRevision`, `override{reason}`. 쓰기. 설명: "사용자가 되돌리기를 원할 때만. 완료한 운동 기록은 바뀌지 않음."
3. `preview_program`: 입력 `{programId | templateKey | definition}`(하나), 선택 `oneRm`·`tm`·`working`(start_program과 같은 뜻), `startDate`, `count`(1~12, 기본 6). **아무것도 저장하지 않는다**(트랜잭션 끝에 rollback하거나 쓰기 없이 계산). 응답: `sessions: [nextSession 모양 × count]`(세트 tooHeavy·displayWeight 포함), `warnings`(1단계 코드 + programWarnings), `basis`, `missingInputs`(값이 모자란 키와 제안). 1단계 차단 대상이 되는 세트는 `wouldBlock: true`와 violations 요약. 설명: "start_program·update_program 전에 전체 회차를 확인할 때".
- `update_program`: 1-1·1-2·1-3 입력·출력 추가. `list_program_instances`·`get_program`: revision·stale 필드.
- 도구 설명은 한국어 / 영어. e2e/run.py에 세 도구 호출 케이스 필수(쓰기 한도 토큰당 분당 20회 때문에 쓰기는 별도 연결 G 사용, `g_conn()` 참고).

## 5. 앱

- 프로그램 자세히(내 프로그램): 메뉴 '변경 이력' → revision 목록(시각·주체 'AI(ChatGPT)'·'트레이너'·'나'·사유), 줄을 누르면 그 버전 정의 요약 + '이 버전으로 되돌리기'(확인 시트, "진행 중인 프로그램에도 적용" 체크 기본 켬).
- 진행 중 프로그램 자세히: `stale`이면 상단에 "원본 프로그램이 바뀌었어요" 줄 + '최신 정의 적용' 버튼(PUT edit-definition과 같은 경로, 또는 원본 정의로 replace). 메뉴 '변경 이력' → 변경 목록(종류·주체·요약), 되돌릴 수 있는 줄에 '되돌리기'(확인 시트).
- 공통 부품(core/ui) 사용. 다른 스레드가 최근 고친 `start_cards.dart`·`planned_session_view.dart`는 건드리지 않는다. `instance_detail_page.dart`·`program_detail_page.dart`는 진입점 추가만 최소로.

## 6. 회귀 테스트

| 테스트 | 기대 |
| --- | --- |
| 프로그램 PUT 두 번(같은 내용 두 번째) | revision 2, 두 번째는 그대로·이력 추가 없음 |
| V22 이전 프로그램 첫 수정 | baseline revision 1 + 새 revision 2 |
| expectedRevision 틀림 | REST 409 / MCP REVISION_CONFLICT, 저장 안 됨 |
| update_program changes | 바뀐 경로와 전후 값 |
| applyToInstances true | 인스턴스 정의 교체·definitionRevision 갱신·DEFINITION 이력, stale false |
| applyToInstances + 차단 | 프로그램·인스턴스 모두 그대로 |
| 프로그램만 수정 | 인스턴스 stale true |
| restore revision 1 | 새 revision 3(restoredFrom 1), 정의 = revision 1 |
| 인스턴스 ADJUST 되돌리기 | 이전 값으로 새 조정, 완료 세션 수 그대로 |
| DEFINITION 되돌리기 | 이전 정의, 원 변경 revertedBy 채워짐, 두 번째 되돌리기 400 |
| preview_program | DB 행 수 변화 없음, sessions count개, tooHeavy·wouldBlock 표시 |
| 트레이너 수정 | actor TRAINER |
| MCP 수정 | actor AI, actorLabel 클라이언트 이름 |
| 완료 기록 있는 인스턴스 정의 수정·되돌리기 | 세션·세트 그대로 |
