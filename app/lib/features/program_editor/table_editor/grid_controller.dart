// 표 보기의 상태: 선택 범위, 접힌 날, 실행 취소 기록, 고치기 동작. 정의(ProgramDef)는 3단 보기와 같은 것을 바로 고친다.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../program_definition.dart';
import 'grid_model.dart';
import 'rx.dart';
import 'table_text.dart';

class GridController extends ChangeNotifier {
  GridController({
    required this.def,
    required Json baseline,
    required this.onChanged,
    this.tm = const {},
    this.working = const {},
  }) {
    final b = ProgramDef(baseline);
    _baseline = allCellTexts(b, layoutOf(b));
    _lastEnc = jsonEncode(def.json);
    refresh();
  }

  final ProgramDef def;

  /// 정의가 바뀌었음을 편집기 쪽에 알린다(저장 여부 판단 등).
  final VoidCallback onChanged;

  /// 알고 있는 TM·작업 무게(kg). 모르는 키는 없다.
  final Map<String, double> tm, working;

  /// 화면에서 직접 넣어 본 TM(저장하지 않는다).
  final Map<String, double> tmInput = {};

  late final Map<String, String> _baseline;

  // ---------------------------------------------------------------- 화면 상태
  int extraWeeks = 0;
  final Set<int> collapsed = {};
  bool showKg = true;

  late List<GridRow> rows;
  late GridLayout layout;

  int anchorRow = 0, anchorCol = 1, focusRow = 0, focusCol = 1;

  Map<String, double> get tmAll => {...tm, ...tmInput};

  bool get hasTm => tmAll.isNotEmpty || (working.isNotEmpty);

  // ---------------------------------------------------------------- 기록(실행 취소)
  final List<String> _undo = [], _redo = [];
  late String _lastEnc;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// 3단 보기 등 밖에서 정의가 바뀌었으면 그 직전 상태를 기록에 넣는다. 그리기 전에 부른다.
  void sync() {
    final enc = jsonEncode(def.json);
    if (enc != _lastEnc) {
      _undo.add(_lastEnc);
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
      _lastEnc = enc;
    }
    refresh();
  }

  void refresh() {
    layout = layoutOf(def, extraWeeks: extraWeeks);
    rows = rowsOf(def, collapsed: collapsed);
    final maxR = rows.isEmpty ? 0 : rows.length - 1;
    anchorRow = anchorRow.clamp(0, maxR);
    focusRow = focusRow.clamp(0, maxR);
    anchorCol = anchorCol.clamp(0, layout.cols - 1);
    focusCol = focusCol.clamp(0, layout.cols - 1);
  }

  void _restore(String enc) {
    final j = jsonDecode(enc) as Map<String, dynamic>;
    def.json
      ..clear()
      ..addAll(j);
    _lastEnc = enc;
    refresh();
    notifyListeners();
    onChanged();
  }

  void undo() {
    sync();
    if (_undo.isEmpty) return;
    _redo.add(_lastEnc);
    _restore(_undo.removeLast());
  }

  void redo() {
    sync();
    if (_redo.isEmpty) return;
    _undo.add(_lastEnc);
    _restore(_redo.removeLast());
  }

  /// 정의를 고치는 동작 하나. 바뀐 게 있으면 기록에 남기고 알린다.
  T commit<T>(T Function() fn) {
    sync();
    final r = fn();
    final enc = jsonEncode(def.json);
    if (enc != _lastEnc) {
      _undo.add(_lastEnc);
      if (_undo.length > 100) _undo.removeAt(0);
      _redo.clear();
      _lastEnc = enc;
      refresh();
      notifyListeners();
      onChanged();
    } else {
      notifyListeners();
    }
    return r;
  }

  /// 되돌리기 안내용: 이 시점의 정의를 통째로 돌려주는 함수.
  void Function() snapshotRestorer() {
    final enc = jsonEncode(def.json);
    return () => commit(() {
      def.json
        ..clear()
        ..addAll(jsonDecode(enc) as Map<String, dynamic>);
    });
  }

