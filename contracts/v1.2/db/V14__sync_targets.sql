-- v1.2 W1: 기기에만 남던 세트 목표 값 서버 보관 + 끝난 프로그램 시작 값. 계약 contracts/v1.2/sync-targets.md
-- 모든 컬럼은 NULL 허용이라 기존 행·구버전 앱은 그대로 동작한다.
ALTER TABLE workout_set
    ADD COLUMN target_rpe numeric(3,1),
    ADD COLUMN target_duration_sec integer,
    ADD COLUMN target_duration_max_sec integer,
    ADD COLUMN total_reps_min integer,
    ADD COLUMN total_reps_max integer;

-- 인스턴스를 시작할 때의 상태(tm·working·e1rm). 정의 교체(initial_state 갱신)와 무관하게 '시작 값'으로 남긴다.
ALTER TABLE program_instance ADD COLUMN start_state jsonb;
UPDATE program_instance SET start_state = initial_state WHERE start_state IS NULL;
