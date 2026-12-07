// PRG-10 세트 무게 옆 원판 괄호 표기(바벨)와 가까운 덤벨 안내. 계산은 core/plates.dart 순수 함수.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/plates.dart';
import '../../core/settings/plate_display.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/locations_logic.dart';
import 'machine_logic.dart' show locateMachine;

/// 계획 세트 하나의 원판 정보(서버 조합·경고). 계획이 준 목표 무게와 같을 때만 조합을 쓴다.
class PlanPlateNote {
  const PlanPlateNote({required this.weightKg, this.loadout, this.warning});
  final double? weightKg;
  final PlannedPlateLoadout? loadout;
  final String? warning;
  bool get platesUnknown => warning == 'PLATES_UNKNOWN';
}

/// 세션 id → plannedSetKey → 원판 정보. 시작 때의 계획에서 채우는 메모리 캐시.
final planPlateNotesProvider = Provider<Map<String, Map<String, PlanPlateNote>>>((ref) => {});

/// 계획에서 서버 원판 조합이나 경고가 있는 세트만 모은다.
Map<String, PlanPlateNote> plateNotesOf(PlannedWorkout plan) => {
  for (final e in plan.exercises)
    for (final s in e.sets)
      if (s.plateLoadout != null || s.stepWarning != null)
        s.plannedSetKey: PlanPlateNote(weightKg: s.targetWeightKg, loadout: s.plateLoadout, warning: s.stepWarning),
};

/// 서버가 준 원판 조합으로 만든 안내. 기록 무게가 계획 목표와 다르면(사용자가 바꿈) null → 앱이 직접 계산한다.
String? serverPlateHintText({
  required AppLocalizations l,
  required PlanPlateNote? note,
  required double? weightKg,
  required WeightUnit unit,
}) {
  final lo = note?.loadout;
  if (lo == null || weightKg == null || weightKg <= 0 || lo.perSideKg.isEmpty) return null;
  if (note!.weightKg == null || (note.weightKg! - weightKg).abs() > 1e-6) return null;
  final side = _sideSum(lo.perSideKg, WeightUnit.KG);
  final shown = Units.format(weightKg, unit);
  String kg(double v) => '${Units.format(v, WeightUnit.KG, withUnit: false)}kg';
  final inner = switch (lo.basis) {
    'TOTAL' => l.plateMachTotal(kg(lo.emptyKg), side),
    'PER_ARM' => l.plateMachPerArm(groupedBreakdown(lo.perSideKg)),
    'PER_SIDE' => lo.emptyKg > 0 ? '${l.plateMachPerSide(side)}, ${l.plateMachEmptySeparate(kg(lo.emptyKg))}' : l.plateMachPerSide(side),
    _ => null,
  };
  return inner == null ? null : '$shown ($inner)';
}

/// "30kg = 20+10": 한쪽 원판 합계를 앞에 밝힌다. 합계 단위는 [unit].
String _num(double v) => (v - v.roundToDouble()).abs() < 1e-9 ? v.round().toString() : double.parse(v.toStringAsFixed(2)).toString();

String _sideSum(List<double> plates, WeightUnit unit) {
  final sum = plates.fold<double>(0, (a, b) => a + b);
  return '${_num(sum)}${unit == WeightUnit.KG ? 'kg' : 'lb'} = ${groupedBreakdown(plates)}';
}

/// 표시할 문구. 설정이 꺼져 있거나 해당 없으면 null. 순수 함수라 화면 없이 시험한다.
String? plateHintTextFor({
  required AppLocalizations l,
  required ExerciseType type,
  required double? weightKg,
  required WeightUnit unit,
  required GymLocation? location,
  GymMachine? machine,
  PlanPlateNote? plateNote,
}) {
  final server = serverPlateHintText(l: l, note: plateNote, weightKg: weightKg, unit: unit);
  if (server != null) return server;
  final base = _baseHint(l, type, weightKg, unit, location, machine);
  if (base == null) return null;
  // 계약 gym-registration-fixes 3-2: 장소 원판이 비어 표준 원판으로 계산했으면 그렇다고 밝힌다(원판 조합 안내만).
  final platesUsed = machine != null || type == ExerciseType.BARBELL;
  if (platesUsed && location?.platesAssumed == 'STANDARD') return '$base · ${l.platesStandardAssumed}';
  return base;
}

