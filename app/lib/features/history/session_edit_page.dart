// B3 소유. LOG-10 끝난 세션 수정. 저장소가 쓰는 즉시 저장하므로 "저장" 버튼이 없다.
// 세트는 표 한 줄(세트·kg·회·RPE·완료 체크)로 보이고, 줄을 누르면 공용 세트 시트(core/ui/set_sheet.dart)에서 고친다.
// RPE·세트 종류·메모는 시트의 "자세히"에 있다.
// 프로그램 세션이면 서버가 이후 계획을 다시 계산한다(engine.md §6).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show GymLocation;
import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/set_sheet.dart';
import '../../core/ui/set_table.dart';
import '../../core/units.dart';
import '../../core/widgets/reorder.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../locations/locations_logic.dart' show locationsProvider;
import '../session/machine_logic.dart' show locateMachine;
import '../session/machine_picker.dart' show MachineChoice, MachinePickerSheet;
import 'session_location_label.dart';
import '../session/session_controller.dart'
    show SetLimits, deleteSetWithUndo, exerciseMapProvider, sessionByIdProvider;
import '../session/session_format.dart';
import '../web/web_form_frame.dart';
import '../web/web_mode.dart';

/// 넓은 웹에서 내용 폭.
const _kWideMaxWidth = 1000.0;

/// 로컬 시각을 골라 돌려준다. 취소하면 null. 테스트에서 바꿔 끼운다.
typedef DateTimePicker = Future<DateTime?> Function(
  BuildContext context,
  DateTime initialLocal,
);

