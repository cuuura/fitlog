import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/routes.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'password_change_fields.dart';

/// 설정 → 내 계정. 아이디(또는 Google 이메일), 이름 변경, 비밀번호 변경(비밀번호 계정만), 관리자면 계정 관리.
class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    ref.watch(authControllerProvider);
    final me = ref.read(authControllerProvider.notifier).me;
    return Scaffold(
      appBar: AppBar(title: Text(l.accountTitle)),
      body: me == null
          ? const SizedBox.shrink()
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  children: [
                    ListTile(
                      key: const Key('accountId'),
                      title: Text(me.isPasswordAccount ? l.accountLoginId : l.accountGoogleEmail),
                      subtitle: Text(me.username ?? me.email),
                    ),
                    ListTile(
                      key: const Key('accountNameTile'),
                      title: Text(l.accountName),
                      subtitle: Text(me.displayName ?? l.accountNameNone),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _editName(context, ref, me),
                    ),
                    if (me.isPasswordAccount)
                      ListTile(
                        key: const Key('accountPasswordTile'),
                        title: Text(l.accountChangePassword),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _changePassword(context, ref),
                      ),
                    if (me.isAdmin)
                      ListTile(
                        key: const Key('accountAdminTile'),
                        title: Text(l.accountAdmin),
                        subtitle: Text(l.accountAdminDesc),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(Routes.admin),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _editName(BuildContext context, WidgetRef ref, Me me) async {
    final ok = await showFormSheet<bool>(context, builder: (_) => _NameSheet(initial: me.displayName ?? ''));
    if (ok == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).accountNameChanged)));
    }
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final ok = await showFormSheet<bool>(context, builder: (_) => const _PasswordSheet());
    if (ok == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).accountPasswordChanged)));
    }
  }
}

class _NameSheet extends ConsumerStatefulWidget {
  const _NameSheet({required this.initial});
  final String initial;

  @override
  ConsumerState<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends ConsumerState<_NameSheet> {
  late final _name = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<bool>(
      title: l.accountChangeName,
      submitLabel: l.commonSave,
      failureMessage: (e) => l.accountSaveFailed,
      children: [
        TextField(
          key: const Key('accountNameField'),
          controller: _name,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(labelText: l.accountName, errorText: _error),
        ),
      ],
      onSubmit: () async {
        final v = _name.text.trim();
        if (v.isEmpty || v.length > 40) {
          setState(() => _error = l.accountNameErr);
          return null;
        }
        setState(() => _error = null);
        await ref.read(authControllerProvider.notifier).updateDisplayName(v);
        return true;
      },
    );
  }
}

class _PasswordSheet extends ConsumerStatefulWidget {
  const _PasswordSheet();

  @override
  ConsumerState<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends ConsumerState<_PasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  PasswordChangeErrors _errors = const PasswordChangeErrors();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<bool>(
      title: l.accountChangePassword,
      submitLabel: l.commonSave,
      failureMessage: (e) => passwordChangeErrorText(l, e),
      children: [
        PasswordChangeFields(current: _current, next: _next, confirm: _confirm, errors: _errors),
      ],
      onSubmit: () async {
        final errs = validatePasswordChange(l, _current.text, _next.text, _confirm.text);
        setState(() => _errors = errs);
        if (errs.any) return null;
        // 현재 비밀번호가 틀리면 ApiException(400 currentPassword)이 올라와 시트가 오류 문구를 보여 준다.
        await ref.read(authControllerProvider.notifier).changePassword(_current.text, _next.text);
        return true;
      },
    );
  }
}