String? _baseHint(
  AppLocalizations l,
  ExerciseType type,
  double? weightKg,
  WeightUnit unit,
  GymLocation? location,
  GymMachine? machine,
) {
  if (weightKg == null || weightKg <= 0) return null;
  // 세트에 기구가 있으면 기구의 무게 표기(loadBasis) 기준(contracts/v1.2/location-uses-bundle1.md 1-2). STACK·모름은 안내 없음.
  if (machine != null) return _machineHint(l, weightKg, unit, location, machine);
  if (type == ExerciseType.BARBELL) {
    final plan = computePlates(weightKg: weightKg, unit: unit, location: location);
    if (plan == null) return null;
    if (plan.isBarOnly) return formatPlateHint(weightKg: weightKg, plan: plan, displayUnit: unit, barOnlyLabel: l.plateBarOnly);
    // 한쪽 합계를 밝힌다: "60 kg (한쪽 30kg = 20+10)".
    final shown = Units.format(weightKg, unit);
    final inner = l.plateMachPerSide(_sideSum(plan.plates, plan.unit));
    if (plan.exact) return '$shown ($inner)';
    return '$shown ≈ ${_num(plan.achieved)}${plan.unit == WeightUnit.KG ? 'kg' : 'lb'} ($inner)';
  }
  if (type == ExerciseType.DUMBBELL && location != null) {
    // 목록이 전부가 아니면(PARTIAL·UNKNOWN) 목록 범위 밖 무게에는 가까운 덤벨을 안내하지 않는다.
    final list = location.dumbbells;
    if (list.isNotEmpty && location.effectiveDumbbellsStatus != ListStatus.COMPLETE) {
      final sorted = [...list]..sort();
      if (weightKg < sorted.first - 1e-9 || weightKg > sorted.last + 1e-9) return null;
    }
    final near = nearestDumbbell(weightKg, list);
    if (near == null || (near - weightKg).abs() < 1e-6) return null;
    return l.dumbbellNearest(Units.format(near, unit));
  }
  return null;
}

String? _machineHint(AppLocalizations l, double weightKg, WeightUnit unit, GymLocation? location, GymMachine m) {
  final basis = m.loadBasis;
  if (basis != LoadBasis.TOTAL && basis != LoadBasis.PER_SIDE && basis != LoadBasis.PER_ARM) return null;
  final empty = m.emptyWeightKg ?? 0;
  String kg(double v) => '${Units.format(v, WeightUnit.KG, withUnit: false)}kg';
  final shown = Units.format(weightKg, unit);
  if (basis == LoadBasis.TOTAL) {
    if (weightKg < empty) return null;
    final plan = computePlates(weightKg: weightKg, unit: WeightUnit.KG, location: location, barKg: empty);
    if (plan == null) return null;
    final inner = plan.isBarOnly
        ? l.plateMachTotalBarOnly(kg(empty))
        : l.plateMachTotal(kg(empty), _sideSum(plan.plates, WeightUnit.KG));
    return plan.exact ? '$shown ($inner)' : '$shown ≈ ${kg(plan.achieved)} ($inner)';
  }
  if (basis == LoadBasis.PER_ARM) {
    // 한쪽 팔 무게 = 그 팔에 낀 원판 합계(빈 무게 제외): 한쪽 원판 조합은 PER_SIDE 의 한쪽과 같은 계산(양쪽 합계 = 2배).
    final plan = computePlates(weightKg: weightKg * 2, unit: WeightUnit.KG, location: location, barKg: 0);
    if (plan == null || plan.isBarOnly) return null;
    final arm = l.plateMachPerArm(groupedBreakdown(plan.plates));
    return plan.exact ? '$shown ($arm)' : '$shown ≈ ${kg(plan.achieved / 2)} ($arm)';
  }
  final plan = computePlates(weightKg: weightKg, unit: WeightUnit.KG, location: location, barKg: 0);
  if (plan == null || plan.isBarOnly) return null;
  final side = l.plateMachPerSide(_sideSum(plan.plates, WeightUnit.KG));
  final inner = empty > 0 ? '$side, ${l.plateMachEmptySeparate(kg(empty))}' : side;
  return plan.exact ? '$shown ($inner)' : '$shown ≈ ${kg(plan.achieved)} ($inner)';
}

class PlateHint extends ConsumerWidget {
  const PlateHint({super.key, required this.hintKey, required this.exerciseId, required this.type, required this.weightKg, this.machineId, this.sessionId, this.plannedSetKey});
  final String hintKey;

  /// 서버 원판 조합·경고를 찾는 키(계획 세트일 때만).
  final String? sessionId;
  final String? plannedSetKey;
  final String? machineId;
  final String exerciseId;
  final ExerciseType type;
  final double? weightKg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = sessionId == null || plannedSetKey == null ? null : ref.read(planPlateNotesProvider)[sessionId]?[plannedSetKey];
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    // 원판 미등록 경고는 원판 표시 설정과 상관없이 보여 준다(보정을 못 했다는 사실 안내).
    final warn = note != null && note.platesUnknown
        ? Text(l.platesUnknownCheck, key: Key('plate-warn-$hintKey'), style: TextStyle(fontSize: 12, color: colors.fg2))
        : null;
    if (!ref.watch(plateDisplayProvider)) {
      return warn == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 2, bottom: 2), child: warn);
    }
    final text = plateHintTextFor(
      plateNote: note,
      l: AppLocalizations.of(context),
      type: type,
      weightKg: weightKg,
      unit: ref.watch(exerciseUnitProvider(exerciseId)),
      location: ref.watch(currentLocationProvider),
      machine: machineId == null ? null : locateMachine(ref.watch(locationsProvider).value ?? const [], machineId)?.machine,
    );
    if (text == null && warn == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text != null) Text(text, key: Key('plate-$hintKey'), style: TextStyle(fontSize: 12, color: colors.fg2)),
          ?warn,
        ],
      ),
    );
  }
}
