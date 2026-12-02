# 체성분·인바디 (BDY-4 Health Connect, BDY-3 결과지 사진 인식)

iOS(HealthKit)는 이번 범위가 아니다. 다만 코드 구조는 나중에 HealthKit 을 같은 인터페이스로 붙일 수 있게 둔다(source HEALTHKIT 은 DB 에 이미 있음).

## 0. 결정

- 공식 인바디 API 연동은 하지 않는다(BDY-4 "필요하면"). 인바디 기기·앱(InBody, 삼성 헬스 등)이 Health Connect(Android)·HealthKit(iOS)에 써 둔 값을 **앱이 읽어 기존 `body_measurement` 동기화로 올린다**. 서버에 새 수집 API 없음.
- 결과지 사진은 **기기에서 글자 인식**(Android: ML Kit Text Recognition 한국어 모델)하고, 인식한 글자만 서버 `POST /v1/body/ocr/parse` 로 보내 항목을 뽑는다. **사진은 서버로 보내지 않는다**(건강 정보 최소 수집). 해석 규칙은 서버에만 둔다(앱 업데이트 없이 개선).
- 사진 인식 결과는 저장 전 확인 화면에서 사용자가 고친 뒤 저장(BDY-3 "저장 전 확인"). 저장 출처 `OCR`.
- 같은 날 여러 출처가 있으면 화면 표시는 MANUAL > OCR > HEALTH_CONNECT/HEALTHKIT 우선(기능 정의서 규칙). 기록은 모두 남긴다.
- 웹은 Health Connect·사진 인식이 없다. 확장 항목 표시·직접 입력만.

## 1. DB — V20__body_composition.sql

```sql
ALTER TABLE body_measurement ADD COLUMN body_fat_mass_kg   numeric(5,2) CHECK (body_fat_mass_kg BETWEEN 1 AND 150);
ALTER TABLE body_measurement ADD COLUMN lean_body_mass_kg  numeric(5,2) CHECK (lean_body_mass_kg BETWEEN 10 AND 150); -- 제지방량
ALTER TABLE body_measurement ADD COLUMN total_body_water_kg numeric(5,2) CHECK (total_body_water_kg BETWEEN 5 AND 100);
ALTER TABLE body_measurement ADD COLUMN protein_kg         numeric(4,2) CHECK (protein_kg BETWEEN 1 AND 40);
ALTER TABLE body_measurement ADD COLUMN mineral_kg         numeric(4,2) CHECK (mineral_kg BETWEEN 0.5 AND 15);
ALTER TABLE body_measurement ADD COLUMN bone_mass_kg       numeric(4,2) CHECK (bone_mass_kg BETWEEN 0.5 AND 15);
ALTER TABLE body_measurement ADD COLUMN visceral_fat_level integer      CHECK (visceral_fat_level BETWEEN 1 AND 30);
ALTER TABLE body_measurement ADD COLUMN bmr_kcal           integer      CHECK (bmr_kcal BETWEEN 500 AND 5000);
ALTER TABLE body_measurement ADD COLUMN inbody_score       integer      CHECK (inbody_score BETWEEN 0 AND 120);
ALTER TABLE body_measurement ADD COLUMN external_key       text;        -- 외부 출처 식별(예: Health Connect 기록 시각), 표시·중복 확인용

ALTER TABLE body_measurement DROP CONSTRAINT body_measurement_any_value_check;
ALTER TABLE body_measurement ADD CONSTRAINT body_measurement_any_value_check CHECK (
    weight_kg IS NOT NULL OR body_fat_pct IS NOT NULL OR skeletal_muscle_kg IS NOT NULL OR
    body_fat_mass_kg IS NOT NULL OR lean_body_mass_kg IS NOT NULL OR total_body_water_kg IS NOT NULL OR
    protein_kg IS NOT NULL OR mineral_kg IS NOT NULL OR bone_mass_kg IS NOT NULL OR
    visceral_fat_level IS NOT NULL OR bmr_kcal IS NOT NULL OR inbody_score IS NOT NULL);
```

