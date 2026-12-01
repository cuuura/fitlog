# Google 로그인 붙이기 (사용자 작업 안내)

코드는 이미 준비돼 있다. 아래 Google Cloud 작업을 하고 **Render 환경변수 2개**만 넣으면, 이미 설치된 APK와 웹이 다시 빌드 없이 Google 로그인을 쓴다.
(앱·웹은 서버 `GET /v1/auth/methods` 의 `google`·`googleClientId` 를 보고 Google 버튼을 켠다. 서버에 값이 없으면 지금처럼 아이디·비밀번호만 보인다.)

## 한눈에 보기

| 만들 것 (Google Cloud) | 넣을 값 | 넣는 곳 |
|---|---|---|
| OAuth 동의 화면 | 앱 이름·지원 이메일·테스트 사용자 | Google Cloud 안에서 끝 |
| **웹 애플리케이션** OAuth 클라이언트 | 클라이언트 ID | Render `fitlog-server` → Environment → `GOOGLE_WEB_CLIENT_ID` (필수) |
| 〃 | 클라이언트 보안 비밀 | Render → `GOOGLE_WEB_CLIENT_SECRET` (AI 연결(MCP) 로그인용) |
| **Android** OAuth 클라이언트 | 패키지명 + SHA-1 | Google Cloud 안에서 끝 (앱·서버에 넣을 값 없음) |
| (선택) | 웹 클라이언트 ID | GitHub 저장소 Settings → Secrets and variables → Actions → **Variables** → `GOOGLE_WEB_CLIENT_ID` |

GitHub 변수는 없어도 동작한다(앱·웹이 서버에서 ID를 받는다). 넣어 두면 서버가 옛 버전일 때도 빌드에 들어간 값으로 동작하는 예비용이다.
`GOOGLE_CLIENT_IDS`(서버)는 이제 선택이다. 서버가 `GOOGLE_WEB_CLIENT_ID` 를 토큰 검증 대상(audience)에 자동으로 넣는다.

## 1. 프로젝트 만들기

1. https://console.cloud.google.com/ → 상단 프로젝트 선택 → **새 프로젝트** (예: `fitlog`). 이미 Play Integrity 등에 쓰는 프로젝트가 있으면 그걸 쓴다.

## 2. OAuth 동의 화면 (Google 인증 플랫폼)

1. 왼쪽 메뉴 **API 및 서비스 → OAuth 동의 화면** (새 화면에선 **Google 인증 플랫폼 → 브랜딩/대상/데이터 액세스**)
2. **앱 이름**: 사용자에게 보일 이름(예: 핏로그. 이름 확정 전이면 임시로), **사용자 지원 이메일**: 본인 Gmail
3. **대상(사용자 유형)**: **외부**
4. **개발자 연락처 이메일**: 본인 Gmail
5. **데이터 액세스(범위)**: 추가할 것 없음. 기본 `openid`·`email`·`profile` 만 쓴다(민감 범위 아님 → Google 심사 불필요)
6. **테스트 사용자**: 게시 상태가 "테스트"인 동안은 여기 적은 계정만 로그인된다(최대 100명). 본인 Gmail 추가
7. 나중에 다른 사람도 쓰게 할 때: **대상 → 앱 게시(프로덕션으로 푸시)**. 기본 범위만 쓰므로 별도 심사 없이 바로 된다(로고를 올리면 브랜드 확인이 붙을 수 있어 로고는 나중에)

## 3. 웹 애플리케이션 클라이언트 (서버·웹·안드로이드 공통 ID)

1. **API 및 서비스 → 사용자 인증 정보 → 사용자 인증 정보 만들기 → OAuth 클라이언트 ID** (새 화면: **Google 인증 플랫폼 → 클라이언트 → 클라이언트 만들기**)
2. 애플리케이션 유형 **웹 애플리케이션**, 이름 예: `fitlog-web`
3. **승인된 자바스크립트 원본** (웹 로그인 버튼이 뜨는 주소, 끝에 `/` 없이):
   - `https://fitlog-server-3wnw.onrender.com`
   - (PC에서 `flutter run -d chrome --web-port 5000` 으로 개발할 때) `http://localhost:5000`
   - (나중에 개인 서버로 옮기면) 그 주소도 추가
4. **승인된 리디렉션 URI** (AI 연결(MCP) 로그인 창용):
   - `https://fitlog-server-3wnw.onrender.com/oauth/google/callback`
5. 만들기 → 나오는 **클라이언트 ID**(`…apps.googleusercontent.com`)와 **클라이언트 보안 비밀**을 복사

이 웹 클라이언트 ID 하나가 세 군데에 쓰인다: 서버의 토큰 검증 대상, 웹 Google 버튼, 안드로이드의 `serverClientId`(안드로이드 앱도 ID 토큰을 **웹 클라이언트 ID 대상으로** 받아 서버로 보낸다).

