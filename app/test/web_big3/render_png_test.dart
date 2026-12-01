// 화면 확인용 PNG 렌더. 평소 `flutter test` 에서는 건너뛰고, RENDER_PNG=디렉터리 로 켠다.
//   RENDER_PNG=/tmp/claude-0 flutter test test/web_big3/render_png_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/api/stats_dto.dart';
import 'package:fitlog/core/big3.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../big3/big3_pages_test.dart' show Big3Env, est;

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.view(File('assets/fonts/$f').readAsBytesSync().buffer)));
    }
    await l.load();
  }

  await load('IBMPlexSansKR', [
    'IBMPlexSansKR-Regular.ttf',
    'IBMPlexSansKR-Medium.ttf',
    'IBMPlexSansKR-SemiBold.ttf',
    'IBMPlexSansKR-Bold.ttf',
  ]);
  final icons = File('/home/claude/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await l.load();
  }
  await load('BarlowSemiCondensed', [
    'BarlowSemiCondensed-Medium.ttf',
    'BarlowSemiCondensed-SemiBold.ttf',
    'BarlowSemiCondensed-Bold.ttf',
  ]);
}

void main() {
  final dir = Platform.environment['RENDER_PNG'];
  testWidgets('render web big3', (t) async {
    await _loadFonts();
    final e = Big3Env();
    final ids = [for (final l in big3Lifts) l.id];
    final base = [120.0, 90.0, 150.0];
    for (var i = 0; i < 3; i++) {
      final ms = [
        for (var k = 0; k < 5; k++)
          OneRmMeasurement(
            id: 'm$i$k',
            weightKg: base[i] + k * 5,
            measuredAt: DateTime.utc(2026, 6 + k * 1, 10 + i * 3),
            note: k == 4 ? '컨디션 좋음' : null,
          ),
      ];
      e.recs.measured[ids[i]] = ms;
      e.recs.recordsByExercise[ids[i]] = ExerciseRecords(exerciseId: ids[i], formula: 'EPLEY', latestMeasured: ms.last);
      e.stats.progressByExercise[ids[i]] = ExerciseProgress(
        exerciseId: ids[i],
        formula: 'EPLEY',
        points: [
          for (var k = 0; k < 9; k++)
            ProgressPoint(
              sessionId: 's$i$k',
              startedAt: DateTime.utc(2026, 6, 1 + k * 16),
              topWeightKg: base[i] - 15 + k * 3,
              topReps: 5,
              bestE1rmKg: base[i] - 8 + k * 3.5,
              volumeKg: 1000,
              workSetCount: 3,
            ),
        ],
      );
    }
    e.recs.recordsByExercise[ids[1]] = ExerciseRecords(exerciseId: ids[1], formula: 'EPLEY', bestE1rm: est(95, 1, 100));
    await e.pump(t, initial: Routes.big3, size: const Size(1280, 800), extraOverrides: [isWebProvider.overrideWithValue(true)]);
    await t.runAsync(() async {
      final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(const Rect.fromLTWH(0, 0, 1280, 800));
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/web-g-big3.png').writeAsBytesSync(bytes.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }, skip: dir == null);
}
