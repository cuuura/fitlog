#!/bin/sh
# 컨테이너 시작 때 API_BASE_URL 환경 변수가 있으면 env.js 를 덮어써서 같은 이미지를 어느 서버에든 쓰게 한다.
# 없으면 이미지에 들어 있는 env.js(빌드 때 값)를 그대로 둔다.
# 테스트용으로 HTML_DIR 로 출력 폴더를 바꿀 수 있다.
set -eu

HTML_DIR="${HTML_DIR:-/usr/share/nginx/html}"

if [ -z "${API_BASE_URL:-}" ]; then
  echo "fitlog-env: API_BASE_URL 이 없어 env.js 를 그대로 둡니다"
  exit 0
fi

# JS 문자열 리터럴로 안전하게: 줄바꿈 제거, 백슬래시·큰따옴표 이스케이프, '<' 는 < (</script> 방지)
escaped=$(printf '%s' "$API_BASE_URL" | tr -d '\r\n' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/</\\u003c/g')

printf 'window.FITLOG_API_BASE_URL = "%s";\n' "$escaped" > "$HTML_DIR/env.js"
echo "fitlog-env: env.js 를 API_BASE_URL 로 작성했습니다"
