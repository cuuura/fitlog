// '시트에서 붙여넣기' 큰 시트: 붙여넣기 → 열 뜻 맞추기 → 종목 이름 맞추기 → 어디에 넣을지.
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../core/ui/wide_sheet.dart';
import '../../../l10n/gen/app_localizations.dart';
import 'paste_import.dart';
import 'rx.dart';

class PasteSheetResult {
  const PasteSheetResult({required this.draft, required this.mode, required this.name});
  final PasteDraft draft;
  final PasteMode mode;
  final String name;
}

Future<PasteSheetResult?> showPasteSheet(
  BuildContext context, {
  required List<ExerciseOption> options,
  required String currentName,
  String initialText = '',
}) => showWideSheet<PasteSheetResult>(
  context,
  builder: (_) => PasteSheet(options: options, currentName: currentName, initialText: initialText),
);

class PasteSheet extends StatefulWidget {
  const PasteSheet({super.key, required this.options, required this.currentName, this.initialText = ''});
  final List<ExerciseOption> options;
  final String currentName;
  final String initialText;

  @override
  State<PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<PasteSheet> {
  late final TextEditingController _raw = TextEditingController(text: widget.initialText);
  late final TextEditingController _name = TextEditingController();
  late final NameMatcher _matcher = NameMatcher(widget.options);
  PasteTable? _table;
  PasteDraft? _draft;
  final Map<String, String> _manual = {};
  PasteMode _mode = PasteMode.newProgram;

  @override
  void initState() {
    super.initState();
    if (widget.initialText.isNotEmpty) _read();
  }

  @override
  void dispose() {
    _raw.dispose();
    _name.dispose();
    super.dispose();
  }

  void _read() {
    _table = readPaste(_raw.text);
    _manual.clear();
    _rebuild();
  }

  void _rebuild() {
    final t = _table;
    if (t == null) {
      _draft = null;
      return;
    }
    final d = buildDraft(t);
    matchNames(d, _matcher);
    _manual.forEach((raw, id) => d.assign(raw, id));
    _draft = d;
  }

  void _setRole(int i, PasteCol r) {
    final t = _table!;
    setState(() {
      // 같은 뜻(주 제외)은 한 열에만: 다른 열이 이미 가지고 있으면 그 열은 쓰지 않음으로.
      if (r.kind != 'ignore' && r.kind != 'week') {
        for (var j = 0; j < t.roles.length; j++) {
          if (j != i && t.roles[j].kind == r.kind) t.roles[j] = ignoreCol;
        }
      } else if (r.kind == 'week') {
        for (var j = 0; j < t.roles.length; j++) {
          if (j != i && t.roles[j] == r) t.roles[j] = ignoreCol;
        }
      }
      t.roles[i] = r;
      _rebuild();
    });
  }

  String _roleLabel(AppLocalizations l, PasteCol r) => switch (r.kind) {
    'day' => l.webGridRoleDay,
    'order' => l.webGridRoleOrder,
    'lift' => l.webGridRoleLift,
    'role' => l.webGridRoleRole,
    'count' => l.webGridRoleCount,
    'setIndex' => l.webGridRoleSetIndex,
    'rx' => l.webGridRoleRx,
    'reps' => l.webGridRoleReps,
    'load' => l.webGridRoleLoad,
    'rest' => l.webGridRoleRest,
    'week' => l.webGridWeekN(r.week!),
    _ => l.webGridRoleIgnore,
  };

  bool get _ready {
    final d = _draft;
    return d != null && d.days.isNotEmpty && d.unresolved.isEmpty;
  }

  void _submit() {
    final d = _draft!;
    // 맞춘 이름을 기억한다(다음부터 자동).
    for (final e in d.allExercises) {
      if (e.exerciseId != null) rememberedNames[normName(e.rawLift)] = e.exerciseId!;
    }
    final name = _name.text.trim().isEmpty ? AppLocalizations.of(context).webGridPasteDefaultName : _name.text.trim();
    Navigator.pop(context, PasteSheetResult(draft: d, mode: _mode, name: name.length > 80 ? name.substring(0, 80) : name));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final d = _draft;
    final step = _table == null ? 1 : (_ready ? 3 : 2);
    Widget pill(int n, String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: step == n ? c.accent : c.surface3, borderRadius: BorderRadius.circular(999)),
      child: Text(
        '$n $label',
        style: TextStyle(fontSize: 12, color: step == n ? c.onAccent : c.fg2, fontWeight: step == n ? FontWeight.w600 : FontWeight.w400),
      ),
    );
    final rowCount = d?.rowCount ?? 0;
    return WideSheetFrame(
      title: l.webGridPasteTitle,
      closeKey: const Key('paste-close'),
      headerExtra: Wrap(spacing: 6, children: [pill(1, l.webGridPasteStep1), pill(2, l.webGridPasteStep2), pill(3, l.webGridPasteStep3)]),
      body: LayoutBuilder(
        builder: (context, box) {
          final left = _leftColumn(l, c);
          final right = _rightColumn(l, c);
          if (box.maxWidth < 760) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 16), right]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 320, child: left),
              const SizedBox(width: 20),
              Expanded(child: right),
            ],
          );
        },
      ),
      footer: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 10,
        children: [
          Text(l.webGridPasteWhere, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          SegmentedButton<PasteMode>(
            key: const Key('paste-mode'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: PasteMode.newProgram, label: Text(l.webGridPasteModeNew, key: const Key('paste-mode-new'))),
              ButtonSegment(value: PasteMode.addDays, label: Text(l.webGridPasteModeAdd, key: const Key('paste-mode-add'))),
              ButtonSegment(value: PasteMode.replace, label: Text(l.webGridPasteModeReplace, key: const Key('paste-mode-replace'))),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          if (_mode == PasteMode.newProgram)
            SizedBox(
              width: 220,
              child: TextField(
                key: const Key('paste-name'),
                controller: _name,
                maxLength: 80,
                decoration: InputDecoration(isDense: true, labelText: l.webGridPasteNameLabel, hintText: l.webGridPasteDefaultName, counterText: ''),
              ),
            ),
          FilledButton(
            key: const Key('paste-submit'),
            onPressed: _ready ? _submit : null,
            child: Text(l.webGridPasteSubmit(rowCount)),
          ),
        ],
      ),
    );
  }

  Widget _leftColumn(AppLocalizations l, AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.webGridPasteRaw, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(height: 8),
        TextField(
          key: const Key('paste-raw'),
          controller: _raw,
          minLines: 12,
          maxLines: 14,
          style: const TextStyle(fontFamily: AppTheme.uiFamily, fontSize: 12.5, height: 1.5),
          decoration: InputDecoration(filled: true, fillColor: c.surface2, hintText: l.webGridPasteHint),
          onChanged: (_) => setState(_read),
        ),
        const SizedBox(height: 8),
        Text(l.webGridPasteHelp, style: TextStyle(fontSize: 12, color: c.fg2)),
      ],
    );
  }

  Widget _rightColumn(AppLocalizations l, AppColors c) {
    final t = _table;
    final d = _draft;
    if (t == null || d == null) {
      return Container(
        key: const Key('paste-empty'),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Text(l.webGridPasteEmpty, style: TextStyle(color: c.fg2)),
      );
    }
    final format = '${t.isWeekly ? l.webGridPasteFormatWeekly : l.webGridPasteFormatSets} · ${t.hasHeader ? l.webGridPasteHeaderYes : l.webGridPasteHeaderNo}';
    final unresolved = d.unresolved;
    final matchedRaw = [
      for (final n in d.rawNames)
        if (!unresolved.contains(n)) n,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(l.webGridPasteRead, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Container(
              key: const Key('paste-format'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(999)),
              child: Text(format, style: TextStyle(fontSize: 12, color: c.accentStrong)),
            ),
            Text(
              key: const Key('paste-summary'),
              l.webGridPasteSummary(d.rowCount, d.days.length, d.weeks),
              style: TextStyle(fontSize: 12, color: c.fg2),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _previewTable(l, c, t, d),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (matchedRaw.isNotEmpty)
              Container(
                key: const Key('paste-matched'),
                constraints: const BoxConstraints(minWidth: 260, maxWidth: 520),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(10)),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${l.webGridPasteMatched(matchedRaw.length)} ',
                        style: TextStyle(fontWeight: FontWeight.w700, color: c.accentStrong),
                      ),
                      TextSpan(text: matchedRaw.map((n) => '$n → ${_nameOf(d, n)}').join(', ')),
                    ],
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            if (unresolved.isNotEmpty)
              Container(
                key: const Key('paste-unmatched'),
                constraints: const BoxConstraints(minWidth: 260, maxWidth: 520),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: c.failSoft, borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.webGridPasteUnmatched(unresolved.length), style: TextStyle(fontWeight: FontWeight.w700, color: c.fail, fontSize: 13)),
                    for (final raw in unresolved) _unmatchedRow(l, c, raw),
                  ],
                ),
              ),
          ],
        ),
        if (d.warnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('paste-warnings'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: c.prSoft, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final w in d.warnings.take(6)) Text(w, style: const TextStyle(fontSize: 12))],
            ),
          ),
        ],
      ],
    );
  }

  String _nameOf(PasteDraft d, String raw) {
    final id = d.allExercises.firstWhere((e) => e.rawLift == raw).exerciseId;
    return widget.options.where((o) => o.id == id).firstOrNull?.nameKo ?? raw;
  }

  Widget _unmatchedRow(AppLocalizations l, AppColors c, String raw) {
    final sug = _matcher.suggest(raw);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text('$raw →', style: const TextStyle(fontSize: 13)),
          DropdownButton<String>(
            key: Key('paste-pick-$raw'),
            isDense: true,
            hint: Text(l.webGridPastePick),
            value: _manual[raw],
            items: [
              for (var i = 0; i < sug.length; i++)
                DropdownMenuItem(value: sug[i].id, child: Text(i == 0 ? '${sug[i].nameKo} ${l.webGridPasteRecommended}' : sug[i].nameKo)),
              for (final o in widget.options)
                if (!sug.any((s) => s.id == o.id)) DropdownMenuItem(value: o.id, child: Text(o.nameKo)),
            ],
            onChanged: (id) {
              if (id == null) return;
              setState(() {
                _manual[raw] = id;
                _draft!.assign(raw, id);
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _previewTable(AppLocalizations l, AppColors c, PasteTable t, PasteDraft d) {
    double w(PasteCol r) => switch (r.kind) {
      'lift' => 190,
      'week' || 'rx' => 104,
      'role' || 'rest' || 'load' => 80,
      'ignore' => 90,
      _ => 70,
    };
    final liftCol = t.roles.indexWhere((r) => r.kind == 'lift');
    final options = <PasteCol>[
      const PasteCol('day'),
      const PasteCol('order'),
      const PasteCol('lift'),
      const PasteCol('role'),
      const PasteCol('count'),
      const PasteCol('setIndex'),
      const PasteCol('rx'),
      const PasteCol('reps'),
      const PasteCol('load'),
      const PasteCol('rest'),
      for (var i = 1; i <= (t.weeks < 4 ? 6 : t.weeks + 2); i++) PasteCol('week', i),
      ignoreCol,
    ];
    final rows = t.body.take(30).toList();
    final unresolved = d.unresolved.toSet();
    return Container(
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: c.surface2,
              child: Row(
                children: [
                  for (var i = 0; i < t.roles.length; i++)
                    SizedBox(
                      width: w(t.roles[i]),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.hasHeader ? t.header[i] : '', style: TextStyle(fontSize: 11, color: c.fg2), maxLines: 1, overflow: TextOverflow.ellipsis),
                            DropdownButton<String>(
                              key: Key('paste-role-$i'),
                              isDense: true,
                              isExpanded: true,
                              value: t.roles[i].id,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12, color: c.fg),
                              items: [
                                for (final o in options)
                                  DropdownMenuItem(value: o.id, child: Text(_roleLabel(l, o), style: const TextStyle(fontSize: 12))),
                              ],
                              onChanged: (v) => v == null ? null : _setRole(i, PasteCol.fromId(v)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final r in rows)
              Container(
                decoration: BoxDecoration(
                  color: liftCol >= 0 && unresolved.contains(r[liftCol].trim()) ? c.failSoft : null,
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < t.roles.length; i++)
                      SizedBox(
                        width: w(t.roles[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: _previewCell(l, c, t, d, r, i, unresolved),
                        ),
                      ),
                  ],
                ),
              ),
            if (t.body.length > rows.length)
              Padding(padding: const EdgeInsets.all(8), child: Text('… +${t.body.length - rows.length}', style: TextStyle(color: c.fg2, fontSize: 12))),
          ],
        ),
      ),
    );
  }

  Widget _previewCell(AppLocalizations l, AppColors c, PasteTable t, PasteDraft d, List<String> r, int i, Set<String> unresolved) {
    final role = t.roles[i];
    final raw = r[i];
    if (role.kind == 'lift') {
      final ex = d.allExercises.where((e) => e.rawLift == raw.trim()).firstOrNull;
      final id = ex?.exerciseId;
      final name = id == null ? null : widget.options.where((o) => o.id == id).firstOrNull?.nameKo;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name ?? raw, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            name == null ? l.webGridPastePickPlease : (ex?.matchNote ?? (name == raw ? '' : '$raw ${l.webGridPasteMatchedFrom}')),
            style: TextStyle(fontSize: 11, color: name == null ? c.fail : c.accentStrong),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
    }
    var text = raw;
    if (role.kind == 'week' || role.kind == 'rx') {
      try {
        text = formatRx(parseRx(raw));
      } on RxFormatException {
        text = raw;
      }
    }
    return Text(
      text,
      style: role.kind == 'week' || role.kind == 'rx' ? AppNum.style(context, 14) : const TextStyle(fontSize: 13),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
