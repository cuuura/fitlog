# AI 처방 검증 3단계: 무게 의미(한 손·보조)·1RM 신뢰도·시나리오 미리보기·증량 조건 (2026-12-02)

검토 https://claude.ai/artifact/Pun4o59DmWSXesKYqD7agi 3단계. 사용자 승인 "3단계 시작해"(2026-12-02).
선행: `prescription-guard.md`(1단계), `program-history.md`(2단계), `location-uses-bundle1.md` 1절(기구 무게 표기 loadBasis).
사용자 결정(2026-12-02): **'한쪽 원판'은 헬스장 기구(loadBasis)에만** 둔다. 종목에는 한 손(PER_HAND)과 보조(ASSISTED)만, 이름은 `weightMeaning`.

모든 새 필드는 선택이다. 옛 APK·옛 AI 호출은 그대로 동작해야 한다. DB는 V26(`V26__weight_meaning.sql`, main에 있음), 테이블 `Exercises.weightMeaning`, `UserSettingsTable.exerciseWeightMeanings`.
**과거 기록은 재해석하지 않는다**: 저장된 weightKg 숫자는 그대로고, 의미는 표시·계산 규칙만 바꾼다.

## 1. 종목 무게 의미 (weightMeaning)

- 값: `PER_HAND`(덤벨 한 개 무게), `ASSISTED`(어시스트 기구의 보조 무게, 가벼울수록 어렵다), 없음 = 보통.
- 유효 값 = 사용자 덮어쓰기(`user_settings.exercise_weight_meanings`, `"NORMAL"`은 '보통으로 덮어씀') > 종목 기본값(`exercise.weight_meaning`, V26 시드: DUMBBELL 종목 PER_HAND, 어시스트 풀업 머신 ASSISTED) > 없음.
- 설정 API: `exerciseWeightMeanings` 맵, `exerciseUnits`와 같은 merge-patch(null = 덮어쓰기 삭제 → 기본값으로). 종목 응답(`GET /v1/exercises…`, MCP search_exercises·get_profile)에 유효 값 `weightMeaning`.
- 내 종목 생성·수정(REST·MCP create_exercise·import exercises[])에 선택 `weightMeaning`(PER_HAND|ASSISTED|null) → 종목 컬럼.
- MCP 새 도구 없음: `set_exercise_units`처럼 쓰기 위해 기존 **`set_exercise_units` 입력에 선택 `meanings: {exerciseId: PER_HAND|ASSISTED|NORMAL|null}`** 을 더한다(도구 수 유지). 설명 갱신.
- MCP 안내문(INSTRUCTIONS) 한 줄: "덤벨 종목(weightMeaning PER_HAND)의 weightKg 는 한 개 무게입니다(양손 20kg씩 = 20). 어시스트 종목(ASSISTED)의 weightKg 는 보조 무게이며 숫자를 줄이는 것이 강도를 올리는 것입니다."

### 1-1. PER_HAND
표시·안내만 바뀐다. 볼륨·1RM·PR 계산은 지금처럼 숫자 그대로(과거와 비교 일관성). 앱은 무게 옆에 '한 손', MCP 응답 세트에 `weightMeaning`.