Future<DateTime?> pickDateTimeDefault(
  BuildContext context,
  DateTime initial,
) async {
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(initial.year + 1),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// 종료가 시작보다 앞이면 false.
bool validTimeRange(DateTime start, DateTime? end) =>
    end == null || !end.isBefore(start);

class SessionEditPage extends ConsumerStatefulWidget {
  const SessionEditPage({
    super.key,
    required this.sessionId,
    this.pickDateTime = pickDateTimeDefault,
  });
  final String sessionId;
  final DateTimePicker pickDateTime;

  @override
  ConsumerState<SessionEditPage> createState() => _SessionEditPageState();
}

class _SessionEditPageState extends ConsumerState<SessionEditPage> {
  final _note = TextEditingController();
  bool _noteInit = false;

  /// 세트 시트가 읽고 쓰는 입력 초안(세트 id별). 저장소가 새 값을 흘려도 입력 중인 글자를 지키려고 따로 둔다.
  final _drafts = <String, _EditSetDraft>{};

  /// 가장 최근에 그린 세션(시트의 콜백이 최신 세트 목록을 읽는다).
  Session? _latest;

  /// 시트가 열려 있는 세트(연한 초록 줄).
  String? _selectedSetId;

  @override
  void dispose() {
    _note.dispose();
    for (final d in _drafts.values) {
      d.dispose();
    }
    super.dispose();
  }

  _EditSetDraft _draftFor(WorkoutSet w, ExerciseType type, WeightUnit unit) =>
      _drafts.putIfAbsent(
        w.id,
        () => _EditSetDraft(
          w,
          unit: unit,
          bodyweight: type == ExerciseType.BODYWEIGHT,
        ),
      );

  SessionExercise? _exerciseById(String id) =>
      _latest?.exercises.where((e) => e.id == id).firstOrNull;

  WorkoutSet? _setById(String id) {
    for (final e in _latest?.exercises ?? const <SessionExercise>[]) {
      for (final w in e.sets) {
        if (w.id == id) return w;
      }
    }
    return null;
  }

  /// 초안을 검사해 저장소에 쓴다. 잘못된 값이면 쓰지 않고 줄에 표시만 남긴다(타이핑 중 보호).
  void _commit(_EditSetDraft d) {
    final w = _setById(d.keyId);
    final s = _latest;
    if (w == null || s == null) return;
    double? weight;
    int? reps;
    var wBad = false, rBad = false;
    if (d.weight.text.trim().isNotEmpty) {
      weight = d.parseKg(d.weight.text);
      wBad =
          weight == null || (!d.bodyweight && !SetLimits.validWeight(weight));
    }
    if (d.reps.text.trim().isNotEmpty) {
      reps = int.tryParse(d.reps.text.trim());
      rBad = reps == null || !SetLimits.validReps(reps);
    }
    setState(() {
      d.weightBad = wBad;
      d.repsBad = rBad;
    });
    if (wBad || rBad) return;
    final note = d.note.text.trim();
    final doneAt = d.completed
        ? (w.completedAt ?? s.endedAt ?? ref.read(clockProvider)())
        : null;
    final oldWeight = d.bodyweight ? w.addedWeightKg : w.weightKg;
    if (oldWeight == weight &&
        w.reps == reps &&
        w.isWarmup == d.warmup &&
        w.rpe == d.rpe &&
        w.setType == d.setType &&
        w.note == (note.isEmpty ? null : note) &&
        w.completedAt == doneAt) {
      return;
    }
    _run(
      () => ref
          .read(sessionRepositoryProvider)
          .updateSet(
            w.copyWith(
              weightKg: d.bodyweight ? null : () => weight,
              addedWeightKg: d.bodyweight ? () => weight : null,
              reps: () => reps,
              isWarmup: d.warmup,
              rpe: () => d.rpe,
              setType: d.setType,
              note: () => note.isEmpty ? null : note,
              completedAt: () => doneAt,
            ),
          ),
    );
  }

  /// [seId] 종목의 [i]번 세트를 지우고 되돌리기 스낵바를 띄운다(시트 휴지통과 줄 메뉴가 같이 쓴다).
  void _deleteSetAt(String seId, int i) {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final se = _exerciseById(seId);
    final s = _latest;
    if (se == null || s == null || i >= se.sets.length) return;
    _run(
      () => deleteSetWithUndo(
        ref.read(sessionRepositoryProvider),
        messenger,
        l,
        sessionId: s.id,
        se: se,
        set: se.sets[i],
      ),
    );
  }

  /// [i]번 세트를 바로 아래에 같은 값으로 복제한다(끝에 더한 뒤 순서를 옮긴다).
  void _duplicateSetAt(String seId, int i, ExerciseType type, WeightUnit unit) {
    final se = _exerciseById(seId);
    if (se == null || i >= se.sets.length) return;
    final src = se.sets[i];
    final d = _draftFor(src, type, unit);
    final kg = d.weight.text.trim().isEmpty ? null : d.parseKg(d.weight.text);
    final reps = int.tryParse(d.reps.text.trim());
    final copy = WorkoutSet(
      id: newId(),
      position: se.sets.length,
      isWarmup: d.warmup,
      weightKg: d.bodyweight ? null : (kg ?? src.weightKg),
      addedWeightKg: d.bodyweight ? (kg ?? src.addedWeightKg) : null,
      reps: reps ?? src.reps,
      rpe: d.rpe,
      setType: d.setType,
      note: d.note.text.trim().isEmpty ? null : d.note.text.trim(),
      completedAt: src.completedAt,
    );
    final ids = [for (final w in se.sets) w.id]..insert(i + 1, copy.id);
    _run(() async {
      final repo = ref.read(sessionRepositoryProvider);
      await repo.addSet(se.id, copy);
      await repo.reorderSets(se.id, ids);
    });
  }

  /// [j]번 세트의 시트를 연다. 시트가 열려 있는 동안 그 줄이 선택(연한 초록)으로 보인다.
  Future<void> _openSet(
    String seId,
    int j,
    String name,
    WeightUnit unit,
    ExerciseType type,
  ) async {
    final l = AppLocalizations.of(context);
    List<WorkoutSet> sets() => _exerciseById(seId)?.sets ?? const [];
    _EditSetDraft at(int i) => _draftFor(sets()[i], type, unit);
    setState(() => _selectedSetId = sets()[j].id);
    await showSetSheet(
      context,
      initialIndex: j,
      count: () => sets().length,
      entryAt: at,
      titleOf: (i) {
        final n = setOrdinals([
          for (var k = 0; k < sets().length; k++) at(k).warmup,
        ])[i];
        return at(i).warmup
            ? l.setSheetWarmupTitle(n)
            : l.sessionTableSetLabel(n);
      },
      exerciseName: name,
      unit: unit,
      keyPrefix: 'edit',
      allowNegative: type == ExerciseType.BODYWEIGHT,
      onChanged: () {
        // "아래 세트에도 적용"이 다른 세트 초안도 바꿀 수 있어 이 종목의 세트를 모두 살핀다(바뀐 것만 저장).
        for (var k = 0; k < sets().length; k++) {
          _commit(at(k));
        }
      },
      onIndexChanged: (i) => setState(() => _selectedSetId = sets()[i].id),
      onDelete: (i) => _deleteSetAt(seId, i),
      detailsSummary: (i) {
        final d = at(i);
        return [
          if (d.rpe != null) 'RPE ${_numText(d.rpe!)}',
          if (d.setType == SetType.DROP) l.sessionSetTypeDropName,
          if (d.setType == SetType.FAILURE) l.sessionSetTypeFailureName,
          if (d.note.text.trim().isNotEmpty) l.historyEditNote,
          if (d.completed) l.sessionTableColDone,
        ].join(' · ');
      },
      detailsBuilder: (i, refresh) => _details(l, at(i), () {
        refresh();
      }),
    );
    if (mounted) setState(() => _selectedSetId = null);
  }

  /// 시트 "자세히": RPE · 세트 종류 · 메모 · 완료.
  List<Widget> _details(
    AppLocalizations l,
    _EditSetDraft d,
    VoidCallback refresh,
  ) {
    final theme = Theme.of(context);
    final id = d.keyId;
    void change(VoidCallback f) {
      f();
      refresh();
    }

    const gap = SizedBox(height: 12);
    return [
      Text(l.sessionCurRpeLabel, style: theme.textTheme.labelMedium),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        children: [
          for (final v in _rpeValues)
            ChoiceChip(
              key: Key('edit-rpe-$id-${_numText(v)}'),
              label: Text(_numText(v)),
              selected: d.rpe == v,
              // 선택한 칩을 다시 누르면 비운다.
              onSelected: (on) => change(() => d.rpe = on ? v : null),
            ),
        ],
      ),
      gap,
      Wrap(
        spacing: 8,
        children: [
          for (final (t, label) in [
            (SetType.NORMAL, l.historyEditSetTypeNormal),
            (SetType.DROP, l.sessionSetTypeDropName),
            (SetType.FAILURE, l.sessionSetTypeFailureName),
          ])
            ChoiceChip(
              key: Key('edit-type-$id-${t.name}'),
              label: Text(label),
              selected: d.setType == t,
              onSelected: (_) => change(() => d.setType = t),
            ),
        ],
      ),
      gap,
      TextField(
        key: Key('edit-set-note-$id'),
        controller: d.note,
        maxLines: null,
        decoration: InputDecoration(
          labelText: l.sessionSetNote,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => refresh(),
      ),
      SwitchListTile(
        key: Key('edit-done-$id'),
        contentPadding: EdgeInsets.zero,
        title: Text(l.sessionTableColDone),
        value: d.completed,
        onChanged: (v) => change(() => d.completed = v),
      ),
    ];
  }

  Future<void> _run(Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = AppLocalizations.of(context).historyEditSaveFailed;
    try {
      await f();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _editTime(Session s, {required bool start}) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final cur = start ? s.startedAt : (s.endedAt ?? s.startedAt);
    final picked = await widget.pickDateTime(
      context,
      sessionLocalTime(cur, s.tz),
    );
    if (picked == null || !mounted) return;
    final utc = picked.toUtc();
    final newStart = start ? utc : s.startedAt;
    final newEnd = start ? s.endedAt : utc;
    if (!validTimeRange(newStart, newEnd)) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.historyEditEndBeforeStart)),
      );
      return;
    }
    await _run(
      () => ref
          .read(sessionRepositoryProvider)
          .updateSessionTimes(
            s.id,
            startedAt: start ? utc : null,
            endedAt: start ? null : utc,
          ),
    );
  }

  /// 장소 고르기 시트('장소 없음' 포함). 고르면 세션의 locationId만 바꾼다: 기구·무게는 건드리지 않는다.
  Future<void> _pickLocation(Session s) async {
    final all = ref.read(locationsProvider).value ?? const <GymLocation>[];
    final picked = await showFormSheet<({String? id})>(
      context,
      builder: (_) =>
          _EditLocationSheet(locations: all, currentId: s.locationId),
    );
    if (picked == null || !mounted || picked.id == s.locationId) return;
    await _run(
      () => ref
          .read(sessionRepositoryProvider)
          .setSessionLocation(s.id, picked.id),
    );
  }

  /// 종목의 기구 고르기: 그 세션 장소의 기구를 시트로 고른다. 무게는 자동으로 바꾸지 않는다.
  Future<void> _pickMachine(Session s, SessionExercise se) async {
    final choice = await showFormSheet<MachineChoice>(
      context,
      builder: (_) =>
          MachinePickerSheet(session: s, se: se, strictLocation: true),
    );
    if (choice == null || !mounted) return;
    await _run(() async {
      final repo = ref.read(sessionRepositoryProvider);
      final to = choice.switchToLocationId;
      if (to != null && to != s.locationId) {
        await repo.setSessionLocation(s.id, to);
      }
      if (choice.machineId != se.machineId ||
          (choice.machineId == null && se.machineName != null)) {
        await repo.setExerciseMachine(
          se.id,
          machineId: choice.machineId,
          machineName: choice.machineName,
        );
      }
    });
  }

  Future<void> _addExercise(Session s) async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return;
    await _run(() async {
      await ref.read(sessionRepositoryProvider).addExercise(s.id, id);
    });
  }

  Future<void> _removeExercise(SessionExercise se) async {
    final l = AppLocalizations.of(context);
    final ex = ref.read(exerciseMapProvider).value?[se.exerciseId];
    final ok = await confirmAction(
      context,
      title: l.historyEditRemoveExerciseTitle(
        ex == null ? '' : exerciseDisplayName(context, ex),
      ),
      body: l.historyEditRemoveExerciseConfirm,
      action: l.commonDelete,
      destructive: true,
      confirmKey: const Key('edit-confirm'),
    );
    if (!ok || !mounted) return;
    await _run(() => ref.read(sessionRepositoryProvider).removeExercise(se.id));
  }

  Future<void> _addSet(Session s, SessionExercise se) async {
    final base = se.sets.isEmpty ? null : se.sets.last;
    final draft = WorkoutSet(
      id: newId(),
      position: se.sets.length,
      weightKg: base?.weightKg,
      addedWeightKg: base?.addedWeightKg,
      reps: base?.reps,
      completedAt:
          s.endedAt ?? ref.read(clockProvider)(), // 끝난 세션에 더한 세트는 한 걸로 센다
    );
    await _run(() async {
      await ref.read(sessionRepositoryProvider).addSet(se.id, draft);
    });
  }

  Future<void> _reorderSets(SessionExercise se, int from, int to) async {
    final ids = movedItem([for (final w in se.sets) w.id], from, to);
    await _run(
      () => ref.read(sessionRepositoryProvider).reorderSets(se.id, ids),
    );
  }

  Future<void> _reorderExercises(Session s, int from, int to) async {
    final ids = movedItem([for (final e in s.exercises) e.id], from, to);
    await _run(
      () => ref.read(sessionRepositoryProvider).reorderExercises(s.id, ids),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(sessionByIdProvider(widget.sessionId));
    final exercises =
        ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final s = async.value;
    if (s == null) {
      if (useWideWeb(context, ref)) {
        return WebFormFrame(
          title: l.historyEditTitle,
          mainScrolls: false,
          main: Center(
            child: async.isLoading
                ? const CircularProgressIndicator()
                : Text(l.historyEditNotFound),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: Text(l.historyEditTitle)),
        body: Center(
          child: async.isLoading
              ? const CircularProgressIndicator()
              : Text(l.historyEditNotFound),
        ),
      );
    }
    if (!_noteInit) {
      _noteInit = true;
      _note.text = s.note ?? '';
    }
    _latest = s;
    final startLocal = sessionLocalTime(s.startedAt, s.tz);
    final theme = Theme.of(context);
    final wide = useWideWeb(context, ref);
    // 넓은 웹: 내용을 가운데 ~1000dp 폭으로 모은다(스크롤바는 창 가장자리에 둔다).
    final side = wide
        ? ((MediaQuery.sizeOf(context).width - _kWideMaxWidth) / 2).clamp(
            16.0,
            double.infinity,
          )
        : 16.0;

    final programNotice = s.isProgram
        ? Card(
            key: const Key('edit-program-notice'),
            color: AppColors.of(context).warnSoft,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: AppColors.of(context).warn),
                  const SizedBox(width: 12),
                  Expanded(child: Text(l.historyEditProgramNotice)),
                ],
              ),
            ),
          )
        : null;
    final startButton = _TimeButton(
      key: const Key('edit-start'),
      label: l.historyEditStart,
      value: '${formatDate(startLocal)} ${formatClock(startLocal)}',
      onTap: () => _editTime(s, start: true),
    );
    Widget? endButton;
    if (s.endedAt != null) {
      final e = sessionLocalTime(s.endedAt!, s.tz);
      endButton = _TimeButton(
        key: const Key('edit-end'),
        label: l.historyEditEnd,
        value: '${formatDate(e)} ${formatClock(e)}',
        onTap: () => _editTime(s, start: false),
      );
    }
    final noteField = TextField(
      key: const Key('edit-note'),
      controller: _note,
      maxLines: null,
      decoration: InputDecoration(
        labelText: l.historyEditNote,
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) {
        final t = v.trim();
        _run(
          () => ref
              .read(sessionRepositoryProvider)
              .updateSessionNote(s.id, t.isEmpty ? null : t),
        );
      },
    );

    final list = ReorderableListView(
      padding: wide
          ? const EdgeInsets.symmetric(horizontal: 4)
          : EdgeInsets.symmetric(horizontal: side, vertical: 16),
      buildDefaultDragHandles: false,
      onReorderStart: (_) => reorderHaptic(),
      onReorderItem: (o, n) => _reorderExercises(s, o, n),
      proxyDecorator: reorderProxy(
        compact: (i) => Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            exercises[s.exercises[i].exerciseId] == null
                ? '…'
                : exerciseDisplayName(
                    context,
                    exercises[s.exercises[i].exerciseId]!,
                  ),
            style: theme.textTheme.titleMedium,
          ),
        ),
      ),
      header: wide
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?programNotice,
                Row(
                  children: [
                    Expanded(child: startButton),
                    if (endButton != null) Expanded(child: endButton),
                  ],
                ),
                const SizedBox(height: 8),
                _locationRow(l, s),
                const SizedBox(height: 8),
                noteField,
                const SizedBox(height: 12),
              ],
            ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          OutlinedButton.icon(
            key: const Key('edit-add-exercise'),
            icon: const Icon(Icons.add),
            label: Text(l.historyEditAddExercise),
            onPressed: () => _addExercise(s),
          ),
          const SizedBox(height: 24),
        ],
      ),
      children: [
        for (var ei = 0; ei < s.exercises.length; ei++)
          Consumer(
            key: Key('edit-ex-${s.exercises[ei].id}'),
            builder: (context, ref, _) {
              final se = s.exercises[ei];
              final unit = ref.watch(exerciseUnitProvider(se.exerciseId));
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ReorderableDragStartListener(
                            index: ei,
                            child: Padding(
                              key: Key('edit-ex-handle-${se.id}'),
                              padding: const EdgeInsets.only(
                                right: 8,
                                top: 8,
                                bottom: 8,
                              ),
                              child: const Icon(Icons.drag_handle),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  exercises[se.exerciseId] == null
                                      ? '…'
                                      : exerciseDisplayName(
                                          context,
                                          exercises[se.exerciseId]!,
                                        ),
                                  style: theme.textTheme.titleMedium,
                                ),
                                _machineChip(l, s, se),
                              ],
                            ),
                          ),
                          IconButton(
                            key: Key('edit-ex-delete-${se.id}'),
                            tooltip: l.historyEditRemoveExercise,
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _removeExercise(se),
                          ),
                        ],
                      ),
                      _setTable(l, s, se, exercises[se.exerciseId], unit, wide),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
    if (wide) {
      var sets = 0;
      var volume = 0.0;
      var hasVolume = false;
      for (final se in s.exercises) {
        for (final w in se.sets) {
          sets++;
          final kg = w.weightKg ?? w.addedWeightKg;
          if (kg != null && w.reps != null && !w.isWarmup) {
            volume += kg * w.reps!;
            hasVolume = true;
          }
        }
      }
      Widget stat(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(value, style: theme.textTheme.titleSmall),
          ],
        ),
      );
      return WebFormFrame(
        title: l.historyEditTitle,
        mainScrolls: false,
        main: list,
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?programNotice,
            WebSidePanel(
              title: l.webFormTimeTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [startButton, ?endButton, _locationRow(l, s)],
              ),
            ),
            WebSidePanel(title: l.historyEditNote, child: noteField),
            WebSidePanel(
              title: l.webFormSumTitle,
              child: Column(
                key: const Key('edit-summary'),
                children: [
                  stat(l.webFormSumExercises, '${s.exercises.length}'),
                  stat(l.webFormSumSets, '$sets'),
                  stat(
                    l.webFormSumVolume,
                    hasVolume ? '${volume.round()} kg' : '-',
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.historyEditTitle)),
      body: list,
    );
  }

  /// 머리의 '장소' 줄. 장소가 하나도 없고 세션에도 없으면 그리지 않는다.
  Widget _locationRow(AppLocalizations l, Session s) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    if (all.isEmpty && s.locationId == null) return const SizedBox.shrink();
    final label = sessionLocationLabel(
      l,
      locationId: s.locationId,
      serverName: s.locationName,
      serverDeleted: s.locationDeleted,
      locations: all,
    );
    final c = AppColors.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        key: const Key('edit-location'),
        title: Text(l.histEditLocationRow),
        subtitle: Text(
          label?.text ?? l.histEditLocationNone,
          key: const Key('edit-location-value'),
          style: TextStyle(
            color: label != null && label.deleted
                ? c.fg2.withValues(alpha: 0.55)
                : null,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _pickLocation(s),
      ),
    );
  }

  /// 종목 머리 아래 기구 칩. 이 세션 장소에 없는 기구(다른 헬스장)면 '다른 헬스장'을 덧붙인다.
  Widget _machineChip(AppLocalizations l, Session s, SessionExercise se) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    final chosen =
        se.machineId != null || (se.machineName?.isNotEmpty ?? false);
    if (all.isEmpty && !chosen) return const SizedBox.shrink();
    final found = locateMachine(all, se.machineId);
    final other = chosen && found != null && found.location.id != s.locationId;
    final text = chosen
        ? [
            l.histEditMachineChip(se.machineName ?? found?.machine.name ?? ''),
            if (other) l.histEditMachineOtherGym,
          ].join(' · ')
        : l.machChipSelect;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ActionChip(
          key: Key('edit-ex-machine-chip-${se.id}'),
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.fitness_center, size: 16),
          label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          onPressed: () => _pickMachine(s, se),
        ),
      ),
    );
  }

  /// 종목 한 개의 세트 표.
  Widget _setTable(
    AppLocalizations l,
    Session s,
    SessionExercise se,
    Exercise? ex,
    WeightUnit unit,
    bool wide,
  ) {
    final type = ex?.type ?? ExerciseType.BARBELL;
    final name = ex == null ? '' : exerciseDisplayName(context, ex);
    final drafts = [for (final w in se.sets) _draftFor(w, type, unit)];
    final ords = setOrdinals([for (final d in drafts) d.warmup]);
    final last =
        se.sets.where((w) => !w.isWarmup).lastOrNull ?? se.sets.lastOrNull;
    final lastDraft = last == null ? null : _draftFor(last, type, unit);
    String orDash(String t) => t.trim().isEmpty ? '–' : t.trim();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SetTable(
          listKey: Key('edit-sets-${se.id}'),
          setHeader: l.setTableSet,
          weightHeader: unit == WeightUnit.KG ? 'kg' : 'lb',
          repsHeader: l.setTableReps,
          lastHeader: l.sessionRpe,
          rows: [
            for (var j = 0; j < se.sets.length; j++)
              SetTableRowData(
                id: se.sets[j].id,
                label: drafts[j].warmup ? 'W${ords[j]}' : '${ords[j]}',
                warmup: drafts[j].warmup,
                weight: drafts[j].weight.text.trim(),
                reps: drafts[j].reps.text.trim(),
                last: drafts[j].rpe != null
                    ? _numText(drafts[j].rpe!)
                    : (se.sets[j].rir == null ? '' : 'RIR ${se.sets[j].rir}'),
                selected: _selectedSetId == se.sets[j].id,
                rowKey: Key('edit-set-row-${se.sets[j].id}'),
                handleKey: Key('edit-set-handle-${se.sets[j].id}'),
              ),
          ],
          checkBuilder: (context, i) {
            final d = drafts[i];
            return Checkbox(
              key: Key('edit-set-check-${d.keyId}'),
              value: d.completed,
              onChanged: (v) {
                setState(() => d.completed = v ?? false);
                _commit(d);
              },
            );
          },
          onRowTap: (i) => _openSet(se.id, i, name, unit, type),
          inline: wide
              ? SetTableInline(
                  entries: drafts,
                  unit: unit,
                  keyPrefix: 'edit',
                  allowNegative: type == ExerciseType.BODYWEIGHT,
                  // 시트와 같다: 바뀔 때마다 그 세트를 검사해 저장한다(잘못된 값은 쓰지 않고 표시만).
                  onChanged: (i) {
                    if (i >= 0 && i < drafts.length) _commit(drafts[i]);
                  },
                  onDuplicate: (i) => _duplicateSetAt(se.id, i, type, unit),
                  onDetails: (i) => _openSet(se.id, i, name, unit, type),
                  onDelete: (i) => _deleteSetAt(se.id, i),
                )
              : null,
          onReorder: (o, n) => _reorderSets(se, o, n),
          addLabel: l.historyEditAddSet,
          addHint: lastDraft == null
              ? null
              : l.setTableCopyHint(
                  '${orDash(lastDraft.weight.text)} × ${orDash(lastDraft.reps.text)}',
                ),
          addKey: Key('edit-set-add-${se.id}'),
          onAdd: () => _addSet(s, se),
        ),
        for (var j = 0; j < se.sets.length; j++)
          if (se.sets[j].isPlanned)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Text(
                    drafts[j].warmup ? 'W${ords[j]}' : '${ords[j]}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l.historyEditTarget(_targetText(se.sets[j], unit)),
                    key: Key('edit-target-${se.sets[j].id}'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// RPE 칩에 쓰는 값(7~10, 0.5 단위).
const _rpeValues = <double>[7, 7.5, 8, 8.5, 9, 9.5, 10];

String _numText(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// 시작·종료 시각 한 칸(누르면 시각 고르기).
class _TimeButton extends StatelessWidget {
  const _TimeButton({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Text(value, style: AppNum.table(context)),
          ],
        ),
      ),
    );
  }
}

String _targetText(WorkoutSet w, WeightUnit unit) {
  final reps = '${w.targetReps ?? '-'}${w.isAmrap ? '+' : ''}';
  final wt = w.targetWeightKg;
  return wt == null ? '×$reps' : '${Units.format(wt, unit)}×$reps';
}

/// 세트 시트가 읽고 쓰는 입력 초안. 무게는 표시 단위 글자.
class _EditSetDraft implements SetSheetEntry {
  _EditSetDraft(WorkoutSet w, {required this.unit, required this.bodyweight})
    : keyId = w.id,
      warmup = w.isWarmup,
      setType = w.setType,
      rpe = w.rpe,
      completed = w.completedAt != null,
      weight = TextEditingController(),
      reps = TextEditingController(text: w.reps?.toString() ?? ''),
      note = TextEditingController(text: w.note ?? '') {
    final kg = bodyweight ? w.addedWeightKg : w.weightKg;
    weight.text = kg == null ? '' : Units.format(kg, unit, withUnit: false);
  }

  final WeightUnit unit;
  final bool bodyweight;
  @override
  final String keyId;
  @override
  final TextEditingController weight, reps;
  final TextEditingController note;
  @override
  bool warmup;
  SetType setType;
  double? rpe;
  bool completed;
  bool weightBad = false, repsBad = false;

  @override
  TextEditingController? get repsMax => null;
  @override
  TextEditingController? get rir => null;

  double? parseKg(String t) {
    final v = double.tryParse(t.trim().replaceAll(',', '.'));
    return v == null ? null : Units.fromDisplay(v, unit);
  }

  void dispose() {
    weight.dispose();
    reps.dispose();
    note.dispose();
  }
}

/// 기록 수정의 장소 고르기 시트: 내 장소들 + '장소 없음'.
class _EditLocationSheet extends StatefulWidget {
  const _EditLocationSheet({required this.locations, required this.currentId});
  final List<GymLocation> locations;
  final String? currentId;

  @override
  State<_EditLocationSheet> createState() => _EditLocationSheetState();
}

class _EditLocationSheetState extends State<_EditLocationSheet> {
  late String? _sel = widget.currentId;

  Widget _radio(Key key, String title, String? value) => ListTile(
    key: key,
    selected: _sel == value,
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      _sel == value ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    title: Text(title),
    onTap: () => setState(() => _sel = value),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<({String? id})>(
      title: l.histEditLocationSheetTitle,
      submitLabel: l.commonSave,
      submitKey: const Key('edit-location-submit'),
      onSubmit: () async => (id: _sel),
      children: [
        for (final loc in widget.locations)
          _radio(Key('edit-location-${loc.id}'), loc.name, loc.id),
        _radio(const Key('edit-location-none'), l.histEditLocationNone, null),
      ],
    );
  }
}