  // ---------------------------------------------------------------- 선택
  int get r0 => anchorRow < focusRow ? anchorRow : focusRow;
  int get r1 => anchorRow < focusRow ? focusRow : anchorRow;
  int get c0 => anchorCol < focusCol ? anchorCol : focusCol;
  int get c1 => anchorCol < focusCol ? focusCol : anchorCol;
  bool get isMulti => r0 != r1 || c0 != c1;
  int get selectedCount => rows.isEmpty ? 0 : (r1 - r0 + 1) * (c1 - c0 + 1);

  bool isSelected(int row, int col) => rows.isNotEmpty && row >= r0 && row <= r1 && col >= c0 && col <= c1;

  Iterable<CellPos> get selected => rows.isEmpty ? const [] : cellsIn(r0, c0, r1, c1);

  GridRow? get focusRowData => rows.isEmpty ? null : rows[focusRow];

  void select(int row, int col, {bool extend = false}) {
    if (rows.isEmpty) return;
    final r = row.clamp(0, rows.length - 1);
    final c = col.clamp(0, layout.cols - 1);
    focusRow = r;
    focusCol = c;
    if (!extend) {
      anchorRow = r;
      anchorCol = c;
    }
    notifyListeners();
  }

  void move(int dr, int dc, {bool extend = false}) => select(focusRow + dr, focusCol + dc, extend: extend);

  void selectCell(GridRow target, int col) {
    final i = rows.indexOf(target);
    if (i >= 0) select(i, col);
  }

  void toggleDay(int d) {
    if (!collapsed.remove(d)) collapsed.add(d);
    refresh();
    notifyListeners();
  }

  /// 한 날만 보기(null 이면 전체).
  void showOnly(int? d) {
    collapsed.clear();
    if (d != null) {
      for (var i = 0; i < def.days.length; i++) {
        if (i != d) collapsed.add(i);
      }
    }
    refresh();
    notifyListeners();
  }

  void setShowKg(bool v) {
    showKg = v;
    notifyListeners();
  }

  void addWeek() {
    final w = layout.weekly ? layout.weeks : 1;
    extraWeeks = (w + 1).clamp(2, 52);
    refresh();
    notifyListeners();
  }

