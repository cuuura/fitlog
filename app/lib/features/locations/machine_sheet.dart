// 장소 보유 기구 추가·수정 시트: 이름, 종류 칩, 연결 종목(종목 고르기 재사용, 여러 개), 중량 단계(공통 편집기), 빈 무게, 무게 표기, 메모.
// 저장은 호출 쪽이 넘긴 onSave(기구 단위 POST/PATCH)가 하고, 실패하면 시트가 열린 채 오류를 보여 준다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/units.dart';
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

String loadBasisLabel(AppLocalizations l, LoadBasis? b) => switch (b) {
  LoadBasis.TOTAL => l.machBasisTotal,
  LoadBasis.PER_SIDE => l.machBasisPerSide,
  LoadBasis.STACK => l.machBasisStack,
  LoadBasis.PER_ARM => l.machBasisPerArm,
  null => l.machBasisUnknown,
};

/// 기구의 빈 무게·표기를 보여 주는 단위: 연결 종목 첫 번째의 표시 단위, 없으면 설정 단위.
WeightUnit machineDisplayUnit(WidgetRef ref, GymMachine m) {
  final first = m.exerciseIds.firstOrNull;
  return first != null ? ref.watch(exerciseUnitProvider(first)) : ref.watch(settingsProvider).weightUnit;
}

