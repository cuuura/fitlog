// v1.2 묶음 2 1-4: 프로그램 시작 미리보기의 locationCheck. 서버가 규칙 A 로 '못 한다'고 확실한 종목만 준다(모름은 없음).
// 새 필드는 모두 선택이므로 어떤 모양이 와도 던지지 않고 건너뛴다.
import 'analysis_dto.dart' show AtLocation, atLocationFrom;

class LocationCheckAlt {
  const LocationCheckAlt({required this.exerciseId, required this.name, this.atLocation});
  final String exerciseId;
  final String name;
  final AtLocation? atLocation;
}

class LocationCheckItem {
  const LocationCheckItem({
    this.liftKey,
    required this.exerciseId,
    required this.exerciseName,
    this.missing = const [],
    this.alternatives = const [],
    this.reason,
  });
  final String? liftKey;
  final String exerciseId;
  final String exerciseName;

  /// 이 장소에 없는 장비 코드.
  final List<String> missing;
  final List<LocationCheckAlt> alternatives;

  /// NO_EQUIPMENT(장비가 없다고 확실함) / NOT_REGISTERED(등록 안 됨, 확인 필요). 없거나 모르는 값이면 null(= NO_EQUIPMENT 처럼 본다).
  final String? reason;

  bool get notRegistered => reason == notRegisteredReason;
  static const notRegisteredReason = 'NOT_REGISTERED';
}

class LocationCheck {
  const LocationCheck({required this.locationId, required this.locationName, this.unavailable = const []});
  final String locationId;
  final String locationName;
  final List<LocationCheckItem> unavailable;

  /// 모양이 이상하면 null(줄·카드를 안 보인다).
  static LocationCheck? tryParse(Object? v) {
    if (v is! Map) return null;
    final name = v['locationName'];
    if (name is! String) return null;
    final items = <LocationCheckItem>[];
    for (final u in (v['unavailable'] is List ? v['unavailable'] as List : const [])) {
      if (u is! Map || u['exerciseId'] is! String) continue;
      final alts = <LocationCheckAlt>[];
      for (final a in (u['alternatives'] is List ? u['alternatives'] as List : const [])) {
        if (a is Map && a['exerciseId'] is String && a['name'] is String) {
          alts.add(
            LocationCheckAlt(
              exerciseId: a['exerciseId'] as String,
              name: a['name'] as String,
              atLocation: atLocationFrom(a['atLocation']),
            ),
          );
        }
      }
      items.add(
        LocationCheckItem(
          liftKey: u['liftKey'] is String ? u['liftKey'] as String : null,
          exerciseId: u['exerciseId'] as String,
          exerciseName: u['exerciseName'] is String ? u['exerciseName'] as String : '',
          missing: [
            for (final m in (u['missing'] is List ? u['missing'] as List : const []))
              if (m is String) m,
          ],
          alternatives: alts,
          reason: u['reason'] is String ? u['reason'] as String : null,
        ),
      );
    }
    return LocationCheck(
      locationId: v['locationId'] is String ? v['locationId'] as String : '',
      locationName: name,
      unavailable: items,
    );
  }
}
