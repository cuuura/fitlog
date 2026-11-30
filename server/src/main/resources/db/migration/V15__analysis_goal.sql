-- v1.5 추가: 웹 분석 목표 저장 (contracts/v1.5/analysis.md 6절). 동기화 대상 아님(온라인 전용).
-- 계정 삭제는 app_user 하드 삭제의 FK 연쇄로 함께 지워진다.
CREATE TABLE analysis_goal (
    id          uuid PRIMARY KEY,
    user_id     uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    type        text NOT NULL CHECK (type IN ('EXERCISE','BIG3_TOTAL','BODY_WEIGHT')),
    exercise_id uuid REFERENCES exercise(id) ON DELETE CASCADE,
    target_kg   numeric(6,2) NOT NULL CHECK (target_kg > 0),
    start_kg    numeric(6,2),
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    CHECK ((type = 'EXERCISE') = (exercise_id IS NOT NULL))
);
-- (사용자, 종류, 종목) 하나씩. 종목이 없는 종류는 널 UUID 로 묶는다
CREATE UNIQUE INDEX analysis_goal_uq ON analysis_goal(user_id, type, COALESCE(exercise_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX analysis_goal_user_idx ON analysis_goal(user_id, created_at);
