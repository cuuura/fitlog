// 1RM 측정 추가 시트. 종목 기록 화면과 MY의 3대 운동 화면이 함께 쓴다.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show GymLocation, GymMachine;
import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart' show OneRmMeasurement, OneRmMethod;
import '../../core/big3.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/one_rm_calc.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/weight_step.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/locations_logic.dart' show currentLocationProvider;
import '../progress/exercise_progress_page.dart' show exerciseProgressProvider;
import '../session/session_format.dart';
import 'exercise_records_page.dart' show exerciseRecordsProvider, formulaLabel, oneRmListProvider;
import 'tm_suggestion_sheet.dart';

/// 측정 추가 시트를 연다. 저장하면 true. [choices](3대 종목 id)가 있으면 맨 위 칩으로 종목을 바꿀 수 있다.
/// 저장 성공 시 그 종목의 기록·측정 목록·추이를 다시 불러오게 한다.
/// 저장되면 온라인일 때 TM 제안(body-strength.md §6)을 이어서 띄운다. 오프라인·실패면 조용히 넘어간다.
Future<bool?> showAddOneRmSheet(BuildContext context, {required String exerciseId, List<String>? choices}) async {
  final savedIds = <String>[];
  final result = await showFormSheet<bool>(
    context,
    builder: (_) => AddOneRmSheet(exerciseId: exerciseId, choices: choices, onSaved: savedIds.add),
  );
  if (result == true && savedIds.isNotEmpty && context.mounted) {
    await suggestTmAfterOneRm(context, savedIds.last);
  }
  return result;
}

class AddOneRmSheet extends ConsumerStatefulWidget {
  const AddOneRmSheet({super.key, required this.exerciseId, this.choices, this.onSaved});
  final String exerciseId;
  final List<String>? choices;

  /// 저장에 성공한 종목 id를 알린다(시트가 닫힌 뒤 TM 제안에 쓴다).
  final void Function(String exerciseId)? onSaved;
  @override
  ConsumerState<AddOneRmSheet> createState() => _AddOneRmSheetState();
}

class _AddOneRmSheetState extends ConsumerState<AddOneRmSheet> {
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _note = TextEditingController();
  OneRmMethod _method = OneRmMethod.TESTED;
  String? _repsError;
  late DateTime _date;
  late String _exerciseId;
  String? _machineId; // 선택 기구(기본 지정 안 함)
  GymLocation? _loc; // 지금 장소(장소 목록이 늦게 와도 build 에서 갱신)
  bool _bad = false;
  bool _range = false; // 양수지만 1~500kg 밖

