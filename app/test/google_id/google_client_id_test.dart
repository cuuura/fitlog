import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/auth/google_id_token_source.dart';
import 'package:fitlog/features/auth/login_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b1/helpers.dart';

void main() {
  group('resolveGoogleClientId', () {
    String? r({
      String? server,
      String web = '',
      String android = '',
      bool isWeb = false,
    }) => resolveGoogleClientId(
      server: server,
      webBuild: web,
      serverBuild: android,
      isWeb: isWeb,
    );

    test('서버 값이 있으면 빌드 값보다 우선', () {
      expect(r(server: 'S', web: 'W', android: 'A'), 'S');
      expect(r(server: 'S', web: 'W', android: 'A', isWeb: true), 'S');
    });
    test('웹: 서버 없으면 웹 빌드 값, 안드로이드 빌드 값은 쓰지 않는다', () {
      expect(r(web: 'W', android: 'A', isWeb: true), 'W');
      expect(r(android: 'A', isWeb: true), isNull);
    });
    test('안드로이드: 서버 없으면 서버용 빌드 값, 비었으면 웹 빌드 값', () {
      expect(r(web: 'W', android: 'A'), 'A');
      expect(r(web: 'W'), 'W');
    });
    test('빈 문자열·공백은 없는 것으로 보고 하나도 없으면 null', () {
      expect(r(server: ' ', web: '', android: ''), isNull);
      expect(r(server: '', web: 'W', isWeb: true), 'W');
    });
  });

  group('AuthMethods.fromJson', () {
    test('googleClientId 읽기', () {
      expect(
        AuthMethods.fromJson({
          'google': true,
          'googleClientId': 'x.apps.googleusercontent.com',
        }).googleClientId,
        'x.apps.googleusercontent.com',
      );
    });
    test('없음·null·빈 문자열은 null', () {
      expect(AuthMethods.fromJson({'google': true}).googleClientId, isNull);
      expect(
        AuthMethods.fromJson({'googleClientId': null}).googleClientId,
        isNull,
      );
      expect(
        AuthMethods.fromJson({'googleClientId': ''}).googleClientId,
        isNull,
      );
    });
    test('기본값 유지', () {
      expect(AuthMethods.googleOnly.googleClientId, isNull);
      expect(AuthMethods.googleOnly.google, isTrue);
    });
  });

  group('LoginPage Google 버튼(모바일)', () {
    Future<void> pump(
      WidgetTester tester,
      Map<String, Object?>? methods,
    ) async {
      final a = FakeAdapter(
        (o) => o.path == '/v1/auth/methods' && methods != null
            ? json(methods)
            : errorBody(500, 'INTERNAL'),
      );
      final c = authContainer(
        adapter: a,
        extra: [
          authControllerProvider.overrideWith(
            () => FixedAuth(AuthStatus.signedOut),
          ),
        ],
      );
      await tester.pumpWidget(containerApp(c, const LoginPage()));
      await tester.pumpAndSettle();
    }

    testWidgets('서버가 googleClientId 를 주면 보인다', (tester) async {
      await pump(tester, {
        'google': true,
        'password': false,
        'passwordSignup': false,
        'googleClientId': 'srv.apps.googleusercontent.com',
      });
      expect(find.byKey(const Key('googleSignIn')), findsOneWidget);
    });
    testWidgets('서버 값도 빌드 값도 없으면 숨긴다', (tester) async {
      await pump(tester, {
        'google': true,
        'password': true,
        'passwordSignup': false,
      });
      expect(find.byKey(const Key('googleSignIn')), findsNothing);
      expect(find.byKey(const Key('pwUsername')), findsOneWidget);
    });
    testWidgets('methods 조회 실패면 Google 버튼과 다시 시도를 보인다', (tester) async {
      await pump(tester, null);
      expect(find.byKey(const Key('googleSignIn')), findsOneWidget);
      expect(find.byKey(const Key('methodsRetry')), findsOneWidget);
    });
  });
}
