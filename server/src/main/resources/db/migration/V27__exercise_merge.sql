-- 종목–기구 연동 5단계: 종목 합치기 + 30일 되돌리기 (contracts/v1.2/gym-machine-stage5-merge.md 3절)
ALTER TABLE exercise ADD COLUMN merged_into_id uuid REFERENCES exercise(id);
CREATE TABLE exercise_alias (exercise_id uuid NOT NULL REFERENCES exercise(id) ON DELETE CASCADE, user_id uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE, name text NOT NULL, merge_id uuid, PRIMARY KEY (user_id, exercise_id, name));
CREATE TABLE exercise_merge (
  id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES app_user(id) ON DELETE CASCADE,
  from_exercise_id uuid NOT NULL, into_exercise_id uuid NOT NULL, machine_id uuid,
  source text NOT NULL,               -- APP | AI
  status text NOT NULL,               -- PENDING(AI 요청 승인 대기) | DONE | UNDONE | REJECTED | EXPIRED
  counts jsonb NOT NULL DEFAULT '{}', -- {sessions, sets, oneRms, programs, scheduled, machines}
  connection_id uuid, client_name text, reason text,
  created_at timestamptz NOT NULL DEFAULT now(), decided_at timestamptz, done_at timestamptz, undone_at timestamptz,
  undo_until timestamptz              -- done_at + 30일
);
CREATE TABLE exercise_merge_item (merge_id uuid NOT NULL REFERENCES exercise_merge(id) ON DELETE CASCADE, seq int NOT NULL, entity text NOT NULL, row_id text NOT NULL, col text NOT NULL, old_value jsonb, new_value jsonb, PRIMARY KEY (merge_id, seq));
CREATE INDEX exercise_merge_user_idx ON exercise_merge(user_id, created_at DESC);
