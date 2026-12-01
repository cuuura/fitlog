// MY '내 수치' 칸을 누르면 칸 아래로 펼쳐지는 지표별 미니 추이 그래프(체중 화면의 fl_chart 스타일).
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';

enum BodyMetric {
  weight,
  fat,
  muscle;

  double? pick(BodyMeasurement m) => switch (this) {
    BodyMetric.weight => m.weightKg,
    BodyMetric.fat => m.bodyFatPct,
    BodyMetric.muscle => m.skeletalMuscleKg,
  };
}

const bodyMiniChartDays = 84;

/// [list]에서 [metric] 값이 있는 것만 오래된 순으로, 가장 최근 기록 기준 12주 안의 점.
List<BodyMeasurement> bodyMiniPoints(List<BodyMeasurement> list, BodyMetric metric) {
  final withValue = [
    for (final m in list)
      if (metric.pick(m) != null) m,
  ]..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));
  if (withValue.isEmpty) return const [];
  final from = withValue.last.measuredAt.subtract(const Duration(days: bodyMiniChartDays));
  return [
    for (final m in withValue)
      if (!m.measuredAt.isBefore(from)) m,
  ];
}

class BodyMiniChart extends StatelessWidget {
  const BodyMiniChart({super.key, required this.metric, required this.title, required this.list, required this.onAdd});

  final BodyMetric metric;
  final String title;
  final List<BodyMeasurement> list;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final pts = bodyMiniPoints(list, metric);
    Widget body;
    if (pts.length < 2) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(l.meBodyChartEmpty, key: const Key('me-body-chart-empty'), style: TextStyle(color: c.fg2)),
        ),
      );
    } else {
      final from = pts.first.measuredAt;
      final span = math.max(1.0, pts.last.measuredAt.difference(from).inHours / 24.0);
      final spots = [for (final m in pts) FlSpot(m.measuredAt.difference(from).inHours / 24.0, metric.pick(m)!)];
      final ys = spots.map((e) => e.y);
      final minY = ys.reduce(math.min).floorToDouble() - 1;
      final maxY = ys.reduce(math.max).ceilToDouble() + 1;
      final dfmt = DateFormat.Md(Localizations.localeOf(context).toString());
      body = SizedBox(
        key: const Key('me-body-chart'),
        height: 140,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: span,
            minY: minY,
            maxY: maxY,
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            lineTouchData: const LineTouchData(enabled: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 32,
                  getTitlesWidget: (v, meta) => v == meta.min || v == meta.max
                      ? const SizedBox.shrink()
                      : Text(v.toStringAsFixed(0), style: TextStyle(fontSize: 11, color: c.fg2)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  interval: span,
                  getTitlesWidget: (v, meta) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      dfmt.format(from.add(Duration(hours: (v * 24).round())).toLocal()),
                      style: TextStyle(fontSize: 11, color: c.fg2),
                    ),
                  ),
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: false,
                color: c.accentStrong,
                barWidth: 2.5,
                dotData: FlDotData(
                  getDotPainter: (spot, _, _, i) => FlDotCirclePainter(
                    radius: i == spots.length - 1 ? 5 : 3,
                    color: i == spots.length - 1 ? c.accentStrong : Theme.of(context).colorScheme.surface,
                    strokeColor: c.accentStrong,
                    strokeWidth: 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      key: const Key('me-body-trend'),
      margin: const EdgeInsets.only(top: 8, right: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
              TextButton.icon(
                key: const Key('me-body-chart-add'),
                onPressed: onAdd,
                icon: const Icon(Icons.add, size: 18),
                label: Text(l.meBodyChartAdd),
              ),
            ],
          ),
          body,
        ],
      ),
    );
  }
}
