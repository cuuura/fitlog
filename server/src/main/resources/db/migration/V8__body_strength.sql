-- v1.0 추가: 신체·근력 수치(BDY-2/5/6). 계약 contracts/v1.0/body-strength.md 1절.

-- ---- 신체 측정: 체중·체지방률·골격근량, 하나 이상만 있으면 된다
ALTER TABLE body_measurement ALTER COLUMN weight_kg DROP NOT NULL;
ALTER TABLE body_measurement ADD COLUMN body_fat_pct       numeric(4,1) CHECK (body_fat_pct BETWEEN 3 AND 60);
ALTER TABLE body_measurement ADD COLUMN skeletal_muscle_kg numeric(5,2) CHECK (skeletal_muscle_kg BETWEEN 10 AND 80);
ALTER TABLE body_measurement ADD CONSTRAINT body_measurement_any_value_check
    CHECK (weight_kg IS NOT NULL OR body_fat_pct IS NOT NULL OR skeletal_muscle_kg IS NOT NULL);
-- 기존 행(코드는 20~400 을 허용했다)은 그대로 두고 새 행부터 20~300
ALTER TABLE body_measurement ADD CONSTRAINT body_measurement_weight_range_check
    CHECK (weight_kg BETWEEN 20 AND 300) NOT VALID;

-- ---- 1RM 측정: 동기화 대상이 되고 환산(CALCULATED) 방식이 생긴다
ALTER TABLE one_rm_measurement ADD COLUMN method text NOT NULL DEFAULT 'TESTED'
    CHECK (method IN ('TESTED','CALCULATED'));
ALTER TABLE one_rm_measurement ADD COLUMN reps integer CHECK (reps BETWEEN 1 AND 10);
ALTER TABLE one_rm_measurement ADD COLUMN source_weight_kg numeric(6,2);
ALTER TABLE one_rm_measurement ADD CONSTRAINT one_rm_calculated_inputs_check
    CHECK (method <> 'CALCULATED' OR (reps IS NOT NULL AND source_weight_kg IS NOT NULL));
ALTER TABLE one_rm_measurement ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE one_rm_measurement ADD COLUMN server_seq bigint NOT NULL DEFAULT nextval('change_seq');
ALTER TABLE one_rm_measurement ADD COLUMN import_batch_id uuid REFERENCES import_batch(id) ON DELETE SET NULL;
-- 기존 행(> 0 만 보장)은 그대로 두고 새 행부터 1~500kg
ALTER TABLE one_rm_measurement ADD CONSTRAINT one_rm_weight_range_check
    CHECK (weight_kg BETWEEN 1 AND 500) NOT VALID;
CREATE INDEX one_rm_user_seq_idx ON one_rm_measurement(user_id, server_seq);

-- ---- 종목: 3대에서 유추할 때 쓰는 기준 종목과 비율
ALTER TABLE exercise ADD COLUMN inference_base_exercise_id uuid REFERENCES exercise(id);
ALTER TABLE exercise ADD COLUMN inference_ratio numeric(4,3) CHECK (inference_ratio > 0);
ALTER TABLE exercise ADD CONSTRAINT exercise_inference_pair_check
    CHECK ((inference_base_exercise_id IS NULL) = (inference_ratio IS NULL));

-- 시드(V2 기본 종목 id). 스쿼트=...01, 벤치프레스=...03, 데드리프트=...06
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000003', inference_ratio = 0.650 WHERE id = '019b76da-4000-7000-8000-000000000009'; -- 오버헤드 프레스
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000003', inference_ratio = 0.800 WHERE id = '019b76da-4000-7000-8000-000000000004'; -- 인클라인 벤치프레스
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000003', inference_ratio = 0.900 WHERE id = '019b76da-4000-7000-8000-00000000000e'; -- 클로즈그립 벤치프레스
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000003', inference_ratio = 0.750 WHERE id = '019b76da-4000-7000-8000-00000000000a'; -- 바벨 로우
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000001', inference_ratio = 0.800 WHERE id = '019b76da-4000-7000-8000-000000000002'; -- 프런트 스쿼트
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000006', inference_ratio = 0.650 WHERE id = '019b76da-4000-7000-8000-000000000007'; -- 루마니안 데드리프트
UPDATE exercise SET inference_base_exercise_id = '019b76da-4000-7000-8000-000000000006', inference_ratio = 1.000 WHERE id = '019b76da-4000-7000-8000-000000000008'; -- 스모 데드리프트

-- ---- 가져오기 항목·삭제 요청 대상에 1RM 기록 추가
ALTER TABLE import_item DROP CONSTRAINT import_item_entity_check;
ALTER TABLE import_item ADD CONSTRAINT import_item_entity_check
    CHECK (entity IN ('exercise','program','program_instance','workout_session','body_measurement','scheduled_workout','one_rm_measurement'));
ALTER TABLE deletion_request DROP CONSTRAINT deletion_request_entity_check;
ALTER TABLE deletion_request ADD CONSTRAINT deletion_request_entity_check
    CHECK (entity IN ('workout_session','program','program_instance','exercise','body_measurement','scheduled_workout','one_rm_measurement'));

-- ---- 성별: OTHER 제거(MALE/FEMALE 만)
UPDATE user_settings SET sex = NULL WHERE sex = 'OTHER';
ALTER TABLE user_settings DROP CONSTRAINT user_settings_sex_check;
ALTER TABLE user_settings ADD CONSTRAINT user_settings_sex_check CHECK (sex IN ('MALE','FEMALE'));
