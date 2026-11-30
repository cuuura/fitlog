-- v1.2 2차: 기간·단계(PRG-17)와 RPE 목표 하중(PRG-19). 계약 contracts/v1.2/phases-rpe.md

-- 프로그램이 끝난(FINISHED) 시각
ALTER TABLE program_instance ADD COLUMN finished_at timestamptz;
-- NEXT_PROGRAM 으로 이어진 인스턴스의 앞 인스턴스(재생을 여러 번 해도 한 번만 만들기 위한 키). 앞 인스턴스를 지워도 이어진 것은 남는다
ALTER TABLE program_instance ADD COLUMN previous_instance_id uuid REFERENCES program_instance(id) ON DELETE SET NULL;
-- 이어가려다 못한 이유(대상 없음, 입력을 못 채움 등)
ALTER TABLE program_instance ADD COLUMN next_error text;
CREATE UNIQUE INDEX program_instance_previous_uq ON program_instance (previous_instance_id) WHERE previous_instance_id IS NOT NULL;

-- RPE 하중의 기준 1RM 조정(PATCH adjust.e1rm)
ALTER TABLE program_adjustment ADD COLUMN e1rm jsonb NOT NULL DEFAULT '{}'::jsonb;
