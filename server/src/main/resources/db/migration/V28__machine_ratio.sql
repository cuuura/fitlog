-- 종목–기구 연동 4단계: 기구별 환산 비율 처방 (contracts/v1.2/gym-machine-stage4-ratio.md 2절)
ALTER TABLE gym_machine ADD COLUMN ratio_override numeric(4,2) CHECK (ratio_override IS NULL OR ratio_override BETWEEN 0.30 AND 3.00);
ALTER TABLE session_exercise ADD COLUMN machine_ratio numeric(4,2);   -- 저장 시점 비율 스냅샷(엔진 역환산용)
ALTER TABLE user_settings ADD COLUMN base_machine jsonb NOT NULL DEFAULT '{}';  -- { exerciseId: machineId }
