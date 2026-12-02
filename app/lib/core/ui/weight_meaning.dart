// 종목 무게 의미(v1.2 3단계): 보통 / 한 손(PER_HAND, 덤벨 하나) / 보조(ASSISTED, 낮을수록 어렵다).
// 유효 값 = 설정 덮어쓰기(exerciseWeightMeanings, 'NORMAL'은 보통으로 덮어씀) > 종목 기본값(Exercise.weightMeaning) > 보통.
// 시트 키: `wm-normal|wm-per-hand|wm-assisted`, 저장은 `sheet-submit`. 저장은 설정 merge-patch(settingsProvider.setExerciseWeightMeaning).
// 꼬리표 키: `wm-tag`. 내 종목 폼용 칩 선택은 [WeightMeaningChips].
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/session/session_controller.dart' show exerciseMapProvider;
import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../settings/settings_controller.dart';
import '../theme.dart';
import 'form_sheet.dart';

/// 설정 덮어쓰기와 종목 기본값으로 정한 유효 무게 의미. null = 보통. 모르는 값은 보통.
WeightMeaning? effectiveWeightMeaning(Map<String, String> overrides, String exerciseId, WeightMeaning? exerciseDefault) {
  final o = overrides[exerciseId];
  if (o == null) return exerciseDefault;
  return weightMeaningOrNull(o); // 'NORMAL'·모르는 값 -> null(보통)
}

/// 종목의 유효 무게 의미. 종목 목록이 아직 없으면 설정 덮어쓰기만 본다.
final exerciseWeightMeaningProvider = Provider.family<WeightMeaning?, String?>((ref, exerciseId) {
  if (exerciseId == null) return null;
  final overrides = ref.watch(settingsProvider.select((s) => s.exerciseWeightMeanings));
  final def = ref.watch(exerciseMapProvider.select((a) => a.value?[exerciseId]?.weightMeaning));
  return effectiveWeightMeaning(overrides, exerciseId, def);
});

/// 낮을수록 좋은(ASSISTED) 종목 id 집합. 로컬 PR 계산용.
final lowerIsBetterIdsProvider = Provider<Set<String>>((ref) {
  final overrides = ref.watch(settingsProvider.select((s) => s.exerciseWeightMeanings));
  final all = ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
  return {
    for (final e in all.values)
      if (effectiveWeightMeaning(overrides, e.id, e.weightMeaning) == WeightMeaning.ASSISTED) e.id,
    for (final e in overrides.entries)
      if (e.value == 'ASSISTED') e.key,
  };
});

String weightMeaningLabel(AppLocalizations l, WeightMeaning? m) => switch (m) {
  null => l.weightMeaningNormal,
  WeightMeaning.PER_HAND => l.weightMeaningPerHand,
  WeightMeaning.ASSISTED => l.weightMeaningAssisted,
};

String _sub(AppLocalizations l, WeightMeaning? m) => switch (m) {
  null => l.weightMeaningNormalSub,
  WeightMeaning.PER_HAND => l.weightMeaningPerHandSub,
  WeightMeaning.ASSISTED => l.weightMeaningAssistedSub,
};

String _keyOf(WeightMeaning? m) => switch (m) {
  null => 'normal',
  WeightMeaning.PER_HAND => 'per-hand',
  WeightMeaning.ASSISTED => 'assisted',
};

const _choices = <WeightMeaning?>[null, WeightMeaning.PER_HAND, WeightMeaning.ASSISTED];

/// 세트 무게 옆의 작은 꼬리표('한 손'·'보조'). 보통이면 아무것도 그리지 않는다.
class WeightMeaningTag extends ConsumerWidget {
  const WeightMeaningTag({super.key, required this.exerciseId});
  final String? exerciseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(exerciseWeightMeaningProvider(exerciseId));
    if (m == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Container(
      key: const Key('wm-tag'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(10)),
      child: Text(
        m == WeightMeaning.PER_HAND ? l.weightMeaningTagPerHand : l.weightMeaningTagAssisted,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.fg2),
      ),
    );
  }
}

/// 내 종목 만들기·수정 폼용 칩 선택. 키: `custom-meaning-normal|per-hand|assisted`.
class WeightMeaningChips extends StatelessWidget {
  const WeightMeaningChips({super.key, required this.value, required this.onChanged});
  final WeightMeaning? value;
  final ValueChanged<WeightMeaning?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Wrap(
      spacing: 8,
      children: [
        for (final m in _choices)
          ChoiceChip(
            key: Key('custom-meaning-${_keyOf(m)}'),
            label: Text(weightMeaningLabel(l, m)),
            selected: value == m,
            onSelected: (_) => onChanged(m),
          ),
      ],
    );
  }
}

/// 종목의 무게 의미 시트를 연다. 저장이 끝나면 true로 닫힌다.
Future<bool?> showWeightMeaningSheet(BuildContext context, {required String exerciseId, required String exerciseName}) {
  return showFormSheet<bool>(context, builder: (_) => WeightMeaningSheet(exerciseId: exerciseId, exerciseName: exerciseName));
}

class WeightMeaningSheet extends ConsumerStatefulWidget {
  const WeightMeaningSheet({super.key, required this.exerciseId, required this.exerciseName});
  final String exerciseId;
  final String exerciseName;

  @override
  ConsumerState<WeightMeaningSheet> createState() => _WeightMeaningSheetState();
}

class _WeightMeaningSheetState extends ConsumerState<WeightMeaningSheet> {
  late final WeightMeaning? _initial = ref.read(exerciseWeightMeaningProvider(widget.exerciseId));
  late WeightMeaning? _value = _initial;

  Future<bool?> _save() async {
    if (_value == _initial) return true;
    final def = ref.read(exerciseMapProvider).value?[widget.exerciseId]?.weightMeaning;
    // 종목 기본값과 같으면 덮어쓰기를 지우고(null), 아니면 값을 쓴다('NORMAL'은 보통으로 덮어씀).
    final patch = _value == def ? null : (_value?.name ?? 'NORMAL');
    await ref.read(settingsProvider.notifier).setExerciseWeightMeaning(widget.exerciseId, patch);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return FormSheet<bool>(
      title: l.weightMeaningTitle,
      submitLabel: l.commonSave,
      onSubmit: _save,
      failureMessage: (_) => l.weightMeaningSaveFailed,
      children: [
        Text(widget.exerciseName, style: text.titleMedium),
        Text(l.weightMeaningHint, style: text.bodySmall),
        for (final m in _choices)
          ListTile(
            key: Key('wm-${_keyOf(m)}'),
            contentPadding: EdgeInsets.zero,
            selected: _value == m,
            title: Text(weightMeaningLabel(l, m)),
            subtitle: Text(_sub(l, m)),
            trailing: _value == m ? Icon(Icons.check, color: c.accentStrong) : null,
            onTap: () => setState(() => _value = m),
          ),
      ],
    );
  }
}
