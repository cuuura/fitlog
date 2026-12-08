// 넓은 웹(PC) 입력 화면 틀. 모바일의 "가운데 좁은 한 열 + 하단 꽉 찬 버튼" 대신
// 제목 줄 오른쪽에 주 버튼을 두고, 본문은 왼쪽 넓은 칸 + 오른쪽 옆 칸(요약·미리보기)으로 나눈다.
// 좁은 화면(useWideWeb false)에서는 쓰지 않는다. 각 화면이 기존 Scaffold 를 그대로 쓴다.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

class WebFormFrame extends StatelessWidget {
  const WebFormFrame({
    super.key,
    required this.title,
    required this.main,
    this.subtitle,
    this.side,
    this.actions = const [],
    this.error,
    this.sideWidth = 340,
    this.mainScrolls = true,
    this.onSubmit,
  });

  final String title;
  final String? subtitle;

  /// 왼쪽 넓은 칸. [mainScrolls]가 false면 스스로 스크롤하는 위젯(ListView 등)이어야 한다.
  final Widget main;

  /// 오른쪽 옆 칸. 따로 스크롤된다. null이면 본문이 전체 폭을 쓴다.
  final Widget? side;

  /// 제목 줄 오른쪽 버튼들. 주 버튼(FilledButton)은 맨 끝에 둔다.
  final List<Widget> actions;

  /// 제목 줄 아래 빨간 줄(저장 실패 등).
  final String? error;
  final double sideWidth;
  final bool mainScrolls;

  /// Ctrl/⌘+S 로 부를 동작(보통 저장). null이면 단축키 없음.
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final canPop = Navigator.of(context).canPop();
    final header = Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (canPop) ...[
            IconButton(
              key: const Key('web-form-back'),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: TextStyle(color: c.fg2)),
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
        ],
      ),
    );
    final mainPane = mainScrolls ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: 32), child: main) : main;
    Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(error!, key: const Key('web-form-error'), style: TextStyle(color: c.fail)),
          ),
        Expanded(
          child: side == null
              ? mainPane
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: mainPane),
                    const SizedBox(width: 24),
                    SizedBox(
                      width: sideWidth,
                      child: SingleChildScrollView(key: const Key('web-form-side'), padding: const EdgeInsets.only(bottom: 32), child: side),
                    ),
                  ],
                ),
        ),
      ],
    );
    if (onSubmit != null) {
      body = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): onSubmit!,
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): onSubmit!,
        },
        child: body,
      );
    }
    return Scaffold(key: const Key('web-form-frame'), body: body);
  }
}

/// 옆 칸에 쓰는 묶음 상자(제목 + 내용).
class WebSidePanel extends StatelessWidget {
  const WebSidePanel({super.key, this.title, required this.child});
  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title!, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }
}
