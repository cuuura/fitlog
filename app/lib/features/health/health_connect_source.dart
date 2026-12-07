// Health Connect 구현(`health` 플러그인). 안드로이드 전용: 이 파일의 클래스는 웹·테스트에서 만들지 않는다.
import 'package:health/health.dart';

import 'health_source.dart';

class HealthConnectSource implements HealthSource {
  HealthConnectSource({Health? health}) : _health = health ?? Health();
  final Health _health;
  bool _configured = false;

  /// 플러그인 종류 → 앱 항목. 뼈 무게(BoneMass)는 `health` 플러그인이 아직 읽지 못해 빠져 있다(v14 기준).
  /// 기초대사량은 안드로이드에서 BASAL_ENERGY_BURNED 가 BasalMetabolicRate(kcal/일)로 대응한다.
  static const _types = {
    HealthDataType.WEIGHT: HealthMetric.weight,
    HealthDataType.BODY_FAT_PERCENTAGE: HealthMetric.bodyFat,
    HealthDataType.LEAN_BODY_MASS: HealthMetric.leanBodyMass,
    HealthDataType.BODY_WATER_MASS: HealthMetric.bodyWater,
    HealthDataType.BASAL_ENERGY_BURNED: HealthMetric.bmr,
  };
  static final _typeList = _types.keys.toList();

  @override
  String get sourceName => 'HEALTH_CONNECT';

  Future<void> _ensureConfigured() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<HealthAvailability> availability() async {
    final s = await _health.getHealthConnectSdkStatus();
    return switch (s) {
      HealthConnectSdkStatus.sdkAvailable => HealthAvailability.available,
      HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired => HealthAvailability.needsInstall,
      _ => HealthAvailability.unavailable,
    };
  }

  @override
  Future<bool> hasPermissions() async => (await grantedMetrics()).isNotEmpty;

  /// Android 의 hasPermissions 는 넘긴 종류가 *모두* 허용일 때만 true 라서, 하나씩 물어 부분 허용도 알아낸다.
  @override
  Future<Set<HealthMetric>> grantedMetrics() async {
    await _ensureConfigured();
    final out = <HealthMetric>{};
    for (final e in _types.entries) {
      try {
        if (await _health.hasPermissions([e.key]) ?? false) out.add(e.value);
      } catch (_) {}
    }
    return out;
  }

  @override
  Future<bool> requestPermissions() async {
    await _ensureConfigured();
    final ok = await _health.requestAuthorization(_typeList);
    // 30일보다 오래된 기록(처음 가져오기 365일)은 과거 기록 읽기 권한이 따로 필요하다. 거부돼도 최근 30일은 가져온다.
    try {
      if (ok && await _health.isHealthDataHistoryAvailable() && !await _health.isHealthDataHistoryAuthorized()) {
        await _health.requestHealthDataHistoryAuthorization();
      }
    } catch (_) {}
    return ok;
  }

  @override
  Future<List<HealthRecord>> readMetric(HealthMetric metric, DateTime from, DateTime to) async {
    await _ensureConfigured();
    final type = _types.entries.firstWhere((e) => e.value == metric).key;
    final points = await _health.getHealthDataFromTypes(types: [type], startTime: from, endTime: to);
    final out = <HealthRecord>[];
    for (final p in points) {
      final v = p.value;
      if (p.type != type || v is! NumericHealthValue) continue;
      out.add(
        HealthRecord(
          metric: metric,
          value: v.numericValue.toDouble(),
          time: p.dateFrom,
          originPackage: p.sourceId.isEmpty ? null : p.sourceId,
        ),
      );
    }
    return out;
  }

  @override
  Future<void> openInstall() => _health.installHealthConnect();
}
