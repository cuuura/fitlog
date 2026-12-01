-- 가장 작은 원판 단위(kg). null = 기본 2.5. 처방 반올림 단위는 max(프로그램 단위, 이 값) (contracts/v1.2/weight-unit.md)
ALTER TABLE user_settings ADD COLUMN min_plate_step_kg numeric(4,2);
