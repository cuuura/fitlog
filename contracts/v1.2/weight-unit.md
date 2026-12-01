# 종목별 무게 단위(kg·lb)와 무게 ± 버튼 (2026-11-28)

사용자 요청: "무게 단위 lbs kg 둘다 선택 가능해야함. 최소단위기능은 그냥 빼고 0.5 1 5 단위로 가감할수있게 변경"

## 1. 원칙
- 저장·전송·MCP 값은 지금처럼 **항상 kg**(소수 둘째 자리). 표시·입력만 종목별 단위(`settings.exerciseUnits`, KG | LB).
- 단위는 **전역 설정이 아니라 종목(exercise)마다** 정한다(기구마다 kg/lb 가 섞여 있어서). 저장: `user_settings.exercise_units` jsonb(`{"<exerciseId>":"KG"|"LB"}`, 없는 종목은 KG, DB 마이그레이션 V10). `GET/PUT /v1/me/settings` 의 `exerciseUnits` 로 읽고 쓴다. PUT 은 merge-patch: 객체의 각 키를 덮어쓰고 값이 null 이면 그 키를 지운다(기본 KG). 값은 KG|LB, 키는 UUID 형식, 아니면 400. 기존 `weightUnit` 필드는 호환용으로 남기되 엔진은 쓰지 않는다.
- 어떤 종목이 LB 이면 그 종목이 나오는 모든 화면(기록 입력, 목록, 그래프, 1RM, 프로그램 규칙, 요약)이 그 종목만 lb 로 보인다.
- 프로그램 자동 계산(서버 엔진)도 종목 단위의 원판 기준으로 맞춘다(아래 3절).

## 2. "최소 단위(반올림 단위)" 사용자 기능 제거
- 프로그램 편집기의 '무게 단위(반올림)' 칸과 규칙 목록의 '반올림' 줄을 앱에서 없앤다. 편집기는 새 정의에 `roundingKg` 를 쓰지 않는다.
- 스키마·검증기는 `roundingKg` 를 계속 **선택 필드**로 받는다(기존 데이터·템플릿·MCP·JSON 가져오기 호환). 템플릿 JSON 의 값은 그대로 둔다(내부 값).
- 엔진의 실제 반올림 단위(effective step, kg 기준):
  1. 정의에 `roundingKg` 가 있으면 그 값.
  2. 없으면 진행 규칙들(progression 의 incrementKg, 표의 incrementKg/amount 중 양수)에서 가장 작은 값 m 을 구해, {0.5, 1, 1.25, 2.5, 5} 중 m 이하인 가장 큰 값. 규칙에 양수 증량이 없으면 2.5.

### 2-1. 사용자 "가장 작은 원판 단위" (minPlateStepKg)
- 사용자 설정 `minPlateStepKg`(kg, 허용 0.5·1·1.25·2.5·5, 없거나 null 이면 기본 **2.5**). `GET/PUT /v1/me/settings` 에 선택 필드로 실린다(PUT: 키가 없으면 유지, null 이면 기본으로 되돌림, 허용 값이 아니면 400 VALIDATION_FAILED). 조회 응답은 저장된 값(없으면 생략 또는 null)을 준다. 클라이언트는 tolerant 하게 읽는다.
- **모든 처방의 실제 반올림 단위 = max(위 effective step, minPlateStepKg)** (kg 기준). 프로그램 단위가 더 크면 그대로, 더 작으면(예: roundingKg 1, 증량 1kg) 사용자 단위로 올린다. 가장 가까운 배수·동률 내림 규칙은 그대로다.
- lb 종목은 이 단위에 lbFriendly 를 적용한다(2.5kg → 5lb, 1.25kg → 2.5lb, 5kg → 10lb, 1kg → 2lb, 0.5kg → 1lb).
- 계획 계산 시점(`ProgramEngine.weightOf` 경로: plan·apply·initialState)에 적용하므로 이미 진행 중인 인스턴스에도 바로 반영된다. 저장된 상태(working·tm)는 다시 쓰지 않는다.
- 같은 규칙을 `GET /v1/programs/{id}/suggest` 의 `suggestedKg`(1RM × %)와 `tm-suggestions`, 피로 감량(deload-today) 무게에도 적용한다(lb 종목은 lb 공간에서 반올림). `suggestedKg` 는 1RM 이 없으면 계속 null.

