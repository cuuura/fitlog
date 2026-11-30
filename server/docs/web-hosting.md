# 웹 앱 호스팅

같은 Flutter 코드를 웹으로도 빌드해 쓴다. 지금은 Render 정적 사이트(`fitlog-web`)로 Render 테스트 서버 옆에 두고, 나중에 개인 서버(Portainer)로 옮긴다.

구성은 이렇다.

- **빌드는 GitHub Actions 가 한다**(`.github/workflows/web.yml`). Render 는 Flutter 를 빌드하지 않는다(느리고 무료 빌드 시간이 아깝다).
- 빌드 결과는 두 곳에 올라간다.
  - 고아 브랜치 `web-dist`(커밋 1개, 매번 강제 푸시): Render 정적 사이트가 이 브랜치를 그대로 서빙한다.
  - Docker 이미지 `ghcr.io/cuuura/fitlog-web`(`latest`, 짧은 커밋 SHA 태그): Portainer 스택의 `web` 서비스가 쓴다(nginx).
- 웹 앱이 호출하는 서버(`/v1/**`)는 브라우저 CORS 허용이 필요하다. 서버 환경 변수 `WEB_ALLOWED_ORIGINS` 에 웹 앱 주소를 넣는다.

## 1. Render 에서 띄우기

1. Render Dashboard → 기존 Blueprint → **Sync**(또는 Manual sync). `fitlog-web`(Static Site)이 새로 만들어진다. 빌드 명령은 `echo prebuilt` 뿐이라 바로 끝난다.
2. GitHub Actions → **web** 워크플로가 처음 한 번 돌아야 `web-dist` 브랜치가 생기고 사이트에 내용이 채워진다. main 에 `app/**` 변경이 푸시되면 자동 실행되고, 바로 보려면 Actions → **web** → **Run workflow**(main). 끝나면 Render 가 `web-dist` 푸시를 감지해 자동 배포한다.
3. `fitlog-web` 서비스 주소(예: `https://fitlog-web.onrender.com`, 이름이 겹치면 뒤에 문자가 붙는다)를 열어 앱이 뜨는지 본다.
4. **서버 CORS 확인**: `fitlog-server` → Environment 의 `WEB_ALLOWED_ORIGINS` 에 웹 앱 주소를 넣고 저장한다(Blueprint 의 `fromService host` 는 내부 호스트명이라 공개 URL 로 쓸 수 없어 직접 입력한다).
   - 쉼표로 여러 개: `https://fitlog-web.onrender.com,https://app.example.com`. 스킴을 생략하면 `https://` 로 본다. 비우면 웹 CORS 는 꺼진다.
   - 주소는 `Origin` 과 정확히 같아야 한다(스킴·호스트·포트, 끝 슬래시 없음).
   - 확인: 웹 앱에서 로그인 요청이 CORS 오류 없이 나가는지(브라우저 개발자 도구 Network). 터미널로는
     `curl -i -X OPTIONS https://fitlog-server-xxxx.onrender.com/v1/auth/google -H 'Origin: https://fitlog-web.onrender.com' -H 'Access-Control-Request-Method: POST'` 가 204 와 `Access-Control-Allow-Origin` 을 돌려주면 정상이다.
5. 웹 빌드가 보는 서버 주소는 저장소 Variables 의 `WEB_API_BASE_URL` → `API_BASE_URL` → 기본값(Render 테스트 서버) 순이다. 바꾸면 **web** 을 다시 실행한다.
6. 무료 정적 사이트는 첫 응답이 느리지 않지만 서버(`fitlog-server`)는 15분 유휴 후 잠든다. 자세한 내용은 [free-hosting.md](free-hosting.md).

## 2. Google 웹 로그인

웹에서 Google 로그인을 쓰려면 웹용 OAuth 클라이언트가 따로 필요하다. 이 설정 전에는 웹에서 **아이디/비밀번호 로그인만** 된다(테스트 서버의 `PASSWORD_LOGIN_ENABLED=true`).

1. Google Cloud Console → **API 및 서비스 → 사용자 인증 정보 → 사용자 인증 정보 만들기 → OAuth 클라이언트 ID**.
2. 애플리케이션 유형 **웹 애플리케이션**. **승인된 자바스크립트 원본**에 웹 앱 주소를 넣는다(예: `https://fitlog-web.onrender.com`, 나중에 개인 서버 주소도 추가). 리디렉션 URI 는 필요 없다.
3. 만들어진 클라이언트 ID 를 두 곳에 넣는다.
   - 서버 환경 변수 `GOOGLE_CLIENT_IDS`(쉼표 구분)에 **추가**한다. 기존 Android 클라이언트 ID 는 지우지 않는다.
     예: `android-id.apps.googleusercontent.com,web-id.apps.googleusercontent.com`
   - 저장소 Actions 변수 `GOOGLE_WEB_CLIENT_ID`(Settings → Secrets and variables → Actions → Variables).
