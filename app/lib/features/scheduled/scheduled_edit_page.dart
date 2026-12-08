// 하루짜리 예정 운동 만들기·수정(LOG-13). 날짜, 제목, 메모, 종목(머리의 휴식 칩)과 세트 목표(무게·횟수·최대 횟수·RIR).
// 세트는 표 한 줄로 보이고, 줄을 누르면 공용 세트 시트(core/ui/set_sheet.dart)에서 고친다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/set_sheet.dart';
import '../../core/ui/set_table.dart';
import '../../core/ui/undo.dart';
import '../../core/ui/unsaved_guard.dart';
import '../../core/units.dart';
import '../../core/widgets/reorder.dart';
import '../../data/providers.dart';
import '../web/web_form_frame.dart';
import '../web/web_mode.dart';
import '../../l10n/gen/app_localizations.dart';
import '../calendar/calendar_logic.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/session_controller.dart' show exerciseMapProvider;
import 'scheduled_logic.dart';

/// 서버 한도(scheduled-workout.md §2).
const kScheduledMaxItems = 30;
const kScheduledMaxSets = 50;
const kScheduledMaxRestSec = 3600;

/// 넓은 웹에서 내용 폭.
const _kWideMaxWidth = 1000.0;

class _SetDraft implements SetSheetEntry {
  _SetDraft(
    this.id, {
    this.itemId = 0,
    this.base = const ScheduledSet(),
    String weight = '',
    String reps = '',
    String repsMax = '',
    String rir = '',
  }) : warmup = base.isWarmup,
       weight = TextEditingController(text: weight),
       reps = TextEditingController(text: reps),
       _repsMax = TextEditingController(text: repsMax),
       _rir = TextEditingController(text: rir);

  /// 항목 안에서 안정적인 번호(테스트 키용). 순서를 바꿔도 그대로다.
  final int id;
  final int itemId;

  @override
  String get keyId => '$itemId-$id';

  @override
  TextEditingController get repsMax => _repsMax;
  @override
  TextEditingController get rir => _rir;

  /// 화면에 없는 필드(targetRpe·targetDurationSec)를 고쳐 쓸 때 그대로 보존하려고 둔다.
  final ScheduledSet base;
  @override
  bool warmup;
  @override
  final TextEditingController weight, reps;
  final TextEditingController _repsMax, _rir;

  void dispose() {
    for (final c in [weight, reps, _repsMax, _rir]) {
      c.dispose();
    }
  }
}

class _ItemDraft {
  _ItemDraft(this.id, this.exerciseId, {String note = '', String rest = ''})
    : uid = UniqueKey(),
      note = TextEditingController(text: note),
      rest = TextEditingController(text: rest);

  /// 화면 안에서 안정적인 번호(테스트 키용). 순서를 바꿔도 그대로다.
  final int id;
  final Key uid;
  final String exerciseId;
  final TextEditingController note, rest;
  final List<_SetDraft> sets = [];
  int _setSeq = 0;

  /// 시트에서 고치는 중인 세트(표에서 연한 초록으로 보임). 저장 값이 아니다.
  _SetDraft? selected;

  _SetDraft addSet({
    ScheduledSet base = const ScheduledSet(),
    String weight = '',
    String reps = '',
    String repsMax = '',
    String rir = '',
  }) {
    final d = _SetDraft(
      _setSeq++,
      itemId: id,
      base: base,
      weight: weight,
      reps: reps,
      repsMax: repsMax,
      rir: rir,
    );
    sets.add(d);
    return d;
  }

  /// [from]을 복제해 [index] 자리에 끼운다(값·워밍업·화면에 없는 필드까지 같게).
  _SetDraft insertCopy(int index, _SetDraft from) {
    final d = _SetDraft(
      _setSeq++,
      itemId: id,
      base: from.base,
      weight: from.weight.text,
      reps: from.reps.text,
      repsMax: from.repsMax.text,
      rir: from.rir.text,
    )..warmup = from.warmup;
    sets.insert(index.clamp(0, sets.length), d);
    return d;
  }

  void dispose() {
    note.dispose();
    rest.dispose();
    for (final s in sets) {
      s.dispose();
    }
  }
}

class ScheduledEditPage extends ConsumerStatefulWidget {
  const ScheduledEditPage({super.key, this.scheduledId, this.initialDate});

  /// null이면 새로 만든다.
  final String? scheduledId;

