// 넓은 웹 화면의 프로그램 편집기: 날 목록 | 종목 표(칸에서 바로 고침) | 규칙 패널 세 칸.
// 정의 Map을 바로 고치고 [onChanged]로 알린다(모바일 편집기와 같은 모델).
// 단축키: Tab 다음 칸(기본 포커스 이동), Ctrl+S 저장, Ctrl+D 세트 줄 복제, Alt+↑/↓ 세트 줄 이동.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'editor_common.dart';
import 'editor_fields.dart';
import 'editor_labels.dart';
import 'editor_sheets.dart';
import 'program_definition.dart';

class WideProgramEditor extends ConsumerStatefulWidget {
  const WideProgramEditor({
    super.key,
    required this.def,
    required this.names,
    required this.errors,
    required this.onChanged,
    required this.onSave,
    required this.leftTop,
    required this.rightPanel,
    this.top,
  });

  final ProgramDef def;
  final LiftNames names;
  final EditorErrors errors;
  final VoidCallback onChanged;

  /// Ctrl+S.
  final VoidCallback onSave;

  /// 첫 칸 위쪽(이름·설명 입력).
  final Widget leftTop;

  /// 셋째 칸(기본 값·규칙 패널).
  final Widget rightPanel;

  /// 세 칸 위에 한 줄로 놓는 안내·에러.
  final Widget? top;

  @override
  ConsumerState<WideProgramEditor> createState() => _WideProgramEditorState();
}

class _WideProgramEditorState extends ConsumerState<WideProgramEditor> {
  int _day = 0;

  /// 마지막으로 포커스가 있던 세트 줄(종목 순번, 세트 순번). 단축키가 이 줄에 적용된다.
  ({int ex, int set})? _row;

  ProgramDef get def => widget.def;

  int get _d => _day.clamp(0, def.days.length - 1);

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  // ---------------------------------------------------------------- 단축키 동작

  void _duplicateRow() {
    final r = _row;
    if (r == null || r.ex >= def.exercises(_d).length) return;
    final sets = def.sets(_d, r.ex);
    if (r.set >= sets.length) return;
    sets.insert(r.set + 1, deepCopy(sets[r.set] as Json));
    _row = (ex: r.ex, set: r.set + 1);
    _changed();
  }

  void _moveRow(int delta) {
    final r = _row;
    if (r == null || r.ex >= def.exercises(_d).length) return;
    final sets = def.sets(_d, r.ex);
    final to = r.set + delta;
    if (r.set >= sets.length || to < 0 || to >= sets.length) return;
    sets.insert(to, sets.removeAt(r.set));
    _row = (ex: r.ex, set: to);
    _changed();
  }

  // ---------------------------------------------------------------- 편집 동작

