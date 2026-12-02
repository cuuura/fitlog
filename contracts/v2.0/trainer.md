# 트레이너 모드 (ACC-4, TRN-1, TRN-2, TRN-3)

## 0. 결정

- 역할: `app_user.role` 은 MEMBER/ADMIN 용도로 이미 쓰고 있어(V16) 트레이너는 **별도 플래그** `app_user.trainer_enabled` 로 둔다. 한 계정이 트레이너이면서 자기 운동도 기록한다(트레이너도 회원 기능을 그대로 쓴다). 옛 role 값 `TRAINER` 는 쓰지 않는다.
- 트레이너 기능 켜기는 본인이 설정에서 켠다(테스트 배포 단계). env `TRAINER_SELF_ENABLE`(기본 true)이 false 면 관리자만 켤 수 있다(관리자 계정 관리 화면에 토글).
- 연결은 **초대 코드**(트레이너가 만들고 회원이 입력). 회원의 기존 기록·프로그램은 그대로 회원 소유로 남고, 연결이 끝나도 지워지지 않는다(TRN-1 "기존 기록 유지").
- 트레이너는 연결된 회원의 기록을 **읽기**만 한다. 쓰기는 (1) 프로그램 배정·수정(TRN-2), (2) 피드백(TRN-3) 두 가지뿐이다.
- 배정한 프로그램은 회원 소유 프로그램/인스턴스로 만들어지고 `assigned_by` 에 트레이너 id 를 남긴다. 트레이너는 **자기가 배정한** 프로그램·인스턴스만 수정할 수 있다. 회원은 배정 프로그램도 자기 것처럼 진행·종료할 수 있다(수정도 가능하나 앱은 "트레이너가 배정함" 표시).
- 회원은 연결별로 신체 수치 공유(`shareBody`, 기본 true)를 끌 수 있다. 기록(세션·세트·1RM·프로그램 진행)은 연결의 전제라 항상 공유.
- 한 회원은 여러 트레이너와 연결될 수 있다(예: PT 트레이너 + 온라인 코치). 같은 쌍의 활성 연결은 하나.
- 알림 푸시는 v2.0 범위 밖. 앱은 홈·기록 화면을 열 때 안 읽은 피드백 개수를 조회한다.

## 1. DB — V19__trainer.sql

```sql
ALTER TABLE app_user ADD COLUMN trainer_enabled boolean NOT NULL DEFAULT false;

CREATE TABLE trainer_invite (
    id           uuid PRIMARY KEY,
    trainer_id   uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    code         text NOT NULL UNIQUE,          -- 8자, 대문자+숫자(혼동 문자 0 O 1 I L 제외)
    note         text,                          -- 트레이너 메모(예: "김OO 회원")
    max_uses     integer NOT NULL DEFAULT 1 CHECK (max_uses BETWEEN 1 AND 100),
    used_count   integer NOT NULL DEFAULT 0,
    expires_at   timestamptz NOT NULL,          -- 기본 생성+7일, 최대 30일
    revoked_at   timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX trainer_invite_trainer_idx ON trainer_invite(trainer_id, created_at DESC);

CREATE TABLE trainer_link (
    id           uuid PRIMARY KEY,
    trainer_id   uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    member_id    uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    invite_id    uuid REFERENCES trainer_invite(id) ON DELETE SET NULL,
    status       text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','ENDED')),
    share_body   boolean NOT NULL DEFAULT true,
    member_label text,                          -- 트레이너가 붙이는 회원 별칭
    created_at   timestamptz NOT NULL DEFAULT now(),
    ended_at     timestamptz,
    ended_by     uuid,
    CHECK (trainer_id <> member_id)
);
CREATE UNIQUE INDEX trainer_link_active_uq ON trainer_link(trainer_id, member_id) WHERE status = 'ACTIVE';
CREATE INDEX trainer_link_member_idx ON trainer_link(member_id) WHERE status = 'ACTIVE';

ALTER TABLE program          ADD COLUMN assigned_by uuid REFERENCES app_user(id) ON DELETE SET NULL;
ALTER TABLE program_instance ADD COLUMN assigned_by uuid REFERENCES app_user(id) ON DELETE SET NULL;

CREATE TABLE trainer_feedback (
    id           uuid PRIMARY KEY,
    member_id    uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,  -- 기록 주인
    author_id    uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,  -- 트레이너 또는 회원(답글)
    target_type  text NOT NULL CHECK (target_type IN ('SESSION','SESSION_EXERCISE','SET','PROGRAM_INSTANCE')),
    target_id    uuid NOT NULL,
    session_id   uuid,                          -- 대상이 세션 안이면 그 세션(목록 묶기용)
    parent_id    uuid REFERENCES trainer_feedback(id) ON DELETE CASCADE,  -- 답글
    body         text NOT NULL CHECK (length(body) BETWEEN 1 AND 2000),
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    deleted_at   timestamptz
);
CREATE INDEX trainer_feedback_target_idx ON trainer_feedback(member_id, target_type, target_id);
CREATE INDEX trainer_feedback_session_idx ON trainer_feedback(member_id, session_id);

CREATE TABLE trainer_feedback_read (
    feedback_id  uuid NOT NULL REFERENCES trainer_feedback(id) ON DELETE CASCADE,
    user_id      uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    read_at      timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (feedback_id, user_id)
);
```

