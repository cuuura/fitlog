// 강도 분포 상세(목업 a3): 주별 쌓은 막대(5개 구간) + 범례 + 디로드 표시, 이번 주 요약, 디로드 점검.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_widgets.dart';

List<Color> bucketColors(AppColors c) => [c.surface3, c.accentSoft, c.accent, c.pr, c.fail];

class IntensityView extends ConsumerWidget {
  const IntensityView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisIntensityProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(title: l.analysisIntensityTitle, sub: l.analysisIntensitySub(async.value?.weeks.length ?? 12)),
        const SizedBox(height: 16),
        AnAsync<IntensityResult>(
          value: async,
          onRetry: () => ref.invalidate(analysisIntensityProvider),
          isEmpty: (d) => d.weeks.isEmpty || d.weeks.every((w) => w.total == 0),
          emptyText: l.analysisIntensityEmpty,
          builder: (context, d) => AnColumns(
            flex: const [16, 10],
            children: [_ChartCard(d: d), _SideCards(d: d)],
          ),
        ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.d});
  final IntensityResult d;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final colors = bucketColors(c);
    final names = [
      l.analysisBucketUnder60,
      l.analysisBucket6070,
      l.analysisBucket7080,
      l.analysisBucket8090,
      l.analysisBucketOver90,
    ];
    final maxTotal = d.weeks.map((w) => w.total).fold<int>(0, (a, b) => a > b ? a : b);
    return AnCard(
      title: l.analysisIntensityChartTitle,
      small: l.analysisIntensityChartSmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final (i, n) in names.indexed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: colors[i], borderRadius: BorderRadius.circular(3))),
                    const SizedBox(width: 5),
                    Text(n, style: TextStyle(fontSize: 12, color: c.fg2)),
                  ],
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_downward, size: 12, color: c.accentStrong),
                  const SizedBox(width: 3),
                  Text(l.analysisDeloadLabel, style: TextStyle(fontSize: 12, color: c.accentStrong)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 280,
            child: BarChart(
              key: const Key('intensity-chart'),
              BarChartData(
                maxY: (maxTotal <= 0 ? 1 : maxTotal) * 1.1,
                alignment: BarChartAlignment.spaceAround,
                gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(enabled: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 32,
                      getTitlesWidget: (v, meta) => (v == meta.max)
                          ? const SizedBox.shrink()
                          : SideTitleWidget(
                              meta: meta,
                              child: Text(meta.formattedValue, style: TextStyle(fontSize: 11, color: c.fg2)),
                            ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      getTitlesWidget: (v, meta) {
                        final w = d.weeks[v.toInt()];
                        return SideTitleWidget(
                          meta: meta,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(weekShort(w.weekStart), style: TextStyle(fontSize: 10.5, color: c.fg2)),
                              if (w.deload) Icon(Icons.arrow_downward, size: 12, color: c.accentStrong),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (final (i, w) in d.weeks.indexed)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: w.total.toDouble(),
                          width: d.weeks.length > 16 ? 10 : 16,
                          borderRadius: BorderRadius.circular(2),
                          rodStackItems: [
                            for (var b = 0, from = 0.0; b < 5; from += w.buckets[b], b++)
                              BarChartRodStackItem(from, from + w.buckets[b], colors[b]),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideCards extends StatelessWidget {
  const _SideCards({required this.d});
  final IntensityResult d;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cur = d.current;
    final dl = d.latestDeload;
    final share = cur?.heavyShare;
    return AnStack(
      children: [
        AnCard(
          key: const Key('intensity-week-card'),
          title: l.analysisThisWeek,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _Big(share == null ? '–' : fmtPct(share), l.analysisHeavyShare)),
                  Expanded(child: _Big('${cur?.total ?? 0}', l.analysisWorkSets)),
                ],
              ),
              const SizedBox(height: 10),
              muted(context, share != null && share >= 0.15 ? l.analysisIntensityNoteHigh : l.analysisIntensityNoteOk),
            ],
          ),
        ),
        AnCard(
          key: const Key('intensity-deload-card'),
          title: l.analysisDeloadCheck,
          child: dl == null
              ? muted(context, l.analysisDeloadNone)
              : muted(
                  context,
                  l.analysisDeloadText(
                    weekShort(dl.weekStart),
                    dl.heavySets,
                    dl.deloadBaselineHeavySets == null ? '–' : fmtNum(dl.deloadBaselineHeavySets!),
                  ),
                ),
        ),
      ],
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.n, this.label);
  final String n;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(n, style: AppNum.style(context, 32, weight: FontWeight.w700)), muted(context, label)],
  );
}
