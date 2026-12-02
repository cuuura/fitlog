// 설정 → 내 트레이너. 연결 목록(신체 수치 공유 스위치·연결 끊기)과 "초대 코드 입력".
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/trainer_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart' show ErrorRetry;
import 'trainer_providers.dart';

/// 입력한 초대 코드에서 대소문자·공백·하이픈을 무시하고 서버로 보낼 형태(대문자)로 만든다.
String normalizeInviteCode(String raw) => raw.replaceAll(RegExp(r'[\s\-–—]'), '').toUpperCase();

/// 초대 수락 실패 코드를 한국어 문구로.
String inviteErrorMessage(AppLocalizations l, Object e) {
  if (e is ApiException) {
    if (e.isNetwork) return l.inviteErrNetwork;
    if (e.isRateLimited) return l.inviteErrRateLimited;
    switch (e.code) {
      case 'INVITE_INVALID':
        return l.inviteErrInvalid;
      case 'INVITE_SELF':
        return l.inviteErrSelf;
      case 'ALREADY_LINKED':
        return l.inviteErrAlreadyLinked;
    }
  }
  return l.commonError;
}

class MyTrainersPage extends ConsumerWidget {
  const MyTrainersPage({super.key});

  Future<void> _enter(BuildContext context, WidgetRef ref) async {
    final linked = await showFormSheet<MyTrainer>(context, builder: (_) => const InviteCodeSheet());
    if (linked != null) ref.invalidate(myTrainersProvider);
  }

  Future<void> _end(BuildContext context, WidgetRef ref, MyTrainer t) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: l.myTrainersEndTitle(t.trainer.displayName),
      body: l.myTrainersEndBody,
      action: l.myTrainersEnd,
      destructive: true,
      confirmKey: const Key('trainer-end-confirm'),
    );
    if (!ok) return;
    try {
      await repo.endMyTrainer(t.linkId);
      ref.invalidate(myTrainersProvider);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsActionFailed)));
    }
  }

  Future<void> _share(BuildContext context, WidgetRef ref, MyTrainer t, bool v) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(trainerRepositoryProvider).setShareBody(t.linkId, v);
      ref.invalidate(myTrainersProvider);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(myTrainersProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.myTrainersTitle)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(myTrainersProvider)),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(l.myTrainersEmpty, key: const Key('my-trainers-empty'), textAlign: TextAlign.center),
              ),
            for (final t in list)
              Card(
                key: Key('my-trainer-${t.linkId}'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.trainer.displayName, style: Theme.of(context).textTheme.titleMedium),
                                if (t.since != null)
                                  Text(
                                    l.myTrainersSince(DateFormat('yyyy-MM-dd').format(t.since!.toLocal())),
                                    style: TextStyle(fontSize: 12, color: c.fg2),
                                  ),
                              ],
                            ),
                          ),
                          RowMenu<String>(
                            items: [
                              RowMenuItem(value: 'end', label: l.myTrainersEnd, destructive: true, key: Key('trainer-end-${t.linkId}')),
                            ],
                            onSelected: (_) => _end(context, ref, t),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        key: Key('trainer-share-${t.linkId}'),
                        contentPadding: const EdgeInsets.only(right: 12),
                        title: Text(l.myTrainersShareBody),
                        subtitle: Text(l.myTrainersShareBodyDesc),
                        value: t.shareBody,
                        onChanged: (v) => _share(context, ref, t, v),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('invite-code-enter'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => _enter(context, ref),
              icon: const Icon(Icons.vpn_key_outlined),
              label: Text(l.inviteEnterCode),
            ),
          ],
        ),
      ),
    );
  }
}

/// "초대 코드 입력" 시트: 코드 → 미리보기 → 연결. 연결되면 [MyTrainer] 로 닫힌다.
class InviteCodeSheet extends ConsumerStatefulWidget {
  const InviteCodeSheet({super.key});

  @override
  ConsumerState<InviteCodeSheet> createState() => _InviteCodeSheetState();
}

class _InviteCodeSheetState extends ConsumerState<InviteCodeSheet> {
  final _ctrl = TextEditingController();
  InvitePreview? _preview;
  bool _shareBody = true;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final repo = ref.read(trainerRepositoryProvider);
    final preview = _preview;
    if (preview == null) {
      return FormSheet<MyTrainer>(
        title: l.inviteEnterCode,
        submitLabel: l.inviteCheck,
        submitKey: const Key('invite-check'),
        failureMessage: (e) => inviteErrorMessage(l, e),
        onSubmit: () async {
          final code = normalizeInviteCode(_ctrl.text);
          if (code.isEmpty) return null;
          final p = await repo.previewInvite(code);
          if (mounted) setState(() => _preview = p);
          return null; // 시트를 닫지 않고 다음 단계로
        },
        children: [
          TextField(
            key: const Key('invite-code-input'),
            controller: _ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: InputDecoration(labelText: l.inviteCodeLabel, hintText: 'ABCD-EFGH', border: const OutlineInputBorder()),
          ),
        ],
      );
    }
    return FormSheet<MyTrainer>(
      title: l.inviteConfirmTitle,
      submitLabel: l.inviteConnect,
      submitKey: const Key('invite-accept'),
      failureMessage: (e) => inviteErrorMessage(l, e),
      onSubmit: () => repo.acceptInvite(preview.code, shareBody: _shareBody),
      children: [
        Text(l.invitePreviewBody(preview.trainer.displayName), key: const Key('invite-preview')),
        SwitchListTile(
          key: const Key('invite-share-body'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.myTrainersShareBody),
          subtitle: Text(l.myTrainersShareBodyDesc),
          value: _shareBody,
          onChanged: (v) => setState(() => _shareBody = v),
        ),
      ],
    );
  }
}
