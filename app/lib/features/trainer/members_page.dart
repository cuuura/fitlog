// 트레이너 '회원' 탭: 회원 목록(마지막 운동·최근 7일 횟수·진행 프로그램·안 읽은 답글 배지)과 "초대" 버튼.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/trainer_dto.dart';
import '../../core/clock.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart' show ErrorRetry;
import 'invite_sheets.dart';
import 'trainer_providers.dart';

/// "오늘 / 3일 전 / 기록 없음".
String lastSessionText(AppLocalizations l, DateTime? last, DateTime now) {
  if (last == null) return l.membersNoSession;
  final a = last.toLocal();
  final n = now.toLocal();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(a.year, a.month, a.day)).inDays;
  return days <= 0 ? l.membersLastToday : l.membersLastDaysAgo(days);
}

class MembersPage extends ConsumerWidget {
  const MembersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final enabled = ref.watch(trainerEnabledProvider);
    if (!enabled) {
      return Scaffold(
        appBar: AppBar(title: Text(l.trainerNavMembers)),
        body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(l.membersDisabled, textAlign: TextAlign.center))),
      );
    }
    final async = ref.watch(membersProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.trainerNavMembers),
        actions: [
          IconButton(
            key: const Key('members-invites'),
            tooltip: l.invitesTitle,
            icon: const Icon(Icons.list_alt),
            onPressed: () => context.push(Routes.memberInvites),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('members-invite-fab'),
        onPressed: () => showCreateInvite(context, ref),
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(l.membersInvite),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(membersProvider)),
        data: (list) => RefreshIndicator(
          onRefresh: () => ref.refresh(membersProvider.future),
          child: list.isEmpty
              ? ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(l.membersEmpty, key: const Key('members-empty'), textAlign: TextAlign.center),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [for (final m in list) MemberCard(summary: m)],
                ),
        ),
      ),
    );
  }
}

class MemberCard extends ConsumerWidget {
  const MemberCard({super.key, required this.summary});
  final MemberSummary summary;

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: summary.label ?? '');
    final repo = ref.read(trainerRepositoryProvider);
    final saved = await showFormSheet<bool>(
      context,
      builder: (_) => FormSheet<bool>(
        title: l.membersRename,
        submitLabel: l.commonSave,
        onSubmit: () async {
          await repo.setMemberLabel(summary.member.id, ctrl.text.trim().isEmpty ? null : ctrl.text.trim());
          return true;
        },
        children: [
          TextField(
            key: const Key('member-label-input'),
            controller: ctrl,
            autofocus: true,
            maxLength: 40,
            decoration: InputDecoration(labelText: l.membersLabelField, hintText: summary.member.label, border: const OutlineInputBorder()),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == true) ref.invalidate(membersProvider);
  }

  Future<void> _end(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: l.membersEndTitle(summary.title),
      body: l.membersEndBody,
      action: l.myTrainersEnd,
      destructive: true,
      confirmKey: const Key('member-end-confirm'),
    );
    if (!ok) return;
    try {
      await repo.endMember(summary.member.id);
      ref.invalidate(membersProvider);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsActionFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final now = ref.watch(clockProvider)();
    return Card(
      key: Key('member-${summary.member.id}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => context.push(Routes.memberDetail(summary.member.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(summary.title, style: text.titleMedium)),
                        if (summary.unreadFeedback > 0) ...[
                          const SizedBox(width: 8),
                          Badge(
                            key: Key('member-unread-${summary.member.id}'),
                            label: Text('${summary.unreadFeedback}'),
                            backgroundColor: c.accent,
                          ),
                        ],
                      ],
                    ),
                    if (summary.label != null && summary.label!.trim().isNotEmpty)
                      Text(summary.member.label, style: TextStyle(fontSize: 12, color: c.fg2)),
                    const SizedBox(height: 4),
                    Text(
                      '${l.membersLastSession(lastSessionText(l, summary.lastSessionAt, now))} · ${l.membersSessions7d(summary.sessionsLast7d)}',
                      style: text.bodySmall?.copyWith(color: c.fg2),
                    ),
                    if (summary.activePrograms.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final p in summary.activePrograms)
                            Chip(
                              label: Text(p.name, style: const TextStyle(fontSize: 12)),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                        ],
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(l.membersNoProgram, style: text.bodySmall?.copyWith(color: c.fg2)),
                      ),
                  ],
                ),
              ),
              RowMenu<String>(
                items: [
                  RowMenuItem(value: 'rename', label: l.membersRename, key: Key('member-rename-${summary.member.id}')),
                  RowMenuItem(value: 'end', label: l.myTrainersEnd, destructive: true, key: Key('member-end-${summary.member.id}')),
                ],
                onSelected: (v) => v == 'rename' ? _rename(context, ref) : _end(context, ref),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
