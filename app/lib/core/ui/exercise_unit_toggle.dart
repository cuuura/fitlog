// 운동별 무게 단위 토글: 작은 "kg | lb" 칩. 운동 이름 옆에 두고 누르면 그 운동의 단위만 바뀐다.
// 저장·전송은 항상 kg이고 표시·입력 단위만 바뀐다(설정 exerciseUnits).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../settings/settings_controller.dart';

class ExerciseUnitToggle extends ConsumerWidget {
  const ExerciseUnitToggle({super.key, required this.exerciseId});
  final String exerciseId;

  Future<void> _set(BuildContext context, WidgetRef ref, WeightUnit u) async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = AppLocalizations.of(context).exerciseUnitSaveFailed;
    try {
      await ref.read(settingsProvider.notifier).setExerciseUnit(exerciseId, u);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final cur = ref.watch(exerciseUnitProvider(exerciseId));
    final scheme = Theme.of(context).colorScheme;
    Widget seg(WeightUnit u, String text) {
      final on = cur == u;
      return Expanded(
        child: InkWell(
          key: Key('unit-${u.name.toLowerCase()}'),
          borderRadius: BorderRadius.circular(12),
          onTap: on ? null : () => _set(context, ref, u),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? scheme.primaryContainer : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                fontWeight: on ? FontWeight.bold : null,
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: l.exerciseUnitToggleLabel,
      child: Container(
        key: const Key('exercise-unit-toggle'),
        width: 76,
        height: 28,
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [seg(WeightUnit.KG, l.settingsUnitKg), seg(WeightUnit.LB, l.settingsUnitLb)]),
      ),
    );
  }
}
