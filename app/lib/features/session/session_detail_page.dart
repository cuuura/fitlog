import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/row_menu.dart';
import '../../core/api/trainer_dto.dart' show TrainerFeedbackTarget;
import '../trainer/feedback_widgets.dart';
import '../trainer/trainer_providers.dart' show memberSessionProvider;
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../scheduled/save_as_scheduled.dart';
import '../history/session_location_label.dart';
import '../source_badge/source_badge.dart';
import 'session_controller.dart';
import 'session_format.dart';

/// 끝난 세션 읽기 전용 보기. v0.1은 수정 없이 삭제만 된다.
/// 세션 삭제 확인과 삭제. 세션 상세와 기록 탭이 같이 쓴다. 지웠으면 true.
Future<bool> confirmDeleteSession(
  BuildContext context,
  WidgetRef ref, {
  required String sessionId,
  required DateTime startedAt,
  required String tz,
  Key? confirmKey,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = ref.read(sessionControllerProvider);
  final ok = await confirmAction(
    context,
    title: l.sessionDeleteTitle(formatDate(sessionLocalTime(startedAt, tz))),
    body: l.sessionDeleteBody,
    action: l.commonDelete,
    destructive: true,
    confirmKey: confirmKey,
  );
  if (!ok) return false;
  try {
    await ctrl.deleteSession(sessionId);
    return true;
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(l.historyEditSaveFailed)));
    return false;
  }
}

class SessionDetailPage extends ConsumerWidget {
  const SessionDetailPage({super.key, required this.sessionId, this.memberId});
  final String sessionId;

  /// v2.0: 트레이너가 회원의 세션을 볼 때(읽기 전용). 편집·삭제·비교 메뉴를 숨기고 서버의 회원 경로로 읽는다.
  final String? memberId;

  bool get readOnly => memberId != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final AsyncValue<Session?> async = readOnly
        ? ref.watch(memberSessionProvider((memberId: memberId!, sessionId: sessionId)))
        : ref.watch(sessionByIdProvider(sessionId));
    // 내 세션이면 트레이너 피드백(답글 가능), 회원 세션이면 트레이너로서 피드백을 단다.
    final fkey = FeedbackKey(memberId: memberId, sessionId: sessionId);
    final exercises = ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final s = async.value;

    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l.sessionDetailTitle)),
        body: Center(child: async.isLoading ? const CircularProgressIndicator() : Text(l.sessionNotFound)),
      );
    }
    final local = sessionLocalTime(s.startedAt, s.tz);
    return Scaffold(
      appBar: AppBar(
        title: Text(formatDate(local)),
        actions: readOnly ? const [] : [
          IconButton(
            key: const Key('detail-compare'),
            tooltip: l.progressCompareButton,
            icon: const Icon(Icons.compare_arrows),
            onPressed: () => context.push(Routes.sessionComparison(s.id)),
          ),
          RowMenu<String>(
            items: [
              RowMenuItem(value: 'edit', label: l.commonEdit, key: const Key('detail-edit')),
              RowMenuItem(value: 'sched', label: l.schedSaveAs, key: const Key('detail-save-sched')),
              RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: const Key('detail-delete')),
            ],
            onSelected: (v) async {
              if (v == 'edit') {
                context.push(Routes.sessionEdit(s.id));
                return;
              }
              if (v == 'sched') {
                await saveSessionAsScheduled(context, ref, s, defaultTitle: s.planDayKey);
                return;
              }
              final ok = await confirmDeleteSession(
                context,
                ref,
                sessionId: s.id,
                startedAt: s.startedAt,
                tz: s.tz,
                confirmKey: const Key('detail-delete-confirm'),
              );
              if (ok && context.mounted) context.pop();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${formatClock(local)}'
            '${s.endedAt == null ? '' : ' - ${formatClock(sessionLocalTime(s.endedAt!, s.tz))}'}'
            ' · ${l.sessionVolume(formatVolume(sessionVolumeKg(s), WeightUnit.KG))}',
            key: const Key('detail-header'),
            style: TextStyle(color: AppColors.of(context).fg2),
          ),
          SessionLocationLine(
            locationId: s.locationId,
            serverName: s.locationName,
            serverDeleted: s.locationDeleted,
            fontSize: 13,
          ),
          if (s.source != null && s.source != SessionSource.APP)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SourceBadge(
                  key: const Key('detail-source-badge'),
                  source: s.source,
                  importBatchId: s.importBatchId,
                ),
              ),
            ),
          if (s.note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(s.note!)),
          FeedbackSlot(
            fkey: fkey,
            type: TrainerFeedbackTarget.SESSION,
            targetId: s.id,
            alwaysOpen: true,
            builder: (_, _) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 12),
          for (final se in s.exercises)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FeedbackSlot(
                      fkey: fkey,
                      type: TrainerFeedbackTarget.SESSION_EXERCISE,
                      targetId: se.id,
                      builder: (_, button) {
                        final ex = exercises[se.exerciseId];
                        return Row(
                          children: [
                            Expanded(
                              child: Text(
                                ex == null ? '…' : '${exerciseDisplayName(context, ex)} · ${typeLabel(l, ex.type)}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            ?button,
                          ],
                        );
                      },
                    ),
                    if (se.machineName != null)
                      Text(
                        l.machChipLabel(se.machineName!),
                        key: Key('detail-machine-${se.id}'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (se.note != null) Text(se.note!, style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 4),
                    if (se.sets.isEmpty) Text(l.sessionNoSets),
                    for (var i = 0; i < se.sets.length; i++)
                      FeedbackSlot(
                        fkey: fkey,
                        type: TrainerFeedbackTarget.SET,
                        targetId: se.sets[i].id,
                        builder: (_, button) => _line(
                          context,
                          l,
                          se.sets[i],
                          i,
                          exercises[se.exerciseId]?.type ?? ExerciseType.BARBELL,
                          ref.watch(exerciseUnitProvider(se.exerciseId)),
                          button,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, AppLocalizations l, WorkoutSet w, int i, ExerciseType type, WeightUnit unit, [Widget? feedbackButton]) {
    final c = AppColors.of(context);
    final extra = [
      if (type == ExerciseType.DUMBBELL) l.sessionPerSide,
      if (w.rpe != null) '${l.sessionRpe} ${w.rpe}',
      if (w.rir != null) '${l.sessionRir} ${w.rir}',
      if (w.note != null) w.note!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '${w.isWarmup ? l.sessionWarmupShort : i + 1}',
              style: AppNum.table(context, color: c.fg2),
            ),
          ),
          Text(formatSetBrief(w, type, unit), style: AppNum.style(context, 20)),
          if (extra.isNotEmpty) Text(extra, style: TextStyle(fontSize: 12, color: c.fg2)),
          ?feedbackButton,
        ],
      ),
    );
  }
}
