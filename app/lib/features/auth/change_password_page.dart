import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../l10n/gen/app_localizations.dart';
import '../me/password_change_fields.dart';

/// 임시 비밀번호로 로그인한 직후 새 비밀번호를 정하는 화면. 라우터가 이 화면에 가둔다(로그아웃만 가능).
class ChangePasswordPage extends ConsumerStatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  PasswordChangeErrors _errors = const PasswordChangeErrors();
  String? _failure;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l = AppLocalizations.of(context);
    final errs = validatePasswordChange(l, _current.text, _next.text, _confirm.text);
    setState(() {
      _errors = errs;
      _failure = null;
    });
    if (errs.any) return;
    setState(() => _busy = true);
    try {
      // 성공하면 내 정보를 다시 읽어 상태가 바뀌고, 라우터가 일반 화면으로 보낸다.
      await ref.read(authControllerProvider.notifier).changePassword(_current.text, _next.text);
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        final msg = passwordChangeErrorText(l, e);
        if (msg == l.accountPasswordWrong) {
          _errors = PasswordChangeErrors(current: msg);
        } else {
          _failure = msg;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.forcePwTitle),
          automaticallyImplyLeading: false,
          actions: [
            TextButton(
              key: const Key('forcePwSignOut'),
              onPressed: _busy ? null : () => ref.read(authControllerProvider.notifier).signOut(),
              child: Text(l.forcePwSignOut),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l.forcePwBody, key: const Key('forcePwBody'), style: t.textTheme.bodyLarge),
                    const SizedBox(height: 24),
                    PasswordChangeFields(
                      current: _current,
                      next: _next,
                      confirm: _confirm,
                      errors: _errors,
                      enabled: !_busy,
                      currentLabel: l.forcePwCurrentLabel,
                      onSubmitted: _submit,
                    ),
                    if (_failure != null) ...[
                      const SizedBox(height: 12),
                      Text(_failure!, key: const Key('forcePwError'), style: TextStyle(color: t.colorScheme.error)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('forcePwSubmit'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(l.forcePwSubmit),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