  Future<String?> _pickExercise() async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return null;
    try {
      final e = await ref.read(exerciseRepositoryProvider).byId(id);
      if (e != null) widget.names.put(id, e.nameKo);
      _lastKeyName = e == null ? null : keyNameOf(e);
    } catch (_) {
      _lastKeyName = null;
    }
    return id;
  }

  String? _lastKeyName;

  Future<void> _addExercise() async {
    final id = await _pickExercise();
    if (id == null) return;
    def.addExercise(_d, exerciseId: id, nameForKey: _lastKeyName);
    _changed();
  }

  Future<void> _swap(int j) async {
    final id = await _pickExercise();
    if (id == null) return;
    final key = def.exercise(_d, j)['lift'] as String;
    final lift = (def.lifts[key] ??= <String, dynamic>{}) as Json;
    lift['exercise'] = {'id': id};
    _changed();
  }

  Future<void> _exerciseSettings(int j) async {
    final r = await showExerciseSheet(context, exercise: def.exercise(_d, j), liftLabels: widget.names.labels(def));
    if (r == null) return;
    final ex = r.exercise;
    if (r.newKey) {
      final old = def.exercise(_d, j)['lift'] as String;
      final key = def.newLiftKey(old);
      def.lifts[key] = deepCopy(def.lifts[old] ?? <String, dynamic>{});
      ex['lift'] = key;
    }
    def.exercises(_d)[j] = ex;
    _changed();
  }

  void _removeExercise(int j) {
    final l = AppLocalizations.of(context);
    final removed = def.exercises(_d).removeAt(j);
    final d = _d;
    _changed();
    showUndoSnack(
      ScaffoldMessenger.of(context),
      l,
      message: l.edExerciseDeleted,
      onUndo: () async {
        def.exercises(d).insert(j.clamp(0, def.exercises(d).length), removed);
        if (mounted) _changed();
      },
    );
  }

  WeightUnit _unit(int j) => liftUnitOf(context, def, def.exercise(_d, j)['lift'] as String? ?? '');

  Future<void> _addSet(int j) async {
    final sets = def.sets(_d, j);
    final base = sets.isEmpty ? ProgramDef.defaultSet() : (deepCopy(sets.last as Json)..remove('weekly'));
    final r = await showSetSheet(context, set: base, isNew: true, unit: _unit(j));
    if (r == null) return;
    sets.add(r);
    _changed();
  }

  Future<void> _editSet(int j, int k) async {
    final sets = def.sets(_d, j);
    final r = await showSetSheet(context, set: sets[k] as Json, isNew: false, unit: _unit(j));
    if (r == null) return;
    sets[k] = r;
    _changed();
  }

  void _removeSet(int j, int k) {
    final l = AppLocalizations.of(context);
    final sets = def.sets(_d, j);
    final removed = sets.removeAt(k);
    _changed();
    showUndoSnack(
      ScaffoldMessenger.of(context),
      l,
      message: l.edSetDeleted,
      onUndo: () async {
        sets.insert(k.clamp(0, sets.length), removed);
        if (mounted) _changed();
      },
    );
  }

  void _addDay() {
    def.addDay('${def.days.length + 1}일차');
    _day = def.days.length - 1;
    _changed();
  }

  void _removeDay(int i) {
    final l = AppLocalizations.of(context);
    final removed = def.days.removeAt(i);
    if (_day >= def.days.length) _day = def.days.length - 1;
    _changed();
    showUndoSnack(
      ScaffoldMessenger.of(context),
      l,
      message: l.edDayDeleted,
      onUndo: () async {
        def.days.insert(i.clamp(0, def.days.length), removed);
        if (mounted) _changed();
      },
    );
  }

  // ---------------------------------------------------------------- 화면

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = AppLocalizations.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): widget.onSave,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): widget.onSave,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): _duplicateRow,
        const SingleActivator(LogicalKeyboardKey.keyD, meta: true): _duplicateRow,
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () => _moveRow(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () => _moveRow(1),
      },
      child: Focus(
        autofocus: false,
        child: Column(
          key: const Key('wide-editor'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.top != null) widget.top!,
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 220, child: _dayColumn(context, l, c)),
                  const SizedBox(width: 20),
                  Expanded(child: _exerciseColumn(context, l, c)),
                  const SizedBox(width: 20),
                  SizedBox(width: 280, child: widget.rightPanel),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(l.webEdShortcuts, key: const Key('wide-editor-hint'), style: TextStyle(fontSize: 12, color: c.fg2)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayColumn(BuildContext context, AppLocalizations l, AppColors c) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        widget.leftTop,
        const SizedBox(height: 16),
        Text(l.webEdDays, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (var i = 0; i < def.days.length; i++) _dayTile(context, l, c, i),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('editor-add-day'),
            onPressed: def.days.length >= 14 ? null : _addDay,
            icon: const Icon(Icons.add),
            label: Text(l.edAddDay),
          ),
        ),
      ],
    );
  }

  Widget _dayTile(BuildContext context, AppLocalizations l, AppColors c, int i) {
    final day = def.day(i);
    final wd = day['weekday'] as String?;
    final errs = widget.errors.under('/days/$i');
    final selected = i == _d;
    return Card(
      key: ObjectKey(day),
      margin: const EdgeInsets.symmetric(vertical: 3),
      color: selected ? c.accentSoft : null,
      child: InkWell(
        key: Key('day-card-$i'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => setState(() {
          _day = i;
          _row = null;
        }),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 0, 4),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${day['name'] ?? ''}', style: Theme.of(context).textTheme.titleSmall),
                      Text(
                        [if (wd != null) editorWeekdayName(l, wd), l.edDayLine(def.exercises(i).length)].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.fg2),
                      ),
                      if (errs.isNotEmpty) Text(errs.join('\n'), style: TextStyle(fontSize: 12, color: c.fail)),
                    ],
                  ),
                ),
              ),
              RowMenu<String>(
                key: Key('day-menu-$i'),
                items: [
                  RowMenuItem(
                    value: 'delete',
                    label: l.edDayDelete,
                    destructive: true,
                    enabled: def.days.length > 1,
                    key: Key('day-delete-$i'),
                  ),
                ],
                onSelected: (_) => _removeDay(i),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _exerciseColumn(BuildContext context, AppLocalizations l, AppColors c) {
    final theme = Theme.of(context);
    final d = _d;
    final day = def.day(d);
    final exs = def.exercises(d);
    final prefix = '/days/$d';
    final dayErrs = [...widget.errors.at('$prefix/name'), ...widget.errors.at('$prefix/weekday'), ...widget.errors.at('$prefix/exercises')];
    return ListView(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: MapTextField(
                key: ValueKey('wide-day-name-$d'),
                map: day,
                field: 'name',
                label: l.edDayName,
                maxLength: 40,
                errorText: widget.errors.textAt('$prefix/name'),
                onChanged: _changed,
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 180,
              child: MapDropdown(
                key: ValueKey('wide-day-weekday-$d'),
                map: day,
                field: 'weekday',
                label: l.edWeekday,
                options: {for (final w in kWeekdays) w: editorWeekdayName(l, w)},
                noneLabel: l.edWeekdayNone,
                errorText: widget.errors.textAt('$prefix/weekday'),
                onChanged: _changed,
              ),
            ),
          ],
        ),
        if (dayErrs.isNotEmpty && exs.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(dayErrs.join('\n'), style: TextStyle(color: c.fail))),
        const SizedBox(height: 8),
        Text(l.webEdExercises, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _headerRow(l, c),
        const Divider(height: 1),
        if (exs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(l.edNoExercises, style: TextStyle(color: c.fg2))),
          ),
        for (var j = 0; j < exs.length; j++) ..._exerciseRows(context, l, c, j),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const Key('day-add-exercise'),
            onPressed: _addExercise,
            icon: const Icon(Icons.add),
            label: Text(l.edAddExercise),
          ),
        ),
      ],
    );
  }

  static const _wName = 140.0, _wNum = 64.0, _wMenu = 40.0;

  Widget _headerRow(AppLocalizations l, AppColors c) {
    TextStyle st() => TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(width: _wName, child: Text(l.webEdColExercise, style: st())),
          SizedBox(width: _wNum, child: Text(l.webEdColSets, style: st())),
          const SizedBox(width: 8),
          SizedBox(width: _wNum, child: Text(l.webEdColReps, style: st())),
          const SizedBox(width: 12),
          Expanded(child: Text(l.webEdColLoad, style: st())),
          const SizedBox(width: _wMenu),
        ],
      ),
    );
  }

  List<Widget> _exerciseRows(BuildContext context, AppLocalizations l, AppColors c, int j) {
    final d = _d;
    final ex = def.exercise(d, j);
    final key = ex['lift'] as String? ?? '';
    final sets = def.sets(d, j);
    final prefix = '/days/$d/exercises/$j';
    final own = [
      ...widget.errors.at(prefix),
      ...widget.errors.at('$prefix/lift'),
      ...widget.errors.at('$prefix/sets'),
      ...widget.errors.at('$prefix/superset'),
      ...widget.errors.at('$prefix/restSec'),
    ];
    final tags = [
      if (ex['accessory'] == true) l.edAccessory,
      if (ex['superset'] is String) '슈퍼세트 ${ex['superset']}',
    ];
    final unit = liftUnitOf(context, def, key);
    return [
      for (var k = 0; k < sets.length; k++)
        Focus(
          key: ObjectKey(sets[k]),
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (f) {
            if (f) _row = (ex: j, set: k);
          },
          child: Container(
            key: Key('wide-row-$j-$k'),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: _wName,
                      child: k == 0
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.names.labelFor(def, key),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                if (tags.isNotEmpty) Text(tags.join(' · '), style: TextStyle(fontSize: 12, color: c.fg2)),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                    SizedBox(
                      width: _wNum,
                      child: MapNumField(
                        key: Key('wide-count-$j-$k'),
                        map: sets[k] as Json,
                        field: 'count',
                        label: '',
                        integer: true,
                        errorText: null,
                        onChanged: _changed,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: _wNum,
                      child: MapNumField(
                        key: Key('wide-reps-$j-$k'),
                        map: sets[k] as Json,
                        field: 'reps',
                        label: '',
                        integer: true,
                        onChanged: _changed,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        key: Key('wide-load-$j-$k'),
                        onTap: () => _editSet(j, k),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            _loadSummary(l, sets[k] as Json, unit),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.fg2),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: _wMenu,
                      child: RowMenu<String>(
                        key: Key('wide-menu-$j-$k'),
                        items: [
                          RowMenuItem(value: 'dup', label: l.edSetDuplicate, key: Key('set-dup-$j-$k')),
                          RowMenuItem(value: 'del', label: l.edSetDelete, destructive: true, key: Key('set-del-$j-$k')),
                          if (k == 0) ...[
                            RowMenuItem(value: 'settings', label: l.edExerciseSettings, key: Key('ex-settings-$j')),
                            RowMenuItem(value: 'swap', label: l.edExerciseSwap, key: Key('ex-swap-$j')),
                            RowMenuItem(value: 'delete', label: l.edExerciseDelete, destructive: true, key: Key('ex-delete-$j')),
                          ],
                        ],
                        onSelected: (v) {
                          switch (v) {
                            case 'dup':
                              sets.insert(k + 1, deepCopy(sets[k] as Json));
                              _changed();
                            case 'del':
                              _removeSet(j, k);
                            case 'settings':
                              _exerciseSettings(j);
                            case 'swap':
                              _swap(j);
                            default:
                              _removeExercise(j);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                if (k == 0 && own.isNotEmpty) Text(own.join('\n'), style: TextStyle(color: c.fail, fontSize: 12)),
                ...[
                  for (final e in widget.errors.under('$prefix/sets/$k')) Text(e, style: TextStyle(color: c.fail, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: Key('ex-add-set-$j'),
          onPressed: () => _addSet(j),
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.edAddSet),
        ),
      ),
    ];
  }

  /// 부하 칸 요약: 세트 요약에서 "개수×횟수"를 뺀 나머지.
  String _loadSummary(AppLocalizations l, Json set, WeightUnit unit) {
    final all = setSummary(l, set, unit).split(' · ');
    return all.length <= 1 ? '-' : all.skip(1).join(' · ');
  }
}
