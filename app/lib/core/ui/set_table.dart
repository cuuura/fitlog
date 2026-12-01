// 세트 표: 세트 한 줄 = 표 한 줄(세트 · 무게 · 횟수 · 선택 열 · 선택 체크). 줄을 누르면 [onRowTap](보통 세트 시트를 연다),
// 고르는 중인 줄은 연한 초록 배경. 맨 아래 점선 "+ 세트 추가  <마지막 세트 복사 힌트>" 버튼.
// 줄은 드래그 손잡이([SetTableRowData.handleKey])로 순서를 바꾼다(ReorderableDragStartListener).
// 넓은 웹(PC)에서는 [SetTable.inline]을 주어 무게·횟수·RIR 칸을 줄 안에서 바로 입력한다(키보드: Tab·Enter·↑↓·Alt+↑↓).
// 화면 전용 타입을 모르는 범용 부품이라 문구는 모두 호출 쪽이 넘긴다(l10n은 호출 쪽 몫).
import 'dart:ui' show PathMetric;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../theme.dart';
import 'row_menu.dart';
import 'set_sheet.dart';
import 'weight_step.dart';

/// 워밍업이면 true인 목록으로 세트 번호를 센다. 워밍업끼리, 본 세트끼리 따로 1부터.
/// 예) [true,true,false,false] → [1,2,1,2]. 표 라벨(W1, 1)과 시트 제목에 같이 쓴다.
List<int> setOrdinals(List<bool> warmups) {
  var w = 0, n = 0;
  return [for (final isWarmup in warmups) isWarmup ? ++w : ++n];
}

/// 표 한 줄의 표시 값. 모두 이미 만들어진 문자열이다.
class SetTableRowData {
  const SetTableRowData({
    required this.id,
    required this.label,
    required this.weight,
    required this.reps,
    this.last,
    this.warmup = false,
    this.selected = false,
    this.rowKey,
    this.handleKey,
  });

  /// 순서를 바꿔도 변하지 않는 값(줄의 ValueKey).
  final Object id;

  /// 세트 칸: 워밍업은 "W1", 본 세트는 "1".
  final String label;

  /// 무게 칸(표시 단위 숫자). 비면 "–".
  final String weight;

  /// 횟수 칸. 범위면 "8–10"처럼 미리 만들어 넘긴다. 비면 "–".
  final String reps;

  /// 마지막 열(RIR/RPE). [SetTable.lastHeader]가 있을 때만 보인다. 비면 "–".
  final String? last;
  final bool warmup, selected;

  /// 줄 전체(탭 영역)의 키. 예) `sched-set-row-<k>`.
  final Key? rowKey;

  /// 드래그 손잡이의 키. 예) `sched-set-handle-<k>`.
  final Key? handleKey;
}

/// 넓은 웹(PC)용 줄 안 입력 설정. 줄마다 [SetSheetEntry]의 컨트롤러에 칸이 바로 묶인다.
/// 키: `<keyPrefix>-cell-w-<keyId>`(무게) · `-cell-r-`(횟수) · `-cell-rm-`(최대 횟수) · `-cell-rir-`,
/// 줄 메뉴 `<keyPrefix>-row-menu-<keyId>`(항목 `-row-warmup-` `-row-dup-` `-row-details-` `-row-delete-`),
/// 세트 라벨(워밍업 전환) `<keyPrefix>-label-<keyId>`, 힌트 `<keyPrefix>-inline-hint`.
class SetTableInline {
  const SetTableInline({
    required this.entries,
    required this.unit,
    required this.keyPrefix,
    required this.onChanged,
    required this.onDuplicate,
    required this.onDetails,
    required this.onDelete,
    this.allowNegative = false,
    this.canDelete,
    this.canDuplicate = true,
  });

  /// [SetTable.rows]와 같은 순서의 세트 입력 초안.
  final List<SetSheetEntry> entries;
  final WeightUnit unit;
  final String keyPrefix;

  /// 무게에 음수를 허용(맨몸 종목의 보조 무게).
  final bool allowNegative;

