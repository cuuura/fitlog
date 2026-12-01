# v1.5 보완 — 계정 관리 (내 정보 변경·비밀번호 변경·관리자 계정 관리)

지인 테스트 배포용. 메일 발송 인프라가 없으므로 **비밀번호 초기화는 관리자가 임시 비밀번호를 발급**하는 방식이다.
사용자는 임시 비밀번호로 로그인한 뒤 새 비밀번호를 정해야 앱을 쓸 수 있다.

## DB — V16__account_admin.sql
```sql
ALTER TABLE app_user ADD COLUMN disabled_at timestamptz;
ALTER TABLE password_credential ADD COLUMN must_change_password boolean NOT NULL DEFAULT false;
```

## 관리자 지정
- 환경 변수 `ADMIN_USERNAMES`: 쉼표 구분. 비밀번호 계정 아이디 또는 Google 계정 이메일(대소문자 무시, 앞뒤 공백 무시). 기본 없음
- 관리자 = `app_user.role = 'ADMIN'` **또는** `ADMIN_USERNAMES`에 들어 있음. 판단은 요청마다(서버 재시작 없이 DB role 변경 반영)
- 관리자 화면에서 다른 사람을 관리자로 지정하면 role 을 `ADMIN`/`MEMBER`로 바꾼다. env 로 지정된 관리자는 화면에서 해제할 수 없다(400)

## 비활성 계정
- `disabled_at`이 있으면 비활성
- 비밀번호 로그인(REST·OAuth 로그인 페이지)·Google 로그인: 403 `FORBIDDEN` 메시지 `"account disabled"` (비밀번호가 맞을 때만 이 응답, 틀리면 기존처럼 401)
- `/v1/auth/refresh`: 401 `UNAUTHENTICATED`
- 액세스 토큰(Bearer JWT): 인증 검증 단계에서 비활성이면 401. 서버는 사용자 상태를 최대 30초 캐시해도 된다(비활성·재활성화 시 해당 사용자 캐시 즉시 무효화)
- 비활성화하면 그 사용자의 리프레시 토큰과 AI 연동(OAuth) 토큰을 전부 폐기한다. 다시 활성화해도 되살리지 않는다

## `GET /v1/me` 응답 추가 필드 (기존 필드 유지)
```json
{ "id": "…", "email": "…", "displayName": "…", "role": "MEMBER", "consentsRequired": [],
  "loginKind": "PASSWORD", "username": "jaesung", "isAdmin": false, "mustChangePassword": false }
```
- `loginKind`: `PASSWORD` | `GOOGLE`. `username`: 비밀번호 계정만(그 외 null). `role`은 저장값 그대로(`isAdmin`이 실제 관리자 여부)
- 앱 DTO 는 새 필드가 없어도(구버전 서버) 기본값으로 읽어야 한다: loginKind 없으면 email 접미사로 판단, isAdmin=false, mustChangePassword=false

## 본인 계정 (Bearer 필요)

### `PATCH /v1/me`
```json
{ "displayName": "박재성" }
```
- 앞뒤 공백 제거 후 1~40자. 400 `VALIDATION_FAILED` field `displayName`
- 200 `Me`

### `POST /v1/me/password`
```json
{ "currentPassword": "…", "newPassword": "8~128자" }
```
- 비밀번호 계정만. Google 계정이면 400 `VALIDATION_FAILED` field `currentPassword` "account has no password"
- 현재 비밀번호 틀림: 400 `VALIDATION_FAILED` field `currentPassword` (401 아님 — 앱이 로그아웃으로 처리하지 않도록). 틀린 횟수는 로그인 잠금 횟수에 더하지 않는다
- 새 비밀번호 8~128자, 현재 비밀번호와 같으면 400 field `newPassword`
- 성공: 비밀번호 바꿈, `must_change_password=false`, 실패 횟수·잠금 초기화, **그 사용자의 리프레시 토큰을 전부 폐기**하고 새 토큰 발급 → 200 `AuthTokens`(`isNewUser:false`). 다른 기기는 다시 로그인해야 한다. AI 연동 토큰은 유지

