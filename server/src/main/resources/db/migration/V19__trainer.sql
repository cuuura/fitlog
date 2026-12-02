-- v2.0 트레이너 모드(contracts/v2.0/trainer.md 1절)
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
