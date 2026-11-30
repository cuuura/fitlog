// PRG-10 세트 무게 옆 원판 괄호 표기(바벨)와 가까운 덤벨 안내. 계산은 core/plates.dart 순수 함수.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/plates.dart';
import '../../core/settings/plate_display.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/locations_logic.dart';

/// 표시할 문구. 설정이 꺼져 있거나 해당 없으면 null. 순수 함수라 화면 없이 시험한다.
String? plateHintTextFor({
  required AppLocalizations l,
  required ExerciseType type,
  required double? weightKg,
  required WeightUnit unit,
  required GymLocation? location,
}) {
  if (weightKg == null || weightKg <= 0) return null;
  if (type == ExerciseType.BARBELL) {
    final plan = computePlates(weightKg: weightKg, unit: unit, location: location);
    if (plan == null) return null;
    return formatPlateHint(weightKg: weightKg, plan: plan, displayUnit: unit, barOnlyLabel: l.plateBarOnly);
  }
  if (type == ExerciseType.DUMBBELL && location != null) {
    final near = nearestDumbbell(weightKg, location.dumbbells);
    if (near == null || (near - weightKg).abs() < 1e-6) return null;
    return l.dumbbellNearest(Units.format(near, unit));
  }
  return null;
}

class PlateHint extends ConsumerWidget {
  const PlateHint({super.key, required this.hintKey, required this.exerciseId, required this.type, required this.weightKg});
  final String hintKey;
  final String exerciseId;
  final ExerciseType type;
  final double? weightKg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(plateDisplayProvider)) return const SizedBox.shrink();
    final text = plateHintTextFor(
      l: AppLocalizations.of(context),
      type: type,
      weightKg: weightKg,
      unit: ref.watch(exerciseUnitProvider(exerciseId)),
      location: ref.watch(currentLocationProvider),
    );
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Text(
        text,
        key: Key('plate-$hintKey'),
        style: TextStyle(fontSize: 12, color: AppColors.of(context).fg2),
      ),
    );
  }
}