4. Actions → **web** 을 다시 실행해 클라이언트 ID 가 든 웹 빌드를 올린다. (MCP 로그인용 `GOOGLE_WEB_CLIENT_ID` 서버 변수와는 별개다. 같은 클라이언트를 써도 되지만 위 승인된 자바스크립트 원본을 추가해야 한다.)

## 3. 개인 서버(Portainer)로 옮기기

서버 스택(`server/deploy/portainer/docker-compose.yml`)에 `web` 서비스가 들어 있다. 절차는 [ops.md](ops.md) 의 Portainer 절을 따른다.

1. Portainer 스택 환경 변수에 추가한다(예시는 `server/deploy/portainer/stack.env.example`).
   - `WEB_API_BASE_URL`: 브라우저가 호출할 서버 외부 주소(예: `https://fit.example.com`). 컨테이너 시작 때 `env.js` 로 주입되어 이미지를 다시 빌드하지 않아도 된다. 비우면 빌드 때 값(Render 테스트 서버)을 쓴다.
   - `WEB_ALLOWED_ORIGINS`: 서버가 CORS 를 허용할 웹 앱 주소(예: `https://app.example.com`).
   - `WEB_PORT`(기본 8081), `WEB_BIND_ADDR`(기본 `0.0.0.0`, 리버스 프록시만 쓰면 `127.0.0.1`), `FITLOG_WEB_IMAGE`(기본 `ghcr.io/cuuura/fitlog-web`).
2. 스택 → **Pull and redeploy**(Re-pull image 켜기). `web` 이 `ghcr.io/cuuura/fitlog-web:latest` 를 받아 8081 포트로 뜬다. 롤백은 `FITLOG_IMAGE_TAG` 를 이전 짧은 SHA 로 지정한다(서버·백업 이미지와 같은 변수를 쓰므로 태그가 모두 존재해야 한다).
3. 리버스 프록시(nginx·Traefik·NPM 등)에서 웹 앱 도메인을 `web` 컨테이너 포트로 연결하고 HTTPS 를 붙인다. ghcr 패키지 `fitlog-web` 이 비공개면 Portainer 에 레지스트리 인증을 등록하거나 패키지를 공개로 바꾼다.
4. Google 웹 로그인을 쓰면 2번 절의 **승인된 자바스크립트 원본**에 새 주소를 추가한다.
5. 옮긴 뒤 Render 의 `fitlog-web` 은 지워도 된다(Blueprint 에서 서비스를 삭제).

`web` 이미지의 정적 파일은 진입 파일(`index.html`, `env.js`, `flutter_bootstrap.js`, `flutter_service_worker.js`, `version.json`, `manifest.json`)에 `no-cache`, 해시가 붙은 파일에는 장기 캐시를 준다. SPA 라 없는 경로는 `index.html` 로 돌려준다(`app/deploy/web/nginx.conf`).

## Render 테스트 서버: 서버가 웹도 같이 서빙 (2026-11-30 결정, 현재 방식)

따로 정적 사이트를 만들지 않는다. `server/Dockerfile`(Render 전용)이 공개 저장소의 `web-dist` 브랜치를 받아 `/app/web` 에 넣고
`WEB_STATIC_DIR=/app/web` 으로 켠다. 서버(ops/WebStatic.kt)가 `/` 와 앱 화면 주소는 index.html, 파일은 그대로 주고,
`/env.js` 는 `window.location.origin` 을 API 주소로 돌려준다(같은 출처라 CORS 설정 불필요). `/v1`·`/mcp`·`/oauth`·`/.well-known`·`/health` 등은 그대로.

- 웹 주소 = 서버 주소(https://fitlog-server-3wnw.onrender.com)
- 새 웹 반영: web.yml 이 web-dist 를 올린 뒤 `RENDER_DEPLOY_HOOK_URL` 시크릿이 있으면 Render 를 다시 배포한다. 없으면 다음 서버 배포 때 반영
- 서버가 잠들어 있으면 웹 첫 화면도 콜드스타트(약 1분)만큼 늦다
- 위의 정적 사이트 방식(fitlog-web)과 nginx 이미지는 개인 서버(Portainer) 이관 때 그대로 쓸 수 있다. Portainer 에서도 서버 컨테이너에 WEB_STATIC_DIR 를 주는 방식으로 합칠 수 있다
- 주의: `RENDER_DEPLOY_HOOK_URL` 시크릿이 없으면, 서버 코드나 웹을 바꾼 푸시 직후 Render 는 이전 이미지·이전 web-dist 로 배포된다. 이미지(server-image)와 web-dist(web) 워크플로가 끝난 뒤 커밋을 하나 더 푸시하면 최신으로 배포된다
