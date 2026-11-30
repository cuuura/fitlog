// STA-5 요약 카드·화면이 같이 쓰는 지표 칸과 문구.
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/session_format.dart';
import 'stats_logic.dart';

String durationText(AppLocalizations l, int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return l.statsMinutes(m);
  return m == 0 ? l.statsHours(h) : l.statsHoursMinutes(h, m);
}

/// 칼로리 추정 문구: "약 320kcal (추정)". 값이 없으면 '-'.
String caloriesText(AppLocalizations l, int? kcal) => kcal == null ? '-' : l.statsKcalEstimate(kcal);

/// 지난 기간 대비 ▲▼ 한 줄. 지난 값이 없으면 빈 문자열.
String deltaText(AppLocalizations l, Delta? d, {required String Function(double) unit}) {
  if (d == null) return '';
  if (d.trend == Trend.same) return '– ${l.statsSame}';
  final pct = d.percent == null ? '' : ' (${d.percent}%)';
  return '${d.arrow} ${unit(d.diff)}$pct';
}

class MetricCell extends StatelessWidget {
  const MetricCell({super.key, required this.label, required this.value, this.delta, this.deltaKey});
  final String label;
  final String value;

  /// "▲ 1회" 같은 비교 문구와 방향(색).
  final ({String text, Trend trend})? delta;
  final Key? deltaKey;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final d = delta;
    final color = d == null || d.text.isEmpty
        ? c.fg2
        : switch (d.trend) {
            Trend.up => c.accentStrong,
            Trend.down => c.warn,
            Trend.same => c.fg2,
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: c.fg2)),
        const SizedBox(height: 2),
        Text(value, style: AppNum.style(context, 20)),
        if (d != null && d.text.isNotEmpty)
          Text(d.text, key: deltaKey, style: TextStyle(fontSize: 12, color: color)),
      ],
    );
  }
}

/// 세션·볼륨·시간·칼로리·PR 다섯 칸.
class SummaryMetrics extends StatelessWidget {
  const SummaryMetrics({super.key, required this.summary, required this.unit, this.keyPrefix = 'summary'});
  final PeriodSummary summary;
  final WeightUnit unit;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = summary.previous;
    final sessionDelta = compareToPrevious(summary.sessions, p?.sessions);
    final volumeDelta = compareToPrevious(summary.volumeKg, p?.volumeKg);
    final kcalDelta = summary.caloriesKcal == null || p?.caloriesKcal == null
        ? null
        : compareToPrevious(summary.caloriesKcal!, p!.caloriesKcal);

    ({String text, Trend trend})? d(Delta? v, String Function(double) u) =>
        v == null ? null : (text: deltaText(l, v, unit: u), trend: v.trend);

    return Wrap(
      spacing: 24,
      runSpacing: 12,
      children: [
        MetricCell(
          key: Key('$keyPrefix-sessions'),
          label: l.statsSessions,
          value: l.statsSessionsValue(summary.sessions),
          delta: d(sessionDelta, (v) => l.statsSessionsValue(v.round())),
          deltaKey: Key('$keyPrefix-sessions-delta'),
        ),
        MetricCell(
          key: Key('$keyPrefix-volume'),
          label: l.statsVolume,
          value: formatVolume(summary.volumeKg, unit),
          delta: d(volumeDelta, (v) => formatVolume(v, unit)),
          deltaKey: Key('$keyPrefix-volume-delta'),
        ),
        MetricCell(
          key: Key('$keyPrefix-duration'),
          label: l.statsDuration,
          value: durationText(l, summary.durationMin),
        ),
        MetricCell(
          key: Key('$keyPrefix-calories'),
          label: l.statsCalories,
          value: caloriesText(l, summary.caloriesKcal),
          delta: d(kcalDelta, (v) => '${v.round()}kcal'),
          deltaKey: Key('$keyPrefix-calories-delta'),
        ),
        MetricCell(key: Key('$keyPrefix-pr'), label: l.statsPr, value: l.statsPrValue(summary.prCount)),
      ],
    );
  }
}
