import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../l10n/gen/app_localizations.dart';
import '../auth/login_page.dart' show isValidPassword;

/// 비밀번호 변경 입력 칸 세 개(현재·새·새 확인). 내 계정 시트와 강제 변경 화면이 같이 쓴다.
class PasswordChangeFields extends StatefulWidget {
  const PasswordChangeFields({
    super.key,
    required this.current,
    required this.next,
    required this.confirm,
    this.errors = const PasswordChangeErrors(),
    this.enabled = true,
    this.currentLabel,
    this.onSubmitted,
  });

  final TextEditingController current, next, confirm;
  final PasswordChangeErrors errors;
  final bool enabled;

  /// 기본 "현재 비밀번호". 강제 변경 화면은 "임시 비밀번호"처럼 바꿀 수 있다.
  final String? currentLabel;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordChangeFields> createState() => _PasswordChangeFieldsState();
}

class _PasswordChangeFieldsState extends State<PasswordChangeFields> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final toggle = IconButton(
      key: const Key('pcToggle'),
      tooltip: _obscure ? l.authPasswordShow : l.authPasswordHide,
      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
      onPressed: () => setState(() => _obscure = !_obscure),
    );
    Widget field(Key key, TextEditingController c, String label, String? err,
        {Widget? suffix, TextInputAction action = TextInputAction.next, VoidCallback? onDone}) {
      return TextField(
        key: key,
        controller: c,
        enabled: widget.enabled,
        obscureText: _obscure,
        keyboardType: TextInputType.visiblePassword,
        textInputAction: action,
        autocorrect: false,
        enableSuggestions: false,
        onSubmitted: onDone == null ? null : (_) => onDone(),
        decoration: InputDecoration(labelText: label, errorText: err, errorMaxLines: 2, suffixIcon: suffix),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field(const Key('pcCurrent'), widget.current, widget.currentLabel ?? l.accountCurrentPassword, widget.errors.current,
            suffix: toggle),
        const SizedBox(height: 12),
        field(const Key('pcNew'), widget.next, l.accountNewPassword, widget.errors.next),
        const SizedBox(height: 12),
        field(const Key('pcConfirm'), widget.confirm, l.accountNewPasswordConfirm, widget.errors.confirm,
            action: TextInputAction.done, onDone: widget.onSubmitted),
      ],
    );
  }
}

class PasswordChangeErrors {
  const PasswordChangeErrors({this.current, this.next, this.confirm});
  final String? current, next, confirm;
  bool get any => current != null || next != null || confirm != null;
}

/// 서버에 보내기 전 검사. 문제가 없으면 [PasswordChangeErrors.any]가 false.
PasswordChangeErrors validatePasswordChange(AppLocalizations l, String current, String next, String confirm) {
  return PasswordChangeErrors(
    current: current.isEmpty ? l.accountPasswordWrong : null,
    next: !isValidPassword(next)
        ? l.authPasswordErrPassword
        : (next == current ? l.accountPasswordSame : null),
    confirm: next != confirm ? l.authPasswordErrMismatch : null,
  );
}

/// 비밀번호 변경 실패를 문구로. 현재 비밀번호 틀림은 400 field currentPassword(401이 아니라 로그아웃되지 않는다).
String passwordChangeErrorText(AppLocalizations l, Object e) {
  if (e is ApiException && e.statusCode == 400) {
    if (e.field == 'currentPassword') {
      return e.message.toLowerCase().contains('no password') ? l.accountPasswordGoogle : l.accountPasswordWrong;
    }
    if (e.field == 'newPassword') return l.accountPasswordSame;
  }
  return l.accountSaveFailed;
}
