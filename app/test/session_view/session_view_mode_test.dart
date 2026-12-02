import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/session/session_view_mode.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b2/harness.dart';

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// 스쿼트(세트 2) · 벤치(세트 2) · 풀업(세트 1). 스쿼트 첫 세트만 완료.
Future<Harness> seed() async {
  final e = Harness();
  final s = await e.sessions.startSession(tz: 'Asia/Seoul');
  final a = await e.sessions.addExercise(s.id, squat.id);
  await e.sessions.addSet(a.id, WorkoutSet(id: 'a1', position: 0, weightKg: 100, reps: 5, completedAt: e.now));
  await e.sessions.addSet(a.id, const WorkoutSet(id: 'a2', position: 1, weightKg: 100, reps: 5));
  final b = await e.sessions.addExercise(s.id, dbPress.id);
  await e.sessions.addSet(b.id, const WorkoutSet(id: 'b1', position: 0, weightKg: 60, reps: 5));
  await e.sessions.addSet(b.id, const WorkoutSet(id: 'b2', position: 1, weightKg: 60, reps: 5));
  final c = await e.sessions.addExercise(s.id, pullUp.id);
  await e.sessions.addSet(c.id, const WorkoutSet(id: 'c1', position: 0, reps: 8));
  return e;
}

Future<void> pickMode(WidgetTester t, String label) async {
  await t.tap(find.byKey(const Key('session-more')));
  await settle(t);
  await t.tap(find.descendant(of: find.byKey(const Key('session-view-mode')), matching: find.text(label)));
  await settle(t);
}

Future<void> toSingle(WidgetTester t) async {
  await pickMode(t, '한 종목씩');
  await t.tapAt(const Offset(5, 5)); // 시트 닫기(스크림)
  await settle(t);
}

void main() {
  Future<Harness> open(WidgetTester t, {Size? size, double scale = 1.0}) async {
    final e = await seed();
    await e.pump(t, initial: Routes.session);
    if (size != null) {
      t.view.physicalSize = size;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(t);
    }
    return e;
  }

  testWidgets('기본은 목록: 모든 종목 카드가 보이고 보기 설정은 목록', (t) async {
    await open(t);
    expect(find.byKey(const Key('session-ex-position')), findsNothing);
    expect(find.text('스쿼트'), findsWidgets);
    expect(find.text('덤벨 프레스'), findsWidgets);
    await t.tap(find.byKey(const Key('session-more')));
    await settle(t);
    final sb = t.widget<SegmentedButton<SessionViewMode>>(find.byKey(const Key('session-view-mode')));
    expect(sb.selected, {SessionViewMode.list});
  });

  testWidgets('설정 시트에서 한 종목씩으로 바꾸면 현재 종목만 보이고 n / N', (t) async {
    final e = await open(t, size: const Size(360, 780));
    final ses = (await e.sessions.watchActiveSession().first)!;
    await toSingle(t);
    expect(find.text('1 / 3 · 스쿼트'), findsOneWidget);
    expect(find.byKey(Key('exercise-${ses.exercises[0].id}')), findsOneWidget);
    expect(find.byKey(Key('exercise-${ses.exercises[1].id}')), findsNothing);
    expect(find.byKey(Key('exercise-${ses.exercises[2].id}')), findsNothing);
    // 순서 변경 손잡이는 없다.
    expect(find.byKey(Key('drag-exercise-${ses.exercises[0].id}')), findsNothing);
    // 하단 독은 그대로.
    expect(find.byKey(const Key('complete-current')), findsOneWidget);
    expect(find.byKey(const Key('session-summary-line')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('다음/이전 버튼과 스와이프로 종목이 바뀐다', (t) async {
    final e = await open(t, size: const Size(360, 780));
    final ses = (await e.sessions.watchActiveSession().first)!;
    await toSingle(t);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('session-prev-ex'))).onPressed, isNull);

    await t.tap(find.byKey(const Key('session-next-ex')));
    await settle(t);
    expect(find.text('2 / 3 · 덤벨 프레스'), findsOneWidget);
    expect(find.byKey(Key('exercise-${ses.exercises[0].id}')), findsNothing);

    await t.drag(find.byKey(Key('exercise-title-${ses.exercises[1].id}')), const Offset(-300, 0));
    await settle(t);
    expect(find.text('3 / 3 · 풀업'), findsOneWidget);
    expect(t.widget<OutlinedButton>(find.byKey(const Key('session-next-ex'))).onPressed, isNull);

    await t.tap(find.byKey(const Key('session-prev-ex')));
    await settle(t);
    expect(find.text('2 / 3 · 덤벨 프레스'), findsOneWidget);
    await t.drag(find.byKey(Key('exercise-title-${ses.exercises[1].id}')), const Offset(300, 0));
    await settle(t);
    expect(find.text('1 / 3 · 스쿼트'), findsOneWidget);
  });

  testWidgets('세트 완료가 되고, 마지막 세트를 끝내도 자동으로 넘어가지 않으며 다음 버튼이 강조된다', (t) async {
    final e = await open(t);
    await toSingle(t);
    expect(find.byKey(const Key('session-next-ex')).evaluate().single.widget, isA<OutlinedButton>());
    await t.tap(find.byKey(const Key('complete-current')));
    await settle(t);
    final ses = (await e.sessions.watchActiveSession().first)!;
    expect(ses.exercises[0].sets.every((w) => w.isCompleted), isTrue);
    expect(find.text('1 / 3 · 스쿼트'), findsOneWidget);
    expect(find.byKey(const Key('session-next-ex')).evaluate().single.widget, isA<FilledButton>());
  });

  testWidgets('선택은 기기에 저장되고 다시 읽힌다', (t) async {
    SharedPreferences.setMockInitialValues({});
    await open(t);
    await toSingle(t);
    final p = await t.runAsync(SharedPreferences.getInstance);
    expect(p!.getString(sessionViewModeKey), 'single');
    // 같은 저장소를 쓰는 새 앱 실행에서도 한 종목씩.

    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(sessionViewModeProvider), SessionViewMode.list);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(c.read(sessionViewModeProvider), SessionViewMode.single);
  });

  testWidgets('360x780, 글자 1.3배에서 두 보기 모두 넘치지 않는다', (t) async {
    await open(t, size: const Size(360, 780), scale: 1.3);
    expect(t.takeException(), isNull);
    await toSingle(t);
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('session-prev-ex')), findsOneWidget);
    await t.tap(find.byKey(const Key('session-next-ex')));
    await settle(t);
    expect(t.takeException(), isNull);
    await pickMode(t, '목록');
    expect(t.takeException(), isNull);
  });
}
