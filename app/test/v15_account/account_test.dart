// v1.5 계정 관리: DTO(구버전 서버 JSON 포함)·이동 규칙·내 계정·강제 비밀번호 변경·관리자 화면.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/auth/token_store.dart';
import 'package:fitlog/core/router.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/admin/admin_page.dart';
import 'package:fitlog/features/auth/change_password_page.dart';
import 'package:fitlog/features/auth/login_page.dart';
import 'package:fitlog/features/me/account_page.dart';
import 'package:fitlog/features/shell/app_shell.dart';
import 'package:fitlog/features/sync_status/sync_status_provider.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/domain/repositories.dart';
import 'package:go_router/go_router.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';

Map<String, Object?> _adminJson(String id, String login, {Map<String, Object?> extra = const {}}) => {
  'id': id,
  'loginKind': 'PASSWORD',
  'username': login,
  'email': '$login@password.local',
  'displayName': '이름-$login',
  'isAdmin': false,
  'adminByEnv': false,
  'disabled': false,
  'mustChangePassword': false,
  'locked': false,
  'createdAt': '2026-11-01T00:00:00Z',
  'lastLoginAt': null,
  ...extra,
};

StoredTokens _tokens() => StoredTokens(accessToken: 'a0', refreshToken: 'r0', expiresAt: DateTime.utc(2030));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('DTO', () {
    test('구버전 서버 JSON(새 필드 없음)은 기본값으로 읽는다', () {
      final pw = Me.fromJson({'id': 'u', 'email': 'jae@password.local', 'role': 'MEMBER', 'consentsRequired': []});
      expect(pw.loginKind, LoginKind.PASSWORD);
      expect(pw.username, 'jae');
      expect(pw.isAdmin, isFalse);
      expect(pw.mustChangePassword, isFalse);
      final g = Me.fromJson({'id': 'u', 'email': 'a@gmail.com', 'role': 'MEMBER', 'consentsRequired': []});
      expect(g.loginKind, LoginKind.GOOGLE);
      expect(g.isPasswordAccount, isFalse);
      expect(g.username, isNull);
    });

    test('새 필드를 읽고, 모르는 값(loginKind·role)에도 죽지 않는다', () {
      final m = Me.fromJson({
        'id': 'u', 'email': 'x@password.local', 'role': 'ADMIN', 'consentsRequired': [],
        'loginKind': 'PASSWORD', 'username': 'x', 'isAdmin': true, 'mustChangePassword': true,
      });
      expect(m.role, UserRole.ADMIN);
      expect(m.isAdmin, isTrue);
      expect(m.mustChangePassword, isTrue);
      final odd = Me.fromJson({
        'id': 'u', 'email': 'x@password.local', 'role': 'SUPERUSER', 'consentsRequired': [], 'loginKind': 'PASSKEY',
      });
      expect(odd.role, UserRole.MEMBER);
      expect(odd.loginKind, LoginKind.PASSWORD, reason: '모르는 값이면 email 접미사로 판단');
    });

    test('AdminUser·AdminCredential 파싱', () {
      final c = AdminCredential.fromJson({
        'user': _adminJson('1', 'minsu', extra: {'mustChangePassword': true, 'lastLoginAt': '2026-11-02T01:02:03Z'}),
        'temporaryPassword': 'Abc234xyzQ9m',
      });
      expect(c.temporaryPassword, 'Abc234xyzQ9m');
      expect(c.user.username, 'minsu');
      expect(c.user.mustChangePassword, isTrue);
      expect(c.user.lastLoginAt, DateTime.utc(2026, 11, 2, 1, 2, 3));
      final g = AdminUser.fromJson({'id': '2', 'email': 'g@gmail.com', 'loginKind': 'NEW_KIND'});
      expect(g.loginKind, LoginKind.GOOGLE);
      expect(g.disabled, isFalse);
      expect(g.createdAt, isNull);
    });
  });

  group('이동 규칙', () {
    test('mustChangePassword면 비밀번호 변경 화면에 가둔다', () {
      expect(authRedirect(AuthStatus.needsPasswordChange, Routes.home), Routes.changePassword);
      expect(authRedirect(AuthStatus.needsPasswordChange, Routes.settings), Routes.changePassword);
      expect(authRedirect(AuthStatus.needsPasswordChange, Routes.login), Routes.changePassword);
      expect(authRedirect(AuthStatus.needsPasswordChange, Routes.changePassword), isNull);
    });

    test('일반 상태에서는 비밀번호 변경 화면에 머물 수 없다', () {
      expect(authRedirect(AuthStatus.signedIn, Routes.changePassword), Routes.home);
      expect(authRedirect(AuthStatus.signedOut, Routes.changePassword), Routes.login);
    });
  });

  group('ApiClient·AuthController', () {
    test('patchMe·changePassword·admin 요청 모양', () async {
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me/password') return json(tokensJson(access: 'a2', refresh: 'r2'));
        if (o.path == '/v1/admin/users' && o.method == 'GET') {
          return json({'items': [_adminJson('1', 'minsu')]});
        }
        if (o.path == '/v1/admin/users' && o.method == 'POST') {
          return json({'user': _adminJson('2', 'new'), 'temporaryPassword': 'Tmp'}, 201);
        }
        if (o.path.endsWith('/password-reset')) return json({'user': _adminJson('1', 'minsu'), 'temporaryPassword': 'T2'});
        if (o.method == 'DELETE') return noContent();
        return json(meJson());
      });
      final c = ApiClient(fakeDio(a));
      await c.patchMe(displayName: ' 박재성 ');
      expect(a.log.last.method, 'PATCH');
      expect(a.log.last.data, {'displayName': '박재성'});
      final t = await c.changePassword('old12345', 'new12345');
      expect(t.accessToken, 'a2');
      expect(a.log.last.data, {'currentPassword': 'old12345', 'newPassword': 'new12345'});
      expect((await c.adminListUsers(query: ' min ')).single.username, 'minsu');
      expect(a.log.last.queryParameters, {'query': 'min', 'limit': 200});
      await c.adminCreateUser(username: 'new', displayName: '', password: '');
      expect(a.log.last.data, {'username': 'new'});
      await c.adminPatchUser('1', disabled: true);
      expect(a.log.last.path, '/v1/admin/users/1');
      expect(a.log.last.data, {'disabled': true});
      expect((await c.adminResetPassword('1')).temporaryPassword, 'T2');
      await c.adminDeleteUser('1');
      expect(a.log.last.method, 'DELETE');
    });

    test('mustChangePassword인 me면 needsPasswordChange, 비밀번호를 바꾸면 새 토큰 저장 후 signedIn', () async {
      var must = true;
      final store = MemoryTokenStore(tokens: _tokens());
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me/password') {
          must = false;
          return json(tokensJson(access: 'a9', refresh: 'r9'));
        }
        return json({...meJson(), 'email': 'x@password.local', 'mustChangePassword': must});
      });
      final c = authContainer(adapter: a, store: store);
      expect(await settled(c), AuthStatus.needsPasswordChange);
      await c.read(authControllerProvider.notifier).changePassword('Temp1234', 'Brand-new1');
      expect(c.read(authControllerProvider), AuthStatus.signedIn);
      expect((await store.read())!.refreshToken, 'r9');
    });

    test('현재 비밀번호 틀림(400)은 로그아웃하지 않고 예외로 올린다', () async {
      final store = MemoryTokenStore(tokens: _tokens());
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me/password') {
          return json({'error': {'code': 'VALIDATION_FAILED', 'message': 'wrong', 'field': 'currentPassword'}}, 400);
        }
        return json(meJson());
      });
      final c = authContainer(adapter: a, store: store);
      await settled(c);
      await expectLater(
        c.read(authControllerProvider.notifier).changePassword('bad', 'Brand-new1'),
        throwsA(isA<ApiException>().having((e) => e.field, 'field', 'currentPassword')),
      );
      expect(c.read(authControllerProvider), AuthStatus.signedIn);
      expect((await store.read())!.refreshToken, 'r0');
    });

    test('비활성 계정 로그인(403 account disabled) -> disabled', () async {
      final a = FakeAdapter((o) => json({'error': {'code': 'FORBIDDEN', 'message': 'account disabled'}}, 403));
      final c = authContainer(adapter: a);
      await expectLater(
        c.read(authControllerProvider.notifier).signInWithPassword('jae', 'pw123456'),
        throwsA(isA<AuthFailure>().having((e) => e.kind, 'kind', AuthFailureKind.disabled)),
      );
    });
  });

  group('화면', () {
    Future<ProviderContainerHandle> boot(
      WidgetTester t,
      Widget home,
      FakeAdapter a, {
      Size size = const Size(1000, 1600),
      AuthStatus? expectStatus,
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final c = authContainer(adapter: a, store: MemoryTokenStore(tokens: _tokens()));
      await t.runAsync(() => settled(c));
      await t.pumpWidget(containerApp(c, home));
      await t.pumpAndSettle();
      return ProviderContainerHandle(c);
    }

    Map<String, Object?> admin({bool isAdmin = true}) =>
        {...meJson(), 'email': 'boss@password.local', 'loginKind': 'PASSWORD', 'username': 'boss', 'isAdmin': isAdmin};

    testWidgets('내 계정: 아이디 표시, 이름 변경, 관리자만 계정 관리 항목', (t) async {
      var name = 'A';
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me' && o.method == 'PATCH') {
          name = (o.data as Map)['displayName'] as String;
        }
        return json({...admin(), 'displayName': name});
      });
      await boot(t, const AccountPage(), a);
      expect(find.text('boss'), findsOneWidget);
      expect(find.byKey(const Key('accountPasswordTile')), findsOneWidget);
      expect(find.byKey(const Key('accountAdminTile')), findsOneWidget);

      await t.tap(find.byKey(const Key('accountNameTile')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('accountNameField')), '  재성 ');
      await t.tap(find.byKey(const Key('sheet-submit')));
      await t.pumpAndSettle();
      expect(name, '재성');
      expect(find.text('재성'), findsOneWidget);
    });

    testWidgets('내 계정: 일반 Google 계정은 비밀번호 변경·계정 관리가 없다', (t) async {
      final a = FakeAdapter((o) => json(meJson()));
      await boot(t, const AccountPage(), a);
      expect(find.text('Google 계정'), findsOneWidget);
      expect(find.byKey(const Key('accountPasswordTile')), findsNothing);
      expect(find.byKey(const Key('accountAdminTile')), findsNothing);
    });

    testWidgets('비밀번호 변경: 틀린 현재 비밀번호는 서버 field로 안내', (t) async {
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me/password') {
          return json({'error': {'code': 'VALIDATION_FAILED', 'message': 'wrong', 'field': 'currentPassword'}}, 400);
        }
        return json(admin(isAdmin: false));
      });
      await boot(t, const AccountPage(), a);
      await t.tap(find.byKey(const Key('accountPasswordTile')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pcCurrent')), 'wrongwrong');
      await t.enterText(find.byKey(const Key('pcNew')), 'Brand-new1');
      await t.enterText(find.byKey(const Key('pcConfirm')), 'Brand-new1');
      await t.tap(find.byKey(const Key('sheet-submit')));
      await t.pumpAndSettle();
      expect(find.text('현재 비밀번호가 맞지 않아요'), findsOneWidget);
    });

    testWidgets('비밀번호 변경: 확인 칸이 다르면 보내지 않는다', (t) async {
      final a = FakeAdapter((o) => json(admin(isAdmin: false)));
      await boot(t, const AccountPage(), a);
      await t.tap(find.byKey(const Key('accountPasswordTile')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pcCurrent')), 'oldoldold');
      await t.enterText(find.byKey(const Key('pcNew')), 'Brand-new1');
      await t.enterText(find.byKey(const Key('pcConfirm')), 'different1');
      await t.tap(find.byKey(const Key('sheet-submit')));
      await t.pumpAndSettle();
      expect(find.text('비밀번호가 서로 달라요'), findsNothing); // 문구는 l10n 값이므로 호출 여부로 확인
      expect(a.log.where((o) => o.path == '/v1/me/password'), isEmpty);
    });

    testWidgets('강제 변경 화면: 성공하면 상태가 signedIn으로, 로그아웃 버튼이 있다', (t) async {
      var must = true;
      final a = FakeAdapter((o) {
        if (o.path == '/v1/me/password') {
          must = false;
          return json(tokensJson(access: 'a9', refresh: 'r9'));
        }
        return json({...admin(isAdmin: false), 'mustChangePassword': must});
      });
      final h = await boot(t, const ChangePasswordPage(), a);
      expect(h.c.read(authControllerProvider), AuthStatus.needsPasswordChange);
      expect(find.byKey(const Key('forcePwSignOut')), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      await t.enterText(find.byKey(const Key('pcCurrent')), 'Temp12345');
      await t.enterText(find.byKey(const Key('pcNew')), 'Brand-new1');
      await t.enterText(find.byKey(const Key('pcConfirm')), 'Brand-new1');
      await t.tap(find.byKey(const Key('forcePwSubmit')));
      await t.pumpAndSettle();
      expect(h.c.read(authControllerProvider), AuthStatus.signedIn);
    });

    testWidgets('로그인 화면: 비밀번호를 잊었어요 -> 안내 문구', (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final a = FakeAdapter((o) => o.path == '/v1/auth/methods' ? json({'google': false, 'password': true}) : errorBody(404, 'NF'));
      final c = authContainer(
        adapter: a,
        extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))],
      );
      await t.pumpWidget(containerApp(c, const LoginPage()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pwForgot')));
      await t.pumpAndSettle();
      expect(
        find.text('관리자에게 초기화를 요청하세요. 받은 임시 비밀번호로 로그인하면 새 비밀번호를 정할 수 있어요.'),
        findsOneWidget,
      );
    });

    for (final isAdmin in [true, false]) {
      testWidgets('웹 왼쪽 메뉴: 계정 관리는 관리자에게만 보인다 (관리자=$isAdmin)', (t) async {
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);
        final a = FakeAdapter((o) => json({...meJson(), 'isAdmin': isAdmin}));
        final c = authContainer(
          adapter: a,
          store: MemoryTokenStore(tokens: _tokens()),
          extra: [
            isWebProvider.overrideWithValue(true),
            syncStatusProvider.overrideWith((_) => Stream.value(const SyncStatus())),
          ],
        );
        await t.runAsync(() => settled(c));
        final router = GoRouter(
          initialLocation: Routes.week,
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => AppShell(navigationShell: shell),
              branches: [
                for (final p in [Routes.week, Routes.plan, Routes.programs, Routes.history, Routes.analysis, Routes.admin])
                  StatefulShellBranch(routes: [GoRoute(path: p, builder: (_, _) => Text('page $p'))]),
              ],
            ),
          ],
        );
        await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
          ),
        ));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('web-nav-admin')), isAdmin ? findsOneWidget : findsNothing);
        if (isAdmin) {
          await t.tap(find.byKey(const Key('web-nav-admin')));
          await t.pumpAndSettle();
          expect(find.text('page ${Routes.admin}'), findsOneWidget);
        }
      });
    }

    group('관리자 화면', () {
      late List<Map<String, Object?>> users;
      late FakeAdapter a;

      setUp(() {
        users = [
          _adminJson('u1', 'boss', extra: {'isAdmin': true, 'adminByEnv': true, 'lastLoginAt': '2026-11-30T00:00:00Z'}),
          _adminJson('u2', 'minsu', extra: {'mustChangePassword': true}),
          _adminJson('u3', 'gone', extra: {'disabled': true, 'locked': true}),
          {..._adminJson('u4', 'x'), 'loginKind': 'GOOGLE', 'username': null, 'email': 'g@gmail.com', 'displayName': null},
        ];
        a = FakeAdapter((o) {
          if (o.path == '/v1/me') return json({...meJson(), 'id': 'u1', 'isAdmin': true});
          if (o.path == '/v1/admin/users' && o.method == 'GET') {
            final q = (o.queryParameters['query'] as String?) ?? '';
            return json({'items': [for (final u in users) if (q.isEmpty || '${u['username']}'.contains(q)) u]});
          }
          if (o.path == '/v1/admin/users' && o.method == 'POST') {
            return json({'user': _adminJson('u9', (o.data as Map)['username'] as String), 'temporaryPassword': 'Zx7kQm3Rt9Pw'}, 201);
          }
          if (o.path.endsWith('/password-reset')) {
            return json({'user': _adminJson('u2', 'minsu'), 'temporaryPassword': 'Rst4Pass9Word'});
          }
          if (o.method == 'PATCH') return json(_adminJson('u2', 'minsu'));
          if (o.method == 'DELETE') return noContent();
          return errorBody(404, 'NOT_FOUND');
        });
      });

      testWidgets('넓은 화면: 표에 계정과 상태 배지가 나온다', (t) async {
        await boot(t, const AdminPage(), a);
        expect(find.byKey(const Key('adminTable')), findsOneWidget);
        for (final s in ['boss (나)', 'minsu', 'gone', 'g@gmail.com']) {
          expect(find.text(s), findsOneWidget);
        }
        expect(find.text('관리자'), findsWidgets);
        expect(find.text('비번 변경 필요'), findsOneWidget);
        expect(find.text('비활성'), findsOneWidget);
        expect(find.text('잠김'), findsOneWidget);
        expect(find.byKey(const Key('adminNew')), findsOneWidget);
      });

      testWidgets('좁은 화면: 목록으로 나온다', (t) async {
        await boot(t, const AdminPage(), a, size: const Size(400, 900));
        expect(find.byKey(const Key('adminList')), findsOneWidget);
        expect(find.byKey(const Key('adminTable')), findsNothing);
        expect(find.text('minsu'), findsOneWidget);
      });

      testWidgets('관리자가 아니면 목록을 부르지 않는다', (t) async {
        final b = FakeAdapter((o) => json(meJson()));
        await boot(t, const AdminPage(), b);
        expect(find.byKey(const Key('adminForbidden')), findsOneWidget);
        expect(b.log.where((o) => o.path.startsWith('/v1/admin')), isEmpty);
      });

      testWidgets('행 메뉴: 자기 자신은 비활성화·관리자 해제·삭제가 없다', (t) async {
        await boot(t, const AdminPage(), a);
        await t.tap(find.byKey(const Key('adminMenu-u1')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('menu-edit')), findsOneWidget);
        expect(find.byKey(const Key('menu-reset')), findsOneWidget);
        expect(find.byKey(const Key('menu-disable')), findsNothing);
        expect(find.byKey(const Key('menu-admin')), findsNothing);
        expect(find.byKey(const Key('menu-delete')), findsNothing);
      });

      testWidgets('행 메뉴: Google 계정은 비밀번호 초기화가 없고, 비활성 계정은 다시 활성화', (t) async {
        await boot(t, const AdminPage(), a);
        await t.tap(find.byKey(const Key('adminMenu-u4')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('menu-reset')), findsNothing);
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('adminMenu-u3')));
        await t.pumpAndSettle();
        expect(find.text('다시 활성화'), findsOneWidget);
      });

      testWidgets('새 계정: 임시 비밀번호를 한 번 보여 주고 복사한다', (t) async {
        String? copied;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
          return null;
        });
        addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
        await boot(t, const AdminPage(), a);
        await t.tap(find.byKey(const Key('adminNew')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('createUsername')), 'newbie');
        await t.tap(find.byKey(const Key('sheet-submit')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('tempPasswordDialog')), findsOneWidget);
        expect(find.text('Zx7kQm3Rt9Pw'), findsOneWidget);
        await t.tap(find.byKey(const Key('tempCopy')));
        await t.pumpAndSettle();
        expect(copied, 'Zx7kQm3Rt9Pw');
        await t.tap(find.byKey(const Key('tempDone')));
        await t.pumpAndSettle();
        expect(find.text('Zx7kQm3Rt9Pw'), findsNothing);
        final post = a.log.firstWhere((o) => o.method == 'POST');
        expect(post.data, {'username': 'newbie'});
      });

      testWidgets('비밀번호 초기화: 확인 후 임시 비밀번호', (t) async {
        await boot(t, const AdminPage(), a);
        await t.tap(find.byKey(const Key('adminMenu-u2')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('menu-reset')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('dialogConfirm')));
        await t.pumpAndSettle();
        expect(find.text('Rst4Pass9Word'), findsOneWidget);
      });

      testWidgets('삭제는 확인창을 거친다', (t) async {
        await boot(t, const AdminPage(), a);
        await t.tap(find.byKey(const Key('adminMenu-u2')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('menu-delete')));
        await t.pumpAndSettle();
        expect(a.log.where((o) => o.method == 'DELETE'), isEmpty);
        await t.tap(find.byKey(const Key('dialogConfirm')));
        await t.pumpAndSettle();
        expect(a.log.where((o) => o.method == 'DELETE').single.path, '/v1/admin/users/u2');
      });
    });
  });
}

class ProviderContainerHandle {
  ProviderContainerHandle(this.c);
  final ProviderContainer c;
}
