-- v1.2 3차 추가: 맨몸 사다리(PRG-21) 변형 종목 시드. 계약 contracts/v1.2/slots-timed.md 3절.
-- 고정 id 는 V2 시드(…01~…4d) 다음 번호. 목록은 SEED_EXERCISES.md 참고. 기구 코드는 V11 의 equipment 규칙.
INSERT INTO exercise (id, owner_id, name_ko, name_en, type, primary_muscle, secondary_muscles, equipment) VALUES
('019b76da-4000-7000-8000-00000000004e', NULL, '무릎 푸시업', 'Knee Push-Up', 'BODYWEIGHT', 'CHEST', ARRAY['TRICEPS','SHOULDERS']::text[], '{}'),
('019b76da-4000-7000-8000-00000000004f', NULL, '디클라인 푸시업', 'Decline Push-Up', 'BODYWEIGHT', 'CHEST', ARRAY['SHOULDERS','TRICEPS']::text[], '{}'),
('019b76da-4000-7000-8000-000000000050', NULL, '인버티드 로우', 'Inverted Row', 'BODYWEIGHT', 'BACK', ARRAY['LATS','BICEPS','REAR_DELTS']::text[], ARRAY['PULLUP_BAR']::text[]),
('019b76da-4000-7000-8000-000000000051', NULL, '풋 엘리베이티드 인버티드 로우', 'Feet-Elevated Inverted Row', 'BODYWEIGHT', 'BACK', ARRAY['LATS','BICEPS','REAR_DELTS']::text[], ARRAY['PULLUP_BAR']::text[]),
('019b76da-4000-7000-8000-000000000052', NULL, '박스 스쿼트', 'Bodyweight Box Squat', 'BODYWEIGHT', 'QUADS', ARRAY['GLUTES','HAMSTRINGS']::text[], '{}'),
('019b76da-4000-7000-8000-000000000053', NULL, '피스톨 박스 스쿼트', 'Box Pistol Squat', 'BODYWEIGHT', 'QUADS', ARRAY['GLUTES','HAMSTRINGS']::text[], '{}'),
('019b76da-4000-7000-8000-000000000054', NULL, '플랭크', 'Plank', 'BODYWEIGHT', 'ABS', ARRAY['OBLIQUES','SHOULDERS']::text[], '{}');
