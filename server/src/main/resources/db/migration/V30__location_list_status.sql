-- 장비·기구 목록 상태 (contracts/v1.2/gym-registration-fixes2.md 2절)
ALTER TABLE gym_location ADD COLUMN equipment_status text NOT NULL DEFAULT 'UNKNOWN'   -- COMPLETE | PARTIAL | UNKNOWN
  CHECK (equipment_status IN ('COMPLETE','PARTIAL','UNKNOWN'));
ALTER TABLE gym_location ADD COLUMN machines_status text NOT NULL DEFAULT 'UNKNOWN'
  CHECK (machines_status IN ('COMPLETE','PARTIAL','UNKNOWN'));

-- 기존 장소: 목록이 있으면 지금 동작을 유지하도록 COMPLETE
UPDATE gym_location SET equipment_status = 'COMPLETE' WHERE cardinality(equipment) > 0;
UPDATE gym_location l SET machines_status = 'COMPLETE'
  WHERE EXISTS (SELECT 1 FROM gym_machine m WHERE m.location_id = l.id AND m.deleted_at IS NULL);
