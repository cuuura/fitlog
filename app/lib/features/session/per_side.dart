// 한쪽씩 거는 종목의 "한쪽 무게". plate_hint.dart 와 같은 규칙(바벨 봉·기구 loadBasis)으로 판단하는 순수 함수.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/plates.dart';
import '../../core/units.dart';
import '../locations/locations_logic.dart';
import 'machine_logic.dart' show locateMachine;

/// 총 무게 [weightKg] 에서 한쪽에 걸리는 무게(kg). 한쪽씩 거는 종목이 아니거나 계산할 수 없으면 null.
///
/// - 기구가 정해진 세트: loadBasis 가 TOTAL 이면 (총 - 빈 무게)/2, PER_SIDE 면 총/2 (빈 무게는 따로).
///   PER_ARM 은 기록 값이 이미 한쪽 값이라, STACK·모름은 한쪽 개념이 없어 null.
/// - 기구가 없는 바벨: (총 - 봉)/2. 봉은 장소의 봉 무게, 장소가 없으면 단위별 기본 봉.
/// - 덤벨 등 나머지: null(덤벨은 원래 한쪽 무게로 적는다).
/// 총 무게가 봉(빈 무게) 이하이면 null.
double? perSideKgOf({
  required ExerciseType type,
  required double? weightKg,
  required WeightUnit unit,
  GymLocation? location,
  GymMachine? machine,
}) {
  if (weightKg == null || weightKg <= 0) return null;
  if (machine != null) {
    switch (machine.loadBasis) {
      case LoadBasis.TOTAL:
        final empty = machine.emptyWeightKg ?? 0;
        return weightKg > empty ? (weightKg - empty) / 2 : null;
      case LoadBasis.PER_SIDE:
        return weightKg / 2;
      case LoadBasis.PER_ARM:
      case LoadBasis.STACK:
      case null:
        return null;
    }
  }
  if (type != ExerciseType.BARBELL) return null;
  final plan = computePlates(weightKg: weightKg, unit: unit, location: location);
  if (plan == null || plan.perSideTarget <= 0) return null;
  // perSideTarget 은 plan.unit 단위(장소가 있으면 kg, 없고 lb 표시면 lb).
  return plan.unit == WeightUnit.LB ? Units.fromDisplay(plan.perSideTarget, WeightUnit.LB) : plan.perSideTarget;
}

/// 숫자만: "30" (단위 없음). [withUnit]이면 "30 kg".
String perSideValueText(double perSideKg, WeightUnit unit, {bool withUnit = false}) =>
    Units.format(perSideKg, unit, withUnit: withUnit);

/// 화면에서 쓰는 계산: 장소·기구 목록을 읽어 [perSideKgOf]를 부른다. [watch]면 build 안에서 구독한다.
double? perSideKgFor(
  WidgetRef ref, {
  required ExerciseType type,
  required double? weightKg,
  required WeightUnit unit,
  String? machineId,
  bool watch = true,
}) {
  final all = (watch ? ref.watch(locationsProvider) : ref.read(locationsProvider)).value ?? const <GymLocation>[];
  final location = watch ? ref.watch(currentLocationProvider) : ref.read(currentLocationProvider);
  return perSideKgOf(
    type: type,
    weightKg: weightKg,
    unit: unit,
    location: location,
    machine: machineId == null ? null : locateMachine(all, machineId)?.machine,
  );
}
