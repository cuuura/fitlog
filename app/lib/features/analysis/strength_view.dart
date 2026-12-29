// 근력 추이 상세(목업 a0). 기존 종목 추이·주간 볼륨과 overview 의 3대 근력·몸의 변화를 쓴다.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show WeekVolume;
import '../../core/api/analysis_web_dto.dart';
import '../../core/api/dto.dart' show WeightUnit;
import '../../core/api/stats_dto.dart';
import '../../core/big3.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../progress/exercise_progress_page.dart' show exerciseProgressProvider;
import '../progress/progress_logic.dart';
import '../stats/stats_logic.dart' show weeklyVolumeProvider;
import 'analysis_repository.dart';
import 'analysis_widgets.dart';
import 'overview/body_card.dart';
import 'overview/overview_text.dart';
import 'overview/strength_card.dart' show LiftRow, liftStatus;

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
    final async = ref.watch(analysisOverviewProvider(_weeks));
    final wu = analysisUnit(ref, null);
    final total = async.value?.strength.totalKg;
    final delta = async.value?.strength.deltaKg;
    final sub = total == null
        ? l.analysisStrengthSubNoTotal(_weeks)
        : l.analysisStrengthSub(
            _weeks,
            // 예상치는 정수까지만.
            async.value!.strength.estimated ? l.ovAbout('${kgInt(total, wu)} ${Units.unitName(wu)}') : fmtKg(total, wu),
            delta == null ? '' : ' (${fmtSigned(Units.toDisplay(delta, wu))})',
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
        AnAsync<AnalysisOverview>(
          value: async,
          onRetry: () => ref.invalidate(analysisOverviewProvider(_weeks)),
          builder: (context, d) => AnColumns(
            flex: const [16, 10],
            children: [
              _E1rmCard(weeks: _weeks, data: d),
              AnStack(
                children: [
                  _Big3Card(strength: d.strength),
                  const _VolumeCard(),
                  BodyCard(body: d.body, weeks: d.weeks),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _E1rmCard extends ConsumerWidget {
  const _E1rmCard({required this.weeks, required this.data});
  final int weeks;

  /// 자기 기록 그래프가 없는 종목은 overview 의 유추·예상으로 채운다.
  final AnalysisOverview data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final period = weeks <= 12 ? ProgressPeriod.m3 : ProgressPeriod.m6;
    final colors = [c.accent, c.pr, c.fg2];
    final from = DateTime.now().toUtc().subtract(Duration(days: weeks * 7));
    final lines = <LineChartBarData>[];
    final legend = <Widget>[];
    final drawn = <String>{};
    final unit = analysisUnit(ref, null);
    for (final (i, lift) in big3Lifts.indexed) {
      final p = ref.watch(exerciseProgressProvider((exerciseId: lift.id, period: period))).value;
      final pts = [
        for (final pt in p?.points ?? const <ProgressPoint>[])
          if (pt.bestE1rmKg != null && !pt.startedAt.isBefore(from)) pt,
      ];
      if (pts.isEmpty) continue;
      drawn.add(lift.key == 'dead' ? 'DEADLIFT' : lift.key.toUpperCase());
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
    final rest = [for (final x in data.strength.lifts) if (!drawn.contains(x.key)) x];
    return AnCard(
      title: l.analysisE1rmTitle,
      small: l.analysisE1rmSmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lines.isNotEmpty) Column(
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
          for (final (i, x) in rest.indexed) ...[
            if (i > 0 || lines.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: c.line),
              const SizedBox(height: 12),
            ],
            LiftRow(
              lift: x,
              status: liftStatus(x, data.exercises),
              today: data.today,
              note: x.currentKg == null
                  ? null
                  : switch (x.source) {
                      StrengthSource.inferred => l.ovLiftNoteInferred,
                      StrengthSource.plan => l.ovLiftNotePlan,
                      _ => null,
                    },
            ),
          ],
          if (lines.isEmpty && rest.isEmpty) muted(context, l.analysisEmpty, size: 14, key: const Key('analysis-empty')),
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

/// '3대 1RM 측정 기록' 카드: overview 의 3대 현재 값(예상치는 '약')과 근거 한 줄. 본인 화면은 "전체 보기"로 3대 1RM 화면.
class _Big3Card extends ConsumerWidget {
  const _Big3Card({required this.strength});
  final OverviewStrength strength;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    WeightUnit unitOf(String? id) => analysisUnit(ref, id);
    return AnCard(
      key: const Key('strength-big3-card'),
      title: l.webBig3StrengthCardTitle,
      small: l.webBig3StrengthCardSmall,
      trailing: ref.watch(analysisMemberIdProvider) != null
          ? null
          : TextButton(
              key: const Key('strength-big3-viewall'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => context.go(Routes.big3),
              child: Text(l.webBig3ViewAll),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (strength.lifts.isEmpty) muted(context, l.ovStrengthSayEmptyLead, size: 14),
          for (final x in strength.lifts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                key: Key('strength-big3-${x.key}'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(liftName(l, x))),
                      if (x.currentKg != null)
                        Text(
                          x.estimated
                              ? l.ovAbout('${kgInt(x.currentKg!, unitOf(x.exerciseId))} ${Units.unitName(unitOf(x.exerciseId))}')
                              : fmtKg(x.currentKg!, unitOf(x.exerciseId)),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  if (x.currentKg == null)
                    muted(context, liftEmptyText(l, x.key))
                  else if (basisText(l, x, unitOf).isNotEmpty)
                    muted(context, basisText(l, x, unitOf)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