  void setTmInput(String key, double? v) {
    if (v == null) {
      tmInput.remove(key);
    } else {
      tmInput[key] = v;
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- 칸 고치기

  String textAt(int row, int col) => cellText(def, rows[row], col, layout);

  /// 한 칸에 글을 쓴다. 알아듣지 못하면 false.
  bool setCell(int row, int col, String text) => commit(() => writeCells(def, rows, {(row: row, col: col): text}, layout).failed == 0);

  OpResult clear() => commit(() => clearCells(def, rows, selected, layout));

  OpResult fillDownSel() => commit(() => fillDown(def, rows, r0, c0, r1, c1, layout));

  OpResult fillRightSel() => commit(() => fillRight(def, rows, r0, c0, r1, c1, layout));

  OpResult adjustPctSel(double delta) => commit(() => adjustPct(def, rows, selected, delta, layout));

  OpResult adjustKgSel(double delta) => commit(() => adjustKg(def, rows, selected, delta, layout));

  OpResult setRepsSel(int reps) => commit(() => setRepsOf(def, rows, selected, reps, layout));

  /// 마지막 세트 AMRAP 켜기/끄기. 켰으면 true.
  bool toggleAmrapSel() => commit(() => toggleLastAmrap(def, rows, selected, layout).on);

  bool get selectionHasPct => selected.any((p) => layout.isRx(p.col) && _eff(p).isPct && !_eff(p).skip);
  bool get selectionHasKg => selected.any((p) => layout.isRx(p.col) && _eff(p).kind == RxKind.kg && !_eff(p).skip);
  bool get selectionHasRx => selected.any((p) => layout.isRx(p.col));

  /// 선택한 종목들의 마지막 세트가 모두 AMRAP 이면 true('끄기' 표시용).
  bool get selectionAmrapOn {
    var any = false;
    for (final p in selected) {
      if (!layout.isRx(p.col)) continue;
      final r = rows[p.row];
      final set = def.sets(r.d, r.e).last as Json;
      final rx = effectiveRx(set, layout.weekOf(p.col));
      any = true;
      if (rx.skip || !rx.amrap) return false;
    }
    return any;
  }

  Rx _eff(CellPos p) => effectiveRx(setOf(def, rows[p.row]), layout.weekOf(p.col));

  // ---------------------------------------------------------------- 복사·붙여넣기

  String copyText() {
    final grid = <List<String>>[];
    for (var r = r0; r <= r1; r++) {
      grid.add([for (var c = c0; c <= c1; c++) textAt(r, c)]);
    }
    return buildTsv(grid);
  }

  /// 붙여넣을 때 선택 맨 위 왼쪽에서 아래로 넘치는 줄 수.
  int overflowRows(List<List<String>> grid) {
    if (grid.length == 1 && isMulti) return 0;
    final n = r0 + grid.length - rows.length;
    return n > 0 ? n : 0;
  }

  /// 칸 격자를 선택 자리에 붙인다. 한 칸짜리를 여러 칸 선택에 붙이면 전체를 채운다.
  /// [addRows] 가 true 면 넘치는 줄만큼 마지막 종목에 세트 줄을 더한다.
  ({OpResult res, int added}) pasteGrid(List<List<String>> grid, {bool addRows = false}) {
    if (grid.isEmpty || rows.isEmpty) return (res: OpResult.none, added: 0);
    return commit(() {
      var added = 0;
      final texts = <CellPos, String>{};
      if (grid.length == 1 && grid[0].length == 1 && isMulti) {
        for (final p in selected) {
          texts[p] = grid[0][0];
        }
      } else {
        final over = overflowRows(grid);
        if (over > 0 && addRows) {
          final last = rows.last;
          final sets = def.sets(last.d, last.e);
          for (var i = 0; i < over; i++) {
            sets.add(deepCopy(sets.last as Json));
          }
          added = over;
          rows = rowsOf(def, collapsed: collapsed);
        }
        for (var i = 0; i < grid.length; i++) {
          for (var j = 0; j < grid[i].length; j++) {
            texts[(row: r0 + i, col: c0 + j)] = grid[i][j];
          }
        }
      }
      return (res: writeCells(def, rows, texts, layout), added: added);
    });
  }

  // ---------------------------------------------------------------- 줄 추가·삭제

  /// 선택한 줄의 종목에 세트 줄을 복제해 아래에 더한다.
  void duplicateRow() {
    if (rows.isEmpty) return;
    final r = rows[focusRow];
    commit(() => duplicateSetRow(def, r));
    select(focusRow + 1, focusCol);
  }

  void deleteRow() {
    if (rows.isEmpty) return;
    final r = rows[focusRow];
    commit(() => removeSetRow(def, r));
    select(focusRow, focusCol);
  }

  /// 선택한 줄 날(없으면 마지막 날)에 종목 줄을 더한다. 더한 줄로 이동한다.
  String addExercise(String exerciseId, {String? nameForKey, int? day}) {
    final d = day ?? (rows.isEmpty ? def.days.length - 1 : rows[focusRow].d);
    late String key;
    commit(() => key = def.addExercise(d, exerciseId: exerciseId, nameForKey: nameForKey));
    final target = GridRow(d, def.exercises(d).length - 1, 0);
    final i = rows.indexOf(target);
    if (i >= 0) select(i, 1);
    return key;
  }

  /// 선택한 줄의 종목을 다른 종목으로 바꾼다.
  void swapExercise(GridRow r, String exerciseId) {
    commit(() {
      final key = def.exercise(r.d, r.e)['lift'] as String;
      final lift = (def.lifts[key] ??= <String, dynamic>{}) as Json;
      lift['exercise'] = {'id': exerciseId};
    });
  }

  void removeExercise(GridRow r) => commit(() => def.exercises(r.d).removeAt(r.e));

  void addDay() {
    commit(() => def.addDay('${def.days.length + 1}일차'));
  }

  /// 바뀐 칸 수(저장된 상태와 다른 칸).
  int get changedCount => countChanged(def, layout, _baseline);

  bool isChanged(GridRow r, int col) => _baseline[cellKey(r, col)] != cellText(def, r, col, layout);
}
