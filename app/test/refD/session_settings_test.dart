import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/session/active_session_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';
import '../support/app_env.dart' as env;

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<Session> active(Harness h) =>
    h.sessions.watchActiveSession().first.then((s) => s!);

/// 세션을 시작하고 스쿼트 세트 2개 중 1개를 완료해 둔다.
Future<Session> seedSession(Harness h) async {
  final s = await h.sessions.startSession(tz: 'Asia/Seoul');
  final se = await h.sessions.addExercise(s.id, squat.id);
  await h.sessions.addSet(
    se.id,
    WorkoutSet(id: 'a', position: 0, weightKg: 100, reps: 5, completedAt: h.now),
  );
  await h.sessions.addSet(
    se.id,
    const WorkoutSet(id: 'b', position: 1, weightKg: 100, reps: 5),
  );
  return active(h);
}

void main() {
  testWidgets('⋮ -> 운동 설정 시트 -> 시작 시각 변경이 반영된다', (t) async {
    final h = Harness();
    await seedSession(h);
    DateTime? initial;
    await h.pump(
      t,
      initial: Routes.session,
      extraRoutes: [
        GoRoute(
          path: Routes.session,
          builder: (_, _) => ActiveSessionPage(
            pickDateTime: (_, init) async {
              initial = init;
              return DateTime.utc(2026, 11, 26, 8, 0).toLocal();
            },
          ),
        ),
      ],
    );
    expect(find.byKey(const Key('session-location')), findsNothing);
    await t.tap(find.byKey(const Key('session-more')));
    await settle(t);
    expect(find.byKey(const Key('session-set-start')), findsOneWidget);
    expect(find.byKey(const Key('session-set-cancel')), findsOneWidget);
    // 장소가 하나도 없으면 장소 행은 없다.
    expect(find.byKey(const Key('session-set-location')), findsNothing);

    await t.tap(find.byKey(const Key('session-set-start')));
    await settle(t);
    expect(initial, isNotNull);
    expect((await active(h)).startedAt, DateTime.utc(2026, 11, 26, 8, 0));
  });

  testWidgets('미래 시각은 거부하고 시작 시각을 바꾸지 않는다', (t) async {
    final h = Harness();
    final s0 = await seedSession(h);
    await h.pump(
      t,
      initial: Routes.session,
      extraRoutes: [
        GoRoute(
          path: Routes.session,
          builder: (_, _) => ActiveSessionPage(
            pickDateTime: (_, _) async =>
                DateTime.utc(2026, 11, 26, 10, 0).toLocal(),
          ),
        ),
      ],
    );
    await t.tap(find.byKey(const Key('session-more')));
    await settle(t);
    await t.tap(find.byKey(const Key('session-set-start')));
    await settle(t);
    expect(find.text('시작 시각은 지금보다 늦을 수 없어요.'), findsOneWidget);
    expect((await active(h)).startedAt, s0.startedAt);
  });

  testWidgets('이 운동 취소: 확인창에 세트 수, 확인하면 삭제 후 홈으로', (t) async {
    final h = Harness();
    await seedSession(h);
    await h.pump(t, initial: Routes.session);
    await t.tap(find.byKey(const Key('session-more')));
    await settle(t);
    await t.tap(find.byKey(const Key('session-set-cancel')));
    await settle(t);
    expect(find.text('기록한 1세트가 지워져요.'), findsOneWidget);

    // 취소(돌아가기)하면 그대로 남는다.
    await t.tap(find.text('취소'));
    await settle(t);
    expect(await h.sessions.watchActiveSession().first, isNotNull);

    await t.tap(find.byKey(const Key('session-set-cancel')));
    await settle(t);
    await t.tap(find.byKey(const Key('session-cancel-confirm')));
    await settle(t, 10);
    expect(await h.sessions.watchActiveSession().first, isNull);
    expect(find.byKey(const Key('add-exercise')), findsNothing);
    expect(find.byKey(const Key('home-start')), findsOneWidget);
  });

  testWidgets('큰 글씨(2.0)에서 앱바와 시트가 넘치지 않는다', (t) async {
    final e = env.AppEnv();
    final s = await e.sessions.startSession(tz: 'Asia/Seoul');
    final se = await e.sessions.addExercise(s.id, env.squat.id);
    await e.sessions.addSet(
      se.id,
      const WorkoutSet(id: 'x', position: 0, weightKg: 100, reps: 5),
    );
    await e.pump(
      t,
      initial: Routes.session,
      size: const Size(360, 640),
      textScale: 2.0,
    );
    expect(t.takeException(), isNull);
    final more = find.byKey(const Key('session-more'));
    expect(more, findsOneWidget);
    expect(t.getSize(more).width, greaterThanOrEqualTo(48));
    expect(find.byKey(const Key('end-session')), findsOneWidget);
    await t.tap(more);
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('session-set-cancel')), findsOneWidget);
  });
}