source CHECK 는 V1 에 이미 `MANUAL, HEALTH_CONNECT, HEALTHKIT, OCR` 이 있다(그대로).

## 2. 동기화·API 모양

`BodyMeasurement`(REST `GET/POST /v1/body/measurements`, sync push/pull `body_measurement` payload, export, 트레이너 열람) 에 선택 필드 추가:

`bodyFatMassKg?, leanBodyMassKg?, totalBodyWaterKg?, proteinKg?, mineralKg?, boneMassKg?, visceralFatLevel?, bmrKcal?, inbodyScore?, externalKey?`

- 옛 앱이 새 필드 없이 push 하면 **기존 값을 지우지 않는다**(payload 에 키가 없으면 유지, 키가 있고 null 이면 지움). 기존 weightKg 등도 같은 규칙인지 확인하고 다르면 새 필드만이라도 이 규칙.
- 범위 밖 값은 기존과 같은 검증 오류(VALIDATION).
- MCP `log_body_measurement` 에 같은 선택 필드 추가(도구 설명에 "인바디 결과지 수치"). e2e 케이스 갱신.
- 분석 신체 수치(웹 '균형과 몸')·앱 신체 수치 그래프에서 고를 수 있는 항목에 체지방량·제지방량·기초대사량·내장지방 레벨 추가(값이 있는 항목만 보임).

## 3. Health Connect·HealthKit 수집 (앱)

플러그인: `health`(Health Connect + HealthKit 공용, 이번엔 Android 만 연결). Android minSdk 26 이상, 매니페스트 권한·권한 근거 액티비티(개인정보처리방침 링크) 필수.

읽는 항목(읽기 권한만, 쓰기 없음):

| 앱 필드 | Health Connect | HealthKit |
| --- | --- | --- |
| weightKg | Weight | bodyMass |
| bodyFatPct | BodyFat | bodyFatPercentage |
| leanBodyMassKg | LeanBodyMass | leanBodyMass |
| boneMassKg | BoneMass | — |
| totalBodyWaterKg | BodyWaterMass | — |
| bmrKcal | BasalMetabolicRate(kcal/일) | basalEnergyBurned 는 하루 합계라 제외 |

- 같은 시각(분 단위로 자른 measuredAt)의 값들을 **한 측정 기록으로 묶는다**(인바디는 한 번 재면 여러 기록을 같은 시각에 씀).
- 기록 id 는 결정적으로 만든다: UUIDv5(네임스페이스 고정, `"{userId}|{source}|{measuredAt 분 ISO UTC}"`) → 다시 가져와도 같은 id 로 upsert. externalKey = `"{source}:{measuredAt 분 ISO}"`.
- 우리 앱이 직접 쓴 값(MANUAL·OCR)은 Health Connect 에 쓰지 않으므로 순환 없음. 다른 앱 데이터 중 출처(dataOrigin)가 우리 패키지면 건너뛴다.
- 가져오기 범위: 처음 켤 때 최근 365일, 이후 마지막 가져온 시각 이후만. 사용자가 앱에서 지운 HC 기록(로컬 묘비가 있는 id)은 다시 살리지 않는다.
- 실행 시점: 설정에서 켜면 즉시 1회, 이후 앱이 전면으로 올 때(하루 최대 몇 번, 마지막 가져오기 후 1시간 이상) + "지금 가져오기" 버튼. 백그라운드 작업은 v2.0 범위 밖.
- 설정 → "건강 앱 연동"(Health Connect): 켜기 스위치, 권한 상태, 마지막 가져온 시각·가져온 개수, 지금 가져오기, Health Connect 미설치 시 설치 안내(Play 스토어 링크).
- 웹·권한 거부·미지원 기기에서는 메뉴를 숨기거나 이유를 보여 준다.

## 4. 결과지 사진 인식 (BDY-3)

### 4.1 서버 `POST /v1/body/ocr/parse`

요청: `{ "text": "<인식한 전체 글자, 줄바꿈 유지>", "lines"?: ["..."], "locale"?: "ko" }` (text 최대 20,000자)

