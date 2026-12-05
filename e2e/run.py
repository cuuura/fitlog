#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Fitlog 블랙박스 E2E 테스트.

실제로 떠 있는 서버 프로세스에 진짜 HTTP 로 접속해서, 앱과 ChatGPT/Claude(원격 MCP + OAuth 2.1)가
하는 요청을 그대로 재현한다. 파이썬 3 표준 라이브러리만 쓴다(pip 불필요).

사용법:
  python3 e2e/run.py --base-url http://localhost:8080 --phase before-restart --signup-code CODE
  (서버 재시작)
  python3 e2e/run.py --base-url http://localhost:8080 --phase after-restart

phase:
  all             처음부터 끝까지(재시작 없음). 운영/테스트 서버 점검용
  before-restart  모든 점검 + 재시작 뒤에 확인할 값(토큰·세션 ID 등)을 --state 파일에 저장
  after-restart   --state 파일의 값으로 "재시작해도 살아있는가"만 점검

종료 코드: 모든 점검 통과 0, 하나라도 실패 1.
"""
import argparse
import base64
import hashlib
import http.client
import json
import os
import re
import secrets
import sys
import time
import urllib.parse
import uuid
from datetime import datetime, timedelta, timezone
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ---------------------------------------------------------------------------------------------
# 기대하는 MCP 도구 목록. 도구가 추가·삭제되면 여기와 CALL_CASES 를 함께 고친다.
# 서버 소스(server/src/main/kotlin/com/fitlog/mcp/)가 있으면 소스의 도구 이름과도 대조한다.
# ---------------------------------------------------------------------------------------------
EXPECTED_READ_TOOLS = [
    "get_profile", "search_exercises", "list_programs", "get_program", "validate_program",
    "list_program_instances", "get_plan", "list_sessions", "get_session", "get_exercise_records",
    "get_exercise_progress", "get_training_summary", "get_body_measurements", "list_deletion_requests",
    "list_scheduled_workouts", "get_program_analysis", "get_strength_summary", "recommend_accessories", "get_fatigue",
    "search", "fetch",  # OpenAI(ChatGPT) 커넥터 호환 읽기 도구
    "get_change_history", "preview_program",  # v1.2 2단계(program-history.md 4절)
    "list_locations",  # v1.2 헬스장 보유 기구(gym-equipment.md 5절)
    "list_exercise_machines",  # v1.2 기구 2단계(gym-machine-stage2.md 3-1절)
    "search_gyms",  # v1.2 카카오 장소 검색(gym-map.md 3절). 키가 없는 서버에선 PLACE_SEARCH_NOT_CONFIGURED 가 정상
    "list_merge_requests",  # v1.2 기구 5단계(gym-machine-stage5-merge.md 5절)
]
EXPECTED_WRITE_TOOLS = [
    "import_bundle", "create_program", "start_program", "log_session", "log_body_weight", "log_body_measurement", "log_one_rm",
    "create_exercise", "adjust_program_instance", "request_deletion",
    "schedule_workout", "skip_scheduled_workout", "update_program", "edit_program_instance", "set_exercise_units",
    "set_exercise_weight_steps", "restore_change", "save_location",
    "request_exercise_merge",  # v1.2 기구 5단계: PENDING 요청만 만든다(앱 승인 필요)
    "edit_sessions",  # v1.2 session-edit.md: 기록된 세션의 장소·기구·세트 제자리 수정
]
EXPECTED_TOOLS = EXPECTED_READ_TOOLS + EXPECTED_WRITE_TOOLS

CHATGPT_REDIRECT = "https://chatgpt.com/connector_platform_oauth_redirect"
CLAUDE_REDIRECT = "https://claude.ai/api/mcp/auth_callback"

# 서버 결함으로 지금 실패하는 점검: {점검 이름: 설명}. 실패해도 회귀 방지용으로 유지하고, 요약에 따로 표시한다.
KNOWN_DEFECTS = {
    "oauth.consent_write_checkbox_is_inside_form":
        "OAuthPages.consent: 쓰기 체크박스가 <form> 밖에 있어 항상 읽기 전용 연결이 됨",
}


# =============================================================================================
# 작은 HTTP 도구
# =============================================================================================
class Resp:
    def __init__(self, status, headers, body):
        self.status = status
        self.headers = headers  # 소문자 키 -> 마지막 값
        self.raw_headers = headers
        self.body = body

    @property
    def text(self):
        return self.body.decode("utf-8", "replace")

    def json(self):
        return json.loads(self.body.decode("utf-8"))

    def h(self, name, default=None):
        return self.headers.get(name.lower(), default)


class Http:
    """리다이렉트를 따라가지 않는 HTTP 클라이언트(쿠키 보관 포함). 429 는 Retry-After 만큼 기다렸다 재시도한다."""

    def __init__(self, base_url, verbose=False):
        self.base = base_url.rstrip("/")
        u = urllib.parse.urlparse(self.base)
        self.scheme, self.host, self.port = u.scheme, u.hostname, u.port or (443 if u.scheme == "https" else 80)
        self.cookies = {}
        self.verbose = verbose

    def _conn(self, timeout):
        if self.scheme == "https":
            return http.client.HTTPSConnection(self.host, self.port, timeout=timeout)
        return http.client.HTTPConnection(self.host, self.port, timeout=timeout)

    def request(self, method, path, headers=None, json_body=None, form=None, raw=None, timeout=60,
                retry429=True, use_cookies=False):
        hdrs = {"User-Agent": "fitlog-e2e/1.0", "Accept": "*/*"}
        hdrs.update(headers or {})
        body = None
        if json_body is not None:
            body = json.dumps(json_body, ensure_ascii=False).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/json")
        elif form is not None:
            body = urllib.parse.urlencode(form).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/x-www-form-urlencoded")
        elif raw is not None:
            body = raw if isinstance(raw, bytes) else raw.encode("utf-8")
        if use_cookies and self.cookies:
            hdrs["Cookie"] = "; ".join(f"{k}={v}" for k, v in self.cookies.items())
        if path.startswith("http://") or path.startswith("https://"):
            u = urllib.parse.urlparse(path)
            path = u.path + (("?" + u.query) if u.query else "")
        for attempt in range(4):
            last_exc = None
            for conn_try in range(3):  # 콜드 스타트(무료 호스팅)·일시적 연결 오류 재시도
                conn = self._conn(timeout)
                try:
                    conn.request(method, path, body=body, headers=hdrs)
                    r = conn.getresponse()
                    data = r.read()
                    last_exc = None
                    break
                except (ConnectionError, OSError, http.client.HTTPException) as e:
                    last_exc = e
                    time.sleep(2 + conn_try * 3)
                finally:
                    conn.close()
            if last_exc is not None:
                raise last_exc
            headers_out = {}
            for k, v in r.getheaders():
                headers_out[k.lower()] = v
                if k.lower() == "set-cookie" and use_cookies:
                    kv = v.split(";", 1)[0]
                    if "=" in kv:
                        n, val = kv.split("=", 1)
                        self.cookies[n] = val
            resp = Resp(r.status, headers_out, data)
            if self.verbose:
                print(f"    {method} {path} -> {resp.status}", file=sys.stderr)
            if resp.status == 429 and retry429 and attempt < 3:
                wait = min(int(resp.h("retry-after", "10") or 10), 70) + 1
                print(f"    (429 호출 제한: {wait}초 대기 후 재시도 {method} {path})", file=sys.stderr)
                time.sleep(wait)
                continue
            return resp
        return resp

    def get(self, path, **kw):
        return self.request("GET", path, **kw)

    def post(self, path, **kw):
        return self.request("POST", path, **kw)


class HtmlForms(HTMLParser):
    """로그인·동의 페이지의 <form> 을 읽는다."""

    def __init__(self):
        super().__init__()
        self.forms = []
        self._cur = None
        self.title = ""
        self._in_title = False
        self.links = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "title":
            self._in_title = True
        elif tag == "form":
            self._cur = {"action": a.get("action", ""), "method": (a.get("method") or "get").lower(), "inputs": [], "buttons": []}
            self.forms.append(self._cur)
        elif tag == "input" and self._cur is not None:
            self._cur["inputs"].append({"name": a.get("name"), "type": (a.get("type") or "text").lower(),
                                        "value": a.get("value", ""), "checked": "checked" in a, "disabled": "disabled" in a})
        elif tag == "button" and self._cur is not None:
            self._cur["buttons"].append({"name": a.get("name"), "value": a.get("value", "")})
        elif tag == "a" and a.get("href"):
            self.links.append(a["href"])

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False
        elif tag == "form":
            self._cur = None

    def handle_data(self, data):
        if self._in_title:
            self.title += data


def parse_forms(html):
    p = HtmlForms()
    p.feed(html)
    return p


def b64url(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def new_pkce():
    verifier = b64url(secrets.token_bytes(48))
    return verifier, b64url(hashlib.sha256(verifier.encode()).digest())


def now_iso(delta_min=0):
    return (datetime.now(timezone.utc) + timedelta(minutes=delta_min)).strftime("%Y-%m-%dT%H:%M:%S.000Z")


# =============================================================================================
# 점검 실행 틀
# =============================================================================================
class Fail(Exception):
    pass


def expect(cond, msg):
    if not cond:
        raise Fail(msg)


def expect_status(resp, status, what=""):
    ok = resp.status in status if isinstance(status, (list, tuple, set)) else resp.status == status
    if not ok:
        raise Fail(f"{what} 기대 HTTP {status}, 실제 {resp.status}: {resp.text[:300]}")


class Runner:
    def __init__(self, args):
        self.args = args
        self.results = []  # (name, ok, msg, note)
        self.ctx = {}
        self.http = Http(args.base_url, verbose=args.verbose)
        self.public = (args.public_base_url or args.base_url).rstrip("/")

    def run(self, name, fn):
        t0 = time.time()
        try:
            note = fn()
            self.results.append((name, True, "", note or ""))
            print(f"  PASS  {name}" + (f"  ({note})" if note else ""), flush=True)
        except Fail as e:
            self.results.append((name, False, str(e), ""))
            tag = " [서버 결함 알려짐]" if name in KNOWN_DEFECTS else ""
            print(f"  FAIL  {name}{tag}\n        -> {e}", flush=True)
        except Exception as e:  # 예상 못한 오류도 점검 실패로 기록하고 계속한다
            import traceback
            self.results.append((name, False, f"{type(e).__name__}: {e}", ""))
            print(f"  FAIL  {name}\n        -> {type(e).__name__}: {e}", flush=True)
            if self.args.verbose:
                traceback.print_exc()
        _ = t0

    @staticmethod
    def need_in(d, *keys):
        for k in keys:
            if k not in d:
                raise Fail(f"선행 점검이 실패해 진행할 수 없음(필요한 값: {k})")
        return [d[k] for k in keys] if len(keys) > 1 else d[keys[0]]

    def need(self, *keys):
        for k in keys:
            if k not in self.ctx:
                raise Fail(f"선행 점검이 실패해 진행할 수 없음(필요한 값: {k})")
        return [self.ctx[k] for k in keys] if len(keys) > 1 else self.ctx[keys[0]]


# =============================================================================================
# 앱(REST) 도우미
# =============================================================================================
def api(R, method, path, token, json_body=None, **kw):
    hdrs = {"Authorization": f"Bearer {token}"} if token else {}
    return R.http.request(method, path, headers=hdrs, json_body=json_body, **kw)


def app_register(R, username, password="e2e-password-1", code=None, display=None):
    body = {"username": username, "password": password, "signupCode": code if code is not None else R.args.signup_code}
    if display:
        body["displayName"] = display
    return R.http.post("/v1/auth/password/register", json_body=body)


def detect_consent_version(args):
    if args.consent_version:
        return args.consent_version, "--consent-version"
    p = os.path.join(ROOT, "app", "lib", "core", "config.dart")
    if os.path.exists(p):
        m = re.search(r"consentVersion\s*=\s*'([^']+)'", open(p, encoding="utf-8").read())
        if m:
            return m.group(1), "app/lib/core/config.dart"
    return None, None


def server_consent_version():
    p = os.path.join(ROOT, "server", "src", "main", "kotlin", "com", "fitlog", "account", "AccountRoutes.kt")
    if os.path.exists(p):
        m = re.search(r'CURRENT_CONSENT_VERSION\s*=\s*"([^"]+)"', open(p, encoding="utf-8").read())
        if m:
            return m.group(1)
    return None


def server_tool_names():
    d = os.path.join(ROOT, "server", "src", "main", "kotlin", "com", "fitlog", "mcp")
    names = []
    for f in ("McpTools.kt", "McpWriteTools.kt", "McpCompatTools.kt", "McpEditTools.kt", "McpStrengthTools.kt", "McpAnalysisTools.kt", "McpWeightStepTools.kt", "McpHistoryTools.kt", "McpLocationTools.kt", "McpMergeTools.kt", "McpSessionEditTools.kt"):
        p = os.path.join(d, f)
        if not os.path.exists(p):
            return None
        names += re.findall(r'^\s*name = "([a-z_]+)", title', open(p, encoding="utf-8").read(), re.M)
    return names


# =============================================================================================
# OAuth / MCP 도우미 (ChatGPT·Claude 가 하는 순서 그대로)
# =============================================================================================
def oauth_register(R, payload):
    r = R.http.post("/oauth/register", json_body=payload)
    return r


def oauth_login_and_consent(R, client_id, redirect_uri, username, password, allow_write=True, scope=None,
                            resource=None, state=None, decision="allow", challenge=None):
    """/oauth/authorize → 로그인 폼 제출 → 동의 폼 제출 → 리다이렉트 Location 에서 code 를 꺼낸다.
    리다이렉트는 따라가지 않는다(chatgpt.com 으로 가면 안 되므로). 반환: (Location 쿼리 dict, Location 원문)"""
    state = state or secrets.token_urlsafe(12)
    params = {"response_type": "code", "client_id": client_id, "redirect_uri": redirect_uri,
              "code_challenge": challenge, "code_challenge_method": "S256", "state": state}
    if scope:
        params["scope"] = scope
    if resource:
        params["resource"] = resource
    browser = Http(R.args.base_url)  # 브라우저처럼 쿠키를 따로 가진다
    r = browser.get("/oauth/authorize?" + urllib.parse.urlencode(params), use_cookies=True)
    expect(r.status == 200, f"/oauth/authorize 가 로그인 페이지(200)가 아님: {r.status} {r.text[:200]} Location={r.h('location')}")
    forms = parse_forms(r.text).forms
    expect(forms, f"로그인 페이지에 <form> 이 없음(비밀번호 로그인이 꺼져 있나?): {r.text[:300]}")
    form = forms[0]
    expect(form["method"] == "post", "로그인 폼 method 가 post 가 아님")
    # 폼 action 은 공개 주소여야 한다(프록시 뒤에서도 브라우저가 올바른 곳으로 제출하도록)
    expect(form["action"].startswith(R.public + "/") or form["action"].startswith("/"),
           f"로그인 폼 action 이 PUBLIC_BASE_URL({R.public}) 이 아님: {form['action']}")
    data = {i["name"]: i["value"] for i in form["inputs"] if i["name"] and i["type"] == "hidden"}
    data["username"], data["password"] = username, password
    r2 = browser.post(form["action"], form=data, use_cookies=True)
    expect(r2.status == 200, f"로그인 제출 후 동의 페이지(200) 기대, 실제 {r2.status}: {r2.text[:300]}")
    forms2 = parse_forms(r2.text).forms
    expect(forms2, "동의 페이지에 <form> 이 없음")
    f2 = forms2[0]
    data2 = {i["name"]: i["value"] for i in f2["inputs"] if i["name"] and i["type"] == "hidden"}
    data2["decision"] = decision
    # 브라우저는 <form> 안의 입력만 제출한다. 쓰기 체크박스가 폼 밖에 있으면 체크해도 서버로 가지 않는다
    in_form = any(i["name"] == "write" for i in f2["inputs"])
    has_write_box = in_form or bool(re.search(r'name="write"', r2.text))
    if allow_write and has_write_box:
        if not in_form:
            R.ctx["write_checkbox_outside_form"] = True  # 결함 기록. 나머지 점검을 위해 값은 대신 보내 준다
        data2["write"] = "1"
    r3 = browser.post(f2["action"], form=data2, use_cookies=True)
    expect(r3.status in (302, 303, 307), f"동의 제출 후 리다이렉트 기대, 실제 {r3.status}: {r3.text[:200]}")
    loc = r3.h("location", "")
    q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(loc).query))
    return q, loc, state, has_write_box


def token_request(R, grant_fields, auth_method, client_id, client_secret=None):
    form = dict(grant_fields)
    headers = {}
    if auth_method == "client_secret_basic":
        headers["Authorization"] = "Basic " + base64.b64encode(f"{client_id}:{client_secret}".encode()).decode()
    else:
        form["client_id"] = client_id
        if auth_method == "client_secret_post":
            form["client_secret"] = client_secret
    return R.http.request("POST", "/oauth/token", headers=headers, form=form)


def oauth_connect(R, reg_payload, auth_method, username, password, redirect_uri, allow_write=True,
                  scope=None, resource=None, reuse_client=None):
    """등록 → 인가(PKCE S256) → 로그인·동의 → 토큰 교환. 연결 정보를 dict 로 돌려준다."""
    if reuse_client:
        client_id, client_secret = reuse_client
    else:
        r = oauth_register(R, reg_payload)
        expect_status(r, (200, 201), "동적 클라이언트 등록")
        reg = r.json()
        client_id, client_secret = reg["client_id"], reg.get("client_secret")
        expect(reg.get("redirect_uris") == reg_payload["redirect_uris"], f"등록 응답 redirect_uris 불일치: {reg}")
    verifier, challenge = new_pkce()
    q, loc, state, has_write_box = oauth_login_and_consent(
        R, client_id, redirect_uri, username, password, allow_write, scope, resource, challenge=challenge)
    expect(loc.startswith(redirect_uri), f"리다이렉트가 등록한 redirect_uri 로 가지 않음: {loc}")
    expect("code" in q, f"리다이렉트에 code 없음: {loc}")
    expect(q.get("state") == state, f"state 가 되돌아오지 않음: {loc}")
    fields = {"grant_type": "authorization_code", "code": q["code"], "redirect_uri": redirect_uri, "code_verifier": verifier}
    if resource:
        fields["resource"] = resource
    t = token_request(R, fields, auth_method, client_id, client_secret)
    expect_status(t, 200, "토큰 교환")
    tok = t.json()
    expect(tok.get("token_type", "").lower() == "bearer", f"token_type 이 Bearer 가 아님: {tok}")
    expect(tok.get("access_token") and tok.get("refresh_token"), f"access/refresh 토큰 없음: {tok}")
    expect(isinstance(tok.get("expires_in"), int) and tok["expires_in"] > 0, f"expires_in 이상: {tok}")
    return {"client_id": client_id, "client_secret": client_secret, "redirect_uri": redirect_uri, "auth_method": auth_method,
            "access": tok["access_token"], "refresh": tok["refresh_token"], "scope": tok.get("scope", ""),
            "code": q["code"], "verifier": verifier, "has_write_box": has_write_box, "resource": resource}


def mcp_rpc(R, token, method, params=None, sid=None, rid=None, protocol=None, notify=False, timeout=60, extra=None):
    hdrs = {"Authorization": f"Bearer {token}", "Accept": "application/json, text/event-stream"}
    if sid:
        hdrs["Mcp-Session-Id"] = sid
    if protocol:
        hdrs["MCP-Protocol-Version"] = protocol
    hdrs.update(extra or {})
    body = {"jsonrpc": "2.0", "method": method}
    if not notify:
        body["id"] = rid if rid is not None else secrets.randbelow(10 ** 9)
    if params is not None:
        body["params"] = params
    return R.http.request("POST", "/mcp", headers=hdrs, json_body=body, timeout=timeout)


def mcp_init(R, token, protocol="2025-06-18"):
    r = mcp_rpc(R, token, "initialize", {
        "protocolVersion": protocol, "capabilities": {},
        "clientInfo": {"name": "fitlog-e2e", "version": "1.0"}}, protocol=None)
    expect_status(r, 200, f"initialize({protocol})")
    j = r.json()
    expect("result" in j, f"initialize 결과 없음: {j}")
    sid = r.h("mcp-session-id")
    expect(sid, "initialize 응답에 Mcp-Session-Id 헤더가 없음")
    n = mcp_rpc(R, token, "notifications/initialized", sid=sid, notify=True, protocol=protocol)
    expect(n.status in (200, 202), f"notifications/initialized 기대 202, 실제 {n.status}")
    return sid, j["result"]


def mcp_call_tool(R, token, sid, name, args, protocol="2025-06-18", retries=6):
    """tools/call. 호출 제한(-32029)이면 잠시 기다렸다 다시 시도한다. 반환: (HTTP 응답, JSON 본문)"""
    for _ in range(retries):
        r = mcp_rpc(R, token, "tools/call", {"name": name, "arguments": args}, sid=sid, protocol=protocol)
        j = None
        try:
            j = r.json()
        except Exception:
            pass
        if j and j.get("error", {}).get("code") == -32029:
            time.sleep(21)
            continue
        return r, j
    return r, j


def mcp_list_tools(R, token, sid, protocol="2025-06-18"):
    r = mcp_rpc(R, token, "tools/list", {}, sid=sid, protocol=protocol)
    expect_status(r, 200, "tools/list")
    j = r.json()
    expect("result" in j, f"tools/list 에러: {j}")
    return j["result"]["tools"]


def tool_ok(R, token, sid, name, args):
    """도구를 호출해 isError=false 와 outputSchema 필수 필드를 확인하고 structuredContent 를 돌려준다."""
    tools = R.ctx.get("_tools_by_name") or {}
    r, j = mcp_call_tool(R, token, sid, name, args)
    expect_status(r, 200, f"{name} 호출")
    expect("error" not in j, f"{name}: JSON-RPC 에러 {j.get('error')}")
    res = j["result"]
    text = (res.get("content") or [{}])[0].get("text", "")
    expect(res.get("isError") is False, f"{name}: isError={res.get('isError')} 텍스트={text[:300]} 인자={json.dumps(args, ensure_ascii=False)[:300]}")
    expect(res.get("content") and res["content"][0].get("type") == "text" and text, f"{name}: content 텍스트 요약이 없음")
    sc = res.get("structuredContent")
    schema = (tools.get(name) or {}).get("outputSchema")
    if schema:
        expect(isinstance(sc, dict), f"{name}: outputSchema 가 있는데 structuredContent 가 없음")
        missing = [k for k in schema.get("required", []) if k not in sc]
        expect(not missing, f"{name}: structuredContent 에 outputSchema 필수 필드 없음 {missing} (실제 키 {list(sc)})")
    return sc


# =============================================================================================
# 점검: 상태 파일
# =============================================================================================
def load_state(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def save_state(path, state):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(state, f, ensure_ascii=False, indent=2)


# =============================================================================================
# 점검 모음 — 헬스 / 메타데이터 / 프록시
# =============================================================================================
def c_health(R):
    def ready():
        deadline = time.time() + R.args.wait
        r = None
        while time.time() < deadline:
            try:
                r = R.http.get("/health/ready", timeout=30)
                if r.status == 200:
                    break
            except Exception:
                pass
            time.sleep(2)
        expect(r is not None and r.status == 200, f"/health/ready 가 200 이 아님: {r and r.status}")
        expect(r.text.strip() == "ok", f"/health/ready 본문이 ok 가 아님: {r.text[:100]}")
    R.run("health.ready", ready)

    def root():
        r = R.http.get("/health")
        expect_status(r, 200, "/health")
    R.run("health.basic", root)

    def live():
        r = R.http.get("/health/live")
        if r.status == 404:
            return "/health/live 는 서버에 없음(404) - /health/ready 만 사용"
        expect_status(r, 200, "/health/live")
    R.run("health.live(optional)", live)


def c_metadata(R):
    pub = R.public

    def prm(path):
        def f():
            r = R.http.get(path)
            expect_status(r, 200, path)
            expect("json" in r.h("content-type", ""), f"content-type 이 JSON 이 아님: {r.h('content-type')}")
            j = r.json()
            expect(j.get("resource") == pub + "/mcp", f"resource={j.get('resource')} 기대 {pub}/mcp")
            expect(j.get("authorization_servers") == [pub], f"authorization_servers={j.get('authorization_servers')} 기대 [{pub}]")
            expect("fitlog.read" in j.get("scopes_supported", []), f"scopes_supported={j.get('scopes_supported')}")
        return f
    R.run("oauth.protected_resource_metadata", prm("/.well-known/oauth-protected-resource"))
    R.run("oauth.protected_resource_metadata(/mcp suffix)", prm("/.well-known/oauth-protected-resource/mcp"))

    def asm(path):
        def f():
            r = R.http.get(path)
            expect_status(r, 200, path)
            j = r.json()
            expect(j.get("issuer") == pub, f"issuer={j.get('issuer')} 기대 {pub}")
            for k, p in (("authorization_endpoint", "/oauth/authorize"), ("token_endpoint", "/oauth/token"),
                         ("registration_endpoint", "/oauth/register")):
                expect(j.get(k) == pub + p, f"{k}={j.get(k)} 기대 {pub + p}")
            expect("S256" in j.get("code_challenge_methods_supported", []), "S256 PKCE 미지원으로 표시")
            expect("code" in j.get("response_types_supported", []), "response_types_supported 에 code 없음")
            g = j.get("grant_types_supported", [])
            expect("authorization_code" in g and "refresh_token" in g, f"grant_types_supported={g}")
            m = j.get("token_endpoint_auth_methods_supported", [])
            expect("none" in m and "client_secret_post" in m, f"token_endpoint_auth_methods_supported={m} (none, client_secret_post 필요)")
        return f
    R.run("oauth.authorization_server_metadata", asm("/.well-known/oauth-authorization-server"))
    R.run("oauth.authorization_server_metadata(/mcp suffix)", asm("/.well-known/oauth-authorization-server/mcp"))

    def oidc():
        r = R.http.get("/.well-known/openid-configuration")
        if r.status == 404:
            return "404 (서버가 제공하지 않음. 클라이언트는 oauth-authorization-server 로 폴백)"
        expect_status(r, 200, "openid-configuration")
        j = r.json()
        expect(j.get("authorization_endpoint") == pub + "/oauth/authorize", f"authorization_endpoint={j.get('authorization_endpoint')}")
        return "제공됨"
    R.run("oauth.openid_configuration(probe)", oidc)

    def unauth():
        r = R.http.post("/mcp", json_body={"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
                        headers={"Accept": "application/json, text/event-stream"})
        expect_status(r, 401, "인증 없는 POST /mcp")
        w = r.h("www-authenticate", "")
        expect(w.lower().startswith("bearer"), f"WWW-Authenticate 가 Bearer 가 아님: {w}")
        m = re.search(r'resource_metadata="([^"]+)"', w)
        expect(m, f"WWW-Authenticate 에 resource_metadata 없음: {w}")
        expect(m.group(1) == pub + "/.well-known/oauth-protected-resource", f"resource_metadata={m.group(1)} 기대 {pub}/.well-known/oauth-protected-resource")
        r2 = R.http.post("/mcp", json_body={"jsonrpc": "2.0", "id": 1, "method": "tools/list"},
                         headers={"Authorization": "Bearer not-a-real-token"})
        expect_status(r2, 401, "엉터리 토큰으로 POST /mcp")
        expect("resource_metadata" in r2.h("www-authenticate", ""), "잘못된 토큰 401 에도 resource_metadata 필요")
        r3 = R.http.get(m.group(1).replace(pub, ""))
        expect_status(r3, 200, "resource_metadata URL 이 실제로 열리는가")
    R.run("mcp.unauthenticated_401_with_resource_metadata", unauth)

    def proxy():
        # Render 같은 프록시 뒤: 메타데이터 URL 은 요청 헤더가 아니라 PUBLIC_BASE_URL 로 만들어야 한다
        fake = {"X-Forwarded-Proto": "https", "X-Forwarded-Host": "evil.example", "X-Forwarded-For": "203.0.113.77",
                "Forwarded": "for=203.0.113.77;proto=https;host=evil.example"}
        r = R.http.get("/.well-known/oauth-protected-resource", headers=fake)
        expect_status(r, 200, "프록시 헤더 + 메타데이터")
        expect(r.json().get("resource") == pub + "/mcp", f"프록시 헤더가 붙자 resource 가 바뀜: {r.json().get('resource')}")
        r = R.http.get("/.well-known/oauth-authorization-server", headers=fake)
        j = r.json()
        for k in ("issuer", "authorization_endpoint", "token_endpoint", "registration_endpoint"):
            expect(j[k].startswith(pub), f"프록시 헤더가 붙자 {k}={j[k]} (기대 {pub}...)")
        r = R.http.post("/mcp", json_body={"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, headers=fake)
        expect_status(r, 401, "프록시 헤더 + 인증 없는 /mcp")
        expect(f'resource_metadata="{pub}/.well-known/oauth-protected-resource"' in r.h("www-authenticate", ""),
               f"프록시 헤더가 붙자 WWW-Authenticate 가 바뀜: {r.h('www-authenticate')}")
        # Host 헤더를 다른 값으로 바꿔도 마찬가지(http.client 는 Host 를 직접 지정할 수 있다)
        r = R.http.get("/.well-known/oauth-protected-resource", headers={"Host": "evil.example"})
        if r.status == 200:
            expect(r.json().get("resource") == pub + "/mcp", f"Host 헤더에 따라 resource 가 바뀜: {r.json().get('resource')}")
    R.run("proxy.metadata_uses_public_base_url", proxy)


# =============================================================================================
# 점검: 비밀번호 인증 / 동의 / 앱 REST 흐름
# =============================================================================================
def c_auth(R):
    a = R.args
    user = R.ctx["username"] = "e2e" + secrets.token_hex(5)
    pw = R.ctx["password"] = "e2e-password-1"

    def methods():
        r = R.http.get("/v1/auth/methods")
        expect_status(r, 200, "/v1/auth/methods")
        j = r.json()
        expect(j.get("password") is True, f"password=true 기대: {j}")
        expect(j.get("passwordSignup") is True, f"passwordSignup=true 기대(PASSWORD_SIGNUP_CODE 설정 필요): {j}")
    R.run("auth.methods", methods)

    def register():
        bad = app_register(R, "e2ebad" + secrets.token_hex(3), code="wrong-code")
        expect_status(bad, 403, "틀린 가입 코드")
        v = R.http.post("/v1/auth/password/register", json_body={"username": "A!", "password": "x", "signupCode": a.signup_code})
        expect_status(v, 400, "잘못된 username/password 검증")
        r = app_register(R, user, pw, display="E2E 사용자")
        expect_status(r, 200, "가입")
        j = r.json()
        for k in ("accessToken", "refreshToken", "expiresIn", "isNewUser"):
            expect(k in j, f"AuthTokens 에 {k} 없음: {list(j)}")
        expect(j["isNewUser"] is True, "isNewUser=true 기대")
        R.ctx["app_access"], R.ctx["app_refresh"] = j["accessToken"], j["refreshToken"]
        dup = app_register(R, user, pw)
        expect_status(dup, 409, "중복 아이디")
    R.run("auth.password_register", register)

    def login():
        bad = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "wrong-password"})
        expect_status(bad, 401, "틀린 비밀번호")
        r = R.http.post("/v1/auth/password/login", json_body={"username": user.upper(), "password": pw})
        expect_status(r, 200, "로그인(아이디는 대소문자 무시)")
        j = r.json()
        expect(j["isNewUser"] is False, "로그인은 isNewUser=false")
        R.ctx["app_access"], R.ctx["app_refresh"] = j["accessToken"], j["refreshToken"]
    R.run("auth.password_login", login)

    def lockout():
        u = "e2elock" + secrets.token_hex(3)
        expect_status(app_register(R, u, pw), 200, "잠금 점검용 계정 가입")
        last = None
        for _ in range(6):
            last = R.http.request("POST", "/v1/auth/password/login", json_body={"username": u, "password": "nope-nope-1"}, retry429=False)
        expect(last.status == 429, f"5회 이상 연속 실패 뒤 429 기대, 실제 {last.status}")
        expect(last.h("retry-after"), "429 에 Retry-After 헤더 필요")
        R.ctx.setdefault("throwaway_users", []).append((u, pw))
    R.run("auth.password_lockout", lockout)

    def refresh():
        old = R.need("app_refresh")
        r = R.http.post("/v1/auth/refresh", json_body={"refreshToken": old})
        expect_status(r, 200, "토큰 갱신")
        j = r.json()
        expect(j["refreshToken"] != old, "리프레시 토큰이 회전되지 않음")
        R.ctx["app_access"], R.ctx["app_refresh"] = j["accessToken"], j["refreshToken"]
        # 회전된 옛 토큰 재사용은 거절돼야 한다(다른 계정으로 확인해 본 계정을 폐기하지 않는다)
        u = "e2ereuse" + secrets.token_hex(3)
        t = app_register(R, u, pw).json()
        r1 = R.http.post("/v1/auth/refresh", json_body={"refreshToken": t["refreshToken"]})
        expect_status(r1, 200, "재사용 점검: 첫 갱신")
        # 회전 직후(유예 시간 REFRESH_REUSE_GRACE_SEC) 같은 토큰의 재시도는 네트워크 재시도로 보고 받아 준다.
        # 유예가 지난 뒤의 재사용 거절은 security.refresh_reuse_detected_after_grace 에서 확인한다
        r2 = R.http.post("/v1/auth/refresh", json_body={"refreshToken": t["refreshToken"]})
        expect(r2.status in (200, 401), f"재사용 점검: 유예 안 재시도는 200(유예) 또는 401 이어야 함: {r2.status}")
        R.ctx["reuse_app"] = (t["refreshToken"], u, pw)
        R.ctx.setdefault("throwaway_users", []).append((u, pw))
    R.run("auth.refresh_rotation", refresh)

    def me():
        r = api(R, "GET", "/v1/me", R.need("app_access"))
        expect_status(r, 200, "/v1/me")
        j = r.json()
        expect(j["email"] == f"{user}@password.local", f"email={j['email']}")
        R.ctx["user_id"] = j["id"]
        expect(sorted(j["consentsRequired"]) == ["HEALTH_DATA", "PRIVACY", "TERMS"], f"새 계정은 동의 3종이 필요: {j['consentsRequired']}")
        r = api(R, "GET", "/v1/me", "garbage")
        expect_status(r, 401, "엉터리 토큰으로 /v1/me")
    R.run("auth.me", me)

    def consent():
        # 앱과 똑같이: 앱에 하드코딩된 consentVersion 으로 3종을 순서대로 POST → /v1/me 에 남은 동의가 없어야 한다
        ver, src = detect_consent_version(a)
        expect(ver, "앱의 consentVersion 을 알 수 없음(--consent-version 지정 또는 저장소 체크아웃 필요)")
        tok = R.need("app_access")
        for kind in ("TERMS", "PRIVACY", "HEALTH_DATA"):
            r = api(R, "POST", "/v1/me/consents", tok, {"kind": kind, "version": ver, "granted": True})
            expect_status(r, 201, f"동의 {kind}")
        j = api(R, "GET", "/v1/me", tok).json()
        expect(j["consentsRequired"] == [],
               f"앱이 보내는 동의 버전({ver}, 출처 {src})을 서버가 현재 버전으로 인정하지 않음: consentsRequired={j['consentsRequired']}")
        got = api(R, "GET", "/v1/me/consents", tok).json()
        expect(len(got) == 3 and all(c["granted"] for c in got), f"/v1/me/consents={got}")
        bad = api(R, "POST", "/v1/me/consents", tok, {"kind": "NOPE", "version": ver, "granted": True})
        expect_status(bad, 400, "알 수 없는 동의 종류")
        return f"앱 버전 {ver}"
    R.run("consent.app_version_accepted_by_server", consent)

    def consent_sync():
        app_v, _ = detect_consent_version(a)
        srv_v = server_consent_version()
        if app_v is None or srv_v is None:
            return "소스가 없어 건너뜀"
        expect(app_v == srv_v, f"앱 consentVersion({app_v}) != 서버 CURRENT_CONSENT_VERSION({srv_v})")
    R.run("consent.app_and_server_constants_match", consent_sync)

    def stale_consent():
        # 옛 버전으로 동의한 사용자는 다시 동의해야 한다
        u = "e2eold" + secrets.token_hex(3)
        t = app_register(R, u, pw).json()["accessToken"]
        for kind in ("TERMS", "PRIVACY", "HEALTH_DATA"):
            api(R, "POST", "/v1/me/consents", t, {"kind": kind, "version": "1999-01-01", "granted": True})
        j = api(R, "GET", "/v1/me", t).json()
        expect(len(j["consentsRequired"]) == 3, f"옛 버전 동의는 무효여야 함: {j['consentsRequired']}")
        R.ctx.setdefault("throwaway_users", []).append((u, pw))
    R.run("consent.stale_version_requires_reconsent", stale_consent)


def plan_to_session(plan, tz="Asia/Seoul", instance_id=None, started=None):
    """계획(PlannedWorkout)을 전부 수행한 세션 JSON 으로 만든다(앱이 운동을 마치고 저장하는 모양)."""
    started = started or datetime.now(timezone.utc) - timedelta(hours=1)
    t = started
    exs = []
    for ei, e in enumerate(plan["exercises"]):
        sets = []
        for si, s in enumerate(e["sets"]):
            t = t + timedelta(minutes=3)
            sets.append({"id": str(uuid.uuid4()), "position": si, "isWarmup": s.get("isWarmup", False),
                         "weightKg": s.get("targetWeightKg"), "reps": s["targetReps"],
                         "completedAt": t.strftime("%Y-%m-%dT%H:%M:%S.000Z"),
                         "plannedSetKey": s["plannedSetKey"], "targetReps": s["targetReps"],
                         "targetWeightKg": s.get("targetWeightKg"), "isAmrap": s["isAmrap"]})
        exs.append({"id": str(uuid.uuid4()), "exerciseId": e["exerciseId"], "position": ei, "liftKey": e["key"],
                    "accessory": e["accessory"], "sets": sets})
    return {"id": str(uuid.uuid4()), "startedAt": started.strftime("%Y-%m-%dT%H:%M:%S.000Z"),
            "endedAt": t.strftime("%Y-%m-%dT%H:%M:%S.000Z"), "tz": tz, "exercises": exs,
            "programInstanceId": instance_id, "planSeq": plan["planSeq"], "planDayKey": plan["dayKey"]}


def c_app_flow(R):
    tok = lambda: R.need("app_access")  # noqa: E731

    def programs():
        r = api(R, "GET", "/v1/programs?source=TEMPLATE", tok())
        expect_status(r, 200, "프로그램 목록")
        lst = r.json()
        sl = [p for p in lst if p.get("templateKey") == "stronglifts-5x5"]
        expect(sl, f"템플릿 stronglifts-5x5 가 목록에 없음: {[p.get('templateKey') for p in lst]}")
        expect(sl[0].get("category") == "GENERAL_STRENGTH", f"템플릿 category 누락: {sl[0].get('category')}")
        expect(sl[0].get("level") == "BEGINNER" and set((sl[0].get("rules") or {}).keys()) == {"progress", "failure", "deload"},
               f"템플릿 level·rules 누락: {sl[0].get('level')} {sl[0].get('rules')}")
        R.ctx["program_id"] = sl[0]["id"]
        ex = api(R, "GET", "/v1/exercises", tok())
        expect_status(ex, 200, "종목 목록")
        expect(len(ex.json()) >= 10, "기본 종목이 거의 없음")
    R.run("app.list_programs_and_exercises", programs)

    def start():
        pid = R.need("program_id")
        iid = str(uuid.uuid4())
        body = {"id": iid, "programId": pid, "startDate": datetime.now().strftime("%Y-%m-%d"), "tz": "Asia/Seoul",
                "tm": {}, "working": {"squat": 100, "bench": 60, "row": 50, "ohp": 40, "deadlift": 120}}
        r = api(R, "POST", "/v1/program-instances", tok(), body)
        expect_status(r, 201, "프로그램 시작")
        j = r.json()
        expect(j["status"] == "ACTIVE" and j["next"]["planSeq"] == 1, f"시작 직후 상태 이상: {j.get('status')} next={j.get('next', {}).get('planSeq')}")
        R.ctx["instance_id"] = iid
        lst = api(R, "GET", "/v1/program-instances?status=ACTIVE", tok()).json()
        expect(any(i["id"] == iid for i in lst), "진행 중 목록에 방금 시작한 인스턴스가 없음")
    R.run("app.start_program_instance", start)

    def plan():
        iid = R.need("instance_id")
        r = api(R, "GET", f"/v1/program-instances/{iid}/plan?count=3", tok())
        expect_status(r, 200, "계획")
        p = r.json()
        expect(len(p) == 3 and p[0]["planSeq"] == 1, f"계획 3개 기대: {[x['planSeq'] for x in p]}")
        expect(p[0]["exercises"] and p[0]["exercises"][0]["sets"], "계획에 종목/세트가 없음")
        R.ctx["plan0"] = p[0]
        R.ctx["squat_id"] = next(e["exerciseId"] for e in p[0]["exercises"] if e["key"] == "squat")
    R.run("app.get_plan", plan)

    def record_session():
        plan0, iid = R.need("plan0", "instance_id")
        s = plan_to_session(plan0, instance_id=iid)
        r = api(R, "PUT", f"/v1/sessions/{s['id']}", tok(), s)
        expect_status(r, (200, 201), "세션 저장(PUT /v1/sessions/{id})")
        saved = r.json()
        expect(len(saved["exercises"]) == len(s["exercises"]), "저장된 세션의 종목 수가 다름")
        R.ctx["session_id"] = s["id"]
        inst = api(R, "GET", f"/v1/program-instances/{iid}", tok()).json()
        expect(inst["next"]["planSeq"] == 2, f"세션 기록 뒤 다음 회차가 2 가 아님: {inst['next']['planSeq']}")
        expect(inst["state"]["working"]["squat"] > 100, f"모든 세트 성공 뒤 스쿼트 작업 무게가 오르지 않음: {inst['state']['working']}")
        return f"스쿼트 100 → {inst['state']['working']['squat']}"
    R.run("app.record_session_put_and_progression", record_session)

    def double_progression():
        # v1.1: DOUBLE 규칙 프로그램을 working 없이 시작 → 세션 기록으로 무게 확정 → 계획에 반영
        name = f"E2E 더블 {secrets.token_hex(3)}"
        defn = {"schemaVersion": 1, "name": name,
                "lifts": {"press": {"exercise": {"id": R.need("squat_id")}}},
                "progression": {"press": {"type": "DOUBLE", "incrementKg": 2.5}},
                "days": [{"key": "A", "name": "더블", "exercises": [
                    {"lift": "press", "restSec": 90,
                     "sets": [{"count": 3, "reps": 8, "repsMax": 12, "load": {"type": "WORKING"}}]}]}]}
        pid = str(uuid.uuid4())
        r = api(R, "POST", "/v1/programs", tok(), {"id": pid, "definition": defn})
        expect_status(r, (200, 201), "DOUBLE 프로그램 저장")
        iid = str(uuid.uuid4())
        r = api(R, "POST", "/v1/program-instances", tok(), {"id": iid, "programId": pid, "startDate": datetime.now().strftime("%Y-%m-%d"),
                                                             "tz": "Asia/Seoul", "tm": {}, "working": {}})
        expect_status(r, 201, "working 없이 시작(DOUBLE 은 선택)")
        p0 = api(R, "GET", f"/v1/program-instances/{iid}/plan?count=1", tok()).json()[0]
        sets0 = p0["exercises"][0]["sets"]
        expect(all(x.get("targetWeightKg") is None and x["targetReps"] == 8 and x.get("targetRepsMax") == 12 and x.get("restSec") == 90 for x in sets0),
               f"첫 계획에 무게 없음·8~12·휴식 90 기대: {sets0}")
        s = plan_to_session(p0, instance_id=iid)
        for e in s["exercises"]:
            for st in e["sets"]:
                st["weightKg"], st["reps"] = 40.0, 10
        expect_status(api(R, "PUT", f"/v1/sessions/{s['id']}", tok(), s), (200, 201), "DOUBLE 세션 저장")
        inst = api(R, "GET", f"/v1/program-instances/{iid}", tok()).json()
        expect(inst["state"]["working"].get("press") == 40.0, f"첫 기록의 최소 무게로 working 확정 기대: {inst['state']['working']}")
        p1 = api(R, "GET", f"/v1/program-instances/{iid}/plan?count=1", tok()).json()[0]
        expect(all(x.get("targetWeightKg") == 40.0 for x in p1["exercises"][0]["sets"]), "다음 계획 무게가 40 이어야 함")
    R.run("app.double_progression_without_start_weight", double_progression)

    def sync_flow():
        # 오프라인으로 쌓은 운동을 sync push 로 올린다(앱 동기화)
        squat = R.need("squat_id")
        now = datetime.now(timezone.utc)
        ts = lambda d=0: (now + timedelta(seconds=d)).strftime("%Y-%m-%dT%H:%M:%S.000Z")  # noqa: E731
        sid, seid, set1, set2, bid = (str(uuid.uuid4()) for _ in range(5))
        changes = [
            {"entity": "workout_session", "id": sid, "op": "UPSERT", "clientUpdatedAt": ts(0),
             "payload": {"startedAt": ts(-3600 * 5), "endedAt": ts(-3600 * 5 + 1800), "tz": "Asia/Seoul", "note": "e2e sync"}},
            {"entity": "session_exercise", "id": seid, "op": "UPSERT", "parentId": sid, "clientUpdatedAt": ts(1),
             "payload": {"exerciseId": squat, "position": 0}},
            {"entity": "workout_set", "id": set1, "op": "UPSERT", "parentId": seid, "clientUpdatedAt": ts(2),
             "payload": {"position": 0, "weightKg": 90.0, "reps": 8, "completedAt": ts(-3600 * 5 + 300)}},
            {"entity": "workout_set", "id": set2, "op": "UPSERT", "parentId": seid, "clientUpdatedAt": ts(3),
             "payload": {"position": 1, "weightKg": 92.5, "reps": 6, "completedAt": ts(-3600 * 5 + 600)}},
            {"entity": "body_measurement", "id": bid, "op": "UPSERT", "clientUpdatedAt": ts(4),
             "payload": {"measuredAt": ts(-60), "weightKg": 80.5}},
        ]
        r = api(R, "POST", "/v1/sync/push", tok(), {"changes": changes})
        expect_status(r, 200, "sync push")
        res = r.json()["results"]
        expect(len(res) == 5 and all(x["status"] == "applied" for x in res), f"push 결과: {[(x['id'][:8], x['status'], x.get('code')) for x in res]}")
        r = api(R, "POST", "/v1/sync/push", tok(), {"changes": changes})
        expect(all(x["status"] == "applied" for x in r.json()["results"]), "같은 push 를 다시 보내도 멱등이어야 함")
        pulled, since = {}, 0
        for _ in range(20):
            p = api(R, "GET", f"/v1/sync/pull?since={since}", tok())
            expect_status(p, 200, "sync pull")
            pj = p.json()
            for c in pj["changes"]:
                pulled[c["id"]] = c
            since = pj["nextSince"]
            if not pj["hasMore"]:
                break
        for what, i in (("앱이 PUT 한 세션", R.need("session_id")), ("push 한 세션", sid), ("push 한 세트", set1), ("체중", bid)):
            expect(i in pulled, f"sync pull(since=0)에 {what}({i[:8]})가 없음")
        R.ctx["sync_session_id"], R.ctx["body_id"] = sid, bid
        R.ctx["sync_se_id"], R.ctx["sync_set_ids"] = seid, (set1, set2)
        R.ctx["sync_squat"], R.ctx["sync_ts_base"] = squat, now
    R.run("app.sync_push_then_pull", sync_flow)

    def sync_reorder_flow():
        # position 만 뒤집어 다시 push 하면 GET 세션의 종목 안 세트 순서가 바뀐다
        sid, seid = R.need("sync_session_id"), R.need("sync_se_id")
        set1, set2 = R.need("sync_set_ids")
        now = R.need("sync_ts_base")
        ts = lambda d=0: (now + timedelta(seconds=d)).strftime("%Y-%m-%dT%H:%M:%S.000Z")  # noqa: E731
        def set_ids():
            g = api(R, "GET", f"/v1/sessions/{sid}", tok())
            expect_status(g, 200, "sync 세션 상세")
            return [x["id"] for x in g.json()["exercises"][0]["sets"]]
        expect(set_ids() == [set1, set2], f"처음 세트 순서가 [set1, set2] 여야 함: {set_ids()}")
        changes = [
            {"entity": "workout_set", "id": set1, "op": "UPSERT", "parentId": seid, "clientUpdatedAt": ts(100),
             "payload": {"position": 1, "weightKg": 90.0, "reps": 8, "completedAt": ts(-3600 * 5 + 300)}},
            {"entity": "workout_set", "id": set2, "op": "UPSERT", "parentId": seid, "clientUpdatedAt": ts(101),
             "payload": {"position": 0, "weightKg": 92.5, "reps": 6, "completedAt": ts(-3600 * 5 + 600)}},
        ]
        r = api(R, "POST", "/v1/sync/push", tok(), {"changes": changes})
        expect_status(r, 200, "sync reorder push")
        expect(all(x["status"] == "applied" for x in r.json()["results"]), f"reorder push 결과: {r.json()['results']}")
        expect(set_ids() == [set2, set1], f"position 을 뒤집은 뒤 세트 순서가 [set2, set1] 여야 함: {set_ids()}")
    R.run("app.sync_reorder_positions", sync_reorder_flow)

    def read_back():
        sid = R.need("session_id")
        l = api(R, "GET", "/v1/sessions?limit=20", tok())
        expect_status(l, 200, "세션 목록")
        ids = [s["id"] for s in l.json()]
        expect(sid in ids and R.need("sync_session_id") in ids, f"세션 목록에 기록한 세션이 없음: {ids}")
        g = api(R, "GET", f"/v1/sessions/{sid}", tok())
        expect_status(g, 200, "세션 상세")
        expect(g.json()["planSeq"] == 1, "세션의 planSeq 가 유지되지 않음")
        last = api(R, "GET", f"/v1/exercises/{R.need('squat_id')}/last", tok())
        expect(last.status in (200, 204), f"/exercises/{{id}}/last: {last.status}")
    R.run("app.sessions_list_and_get", read_back)

    def stats():
        squat = R.need("squat_id")
        rec = api(R, "GET", f"/v1/exercises/{squat}/records", tok())
        expect_status(rec, 200, "records")
        rj = rec.json()
        expect(rj.get("bestWeight") and rj["bestWeight"]["weightKg"] >= 100, f"records.bestWeight 에 기록한 100kg 이 없음: {rj.get('bestWeight')}")
        pr = api(R, "GET", f"/v1/exercises/{squat}/progress", tok())
        expect_status(pr, 200, "progress")
        pj = pr.json()
        expect(len(pj["points"]) >= 1, f"progress.points 가 비어 있음: {pj}")
        cmp = api(R, "GET", f"/v1/sessions/{R.need('session_id')}/comparison", tok())
        expect_status(cmp, 200, "comparison")
    R.run("app.stats_records_progress", stats)

    def misc():
        t = tok()
        expect_status(api(R, "GET", "/v1/me/settings", t), 200, "settings")
        s = api(R, "PUT", "/v1/me/settings", t, {"weightUnit": "KG", "defaultRestSec": 120})
        expect_status(s, 200, "settings 저장")
        expect(s.json().get("exerciseUnits") == {}, f"settings 응답에 exerciseUnits(빈 객체)가 없음: {s.text[:200]}")
        eu = "00000000-0000-4000-8000-000000000001"
        s2 = api(R, "PUT", "/v1/me/settings", t, {"exerciseUnits": {eu: "LB"}})
        expect_status(s2, 200, "종목별 단위 저장")
        expect(s2.json().get("exerciseUnits") == {eu: "LB"}, f"exerciseUnits 병합 결과가 다름: {s2.text[:200]}")
        s3 = api(R, "PUT", "/v1/me/settings", t, {"exerciseUnits": {eu: None}})
        expect(s3.json().get("exerciseUnits") == {}, f"exerciseUnits null 삭제가 안 됨: {s3.text[:200]}")
        expect_status(api(R, "PUT", "/v1/me/settings", t, {"exerciseUnits": {eu: "STONE"}}), 400, "잘못된 종목 단위")
        b = api(R, "GET", "/v1/body/measurements", t)
        expect_status(b, 200, "체중 목록")
        expect(any(m["id"] == R.need("body_id") for m in b.json()), "sync 로 올린 체중이 /v1/body/measurements 에 없음")
        expect_status(api(R, "GET", "/v1/deletion-requests/count", t), 200, "삭제 요청 개수")
        expect_status(api(R, "GET", "/v1/imports", t), 200, "가져오기 기록")
        mi = api(R, "GET", "/v1/mcp-info", t)
        expect_status(mi, 200, "mcp-info")
        expect(mi.json()["mcpUrl"] == R.public + "/mcp", f"/v1/mcp-info mcpUrl={mi.json()['mcpUrl']} 기대 {R.public}/mcp")
        ex = api(R, "GET", "/v1/export.json", t, timeout=120)
        expect_status(ex, 200, "export.json")
        sch = R.http.get("/v1/public/schema/import.json")
        expect_status(sch, 200, "공개 import 스키마")
    R.run("app.settings_body_export_mcpinfo", misc)


# =============================================================================================
# 점검: OAuth 등록·흐름
# =============================================================================================
def c_oauth(R):
    user, pw = R.need("username", "password")

    def reg_variants():
        cases = [
            ("ChatGPT(client_secret_post)", {"client_name": "ChatGPT", "redirect_uris": [CHATGPT_REDIRECT],
                                            "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
                                            "token_endpoint_auth_method": "client_secret_post"}, "client_secret_post"),
            ("ChatGPT(none)", {"client_name": "ChatGPT", "redirect_uris": [CHATGPT_REDIRECT],
                               "grant_types": ["authorization_code", "refresh_token"], "token_endpoint_auth_method": "none"}, "none"),
            ("ChatGPT(scope=openid email 같은 모르는 범위)", {"client_name": "ChatGPT", "redirect_uris": [CHATGPT_REDIRECT],
                                                    "token_endpoint_auth_method": "client_secret_post", "scope": "openid email profile offline_access"}, "client_secret_post"),
            ("ChatGPT(scope=fitlog.read fitlog.write)", {"client_name": "ChatGPT", "redirect_uris": [CHATGPT_REDIRECT],
                                                         "scope": "fitlog.read fitlog.write", "token_endpoint_auth_method": "client_secret_basic"}, "client_secret_basic"),
            ("Claude(none)", {"client_name": "Claude", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none",
                              "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"]}, "none"),
            ("client_name 없음", {"redirect_uris": [CLAUDE_REDIRECT]}, "none"),
            ("localhost http redirect(Inspector/Gemini CLI)", {"client_name": "Inspector", "redirect_uris": ["http://localhost:6274/oauth/callback"],
                                                              "token_endpoint_auth_method": "none"}, "none"),
            ("redirect_uris 여러 개 + 알 수 없는 필드", {"client_name": "X", "redirect_uris": [CHATGPT_REDIRECT, CLAUDE_REDIRECT],
                                                    "application_type": "web", "contacts": ["a@b.c"], "logo_uri": "https://x.example/l.png",
                                                    "software_id": "abc", "jwks_uri": "https://x.example/jwks"}, "none"),
        ]
        for label, payload, want_method in cases:
            r = oauth_register(R, payload)
            expect(r.status in (200, 201), f"등록 거절됨 [{label}]: HTTP {r.status} {r.text[:300]}")
            j = r.json()
            expect(j.get("client_id"), f"[{label}] client_id 없음")
            expect(j.get("redirect_uris") == payload["redirect_uris"], f"[{label}] redirect_uris 에코 불일치: {j.get('redirect_uris')}")
            expect(j.get("token_endpoint_auth_method") == want_method, f"[{label}] token_endpoint_auth_method={j.get('token_endpoint_auth_method')} 기대 {want_method}")
            if want_method != "none":
                expect(j.get("client_secret"), f"[{label}] {want_method} 인데 client_secret 이 없음")
        return f"{len(cases)}가지 페이로드"
    R.run("oauth.register_chatgpt_claude_variants", reg_variants)

    def reg_bad():
        for label, payload in (("http(비 localhost) redirect", {"redirect_uris": ["http://evil.example/cb"]}),
                               ("redirect_uris 없음", {"client_name": "x"}),
                               ("fragment redirect", {"redirect_uris": ["https://a.example/cb#x"]}),
                               ("javascript: redirect", {"redirect_uris": ["javascript:alert(1)"]})):
            r = oauth_register(R, payload)
            expect(r.status == 400, f"[{label}] 400 기대, 실제 {r.status}: {r.text[:200]}")
            expect(r.json().get("error") in ("invalid_redirect_uri", "invalid_client_metadata"), f"[{label}] error={r.text[:200]}")
        r = R.http.post("/oauth/register", raw="not json", headers={"Content-Type": "application/json"})
        expect(r.status == 400, f"깨진 JSON 은 400 기대, 실제 {r.status}")
    R.run("oauth.register_rejects_bad_input", reg_bad)

    def authz_errors():
        r = oauth_register(R, {"client_name": "E", "redirect_uris": [CHATGPT_REDIRECT]})
        cid = r.json()["client_id"]
        _, ch = new_pkce()
        base = {"response_type": "code", "client_id": cid, "redirect_uri": CHATGPT_REDIRECT, "state": "s1"}

        def az(extra, drop=()):
            p = {**base, **extra}
            for k in drop:
                p.pop(k, None)
            return R.http.get("/oauth/authorize?" + urllib.parse.urlencode(p))
        nopk = az({}, drop=())
        expect(nopk.status in (302, 303) and "error=invalid_request" in nopk.h("location", ""), f"PKCE 없는 요청은 invalid_request 리다이렉트: {nopk.status} {nopk.h('location')}")
        badm = az({"code_challenge": ch, "code_challenge_method": "plain"})
        expect(badm.status in (302, 303) and "error=invalid_request" in badm.h("location", ""), f"plain PKCE 거절 기대: {badm.status} {badm.h('location')}")
        badres = az({"code_challenge": ch, "code_challenge_method": "S256", "resource": "https://other.example/mcp"})
        expect(badres.status in (302, 303) and "invalid_target" in badres.h("location", ""), f"잘못된 resource → invalid_target 기대: {badres.status} {badres.h('location')}")
        badru = az({"code_challenge": ch, "code_challenge_method": "S256", "redirect_uri": "https://evil.example/cb"})
        expect(badru.status == 400 and not badru.h("location"), f"등록 안 된 redirect_uri 는 리다이렉트 없이 400: {badru.status} {badru.h('location')}")
        badc = az({"code_challenge": ch, "code_challenge_method": "S256", "client_id": "nope"})
        expect(badc.status == 400, f"모르는 client_id 는 400: {badc.status}")
    R.run("oauth.authorize_validation", authz_errors)

    def login_wrong_password():
        r = oauth_register(R, {"client_name": "E", "redirect_uris": [CHATGPT_REDIRECT]})
        cid = r.json()["client_id"]
        _, ch = new_pkce()
        b = Http(R.args.base_url)
        page = b.get("/oauth/authorize?" + urllib.parse.urlencode({
            "response_type": "code", "client_id": cid, "redirect_uri": CHATGPT_REDIRECT, "code_challenge": ch,
            "code_challenge_method": "S256", "state": "x"}), use_cookies=True)
        form = parse_forms(page.text).forms[0]
        data = {i["name"]: i["value"] for i in form["inputs"] if i["name"] and i["type"] == "hidden"}
        data.update({"username": user, "password": "totally-wrong"})
        r2 = b.post(form["action"], form=data, use_cookies=True)
        expect(r2.status == 401, f"틀린 비밀번호는 로그인 페이지 다시(401) 기대, 실제 {r2.status}")
        expect(not r2.h("location"), "틀린 비밀번호인데 리다이렉트됨")
    R.run("oauth.login_form_rejects_wrong_password", login_wrong_password)

    def flows():
        # A: ChatGPT 식(client_secret_post, resource 지정). 재시작 뒤 확인용으로 상태 파일에 저장한다
        a = oauth_connect(R, {"client_name": "ChatGPT", "redirect_uris": [CHATGPT_REDIRECT],
                              "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
                              "token_endpoint_auth_method": "client_secret_post"},
                          "client_secret_post", user, pw, CHATGPT_REDIRECT, resource=R.public + "/mcp",
                          scope="fitlog.read fitlog.write")
        expect("fitlog.write" in a["scope"], f"쓰기 허용했는데 scope={a['scope']}")
        R.ctx["mcp_a"] = a
        # B: Claude 식(none, resource 없음)
        b = oauth_connect(R, {"client_name": "Claude", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                          "none", user, pw, CLAUDE_REDIRECT)
        R.ctx["mcp_b"] = b
        # C: client_secret_basic 으로 토큰 교환
        c = oauth_connect(R, {"client_name": "Basic", "redirect_uris": [CHATGPT_REDIRECT], "token_endpoint_auth_method": "client_secret_basic"},
                          "client_secret_basic", user, pw, CHATGPT_REDIRECT)
        R.ctx["mcp_c"] = c
        # D: 읽기만 허용한 연결
        d = oauth_connect(R, {"client_name": "ReadOnly", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                          "none", user, pw, CLAUDE_REDIRECT, allow_write=False)
        expect("fitlog.write" not in d["scope"], f"읽기만 허용했는데 scope={d['scope']}")
        R.ctx["mcp_d"] = d
    R.run("oauth.full_flows(chatgpt_post/claude_none/basic/readonly)", flows)

    def write_box():
        expect(not R.ctx.get("write_checkbox_outside_form"),
               "동의 페이지의 '기록 추가·수정 허용' 체크박스(name=write)가 <form> 밖에 있어 브라우저가 제출하지 않음 → "
               "사용자가 허용해도 연결은 항상 fitlog.read 만 받아 쓰기 도구가 전부 '권한 없음'")
    R.run("oauth.consent_write_checkbox_is_inside_form", write_box)

    def code_rules():
        c = R.need("mcp_c")
        # 같은 코드를 다시 쓰면 invalid_grant (그리고 그 연결의 토큰이 폐기됨 — 그래서 C 연결로 확인)
        r = token_request(R, {"grant_type": "authorization_code", "code": c["code"], "redirect_uri": c["redirect_uri"],
                              "code_verifier": c["verifier"]}, c["auth_method"], c["client_id"], c["client_secret"])
        expect(r.status == 400 and r.json().get("error") == "invalid_grant", f"코드 재사용 → invalid_grant 기대: {r.status} {r.text[:200]}")
        # 틀린 code_verifier
        a = R.need("mcp_a")
        v, ch = new_pkce()
        q, loc, st, _ = oauth_login_and_consent(R, a["client_id"], a["redirect_uri"], user, pw, challenge=ch)
        r = token_request(R, {"grant_type": "authorization_code", "code": q["code"], "redirect_uri": a["redirect_uri"],
                              "code_verifier": new_pkce()[0]}, "client_secret_post", a["client_id"], a["client_secret"])
        expect(r.status == 400 and r.json().get("error") == "invalid_grant", f"틀린 code_verifier → invalid_grant 기대: {r.status} {r.text[:200]}")
        r = token_request(R, {"grant_type": "password", "username": "x", "password": "y"}, "none", a["client_id"])
        expect(r.status == 400 and r.json().get("error") == "unsupported_grant_type", f"unsupported_grant_type 기대: {r.status} {r.text[:200]}")
    R.run("oauth.token_endpoint_rules", code_rules)

    def refresh():
        c = R.need("mcp_c")
        r = token_request(R, {"grant_type": "refresh_token", "refresh_token": c["refresh"]}, c["auth_method"], c["client_id"], c["client_secret"])
        c_d = None
        # 코드 재사용 점검에서 C 연결 토큰이 폐기됐을 수 있으므로, 새 연결(E)로 회전·재사용을 확인한다
        e = oauth_connect(R, {"client_name": "Rot", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                          "none", user, pw, CLAUDE_REDIRECT)
        r1 = token_request(R, {"grant_type": "refresh_token", "refresh_token": e["refresh"]}, "none", e["client_id"])
        expect_status(r1, 200, "refresh_token 교환")
        j = r1.json()
        expect(j["refresh_token"] != e["refresh"] and j["access_token"] != e["access"], "리프레시 회전(새 토큰) 안 됨")
        expect(mcp_rpc(R, j["access_token"], "initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}}).status == 200,
               "갱신된 액세스 토큰으로 MCP 호출 실패")
        R.ctx["reuse_oauth"] = (e["refresh"], e["client_id"])
        _ = c_d, r
    R.run("oauth.refresh_rotation_and_reuse_detection", refresh)


def c_weekday_incident(R):
    """요일 사고 회귀: 같은 프로그램을 요일 없이 다시 시작해도 요일을 이어받고, 중복 진행은 DUPLICATE_ACTIVE 로 보인다.
    (contracts/v1.2/instance-weekdays.md 6·8절). 데이터는 이 점검 계정(끝에서 정리) 안에서만 만든다."""
    st = {}

    def conn():
        if "sid" not in st:
            wc = oauth_connect(R, {"client_name": "WeekdayIncident", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                               "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
            st["conn"] = wc
            st["sid"], _ = mcp_init(R, wc["access"])
        return st["conn"]["access"], st["sid"]

    def call(name, args):
        t, sid = conn()
        return tool_ok(R, t, sid, name, args)

    def run():
        defn = call("get_program", {"templateKey": "upper-lower-4day"})["program"]["definition"]
        nd = json.loads(json.dumps(defn))
        nd["name"] = f"E2E 요일사고 {secrets.token_hex(3)}"
        for k in ("id", "templateKey"):
            nd.pop(k, None)
        keys = [d["key"] for d in nd["days"]]
        expect(len(keys) == 4, f"4일 정의가 아님: {keys}")
        for d in nd["days"]:
            d.pop("weekday", None)  # 요일 없음
        made = call("create_program", {"definition": nd})
        expect(made.get("status") == "SAVED", f"create_program 이 저장되지 않음: {made}")
        mine = api(R, "GET", "/v1/programs?source=MINE", R.need("app_access")).json()
        pid = next(p["id"] for p in mine if p["name"] == nd["name"])
        # 밀기(SHIFT)는 미래 시작일을 첫 회차 날짜로 그대로 쓴다(요일과 무관). 첫 회차 요일(UPPER_A=월)과 맞도록 월요일에 시작한다
        today = datetime.now(timezone.utc).date()
        mon1 = today + timedelta(days=7 - today.weekday() + 7)
        mon2 = mon1 + timedelta(days=7)
        start_args = {"program": {"id": pid}, "startDate": mon1.strftime("%Y-%m-%d"),
                      "tz": "Asia/Seoul", "oneRm": {"bench": 80, "squat": 100, "ohp": 50, "row": 70, "rdl": 110, "leg_press": 200, "hip_thrust": 100},
                      # 앞 케이스들이 남긴 1RM 기록 때문에 처방 검사에 걸릴 수 있다. 이 케이스는 요일·중복·날짜만 본다
                      "override": {"reason": "e2e 요일 사고 회귀"}}
        first = call("start_program", start_args)
        id1 = first["instanceId"]
        expect(first.get("status") == "SAVED", f"첫 시작이 저장되지 않음: {first}")
        expect("DUPLICATE_ACTIVE" not in [w.get("code") for w in first.get("warnings", [])], "첫 시작에 DUPLICATE_ACTIVE 경고가 나옴")
        want = dict(zip(keys, ["MON", "TUE", "THU", "FRI"]))
        call("edit_program_instance", {"instanceId": id1, "weekdays": want})
        # 같은 프로그램을 요일 없이 다시 시작(AI 가 새로 시작한 사고 재현)
        # 시작일을 달리해 같은 요청의 멱등 재전송이 되지 않게 한다
        second = call("start_program", {**start_args, "startDate": mon2.strftime("%Y-%m-%d")})
        id2 = second["instanceId"]
        expect(id2 != id1, f"두 번째 시작이 새 진행을 만들지 않음: {id1}")
        dup = [w for w in second.get("warnings", []) if w.get("code") == "DUPLICATE_ACTIVE"]
        expect(dup, f"두 번째 시작 응답에 DUPLICATE_ACTIVE 경고가 없음: {second.get('warnings')}")
        expect(id1 in dup[0].get("instanceIds", []), f"DUPLICATE_ACTIVE 가 이전 진행 id 를 담지 않음: {dup[0]}")
        insts = {i["id"]: i for i in call("list_program_instances", {"status": "ACTIVE"})["instances"]}
        expect(id2 in insts and id1 in insts, "list_program_instances 에 두 진행이 없음")
        expect(insts[id2].get("weekdays") == want, f"새 진행이 요일을 이어받지 않음: {insts[id2].get('weekdays')} != {want}")
        expect(id1 in insts[id2].get("sameProgramActive", []) and id2 in insts[id1].get("sameProgramActive", []),
               f"sameProgramActive 가 서로를 가리키지 않음: {insts[id2].get('sameProgramActive')} / {insts[id1].get('sameProgramActive')}")
        plan = call("get_plan", {"instanceId": id2, "count": 8})["plan"]
        expect(len(plan) >= 4, f"get_plan 행이 모자람: {len(plan)}")
        missing = [p.get("planSeq") for p in plan if not p.get("expectedDate")]
        expect(not missing, f"get_plan 행에 expectedDate 가 없음(SHIFT 예상 날짜 미구현?): planSeq {missing}")
        days = [datetime.strptime(p["expectedDate"], "%Y-%m-%d").date() for p in plan]
        gaps = [(b - a).days for a, b in zip(days, days[1:])]
        # 월·화·목·금: 연속한 하루 간격은 월→화(1일)뿐이어야 한다. 모든 행이 연이은 날(전부 1일 간격)이면 요일이 안 쓰인 것
        expect(any(g != 1 for g in gaps), f"expectedDate 가 모든 행에서 연속한 날짜임(요일 무시): {[p['expectedDate'] for p in plan]}")
        wd = {d.weekday() for d in days}
        expect(wd <= {0, 1, 3, 4}, f"expectedDate 요일이 월·화·목·금이 아님: {sorted(wd)} {[p['expectedDate'] for p in plan]}")
        return f"새 진행 요일 {insts[id2].get('weekdays')}, 간격 {gaps}"
    R.run("weekday_incident.restart_keeps_weekdays_warns_duplicate_and_plan_dates", run)


def c_reuse_after_grace(R):
    """유예 시간(60초)이 지난 뒤 회전된 옛 리프레시 토큰을 쓰면 거절돼야 한다(탈취 대응)."""
    def f():
        old_app, _, _ = R.need("reuse_app")
        old_oauth, cid = R.need("reuse_oauth")
        wait = R.args.reuse_grace_wait
        if wait > 0:
            time.sleep(wait)
        r = R.http.post("/v1/auth/refresh", json_body={"refreshToken": old_app})
        expect(r.status == 401, f"유예 지난 뒤 앱 옛 리프레시 토큰 재사용은 401 기대, 실제 {r.status}")
        r = token_request(R, {"grant_type": "refresh_token", "refresh_token": old_oauth}, "none", cid)
        expect(r.status == 400 and r.json().get("error") == "invalid_grant", f"유예 지난 뒤 OAuth 옛 리프레시 토큰 재사용은 invalid_grant 기대: {r.status} {r.text[:200]}")
    R.run("security.refresh_reuse_detected_after_grace", f)


# =============================================================================================
# 점검: MCP 프로토콜 / 도구
# =============================================================================================
def mcp_protocol(R):
    a = R.need("mcp_a")

    def init_versions():
        for ver in ("2025-06-18", "2025-03-26"):
            sid, res = mcp_init(R, a["access"], ver)
            expect(res["protocolVersion"] == ver, f"initialize({ver}) 응답 protocolVersion={res['protocolVersion']}")
            expect("tools" in res["capabilities"], f"capabilities 에 tools 없음: {res['capabilities']}")
            expect("prompts" in res["capabilities"], f"capabilities 에 prompts 없음: {res['capabilities']}")
            expect(res["serverInfo"]["name"], "serverInfo.name 없음")
            expect(res.get("instructions"), "instructions 없음")
            tools = mcp_list_tools(R, a["access"], sid, ver)
            expect(len(tools) >= len(EXPECTED_TOOLS), f"{ver} 세션에서 tools/list 가 {len(tools)}개")
        sid, _ = mcp_init(R, a["access"], "2025-06-18")
        R.ctx["mcp_sid"] = sid
        # 새 세션을 한 번 더 열어 둔다: 서버가 모르는 프로토콜 버전을 주면 최신으로 협상해야 한다
        r = mcp_rpc(R, a["access"], "initialize", {"protocolVersion": "2099-01-01", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})
        expect(r.json()["result"]["protocolVersion"] in ("2025-06-18", "2025-03-26"), "모르는 버전에 대한 협상 결과 이상")
    R.run("mcp.initialize_both_protocol_versions", init_versions)

    def list_tools():
        sid = R.need("mcp_sid")
        tools = mcp_list_tools(R, a["access"], sid)
        names = [t["name"] for t in tools]
        R.ctx["_tools_by_name"] = {t["name"]: t for t in tools}
        missing = [n for n in EXPECTED_TOOLS if n not in names]
        extra = [n for n in names if n not in EXPECTED_TOOLS]
        dup = sorted({n for n in names if names.count(n) > 1})
        expect(not missing and not extra and not dup,
               f"tools/list 이름이 기대와 다름 — 빠진 도구: {missing or '없음'}, 기대에 없는 도구: {extra or '없음'}, 중복: {dup or '없음'} "
               f"(서버 {len(names)}개 / 기대 {len(EXPECTED_TOOLS)}개). 도구를 바꿨다면 e2e/run.py 의 EXPECTED_*_TOOLS 와 CALL_CASES 도 고칠 것")
        for t in tools:
            expect(t.get("description") and t.get("inputSchema", {}).get("type") == "object", f"{t['name']}: description/inputSchema 형식 이상")
            expect("outputSchema" in t, f"{t['name']}: outputSchema 선언 없음")
        return f"{len(names)}개"
    R.run("mcp.tools_list_exact", list_tools)

    def source_diff():
        src = server_tool_names()
        if src is None:
            return "서버 소스가 없어 건너뜀"
        missing = [n for n in src if n not in EXPECTED_TOOLS]
        extra = [n for n in EXPECTED_TOOLS if n not in src]
        expect(not missing and not extra, f"서버 소스의 도구와 e2e 기대 목록이 다름 — e2e 에 없는 도구: {missing or '없음'}, 소스에 없는 도구: {extra or '없음'}")
        return f"소스 {len(src)}개"
    R.run("mcp.tool_list_matches_server_source", source_diff)

    def session_edge():
        sid = R.need("mcp_sid")
        t = a["access"]
        r = mcp_rpc(R, t, "tools/list", {}, sid="not-a-valid-session")
        expect(r.status == 200 and "tools" in r.json().get("result", {}), f"모르는 세션 ID 도 처리(200) 기대, 실제 {r.status}: {r.text[:200]}")
        r = mcp_rpc(R, t, "tools/list", {})
        expect(r.status == 200 and "tools" in r.json().get("result", {}), f"세션 헤더 없는 tools/list 도 처리(200) 기대, 실제 {r.status}")
        r = mcp_rpc(R, t, "ping", {}, sid=sid)
        expect(r.status == 200 and r.json().get("result") == {}, f"ping: {r.status} {r.text[:100]}")
        r = mcp_rpc(R, t, "no/such/method", {}, sid=sid)
        expect(r.status == 200 and r.json().get("error", {}).get("code") == -32601, f"없는 메서드는 -32601: {r.text[:200]}")
        r = R.http.post("/mcp", headers={"Authorization": f"Bearer {t}", "Mcp-Session-Id": sid}, raw="{not json")
        expect(r.status == 400 and r.json().get("error", {}).get("code") == -32700, f"깨진 JSON 은 400/-32700: {r.status} {r.text[:200]}")
        g = R.http.get("/mcp", headers={"Authorization": f"Bearer {t}", "Accept": "text/event-stream"})
        expect(g.status == 405, f"GET /mcp 는 405 기대, 실제 {g.status}")
        # 세션 닫기(DELETE) 뒤에도 같은 세션 ID 는 계속 처리된다(인증은 Bearer 토큰)
        s2, _ = mcp_init(R, t)
        d = R.http.request("DELETE", "/mcp", headers={"Authorization": f"Bearer {t}", "Mcp-Session-Id": s2})
        expect(d.status in (200, 204), f"DELETE /mcp 기대 200/204, 실제 {d.status}")
        r = mcp_rpc(R, t, "tools/list", {}, sid=s2)
        expect(r.status == 200 and "tools" in r.json().get("result", {}), f"닫은 세션도 처리(200) 기대, 실제 {r.status}")
    R.run("mcp.session_and_jsonrpc_edge_cases", session_edge)

    def trace():
        g = R.http.get("/health/mcp-trace")
        if g.status == 404:
            return "추적 꺼짐(404) - MCP_TRACE=true 또는 비밀번호 로그인 서버에서만 점검"
        expect(g.status == 200, f"/health/mcp-trace 기대 200, 실제 {g.status}")
        rows = g.json().get("entries", [])
        methods = {e.get("rpcMethod") for e in rows}
        expect({"initialize", "tools/list"} <= methods, f"추적에 initialize/tools/list 행이 없음: {sorted(m for m in methods if m)}")
        init = next(e for e in rows if e.get("rpcMethod") == "initialize")
        expect(init.get("client") and init.get("authenticated") is True, f"initialize 행에 client/authenticated 없음: {init}")
        txt = g.text
        expect(a["access"] not in txt, "추적 응답에 액세스 토큰이 들어 있음")
        return f"{len(rows)}행"
    R.run("mcp.trace_endpoint_shows_requests", trace)

    # --- MCP prompts (contracts/v1.2/ai-program-prompt.md 3절)
    def prompts_list():
        sid = R.need("mcp_sid")
        r = mcp_rpc(R, a["access"], "prompts/list", {}, sid=sid)
        expect_status(r, 200, "prompts/list")
        res = r.json().get("result") or {}
        names = [p.get("name") for p in res.get("prompts", [])]
        expect("make_program" in names, f"prompts/list 에 make_program 없음: {r.text[:300]}")
    R.run("mcp.prompts_list", prompts_list)

    def prompts_get():
        sid = R.need("mcp_sid")
        r = mcp_rpc(R, a["access"], "prompts/get", {"name": "make_program", "arguments": {"goal": "근력", "days_per_week": "3"}}, sid=sid)
        expect_status(r, 200, "prompts/get")
        msgs = (r.json().get("result") or {}).get("messages") or []
        expect(msgs and msgs[0].get("role") == "user", f"prompts/get messages 형식 이상: {r.text[:300]}")
        text = msgs[0]["content"]["text"]
        expect("validate_program" in text and "preview_program" in text, "프롬프트 문구에 validate_program/preview_program 이 없음")
        bad = mcp_rpc(R, a["access"], "prompts/get", {"name": "no_such_prompt"}, sid=sid)
        expect(bad.json().get("error", {}).get("code") == -32602, f"없는 프롬프트는 -32602 기대: {bad.text[:200]}")
    R.run("mcp.prompts_get_make_program", prompts_get)


def schema_bad_args(schema):
    """inputSchema 에서 '명백히 잘못된' 인자를 만든다: 필수가 있으면 비우고, 없으면 enum/정수/문자열 타입을 깬다."""
    props = schema.get("properties", {})
    req = schema.get("required", [])
    variants = []
    if req:
        variants.append(("필수 인자 누락", {}))
        p = props.get(req[0], {})
        variants.append((f"{req[0]} 타입 오류", {**{k: "x" for k in req[1:]}, req[0]: 12345 if p.get("type") != "integer" else "abc"}))
    for name, p in props.items():
        if "enum" in p:
            variants.append((f"{name} 에 허용 안 되는 enum 값", {**({k: "x" for k in req}), name: "__BOGUS__"}))
            break
    for name, p in props.items():
        if p.get("type") in ("integer", "number"):
            variants.append((f"{name} 에 숫자 아닌 값", {**({k: "x" for k in req}), name: "abc"}))
            break
    if not variants:
        variants.append(("arguments 가 객체가 아님", "not-an-object"))
    return variants


class CallCtx:
    """도구 호출 사례가 서로 만든 데이터를 이어 쓰기 위한 보관소"""
    pass


def build_call_cases(R, cc):
    """도구 이름 → 유효한 인자를 돌려주는 함수. 도구가 하나 늘면 여기에도 사례를 추가해야 한다(없으면 점검 실패)."""
    suffix = secrets.token_hex(3)
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    # 미래 시작일(SHIFT 기본): 첫 회차가 그날로 잡혀야 한다. 시간대 차이를 피하려 +7일
    next_week = (datetime.now(timezone.utc) + timedelta(days=7)).strftime("%Y-%m-%d")
    cases = {}
    cases["get_profile"] = lambda: {}
    cases["search_exercises"] = lambda: {"query": "스쿼트", "limit": 5}
    cases["list_programs"] = lambda: {"source": "TEMPLATE"}
    cases["get_program"] = lambda: {"templateKey": "stronglifts-5x5"}
    cases["validate_program"] = lambda: {"definition": cc.definition}
    cases["list_program_instances"] = lambda: {"status": "ACTIVE"}
    cases["get_plan"] = lambda: {"instanceId": cc.instance_id, "count": 2}
    cases["list_sessions"] = lambda: {"from": "2020-01-01", "to": "2099-12-31", "limit": 10}
    cases["get_session"] = lambda: {"id": cc.session_id}
    cases["get_exercise_records"] = lambda: {"exerciseId": cc.exercise_id}
    cases["get_exercise_progress"] = lambda: {"exerciseId": cc.exercise_id}
    cases["get_training_summary"] = lambda: {"from": (datetime.now(timezone.utc) - timedelta(days=90)).strftime("%Y-%m-%d"), "to": today}
    cases["get_body_measurements"] = lambda: {"from": "2020-01-01", "to": "2099-12-31"}
    cases["list_deletion_requests"] = lambda: {"status": "PENDING"}
    cases["search"] = lambda: {"query": "스쿼트"}
    cases["fetch"] = lambda: {"id": f"session:{cc.session_id}"}
    # v1.2 ai-exercise-unit: exercises[].unit 과 최상위 exerciseUnits 로 종목 단위(LB)를 함께 지정한다
    cc.import_unit_ex_id = str(uuid.uuid4())
    cc.import_unit_top_id = str(uuid.uuid4())
    cases["import_bundle"] = lambda: {"bundle": {"schemaVersion": 1, "note": "e2e", "bodyMeasurements": [
        {"measuredAt": (datetime.now(timezone.utc) - timedelta(days=20)).strftime("%Y-%m-%dT%H:%M:%SZ"), "weightKg": 81.2}],
        "exercises": [
            {"id": cc.import_unit_ex_id, "nameKo": f"E2E 가져오기 머신 {suffix}", "type": "MACHINE", "primaryMuscle": "BACK", "unit": "LB"},
            {"id": cc.import_unit_top_id, "nameKo": f"E2E 가져오기 레버 {suffix}", "type": "MACHINE", "primaryMuscle": "CHEST"}],
        "exerciseUnits": {cc.import_unit_top_id: "LB"}}}
    cases["create_program"] = lambda: {"definition": cc.new_definition}
    # 맨몸 사다리 템플릿: 사다리·시간 세트·총 반복(코어 슬롯)을 한 번에 쓴다. slotChoices 로 코어 종목(크런치)을 고른다
    cases["start_program"] = lambda: {"program": {"templateKey": "bodyweight-ladder-3day"}, "startDate": next_week,
                                      "weekdays": {"A": "TUE"}, "durationWeeks": 12, "onEnd": {"type": "FINISH"},
                                      "slotChoices": {"core": "019b76da-4000-7000-8000-000000000042"}}
    cases["log_session"] = lambda: {"session": {
        "startedAt": (datetime.now(timezone.utc) - timedelta(days=10)).strftime("%Y-%m-%dT%H:%M:%SZ"), "tz": "Asia/Seoul",
        "exercises": [{"exercise": {"id": cc.exercise_id}, "sets": [{"weightKg": 110, "reps": 5}, {"weightKg": 110, "reps": 5, "rpe": 8}]}]}}
    cases["log_body_weight"] = lambda: {"measuredAt": (datetime.now(timezone.utc) - timedelta(days=30)).strftime("%Y-%m-%dT%H:%M:%SZ"), "weightKg": 79.9}
    cases["log_body_measurement"] = lambda: {"measuredAt": (datetime.now(timezone.utc) - timedelta(days=35)).strftime("%Y-%m-%dT%H:%M:%SZ"),
                                             "weightKg": 79.5, "bodyFatPct": 18.5, "skeletalMuscleKg": 34.2,
                                             "bodyFatMassKg": 14.7, "leanBodyMassKg": 64.8, "visceralFatLevel": 6, "bmrKcal": 1720}
    cases["log_one_rm"] = lambda: {"exerciseName": "스쿼트", "reps": 5, "sourceWeightKg": 100,
                                   "measuredAt": (datetime.now(timezone.utc) - timedelta(days=3)).strftime("%Y-%m-%dT%H:%M:%SZ")}
    cases["get_strength_summary"] = lambda: {}
    cases["recommend_accessories"] = lambda: {"instanceId": cc.instance_id, "limit": 5}
    cases["get_fatigue"] = lambda: {"instanceId": cc.instance_id}
    cases["create_exercise"] = lambda: {"nameKo": f"E2E 특수 이두 {suffix}", "nameEn": f"E2E Special Biceps {suffix}", "type": "MACHINE", "primaryMuscle": "BICEPS", "unit": "LB"}
    cases["set_exercise_units"] = lambda: {"units": {cc.exercise_id: "LB"}}
    # v1.2 prescription-guard 1절: 라잉 레그컬식 구간 프로필을 넣고 null 로 지운다
    cases["set_exercise_weight_steps"] = lambda: {"steps": {cc.exercise_id: {"unit": "KG", "mode": "SEGMENTS", "segments": [{"from": 15, "to": 50, "step": 5}, {"from": 60, "to": 170, "step": 10}]}}}
    # v1.2 start-from-1rm: working 을 직접 준 키는 oneRm 보다 우선(105 유지), 응답에 nextSession 이 온다
    cases["adjust_program_instance"] = lambda: {"instanceId": cc.instance_id, "working": {"squat": 105}, "oneRm": {"bench": 100},
                                                  # 스쿼트 1RM(약 117kg) 기준 105kg×5는 한계를 넘어 override 없이는 막힌다(prescription-guard.md 2절)
                                                  "override": {"reason": "e2e: 사용자가 이 무게를 원함"}}
    cases["get_program_analysis"] = lambda: {"instanceId": cc.instance_id, "sessions": 5}
    # v1.2 2단계(program-history.md 4절): 인스턴스 가지로 호출한다(프로그램 가지는 별도 테스트)
    cases["get_change_history"] = lambda: {"instanceId": cc.instance_id, "limit": 10}
    cases["preview_program"] = lambda: {"templateKey": "stronglifts-5x5", "oneRm": {"squat": 100, "bench": 70, "row": 60, "ohp": 45, "deadlift": 120}}

    def restore_args():
        # adjust_program_instance 사례가 만든 ADJUST 변경(아직 안 되돌린 것)을 되돌린다
        ch = api(R, "GET", f"/v1/program-instances/{cc.instance_id}/changes", R.need("app_access")).json()
        adj = next((c for c in ch if c["kind"] == "ADJUST" and not c.get("revertedBy")), None)
        expect(adj, f"되돌릴 ADJUST 변경이 없음: {[c['kind'] for c in ch]}")
        # 이전 값도 지금 1RM 기준으로는 무거울 수 있어 override 로 넘긴다(차단 검사 경로는 서버 테스트가 확인)
        return {"instanceId": cc.instance_id, "changeId": adj["id"], "override": {"reason": "e2e: 사용자가 되돌리기를 원함"}}
    cases["restore_change"] = restore_args

    def own_program_id():
        mine = api(R, "GET", "/v1/programs?source=MINE", R.need("app_access")).json()
        return next(p["id"] for p in mine if p["name"] == cc.new_definition["name"])
    cases["update_program"] = lambda: {"programId": own_program_id(), "definition": cc.new_definition, "name": cc.new_definition["name"]}
    # 같은 종목으로 교체해 상태는 그대로 두고 호출 경로(정의 교체)만 확인한다
    cases["edit_program_instance"] = lambda: {"instanceId": cc.instance_id, "swap": {"liftKey": "squat", "exerciseId": cc.exercise_id},
                                              "override": {"reason": "e2e: 사용자가 이 무게를 원함"}}
    tomorrow = (datetime.now(timezone.utc) + timedelta(days=1)).strftime("%Y-%m-%d")
    cases["schedule_workout"] = lambda: {"workout": {"plannedDate": tomorrow, "title": "E2E 하체", "items": [
        {"exercise": {"name": "스쿼트"}, "restSec": 180, "sets": [
            {"targetWeightKg": 80, "targetReps": 12},
            {"targetWeightKg": 100, "targetReps": 10, "targetRepsMax": 12, "targetRir": 3}]}]}}
    cases["list_scheduled_workouts"] = lambda: {"from": tomorrow, "to": tomorrow}
    cases["skip_scheduled_workout"] = lambda: {"id": cc.scheduled_id, "skipped": True}
    cases["list_locations"] = lambda: {}
    cases["list_exercise_machines"] = lambda: {"exerciseId": cc.exercise_id}
    cases["search_gyms"] = lambda: {"query": "헬스장", "near": {"lat": 37.5665, "lng": 126.978}, "radiusM": 3000}
    # 새로 만들기 → 기구 upsert(단계 포함) → 같은 이름으로 수정 → removeMachines 는 호출 뒤 검증에서 이어서 한다
    cases["save_location"] = lambda: {"name": "e2e 짐박스", "makeCurrent": True, "place": {"address": "서울 강남구 e2e로 1"},
                                      "machines": [{"name": "라잉 레그컬", "kind": "PIN", "exerciseIds": [cc.exercise_id],
                                                    "emptyWeightKg": 12.5, "loadBasis": "PER_SIDE",
                                                    "weightSteps": {"mode": "SEGMENTS", "segments": [{"from": 15, "to": 50, "step": 5}, {"from": 60, "to": 170, "step": 10}]}},
                                                   # 기구 1단계: 한 종목에 기구 두 개
                                                   {"name": "핀 레그컬", "kind": "PIN", "exerciseIds": [cc.exercise_id]}]}
    cases["request_deletion"] = lambda: {"entity": "session", "id": cc.session_id, "reason": "e2e 점검용 삭제 요청"}
    # 기구 5단계: 내 종목(기구 이름이 든 예전 종목)을 만들어 기본 종목 id 로 합치자고 요청한다
    cases["request_exercise_merge"] = lambda: {"fromExerciseName": cc.merge_from_name, "intoExerciseId": cc.exercise_id,
                                               "reason": "e2e 점검용: 기구별로 따로 만든 종목 정리"}
    cases["list_merge_requests"] = lambda: {}
    # session-edit.md: 앱이 기록한 세션(cc.session_id)의 첫 세트 무게 정정. 먼저 dryRun 으로 부르고 사후 검증에서 적용한다
    def edit_sessions_args():
        s = tool_ok(R, R.need("mcp_j")["access"], R.need("mcp_j_sid"), "get_session", {"id": cc.session_id})["session"]
        st = s["exercises"][0]["sets"][0]
        cc.edit_set = {"sessionId": cc.session_id, "setId": st["id"], "old": st.get("weightKg"), "new": (st.get("weightKg") or 0) + 2.5}
        return {"dryRun": True, "edits": [{"sessionId": cc.session_id, "sets": [{"setId": st["id"], "weightKg": cc.edit_set["new"]}]}]}
    cases["edit_sessions"] = edit_sessions_args
    return cases


# 호출 순서: 데이터를 만드는 쓰기 도구를 먼저, 그 값을 읽는 조회 도구를 나중에
CALL_ORDER = ["get_profile", "search_exercises", "list_programs", "get_program", "validate_program", "create_program",
              "create_exercise", "start_program", "list_program_instances", "get_plan", "adjust_program_instance",
              "get_program_analysis", "update_program", "edit_program_instance", "restore_change", "get_change_history", "preview_program", "log_session", "log_body_weight", "log_body_measurement", "log_one_rm", "get_strength_summary", "recommend_accessories", "get_fatigue", "import_bundle", "set_exercise_units", "set_exercise_weight_steps", "save_location", "list_locations", "list_exercise_machines", "search_gyms", "request_exercise_merge", "list_merge_requests", "schedule_workout", "list_scheduled_workouts",
              "skip_scheduled_workout", "list_sessions", "get_session", "edit_sessions", "get_exercise_records",
              "get_exercise_progress", "get_training_summary", "get_body_measurements", "request_deletion", "list_deletion_requests", "search", "fetch"]


# =============================================================================================
# AI 처방 프롬프트 REST (contracts/v1.2/ai-program-prompt.md 1절)
# =============================================================================================
def c_ai_prompt(R):
    tok = lambda: R.need("app_access")  # noqa: E731

    def program_prompt():
        body = {"mode": "MCP", "goal": "STRENGTH", "daysPerWeek": 3, "weeks": 12}
        r = api(R, "POST", "/v1/ai/program-prompt", tok(), json_body=body)
        expect_status(r, 200, "POST /v1/ai/program-prompt")
        j = r.json()
        expect(j.get("mode") == "MCP" and j.get("version") and j.get("chars") == len(j.get("text", "")), f"응답 필드 이상: {r.text[:300]}")
        expect("validate_program" in j["text"], "MCP 모드 문구에 validate_program 이 없음")
        expect(j.get("included") == {"oneRm": False, "gym": False, "programs": False}, f"MCP 모드 included 는 모두 false: {j.get('included')}")
        jm = api(R, "POST", "/v1/ai/program-prompt", tok(), json_body={**body, "mode": "JSON"})
        expect_status(jm, 200, "POST /v1/ai/program-prompt (JSON)")
        expect(jm.json()["text"].rstrip().endswith("내 요청: 위 조건으로 프로그램을 만들어 줘."), "JSON 모드 문구 끝이 이상함")
        bad = api(R, "POST", "/v1/ai/program-prompt", tok(), json_body={**body, "daysPerWeek": 9})
        expect(bad.status == 400 and bad.json().get("error", {}).get("code") == "VALIDATION_FAILED", f"검증 실패 400 기대: {bad.status} {bad.text[:200]}")
    R.run("ai.program_prompt_rest", program_prompt)

    def import_prompt():
        r = api(R, "GET", "/v1/ai/import-prompt?tz=Asia/Seoul&today=2026-12-02", tok())
        expect_status(r, 200, "GET /v1/ai/import-prompt")
        j = r.json()
        expect(j["text"].rstrip().endswith("내 요청:") and "{SCHEMA_URL}" not in j["text"] and "/v1/public/schema/import.json" in j["text"],
               f"import 문구 채우기 이상: {j['text'][-200:]}")
        expect(j.get("chars") == len(j["text"]) and j.get("version"), "chars/version 이상")
    R.run("ai.import_prompt_rest", import_prompt)



def mcp_tools(R):
    b = R.need("mcp_b")
    state = {}
    cc = CallCtx()
    tools = R.ctx.get("_tools_by_name") or {}

    def prep():
        sid, _ = mcp_init(R, b["access"])
        R.ctx["mcp_b_sid"] = sid
        listed = mcp_list_tools(R, b["access"], sid)
        R.ctx["_tools_by_name"] = {t["name"]: t for t in listed}
        # 앱 쪽 흐름에서 만든 데이터를 이어 쓴다
        cc.instance_id = R.need("instance_id")
        cc.session_id = R.need("session_id")
        cc.exercise_id = R.need("squat_id")
        defn = tool_ok(R, b["access"], sid, "get_program", {"templateKey": "stronglifts-5x5"})["program"]["definition"]
        cc.definition = defn
        nd = json.loads(json.dumps(defn))
        nd["name"] = f"E2E 프로그램 {secrets.token_hex(3)}"
        for k in ("id", "templateKey"):
            nd.pop(k, None)
        cc.new_definition = nd
    R.run("mcp.tools.prepare_context", prep)

    cases = build_call_cases(R, cc)

    def coverage():
        names = list((R.ctx.get("_tools_by_name") or {}).keys()) or EXPECTED_TOOLS
        no_case = [n for n in names if n not in cases or n not in CALL_ORDER]
        stale = [n for n in cases if n not in names]
        expect(not no_case, f"호출 사례(CALL_CASES/CALL_ORDER)가 없는 도구: {no_case} — 새 도구는 e2e 에 호출 사례를 추가해야 함")
        expect(not stale, f"서버에 없는데 호출 사례만 있는 도구: {stale}")
        # 사례의 인자가 inputSchema 필수 필드를 다 채우는지(스키마 기준) 확인은 호출 직전에 한다
    R.run("mcp.tools.every_tool_has_a_call_case", coverage)

    # 쓰기 호출 제한(토큰당 분당 20회)에 걸리지 않도록 set_exercise_weight_steps 는 별도 연결(G)로 부른다
    def g_conn():
        if "mcp_g" not in R.ctx:
            gc = oauth_connect(R, {"client_name": "WeightSteps", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                               "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
            gsid, _ = mcp_init(R, gc["access"])
            R.ctx["mcp_g"], R.ctx["mcp_g_sid"] = gc, gsid
        return R.ctx["mcp_g"], R.ctx["mcp_g_sid"]

    # save_location 은 호출이 여러 번(만들기·수정·삭제 요청)이라 또 다른 연결(H)로 부른다
    def h_conn():
        if "mcp_h" not in R.ctx:
            hc = oauth_connect(R, {"client_name": "Locations", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                               "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
            hsid, _ = mcp_init(R, hc["access"])
            R.ctx["mcp_h"], R.ctx["mcp_h_sid"] = hc, hsid
        return R.ctx["mcp_h"], R.ctx["mcp_h_sid"]

    # 기구 2단계: log_session 의 machine·create_exercise 가드 호출은 쓰기가 여러 번이라 또 다른 연결(I)로 부른다
    def i_conn():
        if "mcp_i" not in R.ctx:
            ic = oauth_connect(R, {"client_name": "Machines", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                               "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
            isid, _ = mcp_init(R, ic["access"])
            R.ctx["mcp_i"], R.ctx["mcp_i_sid"] = ic, isid
        return R.ctx["mcp_i"], R.ctx["mcp_i_sid"]

    # 기구 5단계 합치기 요청은 쓰기 호출이 여러 번(요청·재요청·잘못된 인자)이라 또 다른 연결(J)로 부른다
    def j_conn():
        if "mcp_j" not in R.ctx:
            jc = oauth_connect(R, {"client_name": "Merges", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                               "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
            jsid, _ = mcp_init(R, jc["access"])
            R.ctx["mcp_j"], R.ctx["mcp_j_sid"] = jc, jsid
        return R.ctx["mcp_j"], R.ctx["mcp_j_sid"]

    def make(name):
        def f():
            sid = R.need("mcp_b_sid")
            conn = b
            if name == "edit_sessions":
                conn, sid = j_conn()
            if name == "request_exercise_merge":
                conn, sid = j_conn()
                if not getattr(cc, "merge_from_name", None):
                    cc.merge_from_name = f"e2e MAG 랫풀다운 {secrets.token_hex(3)}"
                    mk = api(R, "POST", "/v1/exercises", R.need("app_access"), {
                        "id": str(uuid.uuid4()), "nameKo": cc.merge_from_name, "type": "MACHINE", "primaryMuscle": "LATS", "secondaryMuscles": []})
                    expect(mk.status == 201, f"합치기 원본 종목 만들기: {mk.status} {mk.text[:200]}")
            if name in ("set_exercise_weight_steps", "restore_change"):
                conn, sid = g_conn()
            if name == "save_location":
                conn, sid = h_conn()
            if name == "list_merge_requests":
                conn, sid = j_conn()
            args = cases[name]()
            schema = (R.ctx["_tools_by_name"].get(name) or {}).get("inputSchema", {})
            missing_req = [k for k in schema.get("required", []) if k not in args]
            expect(not missing_req, f"e2e 호출 사례가 inputSchema 필수 인자 {missing_req} 를 빠뜨림")
            if name == "search_gyms":
                # 카카오 키가 없는 환경에선 PLACE_SEARCH_NOT_CONFIGURED 오류가 정상, 키가 있으면 items 배열을 돌려준다
                r, j = mcp_call_tool(R, conn["access"], sid, name, args)
                expect_status(r, 200, "search_gyms 호출")
                res = j["result"]
                if res.get("isError") is True:
                    err = (res.get("structuredContent") or {}).get("error")
                    expect(err in ("PLACE_SEARCH_NOT_CONFIGURED", "PLACE_SEARCH_FAILED"), f"search_gyms 오류 코드: {res}")
                    if err == "PLACE_SEARCH_NOT_CONFIGURED":
                        cfg = api(R, "GET", "/v1/places/config", R.need("app_access"))
                        expect_status(cfg, 200, "places/config")
                        expect(cfg.json() == {"search": False, "map": cfg.json().get("map")}, f"places/config: {cfg.json()}")
                        s503 = api(R, "GET", "/v1/places/search?query=%ED%97%AC%EC%8A%A4", R.need("app_access"))
                        expect_status(s503, 503, "키 없는 places/search")
                        expect(s503.json()["error"]["code"] == "PLACE_SEARCH_NOT_CONFIGURED", f"places/search 오류: {s503.text[:200]}")
                else:
                    expect(isinstance(res.get("structuredContent", {}).get("items"), list), f"search_gyms items 없음: {res}")
                state[name] = res.get("structuredContent")
                return
            sc = tool_ok(R, conn["access"], sid, name, args)
            if name == "edit_program_instance":
                # contracts/v1.2/instance-weekdays.md 2절: 일정만 바꾸는 호출(weekdays·skipPolicy). 쓰기 한도(분당 20) 때문에 다른 연결(G)로 부른다
                gc, gsid = g_conn()
                sched = tool_ok(R, gc["access"], gsid, name, {"instanceId": cc.instance_id, "weekdays": {"A": "TUE"}, "skipPolicy": "SHIFT"})
                sch = sched.get("schedule") or {}
                expect(sch.get("skipPolicy") == "SHIFT" and (sch.get("weekdays") or {}).get("A") == "TUE" and isinstance(sch.get("upcoming"), list),
                       f"edit_program_instance 일정만: schedule={json.dumps(sched, ensure_ascii=False)[:300]}")
            if name == "create_exercise":
                expect(sc.get("status") == "SAVED", f"create_exercise status={sc.get('status')}: {json.dumps(sc, ensure_ascii=False)[:300]}")
                # unit: LB 가 get_profile.exerciseUnits 에 반영된다
                found = tool_ok(R, b["access"], sid, "search_exercises", {"query": args["nameKo"], "limit": 5})
                ex = next((e for e in found.get("exercises", []) if e.get("nameKo") == args["nameKo"]), None)
                expect(ex, f"create_exercise 로 만든 종목을 검색에서 못 찾음: {json.dumps(found, ensure_ascii=False)[:300]}")
                units = tool_ok(R, b["access"], sid, "get_profile", {}).get("exerciseUnits", {})
                expect(units.get(ex["id"]) == "LB", f"create_exercise unit=LB 가 get_profile.exerciseUnits 에 없음: {units}")
            if name in ("create_program", "start_program", "log_session", "log_body_weight", "log_body_measurement", "log_one_rm", "import_bundle"):
                expect(sc.get("status") == "SAVED", f"{name}: status={sc.get('status')} (SAVED 기대) {json.dumps(sc, ensure_ascii=False)[:400]}")
                expect(sc.get("importBatchId"), f"{name}: importBatchId 없음")
            if name == "import_bundle":
                units = tool_ok(R, b["access"], sid, "get_profile", {}).get("exerciseUnits", {})
                expect(units.get(cc.import_unit_ex_id) == "LB", f"exercises[].unit=LB 가 반영되지 않음: {units}")
                expect(units.get(cc.import_unit_top_id) == "LB", f"최상위 exerciseUnits LB 가 반영되지 않음: {units}")
            if name == "set_exercise_units":
                expect(sc.get("exerciseUnits", {}).get(cc.exercise_id) == "LB", f"set_exercise_units 결과에 LB 없음: {sc}")
                units = tool_ok(R, b["access"], sid, "get_profile", {}).get("exerciseUnits", {})
                expect(units.get(cc.exercise_id) == "LB", f"get_profile.exerciseUnits 에 LB 가 없음: {units}")
                # null 로 KG(기본)로 되돌린다
                back = tool_ok(R, b["access"], sid, "set_exercise_units", {"units": {cc.exercise_id: None}})
                expect(cc.exercise_id not in back.get("exerciseUnits", {}), f"null 로 되돌렸는데 남아 있음: {back}")
                units = tool_ok(R, b["access"], sid, "get_profile", {}).get("exerciseUnits", {})
                expect(cc.exercise_id not in units, f"get_profile.exerciseUnits 에 남아 있음: {units}")
            if name == "set_exercise_weight_steps":
                ch = sc.get("changed", {}).get(cc.exercise_id) or {}
                expect(ch.get("preview", [])[:3] == [15, 20, 25], f"set_exercise_weight_steps 미리보기 이상: {sc}")
                prof = tool_ok(R, conn["access"], sid, "get_profile", {}).get("exerciseWeightSteps", {})
                expect(cc.exercise_id in prof, f"get_profile.exerciseWeightSteps 에 프로필이 없음: {prof}")
                back = tool_ok(R, conn["access"], sid, "set_exercise_weight_steps", {"steps": {cc.exercise_id: None}})
                expect(cc.exercise_id not in back.get("exerciseWeightSteps", {}), f"null 로 지웠는데 남아 있음: {back}")
            if name == "save_location":
                loc = sc["location"]
                expect(sc["created"] and sc["isCurrent"], f"save_location created/isCurrent: {json.dumps(sc, ensure_ascii=False)[:300]}")
                expect(loc["address"] == "서울 강남구 e2e로 1" and len(loc["machines"]) == 2, f"save_location 결과: {json.dumps(loc, ensure_ascii=False)[:300]}")
                expect(loc["machines"][0]["preview"][:3] == [15, 20, 25], f"기구 단계 미리보기: {loc['machines'][0]}")
                expect(loc["machines"][0].get("emptyWeightKg") == 12.5 and loc["machines"][0].get("loadBasis") == "PER_SIDE", f"빈 무게·표기: {loc['machines'][0]}")
                expect(all(cc.exercise_id in m["exerciseIds"] for m in loc["machines"]), f"한 종목 두 기구 연결: {loc['machines']}")
                # 이름으로 수정(보낸 필드만 바뀜, weightSteps null 은 단계 삭제) → 두 번째 기구 추가
                up = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "machines": [
                    {"name": "라잉 레그컬", "note": "3번 줄", "weightSteps": None}, {"name": "케이블 크로스오버", "kind": "CABLE", "addExerciseIds": [cc.exercise_id]}]})
                ms = {m["name"]: m for m in up["location"]["machines"]}
                expect(len(ms) == 3 and cc.exercise_id in ms["케이블 크로스오버"]["exerciseIds"] and ms["라잉 레그컬"]["id"] == loc["machines"][0]["id"], f"이름 upsert 가 같은 기구를 고치지 않음: {ms}")
                expect("weightSteps" not in ms["라잉 레그컬"] and ms["라잉 레그컬"]["note"] == "3번 줄" and cc.exercise_id in ms["라잉 레그컬"]["exerciseIds"], f"병합 결과: {ms['라잉 레그컬']}")
                rm = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "removeMachines": ["케이블 크로스오버"]})
                expect([m["name"] for m in rm["location"]["machines"]] == ["라잉 레그컬", "핀 레그컬"], f"removeMachines 결과: {rm['location']['machines']}")
                # 장소 확장 묶음 2·3: 이 장소 기준 search_exercises atLocation, copyFromLocationId 복제
                se = tool_ok(R, conn["access"], sid, "search_exercises", {"query": "스쿼트", "limit": 100, "locationId": loc["id"]})
                hit = next((e for e in se["exercises"] if e["id"] == cc.exercise_id), None)
                expect(hit and hit.get("atLocation") == "MACHINE" and "라잉 레그컬" in hit.get("machineNames", []) and se["exercises"][0].get("atLocation") == "MACHINE",
                       f"search_exercises atLocation/machineNames: {json.dumps(hit, ensure_ascii=False)}")
                cp = tool_ok(R, conn["access"], sid, "save_location", {"copyFromLocationId": loc["id"], "name": "e2e 복제 짐"})
                cl = cp["location"]
                expect(cp["created"] and cl["id"] != loc["id"] and "address" not in cl and not cp.get("isCurrent"), f"copyFromLocationId 결과: {json.dumps(cp, ensure_ascii=False)[:300]}")
                expect([m["name"] for m in cl["machines"]] == ["라잉 레그컬", "핀 레그컬"] and not ({m["id"] for m in cl["machines"]} & {m["id"] for m in rm["location"]["machines"]})
                       and all(cc.exercise_id in m["exerciseIds"] for m in cl["machines"]), f"복제 기구(새 id·연결 유지): {cl['machines']}")
                expect(len(api(R, "GET", "/v1/locations", R.need("app_access")).json()) >= 2, "복제 뒤 장소 목록")
                # REST 로도 보인다
                rest = api(R, "GET", "/v1/locations", R.need("app_access")).json()
                mine = next((l for l in rest if l["id"] == loc["id"]), None)
                expect(mine and mine.get("address") == "서울 강남구 e2e로 1" and len(mine.get("machines", [])) == 2, f"REST /v1/locations 에 새 필드가 없음: {mine}")
                # 기구 4단계: ratioOverride 저장·응답(비바벨 종목 랫 풀다운), list_exercise_machines ratio, 바벨(스쿼트)은 비율 없음
                lat_id = "019b76da-4000-7000-8000-000000000028"
                rt = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "machines": [
                    {"name": "e2e 해머 랫", "kind": "PLATE_LOADED", "exerciseIds": [lat_id], "ratioOverride": 0.9},
                    {"name": "라잉 레그컬", "ratioOverride": 1.1}]})
                rms = {m["name"]: m for m in rt["location"]["machines"]}
                expect(rms["e2e 해머 랫"].get("ratioOverride") == 0.9 and rms["라잉 레그컬"].get("ratioOverride") == 1.1, f"ratioOverride 저장: {rms}")
                lm = tool_ok(R, conn["access"], sid, "list_exercise_machines", {"exerciseId": lat_id})
                hm = next((m for m in lm["machines"] if m["name"] == "e2e 해머 랫"), None)
                expect(hm and hm.get("ratio", {}).get("source") == "MANUAL" and hm["ratio"].get("value") == 0.9, f"list_exercise_machines ratio(MANUAL 0.9): {json.dumps(lm, ensure_ascii=False)[:400]}")
                sq = tool_ok(R, conn["access"], sid, "list_exercise_machines", {"exerciseId": cc.exercise_id})
                expect(all("ratio" not in m for m in sq["machines"]) and "baseMachine" not in sq, f"바벨 종목은 비율 없음: {json.dumps(sq, ensure_ascii=False)[:300]}")
                bad = mcp_call_tool(R, conn["access"], sid, "save_location", {"id": loc["id"], "machines": [{"name": "e2e 해머 랫", "ratioOverride": 5}]})
                expect(bad[1].get("result", {}).get("isError") is True, f"ratioOverride 범위 밖은 오류: {bad[1]}")
                clr = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "machines": [
                    {"name": "e2e 해머 랫", "ratioOverride": None}, {"name": "라잉 레그컬", "ratioOverride": None}]})
                expect(all("ratioOverride" not in m for m in clr["location"]["machines"]), f"ratioOverride null 은 지움: {clr['location']['machines']}")
                lm2 = tool_ok(R, conn["access"], sid, "list_exercise_machines", {"exerciseId": lat_id})
                expect(all(m.get("ratio", {}).get("source") != "MANUAL" for m in lm2["machines"]), f"지운 뒤 MANUAL 이 남음: {lm2}")
                # AI 기구 등록 보완: dumbbellRange 펼침·상태, 기구 brand·isoLateral, 점검 목록(reviewItems)·unlinked, 앱의 verify
                dr = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "dumbbellRange": {"fromKg": 2, "toKg": 40, "stepKg": 2, "extra": [45]},
                    "machines": [{"name": "e2e TORQUE LINE Low Row", "kind": "PLATE_LOADED", "brand": "Torque", "isoLateral": True}]})
                dl = dr["location"]
                expect(len(dl["dumbbells"]) == 21 and dl["dumbbells"][-1] == 45 and dl["dumbbellsStatus"] == "COMPLETE", f"dumbbellRange 펼침: {dl['dumbbells']} {dl.get('dumbbellsStatus')}")
                tq = next((m for m in dl["machines"] if m["name"] == "e2e TORQUE LINE Low Row"), None)
                expect(tq and tq.get("brand") == "Torque" and tq.get("isoLateral") is True and tq.get("source") == "AI" and tq.get("verified") is False, f"기구 brand·isoLateral·source: {tq}")
                codes = {r["code"] for r in dl["reviewItems"]}
                expect({"MACHINE_UNLINKED", "MACHINES_UNVERIFIED", "ISO_LATERAL_NO_SINGLE"} <= codes, f"reviewItems 코드: {codes}")
                un = next((u for u in dr["unlinked"] if u["name"] == "e2e TORQUE LINE Low Row"), None)
                expect(un and un["machineId"] == tq["id"] and un["suggestions"] and "시티드 로우" in un["suggestions"][0]["name"], f"unlinked 후보(시티드 로우): {dr['unlinked']}")
                bothrange = mcp_call_tool(R, conn["access"], sid, "save_location", {"id": loc["id"], "dumbbells": [10], "dumbbellRange": {"fromKg": 2, "toKg": 4, "stepKg": 2}})
                expect(bothrange[1].get("result", {}).get("isError") is True, f"dumbbells 와 dumbbellRange 는 같이 못 씀: {bothrange[1]}")
                rest2 = next(l for l in api(R, "GET", "/v1/locations", R.need("app_access")).json() if l["id"] == loc["id"])
                expect({r["code"] for r in rest2["reviewItems"]} == codes and rest2["platesAssumed"] == "STANDARD", f"REST reviewItems·platesAssumed: {rest2.get('reviewItems')}")
                vf = api(R, "POST", f"/v1/locations/{loc['id']}/machines/verify", R.need("app_access"), {"all": True})
                expect(vf.status == 200 and all(m["verified"] for m in vf.json()["machines"])
                       and "MACHINES_UNVERIFIED" not in {r["code"] for r in vf.json()["reviewItems"]}, f"machines/verify all: {vf.status} {vf.text[:300]}")
                # AI 기구 등록 보완 2: equipmentStatus·machinesStatus 와 PER_ARM 왕복
                es = tool_ok(R, conn["access"], sid, "save_location", {"id": loc["id"], "equipment": ["BARBELL", "MACHINE"], "equipmentStatus": "COMPLETE",
                    "machines": [{"name": "e2e MTS 로우", "kind": "PLATE_LOADED", "isoLateral": True, "loadBasis": "PER_ARM"}]})["location"]
                mts = next((m for m in es["machines"] if m["name"] == "e2e MTS 로우"), None)
                expect(es["equipmentStatus"] == "COMPLETE" and es["machinesStatus"] in ("PARTIAL", "COMPLETE") and mts and mts.get("loadBasis") == "PER_ARM",
                       f"equipmentStatus·PER_ARM 왕복: {es.get('equipmentStatus')} {es.get('machinesStatus')} {mts}")
                rest3 = next(l for l in api(R, "GET", "/v1/locations", R.need("app_access")).json() if l["id"] == loc["id"])
                expect(rest3["equipmentStatus"] == "COMPLETE" and any(m.get("loadBasis") == "PER_ARM" for m in rest3["machines"]), f"REST equipmentStatus·PER_ARM: {rest3.get('equipmentStatus')}")
                # 삭제 요청(gym_location)
                dq =tool_ok(R, conn["access"], sid, "request_deletion", {"entity": "gym_location", "id": loc["id"], "reason": "e2e 점검용 삭제 요청"})
                expect(dq["status"] == "PENDING" and dq["request"]["entity"] == "gym_location", f"gym_location 삭제 요청: {dq}")
            if name == "list_locations":
                expect(any(l.get("machines") for l in sc.get("locations", [])), f"list_locations 에 기구가 있는 장소가 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
                expect(sc.get("currentLocationId"), "list_locations currentLocationId 없음")
            if name == "list_exercise_machines":
                names = [m.get("name") for m in sc.get("machines", [])]
                expect(names == ["라잉 레그컬", "핀 레그컬"], f"list_exercise_machines 기구(position 순): {json.dumps(sc, ensure_ascii=False)[:400]}")
                expect(sc.get("location", {}).get("name") == "e2e 짐박스" and sc.get("exercise", {}).get("id") == cc.exercise_id,
                       f"list_exercise_machines 장소·종목: {json.dumps(sc, ensure_ascii=False)[:300]}")
                expect(sc["machines"][0].get("emptyWeightKg") == 12.5 and sc["machines"][0].get("loadBasis") == "PER_SIDE"
                       and all(isinstance(m.get("isLastUsed"), bool) for m in sc["machines"]), f"list_exercise_machines 기구 필드: {json.dumps(sc['machines'], ensure_ascii=False)[:400]}")
                expect(isinstance(sc.get("otherLocations"), list), f"otherLocations 없음: {sc}")
                # 기구 2단계 log_session: 이름으로 기구 지정(성공) → 부분 일치 두 개(UNKNOWN_MACHINE) → CREATE_MACHINE
                ic, isid = i_conn()
                ex_ref = {"id": cc.exercise_id}
                def machine_session(day, machine, resolutions=None):
                    a = {"session": {"startedAt": f"2025-02-{day:02d}T10:00:00+09:00", "exercises": [
                        {"exercise": ex_ref, "machine": machine, "sets": [{"weightKg": 40, "reps": 10}]}]}}
                    if resolutions:
                        a["resolutions"] = resolutions
                    return tool_ok(R, ic["access"], isid, "log_session", a)
                ok = machine_session(3, {"name": "라잉 레그컬"})
                expect(ok.get("status") == "SAVED", f"log_session machine 이름: {json.dumps(ok, ensure_ascii=False)[:400]}")
                r0 = (ok.get("resolved") or [{}])[0]
                expect(r0.get("matchedBy") == "NAME" and r0.get("machine", {}).get("name") == "라잉 레그컬" and r0.get("machine", {}).get("locationName") == "e2e 짐박스",
                       f"log_session resolved: {json.dumps(ok.get('resolved'), ensure_ascii=False)}")
                amb = machine_session(4, {"name": "레그"})
                cf = next((c for c in amb.get("conflicts", []) if c.get("code") == "UNKNOWN_MACHINE"), None)
                expect(amb.get("status") == "NEEDS_RESOLUTION" and cf and len(cf.get("candidates", [])) == 2
                       and cf.get("allowed") == ["MAP_TO", "CREATE_MACHINE", "NO_MACHINE"], f"UNKNOWN_MACHINE: {json.dumps(amb, ensure_ascii=False)[:500]}")
                mk = machine_session(4, {"name": "e2e 새 기구"})
                cf2 = next((c for c in mk.get("conflicts", []) if c.get("code") == "UNKNOWN_MACHINE"), None)
                expect(mk.get("status") == "NEEDS_RESOLUTION" and cf2, f"새 기구 이름은 UNKNOWN_MACHINE: {json.dumps(mk, ensure_ascii=False)[:300]}")
                made = machine_session(4, {"name": "e2e 새 기구"}, {cf2["conflictId"]: {"action": "CREATE_MACHINE"}})
                r1 = (made.get("resolved") or [{}])[0]
                expect(made.get("status") == "SAVED" and r1.get("matchedBy") == "CREATED" and r1.get("machine", {}).get("name") == "e2e 새 기구",
                       f"CREATE_MACHINE: {json.dumps(made, ensure_ascii=False)[:400]}")
                again = tool_ok(R, b["access"], R.need("mcp_b_sid"), "list_exercise_machines", {"exerciseId": cc.exercise_id})
                expect("e2e 새 기구" in [m.get("name") for m in again.get("machines", [])] and any(m.get("isLastUsed") for m in again["machines"]),
                       f"CREATE_MACHINE 뒤 목록: {json.dumps(again.get('machines'), ensure_ascii=False)[:400]}")
                # 기구 3단계: 기구별 기록·추이(get_exercise_records.machines, machineName 필터)와 log_one_rm 의 machine 이름
                recs = tool_ok(R, b["access"], R.need("mcp_b_sid"), "get_exercise_records", {"exerciseId": cc.exercise_id})["records"]
                mnames = [m.get("machineName") for m in recs.get("machines", [])]
                expect("라잉 레그컬" in mnames and "e2e 새 기구" in mnames and "기구 미지정" in mnames,
                       f"get_exercise_records machines: {json.dumps(recs.get('machines'), ensure_ascii=False)[:500]}")
                only = tool_ok(R, b["access"], R.need("mcp_b_sid"), "get_exercise_records", {"exerciseId": cc.exercise_id, "machineName": "새 기구"})
                expect((only["records"].get("bestWeight") or {}).get("machineName") == "e2e 새 기구", f"machineName 필터: {json.dumps(only, ensure_ascii=False)[:400]}")
                miss = tool_ok(R, b["access"], R.need("mcp_b_sid"), "get_exercise_records", {"exerciseId": cc.exercise_id, "machineName": "없는기구"})
                expect(miss["records"].get("bestWeight") is None and "라잉 레그컬" in miss.get("note", ""), f"못 찾은 machineName: {json.dumps(miss, ensure_ascii=False)[:400]}")
                prog = tool_ok(R, b["access"], R.need("mcp_b_sid"), "get_exercise_progress", {"exerciseId": cc.exercise_id, "machineName": "라잉 레그컬", "from": "2020-01-01T00:00:00Z"})
                expect(len(prog["progress"]["points"]) >= 1 and all(p.get("machineName") == "라잉 레그컬" for p in prog["progress"]["points"]),
                       f"get_exercise_progress machineName: {json.dumps(prog, ensure_ascii=False)[:400]}")
                orm = tool_ok(R, ic["access"], isid, "log_one_rm", {"exerciseId": cc.exercise_id, "weightKg": 60, "machine": {"name": "라잉 레그컬"}})
                expect(orm.get("status") == "SAVED" and (orm.get("resolved") or [{}])[0].get("machine", {}).get("name") == "라잉 레그컬",
                       f"log_one_rm machine: {json.dumps(orm, ensure_ascii=False)[:400]}")
                orms = api(R, "GET", f"/v1/exercises/{cc.exercise_id}/one-rm", R.need("app_access")).json()
                expect(any(o.get("machineName") == "라잉 레그컬" and o.get("machineId") for o in orms), f"REST one-rm 의 machine: {orms}")
                rrest = api(R, "GET", f"/v1/exercises/{cc.exercise_id}/records?machineId=none", R.need("app_access")).json()
                expect(all(m.get("machineName") for m in rrest.get("machines", [])) and (rrest.get("bestWeight") or {}).get("machineId") is None,
                       f"REST records?machineId=none: {json.dumps(rrest, ensure_ascii=False)[:400]}")
                # 종목 생성 가드: '해머 랫풀다운' 은 새 종목이 아니라 랫 풀다운 + 기구
                g = tool_ok(R, ic["access"], isid, "create_exercise", {"nameKo": "해머 랫풀다운", "type": "MACHINE", "primaryMuscle": "LATS"})
                gc = next((c for c in g.get("conflicts", []) if c.get("code") == "EXERCISE_LOOKS_LIKE_MACHINE"), None)
                expect(g.get("status") == "NEEDS_RESOLUTION" and gc and gc.get("suggested", {}).get("exerciseId")
                       and gc.get("allowed") == ["USE_EXISTING_WITH_MACHINE", "CREATE_ANYWAY"], f"EXERCISE_LOOKS_LIKE_MACHINE: {json.dumps(g, ensure_ascii=False)[:500]}")
                # 장소 확장 묶음 1: 무게 표기 규칙(PER_SIDE 기구의 interpretedAs), 36시간 규칙, get_profile.currentLocation, list_sessions 장소 필터, previousCurrentLocationId
                ia = r0.get("interpretedAs") or {}
                expect(ia.get("loadBasis") == "PER_SIDE" and ia.get("emptyWeightKg") == 12.5 and "PER_SIDE" in ia.get("text", ""),
                       f"log_session interpretedAs: {json.dumps(r0, ensure_ascii=False)}")
                recent = tool_ok(R, ic["access"], isid, "log_session", {"session": {"startedAt": now_iso(-1800), "exercises": [
                    {"exercise": ex_ref, "sets": [{"weightKg": 40, "reps": 10}]}]}})
                expect(recent.get("status") == "SAVED", f"최근 세션(장소 생략): {json.dumps(recent, ensure_ascii=False)[:300]}")
                old = tool_ok(R, ic["access"], isid, "log_session", {"session": {"startedAt": "2025-01-10T10:00:00+09:00", "exercises": [
                    {"exercise": ex_ref, "sets": [{"weightKg": 40, "reps": 10}]}]}})
                expect(old.get("status") == "SAVED", f"오래된 세션(장소 생략): {json.dumps(old, ensure_ascii=False)[:300]}")
                prof = tool_ok(R, ic["access"], isid, "get_profile", {})
                cur = prof.get("currentLocation") or {}
                expect(cur.get("name") == "e2e 짐박스" and cur.get("machineCount", 0) >= 2 and prof.get("locationCount", 0) >= 1
                       and not ({"lat", "lng", "address"} & set(cur)), f"get_profile currentLocation: {json.dumps(prof, ensure_ascii=False)[:500]}")
                mine = tool_ok(R, ic["access"], isid, "list_sessions", {"locationName": "e2e 짐박스", "limit": 100})
                none = tool_ok(R, ic["access"], isid, "list_sessions", {"locationId": "none", "limit": 100})
                expect(mine.get("count", 0) >= 1 and all(x.get("locationName") == "e2e 짐박스" for x in mine["sessions"]),
                       f"list_sessions locationName: {json.dumps(mine, ensure_ascii=False)[:400]}")
                expect(any(x.get("date") == "2025-01-10" for x in none["sessions"]) and all("locationName" not in x for x in none["sessions"]),
                       f"오래된 세션은 장소 없음: {json.dumps(none, ensure_ascii=False)[:400]}")
                sess_one = tool_ok(R, ic["access"], isid, "get_session", {"id": mine["sessions"][0]["id"]})
                expect(sess_one.get("locationName") == "e2e 짐박스", f"get_session locationName: {json.dumps(sess_one, ensure_ascii=False)[:300]}")
                trip = tool_ok(R, ic["access"], isid, "save_location", {"name": "e2e 들른 곳", "makeCurrent": True})
                expect(trip.get("previousCurrentLocationId") == cur.get("id"), f"previousCurrentLocationId: {json.dumps(trip, ensure_ascii=False)[:300]}")
                tool_ok(R, ic["access"], isid, "save_location", {"id": cur["id"], "makeCurrent": True})
            if name == "start_program":
                # v1.2 start-from-1rm: oneRm 으로 시작하면 응답에 nextSession(세트별 처방)이 온다
                st = tool_ok(R, b["access"], sid, "start_program", {"program": {"templateKey": "stronglifts-5x5"}, "startDate": (datetime.now(timezone.utc) + timedelta(days=7)).strftime("%Y-%m-%d"),
                                                                    "oneRm": {"squat": 100, "bench": 70, "row": 60, "ohp": 45, "deadlift": 120}})
                ns = st.get("nextSession")
                expect(ns and ns["exercises"][0]["sets"][0]["weightKg"] == 80.0, f"start_program oneRm → nextSession: {json.dumps(st, ensure_ascii=False)[:400]}")
                # slotChoices 가 정의 사본에 들어가 계획에 종목이 나오고, 사다리·시간 세트·총 반복 필드가 계획에 실려 온다
                lst = api(R, "GET", "/v1/program-instances?status=ACTIVE", R.need("app_access")).json()
                inst = next((i for i in lst if i.get("name") == "맨몸 사다리 전신 3일"), None)
                expect(inst and inst.get("next"), f"start_program 으로 시작한 맨몸 사다리 인스턴스가 없음: {[i.get('name') for i in lst]}")
                # 첫 날 A 를 화요일로 정해 시작했으므로 첫 회차는 시작일부터 처음 오는 화요일(instance-weekdays.md 10절)
                nw = (datetime.now(timezone.utc) + timedelta(days=7)).date()
                next_week = (nw + timedelta(days=(1 - nw.weekday()) % 7)).strftime("%Y-%m-%d")
                expect(inst["next"].get("scheduledDate") == next_week,
                       f"SHIFT 미래 시작일: next.scheduledDate={inst['next'].get('scheduledDate')} (기대 {next_week})")
                plan = tool_ok(R, b["access"], sid, "get_plan", {"instanceId": inst["id"], "count": 2}).get("plan") or []
                expect(plan and plan[0].get("scheduledDate") == next_week and not plan[1].get("scheduledDate"),
                       f"get_plan 첫 회차만 시작일: {[p.get('scheduledDate') for p in plan]}")
                exs = {e["key"]: e for e in inst["next"]["exercises"]}
                expect(exs["core"].get("exerciseId") == "019b76da-4000-7000-8000-000000000042" and exs["core"].get("slot", {}).get("label") == "코어",
                       f"slotChoices 결과(core): {json.dumps(exs['core'], ensure_ascii=False)[:300]}")
                expect(exs["core"]["sets"][0].get("totalReps") == {"min": 30, "max": 60}, f"totalReps 모양: {exs['core']['sets']}")
                expect(exs["push"].get("ladder") == {"index": 0, "count": 3}, f"ladder 모양: {exs['push'].get('ladder')}")
                expect(exs["plank"]["sets"][0].get("targetDurationSec") == 20, f"targetDurationSec: {exs['plank']['sets'][0]}")
            if name == "log_one_rm":
                expect("tmSuggestions" in sc and "TM" in (sc.get("tmNotice") or ""), f"log_one_rm 응답에 tmSuggestions/tmNotice 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "get_strength_summary":
                sm = sc.get("summary") or {}
                expect(len(sm.get("lifts") or []) == 3, f"get_strength_summary lifts 3개 기대: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "recommend_accessories":
                expect(isinstance(sc.get("items"), list) and sc.get("count") == len(sc["items"]),
                       f"recommend_accessories items/count 기대: {json.dumps(sc, ensure_ascii=False)[:300]}")
                expect(all(k in it for it in sc["items"] for k in ("exerciseId", "nameKo", "muscle", "reason", "deficitSets")),
                       f"recommend_accessories 항목 필드 누락: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "get_fatigue":
                expect(set(sc) >= {"score", "level", "recommendDeload", "deloadPercent", "reasons", "suppressed"}
                       and isinstance(sc["reasons"], list) and sc["level"] in ("LOW", "MODERATE", "HIGH"),
                       f"get_fatigue 응답 필드 기대: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "schedule_workout":
                expect(sc.get("status") == "SAVED", f"schedule_workout status={sc.get('status')}: {json.dumps(sc, ensure_ascii=False)[:400]}")
                sw = sc.get("scheduledWorkouts") or []
                expect(sw and sw[0].get("id"), f"schedule_workout 응답에 scheduledWorkouts[0].id 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
                cc.scheduled_id = sw[0]["id"]
                # 완전히 같은 내용을 다시 보내면 멱등 재생(같은 묶음, created=false)
                again = tool_ok(R, b["access"], sid, name, args)
                expect(again.get("status") == "SAVED" and again.get("created") is False and again.get("importBatchId") == sc.get("importBatchId"),
                       f"같은 요청 재호출은 같은 묶음을 돌려주는 멱등 재생이어야 함: {json.dumps(again, ensure_ascii=False)[:300]}")
                # 같은 날짜+제목인데 내용이 다르면 중복 충돌로 저장하지 않는다
                other = json.loads(json.dumps(args))
                other["workout"]["items"][0]["sets"][0]["targetReps"] = 8
                dup = tool_ok(R, b["access"], sid, name, other)
                codes = [c.get("code") for c in dup.get("conflicts", [])]
                expect(dup.get("status") == "NEEDS_RESOLUTION" and "SCHEDULED_DUPLICATE" in codes,
                       f"같은 날짜+제목(내용 다름) 재호출은 NEEDS_RESOLUTION(SCHEDULED_DUPLICATE) 기대: {json.dumps(dup, ensure_ascii=False)[:300]}")
            if name == "list_scheduled_workouts":
                items = next((v for v in sc.values() if isinstance(v, list)), [])
                hit = [i for i in items if i.get("id") == cc.scheduled_id]
                expect(hit and hit[0].get("status") == "PLANNED", f"예정 운동 목록에 PLANNED 항목이 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "skip_scheduled_workout":
                expect(json.dumps(sc).count("SKIPPED") >= 1, f"skip_scheduled_workout 결과에 SKIPPED 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "list_sessions":
                expect(any(s.get("id") == cc.session_id for s in sc.get("sessions", sc.get("items", []))) or sc.get("count", 0) >= 1,
                       f"list_sessions 에 앱이 기록한 세션이 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "get_session":
                expect(sc["session"]["id"] == cc.session_id, "get_session 이 다른 세션을 돌려줌")
            if name == "edit_sessions":
                # dryRun 은 DB 를 안 바꾼다 → 같은 요청을 적용 → get_session 으로 세트 id 보존·무게 변경 확인 → 되돌림
                es = cc.edit_set
                expect(sc.get("status") == "DRY_RUN" and sc["changes"] and sc["changes"][0]["field"] == "weightKg",
                       f"edit_sessions dryRun: {json.dumps(sc, ensure_ascii=False)[:300]}")
                cur = tool_ok(R, conn["access"], sid, "get_session", {"id": es["sessionId"]})["session"]["exercises"][0]["sets"][0]
                expect(cur["id"] == es["setId"] and cur.get("weightKg") == es["old"], "edit_sessions dryRun 이 데이터를 바꿈")
                req = {"edits": [{"sessionId": es["sessionId"], "sets": [{"setId": es["setId"], "weightKg": es["new"]}]}]}
                ap = tool_ok(R, conn["access"], sid, "edit_sessions", req)
                expect(ap.get("status") == "APPLIED", f"edit_sessions 적용: {json.dumps(ap, ensure_ascii=False)[:300]}")
                cur = tool_ok(R, conn["access"], sid, "get_session", {"id": es["sessionId"]})["session"]["exercises"][0]["sets"][0]
                expect(cur["id"] == es["setId"] and cur.get("weightKg") == es["new"], f"edit_sessions 뒤 세트: {cur}")
                back = {"edits": [{"sessionId": es["sessionId"], "sets": [{"setId": es["setId"], "weightKg": es["old"]}]}]}
                expect(tool_ok(R, conn["access"], sid, "edit_sessions", back).get("status") == "APPLIED", "edit_sessions 되돌리기 실패")
            if name == "get_exercise_records":
                expect(sc["records"].get("bestWeight"), "get_exercise_records 에 bestWeight 없음")
            if name == "get_exercise_progress":
                expect(len(sc["progress"]["points"]) >= 1, "get_exercise_progress points 비어 있음")
            if name == "get_training_summary":
                expect(sc["sessionCount"] >= 1, f"훈련 요약 sessionCount={sc['sessionCount']}")
            if name == "get_body_measurements":
                expect(len(sc.get("measurements", sc.get("items", []))) >= 1, "체중 기록이 비어 있음")
            if name == "get_plan":
                expect(sc.get("plan") or sc.get("workouts") or sc.get("items") or sc, "get_plan 비어 있음")
            if name == "request_deletion":
                expect(sc["status"] == "PENDING", f"request_deletion status={sc['status']}")
            if name == "request_exercise_merge":
                rq = sc["request"]
                expect(sc["status"] == "PENDING" and sc["created"] is True and rq["status"] == "PENDING" and rq["source"] == "AI"
                       and rq["from"]["name"] == cc.merge_from_name and rq["into"]["id"] == cc.exercise_id and "sessions" in rq["counts"],
                       f"request_exercise_merge 결과: {json.dumps(sc, ensure_ascii=False)[:400]}")
                # DB 는 그대로: 원본 종목이 아직 보인다
                vis = api(R, "GET", "/v1/exercises?q=" + urllib.parse.quote(cc.merge_from_name), R.need("app_access")).json()
                expect(any(e["nameKo"] == cc.merge_from_name for e in vis), "승인 전에 원본 종목이 사라짐")
                again = tool_ok(R, conn["access"], sid, "request_exercise_merge", cases[name]())
                expect(again["created"] is False and again["request"]["id"] == rq["id"], "같은 원본 재요청은 기존 PENDING 을 돌려줘야 함")
                cc.merge_request_id = rq["id"]
            if name == "list_merge_requests":
                expect(any(x["id"] == cc.merge_request_id and x["status"] == "PENDING" for x in sc.get("requests", [])),
                       f"list_merge_requests 에 PENDING 요청이 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
                # 앱 승인 → DONE → 원본 종목은 숨고 별칭으로 이름이 일치 → 되돌리기
                ap = api(R, "POST", f"/v1/exercise-merges/{cc.merge_request_id}/approve", R.need("app_access"))
                expect(ap.status == 200 and ap.json()["status"] == "DONE" and ap.json().get("undoUntil"), f"합치기 승인: {ap.status} {ap.text[:300]}")
                done = tool_ok(R, conn["access"], sid, "list_merge_requests", {"status": "DONE"})
                expect(any(x["id"] == cc.merge_request_id for x in done["requests"]), "list_merge_requests status=DONE 에 승인한 요청이 없음")
                vis2 = api(R, "GET", "/v1/exercises?q=" + urllib.parse.quote(cc.merge_from_name), R.need("app_access")).json()
                expect(any(e["id"] == cc.exercise_id for e in vis2) and not any(e["nameKo"] == cc.merge_from_name for e in vis2),
                       "승인 뒤 원본 종목은 숨고 대상 종목이 별칭으로 검색되어야 함")
                un = api(R, "POST", f"/v1/exercise-merges/{cc.merge_request_id}/undo", R.need("app_access"))
                expect(un.status == 200 and un.json()["status"] == "UNDONE" and un.json()["skipped"] == 0, f"합치기 되돌리기: {un.status} {un.text[:300]}")
            if name == "list_deletion_requests":
                expect(sc.get("count", 0) >= 1, "삭제 요청 목록에 방금 만든 요청이 없음")
            if name == "get_program_analysis":
                expect(sc["analysis"]["lifts"] and "adherence" in sc["analysis"], f"get_program_analysis 결과: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "update_program":
                expect(sc["program"]["name"] == cc.new_definition["name"] and "activeInstanceIds" in sc["program"], f"update_program 결과: {json.dumps(sc, ensure_ascii=False)[:300]}")
            if name == "get_change_history":
                kinds = [c["kind"] for c in sc.get("changes", [])]
                expect("START" in kinds and "ADJUST" in kinds, f"get_change_history 에 START·ADJUST 기대: {kinds}")
                expect(all("definition" not in (c.get("before") or {}) and "definition" not in (c.get("after") or {}) for c in sc["changes"]),
                       "get_change_history 응답에 정의 본문이 들어 있음")
            if name == "preview_program":
                expect(len(sc.get("sessions", [])) == 6, f"preview_program 기본 6회차 기대: {len(sc.get('sessions', []))}")
                expect(sc["sessions"][0]["exercises"][0]["sets"][0].get("weightKg") == 80.0, f"preview_program 첫 세트 무게: {json.dumps(sc['sessions'][0], ensure_ascii=False)[:300]}")
                # 장소 확장 묶음 2 1-4: locationId 를 주면 그 장소에서 못 하는 종목(locationCheck)
                dl = api(R, "POST", "/v1/locations", R.need("app_access"), {"name": "e2e 덤벨짐", "equipment": ["DUMBBELL"]})
                expect(dl.status == 201, f"덤벨 장소 생성: {dl.status} {dl.text[:200]}")
                lc = tool_ok(R, conn["access"], sid, "preview_program", {**cases[name]() , "locationId": dl.json()["id"], "scenario": "ALL_SUCCESS", "count": 2}).get("locationCheck") or {}
                expect(lc.get("locationName") == "e2e 덤벨짐" and any(u.get("liftKey") == "squat" and u.get("reason") == "NO_EQUIPMENT" and u.get("missing") for u in lc.get("unavailable", [])),
                       f"preview_program locationCheck 에 스쿼트 기대: {json.dumps(lc, ensure_ascii=False)[:400]}")
                # 전체 날짜·페이지: weekdays + FIXED_DATE + count 16 → 16회차 모두 scheduledDate(월·목)
                fx = tool_ok(R, conn["access"], sid, "preview_program", {**cases[name](), "weekdays": {"A": "MON", "B": "THU"}, "skipPolicy": "FIXED_DATE", "count": 16, "startDate": (datetime.now(timezone.utc) + timedelta(days=7)).strftime("%Y-%m-%d")})
                fss = fx.get("sessions", [])
                expect(len(fss) == 16 and all(x.get("scheduledDate") for x in fss), f"preview_program FIXED_DATE 16회차 날짜 기대: {json.dumps(fss[:2], ensure_ascii=False)[:300]}")
                expect({datetime.strptime(x["scheduledDate"], "%Y-%m-%d").weekday() for x in fss} <= {0, 3}, "preview_program 날짜가 월·목이 아님")
                expect(fx.get("page", {}).get("nextFromSession") == 17 and fx.get("schedule", {}).get("skipPolicy") == "FIXED_DATE", f"preview_program page/schedule: {fx.get('page')} {fx.get('schedule')}")
                # 원판 보정(plate-loadout.md): 단계 없는 PLATE_LOADED 기구 + 장소 원판 2.5·5·10·20 → 77.5 는 75, LOCATION_PLATES + plateLoadout
                pl = tool_ok(R, conn["access"], sid, "save_location", {"name": "e2e 원판짐", "plates": [{"kg": 2.5}, {"kg": 5}, {"kg": 10}, {"kg": 20}],
                                                                       "machines": [{"name": "e2e 플레이트 스쿼트", "kind": "PLATE_LOADED", "loadBasis": "PER_SIDE", "exerciseIds": [cc.exercise_id]}]})
                pv = tool_ok(R, conn["access"], sid, "preview_program", {"templateKey": "stronglifts-5x5", "working": {"squat": 77.5, "bench": 60, "row": 50, "ohp": 40, "deadlift": 120},
                                                                         "locationId": pl["location"]["id"], "count": 1})
                psets = [s for e in pv["sessions"][0]["exercises"] if e.get("machine") for s in e["sets"] if s.get("stepSource") == "LOCATION_PLATES"]
                expect(psets and psets[0].get("weightKg") == 75.0 and psets[0].get("rawWeightKg") == 77.5 and psets[0].get("plateLoadout", {}).get("perSideKg") == [20.0, 10.0, 5.0, 2.5],
                       f"preview_program 원판 보정(LOCATION_PLATES·plateLoadout) 기대: {json.dumps(pv['sessions'][0]['exercises'][0], ensure_ascii=False)[:500]}")
            if name == "restore_change":
                expect(sc["instance"]["state"]["working"]["squat"] != 105, f"restore_change 뒤 squat 이 되돌려지지 않음: {sc['instance']['state']}")
                expect(sc.get("revertChangeId") and "증량" in sc.get("message", ""), f"restore_change 응답: {json.dumps(sc, ensure_ascii=False)[:300]}")
                ch = api(R, "GET", f"/v1/program-instances/{cc.instance_id}/changes", R.need("app_access")).json()
                expect(any(c["kind"] == "REVERT" and c["actor"] == "AI" for c in ch), f"REVERT(AI) 이력이 없음: {[(c['kind'], c['actor']) for c in ch]}")
            if name == "edit_program_instance":
                expect(sc["instance"]["state"]["working"]["squat"] == 105, f"edit_program_instance 뒤 상태 유지 기대: {sc['instance']['state']}")
            if name == "adjust_program_instance":
                expect(sc.get("overridden", {}).get("codes") == ["WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY"], f"override 기록 없음: {json.dumps(sc.get('overridden'), ensure_ascii=False)}")
                # override 없이 같은 값이면 막히고 아무것도 저장되지 않는다
                gc, gsid = g_conn()  # 쓰기 호출 제한 때문에 별도 연결
                r2, j2 = mcp_call_tool(R, gc["access"], gsid, name, {"instanceId": cc.instance_id, "working": {"squat": 107.5}})
                expect(r2.status == 200 and j2["result"]["isError"] is True and j2["result"]["structuredContent"]["error"] == "WORKING_WEIGHT_EXCEEDS_ESTIMATED_CAPACITY",
                       f"override 없는 무거운 조정이 막히지 않음: {r2.text[:300]}")
                expect(sc["instance"]["state"]["working"]["squat"] == 105, f"조정 결과: {sc['instance']['state']['working']}")
                ns = sc.get("nextSession")
                expect(ns and ns.get("exercises") and ns["exercises"][0].get("sets"), f"adjust_program_instance 응답에 nextSession 없음: {json.dumps(sc, ensure_ascii=False)[:300]}")
                # oneRm 만 준 키는 서버가 계산한다(스트롱리프트 workingPercent 0.8 × 100 = 80)
                expect(sc["instance"]["state"]["working"]["bench"] == 80, f"oneRm 변환: {sc['instance']['state']['working']}")
            state[name] = sc
        return f
    for n in CALL_ORDER:
        if n in cases:
            R.run(f"mcp.tool.{n}", make(n))

    # 읽기 전용 연결은 쓰기 도구를 못 쓴다
    def readonly():
        d = R.need("mcp_d")
        sid, _ = mcp_init(R, d["access"])
        prof = tool_ok(R, d["access"], sid, "get_profile", {})
        expect(isinstance(prof.get("exerciseUnits"), dict), f"get_profile 에 exerciseUnits 객체가 없음: {prof}")
        r, j = mcp_call_tool(R, d["access"], sid, "log_body_weight", {"measuredAt": now_iso(-5), "weightKg": 80})
        expect(r.status == 200 and j["result"]["isError"] is True, f"읽기 전용 연결이 쓰기 도구를 실행함: {r.text[:300]}")
    R.run("mcp.readonly_connection_cannot_write", readonly)

    # 잘못된 인자 → 500 이 아니라 도구 오류(또는 JSON-RPC 파라미터 오류)
    # 호출 제한(토큰당 분당 60회, 쓰기 20회)에 걸리지 않도록 쓰기 도구 절반은 별도 연결(F)로 호출한다
    def f_conn():
        fc = oauth_connect(R, {"client_name": "BadArgs", "redirect_uris": [CLAUDE_REDIRECT], "token_endpoint_auth_method": "none"},
                           "none", R.need("username"), R.need("password"), CLAUDE_REDIRECT)
        fsid, _ = mcp_init(R, fc["access"])
        R.ctx["mcp_f"], R.ctx["mcp_f_sid"] = fc, fsid
    R.run("mcp.tool_bad_args.prepare_second_connection", f_conn)

    def make_bad(name):
        def f():
            use_f = name in ("create_exercise", "adjust_program_instance", "update_program", "edit_program_instance", "request_deletion", "log_body_weight", "skip_scheduled_workout", "set_exercise_units")
            a = R.need("mcp_f" if use_f else "mcp_a")
            sid = R.need("mcp_f_sid" if use_f else "mcp_sid")
            if name in ("set_exercise_weight_steps", "restore_change"):
                a, sid = g_conn()
            if name == "save_location":
                a, sid = h_conn()
            if name in ("request_exercise_merge", "list_merge_requests", "edit_sessions"):
                a, sid = j_conn()
            schema = (R.ctx["_tools_by_name"].get(name) or {}).get("inputSchema", {})
            for label, bad in schema_bad_args(schema):
                r, j = mcp_call_tool(R, a["access"], sid, name, bad)
                expect(r.status == 200, f"{name} [{label}] HTTP {r.status} (200 + 도구 오류 기대): {r.text[:300]}")
                is_rpc_err = j is not None and "error" in j and j["error"].get("code") in (-32602, -32600)
                is_tool_err = j is not None and "result" in j and j["result"].get("isError") is True
                expect(is_rpc_err or is_tool_err, f"{name} [{label}] 잘못된 인자가 오류로 처리되지 않음: {r.text[:300]}")
                if is_tool_err:
                    expect(j["result"]["content"][0]["text"], f"{name} [{label}] 오류 메시지 비어 있음")
        return f
    for n in EXPECTED_TOOLS:
        R.run(f"mcp.tool_bad_args.{n}", make_bad(n))

    # 서버가 만든 데이터가 앱 REST 로도 보이는가(두 경로가 같은 DB 를 본다)
    def cross():
        t = R.need("app_access")
        conns = api(R, "GET", "/v1/me/ai-connections", t)
        expect_status(conns, 200, "AI 연결 목록")
        names = [c.get("clientName") or c.get("name") for c in conns.json()]
        expect(len(names) >= 3, f"앱의 AI 연결 목록에 연결이 {len(names)}개뿐: {names}")
        reqs = api(R, "GET", "/v1/deletion-requests?status=PENDING", t)
        expect_status(reqs, 200, "삭제 요청 목록")
        expect(len(reqs.json()) >= 1, "MCP 가 만든 삭제 요청이 앱에서 안 보임")
        ims = api(R, "GET", "/v1/imports", t).json()
        expect(len(ims) >= 1, "MCP 가 저장한 가져오기 묶음이 앱의 AI 기록에서 안 보임")
        exs = api(R, "GET", "/v1/exercises?q=E2E", t).json()
        expect(any("E2E" in e["nameKo"] for e in exs), "MCP 로 만든 종목이 앱에서 안 보임")
        sess = api(R, "GET", "/v1/sessions?limit=50", t).json()
        expect(any(s.get("source") not in (None, "APP") or s.get("importBatchId") for s in sess), "MCP 로 기록한 세션이 앱 세션 목록에서 안 보임")
    R.run("mcp.writes_visible_in_app_rest", cross)


# =============================================================================================
# before-restart 마무리: 상태 저장
# =============================================================================================
def finish_before(R):
    a = R.need("mcp_a")
    st = {
        "created_at": now_iso(), "base_url": R.args.base_url,
        "username": R.ctx["username"], "password": R.ctx["password"],
        "app_access": R.ctx["app_access"], "app_refresh": R.ctx["app_refresh"], "user_id": R.ctx.get("user_id"),
        "mcp_a": {k: a[k] for k in ("client_id", "client_secret", "redirect_uri", "auth_method", "access", "refresh", "scope", "resource")},
        "mcp_sid": R.ctx["mcp_sid"], "session_id": R.ctx.get("session_id"), "sync_session_id": R.ctx.get("sync_session_id"),
        "instance_id": R.ctx.get("instance_id"), "squat_id": R.ctx.get("squat_id"),
        "tool_count": len(R.ctx.get("_tools_by_name", {})) or len(EXPECTED_TOOLS),
        "tool_names": sorted((R.ctx.get("_tools_by_name") or {}).keys()),
    }
    save_state(R.args.state, st)
    print(f"  (상태 저장: {R.args.state})")


# =============================================================================================
# after-restart
# =============================================================================================
def after_restart(R):
    st = load_state(R.args.state)
    if not st:
        R.run("restart.state_file_present", lambda: expect(False, f"상태 파일이 없음: {R.args.state} (먼저 --phase before-restart 실행)"))
        return
    a = st["mcp_a"]
    user, pw = st["username"], st["password"]
    R.ctx.update({"username": user, "password": pw})

    def tools_survive():
        r = mcp_rpc(R, a["access"], "tools/list", {}, sid=st["mcp_sid"])
        expect(r.status == 200, f"재시작 뒤 같은 토큰+세션 ID 의 tools/list 가 HTTP {r.status} (404 면 세션이 메모리에만 있다는 뜻 — 클라이언트는 도구 0개로 봄): {r.text[:300]}")
        tools = r.json()["result"]["tools"]
        names = [t["name"] for t in tools]
        missing = [n for n in EXPECTED_TOOLS if n not in names]
        extra = [n for n in names if n not in EXPECTED_TOOLS]
        expect(not missing and not extra, f"재시작 뒤 tools/list 가 기대와 다름 — 빠짐 {missing}, 기대에 없음 {extra}")
        R.ctx["_tools_by_name"] = {t["name"]: t for t in tools}
        return f"{len(names)}개"
    R.run("restart.mcp_tools_list_same_token_and_session", tools_survive)

    def read_call():
        sc = tool_ok(R, a["access"], st["mcp_sid"], "get_session", {"id": st["session_id"]})
        expect(sc["session"]["id"] == st["session_id"], "재시작 전에 기록한 세션이 사라짐")
        sc = tool_ok(R, a["access"], st["mcp_sid"], "list_program_instances", {})
        expect(sc, "list_program_instances 응답 없음")
        tool_ok(R, a["access"], st["mcp_sid"], "get_profile", {})
    R.run("restart.mcp_read_tool_call_same_session", read_call)

    def write_call():
        sc = tool_ok(R, a["access"], st["mcp_sid"], "log_body_weight", {"measuredAt": now_iso(-60 * 24 * 40), "weightKg": 80.1})
        expect(sc["status"] == "SAVED", f"재시작 뒤 쓰기 도구 실패: {sc}")
    R.run("restart.mcp_write_tool_call_same_session", write_call)

    def new_init():
        sid, _ = mcp_init(R, a["access"])
        expect(len(mcp_list_tools(R, a["access"], sid)) >= len(EXPECTED_TOOLS), "재시작 뒤 새 세션의 tools/list 도구 수 부족")
    R.run("restart.mcp_new_session_initialize", new_init)

    def oauth_refresh():
        r = token_request(R, {"grant_type": "refresh_token", "refresh_token": a["refresh"]}, a["auth_method"], a["client_id"], a.get("client_secret"))
        expect_status(r, 200, "재시작 뒤 리프레시 토큰 교환")
        j = r.json()
        sid, _ = mcp_init(R, j["access_token"])
        expect(len(mcp_list_tools(R, j["access_token"], sid)) >= len(EXPECTED_TOOLS), "갱신된 토큰으로 tools/list 실패")
        # 옛 세션 ID 는 새 토큰에서도 같은 연결이므로 유효해야 한다(클라이언트는 토큰이 갱신돼도 세션을 유지한다)
        r2 = mcp_rpc(R, j["access_token"], "tools/list", {}, sid=st["mcp_sid"])
        expect(r2.status == 200, f"토큰 갱신 뒤 기존 Mcp-Session-Id 가 거절됨(HTTP {r2.status}) — 클라이언트가 세션을 잃는다")
    R.run("restart.oauth_refresh_token_still_works", oauth_refresh)

    def app_token():
        r = api(R, "GET", "/v1/me", st["app_access"])
        expect_status(r, 200, "재시작 전에 받은 앱 액세스 토큰")
        r = R.http.post("/v1/auth/refresh", json_body={"refreshToken": st["app_refresh"]})
        expect_status(r, 200, "재시작 전에 받은 앱 리프레시 토큰")
        j = r.json()
        me = api(R, "GET", "/v1/me", j["accessToken"]).json()
        expect(me["consentsRequired"] == [], f"재시작 뒤 동의 상태가 사라짐: {me['consentsRequired']}")
        R.ctx["app_access"] = j["accessToken"]
        s = api(R, "GET", f"/v1/sessions/{st['session_id']}", j["accessToken"])
        expect_status(s, 200, "재시작 전에 기록한 세션")
        l = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": pw})
        expect_status(l, 200, "재시작 뒤 비밀번호 로그인")
    R.run("restart.app_tokens_and_data", app_token)

    def client_exists():
        # 등록해 둔 OAuth 클라이언트로 새 인가를 시작하면 로그인 페이지가 떠야 한다(등록이 메모리에만 있으면 400)
        _, ch = new_pkce()
        r = R.http.get("/oauth/authorize?" + urllib.parse.urlencode({
            "response_type": "code", "client_id": a["client_id"], "redirect_uri": a["redirect_uri"],
            "code_challenge": ch, "code_challenge_method": "S256", "state": "after"}))
        expect(r.status == 200, f"재시작 뒤 등록된 클라이언트의 /oauth/authorize 가 {r.status}: {r.text[:200]}")
        # 끝까지: 같은 client_id 로 새 코드를 받아 토큰까지 교환
        conn = oauth_connect(R, None, a["auth_method"], user, pw, a["redirect_uri"], reuse_client=(a["client_id"], a.get("client_secret")),
                             resource=a.get("resource"))
        sid, _ = mcp_init(R, conn["access"])
        expect(len(mcp_list_tools(R, conn["access"], sid)) >= len(EXPECTED_TOOLS), "재시작 뒤 새 연결의 tools/list 실패")
    R.run("restart.registered_oauth_client_still_exists", client_exists)

    def metadata_same():
        c_h = c_metadata  # noqa: F841
        r = R.http.get("/.well-known/oauth-protected-resource")
        expect(r.json()["resource"] == R.public + "/mcp", "재시작 뒤 메타데이터 resource 변경")
    R.run("restart.metadata_unchanged", metadata_same)


# =============================================================================================
# 트레이너 모드(v2.0, contracts/v2.0/trainer.md): 계정 A(트레이너)와 B(회원)의 전체 흐름
# =============================================================================================
def c_trainer(R):
    pw = "e2e-password-1"
    ua, ub = "e2etr" + secrets.token_hex(4), "e2emb" + secrets.token_hex(4)
    state = {}

    def signup_and_enable():
        for key, u, disp in (("a", ua, "E2E 트레이너"), ("b", ub, "E2E 회원")):
            r = app_register(R, u, pw, display=disp)
            expect_status(r, 200, f"{key} 가입")
            state[key] = r.json()["accessToken"]
            R.ctx.setdefault("throwaway_users", []).append((u, pw))
        me = api(R, "GET", "/v1/me", state["a"]).json()
        expect(me.get("trainerSelfEnable") is True and me.get("trainerEnabled") is False, f"트레이너 기본 상태: {me}")
        # 켜기 전에는 트레이너 API 가 403
        expect_status(api(R, "POST", "/v1/trainer/invites", state["a"], {}), 403, "켜기 전 초대 생성")
        r = api(R, "PUT", "/v1/me/trainer", state["a"], {"enabled": True})
        expect_status(r, 200, "트레이너 켜기")
        expect(r.json().get("trainerEnabled") is True, f"켜기 응답: {r.text[:200]}")
    R.run("trainer.signup_and_enable", signup_and_enable)

    def invite_preview_accept():
        a, b = R.need_in(state, "a", "b")
        r = api(R, "POST", "/v1/trainer/invites", a, {"note": "E2E 회원"})
        expect_status(r, 201, "초대 생성")
        inv = r.json()
        expect(inv["state"] == "ACTIVE" and len(inv["code"]) == 8, f"초대 모양: {inv}")
        state["code"] = inv["code"]
        expect_status(api(R, "GET", "/v1/trainer-invites/ZZZZZZZZ", b), 404, "없는 코드 미리보기")
        expect_status(api(R, "GET", f"/v1/trainer-invites/{inv['code']}", a), 409, "자기 초대 미리보기")
        pv = api(R, "GET", f"/v1/trainer-invites/{inv['code']}", b)
        expect_status(pv, 200, "미리보기")
        expect(pv.json()["trainer"]["displayName"] == "E2E 트레이너", f"미리보기 트레이너: {pv.text[:200]}")
        ac = api(R, "POST", f"/v1/trainer-invites/{inv['code']}/accept", b, {})
        expect_status(ac, 201, "수락")
        expect(ac.json()["shareBody"] is True, f"수락 응답: {ac.text[:200]}")
        expect_status(api(R, "POST", f"/v1/trainer-invites/{inv['code']}/accept", b, {}), (404, 409), "소진된 코드 재수락")
        mine = api(R, "GET", "/v1/me/trainers", b).json()["items"]
        expect(len(mine) == 1, f"내 트레이너 목록: {mine}")
    R.run("trainer.invite_preview_accept", invite_preview_accept)

    def list_members():
        a = R.need_in(state, "a")
        items = api(R, "GET", "/v1/trainer/members", a).json()["items"]
        expect(len(items) == 1, f"회원 목록: {items}")
        m = items[0]
        state["member_id"] = m["member"]["id"]
        expect(m["member"]["displayName"] == "E2E 회원" and m["sessionsLast7d"] == 0 and m["unreadFeedback"] == 0, f"회원 요약: {m}")
        # 연결 안 된 임의 회원은 404
        expect_status(api(R, "GET", f"/v1/trainer/members/{uuid.uuid4()}/overview", a), 404, "남의 회원")
    R.run("trainer.list_members", list_members)

    def member_logs_and_trainer_reads():
        a, b, m = R.need_in(state, "a", "b", "member_id")
        ex = api(R, "GET", "/v1/exercises", b).json()
        squat = next(e for e in ex if e.get("builtIn") or e.get("ownerId") is None)
        t0 = datetime.now(timezone.utc) - timedelta(hours=2)
        fmt = lambda t: t.strftime("%Y-%m-%dT%H:%M:%S.000Z")  # noqa: E731
        sid = str(uuid.uuid4())
        body = {"id": sid, "startedAt": fmt(t0), "endedAt": fmt(t0 + timedelta(minutes=30)), "tz": "Asia/Seoul",
                "exercises": [{"id": str(uuid.uuid4()), "exerciseId": squat["id"], "position": 0, "sets": [
                    {"id": str(uuid.uuid4()), "position": i, "weightKg": 60 + i * 5, "reps": 5,
                     "completedAt": fmt(t0 + timedelta(minutes=5 * (i + 1)))} for i in range(2)]}]}
        expect_status(api(R, "PUT", f"/v1/sessions/{sid}", b, body), (200, 201), "회원 세션 기록")
        state["session_id"] = sid
        lst = api(R, "GET", f"/v1/trainer/members/{m}/sessions", a)
        expect_status(lst, 200, "트레이너의 세션 목록")
        found = [x for x in lst.json() if x["id"] == sid]
        expect(found and found[0].get("feedbackCount") == 0, f"세션 목록에 회원 세션 없음: {lst.text[:300]}")
        one = api(R, "GET", f"/v1/trainer/members/{m}/sessions/{sid}", a)
        expect_status(one, 200, "트레이너의 세션 상세")
        expect(len(one.json()["exercises"]) == 1 and one.json()["feedback"] == [], f"세션 상세: {one.text[:300]}")
        expect_status(api(R, "GET", f"/v1/trainer/members/{m}/overview", a), 200, "개요")
        # 트레이너가 회원 세션을 고칠 수는 없다
        expect_status(api(R, "PUT", f"/v1/trainer/members/{m}/sessions/{sid}", a, body), (404, 405), "트레이너의 세션 쓰기")
        # 회원 B 는 트레이너 경로를 쓸 수 없다
        expect_status(api(R, "GET", f"/v1/trainer/members/{m}/sessions", b), 403, "회원의 트레이너 경로")
    R.run("trainer.member_logs_and_trainer_reads", member_logs_and_trainer_reads)

    def assign_and_start():
        a, b, m = R.need_in(state, "a", "b", "member_id")
        tpl = R.ctx.get("program_id") or next(p["id"] for p in api(R, "GET", "/v1/programs?source=TEMPLATE", a).json()
                                              if p.get("templateKey") == "stronglifts-5x5")
        # 시작 화면용 회원 기준 조회(3.6): 템플릿 읽기·제안·미리보기가 회원 경로로 동작
        expect_status(api(R, "GET", f"/v1/trainer/members/{m}/programs/{tpl}", a), 200, "회원 기준 프로그램 조회")
        expect_status(api(R, "GET", f"/v1/trainer/members/{m}/programs/{tpl}/suggest", a), 200, "회원 기준 제안")
        w = {"squat": 60, "bench": 40, "row": 40, "ohp": 30, "deadlift": 80}
        pv = api(R, "POST", f"/v1/trainer/members/{m}/programs/{tpl}/preview", a, {"working": w, "tz": "Asia/Seoul", "count": 2})
        expect_status(pv, 200, "회원 기준 미리보기")
        expect(len(pv.json()["workouts"]) == 2, f"미리보기: {pv.text[:200]}")
        asg = api(R, "POST", f"/v1/trainer/members/{m}/programs", a, {"sourceProgramId": tpl})
        expect_status(asg, 201, "프로그램 배정")
        pid = asg.json()["programId"]
        iid = str(uuid.uuid4())
        st = api(R, "POST", f"/v1/trainer/members/{m}/program-instances", a,
                 {"id": iid, "programId": pid, "startDate": datetime.now().strftime("%Y-%m-%d"), "tz": "Asia/Seoul", "tm": {}, "working": w})
        expect_status(st, 201, "회원 인스턴스 시작")
        expect(st.json()["status"] == "ACTIVE", f"시작 응답: {st.text[:200]}")
        # 회원은 자기 목록에서 본다(assignedBy 표시)
        bi = api(R, "GET", f"/v1/program-instances/{iid}", b)
        expect_status(bi, 200, "회원의 인스턴스 조회")
        expect(bi.json().get("assignedBy", {}).get("displayName") == "E2E 트레이너", f"assignedBy: {bi.text[:300]}")
        plan = api(R, "GET", f"/v1/trainer/members/{m}/program-instances/{iid}/plan?count=1", a)
        expect_status(plan, 200, "트레이너의 계획 조회")
        expect(plan.json()[0]["exercises"], "배정 계획이 비어 있음")
        state["instance_id"] = iid
    R.run("trainer.assign_and_start_for_member", assign_and_start)

    def feedback_roundtrip():
        a, b, m, sid = R.need_in(state, "a", "b", "member_id", "session_id")
        r = api(R, "POST", f"/v1/trainer/members/{m}/feedback", a, {"targetType": "SESSION", "targetId": sid, "body": "스쿼트 자세 좋아요"})
        expect_status(r, 201, "피드백 작성")
        fid = r.json()["id"]
        expect(r.json()["author"]["isTrainer"] is True, f"피드백 모양: {r.text[:300]}")
        expect_status(api(R, "POST", f"/v1/trainer/members/{m}/feedback", a, {"targetType": "SESSION", "targetId": str(uuid.uuid4()), "body": "x"}),
                      404, "없는 대상")
        uc = api(R, "GET", "/v1/feedback/unread-count", b)
        expect_status(uc, 200, "안 읽은 개수")
        expect(uc.json()["count"] == 1, f"안 읽은 개수 1 기대: {uc.text}")
        rp = api(R, "POST", "/v1/feedback", b, {"parentId": fid, "body": "감사합니다"})
        expect_status(rp, 201, "회원 답글")
        expect(rp.json()["author"]["isTrainer"] is False, f"답글 모양: {rp.text[:200]}")
        rd = api(R, "POST", "/v1/feedback/read", b, {"ids": [fid]})
        expect_status(rd, 204, "읽음 처리")
        expect(api(R, "GET", "/v1/feedback/unread-count", b).json()["count"] == 0, "읽음 뒤 개수가 0 이 아님")
        # 트레이너는 세션 상세에서 피드백과 답글을 본다
        sd = api(R, "GET", f"/v1/trainer/members/{m}/sessions/{sid}", a).json()
        expect(len(sd["feedback"]) == 2, f"세션 피드백 2개 기대(피드백+답글): {sd['feedback']}")
    R.run("trainer.feedback_roundtrip", feedback_roundtrip)

    def unlink():
        a, b, m = R.need_in(state, "a", "b", "member_id")
        link = api(R, "GET", "/v1/me/trainers", b).json()["items"][0]["linkId"]
        expect_status(api(R, "DELETE", f"/v1/me/trainers/{link}", b), 204, "회원이 연결 끊기")
        expect_status(api(R, "GET", f"/v1/trainer/members/{m}/sessions", a), 404, "끊긴 뒤 트레이너 접근")
        expect_status(api(R, "GET", f"/v1/program-instances/{state['instance_id']}", b), 200, "끊겨도 배정 프로그램은 회원에게 남음")
    R.run("trainer.unlink_keeps_member_data", unlink)


# =============================================================================================
# 계정 관리(v1.5, contracts/v1.5/account-admin.md). 서버에 ADMIN_USERNAMES 가 설정돼 있을 때만(--admin-username)
# =============================================================================================
def c_admin(R):
    a = R.args
    if not a.admin_username:
        print("  SKIP  admin.* (--admin-username/E2E_ADMIN_USERNAME 없음: 서버에 ADMIN_USERNAMES 가 없는 환경)")
        return
    admin_pw = "e2e-admin-pass-1"
    name = a.admin_username.strip().lower()

    def admin_login():
        r = app_register(R, name, admin_pw)
        if r.status == 409:  # 재실행: 이미 있는 관리자 계정
            r = R.http.post("/v1/auth/password/login", json_body={"username": name, "password": admin_pw})
        expect_status(r, 200, "관리자 가입/로그인")
        R.ctx["admin_access"] = r.json()["accessToken"]
        R.ctx.setdefault("throwaway_users", []).append((name, admin_pw))
        me = api(R, "GET", "/v1/me", R.ctx["admin_access"])
        expect_status(me, 200, "/v1/me")
        j = me.json()
        expect(j.get("loginKind") == "PASSWORD" and j.get("username") == name, f"me 계정 필드: {j}")
        expect(j.get("isAdmin") is True, f"ADMIN_USERNAMES 에 {name} 이 없어 관리자가 아님(서버 env 확인): {j}")
    R.run("admin.env_admin_login", admin_login)
    if "admin_access" not in R.ctx or not R.results[-1][1]:
        return
    tok = R.ctx["admin_access"]

    def forbidden_for_member():
        t = R.ctx.get("app_access")
        if not t:
            u = "e2emem" + secrets.token_hex(3)
            t = app_register(R, u, "e2e-password-1").json()["accessToken"]
            R.ctx.setdefault("throwaway_users", []).append((u, "e2e-password-1"))
        r = api(R, "GET", "/v1/admin/users", t)
        expect_status(r, 403, "일반 계정의 관리자 API")
        expect(r.json()["error"]["code"] == "FORBIDDEN", f"에러 코드: {r.text[:200]}")
    R.run("admin.forbidden_for_member", forbidden_for_member)

    user = "e2eu" + secrets.token_hex(4)

    def create_and_login_with_temp():
        r = api(R, "POST", "/v1/admin/users", tok, json_body={"username": user, "displayName": "E2E 새 계정"})
        expect_status(r, 201, "계정 생성")
        j = r.json()
        temp = j["temporaryPassword"]
        expect(len(temp) == 12 and not any(c in "0OoIl1" for c in temp), f"임시 비밀번호 형식: {temp}")
        expect(j["user"]["mustChangePassword"] is True and j["user"]["username"] == user, f"AdminUser: {j['user']}")
        R.ctx["adm_user_id"], R.ctx["adm_temp"] = j["user"]["id"], temp
        dup = api(R, "POST", "/v1/admin/users", tok, json_body={"username": user})
        expect_status(dup, 409, "중복 아이디")
        l = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": temp})
        expect_status(l, 200, "임시 비밀번호 로그인")
        me = api(R, "GET", "/v1/me", l.json()["accessToken"]).json()
        expect(me.get("mustChangePassword") is True, f"mustChangePassword=true 기대: {me}")
        lst = api(R, "GET", f"/v1/admin/users?query={user}", tok)
        expect_status(lst, 200, "목록 검색")
        expect([x["username"] for x in lst.json()["items"]] == [user], f"검색 결과: {lst.text[:300]}")
    R.run("admin.create_user_temp_password_login", create_and_login_with_temp)

    def reset():
        uid, old_temp = R.need("adm_user_id", "adm_temp")
        l = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": old_temp}).json()
        r = api(R, "POST", f"/v1/admin/users/{uid}/password-reset", tok, json_body={})
        expect_status(r, 200, "비밀번호 초기화")
        temp = r.json()["temporaryPassword"]
        expect(temp != old_temp, "새 임시 비밀번호가 같음")
        rf = R.http.post("/v1/auth/refresh", json_body={"refreshToken": l["refreshToken"]})
        expect_status(rf, 401, "초기화 뒤 옛 리프레시 토큰")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": old_temp}), 401, "옛 임시 비밀번호")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": temp}), 200, "새 임시 비밀번호")
        R.ctx["adm_temp"] = temp
    R.run("admin.password_reset", reset)

    def change_password():
        temp = R.need("adm_temp")
        l = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": temp}).json()
        bad = api(R, "POST", "/v1/me/password", l["accessToken"], json_body={"currentPassword": "wrong-pass-1", "newPassword": "e2e-newpass-1"})
        expect_status(bad, 400, "현재 비밀번호 틀림(401 이 아니어야 앱이 로그아웃하지 않음)")
        expect(bad.json()["error"].get("field") == "currentPassword", f"field: {bad.text[:200]}")
        ok = api(R, "POST", "/v1/me/password", l["accessToken"], json_body={"currentPassword": temp, "newPassword": "e2e-newpass-1"})
        expect_status(ok, 200, "비밀번호 변경")
        j = ok.json()
        expect(j["isNewUser"] is False and j["accessToken"] and j["refreshToken"], f"AuthTokens: {list(j)}")
        expect_status(R.http.post("/v1/auth/refresh", json_body={"refreshToken": l["refreshToken"]}), 401, "변경 뒤 옛 리프레시 토큰")
        me = api(R, "GET", "/v1/me", j["accessToken"]).json()
        expect(me["mustChangePassword"] is False, f"mustChangePassword=false 기대: {me}")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": temp}), 401, "옛 비밀번호")
        l2 = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "e2e-newpass-1"})
        expect_status(l2, 200, "새 비밀번호 로그인")
        R.ctx["adm_session"] = l2.json()
        p = api(R, "PATCH", "/v1/me", j["accessToken"], json_body={"displayName": "  바뀐 이름 "})
        expect_status(p, 200, "이름 변경")
        expect(p.json()["displayName"] == "바뀐 이름", f"displayName: {p.text[:200]}")
    R.run("admin.user_changes_password_and_name", change_password)

    def disable_enable():
        uid = R.need("adm_user_id")
        sess = R.need("adm_session")
        d = api(R, "PATCH", f"/v1/admin/users/{uid}", tok, json_body={"disabled": True})
        expect_status(d, 200, "비활성화")
        expect(d.json()["disabled"] is True, "disabled=true 기대")
        l = R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "e2e-newpass-1"})
        expect_status(l, 403, "비활성 계정 로그인")
        expect(l.json()["error"]["message"] == "account disabled", f"메시지: {l.text[:200]}")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "wrong-pass-9"}), 401, "비활성 계정 + 틀린 비밀번호")
        expect_status(R.http.post("/v1/auth/refresh", json_body={"refreshToken": sess["refreshToken"]}), 401, "비활성 계정 리프레시")
        expect_status(api(R, "GET", "/v1/me", sess["accessToken"]), 401, "비활성 계정 액세스 토큰")
        e = api(R, "PATCH", f"/v1/admin/users/{uid}", tok, json_body={"disabled": False})
        expect_status(e, 200, "재활성화")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "e2e-newpass-1"}), 200, "재활성화 뒤 로그인")
    R.run("admin.disable_and_enable", disable_enable)

    def self_protection():
        me = api(R, "GET", "/v1/me", tok).json()
        expect_status(api(R, "PATCH", f"/v1/admin/users/{me['id']}", tok, json_body={"disabled": True}), 400, "자기 비활성화")
        expect_status(api(R, "DELETE", f"/v1/admin/users/{me['id']}", tok), 400, "자기 삭제")
    R.run("admin.self_protection", self_protection)

    def delete():
        uid = R.need("adm_user_id")
        expect_status(api(R, "DELETE", f"/v1/admin/users/{uid}", tok), 204, "삭제")
        expect_status(R.http.post("/v1/auth/password/login", json_body={"username": user, "password": "e2e-newpass-1"}), 401, "삭제된 계정 로그인")
    R.run("admin.delete_user", delete)


# =============================================================================================
# 정리(라이브 서버용): 만든 계정을 지운다
# =============================================================================================
def cleanup(R):
    def f():
        n = 0
        t = R.ctx.get("app_access")
        if t:
            r = api(R, "DELETE", "/v1/me", t)
            if r.status == 204:
                n += 1
        for u, pw in R.ctx.get("throwaway_users", []):
            l = R.http.post("/v1/auth/password/login", json_body={"username": u, "password": pw}, retry429=False)
            if l.status == 200:
                if api(R, "DELETE", "/v1/me", l.json()["accessToken"]).status == 204:
                    n += 1
        return f"계정 {n}개 삭제"
    R.run("cleanup.delete_throwaway_accounts", f)


# =============================================================================================
def main():
    ap = argparse.ArgumentParser(description="Fitlog E2E (블랙박스)")
    ap.add_argument("--base-url", default=os.environ.get("E2E_BASE_URL", "http://localhost:8080"))
    ap.add_argument("--public-base-url", default=os.environ.get("E2E_PUBLIC_BASE_URL"),
                    help="서버가 메타데이터에 써야 하는 공개 주소(PUBLIC_BASE_URL). 기본은 --base-url")
    ap.add_argument("--phase", choices=["all", "before-restart", "after-restart"], default="all")
    ap.add_argument("--state", default=os.path.join(ROOT, "e2e", ".state.json"))
    ap.add_argument("--signup-code", default=os.environ.get("E2E_SIGNUP_CODE"), help="PASSWORD_SIGNUP_CODE 값(없으면 가입이 필요한 점검 불가)")
    ap.add_argument("--admin-username", default=os.environ.get("E2E_ADMIN_USERNAME"),
                    help="서버 ADMIN_USERNAMES 에 들어 있는 아이디. 주면 계정 관리(관리자) 흐름을 점검한다. 없으면 건너뜀")
    ap.add_argument("--consent-version", default=None, help="앱의 consentVersion. 기본은 app/lib/core/config.dart 에서 읽음")
    ap.add_argument("--wait", type=int, default=90, help="서버가 준비될 때까지 기다리는 최대 초(무료 호스팅 콜드 스타트)")
    ap.add_argument("--cleanup", action="store_true", help="끝에서 이 실행이 만든 계정을 삭제(라이브 서버용)")
    ap.add_argument("--reuse-grace-wait", type=int, default=62, help="리프레시 재사용 유예(서버 60초) 뒤 점검 전에 기다리는 초. 0 이면 바로 점검")
    ap.add_argument("--verbose", "-v", action="store_true")
    args = ap.parse_args()

    R = Runner(args)
    print(f"Fitlog E2E  base={args.base_url}  public={R.public}  phase={args.phase}")
    print("=" * 78)

    def section(title, fn):
        print(title)
        try:
            fn(R)
        except Fail as e:
            R.results.append((title, False, str(e), ""))
            print(f"  FAIL  {title}\n        -> {e}")

    if args.phase in ("all", "before-restart"):
        if not args.signup_code:
            print("오류: --signup-code(또는 E2E_SIGNUP_CODE)가 필요합니다.", file=sys.stderr)
            return 2
        print("[헬스]")
        c_health(R)
        print("[OAuth·MCP 메타데이터 / 프록시]")
        c_metadata(R)
        print("[비밀번호 인증 · 동의]")
        c_auth(R)
        print("[앱 REST 흐름]")
        c_app_flow(R)
        section("[트레이너 모드]", c_trainer)
        section("[계정 관리(관리자)]", c_admin)
        section("[OAuth 등록·인가·토큰]", c_oauth)
        section("[MCP 프로토콜]", mcp_protocol)
        section("[AI 처방 프롬프트]", c_ai_prompt)
        section("[MCP 도구]", mcp_tools)
        section("[요일 사고 회귀]", c_weekday_incident)
        print("[리프레시 재사용 감지(유예 대기 포함)]")
        c_reuse_after_grace(R)
        if args.phase == "before-restart":
            finish_before(R)
        elif args.cleanup:
            print("[정리]")
            cleanup(R)
    else:
        print("[헬스]")
        c_health(R)
        print("[재시작 뒤 확인]")
        after_restart(R)

    print("=" * 78)
    fails = [r for r in R.results if not r[1]]
    known = [r for r in fails if r[0] in KNOWN_DEFECTS]
    print(f"결과 RESULT: {len(R.results) - len(fails)} PASS / {len(fails)} FAIL / 총 {len(R.results)}")
    if fails:
        print("\n실패한 점검 FAILED:")
        for n, _, m, _ in fails:
            print(f"  - {n}{'  [알려진 서버 결함: ' + KNOWN_DEFECTS[n] + ']' if n in KNOWN_DEFECTS else ''}\n      {m}")
        if known:
            print(f"\n(이 중 {len(known)}개는 알려진 서버 결함 때문입니다)")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
