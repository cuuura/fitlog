// 중량 단계 시트: 종목마다 실제로 고를 수 있는 무게를 정한다(단위 / 구간 / 목록).
// showFormSheet 기반. 숫자는 그 종목의 표시 단위(이미 프로필이 있으면 프로필 단위)로 입력하고,
// 저장은 설정 merge-patch exerciseWeightSteps(settingsProvider.setExerciseWeightStep).
// 키: `ws-mode-step|segments|list`, `ws-step`, `ws-min`, `ws-max`, `ws-seg-{from|to|step}-<i>`, `ws-seg-remove-<i>`,
// `ws-seg-add`, `ws-values`, `ws-preview`, `ws-errors`, `ws-clear`, 저장은 `sheet-submit`.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../settings/settings_controller.dart';
import 'form_sheet.dart';
import 'weight_step_editor.dart';

/// 종목의 중량 단계 시트를 연다. 저장·지우기가 끝나면 true로 닫힌다.
Future<bool?> showWeightStepSheet(BuildContext context, {required String exerciseId, required String exerciseName}) {
  return showFormSheet<bool>(context, builder: (_) => WeightStepSheet(exerciseId: exerciseId, exerciseName: exerciseName));
}

class WeightStepSheet extends ConsumerStatefulWidget {
  const WeightStepSheet({super.key, required this.exerciseId, required this.exerciseName});
  final String exerciseId;
  final String exerciseName;

  @override
  ConsumerState<WeightStepSheet> createState() => _WeightStepSheetState();
}

class _WeightStepSheetState extends ConsumerState<WeightStepSheet> {
  late final WeightStepProfile? _existing;
  late final WeightStepEditorController _editor;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _existing = ref.read(settingsProvider).exerciseWeightSteps[widget.exerciseId];
    _editor = WeightStepEditorController(
      initial: _existing,
      unit: _existing?.unit ?? ref.read(exerciseUnitProvider(widget.exerciseId)),
    );
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  Future<bool?> _save() async {
    final p = _editor.profileOrNull();
    if (p == null) {
      setState(() => _showErrors = true);
      return null;
    }
    await ref.read(settingsProvider.notifier).setExerciseWeightStep(widget.exerciseId, p);
    return true;
  }

  Future<void> _clear() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final msg = AppLocalizations.of(context).weightStepSaveFailed;
    try {
      await ref.read(settingsProvider.notifier).setExerciseWeightStep(widget.exerciseId, null);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return FormSheet<bool>(
      title: l.weightStepTitle,
      submitLabel: l.commonSave,
      onSubmit: _save,
      failureMessage: (_) => l.weightStepSaveFailed,
      children: [
        Text(widget.exerciseName, style: text.titleMedium),
        Text(l.weightStepHint, style: text.bodySmall),
        WeightStepEditor(controller: _editor, showErrors: _showErrors),
        if (_existing != null)
          OutlinedButton(
            key: const Key('ws-clear'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: _clear,
            child: Text(l.weightStepClear),
          ),
      ],
    );
  }
}