응답 200:
```json
{
  "fields": {
    "weightKg":        { "value": 72.3, "raw": "체중 72.3 kg", "confidence": "HIGH" },
    "skeletalMuscleKg": { "value": 33.1, "raw": "...", "confidence": "HIGH" },
    "bodyFatMassKg":   { ... }, "bodyFatPct": { ... }, "leanBodyMassKg": { ... },
    "totalBodyWaterKg": { ... }, "proteinKg": { ... }, "mineralKg": { ... },
    "visceralFatLevel": { ... }, "bmrKcal": { ... }, "inbodyScore": { ... }
  },
  "measuredAt": "2026-11-30T09:12:00+09:00",
  "bmi": 23.4,
  "warnings": [ { "code": "FAT_PCT_MISMATCH", "message": "체지방률이 체지방량/체중과 맞지 않아요" } ]
}
```
- 못 찾은 항목은 `fields` 에서 빠진다. 하나도 못 찾으면 200 + 빈 fields + warning `NOTHING_FOUND`.
- `confidence`: HIGH(라벨 바로 뒤 숫자, 범위 안, 교차 검증 통과) / LOW(라벨에서 떨어져 있거나 교차 검증 불일치).
- `measuredAt`: 결과지의 측정 일시(`2026.11.30 09:12`, `2026-11-30`, `2026/11/30` 등)를 찾으면 넣고 없으면 생략. 시간대는 요청 사용자 설정 tz(없으면 Asia/Seoul).
- `bmi` 는 정보용(저장 안 함, 앱이 키로 다시 계산).

해석 규칙(서버 `body/ocr/InBodyTextParser.kt`, 순수 함수, 단위 테스트 필수):
- 라벨 사전(한/영, 공백·대소문자 무시): 체중/Weight, 골격근량/Skeletal Muscle Mass/SMM, 체지방량/Body Fat Mass, 체지방률/Percent Body Fat/PBF, 제지방량/Fat Free Mass/FFM, 체수분/Total Body Water/TBW, 단백질/Protein, 무기질/Minerals, 내장지방레벨/Visceral Fat Level, 기초대사량/Basal Metabolic Rate/BMR, 인바디점수/InBody Score, BMI.
- 라벨 뒤 첫 숫자를 값으로 잡고, 그 뒤 괄호·`~`·`-` 로 된 **표준 범위**(예: `(55.0~70.0)`)는 버린다. 같은 라벨이 여러 번 나오면(체성분 분석표 + 이력 표) 첫 번째 블록 우선.
- 단위: kg·%·kcal·점·레벨. lb 결과지(`lb` 표시)는 kg 로 환산하고 warning `CONVERTED_FROM_LB`.
- 범위 검증은 DB CHECK 와 같은 범위. 벗어나면 그 항목 제외 + warning `OUT_OF_RANGE`.
- 교차 검증: 체지방량/체중×100 과 체지방률 차이 > 1.5%p → 두 항목 LOW + `FAT_PCT_MISMATCH`. 체중 ≈ 체지방량 + 제지방량(±1kg) 아니면 LOW.
- 흔한 인식 오류 보정: `O→0`, `l/I→1`, 쉼표 소수점 `72,3 → 72.3`, 숫자 사이 공백 `7 2.3` 은 보정하지 않음(LOW).
- 레이트리밋 API 버킷, 요청 본문 로그에 남기지 않음(건강 정보).

### 4.2 앱 흐름

신체 수치 화면(내 정보) → "결과지 찍기" → 카메라/갤러리(image_picker) → 기기 OCR → 서버 parse → **확인 시트**(항목별 값 칸, LOW 는 주황 표시, 측정 일시, 원문 보기 접기) → 저장(source OCR, 새 UUIDv7) → 신체 수치 목록. 오프라인이면 parse 불가 안내 후 직접 입력 시트로.

신체 수치 직접 입력 시트에 "더 보기"로 확장 항목(체지방량·제지방량·체수분·단백질·무기질·내장지방 레벨·기초대사량·인바디 점수) 입력 칸 추가. 목록·상세는 값이 있는 항목만 보이고 출처 칩(직접·사진·Health Connect·건강) 표시.
