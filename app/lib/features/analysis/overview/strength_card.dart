// 3대 근력 카드: 합계, 종목별 현재 값·근거·추이(예상은 점선·속 빈 점·옅은 띠).
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/theme.dart';
import '../../../core/units.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart';
import 'josa.dart';
import 'overview_common.dart';
import 'overview_text.dart';

/// 경고 색은 자기 기록에서 온 값에만(유추·계획 값은 판단에 쓰지 않는다).
ProgressStatus liftStatus(StrengthLift x, List<ExerciseProgressRow> exercises) {
  if (x.derived || x.currentKg == null) return ProgressStatus.unknown;
  if (x.status != ProgressStatus.down) return x.status;
  // 하락 경고는 세션 4번 이상일 때만.
  final row = exercises.where((e) => e.exerciseId == x.exerciseId).firstOrNull;
  return (row?.sessions ?? x.series.length) >= 4 ? ProgressStatus.down : ProgressStatus.unknown;
}

class StrengthCard extends ConsumerWidget {
  const StrengthCard({super.key, required this.data, this.detailPath, this.fill = false});
  final AnalysisOverview data;
  final String? detailPath;
  final bool fill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final s = data.strength;
    WeightUnit unitOf(String? id) => analysisUnit(ref, id);
    final total = s.totalKg;
    final unit = unitOf(null);

    final sub = [
      if (s.lowKg != null && s.highKg != null)
        l.ovStrengthRange(kgInt(s.lowKg!, unit), kgInt(s.highKg!, unit), Units.unitName(unit)),
      if (s.deltaKg != null) l.ovStrengthDelta(data.weeks, fmtSigned(Units.toDisplay(s.deltaKg!, unit), digits: 0)),
      if (s.forecastTotalKg != null) _forecastTotal(l, s, unit),
    ].join(' · ');

    return OvCard(
      key: const Key('overview-strength'),
      title: l.ovStrengthTitle,
      small: l.ovStrengthSmall(data.weeks),
      detailPath: detailPath,
      detailKey: const Key('overview-more-strength'),
      say: _say(l, s),
      fill: fill,
      grow: true,
      child: LayoutBuilder(
        builder: (context, box) {
          // 옆 칸에 맞춰 늘어날 때는 그래프가 있는 줄들이 남는 높이를 똑같이 나눠 갖는다.
          // 글자를 크게 키우면 줄 높이가 제각각이라 늘리지 않는다.
          final share = box.hasBoundedHeight && MediaQuery.textScalerOf(context).scale(1) <= 1.1;
          return Column(
            mainAxisSize: share ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (total != null)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  children: [
                    _BigValue(
                      key: const Key('strength-total'),
                      value: estimateText(l, kgInt(total, unit), s.estimated),
                      unit: l.ovStrengthTotalUnit(Units.unitName(unit)),
                      size: 42,
                    ),
                    if (sub.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(sub, style: TextStyle(fontSize: 13.5, color: c.fg2)),
                      ),
                  ],
                )
              else
                muted(context, l.ovStrengthNoTotal, size: 14, key: const Key('strength-no-total')),
              for (final x in s.lifts) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: c.line),
                const SizedBox(height: 12),
                if (share && LiftRow.hasChart(x))
                  Expanded(
                    child: LiftRow(lift: x, status: liftStatus(x, data.exercises), today: data.today),
                  )
                else
                  LiftRow(lift: x, status: liftStatus(x, data.exercises), today: data.today),
              ],
            ],
          );
        },
      ),
    );
  }

  String _forecastTotal(AppLocalizations l, OverviewStrength s, WeightUnit unit) {
    final value = kgInt(s.forecastTotalKg!, unit);
    final trend = s.lifts.every((x) => x.forecast?.kind == ForecastKind.trend);
    if (trend) return l.ovForecastTotalTrend(value);
    final date = ovDate(l, s.forecastDate);
    return date.isEmpty ? '' : l.ovForecastTotalDate(date, value);
  }

  (String, String)? _say(AppLocalizations l, OverviewStrength s) {
    if (s.lifts.every((x) => x.currentKg == null)) return (l.ovStrengthSayEmptyLead, l.ovStrengthSayEmpty);
    final stuck = [
      for (final x in s.lifts)
        if (const {ProgressStatus.stalled, ProgressStatus.down}.contains(liftStatus(x, data.exercises))) liftName(l, x),
    ];
    if (stuck.isNotEmpty) {
      final names = stuck.join('·');
      return (l.ovStrengthSayStuckLead(names, josaSubject(names)), l.ovStrengthSayStuck);
    }
    if (s.lifts.any((x) => x.estimated && x.currentKg != null)) return (l.ovStrengthSayEstLead, l.ovStrengthSayEst);
    return (l.ovStrengthSayOkLead, l.ovStrengthSayOk);
  }
}

