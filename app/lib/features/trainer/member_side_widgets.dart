// 회원 쪽 v2.0 표시: 홈의 "새 피드백 N" 칩, 프로그램 카드의 "트레이너 배정" 라벨.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/trainer_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'trainer_providers.dart';

/// 홈 위쪽. 안 읽은 피드백이 있을 때만 보인다(열 때마다 `GET /v1/feedback/unread-count`).
/// 누르면 가장 최근에 안 읽은 피드백이 달린 세션으로 간다.
class FeedbackUnreadChip extends ConsumerWidget {
  const FeedbackUnreadChip({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final router = GoRouter.of(context);
    try {
      final list = await ref.read(trainerRepositoryProvider).myFeedback();
      final target = list.where((f) => !f.read && f.sessionId != null).firstOrNull;
      if (target != null) router.push(Routes.sessionDetail(target.sessionId!));
    } catch (_) {}
    ref.invalidate(unreadFeedbackProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(unreadFeedbackProvider).value ?? 0;
    if (n <= 0) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ActionChip(
          key: const Key('home-feedback-chip'),
          avatar: Icon(Icons.chat_bubble, size: 18, color: c.accentStrong),
          label: Text(l.feedbackNewChip(n), style: TextStyle(color: c.accentStrong, fontWeight: FontWeight.w700)),
          backgroundColor: c.accentSoft,
          onPressed: () => _open(context, ref),
        ),
      ),
    );
  }
}

/// "트레이너 배정" 작은 라벨(프로그램·진행 카드).
class AssignedBadge extends StatelessWidget {
  const AssignedBadge({super.key, required this.assignedBy});
  final UserRef assignedBy;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final name = assignedBy.displayName;
    return Tooltip(
      message: name.isEmpty ? l.assignedByTrainer : l.assignedByTrainerNamed(name),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(AppRadius.sm)),
        child: Text(
          l.assignedByTrainer,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.accentStrong),
        ),
      ),
    );
  }
}
