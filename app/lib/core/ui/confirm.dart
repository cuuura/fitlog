import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../theme.dart';

/// 되돌릴 수 없는 일을 확인하는 창. 앱의 모든 확인창은 이것만 쓴다.
///
/// [title]은 무엇을 하는지(대상 이름 포함), [body]는 하면 어떻게 되는지,
/// [action]은 확인 버튼 말. 삭제류는 [destructive]=true.
/// 확인하면 true, 취소·바깥 탭·뒤로가기면 false.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? body,
  required String action,
  bool destructive = false,
  Key? confirmKey,
  Key? cancelKey,
  Key? dialogKey,

  /// body 대신 쓰는 위젯(예: 한 번만 보여 주는 임시 비밀번호). 있으면 body를 쓰지 않는다.
  Widget? content,

  /// false면 취소 버튼 없이 확인만(안내용). 이때 바깥 탭·뒤로가기는 확인으로 치지 않는다(false를 돌려준다).
  bool showCancel = true,

  /// false면 바깥 탭으로 닫히지 않는다.
  bool barrierDismissible = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (c) {
      final l = AppLocalizations.of(c);
      void ok() => Navigator.of(c).pop(true);
      final Widget confirm;
      if (destructive) {
        final fail = AppColors.of(c).fail;
        confirm = OutlinedButton(
          key: confirmKey ?? const Key('confirm-ok'),
          style: OutlinedButton.styleFrom(foregroundColor: fail, side: BorderSide(color: fail)),
          onPressed: ok,
          child: Text(action),
        );
      } else {
        confirm = FilledButton(key: confirmKey ?? const Key('confirm-ok'), onPressed: ok, child: Text(action));
      }
      return AlertDialog(
        key: dialogKey,
        title: Text(title),
        content: content ?? (body == null ? null : Text(body)),
        actions: [
          if (showCancel)
            TextButton(key: cancelKey, onPressed: () => Navigator.of(c).pop(false), child: Text(l.commonCancel)),
          confirm,
        ],
      );
    },
  );
  return result ?? false;
}
