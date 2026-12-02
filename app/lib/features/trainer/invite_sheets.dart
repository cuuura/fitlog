// 트레이너의 초대 코드: 만들기 시트(메모·사용 횟수·기간) → 큰 코드 표시(복사·공유).
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/trainer_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'trainer_providers.dart';

/// 코드 8자를 "ABCD-EFGH" 로 보기 좋게. 8자가 아니면 그대로.
String prettyInviteCode(String code) => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

/// 만들기 시트를 열고, 만들어지면 코드 표시 시트까지 이어서 연다.
Future<void> showCreateInvite(BuildContext context, WidgetRef ref) async {
  final invite = await showFormSheet<Invite>(context, builder: (_) => const CreateInviteSheet());
  ref.invalidate(invitesProvider);
  if (invite == null || !context.mounted) return;
  await showFormSheet<void>(context, builder: (_) => InviteCodeView(invite: invite));
}

class CreateInviteSheet extends ConsumerStatefulWidget {
  const CreateInviteSheet({super.key});

  @override
  ConsumerState<CreateInviteSheet> createState() => _CreateInviteSheetState();
}

class _CreateInviteSheetState extends ConsumerState<CreateInviteSheet> {
  final _note = TextEditingController();
  final _uses = TextEditingController(text: '1');
  final _days = TextEditingController(text: '7');
  String? _usesError;
  String? _daysError;

  @override
  void dispose() {
    _note.dispose();
    _uses.dispose();
    _days.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    return FormSheet<Invite>(
      title: l.inviteCreateTitle,
      submitLabel: l.inviteCreate,
      submitKey: const Key('invite-create-submit'),
      onSubmit: () async {
        final uses = int.tryParse(_uses.text.trim());
        final days = int.tryParse(_days.text.trim());
        setState(() {
          _usesError = (uses == null || uses < 1 || uses > 100) ? l.inviteUsesRange : null;
          _daysError = (days == null || days < 1 || days > 30) ? l.inviteDaysRange : null;
        });
        if (_usesError != null || _daysError != null) return null;
        return repo.createInvite(note: _note.text, maxUses: uses!, expiresInDays: days!);
      },
      children: [
        TextField(
          key: const Key('invite-note'),
          controller: _note,
          maxLength: 60,
          decoration: InputDecoration(labelText: l.inviteNote, hintText: l.inviteNoteHint, border: const OutlineInputBorder()),
        ),
        TextField(
          key: const Key('invite-max-uses'),
          controller: _uses,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: l.inviteMaxUses, errorText: _usesError, border: const OutlineInputBorder()),
        ),
        TextField(
          key: const Key('invite-days'),
          controller: _days,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: l.inviteDays, errorText: _daysError, border: const OutlineInputBorder()),
        ),
      ],
    );
  }
}

/// 만든 코드를 크게 보여 주고 복사·공유한다.
class InviteCodeView extends StatelessWidget {
  const InviteCodeView({super.key, required this.invite});
  final Invite invite;

  Future<void> _copy(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: invite.code));
    messenger.showSnackBar(SnackBar(content: Text(l.inviteCopied)));
  }

  Future<void> _share(BuildContext context) async {
    final l = AppLocalizations.of(context);
    try {
      await SharePlus.instance.share(ShareParams(text: l.inviteShareText(prettyInviteCode(invite.code))));
    } catch (_) {
      if (context.mounted) await _copy(context); // 공유를 못 하는 환경이면 복사로
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.inviteCodeReady, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: SelectableText(
              prettyInviteCode(invite.code),
              key: const Key('invite-code-big'),
              textAlign: TextAlign.center,
              style: AppNum.style(context, 40, weight: FontWeight.w700, color: c.accentStrong),
            ),
          ),
          const SizedBox(height: 8),
          Text(l.inviteCodeHelp, style: TextStyle(color: c.fg2, fontSize: 13)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('invite-copy'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => _copy(context),
                  icon: const Icon(Icons.copy),
                  label: Text(l.inviteCopy),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('invite-share'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => _share(context),
                  icon: const Icon(Icons.share),
                  label: Text(l.inviteShare),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
