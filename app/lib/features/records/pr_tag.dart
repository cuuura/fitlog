// W2: 세션별 PR 개수(로컬 계산, contracts/v1.2/pr-display.md)와 호박색 별 표시.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/weight_meaning.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';

/// 세션 id -> PR 난 종목 수. 설정 추정식이 바뀌면 다시 계산한다. 오프라인에서도 로컬 기록으로 나온다.
final sessionPrCountsProvider = StreamProvider<Map<String, int>>((ref) {
  final formula = ref.watch(settingsProvider.select((s) => s.e1rmFormula));
  final lower = ref.watch(lowerIsBetterIdsProvider); // ASSISTED 종목은 낮은 보조 무게가 PR
  return ref.watch(sessionRepositoryProvider).watchPrCounts(formula, lowerIsBetter: lower);
});

/// 별(색+모양) + 'PR n'. [count]가 0 이하면 아무것도 그리지 않는다.
class PrTag extends StatelessWidget {
  const PrTag({super.key, required this.count, this.fontSize = 12});
  final int count;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final text = AppLocalizations.of(context).gapW2PrCount(count);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: fontSize + 4, color: c.pr),
          const SizedBox(width: 2),
          Text(text, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: c.pr)),
        ],
      ),
    );
  }
}