## 관리자 API (`/v1/admin/*`, Bearer 필요, 관리자 아니면 403 `FORBIDDEN`)

### `AdminUser`
```json
{ "id": "…", "loginKind": "PASSWORD", "username": "minsu", "email": "minsu@password.local",
  "displayName": "민수", "isAdmin": false, "adminByEnv": false, "disabled": false,
  "mustChangePassword": true, "locked": false,
  "createdAt": "…", "lastLoginAt": "…|null" }
```
- `locked`: 로그인 5회 실패로 잠김(locked_until > 지금). `lastLoginAt`: 그 사용자 refresh_token 의 최신 created_at(없으면 null)

### `GET /v1/admin/users?query=&limit=200`
- `query`: 아이디·이메일·이름 부분 일치(대소문자 무시). 최신 가입 순. 200 `{ "items": [AdminUser] }`

### `POST /v1/admin/users`
```json
{ "username": "minsu", "displayName": "민수(선택)", "password": "선택" }
```
- 비밀번호 계정을 만든다(가입 코드 불필요, `PASSWORD_LOGIN_ENABLED`와 무관하게 생성은 됨). 아이디·비밀번호 규칙은 가입과 같다. 409 `CONFLICT` 이미 있는 아이디
- `password` 없으면 서버가 임시 비밀번호 생성(12자, 헷갈리는 글자 0OoIl1 제외 영문 대소문자+숫자)
- 만든 계정은 항상 `mustChangePassword=true`. 기본 설정 행도 만든다(가입과 같음)
- 201 `{ "user": AdminUser, "temporaryPassword": "…" }` (password 를 줬으면 그 값을 그대로 돌려준다)

### `PATCH /v1/admin/users/{id}`
```json
{ "displayName": "…", "username": "…", "disabled": true, "isAdmin": true }
```
- 키가 있는 것만 바꾼다. `username`은 비밀번호 계정만(아니면 400), 바꾸면 email 도 `<username>@password.local`. 중복은 409
- 자기 자신은 `disabled:true`·`isAdmin:false` 불가(400). env 관리자는 `isAdmin:false` 불가(400)
- 200 `AdminUser`. 404 없는 사용자

### `POST /v1/admin/users/{id}/password-reset`
```json
{ "password": "선택" }
```
- 비밀번호 계정만(아니면 400). 없으면 임시 비밀번호 생성. `mustChangePassword=true`, 실패 횟수·잠금 해제, 리프레시 토큰 전부 폐기
- 200 `{ "user": AdminUser, "temporaryPassword": "…" }`

### `DELETE /v1/admin/users/{id}`
- 그 사용자와 모든 데이터 삭제(`DELETE /v1/me`와 같은 순서). 자기 자신은 400. 204

## 앱·웹
- 설정 → **내 계정**: 아이디(또는 Google 이메일), 이름 변경, 비밀번호 변경(비밀번호 계정만), 관리자면 **계정 관리** 진입
- `mustChangePassword=true`면 로그인 직후 비밀번호 변경 화면을 띄우고 바꾸기 전에는 다른 화면으로 못 간다(로그아웃은 가능)
- 로그인 화면 "비밀번호를 잊었어요" → "관리자에게 초기화를 요청하세요. 받은 임시 비밀번호로 로그인하면 새 비밀번호를 정할 수 있어요."
- 계정 관리 화면(PC 기준): 검색, 표(아이디·이름·상태·마지막 로그인), 새 계정, 행 메뉴(정보 수정·비밀번호 초기화·비활성/활성·관리자 지정/해제·삭제). 임시 비밀번호는 한 번만 보여주고 복사 버튼
- 웹 왼쪽 메뉴와 앱 설정에 관리자만 "계정 관리"가 보인다
