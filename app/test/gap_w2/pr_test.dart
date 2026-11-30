import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/pr_calc.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/history/history_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

PrSet s(String sid, int day, String ex, double w, int reps) =>
    PrSet(sessionId: sid, startedAt: DateTime.utc(2026, 11, day), exerciseId: ex, weightKg: w, reps: reps);

void main() {
  group('prCountsBySession', () {
    test('first record is a PR, equal is not, heavier or higher e1rm is', () {
      final r = prCountsBySession([
        s('a', 1, 'sq', 100, 5), // 첫 기록
        s('b', 8, 'sq', 100, 5), // 같음
        s('c', 15, 'sq', 100, 6), // 무게 같고 e1RM 높음
        s('d', 22, 'sq', 90, 5), // 낮음
        s('e', 29, 'sq', 110, 1), // 무게 PR
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 1, 'c': 1, 'e': 1});
    });

    test('counts exercises per session, once even if weight and e1rm both rise', () {
      final r = prCountsBySession([
        s('a', 1, 'sq', 100, 5),
        s('a', 1, 'bp', 60, 5),
        s('b', 8, 'sq', 105, 5), // 무게+e1RM 둘 다
        s('b', 8, 'bp', 55, 5),
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 2, 'b': 1});
    });

    test('over 10 reps has no e1rm; same start time breaks ties by id', () {
      final r = prCountsBySession([
        s('a', 1, 'sq', 50, 15),
        s('b', 8, 'sq', 50, 20), // e1RM 없음, 무게 같음 -> PR 아님
        s('c', 15, 'sq', 55, 12),
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 1, 'c': 1});
      final t = prCountsBySession([s('y', 1, 'sq', 80, 5), s('x', 1, 'sq', 90, 5)], E1rmFormula.EPLEY);
      expect(t, {'x': 1}); // x 먼저(90) -> y 는 낮음
    });

    test('PrSet.from filters like the server', () {
      final d = DateTime.utc(2026);
      PrSet? f({bool warm = false, DateTime? done, double? w = 100, int? reps = 5}) => PrSet.from(
        sessionId: 's',
        startedAt: d,
        exerciseId: 'e',
        isWarmup: warm,
        completedAt: done,
        weightKg: w,
        reps: reps,
      );
      expect(f(done: d), isNotNull);
      expect(f(done: d, warm: true), isNull);
      expect(f(), isNull);
      expect(f(done: d, w: 0), isNull);
      expect(f(done: d, w: null), isNull);
      expect(f(done: d, reps: 0), isNull);
    });
  });

  group('widgets', () {
    Future<String> finished(Harness h, DateTime at, double kg, int reps) async {
      h.now = at.toUtc();
      final ses = await h.sessions.startSession(tz: 'Asia/Seoul');
      final se = await h.sessions.addExercise(ses.id, 'ex-squat');
      await h.sessions.addSet(
        se.id,
        WorkoutSet(id: 'w-${ses.id}', position: 0, weightKg: kg, reps: reps, completedAt: at.toUtc()),
      );
      await h.sessions.endSession(ses.id);
      return ses.id;
    }

    testWidgets('history row and week calendar show PR', (tester) async {
      final h = Harness(start: DateTime(2026, 11, 26, 9).toUtc());
      final first = await finished(h, DateTime(2026, 11, 23, 10), 100, 5); // PR
      final second = await finished(h, DateTime(2026, 11, 25, 10), 90, 5); // 낮음
      h.now = DateTime(2026, 11, 26, 9).toUtc();
      await h.pump(
        tester,
        initial: Routes.history,
        extraRoutes: [GoRoute(path: Routes.history, builder: (_, _) => const HistoryPage())],
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(Key('history-pr-$first')), findsOneWidget);
      expect(find.text('PR 1'), findsOneWidget);
      expect(find.byKey(Key('history-pr-$second')), findsNothing);
      expect(find.byKey(const Key('week-pr-2026-11-23')), findsOneWidget);
      expect(find.byKey(const Key('week-pr-2026-11-25')), findsNothing);
      expect(find.byKey(const Key('week-dot-2026-11-25')), findsOneWidget);
    });

    testWidgets('home recent tile shows PR for the latest session', (tester) async {
      final h = Harness(start: DateTime(2026, 11, 26, 9).toUtc());
      final id = await finished(h, DateTime(2026, 11, 25, 10), 100, 5);
      h.now = DateTime(2026, 11, 26, 9).toUtc();
      await h.pump(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(Key('home-pr-$id')), findsOneWidget);
    });
  });
}
