// 화면 확인용 PNG 렌더. 평소 `flutter test` 에서는 건너뛰고, RENDER_PNG=디렉터리 로 켠다.
//   RENDER_PNG=/tmp/claude-0 flutter test test/v15_analysis/render_png_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/features/analysis/analysis_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_analysis.dart';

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
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/sdk/flutter';
  final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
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

Future<void> _shot(WidgetTester t, GlobalKey key, String path) async {
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File(path).writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

void main() {
  final dir = Platform.environment['RENDER_PNG'];
  // 분석 첫 화면: 시안의 세 상태(+빈 상태) × 폭 1360·390 × 라이트·다크. 높이는 화면 전체가 담기게.
  final states = {
    'few': (overviewJson(), false),
    'rich': (richOverviewJson(), false),
    'member': (richOverviewJson(), true),
    'empty': (emptyOverviewJson(), false),
  };
  for (final e in states.entries) {
    for (final width in [1360.0, 390.0]) {
      for (final dark in [false, true]) {
        final name = 'overview-${e.key}-${width.round()}-${dark ? 'dark' : 'light'}';
        testWidgets('render $name', (t) async {
          await _loadFonts();
          t.view.physicalSize = Size(width, width > 900 ? 1900 : 4200);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: ProviderScope(
                overrides: [
                  ...analysisOverrides(FakeAnalysisRepo(overviewData: e.value.$1)),
                  if (e.value.$2) analysisMemberIdProvider.overrideWithValue('m1'),
                ],
                child: analysisApp(theme: dark ? AppTheme.dark() : AppTheme.light()),
              ),
            ),
          );
          await t.pumpAndSettle();
          await _shot(t, key, '$dir/$name.png');
        }, skip: dir == null);
      }
    }
  }

  final shots = {
    'plateau': ('/analysis/plateau', FakeAnalysisRepo(plateauData: plateauJson())),
    'muscle-fatigue': ('/analysis/muscle-fatigue', FakeAnalysisRepo(fatigueData: fatigueJson())),
    'goal': ('/analysis/goal', FakeAnalysisRepo(forecasts: forecastJson())),
    'balance': ('/analysis/balance', FakeAnalysisRepo(balanceData: balanceJson())),
    'intensity': ('/analysis/intensity', FakeAnalysisRepo(intensityData: intensityJson())),
    'patterns': ('/analysis/patterns', FakeAnalysisRepo(patternsData: patternsJson())),
    'programs': ('/analysis/programs', FakeAnalysisRepo(reviewData: programReviewJson())),
  };
  for (final e in shots.entries) {
    testWidgets('render ${e.key}', (t) async {
      await _loadFonts();
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(overrides: analysisOverrides(e.value.$2), child: analysisApp(initial: e.value.$1)),
        ),
      );
      await t.pumpAndSettle();
      await _shot(t, key, '$dir/web-f-${e.key}.png');
    }, skip: dir == null);
  }
}
