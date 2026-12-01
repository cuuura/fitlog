-- v1.5 보완: 계정 관리(비활성 계정, 임시 비밀번호 후 변경 강제)
ALTER TABLE app_user ADD COLUMN disabled_at timestamptz;
ALTER TABLE password_credential ADD COLUMN must_change_password boolean NOT NULL DEFAULT false;
-- 관리자 지정(role = 'ADMIN')을 허용하도록 V1 의 CHECK 를 넓힌다
ALTER TABLE app_user DROP CONSTRAINT app_user_role_check;
ALTER TABLE app_user ADD CONSTRAINT app_user_role_check CHECK (role IN ('MEMBER','TRAINER','ADMIN'));
