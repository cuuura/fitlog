-- AI 처방 검증 3단계: 종목 무게 의미(한 손·보조). 계약 contracts/v1.2/precision-stage3.md 1절
-- null = 보통(전체 무게). PER_HAND = 덤벨 한 개 무게. ASSISTED = 보조 무게(가벼울수록 어렵다)
ALTER TABLE exercise ADD COLUMN weight_meaning text CHECK (weight_meaning IS NULL OR weight_meaning IN ('PER_HAND','ASSISTED'));

-- 기본 종목 시드: 덤벨 종목은 한 손, 어시스트 풀업 머신은 보조
UPDATE exercise SET weight_meaning = 'PER_HAND' WHERE owner_id IS NULL AND type = 'DUMBBELL';
UPDATE exercise SET weight_meaning = 'ASSISTED' WHERE owner_id IS NULL AND id = '019b76da-4000-7000-8000-00000000003b';

-- 사용자별 덮어쓰기(기본 종목도 바꿀 수 있게). {"<exerciseId>": "PER_HAND"|"ASSISTED"|"NORMAL"}
ALTER TABLE user_settings ADD COLUMN exercise_weight_meanings jsonb NOT NULL DEFAULT '{}';
