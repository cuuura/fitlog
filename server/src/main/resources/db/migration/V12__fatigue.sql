-- v1.1 추가: 운동 전 컨디션(FTG-2), 디로드 결정(FTG-3). 계약 contracts/v1.1/analysis.md 2절.
ALTER TABLE workout_session ADD COLUMN readiness_sleep    smallint CHECK (readiness_sleep BETWEEN 1 AND 5);
ALTER TABLE workout_session ADD COLUMN readiness_energy   smallint CHECK (readiness_energy BETWEEN 1 AND 5);
ALTER TABLE workout_session ADD COLUMN readiness_soreness smallint CHECK (readiness_soreness BETWEEN 1 AND 5);

ALTER TABLE user_settings ADD COLUMN readiness_check_enabled boolean NOT NULL DEFAULT false;

-- 디로드 결정: (인스턴스, 회차)당 하나, 다시 보내면 덮어쓴다. 동기화 대상 아님
CREATE TABLE deload_decision (
    id          uuid PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    instance_id uuid NOT NULL REFERENCES program_instance(id) ON DELETE CASCADE,
    plan_seq    integer NOT NULL,
    accepted    boolean NOT NULL,
    percent     numeric(4,3) NOT NULL DEFAULT 0.1,
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (instance_id, plan_seq)
);
CREATE INDEX deload_decision_instance_idx ON deload_decision(instance_id, created_at);