## 3. lb 종목의 자동 계산
프로그램 lift 의 `exercise.id` 가 LB 인 경우, 엔진은 그 lift 의 무게를 계산하기 직전에 정의의 kg 수치를 lb 원판 기준 값으로 바꿔 쓴다(정의 자체는 안 바꿈, 계산 시점 변환).
- 변환 함수 `lbFriendly(kg)`: lb = kg / 0.45359237, q = (lb >= 2.5 - 0.012 ? 2.5 : 1)  (사용자가 2.5lb 로 입력해 저장한 1.13kg≈2.491lb 가 2lb 가 아니라 2.5lb 로 다뤄지도록 앱과 같은 문턱), lbR = round(lb / q) * q (동률은 올림), 결과 kg = lbR × 0.45359237 (반올림 없이 계산에 사용).
  - 예: 1.13kg→2.5lb, 2.5kg→5lb, 5kg→10lb, 1.25kg→2.5lb, 1kg→2lb, 0.5kg→1lb, 20kg 바→45lb, 10kg→22.5lb.
- 대상: effective step(→ lb step), barKg, progression·표의 incrementKg/amount, Load.Fixed 의 kg, 실패 방법 SUBTRACT_KG 의 값. 퍼센트·비율·횟수는 그대로.
- derive(비율 내림)도 같은 lb step 으로 lb 공간에서 내림.
- 무게 반올림은 lb 공간에서: lb = kg/0.45359237 를 lb step 배수로(가장 가까운 배수, 동률 내림 — 기존 kg 규칙과 같음), 결과를 kg 로 바꿔 **소수 둘째 자리 kg** 로 반환. 바벨 최소는 lbFriendly(barKg).
- 한 프로그램에 KG 종목과 LB 종목이 섞일 수 있다. 무게를 내는 lift(계획 세트의 lift)의 단위로 반올림·바 최소·Fixed·weekly addKg·derive 를 정한다. 상태(TM·working) 증량·감량 규칙은 그 상태 키의 주인 lift 단위를 따른다.
- KG 종목의 계산은 지금과 완전히 같아야 한다(기존 테스트·벡터 불변).
- 종목 단위를 바꾸면 그 뒤 계산(replay 포함)이 새 단위로 다시 된다. 이미 끝난 기록은 바뀌지 않는다.
- 앱 표시: lb 는 소수 첫째 자리(`Units.format`) → 61.24kg 은 "135 lb".

## 4. 무게 ± 버튼
- 무게 입력 칸(세트 기록, 세션 편집, 예정 운동 편집, 프로그램 시작 TM/1RM 카드, TM 조정, 1RM 측정 시트, 편집기 빠진 시작 무게 등 운동 무게 칸)에 − / + 버튼과 **가감 단위 선택(0.5 · 1 · 5)**.
- 단위 숫자는 **그 종목의 단위 기준**(KG 종목은 0.5kg·1kg·5kg, LB 종목은 0.5lb·1lb·5lb).
- 선택한 가감 단위는 기기에 기억(모든 무게 칸 공통, 기본 5). 체중 입력은 대상 아님.
- 기존 고정 2.5kg/5lb 스텝과 프로그램 roundingKg 기반 스텝(programStepKg)은 없앤다.
- TM 제안값(1RM×0.9 등)의 반올림은 kg 2.5 / lb 5 배수.

## 5. MCP
- 값은 계속 kg. `get_profile` 응답에 `exerciseUnits` 를 넣고(종목별 표시 단위, MCP 값은 항상 kg), MCP 안내문(instructions)에 "LB 종목은 kg 값을 lb 로 바꿔 보여 주고, 사용자가 lb 로 말한 무게는 kg 로 바꿔 넣는다"를 명시. 새 도구 없음.

### 2-2. 제안 API `percent` (2026-12-01)

- `GET /v1/programs/{id}/suggest` 각 항목에 선택 필드 `percent`(숫자) 추가: 1RM에 곱해 그 칸 값을 만드는 비율(TM은 `tmPercent`, 작업 무게는 `workingPercent`, E1RM은 1.0).
- 앱은 시작 화면 '1RM이나 든 무게로 계산'에서 추정 1RM × `percent`를 최소 원판 단위로 반올림해 채운다. 옛 서버라 없으면 TM 0.9·작업 무게 0.8.
- 앱은 TM·작업 무게 칸에 1RM의 97% 이상이 들어오면 '1RM을 넣은 것 같다'고 경고한다(사용자 사례: 1RM 104kg을 시작 무게에 넣어 첫 세트가 104kg).
- 2026-12-01 개정(사용자 "1RM 기준으로 계산해야 옳다"): 시작 화면 TM·작업 무게 줄은 **1RM 입력이 기본**. 1RM × `percent`를 원판 단위로 반올림한 값을 결과 줄("→ 시작 무게 82.5 kg (1RM의 80%)로 시작해요")로 보이고 그 값으로 시작한다. '직접 입력'은 보조 버튼. 프로그램 상세 주 구조는 제안값이 있으면 세트마다 "약 N kg"을 붙이고, 비율은 정수(0.5 단위는 그대로)로 표시.