계정 삭제(deletion/): 트레이너가 탈퇴하면 연결·초대·그가 쓴 피드백이 지워지고, 회원의 배정 프로그램은 `assigned_by=NULL` 로 남는다. 회원이 탈퇴하면 회원 쪽 전부 삭제(CASCADE).

## 2. 접근 규칙(서버 한 곳에 모음: `trainer/TrainerAccess.kt`)

- `requireTrainer(uid)`: `trainer_enabled=false` 면 403 `TRAINER_DISABLED`.
- `requireLink(trainerId, memberId)`: ACTIVE 연결이 없으면 **404** `MEMBER_NOT_FOUND`(남의 회원 존재 여부를 숨김). 비활성(disabled) 회원도 404.
- 신체 수치 읽기는 `share_body=false` 면 403 `BODY_NOT_SHARED`.
- 프로그램·인스턴스 쓰기는 `assigned_by = trainerId` 가 아니면 403 `NOT_ASSIGNED_BY_YOU`.
- 트레이너 경로의 읽기는 기존 서비스(세션·통계·1RM·인스턴스 계획)를 `userId = memberId` 로 그대로 부른다. 회원 데이터를 복사하지 않는다.
- 감사: 트레이너가 회원 데이터에 쓴 변경(배정·수정·피드백)은 기존 server_seq 증가 규칙을 지켜 회원 기기에 동기화되게 한다.

## 3. API

모두 `/v1` 아래, Bearer 필요. 응답 JSON 은 camelCase.

### 3.1 역할 (ACC-4)

- `GET /v1/me` 응답에 `trainerEnabled: boolean`, `trainerSelfEnable: boolean`(켜기 버튼 노출 여부) 추가.
- `PUT /v1/me/trainer` `{ "enabled": true|false }` → 200 `{ "trainerEnabled": bool }`.
  - `TRAINER_SELF_ENABLE=false` 이고 관리자가 아니면 403 `TRAINER_SELF_ENABLE_OFF`.
  - 끄기는 활성 연결이 있으면 409 `HAS_ACTIVE_MEMBERS`(먼저 연결을 끊어야 함).
- 관리자: `PUT /v1/admin/users/{id}/trainer` `{ "enabled": bool }` (기존 admin 경로 옆).

### 3.2 초대·연결 (TRN-1)

트레이너 쪽
- `POST /v1/trainer/invites` `{ note?, maxUses?=1, expiresInDays?=7 (1..30) }` → 201 `Invite`
- `GET /v1/trainer/invites` → `{ items: Invite[] }` (최근 50개, 만료·취소 포함, `state` 로 구분)
- `DELETE /v1/trainer/invites/{id}` → 204 (취소; revoked_at)
- `Invite = { id, code, note?, maxUses, usedCount, expiresAt, createdAt, state: "ACTIVE"|"USED_UP"|"EXPIRED"|"REVOKED" }`

회원 쪽
- `GET /v1/trainer-invites/{code}` → `{ code, trainer: { id, displayName }, expiresAt }` (연결 전 미리보기). 없음·만료·소진·취소는 404 `INVITE_INVALID`. 자기 초대면 409 `INVITE_SELF`. 이미 연결이면 409 `ALREADY_LINKED`.
- `POST /v1/trainer-invites/{code}/accept` `{ shareBody?: true }` → 201 `MyTrainer`. 위와 같은 오류. used_count 증가와 연결 생성은 한 트랜잭션(동시 수락 시 max_uses 넘지 않게 행 잠금).
- 코드 입력은 대소문자·공백·하이픈 무시. 레이트리밋 AUTH 버킷 적용(코드 추측 방지).

연결 관리
- `GET /v1/me/trainers` → `{ items: MyTrainer[] }` (ACTIVE 만)
- `MyTrainer = { linkId, trainer: { id, displayName }, shareBody, since }`
- `PATCH /v1/me/trainers/{linkId}` `{ shareBody }` → 200 `MyTrainer`
- `DELETE /v1/me/trainers/{linkId}` → 204 (회원이 연결 끊기)
- `GET /v1/trainer/members` → `{ items: MemberSummary[] }`
- `MemberSummary = { linkId, member: { id, displayName, email }, label?, shareBody, since, lastSessionAt?, sessionsLast7d: int, activePrograms: [{ instanceId, name, assignedByMe: bool }], unreadFeedback: int }`
- `PATCH /v1/trainer/members/{memberId}` `{ label? }` → 200 `MemberSummary`
- `DELETE /v1/trainer/members/{memberId}` → 204 (트레이너가 연결 끊기)

