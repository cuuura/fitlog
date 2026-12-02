// 1RM 신뢰도 안내(v1.2 3단계): staleWarning이 있으면 주황 한 줄, confidence LOW면 '추정' 꼬리표.
// 1RM을 보여 주는 곳(근력 화면·종목 기록·시작 화면 1RM 줄)에 한 줄로 끼운다. 둘 다 없으면 아무것도 그리지 않는다.
// 키: `onerm-stale-notice`, `onerm-low-tag`.
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/program_dto.dart' show OneRmConfidence, OneRmFreshness;
import '../theme.dart';
import '../units.dart';
import '../api/dto.dart' show WeightUnit;

/// 나이(일) -> 개월(최소 1).
int staleMonths(int ageDays) => (ageDays / 30).round().clamp(1, 1200);

/// 주황 안내 문구. 경고가 없으면 null. 나이를 모르면 서버 메시지를 그대로 쓴다.
String? oneRmStaleText(AppLocalizations l, OneRmFreshness f, WeightUnit unit) {
  if (f.staleWarning == null) return null;
  final age = f.ageDays;
  if (age == null) return f.staleWarning!.isEmpty ? null : f.staleWarning;
  final months = staleMonths(age);
  final r = f.recentEstimateKg;
  return r == null ? l.oneRmStaleOnly(months) : l.oneRmStaleWithRecent(months, Units.format(r, unit));
}

/// 신뢰도 LOW일 때의 '추정' 꼬리표.
class OneRmLowTag extends StatelessWidget {
  const OneRmLowTag({super.key, required this.freshness});
  final OneRmFreshness freshness;

  @override
  Widget build(BuildContext context) {
    if (freshness.confidence != OneRmConfidence.LOW) return const SizedBox.shrink();
    final c = AppColors.of(context);
    return Container(
      key: const Key('onerm-low-tag'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(10)),
      child: Text(
        AppLocalizations.of(context).oneRmTagEstimate,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.fg2),
      ),
    );
  }
}

/// 주황 안내 한 줄(+ LOW면 '추정' 꼬리표).
class OneRmNotice extends StatelessWidget {
  const OneRmNotice({super.key, required this.freshness, this.unit = WeightUnit.KG, this.padding = EdgeInsets.zero});
  final OneRmFreshness freshness;
  final WeightUnit unit;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final text = oneRmStaleText(AppLocalizations.of(context), freshness, unit);
    final low = freshness.confidence == OneRmConfidence.LOW;
    if (text == null && !low) return const SizedBox.shrink();
    final c = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (text != null)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.schedule, size: 16, color: c.warn),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      text,
                      key: const Key('onerm-stale-notice'),
                      style: TextStyle(fontSize: 12, color: c.warn),
                    ),
                  ),
                ],
              ),
            ),
          if (low) ...[const SizedBox(width: 8), OneRmLowTag(freshness: freshness)],
        ],
      ),
    );
  }
}
