// STA-7 부위별 볼륨: 최근 8주 막대(주별 총 세트·볼륨)와 이번 주 근육별 세트 vs 목표.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/muscle_map.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../me/big3_page.dart' show isOfflineError;
import 'stats_logic.dart';

enum _Metric { sets, volume }

String _num1(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

class MuscleVolumePage extends ConsumerStatefulWidget {
  const MuscleVolumePage({super.key});

  @override
  ConsumerState<MuscleVolumePage> createState() => _MuscleVolumePageState();
}

class _MuscleVolumePageState extends ConsumerState<MuscleVolumePage> {
  _Metric _metric = _Metric.sets;

  String _muscleName(AppLocalizations l, String code) {
    final m = Muscle.values.asNameMap()[code];
    return m == null ? code : muscleLabel(l, m);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(weeklyVolumeProvider);

    Widget body() {
      if (async.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isOfflineError(async.error) ? l.statsOffline : l.statsError,
                  key: const Key('volume-error'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('volume-retry'),
                  onPressed: () => ref.invalidate(weeklyVolumeProvider),
                  child: Text(l.commonRetry),
                ),
              ],
            ),
          ),
        );
      }
      final data = async.value;
      if (data == null) return const Center(child: CircularProgressIndicator());
      // 최근 주(마지막 주) 근육별 세트.
      final mapSets = {for (final m in data.latest?.muscles ?? const <MuscleVolume>[]) m.muscle: m.sets};
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (mapSets.isNotEmpty) ...[
            MuscleMap(
              key: const Key('muscle-map'),
              height: 150,
              intensity: normalizeMuscleSets(mapSets),
              semanticsLabel: l.muscleMapSemantics(muscleSetsSummary(l, mapSets) ?? ''),
            ),
            Center(
              child: Text(
                l.muscleMapNote,
                style: TextStyle(fontSize: 12, color: AppColors.of(context).fg2),
              ),
            ),
            const SizedBox(height: 16),
          ],
          SegmentedButton<_Metric>(
            key: const Key('volume-metric'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _Metric.sets, label: Text(l.statsMetricSets)),
              ButtonSegment(value: _Metric.volume, label: Text(l.statsMetricVolume)),
            ],
            selected: {_metric},
            onSelectionChanged: (v) => setState(() => _metric = v.first),
          ),
          const SizedBox(height: 16),
          _WeeksChart(weeks: data.weeks, metric: _metric),
          const SizedBox(height: 24),
          Text(l.statsThisWeekTargets, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(l.statsTargetsHelp, style: TextStyle(fontSize: 12, color: AppColors.of(context).fg2)),
          const SizedBox(height: 8),
          for (final r in muscleVsTarget(data.latest))
            _TargetBar(
              key: Key('target-${r.muscle}'),
              name: _muscleName(l, r.muscle),
              sets: r.sets,
              target: r.target,
            ),
        ],
      );
    }

    return Scaffold(appBar: AppBar(title: Text(l.statsMuscleVolume)), body: body());
  }
}

class _WeeksChart extends ConsumerWidget {
  const _WeeksChart({required this.weeks, required this.metric});
  final List<WeekVolume> weeks;
  final _Metric metric;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = ref.watch(exerciseUnitProvider(null));
    if (weeks.isEmpty) {
      return SizedBox(height: 120, child: Center(child: Text(l.statsEmptyWeeks, key: const Key('volume-empty'))));
    }
    double value(WeekVolume w) =>
        metric == _Metric.sets ? w.totalSets : Units.toDisplay(w.totalVolumeKg, unit);
    final maxV = weeks.map(value).fold<double>(0, (a, b) => a > b ? a : b);
    final top = maxV <= 0 ? 1.0 : maxV * 1.15;
    final labelStyle = Theme.of(context).textTheme.labelSmall;
    final last = weeks.length - 1;
    return SizedBox(
      height: 220,
      child: BarChart(
        key: const Key('volume-chart'),
        BarChartData(
          maxY: top,
          alignment: BarChartAlignment.spaceAround,
          gridData: const FlGridData(drawVerticalLine: false),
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
                    : SideTitleWidget(
                        meta: meta,
                        child: Text(meta.formattedValue, style: labelStyle),
                      ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 || i >= weeks.length) return const SizedBox.shrink();
                  return SideTitleWidget(meta: meta, child: Text(weekLabel(weeks[i].weekStart), style: labelStyle));
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                '${weekLabel(weeks[group.x].weekStart)}\n${_num1(rod.toY)}${metric == _Metric.sets ? l.statsSetsUnit : (unit == WeightUnit.KG ? 'kg' : 'lb')}',
                TextStyle(color: Theme.of(context).colorScheme.onInverseSurface),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < weeks.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: value(weeks[i]),
                    width: 16,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    color: i == last ? c.accentStrong : c.accent.withValues(alpha: 0.5),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _TargetBar extends StatelessWidget {
  const _TargetBar({super.key, required this.name, required this.sets, required this.target});
  final String name;
  final double sets;
  final int? target;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final t = target;
    final ratio = t == null || t == 0 ? 1.0 : (sets / t).clamp(0.0, 1.0);
    final met = t != null && sets >= t;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name)),
              Text(
                t == null ? l.statsSetsOf(_num1(sets)) : l.statsSetsVsTarget(_num1(sets), t),
                key: Key('target-text-$name'),
                style: TextStyle(color: met ? c.accentStrong : c.fg2),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              color: met ? c.accentStrong : c.accent,
              backgroundColor: c.surface3,
            ),
          ),
        ],
      ),
    );
  }
}
