// 웹 기록 '표' 보기: 세트 한 줄씩, 기간·종목·프로그램 거르기, 열 머리로 정렬, 가상 스크롤, CSV 내려받기.
// 데이터는 앱의 로컬 DB(drift, 웹에서는 동기화된 사본)의 끝난 세션·세트에서 읽는다.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_dto.dart' show GymLocation;
import '../../../core/api/dto.dart';
import '../../../core/clock.dart';
import '../../../core/routes.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../export/export_saver.dart';
import '../../session/session_controller.dart' show deleteSetWithUndo, exerciseMapProvider;
import '../../locations/locations_logic.dart' show locationsProvider;
import 'web_table_logic.dart';

/// 끝난 모든 세션(로컬 DB).
final webTableSessionsProvider = StreamProvider.autoDispose<List<Session>>((ref) => ref.watch(sessionRepositoryProvider).watchFinishedSessions());

/// 프로그램 인스턴스 id -> 이름. 서버에서 못 읽으면(오프라인) 빈 맵: 이름 대신 '프로그램'으로 보인다.
final webTableInstanceNamesProvider = FutureProvider.autoDispose<Map<String, String>>((ref) async {
  try {
    final list = await ref.watch(programRepositoryProvider).listInstances();
    return {for (final i in list) i.id: i.name};
  } catch (_) {
    return const {};
  }
});

/// 전체 세트 행(PR·e1RM 포함). 영어 로케일이면 영문 종목 이름.
final webTableRowsProvider = Provider.autoDispose.family<AsyncValue<List<TableSetRow>>, bool>((ref, en) {
  final sessions = ref.watch(webTableSessionsProvider);
  final exercises = ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
  final formula = ref.watch(settingsProvider.select((s) => s.e1rmFormula));
  final locations = ref.watch(locationsProvider).value ?? const <GymLocation>[];
  return sessions.whenData(
    (list) => buildTableRows(
      list,
      formula: formula,
      exerciseName: (id) {
        final e = exercises[id];
        if (e == null) return '…';
        return en && (e.nameEn?.isNotEmpty ?? false) ? e.nameEn! : e.nameKo;
      },
      exerciseType: (id) => exercises[id]?.type ?? ExerciseType.BARBELL,
      locationText: (s) {
        final id = s.locationId;
        if (id == null) return '';
        final name = locations.where((e) => e.id == id).firstOrNull?.name;
        if (name != null && !s.locationDeleted) return name;
        // 장소 목록을 못 읽었으면(오프라인·캐시 없음) 지워졌는지 모른다.
        if (locations.isEmpty && !s.locationDeleted) return s.locationName ?? '';
        final n = s.locationName ?? '';
        if (n.isEmpty) return en ? 'Deleted place' : '삭제된 장소';
        return en ? '$n (deleted)' : '$n(삭제됨)';
      },
    ),
  );
});

const _widths = <TableColumn, double>{
  TableColumn.date: 128,
  TableColumn.session: 210,
  TableColumn.location: 140,
  TableColumn.exercise: 180,
  TableColumn.machine: 150,
  TableColumn.setNo: 64,
  TableColumn.weight: 100,
  TableColumn.reps: 72,
  TableColumn.effort: 120,
  TableColumn.e1rm: 90,
  TableColumn.pr: 64,
  TableColumn.note: 220,
};
const _rightCols = {TableColumn.setNo, TableColumn.weight, TableColumn.reps, TableColumn.e1rm};
const _rowHeight = 40.0;
const _actionW = 44.0;

class WebHistoryTable extends ConsumerStatefulWidget {
  const WebHistoryTable({super.key});

  @override
  ConsumerState<WebHistoryTable> createState() => _WebHistoryTableState();
}

class _WebHistoryTableState extends ConsumerState<WebHistoryTable> {
  TableFilter _filter = const TableFilter();
  TableColumn _sortCol = TableColumn.date;
  bool _asc = false;
  bool _busy = false;
  bool _failed = false;
  bool _done = false;