/// 기구 카드 한 줄: "빈 무게 20 kg · 한쪽 원판만". 둘 다 없으면 null.
String? machineBasisLine(AppLocalizations l, GymMachine m, WeightUnit unit) {
  final parts = [
    if (m.emptyWeightKg != null) l.machEmptyWeightLine(Units.format(m.emptyWeightKg!, unit)),
    if (m.loadBasis != null) loadBasisLabel(l, m.loadBasis),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// 저장하면 저장된 기구를, 취소하면 null을 돌려준다. [others]는 같은 장소의 다른 기구들(중복 검사용).
Future<GymMachine?> showMachineSheet(
  BuildContext context, {
  GymMachine? editing,
  required List<GymMachine> others,
  required Future<void> Function(GymMachine machine) onSave,
  List<String> initialExerciseIds = const [],
}) => showFormSheet<GymMachine>(
  context,
  builder: (_) => MachineSheet(editing: editing, others: others, onSave: onSave, initialExerciseIds: initialExerciseIds),
);

class MachineSheet extends ConsumerStatefulWidget {
  const MachineSheet({
    super.key,
    this.editing,
    required this.others,
    required this.onSave,
    this.initialExerciseIds = const [],
  });

  /// 새 기구일 때 미리 연결해 둘 종목(운동 화면의 기구 고르기에서 추가할 때 그 종목).
  final List<String> initialExerciseIds;
  final GymMachine? editing;
  final List<GymMachine> others;
  final Future<void> Function(GymMachine machine) onSave;

  @override
  ConsumerState<MachineSheet> createState() => _MachineSheetState();
}

class _MachineSheetState extends ConsumerState<MachineSheet> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  late final _brand = TextEditingController(text: widget.editing?.brand ?? '');
  late final _model = TextEditingController(text: widget.editing?.model ?? '');
  late bool _isoLateral = widget.editing?.isoLateral ?? false;
  late MachineKind _kind = widget.editing?.kind ?? MachineKind.OTHER;
  late final List<String> _exerciseIds = [
    ...?widget.editing?.exerciseIds,
    if (widget.editing == null) ...widget.initialExerciseIds,
  ];
  late bool _useSteps = widget.editing?.weightSteps != null;
  late final WeightStepEditorController _steps;
  late LoadBasis? _basis = widget.editing?.loadBasis;
  late final TextEditingController _empty;
  bool _showError = false;

  /// 빈 무게 입력·표시 단위: 연결된 첫 종목의 표시 단위, 없으면 설정 단위.
  WeightUnit get _emptyUnit {
    final first = _exerciseIds.firstOrNull;
    return first != null ? ref.read(exerciseUnitProvider(first)) : ref.read(settingsProvider).weightUnit;
  }

  /// 빈 칸은 null(값 없음), 0~500kg 밖이거나 숫자가 아니면 bad.
  ({double? kg, bool bad}) get _emptyParsed {
    final t = _empty.text.trim();
    if (t.isEmpty) return (kg: null, bad: false);
    final v = double.tryParse(t);
    if (v == null) return (kg: null, bad: true);
    final kg = Units.fromDisplay(v, _emptyUnit);
    return (kg: kg, bad: kg < 0 || kg > 500);
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.editing?.weightSteps;
    final first = _exerciseIds.firstOrNull;
    final WeightUnit fallback = first != null ? ref.read(exerciseUnitProvider(first)) : ref.read(settingsProvider).weightUnit;
    _steps = WeightStepEditorController(initial: existing, unit: existing?.unit ?? fallback);
    final ew = widget.editing?.emptyWeightKg;
    _empty = TextEditingController(text: ew == null ? '' : Units.format(ew, _emptyUnit, withUnit: false));
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _brand.dispose();
    _model.dispose();
    _empty.dispose();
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
    setState(() => _exerciseIds.add(id));
  }

  Future<GymMachine?> _submit() async {
    final stepsProfile = _useSteps ? _steps.profileOrNull() : null;
    final empty = _emptyParsed;
    if (_nameIssue != null || (_useSteps && stepsProfile == null) || empty.bad) {
      setState(() => _showError = true);
      return null;
    }
    final note = _note.text.trim();
    final brand = _brand.text.trim();
    final model = _model.text.trim();
    final m = GymMachine(
      brand: brand.isEmpty ? null : brand,
      model: model.isEmpty ? null : model,
      isoLateral: _isoLateral,
      source: widget.editing?.source,
      verified: widget.editing?.verified ?? false,
      ratioOverride: widget.editing?.ratioOverride,
      ratios: widget.editing?.ratios ?? const {},
      id: widget.editing?.id ?? newId(),
      name: _name.text.trim(),
      kind: _kind,
      exerciseIds: [..._exerciseIds],
      weightSteps: stepsProfile,
      note: note.isEmpty ? null : note,
      emptyWeightKg: empty.kg,
      loadBasis: _basis,
      position: widget.editing?.position,
      locationId: widget.editing?.locationId,
      updatedAt: widget.editing?.updatedAt,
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
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('machine-brand'),
                controller: _brand,
                maxLength: 40,
                decoration: InputDecoration(labelText: l.machBrand),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('machine-model'),
                controller: _model,
                maxLength: 60,
                decoration: InputDecoration(labelText: l.machModel),
              ),
            ),
          ],
        ),
        SwitchListTile(
          key: const Key('machine-iso-lateral'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.machIsoLateral),
          subtitle: Text(l.machIsoLateralHelp),
          value: _isoLateral,
          onChanged: (v) => setState(() => _isoLateral = v),
        ),
        Text(l.machEmptyWeight, style: text.labelLarge),
        TextField(
          key: const Key('machine-empty-weight'),
          controller: _empty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            helperText: l.machEmptyWeightHelp,
            helperMaxLines: 2,
            suffixText: Units.unitName(_emptyUnit),
            errorText: _showError && _emptyParsed.bad ? l.machEmptyWeightInvalid : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        Text(l.machLoadBasis, style: text.labelLarge),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final b in [LoadBasis.TOTAL, LoadBasis.PER_SIDE, LoadBasis.PER_ARM, LoadBasis.STACK, null])
              ChoiceChip(
                key: Key('machine-basis-${b?.name ?? 'UNKNOWN'}'),
                label: Text(loadBasisLabel(l, b)),
                selected: _basis == b,
                onSelected: (_) => setState(() => _basis = b),
              ),
          ],
        ),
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
