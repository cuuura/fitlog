// 웹 넓은 화면 전용 '3대 1RM' 화면: 합계·측정 추가, 3종목 현재 값 카드, 추이 그래프와 측정 기록 표.
// 앱·좁은 화면은 기존 [Big3Page] 를 그대로 쓴다([Big3Entry]).
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/api/program_dto.dart' show OneRmMeasurement;
import '../../../core/big3.dart';
import '../../../core/clock.dart';
import '../../../core/ids.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../core/ui/row_menu.dart';
import '../../../core/ui/undo.dart';
import '../../../core/units.dart';
import '../../../data/providers.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../analysis/analysis_widgets.dart' show AnCard, AnChip, Tone;
import '../../exercise_picker/exercise_labels.dart';
import '../../me/big3_level_badge.dart';
import '../../me/big3_logic.dart';
import '../../me/big3_page.dart';
import '../../progress/exercise_progress_page.dart' show RingDot, exerciseProgressProvider;
import '../../progress/progress_logic.dart';
import '../../records/exercise_records_page.dart' show exerciseRecordsProvider, oneRmListProvider;
import '../../records/one_rm_sheet.dart';
import '../../session/session_controller.dart' show exerciseMapProvider;
import '../../session/session_format.dart';
import '../web_mode.dart';

/// Routes.big3 의 화면: 웹 넓은 화면이면 [WebBig3Page], 아니면 기존 [Big3Page].
class Big3Entry extends ConsumerWidget {
  const Big3Entry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      useWideWeb(context, ref) ? const WebBig3Page() : const Big3Page();
}

class _Row {
  const _Row(this.lift, this.m);
  final int lift;
  final OneRmMeasurement m;
}

class WebBig3Page extends ConsumerStatefulWidget {
  const WebBig3Page({super.key});

  @override
  ConsumerState<WebBig3Page> createState() => _WebBig3PageState();
}

class _WebBig3PageState extends ConsumerState<WebBig3Page> {
  /// -1 = 전체(그래프는 3종목 겹쳐 그림, 표는 전체), 0~2 = 한 종목.
  int _filter = -1;
  ProgressPeriod _period = ProgressPeriod.m6;

  String _periodLabel(AppLocalizations l, ProgressPeriod p) => switch (p) {
    ProgressPeriod.m3 => l.progressPeriod3m,
    ProgressPeriod.m6 => l.progressPeriod6m,
    ProgressPeriod.y1 => l.progressPeriod1y,
    ProgressPeriod.all => l.progressPeriodAll,
  };

  String _liftName(AppLocalizations l, int i) {
    final lift = big3Lifts[i];
    final names = ref.read(exerciseMapProvider).value;
    final ex = names?[lift.id];
    return ex == null ? lift.fullName(l) : exerciseDisplayName(context, ex);
  }

  void _refresh(String id) {
    ref.invalidate(exerciseRecordsProvider(id));
    ref.invalidate(oneRmListProvider(id));
    ref.invalidate(exerciseProgressProvider);
  }

  void _retry() {
    ref.invalidate(big3CurrentsProvider);
    for (final id in big3Ids) {
      _refresh(id);
    }
  }

  Future<void> _add(String id) => showAddOneRmSheet(context, exerciseId: id, choices: big3Ids);