## 4. Android 클라이언트 (앱이 Google 로그인 창을 띄울 수 있게)

1. 같은 화면에서 **OAuth 클라이언트 ID** 하나 더 → 유형 **Android**, 이름 예: `fitlog-android-test`
2. **패키지 이름**: `com.fitlog.fitlog`
3. **SHA-1 인증서 디지털 지문**: 지금 GitHub 릴리스의 테스트 APK(`fitlog-test.apk`)는 저장소에 있는 고정 테스트 키로 서명되어 있고, 그 SHA-1 은
   ```
   AE:38:AD:AD:FD:4E:4A:16:E9:BB:22:9D:DF:8D:B7:15:1E:D6:35:39
   ```
   (확인: 최근 테스트 빌드 릴리스 노트의 서명 SHA-256 `88e779e5…dd56` 이 이 키와 같다. app 워크플로 로그의 "Show APK signature" 단계에도 SHA-1 이 찍힌다.)
4. 만들기. 앱·서버에 넣을 값은 없다(Android 클라이언트 ID는 어디에도 입력하지 않는다. Google 이 패키지명+서명으로 앱을 알아본다)

SHA-1 이 더 필요한 경우(각각 Android 클라이언트를 하나씩 더 만들거나 같은 패키지명으로 추가):
- PC에서 `flutter run` 으로 직접 설치하는 디버그 빌드: `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android` 의 SHA1
- 나중에 GitHub 시크릿 `ANDROID_KEYSTORE_BASE64` 등 릴리스 키를 넣으면 그 키의 SHA-1 (워크플로 로그에 찍힘)
- Play 스토어 출시 때: Play Console → 앱 무결성 → **앱 서명 키 인증서의 SHA-1** (업로드 키와 다르다). app/store/release-checklist.md 1절
- 출시 전 패키지명(`com.fitlog.fitlog`)을 바꾸면 Android 클라이언트도 새 패키지명으로 다시 만든다

## 5. 값 넣기

**Render** (https://dashboard.render.com → `fitlog-server` → Environment → Add):
- `GOOGLE_WEB_CLIENT_ID` = 3단계 클라이언트 ID
- `GOOGLE_WEB_CLIENT_SECRET` = 3단계 보안 비밀
- 저장하면 재배포된다. `PASSWORD_LOGIN_ENABLED=true` 는 그대로 두면 Google 과 아이디 로그인이 함께 보인다(출시 전에 끌 것)

**Portainer(개인 서버)로 옮길 때**: 스택 환경변수에 같은 두 값 + `PUBLIC_BASE_URL`. 웹 클라이언트의 자바스크립트 원본·리디렉션 URI 에 새 주소 추가.

**GitHub 변수(선택)**: `GOOGLE_WEB_CLIENT_ID` 하나. 안드로이드 빌드의 `GOOGLE_SERVER_CLIENT_ID` 가 비어 있으면 이 값을 쓴다.

## 6. 확인

1. https://fitlog-server-3wnw.onrender.com/v1/auth/methods 열기 → `"google":true` 와 `"googleClientId":"…apps.googleusercontent.com"` 가 보이면 서버 설정 끝
2. 웹: https://fitlog-server-3wnw.onrender.com 로그인 화면에 Google 버튼 → 로그인
3. 폰: 테스트 APK 로그인 화면에 Google 로그인 버튼 → 계정 선택 → 로그인
4. AI 연결(MCP): 연결 창에서 "Google로 계속하기"

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| 로그인 화면에 Google 버튼이 없음 | 1번 확인 주소에서 `google:true` 인지, Render 재배포가 끝났는지 |
| 웹 버튼 누르면 `origin_mismatch` / 버튼이 안 그려짐 | 웹 클라이언트의 **승인된 자바스크립트 원본**에 지금 주소가 정확히(https, 끝 `/` 없음) 있는지. 반영에 몇 분 걸림 |
| 안드로이드에서 계정 고른 뒤 실패(`[16]`·`DEVELOPER_ERROR`·"No credentials") | Android 클라이언트의 패키지명·SHA-1 이 설치한 APK 와 맞는지. 테스트 사용자에 그 계정이 있는지 |
| "로그인 실패"(서버 401) | `GOOGLE_WEB_CLIENT_ID` 가 **웹** 클라이언트 값인지(Android 클라이언트 ID 아님) |
| `access_denied` / "앱이 테스트 중" | 동의 화면 테스트 사용자에 계정 추가, 또는 앱 게시 |
| MCP 창에서 `redirect_uri_mismatch` | 리디렉션 URI 가 `<서버 주소>/oauth/google/callback` 과 정확히 같은지 |

참고: 같은 사람이 아이디·비밀번호 계정과 Google 계정으로 각각 로그인하면 **서로 다른 계정**이다(기록이 합쳐지지 않는다).
