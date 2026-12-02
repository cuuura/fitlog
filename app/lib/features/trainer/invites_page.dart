// 내가 만든 초대 목록. 쓸 수 있는 초대는 코드 보기·복사·취소.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/trainer_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart' show ErrorRetry;
import 'invite_sheets.dart';
import 'trainer_providers.dart';

String inviteStateLabel(AppLocalizations l, InviteState s) => switch (s) {
  InviteState.ACTIVE => l.inviteStateActive,
  InviteState.USED_UP => l.inviteStateUsedUp,
  InviteState.EXPIRED => l.inviteStateExpired,
  InviteState.REVOKED => l.inviteStateRevoked,
  InviteState.UNKNOWN => '',
};

class InvitesPage extends ConsumerWidget {
  const InvitesPage({super.key});

  Future<void> _revoke(BuildContext context, WidgetRef ref, Invite i) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: l.inviteRevokeTitle,
      body: l.inviteRevokeBody,
      action: l.inviteRevoke,
      destructive: true,
      confirmKey: const Key('invite-revoke-confirm'),
    );
    if (!ok) return;
    try {
      await repo.revokeInvite(i.id);
      ref.invalidate(invitesProvider);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsActionFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(invitesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.invitesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('invites-create'),
        onPressed: () => showCreateInvite(context, ref),
        icon: const Icon(Icons.add),
        label: Text(l.membersInvite),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(invitesProvider)),
        data: (list) => list.isEmpty
            ? Center(child: Text(l.invitesEmpty, key: const Key('invites-empty')))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  for (final i in list)
                    Card(
                      key: Key('invite-${i.id}'),
                      child: ListTile(
                        onTap: i.revocable
                            ? () => showFormSheet<void>(context, builder: (_) => InviteCodeView(invite: i))
                            : null,
                        title: Text(prettyInviteCode(i.code), style: AppNum.style(context, 22)),
                        subtitle: Text(
                          [
                            if (i.note != null && i.note!.isNotEmpty) i.note!,
                            l.inviteUsage(i.usedCount, i.maxUses),
                            if (i.expiresAt != null) l.inviteExpires(DateFormat('M/d').format(i.expiresAt!.toLocal())),
                          ].join(' · '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              inviteStateLabel(l, i.state),
                              key: Key('invite-state-${i.id}'),
                              style: TextStyle(color: i.revocable ? c.accentStrong : c.fg2, fontWeight: FontWeight.w600),
                            ),
                            if (i.revocable)
                              RowMenu<String>(
                                items: [RowMenuItem(value: 'revoke', label: l.inviteRevoke, destructive: true, key: Key('invite-revoke-${i.id}'))],
                                onSelected: (_) => _revoke(context, ref, i),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
