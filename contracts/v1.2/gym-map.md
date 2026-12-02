# 카카오 지도로 헬스장 찾기 (2026-12-02)

선행: `gym-equipment.md`(장소 place 필드: address·lat·lng·provider·placeId). 사용자 결정: 지도 API는 카카오. 키는 Render 환경변수에만.

## 0. 환경변수(서버 AppConfig, 빈 값 = 미설정)

- `KAKAO_REST_API_KEY`: 서버 → 카카오 로컬 API(`https://dapi.kakao.com/v2/local/search/keyword.json`, 헤더 `Authorization: KakaoAK <키>`). 비밀. 로그·응답에 절대 싣지 않는다.
- `KAKAO_JS_KEY`: 지도 화면 HTML에 실리는 공개 키. 카카오 앱의 Web 플랫폼 도메인 = 서버 공개 주소(`https://fitlog-server-3wnw.onrender.com`).

카카오 운영정책(캐시 금지): 검색 결과를 서버 DB에 쌓지 않는다. 사용자가 고른 장소 하나만 장소 place에 저장한다.

## 1. REST (인증 필요, API 속도 제한 버킷)

`GET /v1/places/config` → `{ "search": bool, "map": bool }` (search = REST 키 있음, map = JS 키 있음).

`GET /v1/places/search?query=&lat=&lng=&radius=&page=`
- query 0~50자. 비었으면 lat·lng 필수이고 query = "헬스장".
- lat·lng 함께(또는 둘 다 없음). 있으면 카카오 `x=lng,y=lat,radius(기본 3000, 최대 20000),sort=distance`(query가 사용자가 쓴 것이면 sort=accuracy, 거리값은 그대로).
- page 1~45, size 15.
- 응답 `{ "items": [ { "provider": "KAKAO", "placeId": "...", "name": "...", "address": "도로명 없으면 지번", "phone": "..."?, "lat": 37.1, "lng": 127.1, "distanceM": 280?, "category": "스포츠,레저 > 피트니스"?, "placeUrl": "..."? } ], "isEnd": bool }`.
- 키 없음 → 503 `{ code: "PLACE_SEARCH_NOT_CONFIGURED" }`(기존 오류 형식, ErrorCode에 추가). 카카오 오류·시간 초과(5초) → 502 `PLACE_SEARCH_FAILED`(카카오 응답 본문은 로그에만, 키 제외).
- 테스트는 카카오 호출을 가짜로 주입(AppConfig나 생성자 주입). 실제 네트워크 호출 금지.

## 2. 지도 선택 화면 `GET /map-picker` (인증 없음, HTML)

- `KAKAO_JS_KEY` 없으면 404.
- 카카오 지도 JS SDK(`//dapi.kakao.com/v2/maps/sdk.js?appkey=<JS키>&libraries=services`)로 전체 화면 지도 + 위 검색창 + 아래 결과 카드.
- 쿼리: `lat`, `lng`(처음 중심, 없으면 서울시청), `q`(처음 검색어). 처음 열리면 중심 주변 "헬스장" 검색(services.Places.keywordSearch, 반경 3km, 거리순)을 핀으로.
- '내 위치' 버튼: `navigator.geolocation`(실패하면 조용히 무시).
- 핀/목록 누르면 카드(이름·주소·거리·전화) + '이 헬스장 선택' 버튼. 지도를 길게 누르거나 '여기로 지정'으로 검색에 없는 곳도 고를 수 있다(이름 빈 값, 주소는 services.Geocoder.coord2Address).
- 선택 결과 JSON(1절 item 모양, provider "KAKAO", 직접 지정이면 placeId 없음):
  - `window.FitlogBridge.postMessage(JSON 문자열)` (Flutter WebView JavaScriptChannel), 있으면
  - `window.parent.postMessage({type:"fitlog.place", place}, location.origin)` (웹앱 iframe), 부모가 자신이 아니면
- CSP: `frame-ancestors 'self'`, 스크립트·이미지·연결은 `'self' 'unsafe-inline' https://*.kakao.com https://*.daumcdn.net https://*.kakaocdn.net`. 키 외 사용자 데이터 없음.
- 한국어 UI, 모바일 우선, 다크 모드 대응.

## 3. MCP `search_gyms` (읽기)

입력 `{ query?: string, near?: { lat, lng }, radiusM?: int }` → 1절 결과 items(최대 15) + 텍스트 요약. 키 없으면 isError + `PLACE_SEARCH_NOT_CONFIGURED`. 설명: "사용자가 다니는 헬스장 이름·지역으로 찾을 때. 결과에서 사용자가 고른 것만 save_location 의 place(provider KAKAO, placeId, address, lat, lng)로 저장. 결과를 지어내지 말 것."
e2e: 호출 케이스 추가. 키 없는 환경에선 PLACE_SEARCH_NOT_CONFIGURED 오류를 정상으로 본다. 도구 수 +1.

## 4. 앱·웹

- 시작할 때(또는 운동 장소 화면 열 때) `/v1/places/config` 읽기. map=false면 지도 버튼 숨김.
- 운동 장소 목록: '지도에서 헬스장 찾기' 버튼 → 지도 화면 → 고르면 새 장소 시트가 이름·주소가 채워진 채로 열리고 저장 시 `place{address,lat,lng,provider,placeId}`를 보낸다.
- 장소 상세(이미 있는 장소): '지도에서 위치 지정' → 고르면 place만 바꿔 PUT(기구·다른 값 유지). 이름은 바꾸지 않는다.
- 안드로이드: `webview_flutter`로 `${apiBaseUrl}/map-picker?lat&lng` 전체 화면, JavaScriptChannel `FitlogBridge`. 위치 권한(ACCESS_COARSE/FINE_LOCATION) + WebView geolocation 허용(webview_flutter_android의 geolocation 콜백). 권한 거부면 지도는 그대로 쓰고 '내 위치'만 안 됨.
- 웹(Flutter web, 서버와 같은 주소): `HtmlElementView` iframe으로 `/map-picker`를 띄우고 `window.onMessage`에서 `type == "fitlog.place"`만 받는다(origin 확인).
- 상세의 위치 줄: 주소 + (좌표 있으면) '지도에서 보기'(카카오맵 링크 `https://map.kakao.com/link/map/<이름>,<lat>,<lng>`, url_launcher).
