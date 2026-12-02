// 근력 추이 상세(목업 a0). 새 엔드포인트 없이 기존 종목 추이·주간 볼륨과 대시보드의 근력·체중 칸을 쓴다.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show WeekVolume;
import '../../core/api/analysis_web_dto.dart';
import '../../core/api/stats_dto.dart';
import '../../core/big3.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../me/big3_logic.dart' show Big3Current;
import '../me/big3_page.dart' show big3CurrentsProvider;
import '../progress/exercise_progress_page.dart' show exerciseProgressProvider;
import '../progress/progress_logic.dart';
import '../stats/stats_logic.dart' show weeklyVolumeProvider;
import 'analysis_repository.dart';
import 'analysis_widgets.dart';

class StrengthView extends ConsumerStatefulWidget {
  const StrengthView({super.key});

  @override
  ConsumerState<StrengthView> createState() => _StrengthViewState();
}

class _StrengthViewState extends ConsumerState<StrengthView> {
  int _weeks = 12;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisDashboardProvider(_weeks));
    final wu = analysisUnit(ref, null);
    final trend = async.value?.tile(TileKey.strengthTrend);
    final sub = trend?.value == null
        ? l.analysisStrengthSubNoTotal(_weeks)
        : l.analysisStrengthSub(
            _weeks,
            fmtKg(trend!.value!, wu),
            trend.delta == null ? '' : ' (${fmtSigned(Units.toDisplay(trend.delta!, wu))})',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(
          title: l.analysisStrengthTitle,
          sub: sub,
          actions: [AnPeriodMenu(weeks: _weeks, onChanged: (w) => setState(() => _weeks = w))],
        ),
        const SizedBox(height: 16),
        AnAsync<AnalysisDashboard>(
          value: async,
          onRetry: () => ref.invalidate(analysisDashboardProvider(_weeks)),
          builder: (context, d) => AnColumns(
            flex: const [16, 10],
            children: [
              _E1rmCard(weeks: _weeks),
              AnStack(children: [if (ref.watch(analysisMemberIdProvider) == null) const _Big3Card(), const _VolumeCard(), _BodyCard(tile: d.tile(TileKey.body))]),
            ],
          ),
        ),
      ],
    );
  }
}

