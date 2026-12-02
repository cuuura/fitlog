-- v1.2 종목별 중량 단계 프로필 (contracts/v1.2/prescription-guard.md 1절)
ALTER TABLE user_settings ADD COLUMN exercise_weight_steps jsonb NOT NULL DEFAULT '{}';
