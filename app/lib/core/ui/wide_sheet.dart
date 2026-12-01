import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../theme.dart';

/// 넓은 화면(웹)용 큰 시트. 가운데에 큰 카드로 뜨는 입력 화면이고, 좁은 화면에서는 거의 전체를 쓴다.
/// 짧은 입력은 [showFormSheet], 예/아니오 확인은 confirmAction 을 쓰고, 표·미리보기가 있는 긴 입력에만 쓴다.
/// 안쪽은 보통 [WideSheetFrame] 이다.
Future<T?> showWideSheet<T>(BuildContext context, {required WidgetBuilder builder, double maxWidth = 1180, bool barrierDismissible = false}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: builder(c),
      ),
    ),
  );
}

/// 큰 시트의 틀: 제목 줄(닫기), 본문(스크롤), 아래 버튼 줄.
class WideSheetFrame extends StatelessWidget {
  const WideSheetFrame({super.key, required this.title, required this.body, required this.footer, this.headerExtra, this.closeKey});

  final String title;

  /// 제목 옆(예: 단계 표시).
  final Widget? headerExtra;
  final Widget body;
  final Widget footer;
  final Key? closeKey;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
          child: Row(
            children: [
              Flexible(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              if (headerExtra != null) ...[const SizedBox(width: 12), headerExtra!],
              const Spacer(),
              IconButton(key: closeKey ?? const Key('wide-sheet-close'), tooltip: l.commonCancel, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ],
          ),
        ),
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: body)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(color: c.surface2, border: Border(top: BorderSide(color: c.line))),
          child: footer,
        ),
      ],
    );
  }
}
