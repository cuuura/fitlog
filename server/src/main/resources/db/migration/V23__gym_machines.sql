-- v1.2 헬스장별 보유 기구·중량 단계 (contracts/v1.2/gym-equipment.md 1절)
ALTER TABLE gym_location
  ADD COLUMN address   text CHECK (address IS NULL OR char_length(address) BETWEEN 1 AND 200),
  ADD COLUMN lat       numeric(9,6) CHECK (lat IS NULL OR lat BETWEEN -90 AND 90),
  ADD COLUMN lng       numeric(9,6) CHECK (lng IS NULL OR lng BETWEEN -180 AND 180),
  ADD COLUMN place_provider text,
  ADD COLUMN place_id  text,
  ADD COLUMN machines  jsonb NOT NULL DEFAULT '[]';

-- MCP request_deletion 대상에 운동 장소 추가 (소프트 삭제)
ALTER TABLE deletion_request DROP CONSTRAINT deletion_request_entity_check;
ALTER TABLE deletion_request ADD CONSTRAINT deletion_request_entity_check
    CHECK (entity IN ('workout_session','program','program_instance','exercise','body_measurement','scheduled_workout','one_rm_measurement','gym_location'));
