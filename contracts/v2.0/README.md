# v2.0 계약 — 트레이너·인바디 (Android 먼저)

로드맵 v2.0(ACC-4, TRN-1~3, BDY-3·4). 사용자 결정(2026-12-02): iOS(Apple 로그인·HealthKit·Live Activity·App Attest 포함)는 이번에 하지 않고, 안드로이드 구현이 끝난 뒤 iOS 빌드 단계에서 한다. 이 폴더가 서버·앱 공통 기준이다.
구현 중 계약을 바꿔야 하면 구현자가 고치지 말고 리드에게 올린다.

| 문서 | 범위 |
| --- | --- |
| [trainer.md](trainer.md) | ACC-4 트레이너 기능 켜기, TRN-1 초대 코드 연결, TRN-2 프로그램 배정·수정, TRN-3 기록 열람·피드백 |
| [body-composition.md](body-composition.md) | BDY-4 Health Connect 수집, 인바디 항목 확장, BDY-3 결과지 사진 인식(기기 OCR + 서버 해석) |

DB 마이그레이션: `V19__trainer.sql`(trainer.md), `V20__body_composition.sql`(body-composition.md).
푸시 직전 main 의 최신 번호를 확인해 겹치면 다음 번호로 올린다(Flyway outOfOrder 켜짐).

공통 규칙
- 에러 형식·인증·UUIDv7·시간 형식은 v0.1 conventions.md 그대로.
- 새 MCP 도구를 추가하면 e2e/run.py 호출 케이스를 같이 넣는다.
- 앱 화면은 core/ui 공통 부품(confirmAction, showFormSheet, RowMenu, showUndoSnack, UnsavedGuard, BottomActionBar) 규칙을 따른다. AlertDialog 직접 사용 금지.
- 서버 응답에 새 필드·새 enum 값을 넣으면 앱 DTO 는 모르는 값을 견뎌야 한다(옛 APK 보호).