연결이 끝나면 트레이너는 즉시 모든 회원 경로에서 404. 배정 프로그램·피드백은 회원 쪽에 남는다.

### 3.3 기록 열람 (TRN-3 읽기)

`{m}` = memberId. 전부 `requireTrainer` + `requireLink`.

- `GET /v1/trainer/members/{m}/overview` → `{ member, shareBody, big3?: (회원 /v1/records/big3 와 같은 모양), latestBody?: BodyMeasurement(shareBody=false 면 null), activePrograms: [...], recentSessions: SessionSummary[] (최근 10) }`
- `GET /v1/trainer/members/{m}/sessions?from=&to=&limit=` → 기존 세션 목록과 같은 모양(삭제 제외), 각 항목에 `feedbackCount`
- `GET /v1/trainer/members/{m}/sessions/{sessionId}` → 기존 세션 상세와 같은 모양 + `feedback: Feedback[]`(세션·종목·세트 대상 전부)
- `GET /v1/trainer/members/{m}/body/measurements?from=&to=` → 기존 모양 (shareBody 확인)
- `GET /v1/trainer/members/{m}/program-instances` → 기존 인스턴스 목록 모양 + `assignedBy`
- `GET /v1/trainer/members/{m}/program-instances/{id}/plan?count=` → 기존 계획 모양
- `GET /v1/trainer/members/{m}/stats/progress?exerciseId=&...` → 기존 progress 모양(쿼리 그대로 전달)
- `GET /v1/trainer/members/{m}/analysis/{tool}` → 기존 /v1/analysis/{tool} 그대로 위임(웹 분석 화면 재사용용)

### 3.4 프로그램 배정·수정 (TRN-2)

- `POST /v1/trainer/members/{m}/programs` `{ definition: <program.schema.json> }` 또는 `{ sourceProgramId }`(트레이너 본인 프로그램이나 기본 템플릿 복사) → 201 `{ programId }`. 회원 소유(owner_id=m), source='TRAINER', assigned_by=트레이너. 검증은 기존 프로그램 생성 검증기 그대로. 종목은 기본 종목·회원 종목만 참조 가능; 트레이너 개인 종목을 참조하면 **회원 계정에 같은 이름 종목을 만들어** id 를 바꿔 넣는다(가져오기 파이프라인의 이름 매칭 재사용).
- `GET /v1/trainer/members/{m}/programs` → 회원 프로그램 목록(템플릿 제외) + `assignedByMe`
- `PUT /v1/trainer/members/{m}/programs/{programId}` `{ definition }` → 200 (assigned_by 확인)
- `POST /v1/trainer/members/{m}/program-instances` → 기존 `POST /v1/program-instances` 요청 본문과 같음(programId, startDate, 1RM/TM 입력…). 인스턴스 assigned_by=트레이너. 201 기존 응답 모양.
- `PUT /v1/trainer/members/{m}/program-instances/{id}/definition` 등 **기존 인스턴스 편집 경로를 트레이너 접두사로 그대로 노출**: definition 교체, TM 조정, 회차 날짜 옮기기(plan-move), 종료. assigned_by 확인. (회원 기록 자체—세션·세트—는 트레이너가 수정할 수 없다.)
- 회원 쪽 응답(`GET /v1/programs`, `/v1/program-instances`, sync pull 의 program·program_instance payload)에 `assignedBy?: { id, displayName }` 추가. 앱은 모르는 필드 무시 가능해야 함.

### 3.5 피드백 (TRN-3 쓰기)

- `Feedback = { id, memberId, author: { id, displayName, isTrainer: bool }, targetType, targetId, sessionId?, parentId?, body, createdAt, updatedAt, read: bool(요청자 기준) }`
- 트레이너: `POST /v1/trainer/members/{m}/feedback` `{ targetType, targetId, parentId?, body }` → 201 Feedback. target 이 회원 소유인지 확인(세트→세션 거슬러 session_id 채움). 없으면 404 `TARGET_NOT_FOUND`.
- 트레이너: `GET /v1/trainer/members/{m}/feedback?sessionId=&limit=` → 최근순
- 회원: `GET /v1/feedback?unreadOnly=&sessionId=&limit=` → 나에게 달린 피드백(트레이너 연결 끊겨도 남은 것 포함)
- 회원: `GET /v1/feedback/unread-count` → `{ count }`
- 회원: `POST /v1/feedback` `{ parentId, body }` → 201 (답글만 가능. parent 의 member_id 가 나여야 함)
- 공통: `PATCH /v1/feedback/{id}` `{ body }`(작성자만), `DELETE /v1/feedback/{id}`(작성자만, 소프트 삭제) , `POST /v1/feedback/read` `{ ids: [] }` → 204
- 트레이너 경로의 회원 답글 읽음 처리도 같은 `POST /v1/feedback/read` 사용(자기가 볼 수 있는 피드백만 처리, 나머지는 무시).