  // 편집 상태. 포커스는 줄 순서가 아니라 세트 id 로 따라가서, 정렬이 바뀌어도 같은 줄에 남는다.
  final _gridFocus = FocusNode(debugLabel: 'web-table-grid');
  final _scroll = ScrollController();
  final _editCtrl = TextEditingController();
  String? _focusSetId;
  TableColumn _focusCol = TableColumn.weight;
  bool _editing = false;
  TableEditError? _error;
  List<TableSetRow> _rows = const [];
  AppLocalizations? _l;

  @override
  void dispose() {
    _gridFocus.dispose();
    _scroll.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  String _sessionLabel(AppLocalizations l, Map<String, String> names, TableSetRow r) {
    final id = r.programInstanceId;
    if (id == null) return l.webTableFree;
    final n = names[id] ?? l.webTableProgram;
    return r.planDayKey == null || r.planDayKey!.isEmpty ? n : '$n · ${r.planDayKey}';
  }

  WeightUnit _unitOf(String exerciseId) => ref.read(settingsProvider).exerciseUnits[exerciseId] ?? WeightUnit.KG;

  void _sortBy(TableColumn c) => setState(() {
    if (_sortCol == c) {
      _asc = !_asc;
    } else {
      _sortCol = c;
      // 날짜는 최신이 위, 나머지는 작은 값이 위부터.
      _asc = c != TableColumn.date && c != TableColumn.pr;
    }
  });

  // ---- 편집 ----

  int _indexOf(String? setId) => setId == null ? -1 : _rows.indexWhere((r) => r.setId == setId);

  TableSetRow? get _focusRow {
    final i = _indexOf(_focusSetId);
    return i < 0 ? null : _rows[i];
  }

  void _focusCell(String setId, TableColumn col) {
    setState(() {
      _focusSetId = setId;
      _focusCol = col;
    });
    _gridFocus.requestFocus();
    _reveal(setId);
  }

  void _reveal(String setId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = _indexOf(setId);
      if (i < 0) return;
      final top = i * _rowHeight;
      final pos = _scroll.position;
      if (top < pos.pixels) {
        _scroll.jumpTo(top);
      } else if (top + _rowHeight > pos.pixels + pos.viewportDimension) {
        _scroll.jumpTo((top + _rowHeight - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent));
      }
    });
  }

  void _startEdit(String text, {bool selectAll = true}) {
    final r = _focusRow;
    if (r == null || !isCellEditable(r, _focusCol)) return;
    _editCtrl.value = TextEditingValue(
      text: text,
      selection: selectAll ? TextSelection(baseOffset: 0, extentOffset: text.length) : TextSelection.collapsed(offset: text.length),
    );
    setState(() {
      _editing = true;
      _error = null;
    });
  }

  void _cancelEdit() {
    if (!_editing) return;
    setState(() {
      _editing = false;
      _error = null;
    });
    _gridFocus.requestFocus();
  }

  ({Session s, SessionExercise se, WorkoutSet w})? _find(String setId) {
    final list = ref.read(webTableSessionsProvider).value ?? const <Session>[];
    for (final s in list) {
      for (final se in s.exercises) {
        for (final w in se.sets) {
          if (w.id == setId) return (s: s, se: se, w: w);
        }
      }
    }
    return null;
  }

  /// 편집 중인 칸을 저장한다. 잘못된 값이면 false(편집 유지, 빨간 테두리). 바뀐 게 없으면 쓰지 않고 true.
  bool _commitEdit() {
    final id = _focusSetId;
    final r = _focusRow;
    final found = id == null ? null : _find(id);
    if (!_editing || r == null || found == null) {
      _cancelEdit();
      return true;
    }
    final res = applyCellEdit(found.w, _focusCol, _editCtrl.text, unit: _unitOf(r.exerciseId), bodyweight: r.type == ExerciseType.BODYWEIGHT);
    if (res.error != null) {
      setState(() => _error = res.error);
      return false;
    }
    setState(() {
      _editing = false;
      _error = null;
    });
    _gridFocus.requestFocus();
    final next = res.changed;
    if (next != null) _save(next);
    return true;
  }

  Future<void> _save(WorkoutSet w) async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = (_l ?? AppLocalizations.of(context)).historyEditSaveFailed;
    try {
      await ref.read(sessionRepositoryProvider).updateSet(w);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _moveRow(int delta) {
    final i = _indexOf(_focusSetId);
    if (i < 0) return;
    final j = (i + delta).clamp(0, _rows.length - 1);
    _focusCell(_rows[j].setId, _focusCol);
  }

  void _moveCol(int delta, {required bool editableOnly}) {
    final i = _indexOf(_focusSetId);
    if (i < 0) return;
    final cols = editableOnly ? editableColumns : TableColumn.values;
    var k = cols.indexOf(_focusCol);
    if (k < 0) k = delta > 0 ? -1 : cols.length;
    k += delta;
    var row = i;
    if (k >= cols.length) {
      if (row + 1 >= _rows.length) return;
      row++;
      k = 0;
    } else if (k < 0) {
      if (row == 0) return;
      row--;
      k = cols.length - 1;
    }
    _focusCell(_rows[row].setId, cols[k]);
  }

  void _openDetail(String sessionId) => context.push(Routes.sessionDetail(sessionId));

  Future<void> _deleteRow(TableSetRow r) async {
    final found = _find(r.setId);
    if (found == null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final i = _indexOf(r.setId);
    final neighbor = i < 0 ? null : (i + 1 < _rows.length ? _rows[i + 1] : (i > 0 ? _rows[i - 1] : null));
    if (_focusSetId == r.setId) setState(() => _focusSetId = neighbor?.setId);
    try {
      await deleteSetWithUndo(ref.read(sessionRepositoryProvider), messenger, l, sessionId: found.s.id, se: found.se, set: found.w);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.historyEditSaveFailed)));
    }
  }

  KeyEventResult _gridKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_editing) return KeyEventResult.ignored;
    final r = _focusRow;
    if (r == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final kb = HardwareKeyboard.instance;
    final mod = kb.isControlPressed || kb.isMetaPressed;
    final isEnter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (isEnter && mod) {
      _openDetail(r.sessionId);
    } else if (isEnter || k == LogicalKeyboardKey.f2) {
      _startEdit(editInitialText(r, _focusCol, _unitOf(r.exerciseId)));
    } else if (k == LogicalKeyboardKey.delete) {
      _deleteRow(r);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _moveRow(1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _moveRow(-1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _moveCol(1, editableOnly: false);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _moveCol(-1, editableOnly: false);
    } else if (k == LogicalKeyboardKey.tab) {
      _moveCol(kb.isShiftPressed ? -1 : 1, editableOnly: true);
    } else if (!mod &&
        !kb.isAltPressed &&
        e.character != null &&
        e.character!.length == 1 &&
        e.character!.codeUnitAt(0) >= 0x20 &&
        e.character!.codeUnitAt(0) != 0x7f) {
      if (!isCellEditable(r, _focusCol)) return KeyEventResult.ignored;
      _startEdit(e.character!, selectAll: false);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// 편집 칸 안에서: Enter 저장+아래, Tab 저장+오른쪽, Esc 취소.
  KeyEventResult _editKey(KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      _cancelEdit();
      return KeyEventResult.handled;
    }
    final isEnter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (isEnter || k == LogicalKeyboardKey.tab) {
      final shift = HardwareKeyboard.instance.isShiftPressed;
      if (_commitEdit()) {
        if (isEnter) {
          _moveRow(1);
        } else {
          _moveCol(shift ? -1 : 1, editableOnly: true);
        }
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 편집 칸이 포커스를 잃으면(다른 곳을 누름) 맞는 값이면 저장하고 아니면 버린다.
  void _editBlur() {
    if (!_editing) return;
    if (!_commitEdit()) _cancelEdit();
  }

  String _errorText(AppLocalizations l, TableEditError e) => switch (e) {
    TableEditError.weight => l.webTableEditInvalidWeight,
    TableEditError.reps => l.webTableEditInvalidReps,
    TableEditError.rpe => l.webTableEditInvalidRpe,
    TableEditError.rir => l.webTableEditInvalidRir,
  };

  String _header(AppLocalizations l, TableColumn c) => switch (c) {
    TableColumn.date => l.webTableColDate,
    TableColumn.session => l.webTableColSession,
    TableColumn.location => l.webTableColLocation,
    TableColumn.exercise => l.webTableColExercise,
    TableColumn.machine => l.webTableColMachine,
    TableColumn.setNo => l.webTableColSet,
    TableColumn.weight => l.webTableColWeight,
    TableColumn.reps => l.webTableColReps,
    TableColumn.effort => l.webTableColEffort,
    TableColumn.e1rm => l.webTableColE1rm,
    TableColumn.pr => l.webTableColPr,
    TableColumn.note => l.webTableColNote,
  };

  String _periodLabel(AppLocalizations l, TablePeriod p) => switch (p) {
    TablePeriod.m1 => l.webTablePeriod1m,
    TablePeriod.m3 => l.webTablePeriod3m,
    TablePeriod.m6 => l.webTablePeriod6m,
    TablePeriod.y1 => l.webTablePeriod1y,
    TablePeriod.all => l.webTablePeriodAll,
  };

  Future<void> _download(AppLocalizations l, List<TableSetRow> rows, Map<String, String> names) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
      _done = false;
    });
    try {
      final csv = buildTableCsv(
        rows,
        headers: [
          l.webTableColDate,
          l.webTableColSession,
          l.webTableColLocation,
          l.webTableColExercise,
          l.webTableColMachine,
          l.webTableColSet,
          l.webTableColWeight,
          l.webTableCsvUnit,
          l.webTableColReps,
          l.sessionRpe,
          l.sessionRir,
          l.webTableColE1rm,
          l.webTableColPr,
          l.webTableColNote,
        ],
        sessionLabel: (r) => _sessionLabel(l, names, r),
        unitOf: _unitOf,
        prLabel: 'PR',
        warmupLabel: l.sessionWarmupShort,
      );
      final d = ref.read(clockProvider)().toLocal();
      final ymd = '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
      await ref.read(exportSaverProvider).save(fileName: 'fitlog-history-$ymd.csv', content: csv, mimeType: 'text/csv;charset=utf-8');
      if (mounted) setState(() => _done = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    _l = l;
    final c = AppColors.of(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    final async = ref.watch(webTableRowsProvider(en));
    final names = ref.watch(webTableInstanceNamesProvider).value ?? const <String, String>{};
    // 설정(단위)이 바뀌면 다시 그린다.
    ref.watch(settingsProvider.select((s) => s.exerciseUnits));

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Text(l.webTableLoadFailed, style: TextStyle(color: c.fail)),
      ),
      data: (all) {
        final now = ref.read(clockProvider)().toLocal();
        final today = DateTime(now.year, now.month, now.day);
        // 종목·프로그램 선택지는 전체 기록에서(기간 때문에 선택지가 사라지지 않게).
        final exOptions = <String, String>{};
        final progOptions = <String>{};
        final locOptions = <String, String>{};
        var hasFree = false;
        var hasNoLoc = false;
        for (final r in all) {
          exOptions[r.exerciseId] = r.exerciseName;
          if (r.locationId == null) {
            hasNoLoc = true;
          } else {
            locOptions[r.locationId!] = r.locationText;
          }
          if (r.programInstanceId == null) {
            hasFree = true;
          } else {
            progOptions.add(r.programInstanceId!);
          }
        }
        final exSorted = exOptions.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
        final filtered = filterRows(all, _filter, today);
        final rows = sortRows(filtered, _sortCol, ascending: _asc, sessionLabel: (r) => _sessionLabel(l, names, r));
        _rows = rows;
        final totalW = _widths.values.fold(0.0, (a, b) => a + b) + _actionW;

        return Column(
          key: const Key('web-table'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<TablePeriod>(
                  key: const Key('web-table-period'),
                  showSelectedIcon: false,
                  segments: [for (final p in TablePeriod.values) ButtonSegment(value: p, label: Text(_periodLabel(l, p)))],
                  selected: {_filter.period},
                  onSelectionChanged: (s) => setState(() => _filter = _filter.copyWith(period: s.first)),
                ),
                _FilterMenu(
                  key: const Key('web-table-exercise'),
                  label: l.webTableFilterExercise,
                  allLabel: l.webTableAll,
                  value: _filter.exerciseId,
                  options: [for (final e in exSorted) (e.key, e.value)],
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(exerciseId: v)),
                ),
                _FilterMenu(
                  key: const Key('web-table-program'),
                  label: l.webTableFilterProgram,
                  allLabel: l.webTableAll,
                  value: _filter.programKey,
                  options: [if (hasFree) (freeProgramKey, l.webTableFree), for (final id in progOptions) (id, names[id] ?? l.webTableProgram)],
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(programKey: v)),
                ),
                _FilterMenu(
                  key: const Key('web-table-location'),
                  label: l.webTableFilterLocation,
                  allLabel: l.webTableAll,
                  value: _filter.locationKey,
                  options: [if (hasNoLoc) (noLocationKey, l.histLocFilterNone), for (final e in locOptions.entries) (e.key, e.value)],
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(locationKey: v)),
                ),
                Text(
                  l.webTableCount(rows.length),
                  key: const Key('web-table-count'),
                  style: TextStyle(color: c.fg2),
                ),
                FilledButton.icon(
                  key: const Key('web-table-csv'),
                  onPressed: rows.isEmpty || _busy ? null : () => _download(l, rows, names),
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download, size: 18),
                  label: Text(l.webTableCsv),
                ),
                if (_done) Text(l.webTableCsvDone, style: TextStyle(color: c.fg2)),
                if (_failed) Text(l.exportFailed, style: TextStyle(color: c.fail)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l.webTableEditHint,
              key: const Key('web-table-hint'),
              style: TextStyle(color: c.fg2, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth > totalW ? box.maxWidth : totalW;
                  return Scrollbar(
                    thumbVisibility: false,
                    notificationPredicate: (n) => n.depth == 1,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: w,
                        child: Column(
                          children: [
                            _HeaderRow(l: l, sortCol: _sortCol, ascending: _asc, onSort: _sortBy, title: (col) => _header(l, col)),
                            Divider(height: 1, color: c.line),
                            Expanded(
                              child: rows.isEmpty
                                  ? Center(
                                      child: Text(
                                        l.webTableEmpty,
                                        key: const Key('web-table-empty'),
                                        style: TextStyle(color: c.fg2),
                                      ),
                                    )
                                  : Focus(
                                      focusNode: _gridFocus,
                                      onKeyEvent: _gridKey,
                                      child: ListView.builder(
                                        key: const Key('web-table-list'),
                                        controller: _scroll,
                                        itemExtent: _rowHeight,
                                        itemCount: rows.length,
                                        itemBuilder: (_, i) {
                                          final r = rows[i];
                                          final focused = r.setId == _focusSetId;
                                          return _DataRow(
                                            key: ValueKey(r.setId),
                                            index: i,
                                            row: r,
                                            l: l,
                                            label: _sessionLabel(l, names, r),
                                            unit: _unitOf(r.exerciseId),
                                            focusedCol: focused ? _focusCol : null,
                                            editing: focused && _editing,
                                            editCtrl: _editCtrl,
                                            error: focused && _editing && _error != null ? _errorText(l, _error!) : null,
                                            onFocusCell: (col) => _focusCell(r.setId, col),
                                            onEdit: (col) {
                                              _focusCell(r.setId, col);
                                              _startEdit(editInitialText(r, col, _unitOf(r.exerciseId)));
                                            },
                                            onEditKey: _editKey,
                                            onEditBlur: _editBlur,
                                            onOpen: () => _openDetail(r.sessionId),
                                            onDelete: () => _deleteRow(r),
                                          );
                                        },
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FilterMenu extends StatelessWidget {
  const _FilterMenu({super.key, required this.label, required this.allLabel, required this.value, required this.options, required this.onChanged});
  final String label;
  final String allLabel;
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cur = options.any((o) => o.$1 == value) ? value : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: c.fg2, fontSize: 13)),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: DropdownButton<String?>(
            value: cur,
            isDense: true,
            isExpanded: true,
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(allLabel)),
              for (final o in options)
                DropdownMenuItem<String?>(
                  value: o.$1,
                  child: Text(o.$2, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.l, required this.sortCol, required this.ascending, required this.onSort, required this.title});
  final AppLocalizations l;
  final TableColumn sortCol;
  final bool ascending;
  final ValueChanged<TableColumn> onSort;
  final String Function(TableColumn) title;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          for (final col in TableColumn.values)
            SizedBox(
              width: _widths[col],
              child: Semantics(
                button: true,
                label: title(col),
                child: InkWell(
                  key: Key('web-table-sort-${col.name}'),
                  onTap: () => onSort(col),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: _rightCols.contains(col) ? MainAxisAlignment.end : MainAxisAlignment.start,
                      children: [
                        Flexible(
                          child: Text(
                            title(col),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sortCol == col ? c.fg : c.fg2),
                          ),
                        ),
                        if (sortCol == col) Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: c.fg),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: _actionW),
        ],
      ),
    );
  }
}

class _DataRow extends StatelessWidget {
  const _DataRow({
    super.key,
    required this.index,
    required this.row,
    required this.l,
    required this.label,
    required this.unit,
    required this.focusedCol,
    required this.editing,
    required this.editCtrl,
    required this.error,
    required this.onFocusCell,
    required this.onEdit,
    required this.onEditKey,
    required this.onEditBlur,
    required this.onOpen,
    required this.onDelete,
  });
  final int index;
  final TableSetRow row;
  final AppLocalizations l;
  final String label;
  final WeightUnit unit;

  /// 이 줄에서 포커스된 칸(없으면 null).
  final TableColumn? focusedCol;
  final bool editing;
  final TextEditingController editCtrl;
  final String? error;
  final ValueChanged<TableColumn> onFocusCell;
  final ValueChanged<TableColumn> onEdit;
  final KeyEventResult Function(KeyEvent) onEditKey;
  final VoidCallback onEditBlur;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final r = row;
    Widget cell(TableColumn col, String text, {Color? color, FontWeight? weight, Widget? trailing}) {
      final isFocus = focusedCol == col;
      final isEdit = isFocus && editing;
      final align = _rightCols.contains(col) ? Alignment.centerRight : Alignment.centerLeft;
      final Widget content = isEdit
          ? _EditField(
              key: Key('web-table-edit-${col.name}'),
              controller: editCtrl,
              align: _rightCols.contains(col) ? TextAlign.right : TextAlign.left,
              hasError: error != null,
              onKey: onEditKey,
              onBlur: onEditBlur,
            )
          : Align(
              alignment: align,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?trailing,
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: color ?? c.fg, fontWeight: weight),
                    ),
                  ),
                ],
              ),
            );
      Widget box = Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: isFocus
            ? BoxDecoration(
                border: Border.all(color: error != null && isEdit ? c.fail : c.fg, width: 2),
                borderRadius: BorderRadius.circular(4),
              )
            : null,
        child: content,
      );
      if (isEdit && error != null) box = Tooltip(message: error!, triggerMode: TooltipTriggerMode.manual, child: box);
      return SizedBox(
        width: _widths[col],
        child: Listener(
          onPointerDown: (_) => onFocusCell(col),
          child: GestureDetector(
            key: Key('web-table-cell-$index-${col.name}'),
            behavior: HitTestBehavior.opaque,
            onDoubleTap: isCellEditable(r, col) ? () => onEdit(col) : null,
            child: box,
          ),
        ),
      );
    }

    return Container(
      key: Key('web-table-row-$index'),
      decoration: BoxDecoration(
        color: focusedCol != null ? c.line.withValues(alpha: 0.18) : null,
        border: Border(bottom: BorderSide(color: c.line.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          cell(
            TableColumn.date,
            dateText(r.startedAt),
            trailing: InkWell(
              key: Key('web-table-open-$index'),
              onTap: onOpen,
              child: Tooltip(
                message: l.webTableEditOpen,
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(Icons.open_in_new, size: 14, color: c.fg2),
                ),
              ),
            ),
          ),
          cell(TableColumn.session, label, color: c.fg2),
          cell(TableColumn.location, r.locationText, color: c.fg2),
          cell(TableColumn.exercise, r.exerciseName),
          cell(TableColumn.machine, r.machineName, color: c.fg2),
          cell(TableColumn.setNo, r.isWarmup ? l.sessionWarmupShort : '${r.setNo}', color: c.fg2),
          cell(TableColumn.weight, weightText(r, unit), weight: FontWeight.w600),
          cell(TableColumn.reps, repsText(r)),
          cell(
            TableColumn.effort,
            effortText(r, rpeLabel: l.sessionRpe, rirLabel: l.sessionRir),
            color: c.fg2,
          ),
          cell(TableColumn.e1rm, e1rmText(r, unit), color: c.fg2),
          SizedBox(
            width: _widths[TableColumn.pr],
            child: r.isPr
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Icon(Icons.star_rounded, size: 14, color: c.pr),
                        const SizedBox(width: 2),
                        Text(
                          'PR',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.pr),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
          cell(TableColumn.note, r.note ?? '', color: c.fg2),
          SizedBox(
            width: _actionW,
            child: PopupMenuButton<String>(
              key: Key('web-table-menu-$index'),
              tooltip: l.webTableEditRowMenu,
              icon: const Icon(Icons.more_vert, size: 18),
              padding: EdgeInsets.zero,
              onSelected: (v) {
                if (v == 'open') onOpen();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'open', child: Text(l.webTableEditOpen)),
                PopupMenuItem(key: Key('web-table-menu-delete-$index'), value: 'delete', child: Text(l.webTableEditDelete)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 칸 안의 글자 입력. 키(Enter/Tab/Esc)와 포커스 잃음은 표가 처리한다.
class _EditField extends StatefulWidget {
  const _EditField({super.key, required this.controller, required this.align, required this.hasError, required this.onKey, required this.onBlur});
  final TextEditingController controller;
  final TextAlign align;
  final bool hasError;
  final KeyEventResult Function(KeyEvent) onKey;
  final VoidCallback onBlur;

  @override
  State<_EditField> createState() => _EditFieldState();
}

class _EditFieldState extends State<_EditField> {
  late final FocusNode _node = FocusNode(debugLabel: 'web-table-edit', onKeyEvent: (_, e) => widget.onKey(e));
  bool _hadFocus = false;

  void _onFocus() {
    if (_node.hasFocus) {
      _hadFocus = true;
    } else if (_hadFocus) {
      _hadFocus = false;
      widget.onBlur();
    }
  }

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      focusNode: _node,
      textAlign: widget.align,
      maxLines: 1,
      style: const TextStyle(fontSize: 13),
      decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 8)),
    );
  }
}
