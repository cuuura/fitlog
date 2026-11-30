// 웹 화면: 로그인 앱 받기 블록, 기록 날짜 주소 해석, 넓은 프로그램 편집기(표 편집·단축키).
import 'package:fitlog/core/api/api_providers.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/config.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/auth/login_page.dart';
import 'package:fitlog/features/program_editor/program_editor_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/features/web/app_download_button.dart';
import 'package:fitlog/features/web/web_history_page.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Widget _material(Widget child) => MaterialApp(
  localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ko'),
  home: child,
);

void main() {
  group('로그인 앱 받기 블록', () {
    testWidgets('웹: 안내 문구와 APK 버튼이 보이고 누르면 주소를 연다', (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final opened = <Uri>[];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            authMethodsProvider.overrideWith((_) async => AuthMethods.googleOnly),
            authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedOut)),
            appDownloadLauncherProvider.overrideWithValue((u) async => opened.add(u)),
          ],
          child: _material(const LoginPage()),
        ),
      );
      await t.pump();
      expect(find.text('운동 기록은 휴대폰 앱에서 해요'), findsOneWidget);
      expect(find.text('안드로이드 앱 받기 (APK)'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('web-login-download')));
      await t.tap(find.byKey(const Key('web-login-download')));
      expect(opened.single.toString(), AppConfig.appDownloadUrl);
    });

    testWidgets('웹이 아니면 보이지 않는다', (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(false),
            authMethodsProvider.overrideWith((_) async => AuthMethods.googleOnly),
            authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedOut)),
          ],
          child: _material(const LoginPage()),
        ),
      );
      await t.pump();
      expect(find.byKey(const Key('web-login-app-note')), findsNothing);
    });
  });

  test('기록 주소의 date 해석', () {
    expect(parseHistoryDate('2026-11-05'), DateTime(2026, 11, 5));
    expect(parseHistoryDate('2026-13-05'), isNull);
    expect(parseHistoryDate('2026-02-30'), isNull);
    expect(parseHistoryDate('abc'), isNull);
    expect(parseHistoryDate(null), isNull);
  });

  group('넓은 프로그램 편집기', () {
    Map<String, Object?> def() => {
      'schemaVersion': 1,
      'name': '내 루틴',
      'barKg': 20,
      'lifts': {
        'squat': {
          'exercise': {'id': 'ex-squat'},
        },
      },
      'days': [
        {
          'key': 'A',
          'name': '하체',
          'exercises': [
            {
              'lift': 'squat',
              'sets': [
                {'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}},
                {'count': 2, 'reps': 8, 'load': {'type': 'WORKING'}},
              ],
            },
          ],
        },
      ],
    };

    late MemoryProgramRepository repo;

    Future<void> pump(WidgetTester t, {required bool web}) async {
      t.view.physicalSize = const Size(1400, 1000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      repo = MemoryProgramRepository();
      repo.programs['p1'] = Program(id: 'p1', name: '내 루틴', builtIn: false, dayCount: 1, definition: def());
      final router = GoRouter(
        initialLocation: '${Routes.programEditor}?programId=p1',
        routes: [
          GoRoute(path: Routes.programs, builder: (_, _) => const Scaffold(body: Text('programs-page'))),
          GoRoute(
            path: Routes.programEditor,
            builder: (_, s) => ProgramEditorPage(programId: s.uri.queryParameters['programId']),
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(web),
            authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
            settingsProvider.overrideWith(() => FixedSettings()),
            programRepositoryProvider.overrideWithValue(repo),
            exerciseRepositoryProvider.overrideWithValue(
              MemoryExerciseRepository(
                seed: [
                  Exercise(
                    id: 'ex-squat',
                    nameKo: '스쿼트',
                    type: ExerciseType.BARBELL,
                    primaryMuscle: Muscle.QUADS,
                    builtIn: true,
                    updatedAt: DateTime.utc(2026),
                  ),
                ],
              ),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
            deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('웹이 아니면 기존 모바일 편집기', (t) async {
      await pump(t, web: false);
      expect(find.byKey(const Key('wide-editor')), findsNothing);
      expect(find.byKey(const Key('day-card-0')), findsOneWidget);
    });

    testWidgets('웹 넓은 화면: 세 칸, 칸에서 바로 고치고 Ctrl+D 복제·Alt+↓ 이동', (t) async {
      await pump(t, web: true);
      expect(find.byKey(const Key('wide-editor')), findsOneWidget);
      expect(find.text('스쿼트'), findsWidgets);
      // 두 줄(3×5, 2×8)
      expect(find.byKey(const Key('wide-row-0-0')), findsOneWidget);
      expect(find.byKey(const Key('wide-row-0-1')), findsOneWidget);

      // 첫 줄 횟수 칸을 고친다.
      await t.enterText(find.byKey(const Key('wide-reps-0-0')), '6');
      await t.pump();
      expect(find.text('6'), findsOneWidget);

      // Ctrl+D: 포커스가 있는 첫 줄을 복제한다.
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyD);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(find.byKey(const Key('wide-row-0-2')), findsOneWidget);

      // Alt+↓: 복제된 줄(둘째)을 아래로.
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pump();
      final reps = t
          .widgetList<TextField>(find.descendant(of: find.byKey(const Key('wide-editor')), matching: find.byType(TextField)))
          .map((f) => f.controller?.text)
          .toList();
      expect(reps.contains('8'), isTrue);

      // Ctrl+S: 저장하고 목록으로.
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyS);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final saved = (await repo.getProgram('p1')).definition;
      final sets = (((saved['days'] as List).first as Map)['exercises'] as List).first['sets'] as List;
      expect(sets, hasLength(3));
      expect(sets.first['reps'], 6);
    });
  });
}
