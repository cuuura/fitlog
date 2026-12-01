// 웹 앱 자동 점검(Playwright). 같은 서버가 서빙하는 Flutter 웹을 실제 브라우저로 열어
// 가입(API) → 로그인(브라우저) → 동의(API) → 처음 설정 건너뛰기 → 이번 주·계획·프로그램·기록·분석·3대 1RM 을 차례로 연다.
// 각 화면에서 콘솔 오류가 없는지, 접근성 트리(semantics) 글자에 핵심 문구가 있는지 확인하고 스크린샷을 남긴다.
//
//   BASE_URL=http://localhost:8080 SIGNUP_CODE=코드 node e2e/web/smoke.mjs
//
// 환경 변수: BASE_URL(기본 http://localhost:8080), SIGNUP_CODE(필수), OUT_DIR(스크린샷 폴더, 기본 e2e/web/out),
//           DUMP=1 이면 각 화면의 접근성 글자를 그대로 출력한다(핵심 문구를 고를 때).
// Flutter 웹은 입력창에 fill() 이 먹지 않는다: semantics 를 켠 뒤 input 에 focus, keyboard.type(delay), Tab, Enter.
import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const BASE = (process.env.BASE_URL || 'http://localhost:8080').replace(/\/$/, '');
const CODE = process.env.SIGNUP_CODE;
const OUT = process.env.OUT_DIR || path.join(path.dirname(new URL(import.meta.url).pathname), 'out');
const DUMP = !!process.env.DUMP;
if (!CODE) {
  console.error('SIGNUP_CODE 가 필요하다');
  process.exit(2);
}
fs.mkdirSync(OUT, { recursive: true });

const stamp = Date.now().toString(36);
const USER = `web-e2e-${stamp}`;
const PASS = `pw-${stamp}-Aa1!`;
const CONSENT_VERSION = process.env.CONSENT_VERSION || '2026-11-01'; // app/lib/core/config.dart 의 consentVersion

// 화면별: 주소(해시 라우팅)와 접근성 글자에 있어야 하는 문구(모두 포함돼야 통과). 새 계정이라 빈 상태 문구도 정상이다.
const SCREENS = [
  { name: 'week', hash: '/week', must: ['이번 주 계획', '프로그램 편집'] },
  { name: 'plan', hash: '/plan', must: ['예정 운동 추가'] },
  { name: 'programs', hash: '/programs', must: ['프로그램 추가'] },
  { name: 'history', hash: '/history', must: ['지금 보기', '표'] },
  { name: 'analysis', hash: '/analysis', must: ['근력 추이', '프로그램 회고'] },
  { name: 'big3', hash: '/me/big3', must: ['3대 1RM', '측정 추가'] },
];

const failures = [];
const fail = (m) => {
  failures.push(m);
  console.error('FAIL', m);
};
const ok = (m) => console.log('ok  ', m);

async function api(method, p, body, token) {
  const r = await fetch(BASE + p, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await r.text();
  if (!r.ok) throw new Error(`${method} ${p} -> ${r.status} ${text.slice(0, 200)}`);
  return text ? JSON.parse(text) : {};
}

/** flutter semantics 트리의 글자(라벨·내용)를 모두 모은다. */
async function a11yText(page) {
  return page.evaluate(() => {
    const out = new Set();
    const host = document.querySelector('flt-semantics-host') || document.body;
    host.querySelectorAll('*').forEach((e) => {
      const l = e.getAttribute('aria-label');
      if (l) out.add(l);
      if (e.children.length === 0 && e.textContent && e.textContent.trim()) out.add(e.textContent.trim());
    });
    return [...out].join('\n');
  });
}

async function enableSemantics(page) {
  await page.evaluate(() => {
    const e = document.querySelector('flt-semantics-placeholder');
    if (e) e.click();
  });
  await page.waitForSelector('flt-semantics', { timeout: 15000 });
}

async function waitText(page, text, timeout = 20000) {
  const end = Date.now() + timeout;
  let last = '';
  while (Date.now() < end) {
    last = await a11yText(page);
    if (last.includes(text)) return last;
    await page.waitForTimeout(300);
  }
  throw new Error(`'${text}' 를 접근성 글자에서 찾지 못함. 보이는 글자:\n${last.slice(0, 600)}`);
}

const browser = await chromium.launch();
const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 }, locale: 'ko-KR' });
const page = await ctx.newPage();
const consoleErrors = [];
const watch = { current: 'start' };
page.on('console', (m) => {
  if (m.type() === 'error') consoleErrors.push(`[${watch.current}] console.error: ${m.text()}`);
});
page.on('pageerror', (e) => consoleErrors.push(`[${watch.current}] pageerror: ${e.message}`));
page.on('response', (r) => {
  if (r.url().startsWith(BASE + '/v1/') && r.status() >= 500) consoleErrors.push(`[${watch.current}] HTTP ${r.status()} ${r.url()}`);
});

