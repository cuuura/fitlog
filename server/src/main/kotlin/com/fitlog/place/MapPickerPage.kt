package com.fitlog.place

import kotlinx.serialization.json.JsonPrimitive

/** /map-picker 화면(contracts/v1.2/gym-map.md 2절). 외부 파일 없이 한 장짜리 HTML. 사용자 입력은 JSON 문자열로만 넣고 화면에는 textContent 로만 쓴다 */
internal object MapPickerPage {
    const val CSP = "default-src 'none'; " +
        "script-src 'self' 'unsafe-inline' https://*.kakao.com https://*.daumcdn.net https://*.kakaocdn.net; " +
        "img-src 'self' data: blob: https://*.kakao.com https://*.daumcdn.net https://*.kakaocdn.net; " +
        "connect-src 'self' https://*.kakao.com https://*.daumcdn.net https://*.kakaocdn.net; " +
        "style-src 'self' 'unsafe-inline' https://*.daumcdn.net https://*.kakaocdn.net; " +
        "font-src 'self' data: https://*.daumcdn.net https://*.kakaocdn.net; " +
        "base-uri 'none'; form-action 'none'; frame-ancestors 'self'"

    private const val DEFAULT_LAT = 37.5665   // 서울시청
    private const val DEFAULT_LNG = 126.9780

    /** `<script>` 안에 안전하게 넣을 JS 문자열 리터럴 */
    internal fun jsString(s: String): String =
        JsonPrimitive(s).toString()
            .replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
            .replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")

    /** lat·lng 는 유한한 범위 안의 숫자일 때만 쓰고, 아니면 서울시청. q 는 50자까지 */
    internal fun render(jsKey: String, latRaw: String?, lngRaw: String?, qRaw: String?): String {
        val lat = latRaw?.trim()?.toDoubleOrNull()?.takeIf { it.isFinite() && it in -90.0..90.0 }
        val lng = lngRaw?.trim()?.toDoubleOrNull()?.takeIf { it.isFinite() && it in -180.0..180.0 }
        val centered = lat != null && lng != null
        val q = qRaw?.trim().orEmpty().take(50)
        val cfg = "{\"key\":" + jsString(jsKey) +
            ",\"lat\":" + (if (centered) lat else DEFAULT_LAT) +
            ",\"lng\":" + (if (centered) lng else DEFAULT_LNG) +
            ",\"hasCenter\":" + centered +
            ",\"q\":" + jsString(q) + "}"
        return TEMPLATE.replace("__CFG__", cfg)
    }