class _E1rmCard extends ConsumerWidget {
  const _E1rmCard({required this.weeks});
  final int weeks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final period = weeks <= 12 ? ProgressPeriod.m3 : ProgressPeriod.m6;
    final colors = [c.accent, c.pr, c.fg2];
    final from = DateTime.now().toUtc().subtract(Duration(days: weeks * 7));
    final lines = <LineChartBarData>[];
    final legend = <Widget>[];
    final unit = analysisUnit(ref, null);
    for (final (i, lift) in big3Lifts.indexed) {
      final p = ref.watch(exerciseProgressProvider((exerciseId: lift.id, period: period))).value;
      final pts = [
        for (final pt in p?.points ?? const <ProgressPoint>[])
          if (pt.bestE1rmKg != null && !pt.startedAt.isBefore(from)) pt,
      ];
      if (pts.isEmpty) continue;
      lines.add(
        LineChartBarData(
          spots: [
            for (final pt in pts)
              FlSpot(pt.startedAt.difference(from).inHours / 24, Units.toDisplay(pt.bestE1rmKg!, unit)),
          ],
          color: colors[i],
          barWidth: i == 0 ? 3.5 : 2.5,
          dotData: const FlDotData(show: false),
          isCurved: false,
        ),
      );
      legend.add(
        Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Text(
            '${lift.shortName(l)} ${fmtNum(Units.toDisplay(pts.last.bestE1rmKg!, unit), digits: 0)}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors[i]),
          ),
        ),
      );
    }
    return AnCard(
      title: l.analysisE1rmTitle,
      small: l.analysisE1rmSmall,
      child: lines.isEmpty
          ? SizedBox(height: 160, child: Center(child: Text(l.analysisEmpty, key: const Key('analysis-empty'))))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(children: legend),
                const SizedBox(height: 10),
                SizedBox(
                  height: 280,
                  child: LineChart(
                    key: const Key('strength-chart'),
                    LineChartData(
                      lineBarsData: lines,
                      minX: 0,
                      maxX: weeks * 7.0,
                      gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(),
                        rightTitles: const AxisTitles(),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            getTitlesWidget: (v, meta) => SideTitleWidget(
                              meta: meta,
                              child: Text(meta.formattedValue, style: TextStyle(fontSize: 11, color: c.fg2)),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            interval: (weeks * 7 / 4).ceilToDouble(),
                            getTitlesWidget: (v, meta) {
                              final d = from.add(Duration(days: v.round())).toLocal();
                              return SideTitleWidget(
                                meta: meta,
                                child: Text('${d.month}/${d.day}', style: TextStyle(fontSize: 11, color: c.fg2)),
                              );
                            },
                          ),
                        ),
                      ),
                      lineTouchData: const LineTouchData(enabled: false),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _VolumeCard extends ConsumerWidget {
  const _VolumeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final weeks = ref.watch(weeklyVolumeProvider).value?.weeks ?? const <WeekVolume>[];
    final cur = weeks.lastOrNull?.totalSets ?? 0;
    final avg = weeks.isEmpty ? 0.0 : weeks.map((w) => w.totalSets).reduce((a, b) => a + b) / weeks.length;
    return AnCard(
      title: l.analysisVolumeTitle,
      small: l.analysisVolumeSmall,
      child: weeks.isEmpty
          ? SizedBox(height: 80, child: Center(child: Text(l.analysisEmpty)))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 120,
                  child: BarChart(
                    key: const Key('strength-volume-chart'),
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: const FlTitlesData(show: false),
                      barTouchData: BarTouchData(enabled: false),
                      barGroups: [
                        for (final (i, w) in weeks.indexed)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: w.totalSets,
                                width: 12,
                                color: i == weeks.length - 1 ? c.accent : c.accent.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                muted(context, l.analysisVolumeNote(fmtNum(cur, digits: 0), weeks.length, fmtNum(avg, digits: 0))),
              ],
            ),
    );
  }
}

class _BodyCard extends ConsumerWidget {
  const _BodyCard({required this.tile});
  final AnalysisTile? tile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final wu = analysisUnit(ref, null);
    final heightCm = ref.watch(settingsProvider.select((s) => s.heightCm));
    final w = tile?.value;
    final fat = tile?.items.where((i) => i.key == 'BODY_FAT_PCT').firstOrNull?.value;
    final bmi = (w != null && heightCm != null && heightCm > 0) ? w / ((heightCm / 100) * (heightCm / 100)) : null;
    return AnCard(
      title: l.analysisBodyTitle,
      child: w == null
          ? Text(l.analysisBodyEmpty, key: const Key('analysis-body-empty'))
          : Column(
              children: [
                AnRow(l.analysisBodyWeight, fmtKg(w, wu)),
                if (fat != null) AnRow(l.analysisBodyFat, '${fmtNum(fat)} %'),
                if (bmi != null) AnRow(l.analysisBodyBmi, fmtNum(bmi)),
              ],
            ),
    );
  }
}

/// '3대 1RM 측정 기록' 카드: 3종목 현재 값(측정 우선·없으면 추정)을 한 줄씩, "전체 보기"로 3대 1RM 화면.
class _Big3Card extends ConsumerWidget {
  const _Big3Card();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final cur = ref.watch(big3CurrentsProvider).value;
    return AnCard(
      key: const Key('strength-big3-card'),
      title: l.webBig3StrengthCardTitle,
      small: l.webBig3StrengthCardSmall,
      trailing: TextButton(
        key: const Key('strength-big3-viewall'),
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        onPressed: () => context.go(Routes.big3),
        child: Text(l.webBig3ViewAll),
      ),
      child: Column(
        children: [
          for (final (i, lift) in big3Lifts.indexed)
            Builder(builder: (context) {
              final Big3Current? v = cur?[i];
              final unit = analysisUnit(ref, lift.id);
              return AnRow(
                lift.shortName(l),
                v == null ? l.big3NoRecord : fmtKg(v.kg, unit),
              );
            }),
        ],
      ),
    );
  }
}
