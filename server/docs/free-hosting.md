# 무료 테스트 서버 (Render)

Render 무료 플랜 웹 서비스를 Blueprint(`render.yaml`)로 띄운다. DB 는 Blueprint 에 넣지 않고 외부 PostgreSQL(Supabase 무료 등)을 `DATABASE_URL` 로 연결한다(Render 무료 DB 는 30일 만료). 운영용이 아니라 테스트용이다.

## 따라 하기

1. [render.com](https://render.com) 에 GitHub 계정으로 가입한다.
2. Dashboard → **New → Blueprint** → `cuuura/fitlog` 저장소를 연결·선택한다. `DATABASE_URL`(아래 "DB 만료 시 새 DB 연결"의 (가)에서 만든 Supabase Session pooler 주소 또는 다른 Postgres 주소)와 `PASSWORD_SIGNUP_CODE`(가입 코드, 본인만 아는 값)를 입력하고 **Apply**. 첫 빌드는 5~10분 걸린다.
3. 서비스 주소(`https://fitlog-server-xxxx.onrender.com`)에 `/health/ready` 를 붙여 열어 정상인지 확인한다.
4. GitHub Actions → **app** → **Run workflow**(main)에서 `api_base_url` 칸에 그 주소(끝 슬래시 없음)를 넣고 실행한다. 매번 넣기 싫으면 Settings → Secrets and variables → Actions → **Variables** 에 `API_BASE_URL` 로 저장해 두면 main 푸시 때도 그 주소로 빌드된다.
5. 끝나면 APK가 고정 링크 https://github.com/cuuura/fitlog/releases/download/test-build/fitlog-test.apk 로 올라간다(main 푸시 때마다 덮어씀). 폰에서 이 링크를 누르면 바로 받아 설치된다. 또는 `app-release` 아티팩트에서 APK를 받아 설치한다. 저장소의 고정 테스트 키(app/android/test-signing)로 서명돼 빌드가 바뀌어도 덮어 설치된다. Play 업로드는 못 한다.
6. 앱 로그인 화면에서 아이디로 가입(가입 코드 입력)한 뒤 사용한다.

로컬 빌드 대안:

```bash
cd app
flutter build apk --release --dart-define=API_BASE_URL=https://fitlog-server-xxxx.onrender.com
flutter run --dart-define=API_BASE_URL=https://fitlog-server-xxxx.onrender.com
```

`main` 에 푸시하면 Render 가 자동으로 재배포한다(`autoDeploy`). Render 는 서버를 직접 컴파일하지 않고 GitHub Actions 가 올린 이미지(ghcr.io/cuuura/fitlog-server:latest)를 받는다(server/Dockerfile). 푸시 직후 자동 배포는 이전 이미지를 받으므로, Render Settings > Deploy Hook 주소를 저장소 시크릿 `RENDER_DEPLOY_HOOK_URL` 로 넣어 두면 이미지 빌드 뒤 최신으로 다시 배포된다.

## 웹 앱

같은 Flutter 코드를 웹으로도 빌드해 Render 정적 사이트(`fitlog-web`)로 올릴 수 있다. 따라 하기: [web-hosting.md](web-hosting.md)

## 무료 플랜 제약

- 15분간 요청이 없으면 서비스가 잠들고, 다음 첫 요청에 약 1분 걸린다. 앱 첫 요청이 시간 초과되면 브라우저로 `/health/ready` 를 먼저 열어 깨운다.
  - 잠들지 않게: Render 에서는 서버가 10분마다 자기 공개 주소(`RENDER_EXTERNAL_URL`)의 `/health` 를 직접 호출해 외부 트래픽으로 보이게 한다(자동). 끄려면 `SELF_PING_ENABLED=false`, 주소·간격을 바꾸려면 `SELF_PING_URL` / `SELF_PING_INTERVAL_SEC`(초, 최소 60).
  - `.github/workflows/keep-awake.yml` 의 5분 스케줄은 실제로는 몇 시간에 한 번만 돌아 보조 수단일 뿐이다.
  - 이미 잠든 서버는 스스로 깨울 수 없으므로 UptimeRobot 무료 모니터(HTTP, 5분 간격, `/health/ready`)를 두 번째 안전장치로 함께 등록하길 권한다.
  - 무료 인스턴스 시간은 월 750시간이라 서비스 1개를 계속 켜 두면 월 720~744시간을 쓰므로 한도 안이다. 이 방식으로 무료 서비스를 둘 이상 켜 두면 750시간을 넘으니 하나만 쓴다.
- Render 무료 PostgreSQL 은 생성 30일 뒤 만료되고 14일 유예 후 삭제된다. 그 전에 아래 절차로 Supabase 등으로 옮기거나 Render 유료로 전환한다.
- 저장 공간은 1GB, 백업은 없다.

## DB 만료 시 새 DB 연결

Render 무료 DB 가 만료되기 전에 데이터를 그대로 Supabase(무료) 같은 다른 PostgreSQL 로 옮긴다. GitHub Actions 의 `db-migrate` 가 옛 DB 를 통째로 복사해 새 DB 에 넣고, 테이블별 행 수가 같은지까지 확인한다. 코드는 건드리지 않는다. (대안: Render 유료 DB 로 전환하면 옮길 필요가 없다.)

> 먼저 할 일: `render.yaml` 의 DB 정의를 지운 변경(DATABASE_URL 을 `sync: false` 로 바꿈)이 `main` 에 들어가 있어야 한다. 아래 "render.yaml 처리" 참고.

### (가) 새 DB 만들기: Supabase

1. [supabase.com](https://supabase.com) 에 가입하고 **New project** 를 만든다. Region 은 반드시 **특정 지역(Specific region)** 목록의 **Southeast Asia (Singapore) · `ap-southeast-1`** 을 고른다(서버 Render singapore 와 같은 곳). 일반 지역 "APAC"(표시 이름이 Southeast Asia (Singapore)라도)는 여유 있는 아시아 리전에 배정돼 서울 등으로 갈 수 있고, 그러면 서버↔DB 왕복이 약 70ms 로 늘어 화면이 멈춘다(2026-12-08 사고). 만든 뒤 Session pooler 주소에 `ap-southeast-1` 이 있는지 확인한다. 지역은 나중에 못 바꾼다.
2. **Database password** 를 정하고 안전한 곳(비밀번호 관리자)에 저장한다. 나중에 다시 볼 수 없다(재설정은 가능).
3. 프로젝트 화면 위쪽 **Connect** → Connection string → Method 에서 **Session pooler** 를 고르고 문자열을 복사한다.
   - 모양: `postgresql://postgres.<프로젝트ID>:[YOUR-PASSWORD]@aws-0-<지역>.pooler.supabase.com:5432/postgres`
   - `[YOUR-PASSWORD]` 부분(대괄호 포함)을 2번의 비밀번호로 바꾼다. 비밀번호에 `@ : / ? # %` 같은 문자가 있으면 `%40 %3A %2F %3F %23 %25` 로 바꿔 적는다(가능하면 특수문자 없는 비밀번호를 쓰면 편하다).
   - 반드시 **Session pooler(포트 5432)** 를 쓴다. Direct connection 은 IPv6 전용이라 GitHub 러너(IPv6 불가)가 접속하지 못한다. Transaction pooler(포트 6543)는 쓰지 않는다. Session pooler 는 서버가 쓰는 prepared statement 를 문제없이 지원하지만 Transaction pooler 는 지원하지 않는다.
4. 새 프로젝트의 `public` 스키마는 비어 있어야 한다(기본 상태). 테이블을 직접 만들지 않는다. 서버가 쓰는 스키마는 `public` 하나이고, Supabase 의 `auth`·`storage` 등은 건드리지 않는다.

### (나) 옛 DB 주소 복사

Render 대시보드 → **fitlog-db** → **Networking → Access Control** 에서 **Add source** 로 `0.0.0.0/0` 을 임시로 추가한다(render.yaml 이 `ipAllowList: []` 로 외부 접속을 막아 두었고, GitHub 러너 IP 는 매번 바뀐다. 이전이 끝나면 지운다). 그다음 **Connections** → **External Database URL** 을 복사한다(`postgresql://fitlog:...@dpg-....singapore-postgres.render.com/fitlog`, Internal 이 아니라 External).

### (다) GitHub 에 시크릿 등록

저장소 **Settings → Secrets and variables → Actions → New repository secret** 에서 두 개를 만든다.

| 이름 | 값 |
|---|---|
| `SOURCE_DATABASE_URL` | (나)의 External Database URL |
| `TARGET_DATABASE_URL` | (가)의 Session pooler 주소(비밀번호 넣은 것) |

### (라) 이전 실행

1. 데이터가 이전 도중 바뀌지 않게 Render 대시보드에서 **fitlog-server → Suspend** 로 서버를 잠시 멈춘다(권장).
2. GitHub **Actions → db-migrate → Run workflow** 에서 `confirm` 에 `MIGRATE` 를 입력하고 실행한다.
3. 초록색 성공이면 실행 요약(Summary)에 테이블별 행 수 표가 나오고 모두 `OK` 다. 실패하면 로그의 빨간 메시지를 읽는다. 새 DB 의 `public` 에 이미 테이블이 있으면 덮어쓰지 않고 멈춘다. 이전 시도가 중간에 실패해 남은 것이 있으면 Supabase 의 SQL Editor 에서 `drop schema public cascade; create schema public;` 로 비운 뒤 다시 실행한다(새 DB 라서 안전한 경우에만).
4. 이 실행은 옛 DB 를 읽기만 한다. 옛 DB 는 그대로 남는다.

### (마) 서버를 새 DB 로 전환

1. Render **fitlog-server → Environment** 에서 `DATABASE_URL` 을 (다)의 새 주소로 바꾸고, 끝에 `?sslmode=require` 를 붙인다. 서버는 `postgresql://`·점이 든 사용자 이름·퍼센트 인코딩 비밀번호를 그대로 읽는다. `sslmode` 를 안 붙여도 기본값(`prefer`)으로 암호화 접속을 시도해 대개 동작하지만, 붙이면 암호화가 보장된다. Supabase 연결 문자열에는 원래 없으니 직접 붙인다.
2. 저장하면 재배포된다(Suspend 했다면 **Resume** 후 재배포).
3. 브라우저에서 `https://<서비스 주소>/health/ready` 가 열리는지 확인한다(첫 응답은 1분쯤 걸릴 수 있다).
4. 앱에서 로그인해 기존 운동 기록이 그대로 보이는지, 기록을 하나 추가해 저장되는지 확인한다.

### (바) 정리

- 며칠 써 보고 문제없으면 Render **fitlog-db** 를 삭제한다. 삭제 전에 `render.yaml` 처리가 끝났는지 확인한다.
- Supabase 무료 프로젝트는 1주일 이상 접속이 없으면 일시 중지될 수 있다. 이 서버는 계속 접속하므로 보통 해당 없다.
- Supabase 는 `public` 스키마 테이블을 REST API(Data API)로도 노출할 수 있다. 서버는 DB 를 직접 쓰므로 필요 없다. Supabase 대시보드의 Data API 설정에서 `public` 노출을 끄거나 API 키를 외부에 공유하지 않는다.

### render.yaml 처리

`render.yaml` 에서 `databases:`(fitlog-db) 블록을 지우고 `DATABASE_URL` 을 `fromDatabase` 대신 `sync: false` 로 둔다(이미 반영됨). Render 문서([Blueprint 사양](https://render.com/docs/infrastructure-as-code)) 기준:

- Blueprint 에서 서비스·DB 정의를 지워도 실제 리소스는 삭제되지 않는다(Postgres read replica 만 예외).
- `sync: false` 변수는 서비스를 처음 만들 때만 값을 받고, 이미 있는 서비스에서는 Blueprint 가 값을 덮어쓰지 않는다. 지금 값(옛 DB 주소)은 그대로 유지된다.
- 반대로 `fromDatabase` 를 둔 채 대시보드에서 `DATABASE_URL` 을 바꾸면, 다음 Blueprint 동기화 때 옛 DB 주소로 되돌려질 수 있다. 또 DB 를 삭제한 뒤 정의가 남아 있으면 동기화 때 DB 가 다시 만들어진다.
- 이 변경이 `main` 에 들어가면(Auto Sync 가 켜진 기본값) Render 가 동기화하고 서비스를 한 번 재배포한다. 값은 그대로라 서버는 옛 DB 에 계속 연결된다. Blueprint 의 Auto Sync 가 꺼져 있으면 영향이 없다.
- 순서: ① 이 변경을 `main` 에 넣는다 → ② (가)~(마) 로 이전 → ③ fitlog-db 삭제. ①을 빼먹고 ③을 하면 동기화 때 DB 가 다시 생길 수 있다.
- 부작용: 이제 Blueprint 로 처음부터 새로 만들 때는 `DATABASE_URL` 입력을 요구한다(DB 가 자동으로 만들어지지 않는다). 위 (가)로 먼저 DB 를 준비한다.

### 나중에 개인 서버로 이전

같은 `db-migrate` 를 그대로 쓴다. `SOURCE_DATABASE_URL` 에 현재 DB(Supabase Session pooler 주소), `TARGET_DATABASE_URL` 에 개인 서버 Postgres 주소(15~17, GitHub 러너에서 접속 가능한 공개 주소·포트, 비어 있는 DB)를 넣고 같은 방식으로 실행한다.

## 선택 설정

- 관리자: 서비스 Environment 에 `ADMIN_USERNAMES`(관리자로 쓸 아이디, 쉼표 구분)를 넣는다. 그 아이디로 가입하면 설정 → 계정 관리에서 계정 생성·비밀번호 초기화·비활성화·삭제를 할 수 있다.
- Google 로그인: `GOOGLE_WEB_CLIENT_ID`(필수)·`GOOGLE_WEB_CLIENT_SECRET`(MCP용). `GOOGLE_CLIENT_IDS` 는 선택 — 자세한 건 server/docs/google-login.md
- MCP 연결: [mcp-connect.md](mcp-connect.md#테스트-서버아이디비밀번호로-연결) (아이디·비밀번호 계정으로도 연결된다). `PUBLIC_BASE_URL` 은 Render 주소(`RENDER_EXTERNAL_URL`)가 자동으로 쓰인다.

## 출시 전

테스트용 아이디·비밀번호 로그인은 출시 전에 `PASSWORD_LOGIN_ENABLED` 를 꺼야 한다.

배포된 버전 확인: `GET /health/version` 은 이미지를 빌드한 커밋 SHA 를 돌려준다. keep-awake 워크플로 로그에도 찍힌다. main 최신 커밋과 다르면 Render 가 이전 이미지를 받은 것이니, 이미지 빌드(server-image)가 끝난 뒤 Render 에서 Manual Deploy 를 하거나 RENDER_DEPLOY_HOOK_URL 시크릿을 넣어 둔다.
