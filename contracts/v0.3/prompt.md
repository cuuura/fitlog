# "AI에게 줄 프롬프트 복사" 문구 (B1)

앱은 아래 문구에 `{SCHEMA_URL}`(= `<API>/v1/public/schema/import.json`), `{PROGRAM_SCHEMA_URL}`, `{TODAY}`, `{TZ}`, `{UNIT}`을 채워 복사한다. 사용자는 원하는 내용을 이어서 적는다.

원문은 `server/src/main/resources/prompts/import-ko.txt`로 옮겼다(2026-12-02, `contracts/v1.2/ai-program-prompt.md`). 앱은 `GET /v1/ai/import-prompt`로 받아 복사하고, 실패하면 `import_prompt.dart`의 옛 문구로 복사한다. 문구를 고칠 땐 리소스 파일만 고친다.

MCP로 연결된 AI에는 이 문구가 필요 없다(서버 `instructions`와 도구 설명이 같은 내용을 담는다).