  /// 새로 만들 때 기본 날짜(YYYY-MM-DD). 없으면 오늘.
  final String? initialDate;

  @override
  ConsumerState<ScheduledEditPage> createState() => _ScheduledEditPageState();
}

class _ScheduledEditPageState extends ConsumerState<ScheduledEditPage> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _items = <_ItemDraft>[];

  /// 지워졌지만 되돌리기로 돌아올 수 있는 세트(컨트롤러는 화면이 닫힐 때 정리).
  final _removedSets = <_SetDraft>[];
  int _itemSeq = 0;
  DateTime? _date;
  ScheduledWorkout? _existing;
  bool _loading = true;
  bool _saving = false;
  bool _saved = false;
  String _initial = '';
  String? _error;

  bool get _isNew => widget.scheduledId == null;

  /// 입력 전체(순서 포함)를 한 줄로 요약한다. 불러온 직후 값과 다르면 고친 것으로 본다.
  String _snapshot() => [
    _date == null ? '' : dayKey(_date!),
    _title.text,
    _note.text,
    for (final it in _items)
      [
        it.exerciseId,
        it.note.text,
        it.rest.text,
        for (final s in it.sets)
          [
            s.warmup,
            s.weight.text,
            s.reps.text,
            s.repsMax.text,
            s.rir.text,
          ].join('\u0001'),
      ].join('\u0002'),
  ].join('\u0003');

  bool get _dirty => !_loading && !_saved && _snapshot() != _initial;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    for (final i in _items) {
      i.dispose();
    }
    for (final d in _removedSets) {
      d.dispose();
    }
    super.dispose();
  }

  String _numText(num? v) => v == null
      ? ''
      : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  Future<void> _load() async {
    final today = dateOnly(ref.read(clockProvider)().toLocal());
    if (_isNew) {
      _date =
          (widget.initialDate == null
              ? null
              : parsePlannedDate(widget.initialDate!)) ??
          today;
      _initial = _snapshot();
      if (mounted) setState(() => _loading = false);
      return;
    }
    final w = await ref
        .read(scheduledWorkoutRepositoryProvider)
        .byId(widget.scheduledId!);
    if (!mounted) return;
    setState(() {
      _existing = w;
      if (w != null) {
        _date = parsePlannedDate(w.plannedDate) ?? today;
        _title.text = w.title;
        _note.text = w.note ?? '';
        for (final i in w.items) {
          final item = _ItemDraft(
            _itemSeq++,
            i.exerciseId,
            note: i.note ?? '',
            rest: _numText(i.restSec),
          );
          for (final st in i.sets) {
            item.addSet(
              base: st,
              weight: st.targetWeightKg == null
                  ? ''
                  : Units.format(
                      st.targetWeightKg!,
                      ref.read(exerciseUnitProvider(i.exerciseId)),
                      withUnit: false,
                    ),
              reps: _numText(st.targetReps),
              repsMax: _numText(st.targetRepsMax),
              rir: _numText(st.targetRir),
            );
          }
          _items.add(item);
        }
      }
      _initial = _snapshot();
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final cur = _date ?? dateOnly(ref.read(clockProvider)().toLocal());
    final d = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(cur.year - 5),
      lastDate: DateTime(cur.year + 5),
    );
    if (d != null && mounted) setState(() => _date = dateOnly(d));
  }

  Future<void> _addExercise() async {
    if (_items.length >= kScheduledMaxItems) return;
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return;
    setState(() => _items.add(_ItemDraft(_itemSeq++, id)..addSet()));
  }

  void _addSet(_ItemDraft item) {
    if (item.sets.length >= kScheduledMaxSets) return;
    setState(() {
      // 마지막 본 세트(없으면 마지막 세트)를 복사한다.
      final last = item.sets.where((d) => !d.warmup).lastOrNull ?? item.sets.lastOrNull;
      if (last == null) {
        item.addSet();
      } else {
        item.addSet(
          weight: last.weight.text,
          reps: last.reps.text,
          repsMax: last.repsMax.text,
          rir: last.rir.text,
        );
      }
    });
  }

  void _duplicateSet(_ItemDraft item, int j) {
    if (item.sets.length >= kScheduledMaxSets) return;
    setState(() => item.insertCopy(j + 1, item.sets[j]));
  }

  void _reorderItems(int from, int to) {
    setState(() {
      final it = _items.removeAt(from);
      _items.insert(to, it);
    });
  }

  void _reorderSets(_ItemDraft item, int from, int to) {
    setState(() {
      final st = item.sets.removeAt(from);
      item.sets.insert(to, st);
    });
  }

  void _removeItem(int i) {
    setState(() => _items.removeAt(i).dispose());
  }

  /// 세트를 확인 없이 지우고 되돌리기 스낵바를 띄운다(컨트롤러는 되돌릴 수 있게 남겨 둔다).
  void _removeSet(_ItemDraft item, int j) {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    late final _SetDraft draft;
    setState(() {
      draft = item.sets.removeAt(j);
      if (item.selected == draft) item.selected = null;
      _removedSets.add(draft);
    });
    showUndoSnack(
      messenger,
      l,
      message: l.setSheetDeleted,
      onUndo: () async {
        if (!mounted || !_items.contains(item)) return;
        setState(() {
          _removedSets.remove(draft);
          item.sets.insert(j.clamp(0, item.sets.length), draft);
        });
      },
    );
  }

  /// [j]번 세트의 시트를 연다. 시트가 열려 있는 동안 그 줄이 선택(연한 초록)으로 보인다.
  Future<void> _openSet(_ItemDraft item, int j, String name, WeightUnit unit) async {
    final l = AppLocalizations.of(context);
    setState(() => item.selected = item.sets[j]);
    await showSetSheet(
      context,
      initialIndex: j,
      count: () => item.sets.length,
      entryAt: (i) => item.sets[i],
      titleOf: (i) {
        final n = setOrdinals([for (final d in item.sets) d.warmup])[i];
        return item.sets[i].warmup ? l.setSheetWarmupTitle(n) : l.sessionTableSetLabel(n);
      },
      exerciseName: name,
      unit: unit,
      keyPrefix: 'sched',
      onChanged: () => setState(() {}),
      onIndexChanged: (i) => setState(() => item.selected = item.sets[i]),
      canDelete: (_) => item.sets.length > 1,
      onDelete: (i) => _removeSet(item, i),
    );
    if (mounted) setState(() => item.selected = null);
  }

  /// 입력을 검증해 예정으로 만든다. 문제가 있으면 null과 함께 [_error]를 채운다.
  ScheduledWorkout? _build(AppLocalizations l) {
    String? fail(String m) {
      _error = m;
      return null;
    }

    final title = _title.text.trim();
    if (title.isEmpty) {
      fail(l.schedErrTitle);
      return null;
    }
    if (_items.isEmpty) {
      fail(l.schedErrNoItems);
      return null;
    }
    final items = <ScheduledItem>[];
    for (final it in _items) {
      final unit = ref.read(exerciseUnitProvider(it.exerciseId));
      if (it.sets.isEmpty) {
        fail(l.schedErrNoSets);
        return null;
      }
      int? rest;
      if (it.rest.text.trim().isNotEmpty) {
        rest = int.tryParse(it.rest.text.trim());
        if (rest == null || rest < 0 || rest > kScheduledMaxRestSec) {
          fail(l.schedErrNumber);
          return null;
        }
      }
      final sets = <ScheduledSet>[];
      for (final s in it.sets) {
        double? w;
        if (s.weight.text.trim().isNotEmpty) {
          final v = double.tryParse(s.weight.text.trim().replaceAll(',', '.'));
          if (v == null || v < 0) {
            fail(l.schedErrNumber);
            return null;
          }
          w = Units.fromDisplay(v, unit);
        }
        int parseInt(String t, {int max = 1000}) {
          if (t.trim().isEmpty) return -1;
          final v = int.tryParse(t.trim());
          return v == null || v < 0 || v > max ? -2 : v;
        }

        final r = parseInt(s.reps.text);
        final rm = parseInt(s.repsMax.text);
        final rir = parseInt(s.rir.text, max: 10);
        if (r == -2 || rm == -2 || rir == -2) {
          fail(l.schedErrNumber);
          return null;
        }
        if (rm != -1 && r == -1) {
          fail(l.schedErrRepsMaxNeedsReps);
          return null;
        }
        if (rm != -1 && r != -1 && rm < r) {
          fail(l.schedErrRepsRange);
          return null;
        }
        sets.add(
          ScheduledSet(
            isWarmup: s.warmup,
            targetWeightKg: w,
            targetReps: r == -1 ? null : r,
            targetRepsMax: rm == -1 ? null : rm,
            targetRir: rir == -1 ? null : rir,
            targetRpe: s.base.targetRpe,
            targetDurationSec: s.base.targetDurationSec,
          ),
        );
      }
      final note = it.note.text.trim();
      items.add(
        ScheduledItem(
          exerciseId: it.exerciseId,
          note: note.isEmpty ? null : note,
          restSec: rest,
          sets: sets,
        ),
      );
    }
    final note = _note.text.trim();
    final date = _date ?? dateOnly(ref.read(clockProvider)().toLocal());
    final old = _existing;
    return ScheduledWorkout(
      id: old?.id ?? widget.scheduledId ?? newId(),
      plannedDate: dayKey(date),
      title: title,
      note: note.isEmpty ? null : note,
      items: items,
      skippedAt: old?.skippedAt,
      source: old?.source,
      importBatchId: old?.importBatchId,
    );
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final w = _build(l);
    if (w == null) {
      setState(() {});
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scheduledWorkoutRepositoryProvider).upsert(w);
      if (!mounted) return;
      _saved = true;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(Routes.home);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(l.schedSaveError)));
    }
  }

  /// 넓은 웹 옆 칸: 날짜·제목·메모, 요약.
  Widget _wideSide(AppLocalizations l, ThemeData theme) {
    var sets = 0;
    var volume = 0.0;
    var hasVolume = false;
    for (final it in _items) {
      final unit = ref.read(exerciseUnitProvider(it.exerciseId));
      for (final st in it.sets) {
        sets++;
        final w = double.tryParse(st.weight.text.trim().replaceAll(',', '.'));
        final r = int.tryParse(st.reps.text.trim());
        if (w != null && r != null && !st.warmup) {
          volume += Units.fromDisplay(w, unit) * r;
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
    final date = _date;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              key: const Key('sched-error'),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        WebSidePanel(
          title: l.webFormInfoTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                key: const Key('sched-date'),
                onPressed: _pickDate,
                icon: const Icon(Icons.event),
                label: Text('${l.schedFieldDate}  ${date == null ? '' : dayKey(date)}'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('sched-title'),
                controller: _title,
                onChanged: (_) => setState(() {}),
                maxLength: 100,
                decoration: InputDecoration(labelText: l.schedFieldTitle, border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 4),
              TextField(
                key: const Key('sched-note'),
                controller: _note,
                onChanged: (_) => setState(() {}),
                maxLength: 1000,
                maxLines: null,
                decoration: InputDecoration(labelText: l.schedFieldNote, border: const OutlineInputBorder()),
              ),
            ],
          ),
        ),
        WebSidePanel(
          title: l.webFormSumTitle,
          child: Column(
            key: const Key('sched-summary'),
            children: [
              stat(l.webFormSumExercises, '${_items.length}'),
              stat(l.webFormSumSets, '$sets'),
              stat(l.webFormSumVolume, hasVolume ? '${volume.round()} kg' : '-'),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final names =
        ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final date = _date;
    final wide = useWideWeb(context, ref);

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!_isNew && _existing == null) {
      body = Center(child: Text(l.schedActionError));
    } else {
      String nameOf(_ItemDraft it) => names[it.exerciseId] == null
          ? it.exerciseId
          : exerciseDisplayName(context, names[it.exerciseId]!);
      // 넓은 웹: 내용을 가운데 ~1000dp 폭으로 모은다(스크롤바는 창 가장자리에 둔다).
      final side = wide
          ? ((MediaQuery.sizeOf(context).width - _kWideMaxWidth) / 2).clamp(16.0, double.infinity)
          : 16.0;
      final dateButton = OutlinedButton.icon(
        key: const Key('sched-date'),
        onPressed: _pickDate,
        icon: const Icon(Icons.event),
        label: Text(
          '${l.schedFieldDate}  ${date == null ? '' : dayKey(date)}',
        ),
      );
      final titleField = TextField(
        key: const Key('sched-title'),
        controller: _title,
        onChanged: (_) => setState(() {}),
        maxLength: 100,
        decoration: InputDecoration(
          labelText: l.schedFieldTitle,
          border: const OutlineInputBorder(),
        ),
      );
      final noteField = TextField(
        key: const Key('sched-note'),
        controller: _note,
        onChanged: (_) => setState(() {}),
        maxLength: 1000,
        maxLines: null,
        decoration: InputDecoration(
          labelText: l.schedFieldNote,
          border: const OutlineInputBorder(),
        ),
      );
      body = ReorderableListView(
        padding: wide
            ? const EdgeInsets.symmetric(horizontal: 4)
            : EdgeInsets.symmetric(horizontal: side, vertical: 16),
        buildDefaultDragHandles: false,
        onReorderStart: (_) => reorderHaptic(),
        onReorderItem: _reorderItems,
        proxyDecorator: reorderProxy(
          compact: (i) => Padding(
            padding: const EdgeInsets.all(16),
            child: Text(nameOf(_items[i]), style: theme.textTheme.titleMedium),
          ),
        ),
        header: wide
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  dateButton,
                  const SizedBox(height: 12),
                  titleField,
                  const SizedBox(height: 4),
                  noteField,
                  const SizedBox(height: 8),
                ],
              ),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              key: const Key('sched-add-exercise'),
              onPressed: _items.length >= kScheduledMaxItems
                  ? null
                  : _addExercise,
              icon: const Icon(Icons.add),
              label: Text(l.schedAddExercise),
            ),
          ],
        ),
        children: [
          for (var i = 0; i < _items.length; i++)
            _ItemCard(
              key: _items[i].uid,
              index: i,
              item: _items[i],
              name: nameOf(_items[i]),
              unit: ref.watch(exerciseUnitProvider(_items[i].exerciseId)),
              onRemove: () => _removeItem(i),
              onAddSet: () => _addSet(_items[i]),
              onOpenSet: (j) => _openSet(_items[i], j, nameOf(_items[i]), ref.read(exerciseUnitProvider(_items[i].exerciseId))),
              onReorderSets: (o, n) => _reorderSets(_items[i], o, n),
              onChanged: () => setState(() {}),
              wide: wide,
              onDuplicate: (j) => _duplicateSet(_items[i], j),
              onRemoveSet: (j) => _removeSet(_items[i], j),
            ),
        ],
      );
    }

    final editable = !_loading && (_isNew || _existing != null);
    if (wide) {
      final title = _isNew ? l.schedEditNewTitle : l.schedEditEditTitle;
      final canSave = editable && !_saving;
      return UnsavedGuard(
        dirty: _dirty,
        child: WebFormFrame(
          title: title,
          mainScrolls: false,
          main: body,
          side: editable ? _wideSide(l, theme) : null,
          actions: [
            if (editable)
              Tooltip(
                message: l.webFormSaveTooltip,
                child: FilledButton(
                  key: const Key('sched-save'),
                  onPressed: canSave ? _save : null,
                  child: Text(l.schedSave),
                ),
              ),
          ],
          onSubmit: canSave ? _save : null,
        ),
      );
    }
    return UnsavedGuard(
      dirty: _dirty,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? l.schedEditNewTitle : l.schedEditEditTitle),
        ),
        body: body,
        bottomNavigationBar: editable
            ? BottomActionBar(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _error!,
                          key: const Key('sched-error'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    FilledButton(
                      key: const Key('sched-save'),
                      onPressed: _saving ? null : _save,
                      child: Text(l.schedSave),
                    ),
                  ],
                ),
              )
            : null,
      ),
    );
  }
}

