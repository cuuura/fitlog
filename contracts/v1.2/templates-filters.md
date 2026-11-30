# v1.2 4차 — 템플릿 보강과 프로그램 추가 시트 필터(PRG-22 마무리)

2026-11-30 작성(W3). 근거 `templates/TEMPLATE-PLAN.md` 3-2절 '아직 남은 2차'·'남은 근사'. 엔진·스키마는 바꾸지 않는다(PRG-19 RPE, PRG-20 슬롯·총 반복, PRG-21 시간 세트가 이미 있음). DB 마이그레이션 없음.

## 1. 템플릿

템플릿은 코드 카탈로그(`ProgramTemplates.all` + 서버 `resources/programs/*.json`)이고 서버가 뜰 때 `program` 테이블에 upsert 한다. 그래서 새 템플릿은 JSON 한 개와 목록 한 줄이다(고정 id 26·27, 뒤에 추가).

| id 끝자리 | key | 이름 | aka(원본) |
| --- | --- | --- | --- |
| 1a | `rpe-fullbody-3day` | 4-4-8 RPE 전신 3일 | Ivysaur 4-4-8 |
| 1b | `wendler-531-sst` | 4주 웨이브 + 고르는 보조 | 5/3/1 Simplest Strength Template |

- `rpe-fullbody-3day`: 주 3일 전신. 2주 사이클로 A주(4회 세트)·B주(8회 세트)가 번갈아 온다. 본운동은 `load RPE`(목표 RPE 8, 마지막 세트 RPE 9)로 기준 1RM(e1rm) 4개(스쿼트·벤치·데드·OHP)만 입력받고, 기록한 탑 세트로 기준 1RM 이 갱신된다. 보조(로우·친업·풀다운)는 반복 범위 DOUBLE. 근사한 점: 원본은 AMRAP 결과로 주 단위 증량, 여기서는 RPE 기록으로 무게가 따라옴. 데드리프트 세트 수 자동 축소 없음.
- `wendler-531-sst`: 5/3/1 4주 웨이브 4일(`family wendler-531`, 라벨 'SST'). 하루 본운동 뒤에 보조 슬롯 3개(밀기·당기기·다리/코어), 슬롯마다 총 반복 50~100(`totalReps`). 종목은 시작할 때나 나중에 고른다(비워도 시작 가능). 디로드 주 보조 제외. 근사한 점: 원본은 날마다 보조를 따로 고르지만 여기서는 슬롯 3개를 4일이 같이 쓴다(한 번 고르면 끝, 이후 swap 으로 바꿈).
- `rippler-12week`(기존, 같은 id·key 수정): T3 보조를 '세트 × 10~12회 범위'에서 블록별 `totalReps`(5세트→50~60, 4→40~48, 3→30~36, 2→20~24)로 바꾼다. 블록마다 별도 세트 정의를 주 `skip` 으로 켠다. 진행 중인 인스턴스는 정의 사본이라 영향 없음. 설명 문구의 'T3는 총 반복 대신 범위' 근사 설명은 지운다.
- 표시 필드(level·family·aka·rules·category)는 모두 채운다. `sessionMinutes` 는 서버가 계산. 이름은 자체 일반 이름, 원 이름은 `aka` 에만 둔다(앱이 '흔히 ○○로 알려진 구성을 참고했습니다' 문장을 붙인다. description 에는 쓰지 않는다).

## 2. ProgramSummary 선택 필드 `equipment`

- `equipment: string[]` (선택). 그 프로그램에 필요한 기구 코드(`EQUIPMENT_CODES`)의 합집합, 알파벳순. 정의의 lift `exercise`·`ladder` 종목의 `exercise.equipment` 합. **슬롯 lift 는 포함하지 않는다**(고르는 종목은 장소 후보 API 가 걸러 줌). 내 종목(기구 빈 배열)은 기여 없음. 계산하지 못하면 생략.
- 목록 `GET /v1/programs`와 MCP 프로그램 요약에 같이 나간다. 상세 `Program` 에는 넣지 않는다.
- 호환: 구버전 앱은 모르는 키를 무시한다. 새 앱은 키가 없으면(구버전 서버) 그 프로그램을 기구 판정에서 '가능'으로 본다.
- 기간 필터용 새 필드는 없다. 기존 `totalWeeks`(phases 주 합계 또는 `durationWeeks`)를 쓴다.

## 3. 앱 — 프로그램 추가 시트(`features/programs/program_add_sheet.dart`)

- 기간 칩 줄(키 `programs-duration-filter`): 전체 | 정해진 기간 없음(`totalWeeks == null`) | ~8주(1~8) | 9~12주 | 12주 넘게(13+). 템플릿·내 프로그램 둘 다에 적용하며 다른 칩과 AND.
- '지금 장소 기구로 가능한 것만' 토글(`FilterChip`, 키 `programs-filter-location`): 현재 장소(`currentLocationProvider`)가 있을 때만 보인다(없으면 숨김). 켜면 `program.equipment ⊆ location.equipment` 인 것만(장소 기구가 비어 있으면 모두 가능, `equipment` 가 null 이면 가능으로 본다 — `exerciseAvailableAt` 과 같은 규칙). 기본 꺼짐.
- 필터를 하나라도 켜면 추천 구역은 숨긴다(기존 규칙).
- 문구는 `app_ko.arb`·`app_en.arb` 끝에 `gapW3` 접두어.
