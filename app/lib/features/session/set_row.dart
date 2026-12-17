// ignore_for_file: curly_braces_in_flow_control_structures
// B2 소유. 세트 한 줄 입력(LOG-2, LOG-5).
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../core/ui/undo.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/weight_meaning.dart';
import '../../core/ui/weight_step.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../records/open_records.dart';
import 'per_side.dart';
import 'current_set.dart';
import 'plan_logic.dart';
import 'plate_hint.dart';
import 'ref_a_logic.dart';
import 'session_controller.dart';
import 'session_format.dart';
import 'set_inputs.dart';

class SetRow extends ConsumerStatefulWidget {
  const SetRow({
    super.key,
    required this.session,
    required this.sessionExercise,
    required this.exerciseName,
    required this.type,
    required this.set,
    required this.index,
    required this.label,
    this.expanded = false,
    this.isCurrent = false,
    this.onSelect,
    this.previous,
    this.previousOtherLocation = false,
  });

  final Session session;
  final SessionExercise sessionExercise;
  final String exerciseName;
  final ExerciseType type;
  final WorkoutSet set;

  /// 이 종목 안에서 0부터 센 순번.
  final int index;

  /// 세트 열에 보일 짧은 이름: "1", "W1".
  final String label;

  /// 펼친 패널로 보이는지(화면에서 한 번에 하나).
  final bool expanded;

  /// 세션의 현재 세트(첫 미완료)인지.
  final bool isCurrent;

  /// 접힌 줄을 눌렀을 때.
  final VoidCallback? onSelect;

  /// "지난번" 참고용 세트.
  final WorkoutSet? previous;

  /// '지난번' 값이 다른 장소의 기록이면 true(칩 옆에 작은 '다른 장소' 표시).
  final bool previousOtherLocation;

  @override
  ConsumerState<SetRow> createState() => _SetRowState();
}

class _SetRowState extends ConsumerState<SetRow> {
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _added = TextEditingController();
  final _note = TextEditingController();
  bool _details = false;
  bool? _showRir;

  /// 맨몸 종목을 시간 세트로 기록 중인지. null이면 세트·종목 이름으로 짐작한다(set_inputs.dart).
  bool? _timed;

  final _errors = <String, String?>{};

  WeightUnit get _unit => ref.read(exerciseUnitProvider(widget.sessionExercise.exerciseId));
  bool get _isBodyweight => widget.type == ExerciseType.BODYWEIGHT;
  SetKind get _kind => widget.set.isTimedTarget
      ? SetKind.timeOnly // v1.2 3차: 시간 목표가 있는 세트는 어떤 종목이든 시간 입력
      : setKindOf(
          widget.type,
          timed:
              _timed ??
              (setHasDurationOnly(widget.set) ||
                  (looksTimedBodyweight(widget.exerciseName) && widget.set.reps == null && widget.set.addedWeightKg == null)),
        );

  @override
  void initState() {
    super.initState();
    _syncFrom(widget.set, force: true);
  }

  @override
  void didUpdateWidget(SetRow old) {
    super.didUpdateWidget(old);
    _syncFrom(widget.set);
  }

