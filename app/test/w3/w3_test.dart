import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<Session> active(Harness h) => h.sessions.watchActiveSession().first.then((s) => s!);

/// 스쿼트 3세트: 워밍업(완료 40x5), 본 1(100x5 완료), 본 2(계획 105x4~6 미완).
Future<Session> seed(Harness h) async {
  final s = await h.sessions.startSession(tz: 'Asia/Seoul');
  final se = await h.sessions.addExercise(s.id, squat.id);
  await h.sessions.addSet(
    se.id,
    WorkoutSet(id: 'w', position: 0, isWarmup: true, weightKg: 40, reps: 5, completedAt: h.now),
  );
  await h.sessions.addSet(
    se.id,
    WorkoutSet(id: 'a', position: 1, weightKg: 100, reps: 5, completedAt: h.now, targetRestSec: 150),
  );
  await h.sessions.addSet(
    se.id,
    const WorkoutSet(
      id: 'b',
      position: 2,
      weightKg: 100,
      reps: 5,
      targetWeightKg: 105,
      targetReps: 4,
      targetRepsMax: 6,
    ),
  );
  return active(h);
}

final _editRoute = GoRoute(
  path: '/scheduled/:id/edit',
  builder: (_, s) => Scaffold(body: Text('edit-${s.pathParameters['id']}')),
);

void expectSaved(ScheduledWorkout w, String date) {
  expect(w.plannedDate, date);
  expect(w.items, hasLength(1));
  final it = w.items.single;
  expect(it.exerciseId, squat.id);
  expect(it.restSec, 150);
  expect(it.sets, hasLength(3));
  expect(it.sets[0].isWarmup, isTrue);
  expect(it.sets[0].targetWeightKg, 40);
  expect(it.sets[0].targetReps, 5);
  expect(it.sets[1].targetWeightKg, 100);
  expect(it.sets[1].targetReps, 5);
  // 안 한 세트는 계획 값.
  expect(it.sets[2].targetWeightKg, 105);
  expect(it.sets[2].targetReps, 4);
  expect(it.sets[2].targetRepsMax, 6);
}

void main() {
  testWidgets('H: 세션 상단 줄이 세트 완료에 따라 갱신된다', (t) async {
    final h = Harness();
    await seed(h);
    await h.pump(t, initial: Routes.session);
    await settle(t);
    String line() => (t.widget(find.byKey(const Key('session-summary-text'))) as Text).data!;
    expect(line(), '볼륨 500 kg · 2/3세트');
    final s = await active(h);
    final b = s.exercises.single.sets.last;
    await h.sessions.updateSet(b.copyWith(completedAt: () => h.now, reps: () => 4, weightKg: () => 105));
    await settle(t);
    expect(line(), '볼륨 920 kg · 3/3세트');
    expect(find.textContaining('kcal'), findsNothing);
  });

  testWidgets('I: 운동 중 설정 시트에서 예정 운동으로 저장(기본 내일) + 열기', (t) async {
    final h = Harness();
    await seed(h);
    await h.pump(t, initial: Routes.session, extraRoutes: [_editRoute]);
    await t.tap(find.byKey(const Key('session-more')));
    await settle(t);
    await t.tap(find.byKey(const Key('session-set-save-sched')));
    await settle(t);
    expect(find.text('2026-11-27'), findsOneWidget); // now = 2026-11-26 -> 내일
    await t.tap(find.byKey(const Key('sheet-submit')));
    await settle(t, 10);
    final all = await h.scheduled.watchBetween('2026-01-01', '2027-12-31').first;
    expect(all, hasLength(1));
    expectSaved(all.single, '2026-11-27');
    expect(find.text('열기'), findsOneWidget);
    await t.tap(find.text('열기'));
    await settle(t, 10);
    expect(find.text('edit-${all.single.id}'), findsOneWidget);
  });

  testWidgets('I: 날짜를 골라 지난 기록 상세에서 저장', (t) async {
    final h = Harness();
    final s = await seed(h);
    await h.sessions.endSession(s.id);
    await h.pump(t, initial: Routes.sessionDetail(s.id), extraRoutes: [_editRoute]);
    await settle(t);
    await t.tap(find.byType(PopupMenuButton<String>));
    await settle(t);
    await t.tap(find.byKey(const Key('detail-save-sched')));
    await settle(t);
    await t.tap(find.byKey(const Key('save-sched-date')));
    await settle(t);
    await t.tap(find.text('28'));
    await t.tap(find.text('확인'));
    await settle(t);
    await t.tap(find.byKey(const Key('sheet-submit')));
    await settle(t, 10);
    final all = await h.scheduled.watchBetween('2026-01-01', '2027-12-31').first;
    expect(all, hasLength(1));
    expect(all.single.title, isNotEmpty);
    expectSaved(all.single, '2026-11-28');
  });
}
