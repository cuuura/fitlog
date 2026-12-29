// 몸의 변화: 체중·체지방량·제지방량과 그 변화, 처음과 지금의 구성 막대. BMI 는 보여 주지 않는다.
// 분석 첫 화면과 근력 추이 상세가 함께 쓴다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/theme.dart';
import '../../../core/units.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart';
import 'overview_common.dart';
import 'overview_text.dart';

class BodyCard extends ConsumerWidget {
  const BodyCard({super.key, required this.body, required this.weeks, this.detailPath});
  final OverviewBody body;
  final int weeks;
  final String? detailPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final unit = analysisUnit(ref, null);
    final shared = body.status != BodyStatus.notShared;
    return OvCard(
      key: const Key('overview-body'),
      title: l.ovBodyTitle,
      small: l.ovBodySmall(weeks),
      detailPath: shared ? detailPath : null,
      detailKey: const Key('overview-more-body'),
      // 값이 하나도 없으면 끝 줄 대신 본문 자리에서 말한다.
      say: shared && (body.weightKg ?? body.compositionTo?.weightKg) != null ? bodySay(l, body, unit) : null,
      child: !shared
          ? muted(context, l.ovBodyNotShared, size: 14, key: const Key('body-not-shared'))
          : _content(context, l, unit),
    );
  }

  /// 지방·제지방 측정이 마지막 체중보다 일주일 넘게 앞서면 '지금' 대신 날짜로 적는다.
  bool _isNow(String? iso) {
    final d = DateTime.tryParse(iso ?? ''), last = DateTime.tryParse(body.to ?? '');
    return d == null || last == null || last.difference(d).inDays <= 7;
  }

  Widget _content(BuildContext context, AppLocalizations l, WeightUnit unit) {
    final from = body.compositionFrom, to = body.compositionTo;
    final weight = body.weightKg ?? to?.weightKg;
    if (weight == null) {
      return muted(context, l.ovBodySayNoData, size: 14, key: const Key('body-empty'));
    }
    String n(double kg) => Units.toDisplay(kg, unit).toStringAsFixed(1);
    final stats = <(String, String, String?)>[
      (
        '${l.ovBodyWeight} (${Units.unitName(unit)})',
        n(weight),
        body.deltaKg == null ? null : signedMass(body.deltaKg!, unit),
      ),
      if (to != null) ...[
        (
          '${l.ovBodyFatMass} (${Units.unitName(unit)})',
          n(to.fatKg),
          from == null ? null : signedMass(to.fatKg - from.fatKg, unit),
        ),
        (
          '${l.ovBodyLeanMass} (${Units.unitName(unit)})',
          n(to.leanKg),
          from == null ? null : signedMass(to.leanKg - from.leanKg, unit),
        ),
      ] else if (body.fatPct != null)
        ('${l.ovBodyFatPct} (%)', fmtNum(body.fatPct!), null),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            // 늘 3칸 너비를 기준으로 놓아 두 칸일 때도 자리가 같게.
            final cols = box.maxWidth >= 260 * MediaQuery.textScalerOf(context).scale(1) ? 3 : 1;
            final w = (box.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                for (final s in stats)
                  SizedBox(
                    width: w,
                    child: _Stat(label: s.$1, value: s.$2, delta: s.$3),
                  ),
              ],
            );
          },
        ),
        if (from != null && to != null) ...[
          const SizedBox(height: 14),
          _Split(label: ovShort(from.date) ?? '', point: from, unit: unit),
          const SizedBox(height: 6),
          _Split(label: _isNow(to.date) ? l.ovBodyNow : ovShort(to.date) ?? '', point: to, unit: unit),
        ],
      ],
    );
  }
}

String? ovShort(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null ? null : '${d.month}/${d.day}';
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.delta});
  final String label;
  final String value;
  final String? delta;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      muted(context, label),
      Text(value, style: numStyle(context, 28, value)),
      if (delta != null) Text(delta!, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
    ],
  );
}

/// 제지방(민 채움) + 지방(옅은 채움) 가로 막대. 값은 막대 안에 글로도 적는다.
class _Split extends StatelessWidget {
  const _Split({required this.label, required this.point, required this.unit});
  final String label;
  final BodyPoint point;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    String n(double kg) => Units.toDisplay(kg, unit).toStringAsFixed(1);
    final total = point.leanKg + point.fatKg;
    final share = total <= 0 ? 0.5 : (point.fatKg / total);
    Widget part(String text, Color bg, Color fg, BorderRadius r) => Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: r),
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg),
        ),
      ),
    );
    return Row(
      children: [
        SizedBox(width: 40 * MediaQuery.textScalerOf(context).scale(1), child: muted(context, label)),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              // 지방 칸은 글자가 들어갈 만큼은 넓게.
              final fat = (box.maxWidth * share).clamp(box.maxWidth * 0.28, box.maxWidth * 0.6);
              return Row(
                children: [
                  Expanded(
                    child: part(
                      l.ovBodyLean(n(point.leanKg)),
                      c.accent,
                      c.onAccent,
                      const BorderRadius.horizontal(left: Radius.circular(5)),
                    ),
                  ),
                  const SizedBox(width: 2),
                  SizedBox(
                    width: fat,
                    child: part(
                      l.ovBodyFat(n(point.fatKg)),
                      c.surface3,
                      c.fg,
                      const BorderRadius.horizontal(right: Radius.circular(5)),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
