-- AI 처방 검증 2단계: 프로그램 revision·변경 이력·되돌리기. 계약 contracts/v1.2/program-history.md

-- 프로그램 정의 버전. 정의(또는 이름)가 바뀔 때마다 +1
ALTER TABLE program ADD COLUMN revision integer NOT NULL DEFAULT 1;

-- 진행 중 인스턴스가 마지막으로 맞춘 원본 프로그램 revision(시작·정의 적용 때 기록). null = 알 수 없음(V22 이전에 시작)
ALTER TABLE program_instance ADD COLUMN definition_revision integer;

-- 프로그램 정의 스냅샷(그 revision 이 된 뒤의 정의)
CREATE TABLE program_revision (
    id            uuid PRIMARY KEY,
    program_id    uuid NOT NULL REFERENCES program(id) ON DELETE CASCADE,
    user_id       uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,  -- 프로그램 주인
    revision      integer NOT NULL,
    name          text NOT NULL,
    definition    jsonb NOT NULL,
    actor         text NOT NULL CHECK (actor IN ('USER','AI','TRAINER','SYSTEM')),
    actor_label   text,                         -- AI 클라이언트 이름, 트레이너 표시 이름 등
    reason        text,                         -- override 사유·되돌리기 등(선택, 200자)
    restored_from integer,                      -- 되돌리기로 만든 revision 이면 원래 revision
    created_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE (program_id, revision)
);
CREATE INDEX program_revision_program_idx ON program_revision(program_id, revision DESC);

-- 진행 중 인스턴스 변경 이력(완료한 운동 기록은 대상 아님)
CREATE TABLE program_instance_change (
    id            uuid PRIMARY KEY,
    instance_id   uuid NOT NULL REFERENCES program_instance(id) ON DELETE CASCADE,
    user_id       uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    kind          text NOT NULL CHECK (kind IN ('START','DEFINITION','SWAP','ADJUST','STATUS','REVERT')),
    actor         text NOT NULL CHECK (actor IN ('USER','AI','TRAINER','SYSTEM')),
    actor_label   text,
    reason        text,
    before        jsonb,                        -- kind 별 이전 값(계약 3절)
    after         jsonb,
    reverted_by   uuid,                         -- 이 변경을 되돌린 REVERT 변경 id
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX program_instance_change_idx ON program_instance_change(instance_id, created_at DESC);