  /// 값·워밍업이 바뀐 줄(줄 번호). 시트의 onChanged와 같은 자리에서 저장·갱신한다.
  final ValueChanged<int> onChanged;

  /// 줄 메뉴: 바로 아래에 같은 값으로 복제 · 자세히(세트 시트) · 삭제(되돌리기 스낵바는 호출 쪽).
  final ValueChanged<int> onDuplicate, onDetails, onDelete;
  final bool Function(int index)? canDelete;
  final bool canDuplicate;
}

class SetTable extends StatefulWidget {
  const SetTable({
    super.key,
    required this.rows,
    required this.setHeader,
    required this.weightHeader,
    required this.repsHeader,
    this.lastHeader,
    this.checkBuilder,
    this.onRowTap,
    this.onReorder,
    required this.addLabel,
    this.addHint,
    this.onAdd,
    this.addKey,
    this.listKey,
    this.inline,
  });

  final List<SetTableRowData> rows;

  /// 머리글: 세트 · 무게(단위 포함, 예: kg) · 횟수 · (선택)RIR/RPE.
  final String setHeader, weightHeader, repsHeader;

  /// null이면 마지막 열이 없다.
  final String? lastHeader;

  /// 있으면 맨 오른쪽에 체크 열(완료 체크 등)을 만든다. 인자는 줄 번호.
  final Widget Function(BuildContext context, int index)? checkBuilder;

  /// 줄을 눌렀을 때(줄 번호). [inline]이면 쓰지 않는다.
  final ValueChanged<int>? onRowTap;

  /// 있으면 손잡이로 순서를 바꾼다(`onReorderItem`: 보정된 to). null이면 손잡이를 숨긴다.
  final void Function(int from, int to)? onReorder;

  /// "+ 세트 추가" 버튼. [addHint]는 그 옆 흐린 글씨(예: "80 × 8–10 복사"). [onAdd]가 null이면 비활성.
  final String addLabel;
  final String? addHint;
  final VoidCallback? onAdd;
  final Key? addKey;

  /// 줄 목록(ReorderableListView)의 키.
  final Key? listKey;

  /// 있으면 줄 안에서 바로 입력하는 모드(넓은 웹). null이면 줄을 눌러 시트를 연다(모바일).
  final SetTableInline? inline;

  static const double _handleW = 32, _labelW = 40, _checkW = 44, _menuW = 48;

  @override
  State<SetTable> createState() => _SetTableState();
}

// 줄 안 입력 칸 번호.
const int _cW = 0, _cR = 1, _cRm = 2, _cRir = 3;

class _SetTableState extends State<SetTable> {
  /// 줄 id별 칸 포커스(무게·횟수·최대 횟수·RIR). 줄 순서가 바뀌어도 id로 찾는다.
  final _nodes = <Object, List<FocusNode>>{};

  /// 맨 아래 줄에서 Enter로 세트를 더한 뒤 새 줄의 같은 칸으로 갈 때까지 기억한다.
  int? _pendingCol;
  DateTime? _pendingAt;

  SetTableInline? get _in => widget.inline;