### 1-2. ASSISTED (계산이 바뀐다)
- **증량 방향 반대**: 그 종목이 주인인 상태 키(lift)의 진행 규칙에서 성공 시 working/TM을 `incrementKg`만큼 **빼고**(0 아래로는 안 감), 실패 디로드는 `× (1 + deloadPercent)`(보조를 늘림), CUSTOM `ADD_KG`는 빼기, `SUBTRACT_KG` 실패는 더하기, `MULTIPLY` 실패는 `× (2 − factor)`. 엔진 `EngineSettings.assistedExerciseIds`로 넘긴다(Replay `engineSettings`가 채움).
- **반올림은 위로**(보조를 더 주는 쪽이 안전): 중량 단계 프로필이 있으면 `ceilValidKg`(raw 이상 중 가장 작은 유효 값, 최댓값 넘으면 최댓값), 없으면 원판 단위 올림.
- **1RM·실행 가능성 제외**: ASSISTED 종목은 현재 1RM·추정 1RM을 계산하지 않고(`currentOneRm` null), tooHeavy·1단계 차단·LOOKS_LIKE_ONE_RM 대상이 아니다. oneRm 입력은 그 키에 오류("보조 종목은 1RM 대신 working(보조 무게)을 주세요").
- **PR·최고 기록**: 기록·통계의 '최고 무게' 류는 ASSISTED 종목에서 **가장 낮은 보조 무게**(같은 횟수 이상 조건은 기존 규칙)로 계산하고 응답에 `lowerIsBetter: true`. e1RM 류 필드는 null. 볼륨 합계에서 ASSISTED 세트는 제외.
- 시작 제안(`/suggest`)은 ASSISTED 키에 percent·suggestedKg를 주지 않는다(직접 입력).

## 2. 1RM 신뢰도

`records/Strength.kt` `currentOneRm` 개정:
- 지금: 실측(TESTED)이 있으면 날짜와 상관없이 1순위. → **실측·환산이 180일보다 오래됐고 최근 90일 추정(ESTIMATED)이 있으면 최근 추정을 쓴다.** 그 외 순서는 그대로(실측 > 환산 > 90일 추정 > 유추).
- `CurrentOneRm`에 선택 필드: `ageDays`(기준 값의 나이), `confidence`(HIGH = 실측·환산 90일 이내 / MEDIUM = 실측·환산 180일 이내, 또는 6회 이하 세트로 만든 45일 이내 추정 / LOW = 그 밖, 유추 포함), `recentEstimateKg`(최근 90일 최고 추정, 있으면), `bestEverKg`(모든 기간 최고 추정·실측), `basis`(추정이면 근거 세트 `{date, weightKg, reps}`), `staleWarning`(아래).
- 경고 `STALE_ONE_RM`: 쓰는 값이 실측·환산이고 (a) 180일보다 오래됐는데 최근 기록이 없거나 (b) 최근 90일 추정이 그 값의 90% 미만. 메시지에 두 값과 날짜.
- 노출: MCP `get_strength_summary` 종목별(위 필드 전부), 1단계 `basis`·차단 violations의 1RM 항목(`oneRmAgeDays`, `confidence`), REST 1RM 조회(`GET /v1/exercises/{id}/one-rm/current` 또는 지금 1RM을 돌려주는 곳)와 `/suggest` 항목.
- 1단계 차단의 '신뢰 1RM'은 그대로(MEASURED·CALCULATED·ESTIMATED). 다만 `confidence = LOW`면 차단하지 않고 경고만(오래된 값으로 막지 않음).

## 3. 시나리오 미리보기 (preview_program)

MCP `preview_program`과 REST 미리보기(`previewStart`)에 선택 입력 `scenario`:
- `HOLD`(기본, 지금 동작: 결과를 가정하지 않은 계획)
- `ALL_SUCCESS`: 매 회차 모든 세트를 목표 횟수(범위면 윗값, AMRAP이면 reps+2)로 해냈다고 가정해 다음 회차를 계산.
- `ALL_FAIL`: 매 회차 첫 본세트부터 목표보다 2회 적게 했다고 가정.
- `FAIL_EVERY`: `failEvery: n`(2~6) 회차마다 실패, 나머지는 성공.
엔진 순수 함수 `ProgramEngine.simulate(def, state, scenario, count, settings): List<PlannedWorkout>`로 가짜 완료 이벤트를 접어(fold) 만든다. DB에 아무것도 쓰지 않는다.
응답: 세션마다 `projected: true`(첫 회차 제외, 결과에 따라 달라짐), 세션마다 `events`(그 회차 뒤 엔진이 한 일 요약: `INCREASE`·`HOLD`·`DELOAD`·`STAGE_CHANGE`와 키·전후 값). 중량 단계·보조 반전·디로드가 다 반영된다.

