// 표 보기 본체: 날 고르기 줄, 격자, 선택한 칸 한꺼번에 고치기 막대, 오른쪽 정보 칸, 단축키 안내.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/theme.dart';
import '../../../core/ui/form_sheet.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../editor_common.dart';
import '../editor_labels.dart';
import '../program_definition.dart';
import 'grid_controller.dart';
import 'grid_model.dart';
import 'rx.dart';
import 'table_grid.dart';

class TableEditorView extends StatefulWidget {
  const TableEditorView({
    super.key,
    required this.controller,
    required this.names,
    required this.errors,
    required this.onEditRule,
    required this.onPickExercise,
  });

  final GridController controller;
  final LiftNames names;
  final EditorErrors errors;

  /// 종목 키의 증량 규칙 고치기(기존 규칙 시트).
  final void Function(String liftKey) onEditRule;
  final Future<({String id, String? keyName})?> Function() onPickExercise;

  @override
  State<TableEditorView> createState() => _TableEditorViewState();
}

class _TableEditorViewState extends State<TableEditorView> {
  final GlobalKey<TableGridState> _grid = GlobalKey<TableGridState>();

  GridController get g => widget.controller;

  @override
  void initState() {
    super.initState();
    g.addListener(_rebuild);
  }

  @override
  void didUpdateWidget(TableEditorView old) {
    super.didUpdateWidget(old);
    if (old.controller != g) {
      old.controller.removeListener(_rebuild);
      g.addListener(_rebuild);
    }
  }

  @override
  void dispose() {
    g.removeListener(_rebuild);
    for (final t in _tmCtls.values) {
      t.dispose();
    }
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    g.sync();
    final c = AppColors.of(context);
    final l = AppLocalizations.of(context);
    return Column(
      key: const Key('table-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(context, l, c),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: TableGrid(key: _grid, controller: g, errors: widget.errors, names: widget.names, onPickExercise: widget.onPickExercise),
                      ),
                      if (g.rows.isNotEmpty) _selectionBar(context, l, c),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(width: 300, child: _sidePanel(context, l, c)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _hints(l, c),
      ],
    );
  }

  // ---------------------------------------------------------------- 위 줄

