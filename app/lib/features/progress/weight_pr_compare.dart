// 회차 비교의 무게 PR 비교(2026-12-29 사용자 요청: "횟수 PR뿐 아니라 무게 PR도, 1RM 예상값과 실수행 무게로 비교").
// 실제 든 최고 무게와 예상 1RM을 각각 오늘 · 지난번 · 이전 PR 세 줄 막대로 보여 준다.
// 키: `weight-pr-<exerciseId>`, 줄 `wpr-<actual|e1rm>-<today|last|pr>-<exerciseId>`, 판정 `wpr-<actual|e1rm>-verdict-<exerciseId>`.
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/stats_dto.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';

/// 그 세션에서 가장 무거운(보조 종목은 가장 가벼운) 세트. 같은 무게면 횟수가 많은 쪽.
SnapSet? topSet(Snap? s, {bool lowerIsBetter = false}) {
  if (s == null || s.sets.isEmpty) return null;
  return s.sets.reduce((a, b) {
    if (a.weightKg == b.weightKg) return b.reps > a.reps ? b : a;
    final bBetter = lowerIsBetter ? b.weightKg < a.weightKg : b.weightKg > a.weightKg;
    return bBetter ? b : a;
  });
}

class WeightPrCompare extends StatelessWidget {
  const WeightPrCompare({super.key, required this.c, required this.unit, this.lastDate});
  final ExerciseComparison c;
  final WeightUnit unit;

  /// 지난번 날짜(M/D). 없으면 날짜 없이.
  final String? lastDate;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final id = c.exerciseId;
    // 예상 1RM은 계산값이라 소수 첫째 자리까지만 보여 준다.
    String f(double kg) => Units.format((kg * 10).roundToDouble() / 10, unit);
    String md(DateTime d) => '${d.toLocal().month}/${d.toLocal().day}';
    final today = topSet(c.current, lowerIsBetter: c.lowerIsBetter);
    final last = topSet(c.previous, lowerIsBetter: c.lowerIsBetter);
    final bw = c.bestWeight;
    final be = c.bestE1rm;
    final lastLabel = lastDate == null ? l.cmpColLast : '${l.cmpColLast} ($lastDate)';

    final actual = _Metric(
      keyPart: 'actual',
      title: l.cmpWeightActual,
      lowerIsBetter: c.lowerIsBetter,
      rows: [
        _Row('today', l.progressLegendToday, today?.weightKg, today == null ? null : '${f(today.weightKg)} \u00d7 ${today.reps}', colors.accent),
        _Row('last', lastLabel, last?.weightKg, last == null ? null : '${f(last.weightKg)} \u00d7 ${last.reps}', colors.last),
        _Row('pr', bw == null ? l.cmpWeightRowPr : '${l.cmpWeightRowPr} (${md(bw.achievedAt)})', bw?.weightKg,
            bw == null ? null : '${f(bw.weightKg)} \u00d7 ${bw.reps}', colors.pr),
      ],
    );
    final e1rm = _Metric(
      keyPart: 'e1rm',
      title: l.cmpWeightE1rm,
      lowerIsBetter: false,
      rows: [
        _Row('today', l.progressLegendToday, c.current.bestE1rmKg, c.current.bestE1rmKg == null ? null : f(c.current.bestE1rmKg!), colors.accent),
        _Row('last', lastLabel, c.previous?.bestE1rmKg, c.previous?.bestE1rmKg == null ? null : f(c.previous!.bestE1rmKg!), colors.last),
        _Row('pr', be == null ? l.cmpWeightRowPr : '${l.cmpWeightRowPr} (${md(be.achievedAt)})', be?.e1rmKg,
            be?.e1rmKg == null ? null : '${f(be!.e1rmKg!)} \u00b7 ${Units.format(be.weightKg, unit, withUnit: false)}\u00d7${be.reps}', colors.pr),
      ],
    );
    // 보조 종목은 예상 1RM이 없다. 오늘 값이 하나도 없으면 그 묶음은 그리지 않는다.
    final metrics = [actual, if (!c.lowerIsBetter && e1rm.rows.first.value != null) e1rm];
    if (actual.rows.first.value == null) return const SizedBox.shrink();

    return Container(
      key: Key('weight-pr-$id'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: colors.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.cmpWeightPrTitle, style: Theme.of(context).textTheme.titleSmall),
          for (final m in metrics) ...[
            const SizedBox(height: 10),
            Text(m.title, style: TextStyle(fontSize: 12, color: colors.fg2, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            for (final r in m.rows) _bar(context, m, r, id),
            _verdict(context, m, id, f),
          ],
        ],
      ),
    );
  }

  Widget _bar(BuildContext context, _Metric m, _Row r, String id) {
    final colors = AppColors.of(context);
    final max = m.rows.map((e) => e.value ?? 0).fold<double>(0, (a, b) => b > a ? b : a);
    final frac = r.value == null || max <= 0 ? 0.0 : (r.value! / max).clamp(0.02, 1.0);
    return Padding(
      key: Key('wpr-${m.keyPart}-${r.keyPart}-$id'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 96, child: Text(r.label, style: TextStyle(fontSize: 12, color: colors.fg2))),
          Expanded(
            child: ExcludeSemantics(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: frac == 0.0 ? 0.001 : frac,
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: r.value == null ? Colors.transparent : r.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 96),
            child: Text(
              r.text ?? '-',
              textAlign: TextAlign.right,
              style: AppNum.table(context, color: r.keyPart == 'today' ? null : colors.fg2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _verdict(BuildContext context, _Metric m, String id, String Function(double) f) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final today = m.rows[0].value;
    final pr = m.rows[2].value;
    if (today == null) return const SizedBox.shrink();
    final String text;
    var isPr = false;
    if (pr == null) {
      text = l.cmpWeightNoPr;
    } else {
      final diff = today - pr;
      if (diff.abs() < 0.005) {
        text = l.cmpWeightSamePr;
      } else {
        isPr = m.lowerIsBetter ? diff < 0 : diff > 0;
        final amount = f(diff.abs());
        text = isPr
            ? l.cmpWeightNewPr('${diff > 0 ? '+' : '\u2212'}$amount')
            : (diff > 0 ? l.cmpWeightAbovePr(amount) : l.cmpWeightBelowPr(amount));
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        key: Key('wpr-${m.keyPart}-verdict-$id'),
        children: [
          if (isPr) ...[Icon(Icons.star_rounded, size: 16, color: colors.pr), const SizedBox(width: 4)],
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12, color: isPr ? colors.pr : colors.fg2, fontWeight: isPr ? FontWeight.w600 : null)),
          ),
        ],
      ),
    );
  }
}

class _Metric {
  const _Metric({required this.keyPart, required this.title, required this.rows, required this.lowerIsBetter});
  final String keyPart;
  final String title;
  final List<_Row> rows;
  final bool lowerIsBetter;
}

class _Row {
  const _Row(this.keyPart, this.label, this.value, this.text, this.color);
  final String keyPart;
  final String label;
  final double? value;
  final String? text;
  final Color color;
}