## 4. 증량 조건과 다음 유효 중량

- `Rule.Custom.success`에 선택 `requireRir: Boolean`(기본 false). true면 성공 판정에 **기록된 RIR이 있는 세트는 RIR ≥ 목표 rir**(세트 rir > 리프트 rir > 프로그램 defaultRir, 없으면 조건 없음)여야 한다. RIR을 안 적은 세트는 지금처럼 횟수로만 판정(사용자 결정 "목표 횟수 미달=실패", RIR은 선택 입력).
- `Rule.Linear`·`Rule.Double`·`Rule.Custom(ADD_KG)`에 선택 `stepUp: Int`(1~3). 그 종목에 중량 단계 프로필이 있으면 증량을 `incrementKg` 대신 **지금 처방 무게에서 프로필 유효 값으로 stepUp칸 위**(ASSISTED면 아래)로 한다. 프로필이 없으면 `incrementKg`. 스키마(`program.schema.json` 두 사본)·검증기 갱신.
- 두 필드 모두 MCP create_program·update_program 설명에 한 줄씩.

## 5. 앱

- 종목 기록 화면 앱바(중량 단계 버튼 옆 ⋮ 또는 같은 메뉴)와 세션 운동 카드 메뉴: '무게 의미' 선택 시트(보통 / 한 손(덤벨 하나) / 보조(어시스트)). 저장은 설정 merge-patch `exerciseWeightMeanings`. 내 종목 만들기·수정 폼에도 같은 선택.
- 표시: 세트 무게 옆 작은 꼬리표 '한 손'·'보조'. ASSISTED 종목은 무게 ± 버튼 방향 안내 없이 그대로 두되, 기록 화면 '최고 기록'을 '최저 보조'로, 그래프 축 제목에 '보조(낮을수록 좋음)'. PR 배지는 서버 `lowerIsBetter`를 따른다(앱이 PR을 직접 계산하는 곳이 있으면 ASSISTED는 낮은 값이 PR).
- 1RM 표시 곳(신체·근력 수치, 시작 화면 1RM 줄, 기준 무게 조정 시트): `staleWarning`이 있으면 주황 안내 한 줄("1RM이 8개월 전 값이에요. 최근 기록으로는 약 N kg"), `confidence` LOW면 '추정' 꼬리표.
- 공통 부품(core/ui) 사용. `start_cards.dart`·`planned_session_view.dart`·`program_start_page.dart`는 다른 스레드가 자주 고치니 1RM 안내는 작은 공용 위젯(새 파일)으로 만들고 그 파일들에는 한 줄로 끼운다.

## 6. 회귀 테스트

| 테스트 | 기대 |
| --- | --- |
| 덤벨 종목 기본 PER_HAND, 설정 NORMAL 덮어쓰기 | 유효 값 바뀜, 기록 숫자 그대로 |
| 어시스트 풀업 LINEAR 성공 | working 30 → 27.5(보조 감소) |
| 어시스트 실패 디로드 | 보조 증가 |
| 어시스트 + 중량 단계 STEP 5, raw 27.5 | 처방 30(올림) |
| 어시스트 oneRm 입력 | 그 키 오류 |
| 어시스트 기록 최고 | 가장 낮은 보조, lowerIsBetter, 볼륨 제외 |
| 실측 1RM 300일 전 + 최근 추정 | 최근 추정 사용, STALE_ONE_RM |
| 실측 1RM 30일 전 | HIGH, 경고 없음 |
| 오래된 실측만(LOW) + 무거운 working | 차단 없이 경고 |
| preview ALL_SUCCESS 6회 | 무게 증가, projected, events INCREASE |
| preview ALL_FAIL | DELOAD 이벤트 |
| preview 후 DB 행 수 | 그대로 |
| requireRir, 기록 RIR 1 < 목표 2 | 성공 아님(HOLD) / RIR 안 적음 → 횟수로 성공 |
| stepUp 1 + SEGMENTS 50→60 | 다음 처방 60 |
