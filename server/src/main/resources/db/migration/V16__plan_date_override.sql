-- v1.5 추가: 프로그램 회차(planSeq) 하나의 예정 날짜 덮어쓰기 (contracts/v1.5/plan-move.md).
-- 웹 계획 달력에서 "이 날 운동을 다른 날로" 옮길 때 쓴다. 동기화 대상 아님(온라인 전용, 서버가 계획 계산에 반영).
-- 인스턴스·계정이 지워지면 FK 연쇄로 함께 지워진다.
CREATE TABLE program_plan_date (
    instance_id uuid NOT NULL REFERENCES program_instance(id) ON DELETE CASCADE,
    plan_seq    integer NOT NULL CHECK (plan_seq >= 1),
    date        date NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (instance_id, plan_seq)
);