  @override
  void initState() {
    super.initState();
    _exerciseId = widget.exerciseId;
    _date = ref.read(clockProvider)().toLocal();
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(_date.year + 1),
    );
    if (d != null) setState(() => _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute));
  }

  /// 현재 장소에서 이 종목에 연결된 기구.
  List<GymMachine> _machines() =>
      (_loc?.machines ?? ref.read(currentLocationProvider)?.machines ?? const <GymMachine>[])
          .where((m) => m.exerciseIds.contains(_exerciseId))
          .toList();

  bool get _calc => _method == OneRmMethod.CALCULATED;

  double? _inputKg() {
    final v = double.tryParse(_weight.text.trim().replaceAll(',', '.'));
    return v == null ? null : Units.fromDisplay(v, ref.read(exerciseUnitProvider(_exerciseId)));
  }

  /// 환산 모드에서 입력한 횟수(1~10). 아니면 null.
  int? _inputReps() {
    final r = int.tryParse(_reps.text.trim());
    return r != null && r >= oneRmCalcMinReps && r <= oneRmCalcMaxReps ? r : null;
  }

  /// 환산 미리보기 값(설정 추정식). 입력이 모자라면 null.
  double? _calcValue() {
    final kg = _inputKg(), reps = _inputReps();
    if (kg == null || kg <= 0 || reps == null) return null;
    return calcOneRm(kg, reps, ref.read(settingsProvider).e1rmFormula);
  }

  /// 검증 실패면 null(시트 유지). 저장이 실패하면 예외가 FormSheet까지 올라가 입력이 남는다.
  Future<bool?> _submit() async {
    final inputKg = _inputKg();
    final reps = _calc ? _inputReps() : null;
    final kg = _calc ? _calcValue() : inputKg;
    // 서버 범위(1~500kg)를 벗어나면 저장 불가. 환산은 환산 결과로 판단한다.
    final outOfRange = inputKg != null && inputKg > 0 && kg != null && (kg < oneRmMinKg || kg > oneRmMaxKg);
    final weightBad = inputKg == null || inputKg <= 0 || outOfRange;
    final repsBad = _calc && reps == null;
    if (weightBad || repsBad || kg == null) {
      setState(() {
        _bad = weightBad;
        _range = outOfRange;
        _repsError = repsBad ? AppLocalizations.of(context).onermInvalidReps : null;
      });
      return null;
    }
    setState(() {
      _bad = false;
      _repsError = null;
    });
    final note = _note.text.trim();
    final machine = _machines().where((m) => m.id == _machineId).firstOrNull;
    await ref.read(recordsRepositoryProvider).addOneRm(
      _exerciseId,
      OneRmMeasurement(
        id: newId(),
        weightKg: kg,
        measuredAt: _date.toUtc(),
        note: note.isEmpty ? null : note,
        method: _method,
        reps: reps,
        sourceWeightKg: _calc ? inputKg : null,
        machineId: machine?.id,
        machineName: machine?.name,
      ),
    );
    ref.invalidate(exerciseRecordsProvider(_exerciseId));
    ref.invalidate(oneRmListProvider(_exerciseId));
    ref.invalidate(exerciseProgressProvider); // 기간별 추이 전부
    widget.onSaved?.call(_exerciseId);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final unit = ref.watch(exerciseUnitProvider(_exerciseId));
    final choices = widget.choices;
    _loc = ref.watch(currentLocationProvider);
    final prev = ref.watch(exerciseRecordsProvider(_exerciseId)).value?.latestMeasured;
    return FormSheet<bool>(
      title: choices == null ? l.recordsOneRmAdd : l.big3SheetTitle,
      submitLabel: l.commonAdd,
      submitKey: const Key('onerm-save'),
      failureMessage: (_) => l.recordsActionFailed,
      onSubmit: _submit,
      children: [
        if (choices != null)
          Wrap(
            spacing: 8,
            children: [
              for (final id in choices)
                ChoiceChip(
                  key: Key('onerm-lift-$id'),
                  label: Text(big3Lifts.where((b) => b.id == id).firstOrNull?.shortName(l) ?? id),
                  selected: _exerciseId == id,
                  onSelected: (_) => setState(() => _exerciseId = id),
                ),
            ],
          ),
        SegmentedButton<OneRmMethod>(
          key: const Key('onerm-mode'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: OneRmMethod.TESTED,
              label: Text(l.onermModeTested, key: const Key('onerm-mode-tested')),
            ),
            ButtonSegment(
              value: OneRmMethod.CALCULATED,
              label: Text(l.onermModeCalc, key: const Key('onerm-mode-calc')),
            ),
          ],
          selected: {_method},
          onSelectionChanged: (s) => setState(() {
            _method = s.first;
            _bad = false;
            _repsError = null;
          }),
        ),
        LabeledStepField(
          label: _calc
              ? l.onermCalcWeight(unit == WeightUnit.KG ? 'kg' : 'lb')
              : l.recordsOneRmWeight(unit == WeightUnit.KG ? 'kg' : 'lb'),
          error: !_bad
              ? null
              : _range
              ? l.onermInvalidRange(
                  Units.format(oneRmMinKg, unit, withUnit: false),
                  Units.format(oneRmMaxKg, unit, withUnit: false),
                  unit == WeightUnit.KG ? 'kg' : 'lb',
                )
              : l.recordsInvalidWeight,
          helper: prev == null
              ? null
              : l.big3PrevMeasured(Units.format(prev.weightKg, unit), shortDate(prev.measuredAt.toLocal())),
          child: WeightStepField(
            centered: true,
            fieldKey: const Key('onerm-weight'),
            stepKey: (c) => Key('onerm-weight-$c'),
            controller: _weight,
            unit: unit,
            autofocus: true,
            onChanged: _calc ? (_) => setState(() {}) : null,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: _bad ? '' : null,
              errorStyle: const TextStyle(height: 0, fontSize: 0),
            ),
          ),
        ),
        if (_calc) ...[
          TextField(
            key: const Key('onerm-reps'),
            controller: _reps,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: l.onermCalcReps, errorText: _repsError),
          ),
          Text(
            _calcValue() == null
                ? l.onermCalcPreviewEmpty
                : l.onermCalcPreview(
                    Units.format(_calcValue()!, unit),
                    formulaLabel(l, ref.watch(settingsProvider).e1rmFormula.name),
                  ),
            key: const Key('onerm-calc-preview'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
        if (_machines().isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.machOneRmLabel, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                key: const Key('onerm-machines'),
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    key: const Key('onerm-machine-none'),
                    label: Text(l.machOneRmNone),
                    selected: _machineId == null,
                    onSelected: (_) => setState(() => _machineId = null),
                  ),
                  for (final m in _machines())
                    ChoiceChip(
                      key: Key('onerm-machine-${m.id}'),
                      label: Text(m.name),
                      selected: _machineId == m.id,
                      onSelected: (_) => setState(() => _machineId = m.id),
                    ),
                ],
              ),
            ],
          ),
        ListTile(
          key: const Key('onerm-date'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.recordsOneRmDate),
          trailing: Text(formatDate(_date)),
          onTap: _pickDate,
        ),
        TextField(
          key: const Key('onerm-note'),
          controller: _note,
          decoration: InputDecoration(labelText: l.recordsOneRmNote),
        ),
      ],
    );
  }
}
