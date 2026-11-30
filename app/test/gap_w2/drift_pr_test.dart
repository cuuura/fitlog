import 'package:drift/native.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/ids.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

void main() {
  late AppDatabase db;
  late DriftSessionRepository sessions;
  var now = t(0);

  setUp(() {
    now = t(0);
    db = AppDatabase(NativeDatabase.memory());
    sessions = DriftSessionRepository(db, SpySync(), clock: () => now);
  });
  tearDown(() => db.close());

  Future<String> run(double kg, int reps, {bool warmup = false, bool done = true}) async {
    now = now.add(const Duration(days: 1));
    final s = await sessions.startSession(tz: 'Asia/Seoul');
    final se = await sessions.addExercise(s.id, 'ex-1');
    await sessions.addSet(
      se.id,
      WorkoutSet(id: newId(), position: 0, weightKg: kg, reps: reps, isWarmup: warmup, completedAt: done ? now : null),
    );
    await sessions.endSession(s.id);
    return s.id;
  }

  test('watchPrCounts follows the server rule on the local database', () async {
    final a = await run(100, 5);
    final b = await run(100, 5);
    final c = await run(110, 5);
    final w = await run(200, 5, warmup: true); // 워밍업은 제외
    final u = await run(300, 5, done: false); // 미완료는 제외
    final r = await sessions.watchPrCounts(E1rmFormula.EPLEY).first;
    expect(r, {a: 1, c: 1});
    expect(r.containsKey(b) || r.containsKey(w) || r.containsKey(u), isFalse);
  });

  test('deleted session is not a baseline', () async {
    final a = await run(120, 5);
    final b = await run(100, 5);
    await sessions.deleteSession(a);
    final r = await sessions.watchPrCounts(E1rmFormula.EPLEY).first;
    expect(r, {b: 1});
  });
}
