// 홈의 합치기 안내: AI 합치기 요청 배너 + 한 번짜리 "이 종목 합칠까요?" 안내(stage5-merge.md 6절).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_controller.dart';
import '../exercise_picker/exercise_labels.dart';
import '../locations/locations_logic.dart';
import 'merge_logic.dart';

class MergeHomeBanners extends ConsumerStatefulWidget {
  const MergeHomeBanners({super.key});

  @override
  ConsumerState<MergeHomeBanners> createState() => _MergeHomeBannersState();
}

class _MergeHomeBannersState extends ConsumerState<MergeHomeBanners> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final pending = ref.watch(pendingMergeRequestsProvider).value ?? 0;
    final dismissed = ref.watch(mergeHintDismissedProvider).value ?? true; // 읽기 전에는 보이지 않게
    final exercises = ref.watch(allExercisesProvider).value ?? const [];
    final locations = ref.watch(locationsProvider).value ?? const [];
    final cand = (_hidden || dismissed) ? null : mergeHintCandidate(exercises, locations);
    return Column(
      children: [
        if (pending > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              key: const Key('home-merge-request-banner'),
              color: c.aiSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () async {
                  await context.push(Routes.deletionRequests);
                  if (mounted) ref.invalidate(pendingMergeRequestsProvider);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      children: [
                        Icon(Icons.auto_awesome, color: c.ai, size: 20),
                        const SizedBox(width: 10),
                        Expanded(child: Text(l.mergeBannerAi(pending), style: TextStyle(color: c.fg))),
                        Icon(Icons.chevron_right, color: c.ai),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (cand != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              key: const Key('home-merge-hint'),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                child: Row(
                  children: [
                    Expanded(child: Text(l.mergeHintText(exerciseDisplayName(context, cand)))),
                    TextButton(
                      key: const Key('home-merge-hint-go'),
                      onPressed: () => context.push(Routes.exerciseMerge(fromId: cand.id)),
                      child: Text(l.mergeHintAction),
                    ),
                    IconButton(
                      key: const Key('home-merge-hint-dismiss'),
                      tooltip: l.mergeHintDismiss,
                      icon: const Icon(Icons.close),
                      onPressed: () async {
                        setState(() => _hidden = true);
                        await dismissMergeHint();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
