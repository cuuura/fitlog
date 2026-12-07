// 모든 세트를 끝낸 뒤 하단: "여력이 남았다면" 추천 카드 + 활성 "세션 종료" 버튼.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../rest_timer/rest_timer_bar.dart';
import 'accessory_suggest.dart';

class SessionEndBar extends ConsumerWidget {
  const SessionEndBar({
    super.key,
    required this.session,
    required this.exercises,
    required this.onEnd,
    required this.onAddExercise,
    required this.onPick,
    required this.bonusDismissed,
    required this.onDismissBonus,
  });
  final Session session;
  final Map<String, Exercise> exercises;
  final VoidCallback onEnd;
  final VoidCallback onAddExercise;
  final ValueChanged<String> onPick;
  final bool bonusDismissed;
  final VoidCallback onDismissBonus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final ids = bonusDismissed
        ? const <String>[]
        : (ref.watch(accessorySuggestionsProvider(accessoryKeyOf(session))).value ?? const <String>[]);
    final shown = [for (final id in ids) if (exercises[id] != null) exercises[id]!];
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const RestTimerBar(),
            if (shown.isNotEmpty)
              Card(
                key: const Key('bonus-card'),
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(l.revBBonusTitle, style: Theme.of(context).textTheme.titleSmall)),
                          IconButton(
                            key: const Key('bonus-dismiss'),
                            tooltip: l.revBBonusDismiss,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: onDismissBonus,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final e in shown)
                            ActionChip(
                              key: Key('bonus-${e.id}'),
                              label: Text(exerciseDisplayName(context, e)),
                              onPressed: () => onPick(e.id),
                            ),
                          TextButton.icon(
                            key: const Key('bonus-add'),
                            icon: const Icon(Icons.add),
                            label: Text(l.sessionAddExercise),
                            onPressed: onAddExercise,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('end-session-bottom'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: onEnd,
                  child: Text(l.revBEndSession),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
