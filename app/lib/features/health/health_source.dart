// 건강 앱(Health Connect, 나중에 HealthKit) 읽기 경계(v2.0 body-composition.md §3).
// 플러그인은 이 인터페이스 뒤에 두고 테스트는 가짜를 쓴다. iOS 는 같은 인터페이스로 HealthKit 구현을 더 붙이면 된다.

/// 읽는 항목. 값은 이미 앱 단위로 맞춰 들어온다: 질량 kg, 체지방 %, 기초대사량 kcal/일.
enum HealthMetric { weight, bodyFat, leanBodyMass, boneMass, bodyWater, bmr }

/// 건강 앱에서 읽은 기록 하나.
class HealthRecord {
  const HealthRecord({required this.metric, required this.value, required this.time, this.originPackage});
  final HealthMetric metric;
  final double value;
  final DateTime time;

  /// 이 값을 쓴 앱의 패키지 이름(Health Connect dataOrigin). 우리 앱이 쓴 값은 건너뛴다.
  final String? originPackage;
}

enum HealthAvailability {
  /// 쓸 수 있다.
  available,

  /// Health Connect 앱 설치·업데이트가 필요하다(안드로이드 13 이하).
  needsInstall,

  /// 이 기기에선 쓸 수 없다(안드로이드 9 미만, 업무 프로필 등) → 메뉴를 숨기거나 이유를 보여 준다.
  unavailable,
}

abstract interface class HealthSource {
  /// 출처 문자열. 기록 id·externalKey 에 쓴다(MeasurementSource 이름과 같다).
  String get sourceName;

  Future<HealthAvailability> availability();

  /// 읽기 권한이 하나라도 이미 있는가(일부만 허용해도 true: 허용된 항목만 가져온다).
  Future<bool> hasPermissions();

  /// 항목별 읽기 권한. 허용된 항목만 담는다. 확인에 실패한 항목은 허용 안 된 것으로 본다.
  Future<Set<HealthMetric>> grantedMetrics();

  /// 권한 요청 화면을 띄운다. 모두 허용되면 true.
  Future<bool> requestPermissions();

  /// 항목 하나의 [from, to) 사이 기록. 항목마다 따로 읽어 한 항목이 실패해도 나머지는 가져온다. 실패하면 예외.
  Future<List<HealthRecord>> readMetric(HealthMetric metric, DateTime from, DateTime to);

  /// 설치 화면(스토어)을 연다.
  Future<void> openInstall();
}
