-- 종목별 표시 단위(contracts/v1.2/weight-unit.md). {"<exerciseId>":"KG"|"LB"}, 없는 종목은 KG
ALTER TABLE user_settings ADD COLUMN exercise_units jsonb NOT NULL DEFAULT '{}'::jsonb;
