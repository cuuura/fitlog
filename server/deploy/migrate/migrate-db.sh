#!/usr/bin/env bash
# 옛 PostgreSQL(원본)의 fitlog 스키마를 새 PostgreSQL(대상)로 옮긴다. GitHub Actions(db-migrate.yml)와 로컬 검증에서 같이 쓴다.
#
# 환경 변수
#   SOURCE_DATABASE_URL  원본 접속 주소(postgres://user:pw@host[:port]/db[?query])
#   TARGET_DATABASE_URL  대상 접속 주소. 우리 스키마에 테이블이 이미 있으면 덮어쓰지 않고 실패한다
#   DB_SCHEMA            옮길 스키마(기본 public. Flyway 가 쓰는 스키마와 같아야 한다)
#   PG_DOCKER_IMAGE      있으면 pg_dump/psql 을 이 도커 이미지로 실행(예: postgres:17). 없으면 PATH 의 클라이언트를 쓴다.
#                        pg_dump 는 원본 서버 버전 이상이어야 한다(옛 DB 는 PG16 이라 17 권장)
#   WORK_DIR             덤프 파일을 둘 폴더(기본: 임시 폴더, 끝나면 지운다)
#   SKIP_MASK=1          ::add-mask:: 출력을 끈다(로컬 실행용)
#
# 동작: 검사 → pg_dump(plain SQL, --no-owner --no-privileges, 우리 스키마만) → 새 버전 전용 줄 제거 →
#       psql --single-transaction ON_ERROR_STOP=1 로 복원 → 테이블·시퀀스 비교(다르면 실패).
# URL·비밀번호는 환경 변수로만 넘기고 명령줄·로그에 찍지 않는다.
set -euo pipefail

SCHEMA="${DB_SCHEMA:-public}"
IMAGE="${PG_DOCKER_IMAGE:-}"

fail() { echo "::error::$*" >&2; exit 1; }

# 값 앞뒤 공백·줄바꿈 제거(시크릿에 개행이 섞여 들어오는 경우 방지)
SOURCE_DATABASE_URL="$(printf '%s' "${SOURCE_DATABASE_URL:-}" | tr -d '[:space:]')"
TARGET_DATABASE_URL="$(printf '%s' "${TARGET_DATABASE_URL:-}" | tr -d '[:space:]')"
export SOURCE_DATABASE_URL TARGET_DATABASE_URL

[ -n "$SOURCE_DATABASE_URL" ] || fail "저장소 시크릿 SOURCE_DATABASE_URL 이 비어 있습니다. Settings > Secrets and variables > Actions 에 옛 DB(Render)의 External Database URL 을 등록하세요."
[ -n "$TARGET_DATABASE_URL" ] || fail "저장소 시크릿 TARGET_DATABASE_URL 이 비어 있습니다. Settings > Secrets and variables > Actions 에 새 DB(Supabase Session pooler 등)의 연결 문자열을 등록하세요."
[[ "$SCHEMA" =~ ^[a-z_][a-z0-9_]*$ ]] || fail "DB_SCHEMA 형식이 올바르지 않습니다."