/// 초 → "2:30".
String _restText(int sec) => '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.index,
    required this.item,
    required this.name,
    required this.unit,
    required this.onRemove,
    required this.onReorderSets,
    required this.onAddSet,
    required this.onOpenSet,
    required this.onChanged,
    this.wide = false,
    required this.onDuplicate,
    required this.onRemoveSet,
  });
  final bool wide;
  final void Function(int) onDuplicate, onRemoveSet;
  final int index;
  final _ItemDraft item;
  final String name;
  final WeightUnit unit;
  final VoidCallback onRemove, onAddSet, onChanged;
  final void Function(int, int) onReorderSets;
  final void Function(int) onOpenSet;

  /// 휴식(초) 입력 시트. 비우면 휴식 없음.
  Future<void> _editRest(BuildContext context) async {
    final r = await showFormSheet<String>(context, builder: (_) => _RestSheet(itemId: item.id, initial: item.rest.text));
    if (r != null) {
      item.rest.text = r;
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final unitName = unit == WeightUnit.KG ? 'kg' : 'lb';
    final id = item.id;
    final rest = int.tryParse(item.rest.text.trim());
    final ords = setOrdinals([for (final d in item.sets) d.warmup]);

    String repsText(_SetDraft d) {
      final r = d.reps.text.trim(), m = d.repsMax.text.trim();
      return m.isEmpty || r.isEmpty ? r : '$r~$m';
    }

    // 복사 힌트: 마지막 본 세트의 "80 × 8–10".
    final src = item.sets.where((d) => !d.warmup).lastOrNull ?? item.sets.lastOrNull;
    String? hint;
    if (src != null && (src.weight.text.trim().isNotEmpty || src.reps.text.trim().isNotEmpty)) {
      hint = l.setTableCopyHint('${src.weight.text.trim().isEmpty ? '–' : src.weight.text.trim()} × ${repsText(src).isEmpty ? '–' : repsText(src)}');
    }

    return Card(
      key: Key('sched-item-$id'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    key: Key('sched-handle-$id'),
                    padding: const EdgeInsets.only(right: 8, top: 8, bottom: 8),
                    child: const Icon(Icons.drag_handle),
                  ),
                ),
                Expanded(child: Text(name, style: theme.textTheme.titleMedium)),
                ActionChip(
                  key: Key('sched-rest-$id'),
                  label: Text(rest == null ? l.schedRestChipEmpty : l.schedRestChip(_restText(rest))),
                  onPressed: () => _editRest(context),
                ),
                RowMenu<String>(
                  key: Key('sched-menu-$id'),
                  onSelected: (_) => onRemove(),
                  items: [
                    RowMenuItem(
                      key: Key('sched-remove-$id'),
                      value: 'delete',
                      label: l.schedRemoveExercise,
                      destructive: true,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            SetTable(
              listKey: Key('sched-sets-$id'),
              setHeader: l.setTableSet,
              weightHeader: unitName,
              repsHeader: l.setTableReps,
              lastHeader: l.schedFieldRir,
              rows: [
                for (var j = 0; j < item.sets.length; j++)
                  SetTableRowData(
                    id: item.sets[j],
                    label: item.sets[j].warmup ? 'W${ords[j]}' : '${ords[j]}',
                    warmup: item.sets[j].warmup,
                    weight: item.sets[j].weight.text.trim(),
                    reps: repsText(item.sets[j]),
                    last: item.sets[j].rir.text.trim(),
                    selected: identical(item.selected, item.sets[j]),
                    rowKey: Key('sched-set-row-$id-${item.sets[j].id}'),
                    handleKey: Key('sched-set-handle-$id-${item.sets[j].id}'),
                  ),
              ],
              onRowTap: onOpenSet,
              inline: wide
                  ? SetTableInline(
                      entries: item.sets,
                      unit: unit,
                      keyPrefix: 'sched',
                      onChanged: (_) => onChanged(),
                      onDuplicate: onDuplicate,
                      onDetails: onOpenSet,
                      onDelete: onRemoveSet,
                      canDelete: (_) => item.sets.length > 1,
                      canDuplicate: item.sets.length < kScheduledMaxSets,
                    )
                  : null,
              onReorder: onReorderSets,
              addLabel: l.schedAddSet,
              addHint: hint,
              addKey: Key('sched-add-set-$id'),
              onAdd: item.sets.length >= kScheduledMaxSets ? null : onAddSet,
            ),
          ],
        ),
      ),
    );
  }
}

/// 휴식(초) 입력 시트. 컨트롤러는 시트가 닫히는 애니메이션이 끝난 뒤 정리된다.
class _RestSheet extends StatefulWidget {
  const _RestSheet({required this.itemId, required this.initial});
  final int itemId;
  final String initial;

  @override
  State<_RestSheet> createState() => _RestSheetState();
}

class _RestSheetState extends State<_RestSheet> {
  late final _c = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<String>(
      title: l.schedRestLabel,
      submitLabel: l.commonSave,
      onSubmit: () async {
        final t = _c.text.trim();
        final v = int.tryParse(t);
        if (t.isNotEmpty && (v == null || v > kScheduledMaxRestSec)) {
          setState(() => _error = l.schedErrNumber);
          return null;
        }
        return t;
      },
      children: [
        TextField(
          key: Key('sched-rest-field-${widget.itemId}'),
          controller: _c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(border: const OutlineInputBorder(), errorText: _error),
        ),
      ],
    );
  }
}