    private val TEMPLATE = """<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="light dark">
<title>헬스장 위치 찾기</title>
<style>
:root{--bg:#fff;--fg:#1a1c20;--sub:#6b7280;--line:#e5e7eb;--card:#fff;--accent:#2563eb;--onaccent:#fff;--chip:#f3f4f6;--shadow:0 2px 10px rgba(0,0,0,.18)}
@media (prefers-color-scheme:dark){:root{--bg:#14161a;--fg:#eceef2;--sub:#9aa3b2;--line:#2b303a;--card:#1c1f26;--accent:#6ea0ff;--onaccent:#0b1020;--chip:#262a33;--shadow:0 2px 12px rgba(0,0,0,.6)}}
*{box-sizing:border-box}
html,body{height:100%;margin:0;background:var(--bg);color:var(--fg);font:15px/1.4 -apple-system,BlinkMacSystemFont,"Apple SD Gothic Neo","Noto Sans KR","Malgun Gothic",sans-serif;-webkit-text-size-adjust:100%}
#map{position:fixed;inset:0;background:var(--chip)}
#top{position:fixed;left:0;right:0;top:0;z-index:5;padding:calc(8px + env(safe-area-inset-top)) 10px 8px;display:flex;gap:8px}
#top input{flex:1;min-width:0;height:44px;border:1px solid var(--line);border-radius:12px;padding:0 14px;font-size:16px;background:var(--card);color:var(--fg);box-shadow:var(--shadow)}
button{font:inherit;color:inherit;cursor:pointer}
.btn{height:44px;padding:0 16px;border:0;border-radius:12px;background:var(--accent);color:var(--onaccent);font-weight:600;box-shadow:var(--shadow)}
.btn.ghost{background:var(--card);color:var(--fg);border:1px solid var(--line)}
#fab{position:fixed;right:10px;z-index:4;display:flex;flex-direction:column;gap:8px;bottom:calc(var(--sheet-h,0px) + 14px + env(safe-area-inset-bottom));transition:bottom .15s}
#fab .btn{height:40px;padding:0 12px;font-size:14px}
#cross{position:fixed;left:50%;top:50%;width:22px;height:22px;margin:-11px 0 0 -11px;z-index:2;pointer-events:none;opacity:.55}
#cross:before,#cross:after{content:"";position:absolute;background:var(--fg)}
#cross:before{left:10px;top:0;width:2px;height:22px}#cross:after{top:10px;left:0;height:2px;width:22px}
#sheet{position:fixed;left:0;right:0;bottom:0;z-index:6;background:var(--card);border-radius:16px 16px 0 0;box-shadow:var(--shadow);padding:10px 14px calc(12px + env(safe-area-inset-bottom));max-height:46vh;overflow:auto}
#sheet[hidden]{display:none}
.hd{display:flex;align-items:center;justify-content:space-between;color:var(--sub);font-size:13px;margin-bottom:6px}
.item{display:block;width:100%;text-align:left;background:none;border:0;border-top:1px solid var(--line);padding:10px 2px}
.item:first-of-type{border-top:0}
.nm{font-weight:600}.ad{color:var(--sub);font-size:13px}
.more{margin-top:6px;width:100%}
#card .nm{font-size:17px;margin-bottom:2px}
#card .row{color:var(--sub);font-size:14px;margin:2px 0;word-break:break-all}
#card .acts{display:flex;gap:8px;margin-top:10px}#card .acts .btn{flex:1}
#msg{position:fixed;left:50%;transform:translateX(-50%);top:calc(64px + env(safe-area-inset-top));z-index:7;background:var(--card);color:var(--fg);border:1px solid var(--line);border-radius:10px;padding:8px 14px;box-shadow:var(--shadow);font-size:14px;max-width:90vw}
#msg[hidden]{display:none}
#fatal{position:fixed;inset:0;z-index:9;display:flex;align-items:center;justify-content:center;text-align:center;padding:24px;background:var(--bg)}
#fatal[hidden]{display:none}
</style>
</head>
<body>
<div id="map"></div>
<div id="cross" hidden></div>
<div id="top">
  <input id="q" type="search" enterkeyhint="search" placeholder="헬스장 이름·지역 검색" autocomplete="off" maxlength="50" aria-label="검색어">
  <button class="btn" id="go" type="button">검색</button>
</div>
<div id="fab">
  <button class="btn ghost" id="here" type="button">내 위치</button>
  <button class="btn ghost" id="pick" type="button">여기로 지정</button>
</div>
<div id="msg" hidden></div>
<div id="sheet" hidden></div>
<div id="fatal" hidden><div><p id="fatalText">지도를 불러오지 못했어요.</p><p style="color:var(--sub);font-size:13px">인터넷 연결과 카카오 개발자 설정(JavaScript 키의 SDK 도메인 등록)을 확인해 주세요.</p></div></div>
<script>
(function(){
var CFG = __CFG__;
var map = null, geocoder = null, places = null, markers = [], tempMarker = null;
var results = [], lastKeyword = "", lastUserQuery = false, lastPage = 1, lastEnd = true, selected = null;
var el = function(id){ return document.getElementById(id); };
var sheet = el("sheet"), msgEl = el("msg"), qEl = el("q");
var msgTimer = null;

function toast(t){
  msgEl.textContent = t; msgEl.hidden = false;
  clearTimeout(msgTimer); msgTimer = setTimeout(function(){ msgEl.hidden = true; }, 2600);
}
function fatal(t){ el("fatalText").textContent = t; el("fatal").hidden = false; }
function mk(tag, cls, text){
  var n = document.createElement(tag);
  if (cls) n.className = cls;
  if (text != null) n.textContent = text;
  return n;
}
function syncSheet(){
  var h = sheet.hidden ? 0 : sheet.offsetHeight;
  document.documentElement.style.setProperty("--sheet-h", h + "px");
}
function fmtDist(m){ return m >= 1000 ? (m / 1000).toFixed(1) + "km" : m + "m"; }

/* 선택 결과를 앱(WebView 채널)·웹앱(부모 iframe)으로 보낸다 */
function send(place){
  var sent = false;
  try {
    if (window.FitlogBridge && typeof window.FitlogBridge.postMessage === "function") {
      window.FitlogBridge.postMessage(JSON.stringify(place)); sent = true;
    }
  } catch (e) {}
  try {
    if (window.parent && window.parent !== window) {
      window.parent.postMessage({ type: "fitlog.place", place: place }, location.origin); sent = true;
    }
  } catch (e) {}
  toast(sent ? "선택했어요" : "선택한 위치를 앱으로 보낼 수 없어요");
}

function toItem(d){
  var it = { provider: "KAKAO", placeId: String(d.id), name: d.place_name || "",
    address: d.road_address_name || d.address_name || "",
    lat: parseFloat(d.y), lng: parseFloat(d.x) };
  if (d.phone) it.phone = d.phone;
  var dist = parseInt(d.distance, 10);
  if (isFinite(dist)) it.distanceM = dist;
  if (d.category_name) it.category = d.category_name;
  if (d.place_url) it.placeUrl = d.place_url;
  return it;
}

function clearMarkers(){ markers.forEach(function(m){ m.setMap(null); }); markers = []; }
function clearTemp(){ if (tempMarker) { tempMarker.setMap(null); tempMarker = null; } }

function showCard(p, direct){
  selected = p;
  sheet.hidden = false; sheet.textContent = "";
  var card = mk("div"); card.id = "card";
  card.appendChild(mk("div", "nm", direct ? "지정한 위치" : (p.name || "이름 없음")));
  card.appendChild(mk("div", "row", p.address || (direct ? "주소를 찾지 못했어요" : "")));
  if (p.distanceM != null) card.appendChild(mk("div", "row", "현재 중심에서 " + fmtDist(p.distanceM)));
  if (p.phone) card.appendChild(mk("div", "row", p.phone));
  var acts = mk("div", "acts");
  var back = mk("button", "btn ghost", direct ? "취소" : "목록");
  back.type = "button";
  back.onclick = function(){ selected = null; clearTemp(); renderList(); };
  var ok = mk("button", "btn", direct ? "이 위치로 선택" : "이 헬스장 선택");
  ok.type = "button";
  ok.onclick = function(){ send(p); };
  acts.appendChild(back); acts.appendChild(ok);
  card.appendChild(acts);
  sheet.appendChild(card);
  syncSheet();
}

function renderList(){
  selected = null;
  if (!results.length) { sheet.hidden = true; syncSheet(); return; }
  sheet.hidden = false; sheet.textContent = "";
  sheet.appendChild(mk("div", "hd", "검색 결과 " + results.length + "곳"));
  results.forEach(function(p){
    var b = mk("button", "item"); b.type = "button";
    b.appendChild(mk("div", "nm", p.name));
    var sub = p.address + (p.distanceM != null ? " · " + fmtDist(p.distanceM) : "");
    b.appendChild(mk("div", "ad", sub));
    b.onclick = function(){ choose(p); };
    sheet.appendChild(b);
  });
  if (!lastEnd) {
    var more = mk("button", "btn ghost more", "더 보기"); more.type = "button";
    more.onclick = function(){ runSearch(lastKeyword, lastUserQuery, lastPage + 1, true); };
    sheet.appendChild(more);
  }
  syncSheet();
}

function choose(p){
  clearTemp();
  map.panTo(new kakao.maps.LatLng(p.lat, p.lng));
  showCard(p, false);
}

function runSearch(keyword, userQuery, page, append){
  lastKeyword = keyword; lastUserQuery = userQuery; lastPage = page;
  var c = map.getCenter();
  var opts = { location: c, page: page,
    sort: userQuery ? kakao.maps.services.SortBy.ACCURACY : kakao.maps.services.SortBy.DISTANCE };
  if (!userQuery) opts.radius = 3000;
  places.keywordSearch(keyword, function(data, status, pagination){
    var S = kakao.maps.services.Status;
    if (status === S.ZERO_RESULT) {
      if (!append) { results = []; clearMarkers(); renderList(); }
      toast(append ? "더 이상 결과가 없어요" : "검색 결과가 없어요"); return;
    }
    if (status !== S.OK) { toast("검색에 실패했어요. 잠시 후 다시 해 주세요"); return; }
    var items = data.map(toItem).filter(function(p){ return isFinite(p.lat) && isFinite(p.lng); });
    lastEnd = !(pagination && pagination.hasNextPage);
    if (append) { results = results.concat(items); } else { results = items; clearMarkers(); }
    var bounds = new kakao.maps.LatLngBounds();
    items.forEach(function(p){
      var pos = new kakao.maps.LatLng(p.lat, p.lng);
      var m = new kakao.maps.Marker({ position: pos, map: map, title: p.name });
      kakao.maps.event.addListener(m, "click", function(){ choose(p); });
      markers.push(m); bounds.extend(pos);
    });
    if (!append && items.length) map.setBounds(bounds, 150, 40, 200, 40);
    renderList();
  }, opts);
}

function doSearch(){
  var t = qEl.value.trim();
  if (t) runSearch(t, true, 1, false); else runSearch("헬스장", false, 1, false);
}

function dropPoint(latlng){
  clearTemp();
  tempMarker = new kakao.maps.Marker({ position: latlng, map: map });
  var p = { provider: "KAKAO", name: "", address: "", lat: latlng.getLat(), lng: latlng.getLng() };
  showCard(p, true);
  geocoder.coord2Address(latlng.getLng(), latlng.getLat(), function(res, status){
    if (status === kakao.maps.services.Status.OK && res && res[0]) {
      var r = res[0];
      p.address = (r.road_address && r.road_address.address_name) || (r.address && r.address.address_name) || "";
      if (selected === p) showCard(p, true);
    } else if (selected === p) { toast("주소를 찾지 못했어요"); }
  });
}

function myLocation(){
  if (!navigator.geolocation) return;
  try {
    navigator.geolocation.getCurrentPosition(function(pos){
      map.setCenter(new kakao.maps.LatLng(pos.coords.latitude, pos.coords.longitude));
      if (!qEl.value.trim()) runSearch("헬스장", false, 1, false);
    }, function(){ /* 실패하면 조용히 무시 */ }, { enableHighAccuracy: false, timeout: 8000, maximumAge: 60000 });
  } catch (e) {}
}

function setupLongPress(){
  var box = el("map"), timer = null, sx = 0, sy = 0;
  function cancel(){ clearTimeout(timer); timer = null; }
  function start(x, y){
    cancel(); sx = x; sy = y;
    timer = setTimeout(function(){
      timer = null;
      var r = box.getBoundingClientRect();
      var proj = map.getProjection();
      dropPoint(proj.coordsFromContainerPoint(new kakao.maps.Point(sx - r.left, sy - r.top)));
    }, 650);
  }
  function move(x, y){ if (timer && (Math.abs(x - sx) > 10 || Math.abs(y - sy) > 10)) cancel(); }
  box.addEventListener("touchstart", function(e){ if (e.touches.length === 1) start(e.touches[0].clientX, e.touches[0].clientY); else cancel(); }, { passive: true });
  box.addEventListener("touchmove", function(e){ if (e.touches[0]) move(e.touches[0].clientX, e.touches[0].clientY); }, { passive: true });
  box.addEventListener("touchend", cancel); box.addEventListener("touchcancel", cancel);
  box.addEventListener("mousedown", function(e){ start(e.clientX, e.clientY); });
  box.addEventListener("mousemove", function(e){ move(e.clientX, e.clientY); });
  box.addEventListener("mouseup", cancel);
  box.addEventListener("contextmenu", function(e){ e.preventDefault(); });
}

function init(){
  try {
    map = new kakao.maps.Map(el("map"), { center: new kakao.maps.LatLng(CFG.lat, CFG.lng), level: 5 });
    geocoder = new kakao.maps.services.Geocoder();
    places = new kakao.maps.services.Places();
  } catch (e) { fatal("지도를 불러오지 못했어요."); return; }
  el("cross").hidden = false;
  el("go").onclick = doSearch;
  qEl.addEventListener("keydown", function(e){ if (e.key === "Enter") { e.preventDefault(); qEl.blur(); doSearch(); } });
  el("here").onclick = myLocation;
  el("pick").onclick = function(){ dropPoint(map.getCenter()); };
  setupLongPress();
  window.addEventListener("resize", syncSheet);
  if (CFG.q) { qEl.value = CFG.q; runSearch(CFG.q, true, 1, false); }
  else runSearch("헬스장", false, 1, false);
}

var failTimer = setTimeout(function(){ if (!map) fatal("지도를 불러오지 못했어요."); }, 12000);
var s = document.createElement("script");
s.src = "https://dapi.kakao.com/v2/maps/sdk.js?appkey=" + encodeURIComponent(CFG.key) + "&libraries=services&autoload=false";
s.onload = function(){
  try { kakao.maps.load(function(){ clearTimeout(failTimer); init(); }); }
  catch (e) { fatal("지도를 불러오지 못했어요."); }
};
s.onerror = function(){ fatal("지도를 불러오지 못했어요."); };
document.head.appendChild(s);
})();
</script>
</body>
</html>
"""
}