  @override
  void dispose() {
    for (final c in [_weight, _reps, _added, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- 모델 <-> 텍스트 ----

  double? _parseNum(String t) => double.tryParse(t.trim().replaceAll(',', '.'));
  double? _parseKg(String t) {
    final v = _parseNum(t);
    return v == null ? null : Units.fromDisplay(v, _unit);
  }

  String _kgText(double? kg) =>
      kg == null ? '' : Units.format(kg, _unit, withUnit: false);
  String _numText(num? v) => v == null
      ? ''
      : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  void _setText(TextEditingController c, String t) {
    if (c.text != t)
      c.value = TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: t.length),
      );
  }

  /// 모델 값이 입력창이 뜻하는 값과 다를 때만 입력창을 갱신한다(타이핑 중 덮어쓰기 방지).
  void _syncFrom(WorkoutSet s, {bool force = false}) {
    bool stale(String id, bool differs) =>
        force || (differs && !_errors.containsKey(id));
    if (stale('weight', _parseKg(_weight.text) != s.weightKg))
      _setText(_weight, _kgText(s.weightKg));
    // 목표가 범위(8~10)이고 아직 하한 그대로면 칸을 비워 "8~10"을 보여 준다(직접 적은 하한 값은 지우지 않는다).
    final rangeHint = pendingRepsRange(s) != null;
    final repsNow = int.tryParse(_reps.text.trim());
    if (rangeHint && (force || repsNow == null)) {
      if (!_errors.containsKey('reps') || force) _setText(_reps, '');
    } else if (stale('reps', repsNow != s.reps))
      _setText(_reps, _numText(s.reps));
    if (stale('added', _parseKg(_added.text) != s.addedWeightKg))
      _setText(_added, _kgText(s.addedWeightKg));
    if (force || (_note.text.isEmpty ? null : _note.text) != s.note)
      _setText(_note, s.note ?? '');
  }

  /// 입력창 값을 검증하고, 모두 유효하면 저장한다.
  void _commit() {
    final l = AppLocalizations.of(context);
    final errs = <String, String?>{};

    double? weight;
    if (_weight.text.trim().isNotEmpty) {
      weight = _parseKg(_weight.text);
      if (weight == null || !SetLimits.validWeight(weight))
        errs['weight'] = l.sessionInvalidWeight;
    }
    int? reps;
    if (_reps.text.trim().isNotEmpty) {
      reps = int.tryParse(_reps.text.trim());
      if (reps == null || !SetLimits.validReps(reps))
        errs['reps'] = l.sessionInvalidReps;
    }
    double? added;
    if (_added.text.trim().isNotEmpty) {
      added = _parseKg(_added.text);
      if (added == null) errs['added'] = l.sessionInvalidAdded;
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errs);
    });
    if (errs.isNotEmpty) return;

    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final s = widget.set;
    final next = s.copyWith(
      weightKg: _isBodyweight ? null : () => weight,
      addedWeightKg: _isBodyweight ? () => added : null,
      reps: () => reps,
      note: () => note,
    );
    ref.read(sessionControllerProvider).updateSet(next);
  }

  Future<void> _toggleDone(bool? v) => completeSetChecked(
    context,
    ref,
    session: widget.session,
    se: widget.sessionExercise,
    set: widget.set,
    type: widget.type,
    exerciseName: widget.exerciseName,
    done: v == true,
    n: widget.index + 1,
  );

  Widget _field(
    String id,
    TextEditingController c,
    String label, {
    required bool decimal,
    bool signed = false,
    String? helper,
    bool big = false,
    String? hint,
  }) {
    return TextField(
      key: Key('$id-${widget.set.id}'),
      controller: c,
      keyboardType: TextInputType.numberWithOptions(
        decimal: decimal,
        signed: signed,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          RegExp(signed ? r'[-0-9.,]' : (decimal ? r'[0-9.,]' : r'[0-9]')),
        ),
      ],
      textAlign: TextAlign.center,
      style: big
          ? Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            )
          : null,
      onChanged: (_) => _commit(),
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        // 범위 목표("8~10")는 빈 칸에 그대로 보여 준다(라벨을 올려 두어 포커스가 없어도 보이게).
        hintText: hint,
        floatingLabelBehavior: hint == null ? null : FloatingLabelBehavior.always,
        helperText: helper,
        errorText: _errors[id],
        errorMaxLines: 2,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _doneButton(AppLocalizations l, ColorScheme scheme, bool failed) {
    final s = widget.set;
    final IconData icon;
    Color? color;
    if (failed) {
      icon = Icons.error_outline;
      color = scheme.error;
    } else if (s.isCompleted) {
      icon = Icons.check_circle;
      color = scheme.primary;
    } else {
      icon = Icons.radio_button_unchecked;
    }
    return IconButton(
      key: Key('done-${s.id}'),
      tooltip: l.sessionSetComplete,
      isSelected: s.isCompleted,
      icon: Icon(icon, color: color),
      onPressed: () => _toggleDone(!s.isCompleted),
    );
  }

  Widget _numberCell(
    AppLocalizations l,
    ColorScheme scheme,
    bool failed, {
    bool bold = false,
  }) {
    final s = widget.set;
    final badge = setTypeBadge(s);
    final label = Text(
      widget.label,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: failed ? scheme.error : null,
        fontWeight: bold ? FontWeight.bold : null,
      ),
    );
    return SizedBox(
      key: Key('drag-${s.id}'),
      width: kSetColWidth,
      height: 40,
      child: Center(
        child: badge == null
            ? label
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    label,
                    const SizedBox(width: 2),
                    Semantics(
                      label: s.setType == SetType.DROP
                          ? l.sessionSetTypeDropName
                          : l.sessionSetTypeFailureName,
                      child: Container(
                        key: Key('set-type-${s.id}'),
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: s.setType == SetType.DROP ? scheme.tertiary : scheme.secondary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badge,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: s.setType == SetType.DROP ? scheme.onTertiary : scheme.onSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// 목표 옆 'RPE 8' 칩(v1.2 RPE 하중).
  Widget _targetRpeChip(AppLocalizations l, ColorScheme scheme, WorkoutSet s) => Container(
    key: Key('target-rpe-${s.id}'),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(999)),
    child: Text(
      l.sessionTargetRpeChip(_numText(s.targetRpe!)),
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
    ),
  );

  static const _rpeValues = <double>[7, 7.5, 8, 8.5, 9, 9.5, 10];
  static const _rirValues = <int>[0, 1, 2, 3, 4, 5];

  /// RPE 칩 한 줄(7~10) 또는 RIR 칩(0~5). 선택한 칩을 다시 누르면 해제.
  Widget _rpeSection(AppLocalizations l, ColorScheme scheme) {
    final s = widget.set;
    final rir = _showRir ?? (s.rpe == null && s.rir != null);
    final labelId = rir ? 'rir' : 'rpe';
    Widget chip(
      String text,
      String keySuffix,
      bool selected,
      VoidCallback onTap,
    ) => ChoiceChip(
      key: Key('$labelId-${s.id}-$keySuffix'),
      label: Text(text),
      selected: selected,
      onSelected: (_) => onTap(),
    );
    final ctrl = ref.read(sessionControllerProvider);
    final chips = rir
        ? [
            for (final v in _rirValues)
              chip('$v', '$v', s.rir == v, () {
                ctrl.updateSet(s.copyWith(rir: () => s.rir == v ? null : v));
              }),
          ]
        : [
            for (final v in _rpeValues)
              chip(_numText(v), _numText(v), s.rpe == v, () {
                ctrl.updateSet(s.copyWith(rpe: () => s.rpe == v ? null : v));
              }),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              rir ? l.sessionCurRirLabel : l.sessionCurRpeLabel,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            TextButton(
              key: Key('rpe-toggle-${s.id}'),
              onPressed: () => setState(() => _showRir = !rir),
              child: Text(rir ? l.sessionCurShowRpe : l.sessionCurShowRir),
            ),
          ],
        ),
        Wrap(
          key: Key('$labelId-${s.id}'),
          spacing: 6,
          runSpacing: 4,
          children: chips,
        ),
      ],
    );
  }

  Widget _failedBadge(ColorScheme scheme, AppLocalizations l, WorkoutSet s) {
    return Row(
      key: Key('failed-${s.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.error_outline, size: 14, color: scheme.error),
        const SizedBox(width: 2),
        Text(
          l.sessionTableFailed,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.error, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _differsBadge(ColorScheme scheme, AppLocalizations l, WorkoutSet s) {
    return Text(
      l.sessionPlanDiffers,
      key: Key('differs-${s.id}'),
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: scheme.tertiary),
    );
  }

  /// 접힌 한 줄: 세트 | 계획 | kg | 회 | 완료.
  Widget _compactRow(
    AppLocalizations l,
    ColorScheme scheme,
    Settings settings,
    bool failed,
  ) {
    final s = widget.set;
    final theme = Theme.of(context);
    final unit = ref.watch(exerciseUnitProvider(widget.sessionExercise.exerciseId));
    final cellStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final dim = s.isCompleted && !failed
        ? cellStyle?.copyWith(color: scheme.onSurfaceVariant)
        : cellStyle;
    final w = _isBodyweight ? s.addedWeightKg : s.weightKg;
    var wText = w == null ? '–' : Units.format(w, unit, withUnit: false);
    if (_isBodyweight && w != null && w > 0) wText = '+$wText';
    var repsText = pendingRepsRange(s) ??
        (s.reps == null
            ? '–'
            : (failed ? '${s.reps}/${s.targetReps}' : '${s.reps}'));
    final over = compactOverride(_kind, s);
    if (over != null) {
      wText = over.weight;
      repsText = over.reps;
    }
    Widget cell(String t, {Key? key, TextStyle? style}) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(t, key: key, style: style ?? dim, maxLines: 1),
    );
    return ReorderableDelayedDragStartListener(
      index: widget.index,
      child: InkWell(
        key: Key('row-${s.id}'),
        onTap: widget.onSelect,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _numberCell(l, scheme, failed),
                  Expanded(
                    flex: 3,
                    child: cell(
                      planCellText(s, unit, l),
                      key: Key('plan-${s.id}'),
                      style: cellStyle?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Row(
                      children: [
                        Flexible(child: cell(wText)),
                        if (w != null) ...[const SizedBox(width: 2), WeightMeaningTag(exerciseId: widget.sessionExercise.exerciseId)],
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: cell(
                      repsText,
                      style: failed
                          ? cellStyle?.copyWith(
                              color: scheme.error,
                              fontWeight: FontWeight.bold,
                            )
                          : null,
                    ),
                  ),
                  _doneButton(l, scheme, failed),
                ],
              ),
              if (_kind == SetKind.weightReps)
                Padding(
                  padding: const EdgeInsets.only(left: kSetColWidth),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PlateHint(hintKey: 'c-${s.id}', exerciseId: widget.sessionExercise.exerciseId, type: widget.type, weightKg: s.weightKg, machineId: widget.sessionExercise.machineId, sessionId: widget.session.id, plannedSetKey: s.plannedSetKey),
                  ),
                ),
              if (failed || differsFromPlan(s))
                Padding(
                  padding: const EdgeInsets.only(left: kSetColWidth, bottom: 4),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (failed) _failedBadge(scheme, l, s),
                      if (differsFromPlan(s)) _differsBadge(scheme, l, s),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 펼친 패널: 큰 숫자 + 스테퍼, 목표, 휴식 시간, 세부 입력.
  Widget _panel(
    AppLocalizations l,
    ColorScheme scheme,
    Settings settings,
    bool failed,
  ) {
    final s = widget.set;
    final type = widget.type;
    final exUnit = ref.watch(exerciseUnitProvider(widget.sessionExercise.exerciseId));
    final unitName = exUnit == WeightUnit.KG ? 'kg' : 'lb';
    final theme = Theme.of(context);
    // 예정 운동 세션은 "80kg × 12~15 · RIR 3"(판정 없음), 프로그램 세션은 기존 목표 문구.
    final scheduledSession =
        widget.session.scheduledWorkoutId != null &&
        widget.session.programInstanceId == null;
    final String? targetLine = scheduledSession
        ? scheduledTargetText(l, s, exUnit)
        : (s.isTimedTarget
              ? l.sessionTargetTimed(planCellText(s, exUnit, l))
              : s.isTotalReps
              ? l.planTotalReps(planCellText(s, exUnit, l))
              : s.targetReps != null
              ? _targetText(l, s, exUnit, perSide: _perSideText(s.targetWeightKg, exUnit))
              : null);
    final weightLabel = type == ExerciseType.DUMBBELL
        ? l.sessionWeightPerSide(unitName)
        : l.sessionWeight(unitName);

    final bigStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.bold,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final weightField = WeightStepField(
      fieldKey: Key('weight-${s.id}'),
      stepKey: (c) => Key('weight-$c-${s.id}'),
      controller: _weight,
      unit: _unit,
      big: true,
      style: bigStyle,
      onChanged: (_) => _commit(),
      decoration: InputDecoration(
        isDense: true,
        labelText: weightLabel,
        errorText: _errors['weight'],
        errorMaxLines: 2,
        border: const OutlineInputBorder(),
      ),
    );
    final addedField = WeightStepField(
      fieldKey: Key('added-${s.id}'),
      stepKey: (c) => Key('added-$c-${s.id}'),
      controller: _added,
      unit: _unit,
      big: true,
      allowNegative: true,
      style: bigStyle,
      onChanged: (_) => _commit(),
      decoration: InputDecoration(
        isDense: true,
        labelText: l.sessionAddedWeight(unitName),
        helperText: l.sessionAddedWeightHelp,
        errorText: _errors['added'],
        errorMaxLines: 2,
        border: const OutlineInputBorder(),
      ),
    );
    final repsField = _field(
      'reps',
      _reps,
      l.sessionReps,
      decimal: false,
      big: true,
      hint: pendingRepsRange(s),
    );
    final repsWithSteps = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        repsField,
        const SizedBox(height: 4),
        RepsStepButtons(
          controller: _reps,
          emptyBase: s.targetReps,
          big: true,
          stepKey: (c) => Key('reps-$c-${s.id}'),
          onChanged: (_) => _commit(),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Material(
        color: widget.isCurrent
            ? scheme.primaryContainer.withValues(alpha: 0.5)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: failed
                ? scheme.error
                : (widget.isCurrent ? scheme.primary : scheme.outlineVariant),
            width: widget.isCurrent ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _numberCell(l, scheme, failed, bold: true),
                  if (widget.isCurrent)
                    Container(
                      key: Key('current-${s.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        l.sessionCurNow,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  const Spacer(),
                  RowMenu<Object>(
                    key: Key('set-menu-${s.id}'),
                    items: [
                      if (s.setType != SetType.DROP)
                        RowMenuItem(
                          value: SetType.DROP,
                          label: l.sessionSetTypeDrop,
                          key: Key('set-drop-${s.id}'),
                        ),
                      if (s.setType != SetType.FAILURE)
                        RowMenuItem(
                          value: SetType.FAILURE,
                          label: l.sessionSetTypeFailure,
                          key: Key('set-failure-${s.id}'),
                        ),
                      if (s.setType != SetType.NORMAL)
                        RowMenuItem(
                          value: SetType.NORMAL,
                          label: l.sessionSetTypeNormal,
                          key: Key('set-normal-${s.id}'),
                        ),
                      RowMenuItem(
                        value: 'delete',
                        label: l.sessionSetDelete,
                        destructive: true,
                        key: Key('set-menu-delete-${s.id}'),
                      ),
                    ],
                    onSelected: (t) => t is SetType
                        ? ref.read(sessionControllerProvider).setSetType(s, t)
                        : _deleteWithUndo(l),
                  ),
                  _doneButton(l, scheme, failed),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (targetLine != null)
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            targetLine,
                            key: Key('target-${s.id}'),
                            style: theme.textTheme.titleSmall,
                          ),
                          if (s.targetRpe != null) _targetRpeChip(l, scheme, s),
                          if (s.isAmrap)
                            Text(
                              l.sessionCurAmrapHint,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                          if (differsFromPlan(s)) _differsBadge(scheme, l, s),
                          if (failed) _failedBadge(scheme, l, s),
                        ],
                      ),
                    ..._fillSection(l, exUnit),
                    const SizedBox(height: 8),
                    ..._inputFields(l, addedField: addedField, weightField: weightField, repsField: repsWithSteps),
                    // RPE 하중 세트(목표 RPE가 있는 세트)는 설정과 상관없이 RPE 입력을 기본으로 펼친다(값은 선택).
                    if (_kind == SetKind.weightReps && (settings.rpeInputEnabled || s.targetRpe != null)) _rpeSection(l, scheme),
                    const SizedBox(height: 6),
                    if (_kind != SetKind.cardio)
                    Row(
                      children: [
                        Icon(
                          Icons.timer_outlined,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l.sessionCurRest(
                            formatRestSec(
                              restSecFor(s, settings.defaultRestSec),
                            ),
                          ),
                          key: Key('rest-len-${s.id}'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: Key('more-${s.id}'),
                        icon: Icon(
                          _details ? Icons.expand_less : Icons.expand_more,
                        ),
                        label: Text(l.sessionSetMore),
                        onPressed: () => setState(() => _details = !_details),
                      ),
                    ),
                    if (_details) ...[
                      if (_isBodyweight)
                        SwitchListTile(
                          key: Key('timed-${s.id}'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(l.timedSetSwitch),
                          value: _kind == SetKind.timeOnly,
                          onChanged: _setTimed,
                        ),
                      SwitchListTile(
                        key: Key('warmup-${s.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.sessionWarmup),
                        value: s.isWarmup,
                        onChanged: (v) => ref
                            .read(sessionControllerProvider)
                            .updateSet(s.copyWith(isWarmup: v)),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: Key('note-${s.id}'),
                        controller: _note,
                        onChanged: (_) => _commit(),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: l.sessionSetNote,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: Key('delete-${s.id}'),
                          icon: const Icon(Icons.delete_outline),
                          label: Text(l.sessionSetDelete),
                          onPressed: () => _deleteWithUndo(l),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 종류에 맞는 입력 칸들. 보통 세트는 기존 무게·횟수 칸.
  List<Widget> _inputFields(
    AppLocalizations l, {
    required Widget addedField,
    required Widget weightField,
    required Widget repsField,
  }) {
    final s = widget.set;
    final ctrl = ref.read(sessionControllerProvider);
    switch (_kind) {
      case SetKind.weightReps:
        return [
          _isBodyweight ? addedField : weightField,
          if (!_isBodyweight) PlateHint(hintKey: 'p-${s.id}', exerciseId: widget.sessionExercise.exerciseId, type: widget.type, weightKg: s.weightKg, machineId: widget.sessionExercise.machineId, sessionId: widget.session.id, plannedSetKey: s.plannedSetKey),
          const SizedBox(height: 8),
          repsField,
        ];
      case SetKind.band:
        return [
          BandLevelChips(
            setId: s.id,
            level: s.bandLevel,
            onChanged: (v) => ctrl.updateSet(s.copyWith(bandLevel: () => v)),
          ),
          const SizedBox(height: 8),
          repsField,
        ];
      case SetKind.cardio:
        return [
          DurationField(
            fieldKey: Key('duration-${s.id}'),
            seconds: s.durationSec,
            onChanged: (v) => ctrl.updateSet(s.copyWith(durationSec: () => v)),
          ),
          const SizedBox(height: 8),
          DistanceField(
            fieldKey: Key('distance-${s.id}'),
            meters: s.distanceM,
            onChanged: (v) => ctrl.updateSet(s.copyWith(distanceM: () => v)),
          ),
        ];
      case SetKind.timeOnly:
        return [
          TimedSetTimer(
            setId: s.id,
            seconds: s.durationSec,
            targetSec: s.targetDurationSec,
            onStopped: (sec) => ctrl.updateSet(s.copyWith(durationSec: () => sec)),
          ),
          const SizedBox(height: 8),
          DurationField(
            fieldKey: Key('duration-${s.id}'),
            seconds: s.durationSec,
            onChanged: (v) => ctrl.updateSet(s.copyWith(durationSec: () => v)),
          ),
        ];
    }
  }

  /// 맨몸 종목의 '시간으로 기록' 전환. 끄면 시간 값을 비운다.
  void _setTimed(bool on) {
    setState(() => _timed = on);
    final s = widget.set;
    if (!on && s.durationSec != null) {
      ref.read(sessionControllerProvider).updateSet(s.copyWith(durationSec: () => null));
    }
  }

  // ---- 참고 앱 방식 A: 채우기 칩 ----

  /// "한쪽 30": 한쪽씩 거는 종목일 때만(아니면 null).
  String? _perSideText(double? weightKg, WeightUnit unit, {bool watch = true}) {
    if (_isBodyweight) return null;
    final p = perSideKgFor(
      ref,
      type: widget.type,
      weightKg: weightKg,
      unit: unit,
      machineId: widget.sessionExercise.machineId,
      exerciseId: widget.sessionExercise.exerciseId,
      watch: watch,
    );
    return p == null ? null : AppLocalizations.of(context).revBPerSide(perSideValueText(p, unit));
  }

  /// [range]: 계획 칩처럼 목표 범위(8-12)로 보여 줄 때의 횟수 글자.
  String _fillText(FillValue v, WeightUnit unit, {String? range}) {
    final w = v.weightKg;
    if (range != null) {
      if (w == null) return '× $range';
      final ps0 = _perSideText(w, unit);
      return '${(_isBodyweight && w > 0 ? '+' : '') + Units.format(w, unit) + (ps0 == null ? '' : ' ($ps0)')} × $range';
    }
    if (w == null) return '× ${v.reps}';
    final ps = _perSideText(w, unit);
    final ws = (_isBodyweight && w > 0 ? '+' : '') + Units.format(w, unit) + (ps == null ? '' : ' ($ps)');
    return '$ws × ${v.reps}';
  }

  /// 계획이 횟수 범위면 "8-12"(아니면 null).
  String? _planRange() {
    final s = widget.set;
    final lo = s.targetReps, hi = s.targetRepsMax;
    return !s.isAmrap && lo != null && hi != null && hi > lo ? '$lo-$hi' : null;
  }

  void _fill(FillValue v) {
    _setText(_isBodyweight ? _added : _weight, _kgText(v.weightKg));
    _setText(_reps, _numText(v.reps));
    _commit();
  }

  /// 입력창의 현재 값(유효할 때만).
  FillValue? _currentFill() {
    final reps = int.tryParse(_reps.text.trim());
    if (reps == null || !SetLimits.validReps(reps)) return null;
    final text = _isBodyweight ? _added.text : _weight.text;
    final w = text.trim().isEmpty ? null : _parseKg(text);
    if (!_isBodyweight && (w == null || !SetLimits.validWeight(w))) return null;
    if (_isBodyweight && text.trim().isNotEmpty && w == null) return null;
    return FillValue(w, reps);
  }

  List<Widget> _fillSection(AppLocalizations l, WeightUnit unit) {
    final s = widget.set;
    if (_kind != SetKind.weightReps) {
      // 밴드·유산소·시간 세트는 칩 없이 예전 한 줄만.
      return [
        if (widget.previous != null)
          Text(
            l.sessionLast(formatSetBrief(widget.previous!, widget.type, unit)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ];
    }
    final last = lastFillValue(widget.type, widget.previous);
    final plan = planFillValue(widget.type, s);
    final cur = _currentFill();
    final targets = cur == null
        ? const <WorkoutSet>[]
        : restSetsToChange(widget.type, widget.sessionExercise.sets, s, cur);
    return [
      if (widget.previous != null && last == null)
        Text(
          l.sessionLast(formatSetBrief(widget.previous!, widget.type, unit)),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (last != null || plan != null)
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (last != null)
              ActionChip(
                key: Key('fill-last-${s.id}'),
                label: Text(l.refALastChip(_fillText(last, unit))),
                onPressed: () => _fill(last),
              ),
            if (last != null && widget.previousOtherLocation)
              Text(
                l.locOtherPlaceMark,
                key: Key('fill-last-other-${s.id}'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.of(context).fg2),
              ),
            if (plan != null)
              ActionChip(
                key: Key('fill-plan-${s.id}'),
                label: Text(l.refAPlanChip(_fillText(plan, unit, range: _planRange()))),
                onPressed: () => _fill(plan),
              ),
          ],
        ),
      Wrap(
        spacing: 8,
        children: [
          if (targets.isNotEmpty)
            TextButton(
              key: Key('fill-rest-${s.id}'),
              onPressed: () => _fillRest(l),
              child: Text(l.refAFillRest),
            ),
          TextButton(
            key: Key('records-link-${s.id}'),
            onPressed: () => openExerciseRecordsOnRoot(context, widget.sessionExercise.exerciseId),
            child: Text(l.refARecordsLink),
          ),
        ],
      ),
    ];
  }

  Future<void> _fillRest(AppLocalizations l) async {
    final cur = _currentFill();
    if (cur == null) return;
    final targets = restSetsToChange(widget.type, widget.sessionExercise.sets, widget.set, cur);
    if (targets.isEmpty) return;
    final ctrl = ref.read(sessionControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final type = widget.type;
    for (final w in targets) {
      await ctrl.updateSet(applyFill(type, w, cur));
    }
    showUndoSnack(
      messenger,
      l,
      message: l.refAFilledSnack(targets.length),
      onUndo: () async {
        for (final w in targets) {
          await ctrl.updateSet(w);
        }
      },
    );
  }

  void _deleteWithUndo(AppLocalizations l) {
    deleteSetWithUndo(
      ref.read(sessionRepositoryProvider),
      ScaffoldMessenger.of(context),
      l,
      sessionId: widget.session.id,
      se: widget.sessionExercise,
      set: widget.set,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    ref.listen(exerciseUnitProvider(widget.sessionExercise.exerciseId), (_, _) => _syncFrom(widget.set, force: true));
    final s = widget.set;
    final scheme = Theme.of(context).colorScheme;
    final failed = isSetFailed(widget.session, widget.sessionExercise, s);

    final row = widget.expanded
        ? _panel(l, scheme, settings, failed)
        : _compactRow(l, scheme, settings, failed);

    // 진행 중 화면에서는 실수로 지우지 않게 스와이프 삭제를 두지 않는다(⋮ 메뉴·세부 입력의 삭제만).
    return failed && !widget.expanded
        ? ColoredBox(
            color: scheme.errorContainer.withValues(alpha: 0.4),
            child: row,
          )
        : row;
  }

  /// "목표 8회 × 60 kg (한쪽 30)", 범위면 "목표 8~10회 × 60 kg". [perSide]는 한쪽 무게 문구(한쪽 종목만).
  static String _targetText(AppLocalizations l, WorkoutSet s, WeightUnit unit, {String? perSide}) {
    final w = s.targetWeightKg;
    final reps = s.targetReps!;
    final max = s.targetRepsMax;
    final range = !s.isAmrap && max != null && max > reps;
    if (w == null) {
      if (s.isAmrap) return l.sessionTargetAmrapReps(reps);
      return range ? l.revBTargetRangeReps(reps, max) : l.sessionTargetReps(reps);
    }
    final ws = Units.format(w, unit) + (perSide == null ? '' : ' ($perSide)');
    if (s.isAmrap) return l.sessionTargetAmrap(reps, ws);
    return range ? l.revBTargetRange(reps, max, ws) : l.sessionTarget(reps, ws);
  }
}

/// 세트 열 너비(표 머리글과 줄이 같이 쓴다).
const double kSetColWidth = 44;

/// 완료 체크 전 검증(`checkComplete`)을 거쳐 세트를 완료/해제한다. 체크박스와 하단 "N세트 완료"가 같이 쓴다.
/// 완료됐으면 true.
Future<bool> completeSetChecked(
  BuildContext context,
  WidgetRef ref, {
  required Session session,
  required SessionExercise se,
  required WorkoutSet set,
  required ExerciseType type,
  required String exerciseName,
  required bool done,
  required int n,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = ref.read(sessionControllerProvider);
  if (!done) {
    await ctrl.setCompleted(session, set, false, timerLabel: '');
    return false;
  }
  // 목표 횟수(범위면 아래 끝)가 있는데 횟수를 안 건드렸으면 그 값으로 저장한다.
  if (set.reps == null && set.targetReps != null && !set.isTotalReps && !set.isTimedTarget && set.durationSec == null) {
    set = set.copyWith(reps: () => set.targetReps);
    await ctrl.updateSet(set);
    if (!context.mounted) return false;
  }
  switch (checkComplete(type, set)) {
    case SetCheck.needsReps:
      messenger.showSnackBar(SnackBar(content: Text(l.sessionNeedsReps)));
      return false;
    case SetCheck.needsWeight:
      messenger.showSnackBar(SnackBar(content: Text(l.sessionNeedsWeight)));
      return false;
    case SetCheck.needsDuration:
      messenger.showSnackBar(SnackBar(content: Text(l.sessionNeedsDuration)));
      return false;
    case SetCheck.ok:
  }
  String? nextText;
  final next = currentSetOf(session, excluding: set.id);
  if (next != null) {
    final ex = next.se.id == se.id
        ? null
        : ref.read(exerciseMapProvider).value?[next.se.exerciseId];
    final nextName = next.se.id == se.id
        ? exerciseName
        : (ex == null ? null : exerciseDisplayName(context, ex));
    if (nextName != null) {
      nextText = l.sessionCurNextNotif(
        nextName,
        formatSetBrief(
          next.set,
          ex?.type ?? type,
          ref.read(exerciseUnitProvider(next.se.exerciseId)),
          perSide: nextPerSideText(ref, l, next, ex?.type ?? type),
        ),
      );
    }
  }
  await ctrl.setCompleted(
    session,
    set,
    true,
    // 워밍업은 따로 세어 "W 1세트", 본 세트는 워밍업을 뺀 번호로 보여 준다.
    timerLabel: () {
      final x = setNumber(se, set);
      return l.sessionRestLabel(x.warmup ? '$exerciseName ${l.sessionWarmupShort}' : exerciseName, x.n);
    }(),
    nextText: nextText,
  );
  return true;
}

/// 다음 세트의 "한쪽 30" 문구(한쪽 종목일 때만).
String? nextPerSideText(WidgetRef ref, AppLocalizations l, CurrentSet next, ExerciseType type) {
  if (type == ExerciseType.BODYWEIGHT) return null;
  final unit = ref.read(exerciseUnitProvider(next.se.exerciseId));
  final p = perSideKgFor(
    ref,
    type: type,
    weightKg: next.set.weightKg,
    unit: unit,
    machineId: next.se.machineId,
    exerciseId: next.se.exerciseId,
    watch: false,
  );
  return p == null ? null : l.revBPerSide(perSideValueText(p, unit));
}