  @override
  void dispose() {
    for (final l in _nodes.values) {
      for (final n in l) {
        n.dispose();
      }
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(SetTable old) {
    super.didUpdateWidget(old);
    final col = _pendingCol;
    final at = _pendingAt;
    if (col != null && at != null) {
      final fresh = DateTime.now().difference(at) < const Duration(seconds: 2);
      if (widget.rows.length > old.rows.length && fresh) {
        _pendingCol = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.rows.isNotEmpty) _focus(widget.rows.length - 1, col);
        });
      } else if (!fresh) {
        _pendingCol = null;
      }
    }
    // 사라진 줄의 포커스 노드는 화면이 정리된 뒤에 버린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ids = {for (final r in widget.rows) r.id};
      for (final id in _nodes.keys.where((k) => !ids.contains(k)).toList()) {
        for (final n in _nodes.remove(id)!) {
          n.dispose();
        }
      }
    });
  }

  int _rowOf(Object id) => widget.rows.indexWhere((r) => r.id == id);

  bool _hasCol(int row, int col) {
    final e = _in!.entries[row];
    return switch (col) {
      _cRm => e.repsMax != null,
      _cRir => e.rir != null,
      _ => true,
    };
  }

  TextEditingController _ctl(int row, int col) {
    final e = _in!.entries[row];
    return switch (col) {
      _cW => e.weight,
      _cR => e.reps,
      _cRm => e.repsMax!,
      _ => e.rir!,
    };
  }

  FocusNode _node(Object id, int col) {
    final list = _nodes.putIfAbsent(id, () {
      return [
        for (var c = 0; c < 4; c++)
          FocusNode(
            debugLabel: 'set-cell-$c',
            onKeyEvent: (_, e) => _onKey(id, c, e),
          ),
      ];
    });
    return list[col];
  }

  void _focus(int row, int col) {
    if (row < 0 || row >= widget.rows.length) return;
    var c = col;
    if (!_hasCol(row, c)) c = _cR;
    _node(widget.rows[row].id, c).requestFocus();
  }

  /// Tab 순서: 한 줄의 있는 칸들을 지나 다음 줄 처음으로. 처음·끝에서는 기본 이동에 맡긴다.
  KeyEventResult _tab(int row, int col, bool back) {
    final cols = [
      for (var c = 0; c < 4; c++)
        if (_hasCol(row, c)) c,
    ];
    final at = cols.indexOf(col);
    if (!back && at + 1 < cols.length) {
      _focus(row, cols[at + 1]);
    } else if (back && at > 0) {
      _focus(row, cols[at - 1]);
    } else if (!back && row + 1 < widget.rows.length) {
      _focus(row + 1, 0);
    } else if (back && row > 0) {
      final prev = [
        for (var c = 0; c < 4; c++)
          if (_hasCol(row - 1, c)) c,
      ];
      _focus(row - 1, prev.last);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// 무게는 2.5kg(lb는 5), Shift를 같이 누르면 0.5kg(lb는 1). 나머지는 ±1.
  void _nudge(int row, int col, int dir) {
    final inl = _in!;
    final c = _ctl(row, col);
    final String t;
    if (col == _cW) {
      final fine = HardwareKeyboard.instance.isShiftPressed;
      final step = inl.unit == WeightUnit.KG ? (fine ? 0.5 : 2.5) : (fine ? 1.0 : 5.0);
      t = stepWeightText(c.text, dir * step, inl.unit, allowNegative: inl.allowNegative);
    } else {
      final v = stepRepsText(c.text, dir.toDouble());
      t = col == _cRir && (int.tryParse(v) ?? 0) > 10 ? '10' : v;
    }
    c.value = TextEditingValue(text: t, selection: TextSelection(baseOffset: 0, extentOffset: t.length));
    inl.onChanged(row);
  }

  KeyEventResult _onKey(Object id, int col, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final row = _rowOf(id);
    if (row < 0 || _in == null) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hk = HardwareKeyboard.instance;
    final mod = hk.isAltPressed || hk.isControlPressed || hk.isMetaPressed;
    final down = k == LogicalKeyboardKey.arrowDown, up = k == LogicalKeyboardKey.arrowUp;
    if (up || down) {
      if (mod) {
        _nudge(row, col, up ? 1 : -1);
      } else {
        _focus(row + (down ? 1 : -1), col);
      }
      return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.tab && !mod) return _tab(row, col, hk.isShiftPressed);
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (row + 1 < widget.rows.length) {
        _focus(row + 1, col);
      } else if (widget.onAdd != null) {
        _pendingCol = col;
        _pendingAt = DateTime.now();
        widget.onAdd!();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final l = AppLocalizations.of(context);
    final rows = widget.rows;
    final inl = _in;
    final head = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final reorderable = widget.onReorder != null;
    final lastHeader = widget.lastHeader;
    final checkBuilder = widget.checkBuilder;

    Widget header() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (reorderable) const SizedBox(width: SetTable._handleW),
          SizedBox(
            width: SetTable._labelW,
            child: Text(widget.setHeader, style: head),
          ),
          Expanded(
            flex: 3,
            child: Text(widget.weightHeader, style: head, textAlign: TextAlign.center),
          ),
          Expanded(
            flex: 3,
            child: Text(widget.repsHeader, style: head, textAlign: TextAlign.center),
          ),
          if (lastHeader != null)
            Expanded(
              flex: 2,
              child: Text(
                lastHeader,
                style: head,
                textAlign: TextAlign.center,
              ),
            ),
          if (checkBuilder != null) const SizedBox(width: SetTable._checkW),
          if (inl != null) const SizedBox(width: SetTable._menuW),
        ],
      ),
    );

    Widget cell(String t, int flex) => Expanded(
      flex: flex,
      child: Text(
        t.isEmpty ? '–' : t,
        style: theme.textTheme.bodyLarge,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    Widget handle(int i) => ReorderableDragStartListener(
      index: i,
      child: SizedBox(
        key: rows[i].handleKey,
        width: SetTable._handleW,
        height: 48,
        child: const Icon(Icons.drag_handle, size: 20),
      ),
    );

    Widget rowBody(BuildContext context, int i) {
      final r = rows[i];
      return Material(
        color: r.selected ? colors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: r.rowKey,
          borderRadius: BorderRadius.circular(8),
          onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(i),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                if (reorderable) handle(i),
                SizedBox(
                  width: SetTable._labelW,
                  child: Text(
                    r.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: r.warmup
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                ),
                cell(r.weight, 3),
                cell(r.reps, 3),
                if (lastHeader != null) cell(r.last ?? '', 2),
                if (checkBuilder != null)
                  SizedBox(width: SetTable._checkW, child: checkBuilder(context, i)),
              ],
            ),
          ),
        ),
      );
    }

    Widget field(int i, int col, String code) {
      final e = inl!.entries[i];
      final r = rows[i];
      return _InlineCell(
        fieldKey: Key('${inl.keyPrefix}-cell-$code-${e.keyId}'),
        controller: _ctl(i, col),
        focusNode: _node(r.id, col),
        weight: col == _cW,
        allowNegative: inl.allowNegative,
        onChanged: () => inl.onChanged(_rowOf(r.id)),
      );
    }

    Widget inlineRow(BuildContext context, int i) {
      final r = rows[i];
      final inl = _in!;
      final e = inl.entries[i];
      final canDelete = inl.canDelete?.call(i) ?? true;
      return Material(
        color: r.selected ? colors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          key: r.rowKey,
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (reorderable) handle(i),
              SizedBox(
                width: SetTable._labelW,
                child: Tooltip(
                  message: l.setTableToggleWarmup,
                  child: InkWell(
                    key: Key('${inl.keyPrefix}-label-${e.keyId}'),
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      e.warmup = !e.warmup;
                      inl.onChanged(i);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        r.label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: r.warmup ? theme.colorScheme.onSurfaceVariant : null,
                          decoration: TextDecoration.underline,
                          decorationStyle: TextDecorationStyle.dotted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: field(i, _cW, 'w'),
                ),
              ),
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: e.repsMax == null
                      ? field(i, _cR, 'r')
                      : Row(
                          children: [
                            Expanded(child: field(i, _cR, 'r')),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 3),
                              child: Text('–'),
                            ),
                            Expanded(child: field(i, _cRm, 'rm')),
                          ],
                        ),
                ),
              ),
              if (lastHeader != null)
                e.rir == null
                    ? cell(r.last ?? '', 2)
                    : Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: field(i, _cRir, 'rir'),
                        ),
                      ),
              if (checkBuilder != null)
                SizedBox(width: SetTable._checkW, child: checkBuilder(context, i)),
              SizedBox(
                width: SetTable._menuW,
                child: RowMenu<String>(
                  key: Key('${inl.keyPrefix}-row-menu-${e.keyId}'),
                  onSelected: (v) {
                    switch (v) {
                      case 'warmup':
                        e.warmup = !e.warmup;
                        inl.onChanged(i);
                      case 'dup':
                        inl.onDuplicate(i);
                      case 'details':
                        inl.onDetails(i);
                      case 'delete':
                        inl.onDelete(i);
                    }
                  },
                  items: [
                    RowMenuItem(
                      key: Key('${inl.keyPrefix}-row-warmup-${e.keyId}'),
                      value: 'warmup',
                      label: l.setRowWarmup,
                    ),
                    RowMenuItem(
                      key: Key('${inl.keyPrefix}-row-dup-${e.keyId}'),
                      value: 'dup',
                      label: l.setRowDuplicate,
                      enabled: inl.canDuplicate,
                    ),
                    RowMenuItem(
                      key: Key('${inl.keyPrefix}-row-details-${e.keyId}'),
                      value: 'details',
                      label: l.setRowDetails,
                    ),
                    RowMenuItem(
                      key: Key('${inl.keyPrefix}-row-delete-${e.keyId}'),
                      value: 'delete',
                      label: l.commonDelete,
                      destructive: true,
                      enabled: canDelete,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final list = ReorderableListView.builder(
      key: widget.listKey,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: widget.onReorder ?? (_, _) {},
      proxyDecorator: (child, _, _) => Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        child: child,
      ),
      itemBuilder: (context, i) => KeyedSubtree(
        key: ValueKey(rows[i].id),
        child: inl == null ? rowBody(context, i) : inlineRow(context, i),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(),
        list,
        const SizedBox(height: 6),
        _DashedAddButton(
          key: widget.addKey,
          label: widget.addLabel,
          hint: widget.addHint,
          onTap: widget.onAdd,
        ),
        if (inl != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l.setTableInlineHint,
              key: Key('${inl.keyPrefix}-inline-hint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// 줄 안의 작은 숫자 입력 칸. 포커스를 받으면 글자를 모두 선택한다(키보드·마우스 모두).
class _InlineCell extends StatefulWidget {
  const _InlineCell({
    this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.weight,
    required this.allowNegative,
    required this.onChanged,
  });
  final Key? fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool weight, allowNegative;
  final VoidCallback onChanged;

  @override
  State<_InlineCell> createState() => _InlineCellState();
}

class _InlineCellState extends State<_InlineCell> {
  bool _fresh = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(_InlineCell old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  void _selectAll() {
    final c = widget.controller;
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  void _onFocus() {
    if (!widget.focusNode.hasFocus) {
      _fresh = false;
      return;
    }
    _fresh = true;
    _selectAll();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      textAlign: TextAlign.center,
      keyboardType: widget.weight
          ? TextInputType.numberWithOptions(decimal: true, signed: widget.allowNegative)
          : TextInputType.number,
      inputFormatters: [
        if (widget.weight)
          FilteringTextInputFormatter.allow(
            RegExp(widget.allowNegative ? r'[-0-9.,]' : r'[0-9.,]'),
          )
        else
          FilteringTextInputFormatter.digitsOnly,
      ],
      onChanged: (_) => widget.onChanged(),
      // 마우스로 누르면 캐럿이 놓이므로, 처음 포커스를 받은 누름만 다시 전체 선택한다.
      onTap: () {
        if (!_fresh) return;
        _fresh = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.focusNode.hasFocus) _selectAll();
        });
      },
      decoration: const InputDecoration(
        isDense: true,
        hintText: '–',
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      ),
    );
  }
}

class _DashedAddButton extends StatelessWidget {
  const _DashedAddButton({
    super.key,
    required this.label,
    this.hint,
    this.onTap,
  });
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final color = enabled ? theme.colorScheme.primary : theme.disabledColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: CustomPaint(
        painter: _DashedBorder(color: theme.colorScheme.outline, radius: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add, size: 18, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
                if (hint != null && hint!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      hint!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final PathMetric m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, (d + 4).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
