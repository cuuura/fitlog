# fitlog

헬스 프로그램 기록 앱 모노레포.

- `contracts/` 버전별 서버·앱 공유 계약(API, DB, 동기화, 공통 규칙)
- `server/` Kotlin(Ktor) + PostgreSQL 서버
- `app/` Flutter 앱

무료 테스트 서버 배포(Render): [server/docs/free-hosting.md](server/docs/free-hosting.md)

테스트 계정 관리(관리자 지정 `ADMIN_USERNAMES`, 임시 비밀번호 초기화·비활성화): [contracts/v1.5/account-admin.md](contracts/v1.5/account-admin.md)