class _BigValue extends StatelessWidget {
  const _BigValue({super.key, required this.value, required this.unit, required this.size});
  final String value;
  final String unit;
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: value, style: numStyle(context, size, value)),
        TextSpan(
          text: ' $unit',
          style: TextStyle(fontSize: 13.5, color: AppColors.of(context).fg2),
        ),
      ],
    ),
  );
}

/// 3대 한 종목: 값·근거와 추이 그래프. 근력 추이 상세도 자기 기록이 없는 종목에 쓴다.
class LiftRow extends ConsumerWidget {
  const LiftRow({super.key, required this.lift, required this.status, required this.today, this.note});

  /// 근거 아래에 덧붙이는 한 줄.
  final String? note;

  static bool hasChart(StrengthLift x) => x.currentKg != null && (x.series.length >= 2 || x.forecast != null);

  final StrengthLift lift;
  final ProgressStatus status;
  final String? today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    WeightUnit unitOf(String? id) => analysisUnit(ref, id);
    final unit = unitOf(lift.exerciseId);
    final name = liftName(l, lift);
    final kg = lift.currentKg;
    final basis = basisParts(l, lift, unitOf);
    final chip = switch (status) {
      ProgressStatus.up => (l.ovStatusUp, Tone.good),
      ProgressStatus.stalled => (l.ovStatusStalled, Tone.caution),
      ProgressStatus.down => (l.ovStatusDown, Tone.bad),
      _ => null,
    };
    final info = Column(
      key: Key('lift-${lift.key}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            if (chip != null) AnChip(chip.$1, tone: chip.$2),
          ],
        ),
        if (kg == null)
          Padding(padding: const EdgeInsets.only(top: 4), child: muted(context, liftEmptyText(l, lift.key), size: 13.5))
        else ...[
          _BigValue(value: estimateText(l, kgInt(kg, unit), lift.estimated), unit: Units.unitName(unit), size: 32),
          // 낱말 중간에서 끊기지 않게 종목 이름과 세트를 덩어리로 놓는다.
          if (basis.isNotEmpty)
            Wrap(
              key: Key('lift-basis-${lift.key}'),
              spacing: 4,
              children: [for (final part in basis) muted(context, part)],
            ),
          if (lift.lowKg != null && lift.highKg != null)
            muted(context, l.ovLiftRange(kgInt(lift.lowKg!, unit), kgInt(lift.highKg!, unit), Units.unitName(unit))),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: muted(context, note!)),
        ],
      ],
    );
    if (!hasChart(lift)) return info;
    final color = switch (status) {
      ProgressStatus.stalled => c.pr,
      ProgressStatus.down => c.fail,
      _ => c.accent,
    };
    final chart = LiftChart(lift: lift, unit: unit, color: color, today: today);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 470
          ? Row(
              children: [
                SizedBox(width: 225, child: info),
                const SizedBox(width: 16),
                Expanded(child: chart),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: box.hasBoundedHeight ? MainAxisSize.max : MainAxisSize.min,
              children: [
                info,
                const SizedBox(height: 8),
                if (box.hasBoundedHeight) Expanded(child: chart) else chart,
              ],
            ),
    );
  }
}

