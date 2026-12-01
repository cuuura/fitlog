// 화면 확인용 PNG 렌더(1280x800). 평소 `flutter test` 에서는 건너뛰고, RENDER_PNG=디렉터리 로 켠다.
//   RENDER_PNG=/tmp/claude-0 flutter test test/web_grid/render_png_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/program_editor/program_editor_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';
import 'grid_fixtures.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.view(File('assets/fonts/$f').readAsBytesSync().buffer)));
    }
    await l.load();
  }

  await load('IBMPlexSansKR', ['IBMPlexSansKR-Regular.ttf', 'IBMPlexSansKR-Medium.ttf', 'IBMPlexSansKR-SemiBold.ttf', 'IBMPlexSansKR-Bold.ttf']);
  final icons = File('/home/claude/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await l.load();
  }
  await load('BarlowSemiCondensed', ['BarlowSemiCondensed-Medium.ttf', 'BarlowSemiCondensed-SemiBold.ttf', 'BarlowSemiCondensed-Bold.ttf']);
}

Exercise _ex(String id, String ko, String en, Muscle m) =>
    Exercise(id: id, nameKo: ko, nameEn: en, type: ExerciseType.BARBELL, primaryMuscle: m, builtIn: true, updatedAt: DateTime.utc(2026));

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool shift = false}) async {
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyDownEvent(k);
  await t.sendKeyUpEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.pump();
}

void main() {
  final dir = Platform.environment['RENDER_PNG'];

  Future<void> pump(WidgetTester t, GlobalKey key) async {
    await _loadFonts();
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    final repo = MemoryProgramRepository();
    repo.programs['p1'] = Program(id: 'p1', name: '5/3/1 BBB · 주 4일', builtIn: false, dayCount: 2, definition: weeklyDef());
    final router = GoRouter(
      initialLocation: '${Routes.programEditor}?programId=p1',
      routes: [
        GoRoute(path: Routes.programs, builder: (_, _) => const Scaffold(body: Text('programs'))),
        GoRoute(path: Routes.programEditor, builder: (_, s) => ProgramEditorPage(programId: s.uri.queryParameters['programId'])),
      ],
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
            settingsProvider.overrideWith(() => FixedSettings()),
            programRepositoryProvider.overrideWithValue(repo),
            exerciseRepositoryProvider.overrideWithValue(
              MemoryExerciseRepository(
                seed: [
                  _ex(ohpId, '오버헤드 프레스', 'Overhead Press', Muscle.SHOULDERS),
                  _ex(dlId, '데드리프트', 'Deadlift', Muscle.BACK),
                  _ex(chinId, '친업', 'Chin-up', Muscle.BACK),
                  _ex(rowId, '바벨 로우', 'Barbell Row', Muscle.BACK),
                  _ex(squatId, '스쿼트', 'Squat', Muscle.QUADS),
                ],
              ),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
            deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
            localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('view-table')));
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
    await t.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name').writeAsBytesSync(bytes.buffer.asUint8List());
    });
  }

  testWidgets('render grid', (t) async {
    final key = GlobalKey();
    await pump(t, key);
    // 2주 오버헤드 프레스 1~3세트를 고른다 + TM 60 입력 + 몇 칸 고쳐서 호박색 표시
    await t.tap(find.byKey(const Key('grid-cell-0-0-0-2')));
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byKey(const Key('grid-tm-input-ohp')), '60');
    await t.pump();
    await t.tap(find.byKey(const Key('grid-cell-0-1-0-3')));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('grid-cell-0-1-0-3')));
    await _key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byKey(const Key('grid-edit')), '55% x 10');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('grid-cell-0-0-0-2')));
    await t.pump();
    await t.tap(find.byKey(const Key('grid-cell-0-0-0-2')));
    await t.pump(const Duration(milliseconds: 400));
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await t.pumpAndSettle();
    await shot(t, key, 'web-j-grid.png');
  }, skip: dir == null);

  testWidgets('render paste', (t) async {
    final key = GlobalKey();
    await pump(t, key);
    await t.tap(find.byKey(const Key('grid-paste')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const Key('paste-raw')),
      'Day\tLift\tSet\tW1\tW2\tW3\tW4\n'
      '1\tOHP\t1\t65%x5\t70%x3\t75%x5\t40%x5\n'
      '1\tOHP\t2\t75%x5\t80%x3\t85%x3\t50%x5\n'
      '1\tOHP\t3\t85%x5+\t90%x3+\t95%x1+\t60%x5\n'
      '1\tOHP BBB\t5\t50%x10\t50%x10\t50%x10\n'
      '1\tChin-up\t5\tBWx10\tBWx10\tBWx10\tBWx5\n'
      '2\tDeadlift\t1\t65%x5\t70%x3\t75%x5\t40%x5\n'
      '2\tLandmine row\t5\t60kgx8\t60kgx8\t62.5kgx8\t',
    );
    await t.pumpAndSettle();
    await shot(t, key, 'web-j-paste.png');
  }, skip: dir == null);
}