### 3.6 시작 화면용 회원 기준 조회

프로그램 시작·에디터 화면이 회원의 1RM·설정으로 계산되도록, 아래 읽기·계산 경로를 `{m}` 기준으로 노출한다. 전부 `requireTrainer` + `requireLink`, 기존 로직을 `userId = memberId` 로 그대로 호출하며 **아무것도 저장하지 않는다**(쓰기 경로는 3.4 그대로).

- `GET  /v1/trainer/members/{m}/programs/{id}` → 기존 `GET /v1/programs/{id}` 모양. 기본 템플릿, 회원 소유, **트레이너 본인 프로그램**(배정 전 원본)을 읽을 수 있다. 그 밖은 404.
- `POST /v1/trainer/members/{m}/programs/validate` → 기존 검증 모양. 회원 종목을 먼저, 없으면 트레이너 개인 종목도 인정(배정 때 회원 쪽으로 옮겨짐).
- `GET  /v1/trainer/members/{m}/programs/{id}/suggest` → 기존 제안 모양. `oneRmKg`·`suggestedKg` 는 **회원**의 1RM·단위 설정 기준. 프로그램 범위는 위와 같다.
- `POST /v1/trainer/members/{m}/programs/{id}/preview` → 기존 미리보기 모양(무게 적합도 포함, 회원 기준). 프로그램 범위는 위와 같다.
- `GET  /v1/trainer/members/{m}/program-instances/{id}/accessories` → 회원 인스턴스의 보조 운동 목록(기존 모양).
- `GET  /v1/trainer/members/{m}/program-instances/{id}/fatigue?sleep=&energy=&soreness=` → 기존 피로도 모양.
- `GET  /v1/trainer/members/{m}/program-instances/{id}/slot-candidates?liftKey=&locationId=` → 기존 슬롯 후보 모양.
- `GET  /v1/trainer/members/{m}/recommendations/accessories?instanceId=&locationId=&limit=` → 기존 `GET /v1/recommendations/accessories` 모양(회원 기준). 앱의 `forMember` 경로 규칙은 `/v1/recommendations` 를 바꾸지 않으므로 필요하면 직접 호출한다.

인스턴스 경로는 회원 소유가 아닌 id 면 404. 연결이 없으면 404 `MEMBER_NOT_FOUND`, 트레이너 기능이 꺼져 있으면 403 `TRAINER_DISABLED`.

## 4. MCP (선택, 트레이너만)

v2.0 에서는 MCP 도구를 늘리지 않는다(트레이너 AI 배정은 v2.x). 기존 도구는 본인 데이터만.

## 5. 앱 화면 (Flutter, 모바일·웹 공통)

- 설정 → "트레이너 모드" 줄: 켜기/끄기(trainerSelfEnable=false 면 숨김). 켜면 하단 탭 오른쪽 끝(또는 웹 왼쪽 메뉴)에 **회원** 탭 추가.
- 설정 → "내 트레이너": 연결 목록(신체 수치 공유 스위치, 연결 끊기 = confirmAction), "초대 코드 입력" → 입력 시트 → 미리보기("OOO 트레이너와 연결합니다. 기록을 볼 수 있고 프로그램을 배정할 수 있어요") → 연결.
- 회원 탭(트레이너): 회원 목록(마지막 운동, 최근 7일 횟수, 진행 프로그램, 안 읽은 답글 배지), 오른쪽 아래 "초대" → 초대 코드 만들기 시트(메모·사용 횟수·기간) → 코드 크게 표시 + 복사·공유. 초대 목록 보기.
- 회원 상세: 개요(3대·최근 체성분·진행 프로그램) / 기록(세션 목록 → 세션 상세 읽기 전용 + 세션·종목·세트에 피드백 달기) / 프로그램(배정: 내 프로그램·템플릿에서 고르기 또는 새로 만들기 → 시작 화면 재사용, 내가 배정한 것만 편집) / 분석(웹에서 넓게).
- 회원 쪽 표시: 세션 상세에 트레이너 피드백 말풍선과 답글 입력, 홈 상단에 "새 피드백 N" 칩, 프로그램 카드에 "트레이너 배정" 표시.
- 읽기 전용 화면은 기존 위젯을 재사용하되 편집 버튼을 숨기는 `readOnly` 플래그로 처리(코드 복제 금지).
