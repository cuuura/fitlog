// 웹 셸(넓은 화면 왼쪽 내비 / 좁은 화면 하단 내비 + 앱 받기 띠), 이동 규칙, 앱 받기 버튼 확인.
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/config.dart';
import 'package:fitlog/core/router.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/domain/repositories.dart';
import 'package:fitlog/features/shell/app_shell.dart';
import 'package:fitlog/features/sync_status/sync_status_provider.dart';
import 'package:fitlog/features/web/app_download_button.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class _SignedIn extends AuthController {
  @override
  AuthStatus build() => AuthStatus.signedIn;
}

Widget _app({required Size size, required List<Uri> opened, bool web = true}) {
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
    ],
  );
  return ProviderScope(
    overrides: [
      isWebProvider.overrideWithValue(web),
      authControllerProvider.overrideWith(_SignedIn.new),
      syncStatusProvider.overrideWith((_) => Stream.value(const SyncStatus())),
      appDownloadLauncherProvider.overrideWithValue((u) async => opened.add(u)),
    ],
    child: MediaQuery(
      data: MediaQueryData(size: size),
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
}

void main() {
  testWidgets('넓은 화면: 왼쪽 내비 5개 + 앱 받기 버튼, 항목을 누르면 이동', (t) async {
    final opened = <Uri>[];
    await t.pumpWidget(_app(size: const Size(1280, 800), opened: opened));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-side-nav')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('web-side-nav'))).width, 232);
    expect(find.byKey(const Key('web-bottom-nav')), findsNothing);
    expect(find.byKey(const Key('web-top-banner')), findsNothing);
    for (final k in ['week', 'plan', 'programs', 'history', 'analysis']) {
      expect(find.byKey(Key('web-nav-$k')), findsOneWidget);
    }
    expect(find.text('FitLog'), findsOneWidget);
    expect(find.text('page /week'), findsOneWidget);
    await t.tap(find.byKey(const Key('web-nav-history')));
    await t.pumpAndSettle();
    expect(find.text('page /history'), findsOneWidget);

    await t.tap(find.byKey(const Key('web-nav-download')));
    expect(opened.single.toString(), AppConfig.appDownloadUrl);
  });

  testWidgets('좁은 화면: 하단 내비 5개 + 위쪽 앱 받기 띠', (t) async {
    final opened = <Uri>[];
    await t.pumpWidget(_app(size: const Size(390, 844), opened: opened));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-side-nav')), findsNothing);
    expect(find.byKey(const Key('web-bottom-nav')), findsOneWidget);
    expect(find.text('기록은 앱에서 해요'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    await t.tap(find.byKey(const Key('web-nav-analysis')));
    await t.pumpAndSettle();
    expect(find.text('page /analysis'), findsOneWidget);
    await t.tap(find.byKey(const Key('web-banner-download')));
    expect(opened, hasLength(1));
  });

  testWidgets('웹이 아니면 기존 4탭 셸', (t) async {
    await t.pumpWidget(_app(size: const Size(390, 844), opened: [], web: false));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('app-nav')), findsOneWidget);
    expect(find.byKey(const Key('web-bottom-nav')), findsNothing);
  });

  group('이동 규칙', () {
    test('웹: / 와 /session 은 /week 로', () {
      expect(webRedirect(Routes.home), Routes.week);
      expect(webRedirect(Routes.session), Routes.week);
      expect(webRedirect(Routes.history), isNull);
      expect(webRedirect(Routes.pickExercise), isNull);
      expect(webRedirect('/sessions/abc'), isNull);
    });

    test('로그인 직후 이동할 곳은 home 인자로 정한다', () {
      expect(authRedirect(AuthStatus.signedIn, Routes.login), Routes.home);
      expect(authRedirect(AuthStatus.signedIn, Routes.login, home: Routes.week), Routes.week);
      expect(authRedirect(AuthStatus.signedOut, Routes.week, home: Routes.week), Routes.login);
    });
  });

  testWidgets('앱 받기 버튼은 설정한 주소를 연다', (t) async {
    final opened = <Uri>[];
    await t.pumpWidget(
      ProviderScope(
        overrides: [appDownloadLauncherProvider.overrideWithValue((u) async => opened.add(u))],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: const Scaffold(body: Center(child: AppDownloadButton())),
        ),
      ),
    );
    expect(find.text('안드로이드 앱 받기'), findsOneWidget);
    await t.tap(find.byType(AppDownloadButton));
    expect(opened, [Uri.parse(AppConfig.appDownloadUrl)]);
    expect(AppConfig.appDownloadUrl, startsWith('https://'));
  });
}