/// 실제(또는 유추) 추이 + 예상 점선 + 범위 띠. 축은 하나이고 눈금 대신 값을 직접 적는다.
class LiftChart extends StatelessWidget {
  const LiftChart({super.key, required this.lift, required this.unit, required this.color, required this.today});
  final StrengthLift lift;
  final WeightUnit unit;
  final Color color;
  final String? today;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final surface = Theme.of(context).colorScheme.surface;
    final scaler = MediaQuery.textScalerOf(context);
    final history = [
      for (final p in lift.series)
        if (DateTime.tryParse(p.weekStart) case final d?) (d, p.kg),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final now = history.isNotEmpty ? history.last : (DateTime.tryParse(today ?? '') ?? DateTime.now(), lift.currentKg!);
    if (history.isEmpty) history.add(now);
    final origin = history.first.$1;
    double day(DateTime d) => DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(origin.year, origin.month, origin.day)).inDays.toDouble();
    double v(double kg) => Units.toDisplay(kg, unit);

    final f = lift.forecast;
    final fDate = DateTime.tryParse(f?.date ?? '');
    final fx = f == null || fDate == null ? null : math.max(day(fDate), day(now.$1) + 7);
    final nowX = day(now.$1);
    final maxX = math.max(fx ?? nowX, nowX == 0 ? 1.0 : nowX);

