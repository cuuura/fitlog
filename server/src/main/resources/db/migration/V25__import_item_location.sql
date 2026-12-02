-- 장소 확장 묶음 1 (contracts/v1.2/location-uses-bundle1.md 2-2): 가져오기가 만든 장소를 되돌리기에서 지우기 위해 import_item.entity 에 gym_location 추가
ALTER TABLE import_item DROP CONSTRAINT import_item_entity_check;
ALTER TABLE import_item ADD CONSTRAINT import_item_entity_check
    CHECK (entity IN ('exercise','program','program_instance','workout_session','body_measurement','scheduled_workout','one_rm_measurement','gym_location'));