  /// 확인 없이 지우고 되돌리기를 보여 준다. 되돌리기는 새 id 로 같은 값을 다시 넣는다.
  Future<void> _delete(_Row r) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(recordsRepositoryProvider);
    final id = big3Lifts[r.lift].id;
    final m = r.m;
    try {
      await repo.deleteOneRm(m.id);
      _refresh(id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.recordsActionFailed)));
      return;
    }
    showUndoSnack(
      messenger,
      l,
      message: l.recordsOneRmDeleted,
      onUndo: () async {
        await repo.addOneRm(
          id,
          OneRmMeasurement(
            id: newId(),
            weightKg: m.weightKg,
            measuredAt: m.measuredAt,
            note: m.note,
            method: m.method,
            reps: m.reps,
            sourceWeightKg: m.sourceWeightKg,
          ),
        );
        _refresh(id);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final currents = ref.watch(big3CurrentsProvider);
    final total = currents.value == null ? null : big3Total(currents.value!);

    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SingleChildScrollView(
          key: const Key('web-big3-scroll'),
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.webBig3Title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(
                          total == null ? '' : big3TotalLabel(l, total, WeightUnit.KG),
                          key: const Key('web-big3-total'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.accentStrong),
                        ),
                        if (total != null) Big3LevelBadge(totalKg: total.kg),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    key: const Key('web-big3-add'),
                    onPressed: () => _add(big3Lifts[_filter < 0 ? 0 : _filter].id),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(l.webBig3Add),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (currents.hasError)
                AnCard(child: _errorBox(l, currents.error))
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 16),
                        Expanded(child: _LiftCard(index: i, cur: currents.value?[i], loading: currents.isLoading, name: _liftName(l, i), onAdd: () => _add(big3Lifts[i].id))),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              _filterChips(l),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, box) {
                  final chart = _trendCard(l);
                  final log = _logCard(l);
                  if (box.maxWidth < 900) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [chart, const SizedBox(height: 16), log]);
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Expanded(flex: 3, child: chart), const SizedBox(width: 16), Expanded(flex: 2, child: log)],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorBox(AppLocalizations l, Object? err) {
    final offline = isOfflineError(err);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(
            offline ? l.progressOffline : l.progressLoadFailed,
            key: Key(offline ? 'web-big3-offline' : 'web-big3-error'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(key: const Key('web-big3-retry'), onPressed: _retry, child: Text(l.commonRetry)),
        ],
      ),
    );
  }

  Widget _filterChips(AppLocalizations l) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final i in [-1, 0, 1, 2])
        AnChip(
          i < 0 ? l.webBig3FilterAll : big3Lifts[i].shortName(l),
          key: Key('web-big3-filter-${i < 0 ? 'all' : big3Lifts[i].key}'),
          tone: _filter == i ? Tone.good : Tone.neutral,
          selected: _filter == i,
          onTap: () => setState(() => _filter = i),
        ),
    ],
  );

  // ── 추이 그래프 ──

  Widget _trendCard(AppLocalizations l) {
    final c = AppColors.of(context);
    return AnCard(
      title: l.webBig3TrendTitle,
      trailing: Wrap(
        spacing: 6,
        children: [
          for (final p in ProgressPeriod.values)
            AnChip(
              _periodLabel(l, p),
              key: Key('web-big3-period-${p.name}'),
              tone: _period == p ? Tone.good : Tone.neutral,
              selected: _period == p,
              onTap: () => setState(() => _period = p),
            ),
        ],
      ),
      child: _trendBody(l, c),
    );
  }

  Widget _trendBody(AppLocalizations l, AppColors c) {
    final lifts = _filter < 0 ? [0, 1, 2] : [_filter];
    final ms = [for (final i in lifts) ref.watch(oneRmListProvider(big3Lifts[i].id))];
    final ps = [for (final i in lifts) ref.watch(exerciseProgressProvider((exerciseId: big3Lifts[i].id, period: _period)))];
    final bad = [...ms, ...ps].where((a) => a.hasError).firstOrNull;
    if (bad != null) return _errorBox(l, bad.error);
    if (ms.any((a) => a.value == null) || ps.any((a) => a.value == null)) {
      return const SizedBox(height: 300, child: Center(child: CircularProgressIndicator()));
    }
    final now = ref.read(clockProvider)();
    final from = progressFrom(_period, now);
    final charts = [
      for (var k = 0; k < lifts.length; k++) big3Chart(measurements: ms[k].value!, progress: ps[k].value!.points, from: from),
    ];
    final origins = [for (final d in charts) ?d.origin];
    if (origins.isEmpty) {
      return SizedBox(height: 200, child: Center(child: Text(l.big3Empty, key: const Key('web-big3-chart-empty'))));
    }
    final origin = origins.reduce((a, b) => a.isBefore(b) ? a : b);
    double x(DateTime d) => d.difference(origin).inMinutes / (60 * 24);
    final maxX = [for (final d in charts) for (final dot in d.all) x(dot.date)].fold<double>(1, (a, b) => a > b ? a : b);

    final overlay = _filter < 0;
    final unit = overlay ? ref.watch(settingsProvider.select((s) => s.weightUnit)) : ref.watch(exerciseUnitProvider(big3Lifts[_filter].id));
    double disp(double kg) => Units.toDisplay(kg, unit);
    final liftColors = [c.accent, c.pr, c.fg2];
    final bars = <LineChartBarData>[];
    final barDots = <(int, List<Big3Dot>)>[];
    for (var k = 0; k < lifts.length; k++) {
      final d = charts[k];
      final i = lifts[k];
      final latest = d.latestMeasured;
      for (final dots in [d.measured, d.estimated]) {
        if (dots.isEmpty) continue;
        final measured = dots.first.measured;
        final color = overlay ? liftColors[i] : (measured ? c.accentStrong : c.last);
        bars.add(LineChartBarData(
          spots: [for (final dot in dots) FlSpot(x(dot.date), disp(dot.kg))],
          color: color,
          barWidth: measured ? 2.5 : 2,
          isCurved: false,
          dashArray: measured ? null : [5, 4],
          dotData: FlDotData(
            getDotPainter: (spot, _, _, j) => RingDot(
              fill: measured ? color : Theme.of(context).colorScheme.surface,
              stroke: color,
              ring: measured && identical(dots[j], latest),
            ),
          ),
        ));
        barDots.add((i, dots));
      }
    }
    final range = yRange([for (final b in bars) for (final s in b.spots) s.y]);
    final labelStyle = TextStyle(fontSize: 11, color: c.fg2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            if (overlay)
              for (final i in lifts)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: liftColors[i], shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(big3Lifts[i].shortName(l), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: liftColors[i])),
                ]),
            Big3Legend(color: overlay ? c.fg2 : c.accentStrong, dashed: false, filled: true, label: l.big3LegendMeasured),
            Big3Legend(color: overlay ? c.fg2 : c.last, dashed: true, filled: false, label: l.big3LegendEstimated),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 300,
          child: LineChart(
            key: const Key('web-big3-chart'),
            LineChartData(
              minY: range.min,
              maxY: range.max,
              minX: 0,
              maxX: maxX,
              gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (v, meta) => (v == meta.min || v == meta.max)
                        ? const SizedBox.shrink()
                        : SideTitleWidget(meta: meta, child: Text(meta.formattedValue, style: labelStyle)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: maxX / 4,
                    reservedSize: 28,
                    getTitlesWidget: (v, meta) {
                      final d = origin.add(Duration(minutes: (v * 24 * 60).round())).toLocal();
                      return SideTitleWidget(meta: meta, child: Text(shortDate(d), style: labelStyle));
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        () {
                          final (i, dots) = barDots[s.barIndex];
                          final dot = dots[s.spotIndex];
                          return '${big3Lifts[i].shortName(l)} · ${shortDate(dot.date.toLocal())} · ${Units.format(dot.kg, unit)}';
                        }(),
                        const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              lineBarsData: bars,
            ),
          ),
        ),
      ],
    );
  }

  // ── 측정 기록 표 ──

  Widget _logCard(AppLocalizations l) {
    final c = AppColors.of(context);
    final lists = [for (final lift in big3Lifts) ref.watch(oneRmListProvider(lift.id))];
    final bad = lists.where((a) => a.hasError).firstOrNull;
    final Widget body;
    if (bad != null) {
      body = _errorBox(l, bad.error);
    } else if (lists.any((a) => a.value == null)) {
      body = const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
    } else {
      final rows = [
        for (var i = 0; i < 3; i++)
          if (_filter < 0 || _filter == i)
            for (final m in lists[i].value!) _Row(i, m),
      ]..sort((a, b) => b.m.measuredAt.compareTo(a.m.measuredAt));
      if (rows.isEmpty) {
        body = Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(l.webBig3LogEmpty, key: const Key('web-big3-log-empty'), textAlign: TextAlign.center, style: TextStyle(color: c.fg2)),
        );
      } else {
        final units = [for (final lift in big3Lifts) ref.watch(exerciseUnitProvider(lift.id))];
        final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2);
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(children: [
                SizedBox(width: 92, child: Text(l.webBig3ColDate, style: head)),
                SizedBox(width: 60, child: Text(l.webBig3ColLift, style: head)),
                SizedBox(width: 96, child: Text(l.webBig3ColWeight, style: head)),
                Expanded(child: Text(l.webBig3ColNote, style: head)),
                const SizedBox(width: 48),
              ]),
            ),
            const Divider(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.separated(
                key: const Key('web-big3-log'),
                shrinkWrap: true,
                itemCount: rows.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: c.line),
                itemBuilder: (_, k) => _logRow(l, rows[k], units[rows[k].lift]),
              ),
            ),
          ],
        );
      }
    }
    return AnCard(title: l.webBig3LogTitle, child: body);
  }

  Widget _logRow(AppLocalizations l, _Row r, WeightUnit unit) {
    final c = AppColors.of(context);
    final m = r.m;
    return SizedBox(
      key: Key('web-big3-row-${m.id}'),
      height: 52,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Row(children: [
          SizedBox(width: 92, child: Text(formatDate(m.measuredAt.toLocal()), style: const TextStyle(fontSize: 14))),
          SizedBox(width: 60, child: Text(big3Lifts[r.lift].shortName(l), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
          SizedBox(
            width: 96,
            child: Row(children: [
              Flexible(child: Text(Units.format(m.weightKg, unit), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              if (m.calculated) ...[const SizedBox(width: 4), Text(l.webBig3Calculated, style: TextStyle(fontSize: 11, color: c.fg2))],
            ]),
          ),
          Expanded(
            child: Text(m.note ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.fg2)),
          ),
          RowMenu<String>(
            key: Key('web-big3-menu-${m.id}'),
            items: [RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: Key('web-big3-delete-${m.id}'))],
            onSelected: (_) => _delete(r),
          ),
        ]),
      ),
    );
  }
}

