// 몸 지도(앞·뒤): 부위별 피로 점수로 둥근 도형에 색을 칠한다(목업 a7).
// 색: ≥65 경고, ≥45 주의(호박), ≥25 낮음(초록), 그 아래·기록 없음은 회복됨(중립).
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

Color fatigueColor(AppColors c, num? score) {
  if (score == null) return c.surface3;
  if (score >= 65) return c.fail;
  if (score >= 45) return c.pr;
  if (score >= 25) return c.accent;
  return c.surface3;
}

/// 근육 코드 → 점수 맵에서 몸 지도용 점수를 꺼낸다. 여러 코드가 한 도형을 쓰면 가장 높은 값.
int? _pick(Map<String, int> s, List<String> codes) {
  int? best;
  for (final k in codes) {
    final v = s[k];
    if (v != null && (best == null || v > best)) best = v;
  }
  return best;
}

class BodyMap extends StatelessWidget {
  const BodyMap({super.key, required this.scores});

  /// 근육 코드(CHEST, QUADS …) → 점수.
  final Map<String, int> scores;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AspectRatio(
      aspectRatio: 260 / 250,
      child: CustomPaint(key: const Key('fatigue-body-map'), painter: _BodyPainter(scores, c)),
    );
  }
}

class _BodyPainter extends CustomPainter {
  _BodyPainter(this.scores, this.c);
  final Map<String, int> scores;
  final AppColors c;

  @override
  bool shouldRepaint(_BodyPainter old) => old.scores != scores || old.c != c;

  @override
  void paint(Canvas canvas, Size size) {
    // 목업 SVG 좌표(두 몸 합쳐 가로 260, 세로 250)를 화면 크기에 맞춘다.
    canvas.scale(size.width / 260, size.height / 250);
    void rr(double x, double y, double w, double h, double r, Color col) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      Paint()..color = col,
    );
    void oval(double cx, double cy, double rx, double ry, Color col) =>
        canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), Paint()..color = col);
    Color col(List<String> codes) => fatigueColor(c, _pick(scores, codes));

    final delt = col(['SHOULDERS']);
    final chest = col(['CHEST']);
    final abs = col(['ABS', 'OBLIQUES']);
    final bi = col(['BICEPS']);
    final fore = col(['FOREARMS']);
    final quad = col(['QUADS', 'ADDUCTORS']);
    final calf = col(['CALVES']);
    final trap = col(['TRAPS']);
    final rdelt = col(['REAR_DELTS']);
    final lat = col(['LATS', 'BACK', 'LOWER_BACK']);
    final tri = col(['TRICEPS']);
    final glute = col(['GLUTES']);
    final ham = col(['HAMSTRINGS']);

    // 앞면(x 오프셋 0)
    canvas.save();
    oval(60, 22, 14, 14, c.surface3);
    oval(34, 58, 13, 10, delt);
    oval(86, 58, 13, 10, delt);
    rr(44, 50, 32, 34, 9, chest);
    rr(47, 88, 26, 38, 8, abs);
    rr(18, 70, 14, 34, 7, bi);
    rr(88, 70, 14, 34, 7, bi);
    rr(14, 108, 13, 34, 6, fore);
    rr(93, 108, 13, 34, 6, fore);
    rr(40, 132, 18, 62, 9, quad);
    rr(62, 132, 18, 62, 9, quad);
    rr(42, 198, 14, 44, 7, calf);
    rr(64, 198, 14, 44, 7, calf);
    canvas.restore();

    // 뒷면(x 오프셋 140)
    canvas.save();
    canvas.translate(140, 0);
    oval(60, 22, 14, 14, c.surface3);
    canvas.drawPath(
      Path()
        ..moveTo(42, 44)
        ..lineTo(78, 44)
        ..lineTo(70, 60)
        ..lineTo(50, 60)
        ..close(),
      Paint()..color = trap,
    );
    oval(34, 58, 13, 10, rdelt);
    oval(86, 58, 13, 10, rdelt);
    canvas.drawPath(
      Path()
        ..moveTo(44, 62)
        ..lineTo(76, 62)
        ..lineTo(72, 112)
        ..lineTo(48, 112)
        ..close(),
      Paint()..color = lat,
    );
    rr(18, 70, 14, 34, 7, tri);
    rr(88, 70, 14, 34, 7, tri);
    rr(14, 108, 13, 34, 6, fore);
    rr(93, 108, 13, 34, 6, fore);
    rr(42, 114, 36, 22, 10, glute);
    rr(40, 140, 18, 54, 9, ham);
    rr(62, 140, 18, 54, 9, ham);
    rr(42, 198, 14, 44, 7, calf);
    rr(64, 198, 14, 44, 7, calf);
    canvas.restore();
  }
}
