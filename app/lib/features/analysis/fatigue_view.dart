// 부위별 피로도 상세(목업 a7): 몸 지도, 점수 표(회복까지), 다음 계획과 겹침, 지금 하기 좋은 부위, 최상위 부위 14일.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_dashboard_page.dart' show scoreTone;
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';
import 'body_map.dart';

String recoveryText(AppLocalizations l, MuscleFatigue m) {
  if (m.score < 25 && m.hoursToRecovered == 0) return l.analysisRecovered;
  if (m.hoursToRecovered == 0) return l.analysisRecovering;
  if (m.hoursToRecovered < 24) return l.analysisRecoverHours(m.hoursToRecovered);
  return l.analysisRecoverDays(fmtNum(m.hoursToRecovered / 24));
}

class FatigueView extends ConsumerWidget {
  const FatigueView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisMuscleFatigueProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(title: l.analysisFatigueTitle, sub: l.analysisFatigueSub),
        const SizedBox(height: 16),
        AnAsync<MuscleFatigueResult>(
          value: async,
          onRetry: () => ref.invalidate(analysisMuscleFatigueProvider),
          isEmpty: (d) => d.muscles.isEmpty && d.upcomingConflicts.isEmpty,
          emptyText: l.analysisFatigueEmpty,
          builder: (context, d) {
            final sorted = [...d.muscles]..sort((a, b) => b.score.compareTo(a.score));
            return AnColumns(
              flex: const [10, 12, 10],
              wideAt: 960,
              children: [
                _MapCard(muscles: sorted),
                _ScoreCard(muscles: sorted),
                AnStack(
                  children: [
                    _ConflictCard(conflicts: d.upcomingConflicts),
                    _GoodNowCard(muscles: sorted),
                    if (sorted.isNotEmpty) _SeriesCard(top: sorted.first),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MapCard extends StatelessWidget {
  const _MapCard({required this.muscles});
  final List<MuscleFatigue> muscles;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final legend = [
      (l.analysisLegendRecovered, c.surface3),
      (l.analysisLegendLow, c.accent),
      (l.analysisLegendModerate, c.pr),
      (l.analysisLegendHigh, c.fail),
    ];
    return AnCard(
      title: l.analysisBodyMapTitle,
      small: l.analysisBodyMapSmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BodyMap(scores: {for (final m in muscles) m.muscle: m.score}),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (t, col) in legend)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(3))),
                    const SizedBox(width: 5),
                    Text(t, style: TextStyle(fontSize: 12, color: c.fg2)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.muscles});
  final List<MuscleFatigue> muscles;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return AnCard(
      key: const Key('fatigue-scores'),
      title: l.analysisScoreTitle,
      small: l.analysisScoreSmall,
      child: muscles.isEmpty
          ? muted(context, l.analysisFatigueNoLoad)
          : Column(
              children: [
                for (final m in muscles)
                  Container(
                    key: Key('fatigue-row-${m.muscle}'),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
                    child: Row(
                      children: [
                        SizedBox(width: 70, child: Text(muscleName(l, m.muscle), style: const TextStyle(fontWeight: FontWeight.w700))),
                        Expanded(
                          child: Container(
                            height: 10,
                            decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(5)),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (m.score / 100).clamp(0.0, 1.0).toDouble(),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: m.score < 25 ? c.line : toneColor(c, scoreTone(m.score)),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 36, child: Text('${m.score}', textAlign: TextAlign.right, style: AppNum.style(context, 16))),
                        SizedBox(
                          width: 76,
                          child: Text(recoveryText(l, m), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({required this.conflicts});
  final List<UpcomingConflict> conflicts;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AnCard(
      key: const Key('fatigue-conflicts'),
      title: l.analysisConflictTitle,
      trailing: conflicts.isEmpty ? null : AnChip(l.analysisCountN(conflicts.length), tone: Tone.bad),
      child: conflicts.isEmpty
          ? muted(context, l.analysisConflictNone)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final cf in conflicts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${dateMd(context, cf.date)}${cf.dateEstimated ? ' ${l.analysisConflictEstimated}' : ''} · ${cf.title}',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        muted(
                          context,
                          cf.muscles.map((m) => '${muscleName(l, m.muscle)} ${l.analysisConflictPredicted(m.predictedScore)}').join(' · '),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _GoodNowCard extends StatelessWidget {
  const _GoodNowCard({required this.muscles});
  final List<MuscleFatigue> muscles;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 점수가 가장 낮은 부위(회복됐거나 거의 쓰지 않은 곳) 최대 4개.
    final good = ([...muscles]..sort((a, b) => a.score.compareTo(b.score))).where((m) => m.score < 45).take(4).toList();
    return AnCard(
      key: const Key('fatigue-good-now'),
      title: l.analysisGoodNowTitle,
      child: good.isEmpty
          ? muted(context, l.analysisGoodNowNone)
          : Wrap(spacing: 8, runSpacing: 8, children: [for (final m in good) AnChip(muscleName(l, m.muscle), tone: Tone.good)]),
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({required this.top});
  final MuscleFatigue top;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return AnCard(
      key: const Key('fatigue-series'),
      title: l.analysisSeriesTitle(muscleName(l, top.muscle)),
      child: top.series.isEmpty
          ? muted(context, l.analysisEmpty)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 110,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: 100,
                      minX: 0,
                      maxX: (top.series.length - 1).toDouble().clamp(1, 100).toDouble(),
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: const FlTitlesData(show: false),
                      lineTouchData: const LineTouchData(enabled: false),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          HorizontalLine(y: 65, color: c.fail, strokeWidth: 1, dashArray: [4, 4]),
                        ],
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [for (final (i, p) in top.series.indexed) FlSpot(i.toDouble(), p.score.toDouble())],
                          color: c.accent,
                          barWidth: 2.5,
                          dotData: const FlDotData(show: false),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                muted(context, l.analysisSeriesNote),
              ],
            ),
    );
  }
}