# 마스킹: 전체 URL 과 비밀번호(퍼센트 인코딩 원문·해석본)를 로그에서 가린다. 시크릿은 GitHub 이 이미 가리지만 부분 문자열까지 가린다
mask() { [ -n "${1:-}" ] && [ -z "${SKIP_MASK:-}" ] && echo "::add-mask::$1" || true; }
pw_of() { # postgres://user:pw@host/... 에서 pw 추출(@ 는 %40 으로 인코딩돼 있으므로 마지막 @ 앞까지가 userinfo)
  local rest="${1#*://}"; rest="${rest%%[/?#]*}"
  [[ "$rest" == *@* ]] || return 0
  local ui="${rest%@*}"; [[ "$ui" == *:* ]] || return 0
  printf '%s' "${ui#*:}"
}
for u in "$SOURCE_DATABASE_URL" "$TARGET_DATABASE_URL"; do
  mask "$u"
  pw="$(pw_of "$u")"
  mask "$pw"
  mask "$(printf '%b' "${pw//%/\\x}")"   # 퍼센트 해석본(대부분의 경우 충분)
done

case "$SOURCE_DATABASE_URL" in postgres://*|postgresql://*) ;; *) fail "SOURCE_DATABASE_URL 은 postgres:// 또는 postgresql:// 로 시작해야 합니다." ;; esac
case "$TARGET_DATABASE_URL" in postgres://*|postgresql://*) ;; *) fail "TARGET_DATABASE_URL 은 postgres:// 또는 postgresql:// 로 시작해야 합니다." ;; esac
[ "$SOURCE_DATABASE_URL" != "$TARGET_DATABASE_URL" ] || fail "SOURCE_DATABASE_URL 과 TARGET_DATABASE_URL 이 같습니다."

WORK="${WORK_DIR:-$(mktemp -d)}"
mkdir -p "$WORK"
if [ -z "${WORK_DIR:-}" ]; then trap 'rm -rf "$WORK"' EXIT; fi
chmod 700 "$WORK"

# 클라이언트 실행: 인자 하나(bash 스크립트 문자열)를 도커 또는 로컬에서 실행. URL 은 환경 변수로만 전달
pgrun() {
  if [ -n "$IMAGE" ]; then
    docker run --rm -i --network host --user "$(id -u):$(id -g)" -e HOME=/tmp \
      -e SOURCE_DATABASE_URL -e TARGET_DATABASE_URL -e SCHEMA="$SCHEMA" -e PGCONNECT_TIMEOUT=30 \
      -v "$WORK:/work" "$IMAGE" bash -euo pipefail -c "$1"
  else
    ( cd "$WORK" && SCHEMA="$SCHEMA" PGCONNECT_TIMEOUT=30 bash -euo pipefail -c "${1//\/work/$WORK}" )
  fi
}
q() { # q SOURCE|TARGET "SQL"  -> 값만 출력. SQL 은 환경 변수(QSQL)로 넘긴다
  local which="$1" sql="$2"
  if [ -n "$IMAGE" ]; then
    docker run --rm --network host --user "$(id -u):$(id -g)" -e HOME=/tmp -e PGCONNECT_TIMEOUT=30 \
      -e SOURCE_DATABASE_URL -e TARGET_DATABASE_URL -e QSQL="$sql" "$IMAGE" \
      bash -c "psql -X -qAt -v ON_ERROR_STOP=1 \"\$${which}_DATABASE_URL\" -c \"\$QSQL\""
  else
    QSQL="$sql" PGCONNECT_TIMEOUT=30 bash -c "psql -X -qAt -v ON_ERROR_STOP=1 \"\$${which}_DATABASE_URL\" -c \"\$QSQL\""
  fi
}

echo "== 1. 접속·버전 확인 =="
SRC_VER="$(q SOURCE "show server_version")" || fail "원본 DB 에 접속하지 못했습니다. SOURCE_DATABASE_URL(External Database URL)을 확인하세요."
TGT_VER="$(q TARGET "show server_version")" || fail "대상 DB 에 접속하지 못했습니다. TARGET_DATABASE_URL 을 확인하세요. Supabase 는 GitHub 러너가 IPv6 를 못 쓰므로 Direct connection 이 아닌 Session pooler(포트 5432) 주소여야 합니다."
echo "원본 서버: PostgreSQL $SRC_VER / 대상 서버: PostgreSQL $TGT_VER"
CLIENT_VER="$(pgrun 'pg_dump --version' | tr -d '\r')"
echo "클라이언트: $CLIENT_VER"
src_major="${SRC_VER%%.*}"; tgt_major="${TGT_VER%%.*}"
cli_major="$(echo "$CLIENT_VER" | grep -oE '[0-9]+' | head -1)"
[ "$cli_major" -ge "$src_major" ] || fail "pg_dump 버전($cli_major)이 원본 서버($src_major)보다 낮습니다. PG_DOCKER_IMAGE 를 올리세요."
[ "$cli_major" -ge "$tgt_major" ] || fail "클라이언트 버전($cli_major)이 대상 서버($tgt_major)보다 낮습니다. PG_DOCKER_IMAGE 를 올리세요."

echo "== 2. 사전 검사 =="
HIST="$(q SOURCE "select to_regclass('${SCHEMA}.flyway_schema_history') is not null")"
[ "$HIST" = "t" ] || fail "원본 DB 의 '${SCHEMA}' 스키마에 flyway_schema_history 가 없습니다. 올바른 원본이 맞나요?"
SRC_TABLES="$(q SOURCE "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='${SCHEMA}' and c.relkind in ('r','p')")"
[ "$SRC_TABLES" -gt 0 ] || fail "원본 DB 의 '${SCHEMA}' 스키마에 테이블이 없습니다."
# 대상에 우리 스키마의 객체(테이블·뷰·시퀀스 등)가 하나라도 있으면 덮어쓰지 않고 중단
TGT_OBJS="$(q TARGET "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='${SCHEMA}' and c.relkind in ('r','p','v','m','S','f')")"
[ "$TGT_OBJS" = "0" ] || fail "대상 DB 의 '${SCHEMA}' 스키마에 이미 객체(테이블 등) ${TGT_OBJS}개가 있어 중단합니다. 덮어쓰지 않습니다. 비어 있는 새 DB 를 쓰거나, 의도한 DB 인지 TARGET_DATABASE_URL 을 확인하세요."
echo "원본 테이블 ${SRC_TABLES}개, 대상 '${SCHEMA}' 스키마는 비어 있음. 진행합니다."

echo "== 3. 덤프(원본) =="
# 우리 스키마만(Supabase 의 auth·storage 등 제외). 소유자·권한·주석·테이블스페이스 제외
pgrun 'pg_dump "$SOURCE_DATABASE_URL" --format=plain --schema="$SCHEMA" --no-owner --no-privileges --no-comments --no-tablespaces --no-publications --no-subscriptions --file=/work/raw.sql'
# 더 새 pg_dump 가 넣는 줄을 걸러 낸다: PG17 의 SET transaction_timeout(PG16 이하 서버는 모르는 파라미터),
# 최신 마이너의 \restrict/\unrestrict(psql 이 같은 이미지라 보통 처리하지만 구버전 psql 에서는 오류), 기본 스키마 생성 줄.
# 확장(CREATE EXTENSION)은 우리 마이그레이션에 없고 --schema 덤프에는 포함되지 않는다.
grep -vE '^(SET transaction_timeout = |\\restrict |\\unrestrict |CREATE SCHEMA public;$)' "$WORK/raw.sql" > "$WORK/dump.sql"
rm -f "$WORK/raw.sql"
echo "덤프 크기: $(wc -c < "$WORK/dump.sql") 바이트"

echo "== 4. 복원(대상, 단일 트랜잭션) =="
pgrun 'psql -X -q -v ON_ERROR_STOP=1 --single-transaction "$TARGET_DATABASE_URL" -f /work/dump.sql' > "$WORK/restore.log"
echo "복원 완료(오류 없음)"
rm -f "$WORK/dump.sql"

echo "== 5. 검증 =="
TABLES_SQL="select tablename from pg_tables where schemaname='${SCHEMA}' order by 1"
SRC_LIST="$(q SOURCE "$TABLES_SQL")"
TGT_LIST="$(q TARGET "$TABLES_SQL")"
[ "$SRC_LIST" = "$TGT_LIST" ] || fail "테이블 목록이 다릅니다. 원본: $(echo $SRC_LIST) / 대상: $(echo $TGT_LIST)"

COUNT_SQL="select string_agg(format('select %L as t, count(*) as n from %I.%I', tablename, schemaname, tablename), ' union all ' order by tablename) from pg_tables where schemaname='${SCHEMA}'"
INNER="$(q SOURCE "$COUNT_SQL")"
CQ="select t, n from (${INNER}) x order by t"
SRC_CNT="$(q SOURCE "$CQ")"
TGT_CNT="$(q TARGET "$CQ")"
SEQ_SQL="select sequencename, coalesce(last_value::text,'-') from pg_sequences where schemaname='${SCHEMA}' order by 1"
SRC_SEQ="$(q SOURCE "$SEQ_SQL")"
TGT_SEQ="$(q TARGET "$SEQ_SQL")"

bad=0
OUT="| 테이블 | 원본 행 수 | 대상 행 수 | 결과 |
|---|---:|---:|:---:|"
while IFS='|' read -r t n; do
  [ -n "$t" ] || continue
  m="$(printf '%s\n' "$TGT_CNT" | awk -F'|' -v t="$t" '$1==t{print $2}')"
  if [ "$n" = "$m" ]; then r="OK"; else r="다름"; bad=1; fi
  OUT="$OUT
| $t | $n | ${m:-없음} | $r |"
done <<< "$SRC_CNT"

SOUT="| 시퀀스 | 원본 마지막 값 | 대상 마지막 값 | 결과 |
|---|---:|---:|:---:|"
while IFS='|' read -r s v; do
  [ -n "$s" ] || continue
  m="$(printf '%s\n' "$TGT_SEQ" | awk -F'|' -v s="$s" '$1==s{print $2}')"
  if [ "$v" = "$m" ]; then r="OK"; else r="다름"; bad=1; fi
  SOUT="$SOUT
| $s | $v | ${m:-없음} | $r |"
done <<< "$SRC_SEQ"

REPORT="### DB 이전 결과 (스키마 \`${SCHEMA}\`)

원본 PostgreSQL ${SRC_VER} → 대상 PostgreSQL ${TGT_VER}

${OUT}

${SOUT}
"
echo "$REPORT"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$REPORT" >> "$GITHUB_STEP_SUMMARY"; fi

[ "$bad" = "0" ] || fail "행 수 또는 시퀀스 값이 원본과 다릅니다(위 표 참고). 원본에 이전 도중 쓰기가 있었다면 Render 서비스를 일시 중지하고 대상 DB 의 '${SCHEMA}' 스키마를 비운 뒤 다시 실행하세요."
echo "모든 테이블 행 수·시퀀스가 일치합니다. 이전 성공."