  Widget _toolbar(BuildContext context, AppLocalizations l, AppColors c) {
    final all = g.collapsed.isEmpty;
    int? only;
    if (g.collapsed.length == g.def.days.length - 1 && g.def.days.length > 1) {
      for (var i = 0; i < g.def.days.length; i++) {
        if (!g.collapsed.contains(i)) only = i;
      }
    }
    Widget pill(String label, bool selected, VoidCallback onTap, {Key? key, bool dashed = false}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: key,
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        side: BorderSide(color: selected ? c.accent : c.line, style: dashed ? BorderStyle.solid : BorderStyle.solid),
        selectedColor: c.accentSoft,
        labelStyle: TextStyle(fontSize: 13, color: selected ? c.accentStrong : (dashed ? c.accentStrong : null), fontWeight: selected ? FontWeight.w600 : FontWeight.w400),
      ),
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 6,
      children: [
        Padding(padding: const EdgeInsets.only(right: 8), child: Text(l.webGridDays, style: TextStyle(fontSize: 12, color: c.fg2))),
        pill(l.webGridAllDays, all, () => g.showOnly(null), key: const Key('grid-days-all')),
        for (var i = 0; i < g.def.days.length; i++)
          pill('${i + 1} ${g.def.day(i)['name'] ?? ''}', !all && only == i, () => g.showOnly(i), key: Key('grid-days-$i')),
        if (g.def.days.length < 14) pill(l.webGridAddDay, false, g.addDay, key: const Key('grid-add-day'), dashed: true),
        const SizedBox(width: 16),
        OutlinedButton(key: const Key('grid-add-week'), onPressed: g.layout.weeks >= 52 ? null : g.addWeek, child: Text(l.webGridAddWeek)),
        const SizedBox(width: 16),
        InkWell(
          onTap: () => g.setShowKg(!g.showKg),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(key: const Key('grid-show-kg'), value: g.showKg, onChanged: (v) => g.setShowKg(v ?? false)),
              Text(l.webGridShowKg, style: TextStyle(fontSize: 13, color: c.fg2)),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 선택 막대

  String _selDescription(AppLocalizations l) {
    final colName = g.c0 == g.c1
        ? _colName(l, g.c0)
        : '${_colName(l, g.c0)}~${_colName(l, g.c1)}';
    final rows = [for (var r = g.r0; r <= g.r1; r++) g.rows[r]];
    final one = rows.every((r) => r.d == rows.first.d && r.e == rows.first.e);
    String target;
    if (one) {
      final key = g.def.exercise(rows.first.d, rows.first.e)['lift'] as String? ?? '';
      target = widget.names.labelFor(g.def, key);
      target = rows.length == 1 ? '$target ${l.webGridSetNo(rows.first.s + 1)}' : '$target ${l.webGridSetRange(rows.first.s + 1, rows.last.s + 1)}';
    } else {
      target = l.webGridManyExercises(rows.length);
    }
    return '$colName $target';
  }

  String _colName(AppLocalizations l, int col) {
    final lay = g.layout;
    if (col == 0) return l.webGridColCount;
    if (lay.isRx(col)) return lay.weekly ? l.webGridWeekN(col) : l.webGridColSingle;
    return l.webGridColRest;
  }

  Widget _barButton(String label, VoidCallback? onTap, {Key? key, bool danger = false}) {
    final c = AppColors.of(context);
    final color = danger ? c.fail : c.accentStrong;
    return OutlinedButton(
      key: key,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: Theme.of(context).colorScheme.surface,
        side: BorderSide(color: danger ? c.fail : c.accent),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13),
      ),
      child: Text(label),
    );
  }

  void _report(OpResult r) {
    if (r.failed > 0) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.webGridSkipped(r.failed))));
    }
    _grid.currentState?.focusGrid();
  }

  Future<void> _pickReps() async {
    final l = AppLocalizations.of(context);
    final ctl = TextEditingController();
    final n = await showFormSheet<int>(
      context,
      builder: (_) => FormSheet<int>(
        title: l.webGridBulkRepsTitle,
        submitLabel: l.webGridBulkRepsApply,
        children: [
          TextField(
            key: const Key('bulk-reps-field'),
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: l.webGridBulkRepsLabel),
          ),
        ],
        onSubmit: () async {
          final v = int.tryParse(ctl.text);
          return (v == null || v > 100) ? null : v;
        },
      ),
    );
    if (n != null && mounted) _report(g.setRepsSel(n));
  }

  Widget _selectionBar(BuildContext context, AppLocalizations l, AppColors c) {
    final hasRx = g.selectionHasRx;
    return Container(
      key: const Key('grid-selection-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: c.accentSoft, border: Border(top: BorderSide(color: c.line))),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text(
            key: const Key('grid-selection-text'),
            '${l.webGridSelected(g.selectedCount)} · ${_selDescription(l)}',
            style: TextStyle(fontWeight: FontWeight.w600, color: c.accentStrong, fontSize: 13),
          ),
          _barButton('+2.5%', g.selectionHasPct ? () => _report(g.adjustPctSel(0.025)) : null, key: const Key('bulk-pct-up')),
          _barButton('−2.5%', g.selectionHasPct ? () => _report(g.adjustPctSel(-0.025)) : null, key: const Key('bulk-pct-down')),
          _barButton('+2.5kg', g.selectionHasKg ? () => _report(g.adjustKgSel(2.5)) : null, key: const Key('bulk-kg-up')),
          _barButton('−2.5kg', g.selectionHasKg ? () => _report(g.adjustKgSel(-2.5)) : null, key: const Key('bulk-kg-down')),
          _barButton(l.webGridBulkReps, hasRx ? _pickReps : null, key: const Key('bulk-reps')),
          _barButton('${l.webGridBulkFillRight} Ctrl+R', () => _report(g.fillRightSel()), key: const Key('bulk-fill-right')),
          _barButton(g.selectionAmrapOn ? l.webGridBulkAmrapOff : l.webGridBulkAmrapOn, hasRx ? () {
            g.toggleAmrapSel();
            _grid.currentState?.focusGrid();
          } : null, key: const Key('bulk-amrap')),
          _barButton(l.webGridBulkClear, () => _report(g.clear()), key: const Key('bulk-clear'), danger: true),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 오른쪽 칸

  void _jump(GridError e) {
    final r = e.row;
    if (r == null) return;
    if (g.collapsed.contains(r.d)) g.toggleDay(r.d);
    g.selectCell(r, e.cols.isEmpty ? 1 : e.cols.first);
    _grid.currentState?.focusGrid();
  }

  Widget _card({required Widget child, Color? color, Color? border, Key? key}) {
    final c = AppColors.of(context);
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.surface,
        border: Border.all(color: border ?? c.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }

  /// 이 키가 TM 을 빌려 쓰는 맨 위 키(tmFrom 을 따라간 끝).
  String _tmRoot(String key) {
    var k = key;
    for (var i = 0; i < 5; i++) {
      final from = (g.def.lifts[k] as Map?)?['tmFrom'];
      if (from is! String) return k;
      k = from;
    }
    return k;
  }

  Widget _sidePanel(BuildContext context, AppLocalizations l, AppColors c) {
    final theme = Theme.of(context);
    final r = g.focusRowData;
    final lay = g.layout;
    final errs = gridErrors(g.def, widget.errors, lay);
    return ListView(
      key: const Key('grid-side'),
      children: [
        if (r != null) ..._selectionCards(context, l, c, theme, r, lay),
        if (errs.isNotEmpty) ...[
          const SizedBox(height: 12),
          _card(
            key: const Key('grid-errors'),
            color: c.failSoft,
            border: c.fail,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.webGridFixCount(errs.length), style: TextStyle(fontWeight: FontWeight.w700, color: c.fail, fontSize: 14)),
                for (var i = 0; i < errs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_errLabel(l, errs[i]), style: const TextStyle(fontSize: 13)),
                        if (errs[i].row != null)
                          TextButton(
                            key: Key('grid-error-jump-$i'),
                            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 28), foregroundColor: c.fail, alignment: Alignment.centerLeft),
                            onPressed: () => _jump(errs[i]),
                            child: Text(l.webGridGoToCell),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _errLabel(AppLocalizations l, GridError e) {
    final r = e.row;
    if (r == null) return e.message;
    final key = g.def.exercise(r.d, r.e)['lift'] as String? ?? '';
    final week = e.cols.length == 1 && g.layout.weekly ? ' · ${l.webGridWeekN(e.cols.first)}' : '';
    return '${g.def.day(r.d)['name'] ?? ''} ${widget.names.labelFor(g.def, key)} ${l.webGridSetNo(r.s + 1)}$week: ${e.message}';
  }

  List<Widget> _selectionCards(BuildContext context, AppLocalizations l, AppColors c, ThemeData theme, GridRow r, GridLayout lay) {
    final ex = g.def.exercise(r.d, r.e);
    final key = ex['lift'] as String? ?? '';
    final label = widget.names.labelFor(g.def, key);
    final week = lay.isRx(g.focusCol) ? lay.weekOf(g.focusCol) : (lay.weekly ? 1 : null);
    final title = lay.weekly && week != null ? '${l.webGridWeekN(week)} · $label' : label;
    final sets = g.def.sets(r.d, r.e);
    final root = _tmRoot(key);
    final tm = tmOf(g.def, key, g.tmAll);
    final step = (g.def.json['roundingKg'] as num?)?.toDouble() ?? 2.5;
    final usesTm = sets.any((s) {
      final k = rxFromLoad(s as Json).kind;
      return k == RxKind.pct;
    });
    final rule = g.def.progression[key];
    final unit = WeightUnit.KG;
    return [
      _card(
        key: const Key('grid-side-sets'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              usesTm ? (tm != null ? l.webGridTmBasis(fmtN(tm), fmtN(step)) : l.webGridTmUnknown) : l.webGridRounding(fmtN(step)),
              key: const Key('grid-side-basis'),
              style: TextStyle(fontSize: 12, color: c.fg2),
            ),
            if (usesTm && (tm == null || g.tmInput.containsKey(root)))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  key: Key('grid-tm-input-$root'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(isDense: true, labelText: l.webGridTmInput, suffixText: 'kg'),
                  controller: _tmCtl(root),
                  onChanged: (v) => g.setTmInput(root, double.tryParse(v.replaceAll(',', '.'))),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (var s = 0; s < sets.length; s++) _setTile(context, l, c, r, s, week, lay)],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        key: const Key('grid-side-rule'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.webGridRuleTitle(label), style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              rule is Map ? ruleSummary(l, rule.cast<String, dynamic>(), unit) : ruleTypeNames(l)['NONE']!,
              key: const Key('grid-side-rule-text'),
              style: const TextStyle(fontSize: 13),
            ),
            TextButton(
              key: const Key('grid-edit-rule'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32), alignment: Alignment.centerLeft),
              onPressed: () => widget.onEditRule(key),
              child: Text(l.webGridEditRule),
            ),
          ],
        ),
      ),
    ];
  }

  final Map<String, TextEditingController> _tmCtls = {};
  TextEditingController _tmCtl(String root) => _tmCtls.putIfAbsent(root, () => TextEditingController(text: g.tmInput[root] == null ? '' : fmtN(g.tmInput[root]!)));

  Widget _setTile(BuildContext context, AppLocalizations l, AppColors c, GridRow r, int s, int? week, GridLayout lay) {
    final row = GridRow(r.d, r.e, s);
    final set = setOf(g.def, row);
    final rx = effectiveRx(set, week);
    final count = (set['count'] as num?)?.toInt() ?? 1;
    String main;
    String sub;
    if (rx.skip) {
      main = '—';
      sub = l.webGridSkipNote;
    } else {
      final kg = computeKgFor(g.def, row, week, tm: g.tmAll, working: g.working);
      main = kg != null
          ? fmtN(kg)
          : switch (rx.kind) {
              RxKind.pct || RxKind.working => formatRx(Rx(kind: rx.kind, value: rx.value, reps: null)).replaceAll(' ×', '').trim(),
              RxKind.kg => fmtN(rx.value ?? 0),
              RxKind.bodyweight => l.webGridBodyweight,
              _ => '-',
            };
      final reps = rx.reps == null ? '?' : (rx.repsMax != null ? '${rx.reps}~${rx.repsMax}' : '${rx.reps}${rx.amrap ? '+' : ''}');
      sub = '×$reps${count > 1 ? ' · ${l.webGridSetsOf(count)}' : ''}';
    }
    return Container(
      key: Key('grid-side-set-$s'),
      width: 82,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(10)),
      child: Column(
        children: [
          Text(l.webGridSetNo(s + 1), style: TextStyle(fontSize: 11, color: c.fg2)),
          Text(main, style: AppNum.style(context, 20)),
          Text(sub, style: TextStyle(fontSize: 11, color: c.fg2), textAlign: TextAlign.center),
        ],
      ),
    );
  }

  Widget _hints(AppLocalizations l, AppColors c) {
    Widget h(String k, String t) => Text.rich(TextSpan(children: [TextSpan(text: k, style: TextStyle(fontWeight: FontWeight.w700, color: c.fg)), TextSpan(text: ' $t')]), style: TextStyle(fontSize: 12, color: c.fg2));
    return Wrap(
      key: const Key('grid-hints'),
      spacing: 16,
      runSpacing: 4,
      children: [
        h(l.webGridHintArrowsKey, l.webGridHintArrows),
        h('Shift+${l.webGridHintArrowsKey}', l.webGridHintRange),
        h('Enter', l.webGridHintEdit),
        h('Ctrl+C / V', l.webGridHintCopy),
        h('Ctrl+D', l.webGridHintFillDown),
        h('Ctrl+R', l.webGridHintFillRight),
        h('Ctrl+Z', l.webGridHintUndo),
        h('Ctrl+Enter', l.webGridHintAddExercise),
      ],
    );
  }
}
