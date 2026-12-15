// 한쪽씩 거는 종목의 "한쪽 무게". plate_hint.dart 와 같은 규칙(바벨 봉·기구 loadBasis)으로 판단하는 순수 함수.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/plates.dart';
import '../../core/units.dart';
import '../locations/locations_logic.dart';
import 'machine_logic.dart' show locateMachine;
import 'session_controller.dart' show exerciseMapProvider;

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
  bool plateLoadedByName = false,
}) {
  if (weightKg == null || weightKg <= 0) return null;
  if (machine != null && machine.loadBasis != null) {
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
  // 기구 정보가 없지만 이름으로 양쪽에 원판을 거는 기구(레그 프레스 등)로 보이면 절반을 보여 준다.
  if (type == ExerciseType.MACHINE && plateLoadedByName) return weightKg / 2;
  if (type != ExerciseType.BARBELL) return null;
  final plan = computePlates(weightKg: weightKg, unit: unit, location: location);
  if (plan == null || plan.perSideTarget <= 0) return null;
  // perSideTarget 은 plan.unit 단위(장소가 있으면 kg, 없고 lb 표시면 lb).
  return plan.unit == WeightUnit.LB ? Units.fromDisplay(plan.perSideTarget, WeightUnit.LB) : plan.perSideTarget;
}

/// 기구 표기 방식을 모를 때 이름으로 짐작한다: 양쪽에 원판을 거는 기구(레그 프레스·핵 스쿼트 등).
/// 기구를 등록해 표기 방식을 정하면 그 값이 우선한다.
bool looksPlateLoaded(String name) {
  final n = name.toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
  const hints = [
    'legpress', '레그프레스', 'hacksquat', '핵스쿼트', 'plateloaded', '플레이트로드',
  ];
  return hints.any(n.contains);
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
  String? exerciseId,
  bool watch = true,
}) {
  final ex = exerciseId == null
      ? null
      : (watch ? ref.watch(exerciseMapProvider) : ref.read(exerciseMapProvider)).value?[exerciseId];
  final all = (watch ? ref.watch(locationsProvider) : ref.read(locationsProvider)).value ?? const <GymLocation>[];
  final location = watch ? ref.watch(currentLocationProvider) : ref.read(currentLocationProvider);
  return perSideKgOf(
    type: type,
    weightKg: weightKg,
    unit: unit,
    location: location,
    machine: machineId == null ? null : locateMachine(all, machineId)?.machine,
    plateLoadedByName:
        ex != null && (looksPlateLoaded(ex.nameKo) || looksPlateLoaded(ex.nameEn ?? '')),
  );
}
