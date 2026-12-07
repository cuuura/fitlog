// 타이머 앱 스타일 원형 카운트다운 링. [fraction]은 남은 비율(1.0 = 가득, 0 = 끝)이고 시계 방향으로 줄어든다.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class RestRing extends StatelessWidget {
  const RestRing({
    super.key,
    required this.fraction,
    required this.size,
    required this.color,
    required this.trackColor,
    this.strokeWidth = 8,
    this.child,
  });

  final double fraction;
  final double size;
  final double strokeWidth;
  final Color color;
  final Color trackColor;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(fraction.clamp(0.0, 1.0), color, trackColor, strokeWidth),
        child: child == null
            ? null
            : Center(
                child: Padding(
                  padding: EdgeInsets.all(strokeWidth + 4),
                  child: FittedBox(fit: BoxFit.scaleDown, child: child),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.fraction, this.color, this.track, this.stroke);
  final double fraction;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, base..color = track);
    if (fraction > 0) {
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, base..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.fraction != fraction || o.color != color || o.track != track || o.stroke != stroke;
}