    final actual = LineChartBarData(
      spots: [for (final p in history) FlSpot(day(p.$1), v(p.$2))],
      color: color,
      barWidth: 2.5,
      isStrokeCapRound: true,
      dashArray: lift.estimated ? [2, 5] : null,
      dotData: FlDotData(
        // 예상치는 모든 점을 속 빈 원으로, 실제 기록은 지금 점만 채워서.
        checkToShowDot: (spot, _) => lift.estimated || spot.x == nowX,
        getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
          radius: spot.x == nowX ? 4.5 : 3,
          color: lift.estimated ? surface : color,
          strokeColor: color,
          strokeWidth: 2,
        ),
      ),
    );
    final bars = [actual];
    final between = <BetweenBarsData>[];
    var lo = history.map((p) => v(p.$2)).reduce(math.min);
    var hi = history.map((p) => v(p.$2)).reduce(math.max);
    if (f != null && fx != null) {
      final nowY = v(now.$2);
      bars.add(
        LineChartBarData(
          spots: [FlSpot(nowX, nowY), FlSpot(fx, v(f.kg))],
          color: color,
          barWidth: 2,
          dashArray: [5, 5],
          dotData: FlDotData(
            checkToShowDot: (spot, _) => spot.x == fx,
            getDotPainter: (_, _, _, _) =>
                FlDotCirclePainter(radius: 3.5, color: surface, strokeColor: color, strokeWidth: 2),
          ),
        ),
      );
      lo = math.min(lo, v(f.kg));
      hi = math.max(hi, v(f.kg));
      if (f.lowKg != null && f.highKg != null) {
        // 띠는 지금 값의 범위에서 예상 범위로 벌어진다.
        final startLow = v(lift.lowKg ?? now.$2), startHigh = v(lift.highKg ?? now.$2);
        for (final (a, b) in [(startLow, v(f.lowKg!)), (startHigh, v(f.highKg!))]) {
          bars.add(
            LineChartBarData(
              spots: [FlSpot(nowX, a), FlSpot(fx, b)],
              color: Colors.transparent,
              barWidth: 0,
              dotData: const FlDotData(show: false),
            ),
          );
          lo = math.min(lo, math.min(a, b));
          hi = math.max(hi, math.max(a, b));
        }
        between.add(
          BetweenBarsData(fromIndex: bars.length - 2, toIndex: bars.length - 1, color: color.withValues(alpha: 0.13)),
        );
      }
    }
    final pad = math.max((hi - lo) * 0.12, 1.0);
    final minY = lo - pad, maxY = hi + pad;
    final valueText = f == null || fx == null ? null : l.ovAbout(kgInt(f.kg, unit));
    final labelStyle = TextStyle(fontSize: 12, color: c.fg2);
    // 넓은 화면(두 열)에서는 옆 칸 높이에 맞게 조금 크게.
    final baseHeight = MediaQuery.sizeOf(context).width >= 960 ? 116.0 : 86.0;
    final labelHeight = scaler.scale(12) * 1.5;

    String tip(LineBarSpot s) {
      final value = '${fmtNum(s.y, digits: 0)} ${Units.unitName(unit)}';
      if (s.barIndex == 1 && s.x == fx) {
        return l.ovTipForecast(ovDate(l, f!.date), l.ovAbout(value));
      }
      if (s.x == nowX) return l.ovTipNow(estimateText(l, value, lift.estimated));
      final d = origin.add(Duration(days: s.x.round()));
      return l.ovTipActual(l.analysisDateMd(d.month, d.day), estimateText(l, value, lift.estimated));
    }

    return Semantics(
      label: l.ovChartSemantics(liftName(l, lift), estimateText(l, kgInt(lift.currentKg!, unit), lift.estimated)),
      child: LayoutBuilder(
        builder: (context, box) {
          // 남는 높이가 있으면 그만큼 키운다.
          final chartHeight = box.hasBoundedHeight ? math.max(56.0, box.maxHeight - labelHeight) : baseHeight;
          final valueWidth = valueText == null ? 8.0 : scaler.scale(14) * 3.6 + 8;
          final plot = math.max(box.maxWidth - valueWidth - 8, 40.0);
          double px(double x) => 6 + x / maxX * (plot - 6);
          final labelWidth = scaler.scale(12) * 5;
          Widget label(double x, String text) => Positioned(
            left: (px(x) - labelWidth / 2).clamp(0.0, math.max(0.0, box.maxWidth - labelWidth)),
            width: labelWidth,
            bottom: 0,
            child: Text(text, textAlign: TextAlign.center, maxLines: 1, softWrap: false, style: labelStyle),
          );
          final showEnd = fx != null && px(fx) - px(nowX) > labelWidth * 0.9;
          return SizedBox(
            height: chartHeight + labelHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: plot,
                  height: chartHeight,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: LineChart(
                      key: Key('lift-chart-${lift.key}'),
                      duration: Duration.zero,
                      LineChartData(
                        minX: 0,
                        maxX: maxX,
                        minY: minY,
                        maxY: maxY,
                        clipData: const FlClipData.none(),
                        lineBarsData: bars,
                        betweenBarsData: between,
                        gridData: const FlGridData(show: false),
                        titlesData: const FlTitlesData(show: false),
                        borderData: FlBorderData(
                          show: true,
                          border: Border(bottom: BorderSide(color: c.line)),
                        ),
                        lineTouchData: LineTouchData(
                          touchSpotThreshold: 24,
                          getTouchedSpotIndicator: (bar, indexes) => [
                            for (final _ in indexes)
                              TouchedSpotIndicatorData(
                                FlLine(color: c.line, strokeWidth: bar.barWidth == 0 ? 0 : 1),
                                FlDotData(show: bar.barWidth > 0),
                              ),
                          ],
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipColor: (_) => c.fg,
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            getTooltipItems: (spots) {
                              // 띠의 보이지 않는 선과, 지금 점이 겹치는 예상선은 말풍선에서 뺀다.
                              var shown = false;
                              return [
                                for (final s in spots)
                                  if (shown || s.barIndex > 1 || (s.barIndex == 1 && s.x == nowX))
                                    null
                                  else
                                    () {
                                      shown = true;
                                      return LineTooltipItem(tip(s), TextStyle(fontSize: 12.5, color: surface));
                                    }(),
                              ];
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (valueText != null)
                  Positioned(
                    left: plot + 8,
                    top: ((maxY - v(f!.kg)) / (maxY - minY) * chartHeight - scaler.scale(14) * 0.7).clamp(
                      0.0,
                      chartHeight - scaler.scale(14),
                    ),
                    child: Text(valueText, style: numStyle(context, 14, valueText, weight: FontWeight.w600)),
                  ),
                label(nowX, l.ovChartNow),
                if (showEnd) label(fx, forecastLabel(l, f!.kind)),
              ],
            ),
          );
        },
      ),
    );
  }
}
