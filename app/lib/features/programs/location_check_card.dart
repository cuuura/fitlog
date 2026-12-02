// v1.2 묶음 2 1-4: 프로그램 시작 화면의 장소 줄과 '이 헬스장에 없을 수 있는 종목 N개' 카드.
// 서버 미리보기의 locationCheck(규칙 A 로 확실히 못 하는 종목)만 보여 준다. 앱이 판정하지 않는다.
// 대체 종목을 누르면 슬롯 줄은 시작 요청의 slotChoices 로 바로 바뀌고(기존 슬롯 흐름), 고정 종목은 시작 뒤 교체 안내만 한다.
// 키: `loc-check-line`, `loc-check-card`, `loc-check-item-<liftKey>`, `loc-check-alt-<exerciseId>`.
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/location_check_dto.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/at_location_badge.dart';
import 'program_common.dart';
import 'slot_ui.dart' show programSlots;
import 'start_cards.dart' show StartPreviewState;

class LocationCheckCard extends ConsumerWidget {
  const LocationCheckCard({super.key, required this.definition, required this.preview, required this.slotChoices});

  /// 프로그램 정의(슬롯 lift 를 알아내는 데만 쓴다).
  final Map<String, Object?> definition;
  final ValueListenable<StartPreviewState> preview;
  final ValueNotifier<Map<String, LiftRef>> slotChoices;

  Future<void> _swap(BuildContext context, WidgetRef ref, String liftKey, LocationCheckAlt alt) async {
    final ex = await ref.read(exerciseRepositoryProvider).byId(alt.exerciseId);
    if (!context.mounted) return;
    slotChoices.value = {...slotChoices.value, liftKey: LiftRef(ex, alt.exerciseId)};
    final l = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.locCheckSwapped(alt.name))));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder<StartPreviewState>(
    valueListenable: preview,
    builder: (context, state, _) {
      final check = state.data?.locationCheck;
      if (check == null) return const SizedBox.shrink();
      final l = AppLocalizations.of(context);
      final c = AppColors.of(context);
      final theme = Theme.of(context);
      final slotKeys = {for (final s in programSlots(definition)) s.key};
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '📍 ${l.locCheckLine(check.locationName)}',
              key: const Key('loc-check-line'),
              style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
            ),
            if (check.unavailable.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Material(
                  key: const Key('loc-check-card'),
                  color: c.warnSoft,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: c.warn),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Theme(
                    data: theme.copyWith(dividerColor: const Color(0x00000000)),
                    child: ExpansionTile(
                      key: const Key('loc-check-expansion'),
                      title: Text(l.locCheckTitle(check.unavailable.length), style: theme.textTheme.titleSmall),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final u in check.unavailable) _item(context, ref, l, theme, c, u, slotKeys)],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _item(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l,
    ThemeData theme,
    AppColors c,
    LocationCheckItem u,
    Set<String> slotKeys,
  ) {
    final key = u.liftKey;
    final swappable = key != null && slotKeys.contains(key);
    return Padding(
      key: Key('loc-check-item-${key ?? u.exerciseId}'),
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(u.exerciseName, style: theme.textTheme.titleSmall?.copyWith(color: u.notRegistered ? c.fg2 : null)),
          if (u.notRegistered)
            Text(
              l.locCheckNotRegistered,
              key: Key('loc-check-not-registered-${key ?? u.exerciseId}'),
              style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
            ),
          const SizedBox(height: 4),
          if (u.alternatives.isEmpty)
            Text(l.locCheckNoAlt, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2))
          else ...[
            Text(l.locCheckAltHeader, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final a in u.alternatives)
                  ActionChip(
                    key: Key('loc-check-alt-${a.exerciseId}'),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(a.name),
                        const SizedBox(width: 4),
                        AtLocationBadge(atLocation: a.atLocation),
                      ],
                    ),
                    onPressed: swappable ? () => _swap(context, ref, key, a) : null,
                  ),
              ],
            ),
            if (!swappable)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(l.locCheckAfterStart, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
              ),
          ],
        ],
      ),
    );
  }
}
