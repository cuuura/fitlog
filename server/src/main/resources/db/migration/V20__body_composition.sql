-- v2.0 체성분·인바디 항목 확장 (contracts/v2.0/body-composition.md 1절)
ALTER TABLE body_measurement ADD COLUMN body_fat_mass_kg   numeric(5,2) CHECK (body_fat_mass_kg BETWEEN 1 AND 150);
ALTER TABLE body_measurement ADD COLUMN lean_body_mass_kg  numeric(5,2) CHECK (lean_body_mass_kg BETWEEN 10 AND 150); -- 제지방량
ALTER TABLE body_measurement ADD COLUMN total_body_water_kg numeric(5,2) CHECK (total_body_water_kg BETWEEN 5 AND 100);
ALTER TABLE body_measurement ADD COLUMN protein_kg         numeric(4,2) CHECK (protein_kg BETWEEN 1 AND 40);
ALTER TABLE body_measurement ADD COLUMN mineral_kg         numeric(4,2) CHECK (mineral_kg BETWEEN 0.5 AND 15);
ALTER TABLE body_measurement ADD COLUMN bone_mass_kg       numeric(4,2) CHECK (bone_mass_kg BETWEEN 0.5 AND 15);
ALTER TABLE body_measurement ADD COLUMN visceral_fat_level integer      CHECK (visceral_fat_level BETWEEN 1 AND 30);
ALTER TABLE body_measurement ADD COLUMN bmr_kcal           integer      CHECK (bmr_kcal BETWEEN 500 AND 5000);
ALTER TABLE body_measurement ADD COLUMN inbody_score       integer      CHECK (inbody_score BETWEEN 0 AND 120);
ALTER TABLE body_measurement ADD COLUMN external_key       text;        -- 외부 출처 식별(예: Health Connect 기록 시각), 표시·중복 확인용

ALTER TABLE body_measurement DROP CONSTRAINT body_measurement_any_value_check;
ALTER TABLE body_measurement ADD CONSTRAINT body_measurement_any_value_check CHECK (
    weight_kg IS NOT NULL OR body_fat_pct IS NOT NULL OR skeletal_muscle_kg IS NOT NULL OR
    body_fat_mass_kg IS NOT NULL OR lean_body_mass_kg IS NOT NULL OR total_body_water_kg IS NOT NULL OR
    protein_kg IS NOT NULL OR mineral_kg IS NOT NULL OR bone_mass_kg IS NOT NULL OR
    visceral_fat_level IS NOT NULL OR bmr_kcal IS NOT NULL OR inbody_score IS NOT NULL);
