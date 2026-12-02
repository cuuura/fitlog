import 'package:material_ui/material_ui.dart';

import '../../features/exercise_picker/exercise_labels.dart' show muscleLabel;
import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../theme.dart';

/// 부위 세트 수(키: Muscle 이름) -> 가장 큰 값을 1로 맞춘 0..1 강도. 0 이하·모르는 키는 뺀다.
Map<String, double> normalizeMuscleSets(Map<String, double> sets) {
  final known = Muscle.values.asNameMap();
  final max = sets.entries
      .where((e) => known.containsKey(e.key))
      .fold<double>(0, (a, e) => e.value > a ? e.value : a);
  if (max <= 0) return const {};
  return {
    for (final e in sets.entries)
      if (e.value > 0 && known.containsKey(e.key)) e.key: (e.value / max).clamp(0.0, 1.0),
  };
}

String _n(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

/// "가슴 8세트, 등 6세트" 처럼 상위 [limit]개 부위를 글로. 보여 줄 부위가 없으면 null.
String? muscleSetsSummary(AppLocalizations l, Map<String, double> sets, {int limit = 3}) {
  final byName = Muscle.values.asNameMap();
  final list = [
    for (final e in sets.entries)
      if (e.value > 0 && byName[e.key] != null && byName[e.key] != Muscle.FULL_BODY && byName[e.key] != Muscle.CARDIO) e,
  ]..sort((a, b) => b.value.compareTo(a.value));
  if (list.isEmpty) return null;
  return [
    for (final e in list.take(limit)) l.muscleMapSetsItem(muscleLabel(l, byName[e.key]!), _n(e.value)),
  ].join(', ');
}

/// 사람 앞·뒤 실루엣을 나란히 그리고, 부위별 강도(0..1)만큼 accent 색을 칠하는 근육 지도.
/// [intensity]의 키는 앱의 근육 키(Muscle 이름). 모르는 키는 무시한다.
/// 폭이 모자라면 비율을 유지한 채 줄어든다.
class MuscleMap extends StatelessWidget {
  const MuscleMap({super.key, required this.intensity, this.height = 160, this.semanticsLabel});

  final Map<String, double> intensity;
  final double height;

  /// 스크린리더용 설명. 없으면 그림만 있고 읽지 않는다.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        var s = height / _kH;
        if (box.maxWidth.isFinite && _kW * s > box.maxWidth) s = box.maxWidth / _kW;
        final paint = SizedBox(
          width: _kW * s,
          height: _kH * s,
          child: CustomPaint(
            painter: _MusclePainter(intensity: intensity, c: c, scale: s),
          ),
        );
        return Center(
          child: semanticsLabel == null
              ? ExcludeSemantics(child: paint)
              : Semantics(label: semanticsLabel, image: true, child: ExcludeSemantics(child: paint)),
        );
      },
    );
  }
}

// 그림 좌표계: 사람 하나는 100x200, 앞·뒤 사이 간격 20.
const double _kW = 220;
const double _kH = 200;

class _Shape {
  const _Shape.rrect(this.l, this.t, this.r, this.b, [this.rad = 4]) : pts = null, oval = false;
  const _Shape.oval(this.l, this.t, this.r, this.b) : pts = null, oval = true, rad = 0;
  const _Shape.poly(this.pts) : l = 0, t = 0, r = 0, b = 0, rad = 0, oval = false;
  final double l, t, r, b, rad;
  final bool oval;
  final List<Offset>? pts;

  Path path({bool mirror = false}) {
    double x(double v) => mirror ? 100 - v : v;
    final points = pts;
    if (points != null) {
      return Path()..addPolygon([for (final o in points) Offset(x(o.dx), o.dy)], true);
    }
    final rect = Rect.fromLTRB(x(r) < x(l) ? x(r) : x(l), t, x(r) < x(l) ? x(l) : x(r), b);
    return oval
        ? (Path()..addOval(rect))
        : (Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rad))));
  }
}

