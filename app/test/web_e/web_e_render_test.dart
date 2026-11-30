// 시각 확인용 렌더: WEB_E_RENDER=<출력 폴더> 를 주면 두 화면을 1280x800·390x844 PNG 로 저장한다. 평소에는 건너뛴다.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fitlog/core/api/muscle_fatigue_dto.dart';
import 'package:fitlog/features/web/plan/web_plan_page.dart';
import 'package:fitlog/features/web/week/web_week_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'web_e_support.dart';

Future<void> _loadFonts() async {
  Future<ByteData> f(String n) async => ByteData.sublistView(await File('assets/fonts/$n').readAsBytes());
  final kr = FontLoader('IBMPlexSansKR');
  for (final n in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    kr.addFont(f('IBMPlexSansKR-$n.ttf'));
  }
  await kr.load();
  final num = FontLoader('BarlowSemiCondensed');
  for (final n in ['Medium', 'SemiBold', 'Bold']) {
    num.addFont(f('BarlowSemiCondensed-$n.ttf'));
  }
  await num.load();
}

void main() {
  final out = Platform.environment['WEB_E_RENDER'];
  final skip = out == null || out.isEmpty ? 'WEB_E_RENDER 를 주면 PNG 를 만든다' : null;

  setUpAll(() async {
    if (skip == null) await _loadFonts();
  });

  for (final (name, size) in [('1280', const Size(1280, 800)), ('390', const Size(390, 844))]) {
    for (final page in ['week', 'plan']) {
      testWidgets('render $page $name', skip: skip != null, (tester) async {
        final env = await seedWeek();
        final key = GlobalKey();
        final h = WebHarness(env);
        await h.pump(
          tester,
          page == 'week' ? const WebWeekPage() : const WebPlanPage(),
          size: size,
          boundaryKey: key,
          conflicts: const MuscleFatigueResult(
            upcomingConflicts: [
              UpcomingConflict(
                source: 'SCHEDULED',
                refId: 'sw-1',
                title: '하체 A',
                date: '2026-12-02',
                muscles: [(muscle: 'QUADS', predictedScore: 62)],
              ),
            ],
          ),
        );
        if (page == 'plan') {
          await tester.tap(find.byKey(const Key('web-plan-cell-2026-12-02')));
          await tester.pump();
        }
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        await tester.runAsync(() async {
          final ui.Image img = await boundary.toImage();
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          await File('$out/web-e-$page-$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        });
      });
    }
  }
}
