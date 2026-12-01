// 표 보기의 격자: 칸 선택(방향키·Shift·드래그), 글자를 치면 고치기, 복사·붙여넣기·채우기·실행 취소.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/ui/confirm.dart';
import '../../../core/ui/row_menu.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../editor_common.dart';
import '../program_definition.dart';
import 'grid_controller.dart';
import 'grid_model.dart';
import 'rx.dart';
import 'table_text.dart';

/// 검증 에러 하나가 가리키는 칸.
class GridError {
  const GridError({required this.message, required this.row, required this.cols});
  final String message;

  /// 표의 줄(날·종목·세트). 줄을 못 찾으면 null.
  final GridRow? row;

  /// 가리키는 열들(비면 줄 전체).
  final List<int> cols;
}

final _errPath = RegExp(r'^/days/(\d+)(?:/exercises/(\d+))?(?:/sets/(\d+))?(?:/weekly/(\d+))?');

/// 서버 검증 에러(JSON 경로)를 표의 칸으로 옮긴다.
List<GridError> gridErrors(ProgramDef def, EditorErrors errors, GridLayout lay) {
  final out = <GridError>[];
  for (final e in errors.items) {
    final m = _errPath.firstMatch(e.path);
    if (m == null || m.group(2) == null) {
      out.add(GridError(message: e.message, row: null, cols: const []));
      continue;
    }
    final d = int.parse(m.group(1)!), ex = int.parse(m.group(2)!);
    if (d >= def.days.length || ex >= def.exercises(d).length) {
      out.add(GridError(message: e.message, row: null, cols: const []));
      continue;
    }
    final s = m.group(3) == null ? 0 : int.parse(m.group(3)!);
    final sets = def.sets(d, ex);
    final row = GridRow(d, ex, s.clamp(0, sets.isEmpty ? 0 : sets.length - 1));
    final w = m.group(4) == null ? null : int.parse(m.group(4)!) + 1;
    out.add(GridError(message: e.message, row: sets.isEmpty ? null : row, cols: w != null && lay.weekly && w <= lay.weeks ? [w] : [for (var c = 1; c <= lay.rxCols; c++) c]));
  }
  return out;
}

class TableGrid extends StatefulWidget {
  const TableGrid({
    super.key,
    required this.controller,
    required this.errors,
    required this.names,
    required this.onPickExercise,
    this.flash,
  });

  final GridController controller;
  final EditorErrors errors;
  final LiftNames names;

  /// 종목 고르기 화면을 열어 고른 종목 id(와 키 이름 후보). 취소하면 null.
  final Future<({String id, String? keyName})?> Function() onPickExercise;

  /// 줄을 옮겨 가야 할 때(오류 목록 등) 바뀌는 값. 바뀌면 포커스 칸으로 스크롤한다.
  final Listenable? flash;

  @override
  State<TableGrid> createState() => TableGridState();
}

class TableGridState extends State<TableGrid> {
  final FocusNode _focus = FocusNode(debugLabel: 'table-grid');
  final FocusNode _editFocus = FocusNode(debugLabel: 'table-edit');
  final TextEditingController _editCtl = TextEditingController();
  final GlobalKey _focusCellKey = GlobalKey();
  final ScrollController _hScroll = ScrollController();
  final ScrollController _vScroll = ScrollController();
  ({int row, int col})? _edit;
  String? _editError;
  bool _dragging = false;

  GridController get g => widget.controller;

  @override
  void initState() {
    super.initState();
    g.addListener(_onCtl);
    _editFocus.addListener(_onEditFocus);
  }

