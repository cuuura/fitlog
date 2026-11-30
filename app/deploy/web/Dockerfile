# fitlog 웹 앱 이미지 (nginx 정적 서빙). Flutter 는 여기서 빌드하지 않는다.
# GitHub Actions web.yml 이 `flutter build web` 결과(app/build/web)를 이 폴더의 web/ 로 복사한 뒤 빌드한다:
#   docker build -t fitlog-web app/deploy/web
FROM nginx:1.27-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
# /docker-entrypoint.d 의 *.sh 는 nginx 공식 이미지 엔트리포인트가 시작 때 실행한다
COPY 40-fitlog-env.sh /docker-entrypoint.d/40-fitlog-env.sh
RUN chmod +x /docker-entrypoint.d/40-fitlog-env.sh
COPY web/ /usr/share/nginx/html/

EXPOSE 80
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO /dev/null http://127.0.0.1/index.html || exit 1