/// 종목 한 칸: 이름, 현재 1RM(측정 우선·없으면 추정), 출처 문구, + 버튼.
class _LiftCard extends ConsumerWidget {
  const _LiftCard({required this.index, required this.cur, required this.loading, required this.name, required this.onAdd});
  final int index;
  final Big3Current? cur;
  final bool loading;
  final String name;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final lift = big3Lifts[index];
    final unit = ref.watch(exerciseUnitProvider(lift.id));
    final cur = this.cur;
    return Container(
      key: Key('web-big3-card-${lift.key}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (cur == null)
                  Text(loading ? '-' : l.big3NoRecord, style: TextStyle(color: c.fg2, fontSize: loading ? 24 : 15))
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        Units.format(cur.kg, unit, withUnit: false),
                        key: Key('web-big3-value-${lift.key}'),
                        style: AppNum.style(context, 36, color: cur.measured ? null : c.fg2),
                      ),
                      const SizedBox(width: 4),
                      Text(unit == WeightUnit.KG ? 'kg' : 'lb', style: TextStyle(color: c.fg2)),
                    ],
                  ),
                if (cur != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    big3SourceText(l, cur, unit),
                    key: Key('web-big3-src-${lift.key}'),
                    style: TextStyle(fontSize: 13, color: cur.measured ? c.accentStrong : c.fg2),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            key: Key('web-big3-add-${lift.key}'),
            tooltip: l.big3AddTooltip(lift.shortName(l)),
            style: IconButton.styleFrom(backgroundColor: c.accentSoft, foregroundColor: c.accentStrong),
            icon: const Icon(Icons.add),
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

