// 1RM을 저장한 뒤 진행 중인 프로그램의 TM을 새 1RM에 맞출지 묻는 시트(body-strength.md §4·§6).
// 서버는 자동으로 바꾸지 않고, 사용자가 수락하면 인스턴스마다 adjust(PATCH)를 한 번씩 부른다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart' show InstancePatch, TmSuggestion;
import '../../core/one_rm_calc.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/session_controller.dart' show exerciseMapProvider;
import 'exercise_records_page.dart' show exerciseRecordsProvider;
import 'machine_filter.dart';

/// 저장 직후 호출. 온라인이고 제안이 있을 때만 시트를 띄운다. 오프라인·실패는 조용히 넘어간다
/// (다음에 종목 기록 화면에서 다시 제안하지 않는다).
Future<void> suggestTmAfterOneRm(BuildContext context, String exerciseId) async {
  final container = ProviderScope.containerOf(context);
  List<TmSuggestion> list;
  try {
    // 방금 저장한 값이 아직 서버에 없을 수 있으니 우선순위(실측>환산)를 적용한 현재 1RM을 직접 넘긴다.
    final current = currentMeasured(await container.read(recordsRepositoryProvider).oneRms(exerciseId));
    final res = await container
        .read(programRepositoryProvider)
        .tmSuggestions(exerciseId, oneRmKg: current?.weightKg);
    list = res.suggestions;
  } catch (_) {
    return;
  }
  if (list.isEmpty || !context.mounted) return;
  await showFormSheet<bool>(context, builder: (_) => TmSuggestionSheet(exerciseId: exerciseId, suggestions: list));
}

class TmSuggestionSheet extends ConsumerStatefulWidget {
  const TmSuggestionSheet({super.key, required this.exerciseId, required this.suggestions});
  final String exerciseId;
  final List<TmSuggestion> suggestions;

  @override
  ConsumerState<TmSuggestionSheet> createState() => _TmSuggestionSheetState();
}

class _TmSuggestionSheetState extends ConsumerState<TmSuggestionSheet> {
  late final Set<int> _checked = {for (var i = 0; i < widget.suggestions.length; i++) i};
  final Set<String> _done = {}; // 이미 바꾼 인스턴스(재시도 때 건너뜀)
  bool _none = false;

  Future<bool?> _submit() async {
    if (_checked.isEmpty) {
      setState(() => _none = true);
      return null;
    }
    setState(() => _none = false);
    // 인스턴스마다 한 번: 그 인스턴스의 선택된 키를 묶어 adjust.
    final byInstance = <String, Map<String, double>>{};
    for (final i in _checked) {
      final s = widget.suggestions[i];
      (byInstance[s.instanceId] ??= {})[s.liftKey] = s.suggestedTmKg;
    }
    final repo = ref.read(programRepositoryProvider);
    for (final e in byInstance.entries) {
      if (_done.contains(e.key)) continue;
      await repo.patchInstance(e.key, InstancePatch(adjustTm: e.value));
      _done.add(e.key);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final unit = ref.watch(exerciseUnitProvider(widget.exerciseId));
    final ex = ref.watch(exerciseMapProvider).value?[widget.exerciseId];
    final lift = ex == null ? '' : exerciseDisplayName(context, ex);
    return FormSheet<bool>(
      title: l.tmSheetTitle,
      submitLabel: l.tmApply,
      submitKey: const Key('tm-apply'),
      failureMessage: (_) => l.tmFailed,
      onSubmit: _submit,
      children: [
        Text(l.tmSheetHelp),
        // 근거 기록(이 종목)에 기구가 둘 이상 섞였으면 알린다(TM 계산은 기구를 구분하지 않는다).
        if (groupsFromRecords(ref.watch(exerciseRecordsProvider(widget.exerciseId)).value?.machines ?? const []).length >= 2)
          const MachineMixedNote(noteKey: Key('tm-machine-mixed')),
        for (var i = 0; i < widget.suggestions.length; i++)
          CheckboxListTile(
            key: Key('tm-row-${widget.suggestions[i].instanceId}-${widget.suggestions[i].liftKey}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _checked.contains(i),
            onChanged: (v) => setState(() => v == true ? _checked.add(i) : _checked.remove(i)),
            title: Text(
              l.tmRow(
                widget.suggestions[i].programName,
                lift.isEmpty ? widget.suggestions[i].liftKey : lift,
                Units.format(widget.suggestions[i].currentTmKg, unit, withUnit: false),
                Units.format(widget.suggestions[i].suggestedTmKg, unit),
              ),
            ),
          ),
        if (_none) Text(l.tmNoneSelected, key: const Key('tm-none')),
        TextButton(
          key: const Key('tm-skip'),
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.tmSkip),
        ),
      ],
    );
  }
}
