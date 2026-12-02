-- AI 기구 등록 보완 (contracts/v1.2/gym-registration-fixes.md 1절)
ALTER TABLE gym_location ADD COLUMN dumbbells_status text NOT NULL DEFAULT 'UNKNOWN'   -- COMPLETE | PARTIAL | UNKNOWN
  CHECK (dumbbells_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_location ADD COLUMN plates_status text NOT NULL DEFAULT 'UNKNOWN'
  CHECK (plates_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_machine ADD COLUMN brand text CHECK (brand IS NULL OR char_length(brand) BETWEEN 1 AND 40);
ALTER TABLE gym_machine ADD COLUMN model text CHECK (model IS NULL OR char_length(model) BETWEEN 1 AND 60);
ALTER TABLE gym_machine ADD COLUMN iso_lateral boolean NOT NULL DEFAULT false;
ALTER TABLE gym_machine ADD COLUMN source text CHECK (source IS NULL OR source IN ('USER','AI','IMPORT'));  -- null = 모름(V29 이전)
ALTER TABLE gym_machine ADD COLUMN verified_at timestamptz;   -- 사용자가 앱에서 확인한 시각

-- 기존 장소: 목록이 있으면 지금 동작을 유지하도록 COMPLETE
UPDATE gym_location SET dumbbells_status = 'COMPLETE' WHERE jsonb_array_length(dumbbells) > 0;
UPDATE gym_location SET plates_status = 'COMPLETE' WHERE jsonb_array_length(plates) > 0;
