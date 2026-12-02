// 넓은 웹 셸: Ctrl+K 로 빠른 검색을 열고, 입력으로 거르고, Enter 로 이동한다.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/domain/repositories.dart' show SyncStatus;
import 'package:fitlog/features/exercise_picker/exercise_controller.dart';
import 'package:fitlog/features/programs/programs_providers.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:fitlog/features/shell/app_shell.dart';
import 'package:fitlog/features/sync_status/sync_status_provider.dart';
import 'package:fitlog/features/web/palette/palette_items.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _SignedIn extends AuthController {
  @override
  AuthStatus build() => AuthStatus.signedIn;
}

Exercise _ex(String id, String ko, String en) => Exercise(
  id: id,
  nameKo: ko,
  nameEn: en,
  type: ExerciseType.BARBELL,
  primaryMuscle: Muscle.CHEST,
  builtIn: true,
  updatedAt: DateTime(2026),
);

Widget _app() {
  final router = GoRouter(
    initialLocation: Routes.week,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          for (final p in [Routes.week, Routes.plan, Routes.programs, Routes.history, Routes.analysis, Routes.settings])
            StatefulShellBranch(routes: [GoRoute(path: p, builder: (_, _) => Center(child: Text('page $p')))]),
        ],
      ),
      GoRoute(path: '/exercises/:id/records', builder: (_, s) => Scaffold(body: Text('records ${s.pathParameters['id']}'))),
    ],
  );
  return ProviderScope(
    overrides: [
      isWebProvider.overrideWithValue(true),
      authControllerProvider.overrideWith(_SignedIn.new),
      syncStatusProvider.overrideWith((_) => Stream.value(const SyncStatus())),
      allExercisesProvider.overrideWith((_) => Stream.value([_ex('e1', '벤치 프레스', 'Bench Press'), _ex('e2', '스쿼트', 'Squat')])),
      programListProvider.overrideWith((_) async => <ProgramSummary>[]),
      instanceListProvider.overrideWith((_) async => <Instance>[]),
      recentSessionsProvider.overrideWith((_) => Stream.value(<SessionSummary>[])),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ),
  );
}

void main() {
  setUp(paletteClearRecent);

  Future<void> boot(WidgetTester t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app());
    await t.pumpAndSettle();
  }

  Future<void> ctrlK(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  testWidgets('Ctrl+K 로 열고 초성으로 거른 뒤 Enter 로 종목 기록을 연다', (t) async {
    await boot(t);
    expect(find.byKey(const Key('web-palette')), findsNothing);
    await ctrlK(t);
    expect(find.byKey(const Key('web-palette')), findsOneWidget);
    expect(find.text('화면'), findsOneWidget);

    await t.enterText(find.byKey(const Key('web-palette-field')), 'ㅂㅊ');
    await t.pumpAndSettle();
    expect(find.text('종목'), findsOneWidget);
    expect(find.text('벤치 프레스'), findsOneWidget);
    expect(find.text('스쿼트'), findsNothing);

    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-palette')), findsNothing);
    expect(find.text('records e1'), findsOneWidget);
    expect(paletteRecentIds, ['exercise:e1']);
  });

  testWidgets('사이드바 버튼, Esc, 영문 이름, 클릭, 최근, 화면 이동', (t) async {
    await boot(t);
    await t.tap(find.byKey(const Key('web-nav-search')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-palette')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-palette')), findsNothing);

    await ctrlK(t);
    await t.enterText(find.byKey(const Key('web-palette-field')), 'squat');
    await t.pumpAndSettle();
    expect(find.text('스쿼트'), findsOneWidget);
    await t.tap(find.text('스쿼트'));
    await t.pumpAndSettle();
    expect(find.text('records e2'), findsOneWidget);
    t.state<NavigatorState>(find.byType(Navigator).last).pop();
    await t.pumpAndSettle();

    await ctrlK(t);
    expect(find.text('최근'), findsOneWidget);
    await t.enterText(find.byKey(const Key('web-palette-field')), '계획');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('page /plan'), findsOneWidget);
  });

  testWidgets('결과 없음 문구', (t) async {
    await boot(t);
    await ctrlK(t);
    await t.enterText(find.byKey(const Key('web-palette-field')), 'zzzzqq');
    await t.pumpAndSettle();
    expect(find.text('찾는 항목이 없어요'), findsOneWidget);
  });
}
