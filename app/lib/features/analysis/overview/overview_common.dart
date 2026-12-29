// 분석 첫 화면 카드들이 함께 쓰는 조각: 카드 틀, 끝 한 줄, 빗금(예상·계획) 막대, 범례.
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart';

/// 제목 + 작은 설명 + '자세히' + 본문 + 끝 한 줄.
class OvCard extends StatelessWidget {
  const OvCard({
    super.key,
    required this.title,
    this.small,
    this.detailPath,
    this.detailKey,
    required this.child,
    this.say,
    this.fill = false,
    this.grow = false,
  });
  final String title;
  final String? small;

  /// '자세히'가 여는 화면. null 이면 링크 없음.
  final String? detailPath;
  final Key? detailKey;
  final Widget child;

  /// (굵은 앞말, 뒷말).
  final (String, String)? say;

  /// 옆 칸과 높이를 맞출 때: 남는 자리를 본문 아래에 둔다.
  final bool fill;

  /// 늘어날 때 본문이 남는 높이를 가져간다(그래프가 커진다).
  final bool grow;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    // 높이가 정해져 있을 때(옆 칸에 맞춰 늘릴 때)만 끝 줄을 아래에 붙인다.
    return LayoutBuilder(
      builder: (context, box) {
        final stretch = fill && box.hasBoundedHeight;
        final body = _body(context, l, c, stretch);
        return AnCard(
          padding: MediaQuery.sizeOf(context).width < 600 ? 14 : 18,
          child: stretch ? Expanded(child: body) : body,
        );
      },
    );
  }

  Widget _body(BuildContext context, AppLocalizations l, AppColors c, bool stretch) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
    children: [
      // 좁으면 설명과 '자세히'가 제목 아래로 내려간다.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              if (small != null) Text(small!, style: TextStyle(fontSize: 12.5, color: c.fg2)),
              if (detailPath != null)
                TextButton(
                  key: detailKey,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(48, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => context.go(detailPath!),
                  child: Text(l.ovMore, style: TextStyle(fontSize: 13, color: c.accentStrong)),
                ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (stretch && grow) Expanded(child: child) else child,
      if (stretch && !grow) const Spacer(),
      if (say != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${say!.$1} ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: say!.$2),
              ],
            ),
            style: const TextStyle(fontSize: 14, height: 1.55),
          ),
        ),
      ],
    ],
  );
}

/// 빗금 채움: 예상·계획. 실제 기록은 민 채움.
class HatchPainter extends CustomPainter {
  const HatchPainter(this.color, {this.radius = 3});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.6;
    canvas.save();
    canvas.clipRRect(rect);
    for (var x = -size.height; x < size.width; x += 5) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
    }
    canvas.restore();
    canvas.drawRRect(
      rect.deflate(0.5),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(HatchPainter old) => old.color != color || old.radius != radius;
}

class Hatched extends StatelessWidget {
  const Hatched({super.key, this.width, this.height});
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: HatchPainter(AppColors.of(context).accent)),
  );
}

/// '실제 기록'(민 채움) / '예상·계획'(빗금).
class OvLegend extends StatelessWidget {
  const OvLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    Widget item(Widget swatch, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swatch,
        const SizedBox(width: 6),
        Flexible(
          child: Text(text, style: TextStyle(fontSize: 13, color: c.fg2)),
        ),
      ],
    );
    return Wrap(
      key: const Key('overview-legend'),
      spacing: 16,
      runSpacing: 4,
      children: [
        item(
          Container(
            width: 22,
            height: 10,
            decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(3)),
          ),
          l.ovLegendActual,
        ),
        item(const Hatched(width: 22, height: 10), l.ovLegendForecast),
      ],
    );
  }
}

/// 누르거나(터치) 올리면(마우스) 값이 보이는 영역.
class OvTip extends StatelessWidget {
  const OvTip({super.key, required this.message, required this.child});
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Tooltip(message: message, triggerMode: TooltipTriggerMode.tap, preferBelow: false, child: child);
}