// 왼쪽 반쪽만 정의하고 오른쪽은 좌우 반전으로 만든다(가운데는 x=50).
// 몸통 밑그림(머리·목·팔·다리·손발). 근육이 아닌 부분이라 색을 칠하지 않는다.
const _base = <_Shape>[
  _Shape.oval(40, 4, 60, 28), // 머리
  _Shape.rrect(44, 26, 56, 40, 3), // 목
  _Shape.rrect(28, 38, 72, 100, 10), // 몸통
  _Shape.rrect(14, 42, 29, 82, 7), // 윗팔
  _Shape.rrect(11, 80, 25, 112, 6), // 아래팔
  _Shape.oval(9, 110, 24, 124), // 손
  _Shape.rrect(30, 96, 49, 144, 8), // 허벅지
  _Shape.rrect(32, 142, 47, 186, 6), // 종아리
  _Shape.oval(28, 184, 48, 197), // 발
];

const _front = <Muscle, List<_Shape>>{
  Muscle.SHOULDERS: [_Shape.oval(16, 38, 32, 58)],
  Muscle.CHEST: [_Shape.rrect(33, 44, 49, 62, 6)],
  Muscle.BICEPS: [_Shape.rrect(15, 58, 27, 80, 5)],
  Muscle.FOREARMS: [_Shape.rrect(12, 82, 24, 110, 5)],
  Muscle.ABS: [_Shape.rrect(41, 65, 59, 96, 5)],
  Muscle.OBLIQUES: [_Shape.rrect(32, 66, 40, 94, 4)],
  Muscle.QUADS: [_Shape.rrect(31, 98, 46, 140, 6)],
  Muscle.ADDUCTORS: [_Shape.oval(46, 104, 53, 130)],
  Muscle.CALVES: [_Shape.rrect(33, 146, 46, 182, 5)],
};

const _back = <Muscle, List<_Shape>>{
  Muscle.TRAPS: [
    _Shape.poly([Offset(50, 32), Offset(41, 38), Offset(33, 46), Offset(50, 64)]),
  ],
  Muscle.REAR_DELTS: [_Shape.oval(16, 38, 32, 58)],
  Muscle.BACK: [_Shape.rrect(41, 48, 50, 76, 4)],
  Muscle.LATS: [_Shape.rrect(32, 56, 41, 82, 5)],
  Muscle.LOWER_BACK: [_Shape.rrect(41, 78, 59, 96, 4)],
  Muscle.TRICEPS: [_Shape.rrect(15, 58, 27, 80, 5)],
  Muscle.FOREARMS: [_Shape.rrect(12, 82, 24, 110, 5)],
  Muscle.GLUTES: [_Shape.oval(31, 94, 50, 118)],
  Muscle.HAMSTRINGS: [_Shape.rrect(31, 120, 47, 142, 6)],
  Muscle.CALVES: [_Shape.rrect(33, 146, 46, 182, 5)],
};

class _MusclePainter extends CustomPainter {
  _MusclePainter({required this.intensity, required this.c, required this.scale});
  final Map<String, double> intensity;
  final AppColors c;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    for (final (i, muscles) in [_front, _back].indexed) {
      canvas.save();
      canvas.translate(i * 120.0, 0);
      _figure(canvas, muscles);
      canvas.restore();
    }
  }

  void _figure(Canvas canvas, Map<Muscle, List<_Shape>> muscles) {
    final fill = Paint()..color = c.surface2;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round
      ..color = c.line;
    for (final s in _base) {
      for (final m in [false, true]) {
        final p = s.path(mirror: m);
        canvas.drawPath(p, fill);
        canvas.drawPath(p, stroke);
      }
    }
    final zero = Paint()..color = c.surface3;
    for (final e in muscles.entries) {
      final v = (intensity[e.key.name] ?? 0).clamp(0.0, 1.0);
      final lit = v <= 0 ? null : (Paint()..color = c.accent.withValues(alpha: 0.25 + 0.75 * v));
      for (final s in e.value) {
        for (final m in [false, true]) {
          final p = s.path(mirror: m);
          canvas.drawPath(p, zero);
          if (lit != null) canvas.drawPath(p, lit);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MusclePainter old) =>
      old.scale != scale || old.c.accent != c.accent || old.c.surface3 != c.surface3 || !_same(old.intensity, intensity);

  static bool _same(Map<String, double> a, Map<String, double> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}
