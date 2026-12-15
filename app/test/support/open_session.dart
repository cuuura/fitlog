// 진행 중 운동 화면 열기(실제 앱에서는 하단 진행 중 막대가 하는 일). 홈만 띄운 하니스에서 쓴다.
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/home/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> openActiveSession(WidgetTester t) async {
  GoRouter.of(t.element(find.byType(HomePage))).push(Routes.session);
  await t.pump();
}
