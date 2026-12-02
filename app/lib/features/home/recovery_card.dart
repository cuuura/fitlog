import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/ui/muscle_map.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import 'plan_card_info.dart' show daysSince;
import 'recovery.dart';

/// 홈 '근육 회복' 카드: 부위별 회복됨·내일·모레 3단계(퍼센트 없음)와 최근 컨디션 한 줄.
/// 기록이 없으면 보이지 않는다.
class RecoveryCard extends ConsumerWidget {
  const RecoveryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(recoverySummaryProvider);
    if (r.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final today = ref.watch(clockProvider)().toLocal();
    final cond = r.condition;

    String level(RecoveryLevel v) => switch (v) {
      RecoveryLevel.recovered => l.homeRecoveryReady,
      RecoveryLevel.tomorrow => l.homeRecoveryTomorrow,
      RecoveryLevel.dayAfter => l.homeRecoveryDayAfter,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        key: const Key('home-recovery-card'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l.homeRecoveryTitle, style: text.titleMedium),
                ),
                Flexible(
                  child: Text(
                    l.homeRecoveryNote,
                    textAlign: TextAlign.end,
                    style: text.bodySmall?.copyWith(color: c.fg2),
                  ),
                ),
              ],
            ),
            if (r.muscles.isNotEmpty) const SizedBox(height: 8),
            if (r.muscles.any((m) => m.level != RecoveryLevel.recovered)) ...[
              MuscleMap(
                key: const Key('muscle-map'),
                height: 120,
                intensity: {
                  for (final m in r.muscles)
                    m.muscle.name: switch (m.level) {
                      RecoveryLevel.recovered => 0.0,
                      RecoveryLevel.tomorrow => 0.5,
                      RecoveryLevel.dayAfter => 1.0,
                    },
                },
                semanticsLabel: l.muscleMapRecoverySemantics(
                  [
                    for (final m in r.muscles)
                      if (m.level != RecoveryLevel.recovered) muscleLabel(l, m.muscle),
                  ].join(', '),
                ),
              ),
              Center(
                child: Text(
                  l.muscleMapRecoveryNote,
                  style: text.bodySmall?.copyWith(color: c.fg2),
                ),
              ),
              const SizedBox(height: 4),
            ],
            for (final lv in RecoveryLevel.values.reversed)
              if (r.at(lv).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  // 큰 글씨·긴 영어 문구에서도 넘치지 않게 고정 폭 없이 줄바꿈한다.
                  child: Wrap(
                    key: Key('recovery-row-${lv.name}'),
                    spacing: 12,
                    children: [
                      Text(level(lv), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text(
                        [for (final m in r.at(lv)) muscleLabel(l, m.muscle)].join(' · '),
                        style: text.bodyMedium?.copyWith(color: c.fg2),
                      ),
                    ],
                  ),
                ),
            if (cond != null) ...[
              const SizedBox(height: 8),
              Divider(height: 1, color: c.line),
              const SizedBox(height: 8),
              Text(
                key: const Key('recovery-condition'),
                '${l.homeRecoveryCondition} · '
                '${l.homeRecoveryConditionLine(_v(cond.readiness.sleep), _v(cond.readiness.energy), _v(cond.readiness.soreness))}'
                ' · ${l.homeRecoveryConditionWhen(_when(l, daysSince(cond.at, today)))}',
                style: text.bodySmall?.copyWith(color: c.fg2),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 값은 1~5(5가 가장 좋음). 입력 안 한 칸은 '-'.
  static String _v(int? n) => n == null ? '-' : '$n/5';

  static String _when(AppLocalizations l, int days) => switch (days) {
    0 => l.refCWhenToday,
    1 => l.refCWhenYesterday,
    final n => l.refCWhenDays(n),
  };
}
