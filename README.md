# 웹 정적 파일

- `env.js`: 실행 시점 설정. `window.FITLOG_API_BASE_URL`이 비어 있지 않으면 앱이 그 주소를 API로 쓴다(비어 있으면 빌드 때의 `API_BASE_URL`). 배포 이미지가 컨테이너 시작 때 덮어쓴다.
- `sqlite3.wasm`: sqlite3 Dart 패키지 3.9.2(pubspec.lock) 릴리스 자산.
  https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.2/sqlite3.wasm
- `drift_worker.js`: drift 2.35.4(pubspec.lock) 릴리스 자산.
  https://github.com/simolus3/drift/releases/download/drift-2.35.4/drift_worker.js

drift/sqlite3 버전을 올리면 두 파일도 같은 버전으로 다시 받는다.

Google 로그인(웹)은 `--dart-define=GOOGLE_WEB_CLIENT_ID=...`가 있을 때만 보인다.
