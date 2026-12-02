// 웹 기록 '표' 보기: 세트 한 줄씩, 기간·종목·프로그램 거르기, 열 머리로 정렬, 가상 스크롤, CSV 내려받기.
// 데이터는 앱의 로컬 DB(drift, 웹에서는 동기화된 사본)의 끝난 세션·세트에서 읽는다.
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
import '../../session/session_controller.dart' show exerciseMapProvider;
import '../../locations/locations_logic.dart' show locationsProvider;
import 'web_table_logic.dart';

/// 끝난 모든 세션(로컬 DB).
final webTableSessionsProvider = StreamProvider.autoDispose<List<Session>>(
  (ref) => ref.watch(sessionRepositoryProvider).watchFinishedSessions(),
);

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
  TableColumn.date: 104,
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
    final c = AppColors.of(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    final async = ref.watch(webTableRowsProvider(en));
    final names = ref.watch(webTableInstanceNamesProvider).value ?? const <String, String>{};
    // 설정(단위)이 바뀌면 다시 그린다.
    ref.watch(settingsProvider.select((s) => s.exerciseUnits));

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(l.webTableLoadFailed, style: TextStyle(color: c.fail))),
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
        final totalW = _widths.values.fold(0.0, (a, b) => a + b);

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
                  options: [
                    if (hasFree) (freeProgramKey, l.webTableFree),
                    for (final id in progOptions) (id, names[id] ?? l.webTableProgram),
                  ],
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(programKey: v)),
                ),
                _FilterMenu(
                  key: const Key('web-table-location'),
                  label: l.webTableFilterLocation,
                  allLabel: l.webTableAll,
                  value: _filter.locationKey,
                  options: [
                    if (hasNoLoc) (noLocationKey, l.histLocFilterNone),
                    for (final e in locOptions.entries) (e.key, e.value),
                  ],
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(locationKey: v)),
                ),
                Text(l.webTableCount(rows.length), key: const Key('web-table-count'), style: TextStyle(color: c.fg2)),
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
            const SizedBox(height: 12),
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
                            _HeaderRow(
                              l: l,
                              sortCol: _sortCol,
                              ascending: _asc,
                              onSort: _sortBy,
                              title: (col) => _header(l, col),
                            ),
                            Divider(height: 1, color: c.line),
                            Expanded(
                              child: rows.isEmpty
                                  ? Center(
                                      child: Text(l.webTableEmpty, key: const Key('web-table-empty'), style: TextStyle(color: c.fg2)),
                                    )
                                  : ListView.builder(
                                      key: const Key('web-table-list'),
                                      itemExtent: _rowHeight,
                                      itemCount: rows.length,
                                      itemBuilder: (_, i) {
                                        final r = rows[i];
                                        return _DataRow(
                                          index: i,
                                          row: r,
                                          l: l,
                                          label: _sessionLabel(l, names, r),
                                          unit: _unitOf(r.exerciseId),
                                          onTap: () => context.push(Routes.sessionDetail(r.sessionId)),
                                        );
                                      },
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
  const _FilterMenu({
    super.key,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.onChanged,
  });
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
              for (final o in options) DropdownMenuItem<String?>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis)),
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
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: sortCol == col ? c.fg : c.fg2,
                            ),
                          ),
                        ),
                        if (sortCol == col) Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: c.fg),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DataRow extends StatelessWidget {
  const _DataRow({required this.index, required this.row, required this.l, required this.label, required this.unit, required this.onTap});
  final int index;
  final TableSetRow row;
  final AppLocalizations l;
  final String label;
  final WeightUnit unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final r = row;
    Widget cell(TableColumn col, String text, {Color? color, FontWeight? weight}) => SizedBox(
      width: _widths[col],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: _rightCols.contains(col) ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: color ?? c.fg, fontWeight: weight),
          ),
        ),
      ),
    );
    return InkWell(
      key: Key('web-table-row-$index'),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line.withValues(alpha: 0.5)))),
        child: Row(
          children: [
            cell(TableColumn.date, dateText(r.startedAt)),
            cell(TableColumn.session, label, color: c.fg2),
            cell(TableColumn.location, r.locationText, color: c.fg2),
            cell(TableColumn.exercise, r.exerciseName),
            cell(TableColumn.machine, r.machineName, color: c.fg2),
            cell(TableColumn.setNo, r.isWarmup ? l.sessionWarmupShort : '${r.setNo}', color: c.fg2),
            cell(TableColumn.weight, weightText(r, unit), weight: FontWeight.w600),
            cell(TableColumn.reps, repsText(r)),
            cell(TableColumn.effort, effortText(r, rpeLabel: l.sessionRpe, rirLabel: l.sessionRir), color: c.fg2),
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
                          Text('PR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.pr)),
                        ],
                      ),
                    )
                  : null,
            ),
            cell(TableColumn.note, r.note ?? '', color: c.fg2),
          ],
        ),
      ),
    );
  }
}
