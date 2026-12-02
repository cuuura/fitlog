-- 종목–기구 연동 1단계 (contracts/v1.2/gym-machine-stage1.md 1절)
CREATE TABLE gym_machine (
    id              uuid PRIMARY KEY,
    user_id         uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
    location_id     uuid NOT NULL REFERENCES gym_location(id) ON DELETE CASCADE,
    name            text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
    kind            text NOT NULL DEFAULT 'OTHER',
    weight_steps    jsonb,
    empty_weight_kg numeric(6,2) CHECK (empty_weight_kg IS NULL OR empty_weight_kg BETWEEN 0 AND 500),
    load_basis      text,
    note            text CHECK (note IS NULL OR char_length(note) <= 200),
    position        int NOT NULL DEFAULT 0,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz
);
CREATE INDEX gym_machine_loc_idx ON gym_machine(location_id) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX gym_machine_name_uq ON gym_machine(location_id, lower(name)) WHERE deleted_at IS NULL;

CREATE TABLE gym_machine_exercise (
    machine_id  uuid NOT NULL REFERENCES gym_machine(id) ON DELETE CASCADE,
    exercise_id uuid NOT NULL REFERENCES exercise(id),
    PRIMARY KEY (machine_id, exercise_id)
);
CREATE INDEX gym_machine_exercise_ex_idx ON gym_machine_exercise(exercise_id);

-- gym_location.machines jsonb -> 행 (id·순서 그대로).
-- 옛 jsonb 는 id 를 전역 유일로 보장하지 않았으므로, 다른 장소와 id 가 겹치면 뒤쪽 것에 새 id 를 준다
CREATE TEMP TABLE _m24 AS
SELECT g.user_id, g.id AS location_id, g.created_at AS loc_created, g.deleted_at AS loc_deleted,
       (e.value->>'id')::uuid AS old_id,
       e.value AS j, (e.ord - 1)::int AS pos,
       row_number() OVER (PARTITION BY (e.value->>'id')::uuid ORDER BY g.created_at, g.id, e.ord) AS dup
FROM gym_location g
CROSS JOIN LATERAL jsonb_array_elements(g.machines) WITH ORDINALITY AS e(value, ord)
WHERE jsonb_typeof(g.machines) = 'array' AND e.value ? 'id' AND e.value ? 'name';

ALTER TABLE _m24 ADD COLUMN new_id uuid;
UPDATE _m24 SET new_id = CASE WHEN dup = 1 THEN old_id ELSE gen_random_uuid() END;

INSERT INTO gym_machine (id, user_id, location_id, name, kind, weight_steps, empty_weight_kg, load_basis, note, position, created_at, updated_at, deleted_at)
SELECT new_id, user_id, location_id,
       left(j->>'name', 40),
       COALESCE(NULLIF(j->>'kind', ''), 'OTHER'),
       CASE WHEN jsonb_typeof(j->'weightSteps') = 'object' THEN j->'weightSteps' END,
       NULL, NULL,
       left(NULLIF(j->>'note', ''), 200),
       pos, loc_created, now(), loc_deleted
FROM _m24;

INSERT INTO gym_machine_exercise (machine_id, exercise_id)
SELECT DISTINCT m.new_id, x.v::uuid
FROM _m24 m
CROSS JOIN LATERAL jsonb_array_elements_text(
    CASE WHEN jsonb_typeof(m.j->'exerciseIds') = 'array' THEN m.j->'exerciseIds' ELSE '[]'::jsonb END
) AS x(v)
WHERE EXISTS (SELECT 1 FROM exercise ex WHERE ex.id = x.v::uuid);

DROP TABLE _m24;
ALTER TABLE gym_location DROP COLUMN machines;

ALTER TABLE user_settings ADD COLUMN last_machine jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE workout_session  ADD COLUMN location_id uuid;
ALTER TABLE session_exercise ADD COLUMN machine_id uuid,
                             ADD COLUMN machine_name text CHECK (machine_name IS NULL OR char_length(machine_name) BETWEEN 1 AND 40);
ALTER TABLE one_rm_measurement ADD COLUMN machine_id uuid;