try {
  // 1) 가입(API) → 동의(API: 로그인 뒤 동의 화면을 건너뛰는 가장 안정적인 방법)
  const reg = await api('POST', '/v1/auth/password/register', { username: USER, password: PASS, signupCode: CODE });
  const token = reg.accessToken || reg.tokens?.accessToken;
  if (!token) throw new Error('가입 응답에 accessToken 이 없음: ' + JSON.stringify(reg).slice(0, 200));
  for (const kind of ['TERMS', 'PRIVACY', 'HEALTH_DATA']) {
    await api('POST', '/v1/me/consents', { kind, version: CONSENT_VERSION, granted: true }, token);
  }
  const me = await api('GET', '/v1/me', undefined, token);
  if ((me.consentsRequired || []).length) fail(`동의 뒤에도 남은 동의: ${me.consentsRequired}`);
  else ok(`가입·동의(API) ${USER}`);

  // 기록 표 확인용 세션 하나(서버에 PUT → 브라우저가 로그인 뒤 동기화로 받는다)
  const exs = await api('GET', '/v1/exercises', undefined, token);
  const squat = exs.find((e) => /스쿼트/.test(e.nameKo)) || exs[0];
  const sid = crypto.randomUUID();
  const started = new Date(Date.now() - 2 * 3600 * 1000);
  const doneAt = (m) => new Date(started.getTime() + m * 60000).toISOString();
  await api(
    'PUT',
    `/v1/sessions/${sid}`,
    {
      id: sid,
      startedAt: started.toISOString(),
      endedAt: doneAt(50),
      tz: 'Asia/Seoul',
      exercises: [
        {
          id: crypto.randomUUID(),
          exerciseId: squat.id,
          position: 0,
          sets: [
            { id: crypto.randomUUID(), position: 0, weightKg: 100, reps: 5, rir: 2, completedAt: doneAt(10) },
            { id: crypto.randomUUID(), position: 1, weightKg: 102.5, reps: 5, note: 'e2e, 메모', completedAt: doneAt(20) },
          ],
        },
      ],
    },
    token,
  );
  ok(`기록 1건 저장(API): ${squat.nameKo} 2세트`);

  // 2) 브라우저 로그인
  watch.current = 'login';
  await page.goto(`${BASE}/#/login`, { waitUntil: 'load' });
  await page.waitForSelector('flt-glass-pane, flutter-view', { timeout: 60000 });
  await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
  await enableSemantics(page);
  await waitText(page, '로그인');
  await page.screenshot({ path: path.join(OUT, 'web-i-login.png') });
  const inputs = page.locator('input');
  // 입력이 가끔 글자를 놓치므로(아이디·비밀번호 틀림 오류가 뜸) 오류가 보이면 화면을 새로 열어 처음부터 다시 입력한다
  let entered = false;
  for (let n = 0; n < 4 && !entered; n++) {
    if (n > 0) {
      await page.goto(`${BASE}/#/login`, { waitUntil: 'load' });
      await page.reload({ waitUntil: 'load' });
      await page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
      await enableSemantics(page);
      await waitText(page, '로그인');
    }
    await page.waitForTimeout(500);
    await page.locator('input').nth(0).focus();
    await page.keyboard.type(USER, { delay: 80 });
    await page.keyboard.press('Tab');
    await page.keyboard.type(PASS, { delay: 80 });
    await page.keyboard.press('Enter');
    const end = Date.now() + 10000;
    while (Date.now() < end && !entered) {
      const txt = await a11yText(page);
      if (txt.includes('건너뛰기')) entered = true;
      else if (txt.includes('맞지 않아요')) break;
      else await page.waitForTimeout(300);
    }
    if (!entered) console.log(`로그인 입력 다시 시도(${n + 1})`);
  }
  ok('로그인 입력 제출');

  // 3) 처음 설정: 오른쪽 위 '건너뛰기'
  watch.current = 'first-setup';
  const t = await waitText(page, '건너뛰기', 30000);
  if (DUMP) console.log('--- first-setup ---\n' + t);
  await page.screenshot({ path: path.join(OUT, 'web-i-first-setup.png') });
  await page.getByRole('button', { name: '건너뛰기' }).first().click();
  ok('처음 설정 건너뛰기');

  // 4) 화면을 차례로
  for (const s of SCREENS) {
    watch.current = s.name;
    await page.evaluate((h) => (location.hash = '#' + h), s.hash);
    let text = '';
    try {
      // 첫 화면이 그려질 시간을 준다(서버 응답 대기 포함)
      await waitText(page, s.must[0], 25000);
      await page.waitForTimeout(1200);
      text = await a11yText(page);
    } catch (e) {
      text = await a11yText(page);
      fail(`${s.name}: ${e.message}`);
    }
    if (DUMP) console.log(`--- ${s.name} ---\n${text}`);
    const missing = s.must.filter((m) => !text.includes(m));
    if (missing.length) fail(`${s.name}: 핵심 문구 없음 ${JSON.stringify(missing)}`);
    else ok(`${s.name}: ${s.must.join(', ')}`);
    if (!page.url().includes('#' + s.hash)) fail(`${s.name}: 주소가 ${page.url()} (다른 화면으로 튕김)`);
    await page.screenshot({ path: path.join(OUT, `web-i-${s.name}.png`) });
  }

  // 5) 기록 > 표 보기 + CSV 내려받기(B3): 위에서 저장한 2세트가 표에 나오고, 받은 CSV 에 BOM·같은 행이 있다
  watch.current = 'history-table';
  await page.evaluate(() => (location.hash = '#/history'));
  await waitText(page, '표');
  await page.getByRole('button', { name: '표' }).first().click();
  await waitText(page, 'CSV 내려받기', 15000);
  const tt = await waitText(page, '세트 2개', 30000).catch((e) => {
    fail('기록 표(동기화된 2세트): ' + e.message);
    return '';
  });
  for (const h of ['날짜', '종목', '무게', 'e1RM']) if (!tt.includes(h)) fail(`기록 표: 머리글 '${h}' 없음`);
  if (tt) {
    if (!tt.includes('102.5')) fail('기록 표: 무게 102.5 가 없음');
    const dl = page.waitForEvent('download', { timeout: 15000 });
    await page.getByRole('button', { name: 'CSV 내려받기' }).first().click();
    const d = await dl;
    const file = path.join(OUT, d.suggestedFilename());
    await d.saveAs(file);
    const raw = fs.readFileSync(file);
    const csv = raw.toString('utf8');
    if (!(raw[0] === 0xef && raw[1] === 0xbb && raw[2] === 0xbf)) fail('CSV: UTF-8 BOM 없음');
    const lines = csv.replace(/^\uFEFF/, '').trim().split('\n');
    if (lines.length !== 3 || !lines[0].startsWith('날짜,')) fail(`CSV: 줄 수/머리글 이상 (${lines.length}줄)\n${csv}`);
    else if (!csv.includes('"e2e, 메모"') || !csv.includes(',102.5,kg,5,')) fail(`CSV: 내용 이상\n${csv}`);
    else ok(`CSV 내려받기 ${d.suggestedFilename()} (${lines.length - 1}행, BOM)`);
  }
  await page.screenshot({ path: path.join(OUT, 'web-i-history-table.png') });

  // 6) 분석 > 프로그램 회고 상세(화면만 열리는지; 새 계정은 프로그램이 없어 CSV 버튼은 숨는다)
  watch.current = 'analysis-programs';
  await page.evaluate(() => (location.hash = '#/analysis/programs'));
  await waitText(page, '아직 해 본 프로그램이 없어요', 25000).catch((e) => fail('프로그램 회고: ' + e.message));
  await page.screenshot({ path: path.join(OUT, 'web-i-analysis-programs.png') });
  // 7) 프로그램 편집기(새로 만들기) > 표 보기(P3-J): 보기 전환이 보이고, 표 보기를 열면 열 머리글과 종목 줄 추가가 나온다
  watch.current = 'program-table';
  await page.evaluate(() => (location.hash = '#/program-editor'));
  await waitText(page, '3단 보기', 25000).catch((e) => fail('프로그램 편집기: ' + e.message));
  await page.getByRole('button', { name: '표 보기' }).first().click();
  const pt = await waitText(page, '종목 줄 추가', 15000).catch((e) => {
    fail('표 보기 열기: ' + e.message);
    return '';
  });
  for (const h of ['세트 수', '휴식', '시트에서 붙여넣기', 'CSV 내보내기']) if (pt && !pt.includes(h)) fail(`표 보기: '${h}' 없음`);
  if (pt) ok('프로그램 편집기 표 보기 열기');
  await page.screenshot({ path: path.join(OUT, 'web-j-program-table.png') });
} catch (e) {
  fail(`예외: ${e.stack || e.message}`);
  try {
    await page.screenshot({ path: path.join(OUT, 'web-i-error.png') });
  } catch {}
} finally {
  await browser.close();
}

// 콘솔 오류: 화면 전체에서 한 건도 없어야 한다
const real = consoleErrors.filter((e) => !/favicon|manifest\.json/i.test(e));
if (real.length) for (const e of real) fail(e);
else ok('콘솔 오류 없음');

if (failures.length) {
  console.error(`\n웹 E2E 실패 ${failures.length}건`);
  process.exit(1);
}
console.log('\n웹 E2E 통과');
