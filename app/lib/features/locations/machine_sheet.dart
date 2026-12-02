// 장소 보유 기구 추가·수정 시트: 이름, 종류 칩, 연결 종목(종목 고르기 재사용, 여러 개), 중량 단계(공통 편집기), 메모.
// 저장은 호출 쪽이 넘긴 onSave(장소 PUT, machines 전체)가 하고, 실패하면 시트가 열린 채 오류를 보여 준다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/weight_step_editor.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_controller.dart';
import '../exercise_picker/exercise_labels.dart';

String machineKindLabel(AppLocalizations l, MachineKind k) => switch (k) {
  MachineKind.PIN => l.machKindPin,
  MachineKind.PLATE_LOADED => l.machKindPlateLoaded,
  MachineKind.CABLE => l.machKindCable,
  MachineKind.SMITH => l.machKindSmith,
  MachineKind.OTHER => l.machKindOther,
};

/// 기구 이름 검증: 1~40자. 같은 장소 안에서 대소문자 무시 중복 금지.
enum MachineNameIssue { empty, tooLong, duplicate }

MachineNameIssue? machineNameIssue(String raw, Iterable<GymMachine> others, {String? selfId}) {
  final n = raw.trim();
  if (n.isEmpty) return MachineNameIssue.empty;
  if (n.length > 40) return MachineNameIssue.tooLong;
  final lower = n.toLowerCase();
  if (others.any((m) => m.id != selfId && m.name.trim().toLowerCase() == lower)) return MachineNameIssue.duplicate;
  return null;
}

/// 다른 기구에 이미 연결된 종목이면 그 기구, 아니면 null(한 종목은 장소 안에서 한 기구에만).
GymMachine? machineLinkingExercise(String exerciseId, Iterable<GymMachine> others, {String? selfId}) =>
    others.where((m) => m.id != selfId && m.exerciseIds.contains(exerciseId)).firstOrNull;

/// 저장하면 저장된 기구를, 취소하면 null을 돌려준다. [others]는 같은 장소의 다른 기구들(중복 검사용).
Future<GymMachine?> showMachineSheet(
  BuildContext context, {
  GymMachine? editing,
  required List<GymMachine> others,
  required Future<void> Function(GymMachine machine) onSave,
}) => showFormSheet<GymMachine>(
  context,
  builder: (_) => MachineSheet(editing: editing, others: others, onSave: onSave),
);

class MachineSheet extends ConsumerStatefulWidget {
  const MachineSheet({super.key, this.editing, required this.others, required this.onSave});
  final GymMachine? editing;
  final List<GymMachine> others;
  final Future<void> Function(GymMachine machine) onSave;

  @override
  ConsumerState<MachineSheet> createState() => _MachineSheetState();
}

class _MachineSheetState extends ConsumerState<MachineSheet> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late MachineKind _kind = widget.editing?.kind ?? MachineKind.OTHER;
  late final List<String> _exerciseIds = [...?widget.editing?.exerciseIds];
  late bool _useSteps = widget.editing?.weightSteps != null;
  late final WeightStepEditorController _steps;
  bool _showError = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.editing?.weightSteps;
    final first = _exerciseIds.firstOrNull;
    final WeightUnit fallback = first != null ? ref.read(exerciseUnitProvider(first)) : ref.read(settingsProvider).weightUnit;
    _steps = WeightStepEditorController(initial: existing, unit: existing?.unit ?? fallback);
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _steps.dispose();
    super.dispose();
  }

  String? get _selfId => widget.editing?.id;
  MachineNameIssue? get _nameIssue => machineNameIssue(_name.text, widget.others, selfId: _selfId);

  Future<void> _addExercise() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted || _exerciseIds.contains(id)) return;
    if (_exerciseIds.length >= maxMachineExercises) {
      messenger.showSnackBar(SnackBar(content: Text(l.machExerciseLimit(maxMachineExercises))));
      return;
    }
    final other = machineLinkingExercise(id, widget.others, selfId: _selfId);
    if (other != null) {
      messenger.showSnackBar(SnackBar(content: Text(l.machExerciseLinkedElsewhere(other.name))));
      return;
    }
    setState(() => _exerciseIds.add(id));
  }

  Future<GymMachine?> _submit() async {
    final stepsProfile = _useSteps ? _steps.profileOrNull() : null;
    if (_nameIssue != null || (_useSteps && stepsProfile == null)) {
      setState(() => _showError = true);
      return null;
    }
    final note = _note.text.trim();
    final m = GymMachine(
      id: widget.editing?.id ?? newId(),
      name: _name.text.trim(),
      kind: _kind,
      exerciseIds: [..._exerciseIds],
      weightSteps: stepsProfile,
      note: note.isEmpty ? null : note,
    );
    await widget.onSave(m);
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final all = ref.watch(allExercisesProvider).value ?? const <Exercise>[];
    final byId = {for (final e in all) e.id: e};
    final issue = _nameIssue;
    return FormSheet<GymMachine>(
      title: widget.editing == null ? l.machSheetAddTitle : l.machSheetEditTitle,
      submitLabel: widget.editing == null ? l.commonAdd : l.commonSave,
      submitKey: const Key('machine-save'),
      onSubmit: _submit,
      failureMessage: (_) => l.machSaveFailed,
      children: [
        TextField(
          key: const Key('machine-name'),
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(
            labelText: l.machName,
            hintText: l.machNameHint,
            errorText: _showError && issue != null
                ? (issue == MachineNameIssue.duplicate ? l.machNameDuplicate : l.machNameInvalid)
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        Text(l.machKind, style: text.labelLarge),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final k in MachineKind.values)
              ChoiceChip(
                key: Key('machine-kind-${k.name}'),
                label: Text(machineKindLabel(l, k)),
                selected: _kind == k,
                onSelected: (_) => setState(() => _kind = k),
              ),
          ],
        ),
        Text(l.machExercises, style: text.labelLarge),
        Text(l.machExercisesHelp, style: text.bodySmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final id in _exerciseIds)
              InputChip(
                key: Key('machine-ex-$id'),
                label: Text(byId[id] == null ? '…' : exerciseDisplayName(context, byId[id]!)),
                deleteButtonTooltipMessage: l.machExerciseRemove,
                onDeleted: () => setState(() => _exerciseIds.remove(id)),
              ),
            ActionChip(
              key: const Key('machine-ex-add'),
              avatar: const Icon(Icons.add, size: 18),
              label: Text(l.machExerciseAdd),
              onPressed: _addExercise,
            ),
          ],
        ),
        Text(l.machSteps, style: text.labelLarge),
        SwitchListTile(
          key: const Key('machine-steps-use'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.machStepsUse),
          value: _useSteps,
          onChanged: (v) => setState(() => _useSteps = v),
        ),
        if (_useSteps) WeightStepEditor(controller: _steps, showErrors: _showError),
        TextField(
          key: const Key('machine-note'),
          controller: _note,
          maxLength: 200,
          decoration: InputDecoration(labelText: l.machNote, hintText: l.machNoteHint),
        ),
      ],
    );
  }
}