  @override
  void didUpdateWidget(TableGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != g) {
      oldWidget.controller.removeListener(_onCtl);
      g.addListener(_onCtl);
    }
  }

  @override
  void dispose() {
    g.removeListener(_onCtl);
    _focus.dispose();
    _editFocus.dispose();
    _editCtl.dispose();
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  void _onCtl() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _focusCellKey.currentContext;
      if (mounted && ctx != null && _edit == null) Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Duration.zero);
    });
  }

  /// 위젯 밖(오류 목록 등)에서 특정 칸으로 옮길 때 키보드 포커스도 격자로.
  void focusGrid() => _focus.requestFocus();

  // ---------------------------------------------------------------- 고치기

  void _startEdit({String? initial}) {
    if (g.rows.isEmpty) return;
    g.anchorRow = g.focusRow;
    g.anchorCol = g.focusCol;
    final text = initial ?? g.textAt(g.focusRow, g.focusCol);
    setState(() {
      _edit = (row: g.focusRow, col: g.focusCol);
      _editError = null;
      _editCtl.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus.requestFocus());
  }

  /// 고친 글을 반영한다. 알아듣지 못하면 칸을 연 채 오류를 보여 주고 false.
  bool _commitEdit() {
    final e = _edit;
    if (e == null) return true;
    final ok = g.setCell(e.row, e.col, _editCtl.text);
    if (!ok) {
      setState(() => _editError = AppLocalizations.of(context).webGridCellInvalid);
      return false;
    }
    setState(() {
      _edit = null;
      _editError = null;
    });
    return true;
  }

  void _cancelEdit() {
    if (_edit == null) return;
    setState(() {
      _edit = null;
      _editError = null;
    });
    _focus.requestFocus();
  }

  void _onEditFocus() {
    if (!_editFocus.hasFocus && _edit != null && mounted) {
      // 다른 곳을 눌러 포커스를 잃으면 알아들을 수 있는 글만 반영하고 닫는다.
      if (!_commitEdit()) _cancelEdit();
    }
  }

  // ---------------------------------------------------------------- 키보드

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (_edit != null) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final shift = hw.isShiftPressed;
    final alt = hw.isAltPressed;

    KeyEventResult handled(void Function() f) {
      f();
      return KeyEventResult.handled;
    }

    if (g.rows.isEmpty && !(ctrl && k == LogicalKeyboardKey.enter)) return KeyEventResult.ignored;

    if (k == LogicalKeyboardKey.arrowDown) return handled(() => g.move(1, 0, extend: shift));
    if (k == LogicalKeyboardKey.arrowUp) return handled(() => g.move(-1, 0, extend: shift));
    if (k == LogicalKeyboardKey.arrowRight) return handled(() => g.move(0, 1, extend: shift));
    if (k == LogicalKeyboardKey.arrowLeft) return handled(() => g.move(0, -1, extend: shift));
    if (k == LogicalKeyboardKey.tab) return handled(() => g.move(0, shift ? -1 : 1));
    if (k == LogicalKeyboardKey.escape) return handled(() => g.select(g.focusRow, g.focusCol));
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) return handled(_clear);
    if (k == LogicalKeyboardKey.f2) return handled(_startEdit);
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (ctrl) return handled(_addExercise);
      return handled(_startEdit);
    }
    if (ctrl && !alt) {
      if (k == LogicalKeyboardKey.keyC) return handled(_copy);
      if (k == LogicalKeyboardKey.keyX) {
        return handled(() {
          _copy();
          _clear();
        });
      }
      if (k == LogicalKeyboardKey.keyV) return handled(_paste);
      if (k == LogicalKeyboardKey.keyD) return handled(() => _report(g.fillDownSel()));
      if (k == LogicalKeyboardKey.keyR) return handled(() => _report(g.fillRightSel()));
      if (k == LogicalKeyboardKey.keyA) return handled(() => _selectAll());
      if (k == LogicalKeyboardKey.keyZ) return handled(shift ? g.redo : g.undo);
      if (k == LogicalKeyboardKey.keyY) return handled(g.redo);
      return KeyEventResult.ignored; // Ctrl+S 등은 바깥(저장)으로
    }
    final ch = event.character;
    if (!ctrl && !alt && ch != null && ch.isNotEmpty && ch.codeUnitAt(0) >= 32 && ch.codeUnitAt(0) != 127) {
      return handled(() => _startEdit(initial: ch));
    }
    return KeyEventResult.ignored;
  }

  void _selectAll() {
    g.anchorRow = 0;
    g.anchorCol = 0;
    g.select(g.rows.length - 1, g.layout.cols - 1, extend: true);
  }

  void _report(OpResult r) {
    if (r.failed > 0) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.webGridSkipped(r.failed))));
    }
  }

  void _clear() => _report(g.clear());

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: g.copyText()));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    var grid = parseTsv(text);
    while (grid.isNotEmpty && grid.last.every((c) => c.isEmpty) && grid.length > 1) {
      grid = grid.sublist(0, grid.length - 1);
    }
    if (grid.isEmpty) return;
    final l = AppLocalizations.of(context);
    var addRows = false;
    final over = g.overflowRows(grid);
    if (over > 0) {
      addRows = await confirmAction(
        context,
        title: l.webGridPasteOverflowTitle(over),
        body: l.webGridPasteOverflowBody,
        action: l.webGridPasteOverflowAction,
        confirmKey: const Key('grid-paste-add-rows'),
      );
      if (!mounted || !addRows) return; // 취소하면 아무 것도 붙이지 않는다
    }
    final r = g.pasteGrid(grid, addRows: addRows);
    _report(r.res);
  }

  Future<void> _addExercise({int? day}) async {
    final picked = await widget.onPickExercise();
    if (picked == null || !mounted) return;
    g.addExercise(picked.id, nameForKey: picked.keyName, day: day);
    _focus.requestFocus();
  }

  Future<void> _swap(GridRow r) async {
    final picked = await widget.onPickExercise();
    if (picked == null || !mounted) return;
    g.swapExercise(r, picked.id);
  }

  // ---------------------------------------------------------------- 마우스

  void _down(int row, int col) {
    if (_edit != null) {
      if (!_commitEdit()) _cancelEdit();
    }
    _focus.requestFocus();
    _dragging = true;
    g.select(row, col, extend: HardwareKeyboard.instance.isShiftPressed);
  }

  void _enter(int row, int col) {
    if (_dragging) g.select(row, col, extend: true);
  }

  // ---------------------------------------------------------------- 화면

  static const double _wOrder = 52, _wName = 190, _wCount = 72, _wRest = 80, _minRx = 124;

  @override
  Widget build(BuildContext context) {
    g.sync();
    final c = AppColors.of(context);
    final l = AppLocalizations.of(context);
    final lay = g.layout;
    final errs = gridErrors(g.def, widget.errors, lay);
    final errCells = <String, String>{};
    for (final e in errs) {
      final r = e.row;
      if (r == null) continue;
      for (final col in e.cols.isEmpty ? [1] : e.cols) {
        errCells.putIfAbsent(cellKey(r, col), () => e.message);
      }
    }
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerUp: (_) => _dragging = false,
        onPointerCancel: (_) => _dragging = false,
        child: LayoutBuilder(
          builder: (context, box) {
            final fixed = _wOrder + _wName + _wCount + _wRest;
            final rxW = ((box.maxWidth - fixed) / lay.rxCols).clamp(_minRx, 400.0);
            final total = fixed + rxW * lay.rxCols;
            final content = SizedBox(
              width: total,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, l, c, lay, rxW),
                  Expanded(
                    child: Scrollbar(
                      controller: _vScroll,
                      child: SingleChildScrollView(
                        controller: _vScroll,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(context, l, c, lay, rxW, errCells)),
                      ),
                    ),
                  ),
                ],
              ),
            );
            // 머리글은 세로로 스크롤해도 남고, 가로 스크롤은 머리글과 줄이 함께 움직인다.
            return Scrollbar(
              controller: _hScroll,
              notificationPredicate: (n) => n.depth == 0,
              child: SingleChildScrollView(controller: _hScroll, scrollDirection: Axis.horizontal, child: content),
            );
          },
        ),
      ),
    );
  }

  String weekLabel(AppLocalizations l, GridLayout lay, int col) {
    if (col == 0) return l.webGridColCount;
    if (lay.isRx(col)) return lay.weekly ? l.webGridWeekN(col) : l.webGridColSingle;
    return l.webGridColRest;
  }

  Widget _header(BuildContext context, AppLocalizations l, AppColors c, GridLayout lay, double rxW) {
    Widget h(String t, double w, {Color? color}) => SizedBox(
      width: w,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color ?? c.fg2)),
      ),
    );
    final focusCol = g.rows.isEmpty ? -1 : g.focusCol;
    return Container(
      key: const Key('grid-header'),
      decoration: BoxDecoration(color: c.surface2, border: Border(bottom: BorderSide(color: c.line))),
      child: Row(
        children: [
          h(l.webGridColOrder, _wOrder),
          h(l.webGridColLift, _wName),
          h(l.webGridColCount, _wCount, color: focusCol == 0 ? c.accentStrong : null),
          for (var k = 1; k <= lay.rxCols; k++) h(weekLabel(l, lay, k), rxW, color: focusCol == k ? c.accentStrong : null),
          h(l.webGridColRest, _wRest, color: focusCol == lay.restCol ? c.accentStrong : null),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context, AppLocalizations l, AppColors c, GridLayout lay, double rxW, Map<String, String> errCells) {
    final out = <Widget>[];
    var idx = 0;
    for (var d = 0; d < g.def.days.length; d++) {
      final collapsed = g.collapsed.contains(d);
      final exCount = g.def.exercises(d).length;
      out.add(_dayHeader(context, l, c, d, collapsed, exCount));
      if (collapsed) continue;
      while (idx < g.rows.length && g.rows[idx].d == d) {
        out.add(_row(context, l, c, lay, rxW, idx, g.rows[idx], errCells));
        idx++;
      }
      out.add(
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: TextButton.icon(
              key: Key('grid-add-exercise-$d'),
              onPressed: () => _addExercise(day: d),
              icon: const Icon(Icons.add, size: 18),
              label: Text(l.webGridAddExercise),
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _dayHeader(BuildContext context, AppLocalizations l, AppColors c, int d, bool collapsed, int exCount) {
    final day = g.def.day(d);
    return Container(
      key: Key('grid-day-$d'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.surface3, border: Border(bottom: BorderSide(color: c.line))),
      child: Row(
        children: [
          Text('${d + 1} · ${day['name'] ?? ''}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Text(
            collapsed ? l.webGridDayCollapsed(exCount) : l.webGridDayExercises(exCount),
            style: TextStyle(fontSize: 12, color: c.fg2),
          ),
          const Spacer(),
          TextButton(
            key: Key('grid-day-toggle-$d'),
            onPressed: () => g.toggleDay(d),
            child: Text(collapsed ? l.webGridExpand : l.webGridCollapse),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, AppLocalizations l, AppColors c, GridLayout lay, double rxW, int idx, GridRow r, Map<String, String> errCells) {
    final ex = g.def.exercise(r.d, r.e);
    final key = ex['lift'] as String? ?? '';
    final acc = ex['accessory'] == true;
    final first = r.s == 0;
    return Container(
      key: Key('grid-row-${r.d}-${r.e}-${r.s}'),
      height: 56,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line.withValues(alpha: 0.6)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _wOrder,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: first ? Text('${r.e + 1}', style: AppNum.style(context, 15, color: c.fg2)) : null,
            ),
          ),
          SizedBox(
            width: _wName,
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (first) Text(widget.names.labelFor(g.def, key), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          l.webGridRoleLine(acc ? l.webGridAccessory : l.webGridMain, r.s + 1),
                          style: TextStyle(fontSize: 11, color: c.fg2),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: RowMenu<String>(
                    key: Key('grid-menu-${r.d}-${r.e}-${r.s}'),
                    items: [
                      RowMenuItem(value: 'dup', label: l.webGridMenuDuplicate, key: Key('grid-dup-${r.d}-${r.e}-${r.s}')),
                      RowMenuItem(value: 'del', label: l.webGridMenuDelete, destructive: true, key: Key('grid-del-${r.d}-${r.e}-${r.s}')),
                      if (first) RowMenuItem(value: 'swap', label: l.webGridMenuSwap, key: Key('grid-swap-${r.d}-${r.e}')),
                      if (first) RowMenuItem(value: 'delEx', label: l.webGridMenuDeleteExercise, destructive: true, key: Key('grid-delex-${r.d}-${r.e}')),
                    ],
                    onSelected: (v) {
                      switch (v) {
                        case 'dup':
                          g.selectCell(r, g.focusCol);
                          g.duplicateRow();
                        case 'del':
                          g.selectCell(r, g.focusCol);
                          g.deleteRow();
                        case 'swap':
                          _swap(r);
                        default:
                          g.removeExercise(r);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          for (var col = 0; col < lay.cols; col++) _cell(context, l, c, lay, idx, r, col, col == 0 ? _wCount : (col == lay.restCol ? _wRest : rxW), errCells),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, AppLocalizations l, AppColors c, GridLayout lay, int idx, GridRow r, int col, double w, Map<String, String> errCells) {
    final sel = g.isSelected(idx, col);
    final isFocus = idx == g.focusRow && col == g.focusCol;
    final err = errCells[cellKey(r, col)];
    final changed = g.isChanged(r, col);
    final editing = _edit != null && _edit!.row == idx && _edit!.col == col;
    final Color? bg = err != null ? c.failSoft : (sel ? c.accentSoft : (changed ? c.prSoft : null));
    final border = editing
        ? Border.all(color: _editError != null ? c.fail : c.accent, width: 2)
        : (isFocus ? Border.all(color: c.accent, width: 2) : (err != null ? Border.all(color: c.fail, width: 2) : null));
    final text = g.textAt(idx, col);

    Widget child;
    if (editing) {
      child = Focus(
        onKeyEvent: (node, e) {
          if (e is KeyUpEvent) return KeyEventResult.ignored;
          if (e.logicalKey == LogicalKeyboardKey.escape) {
            _cancelEdit();
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.tab) {
            if (_commitEdit()) {
              g.move(0, HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
              _focus.requestFocus();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          key: const Key('grid-edit'),
          controller: _editCtl,
          focusNode: _editFocus,
          autofocus: true,
          style: AppNum.style(context, 16),
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            errorText: _editError,
            errorStyle: const TextStyle(fontSize: 10, height: 0.9),
          ),
          onSubmitted: (_) {
            if (_commitEdit()) {
              g.move(1, 0);
              _focus.requestFocus();
            } else {
              _editFocus.requestFocus();
            }
          },
        ),
      );
    } else {
      child = Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7), child: _cellContent(context, l, c, lay, r, col, text));
    }
    Widget cell = Container(
      key: Key('grid-cell-${r.d}-${r.e}-${r.s}-$col'),
      width: w,
      decoration: BoxDecoration(color: bg, border: border ?? Border(left: BorderSide(color: c.line.withValues(alpha: 0.6)))),
      alignment: Alignment.centerLeft,
      child: isFocus ? KeyedSubtree(key: _focusCellKey, child: child) : child,
    );
    if (err != null) cell = Tooltip(message: err, child: cell);
    return MouseRegion(
      onEnter: (_) => _enter(idx, col),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () {
          g.select(idx, col);
          _startEdit();
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (e.buttons == kPrimaryButton && !editing) _down(idx, col);
          },
          child: cell,
        ),
      ),
    );
  }

  Widget _cellContent(BuildContext context, AppLocalizations l, AppColors c, GridLayout lay, GridRow r, int col, String text) {
    if (col == 0) return Text(text, style: AppNum.style(context, 16));
    if (!lay.isRx(col)) return Text(text, style: TextStyle(fontSize: 13, color: c.fg2));
    final set = setOf(g.def, r);
    final rx = effectiveRx(set, lay.weekOf(col));
    if (rx.skip) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text('—', style: AppNum.style(context, 17, color: c.fg2)), Text(l.webGridSkipNote, style: TextStyle(fontSize: 11, color: c.fg2))],
      );
    }
    double? kg;
    if (g.showKg) kg = computeKgFor(g.def, r, lay.weekOf(col), tm: g.tmAll, working: g.working);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: AppNum.style(context, 17), maxLines: 1, overflow: TextOverflow.ellipsis),
        if (kg != null) Text('${fmtN(kg)} kg', style: TextStyle(fontSize: 11, color: c.fg2)),
      ],
    );
  }
}
