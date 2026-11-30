// v1.2 2차: 목표 RPE(workout_sets.target_rpe)는 시작 때 계획에서 복사되고, 서버에서 받은(목표 RPE를 모르는
// 구버전 서버) 세트가 덮어써도 지워지지 않는다. v1.2 W1부터 동기화 payload에도 실린다.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

void main() {
  late AppDatabase db;
  late DriftSessionRepository sessions;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    sessions = DriftSessionRepository(db, SpySync(), clock: () => t(0));
  });
  tearDown(() => db.close());

  PlannedWorkout plan() => PlannedWorkout(
    instanceId: 'i1',
    planSeq: 1,
    dayIndex: 0,
    dayKey: 'A',
    dayName: 'A',
    week: 1,
    cycle: 1,
    confirmed: true,
    exercises: [
      PlannedExercise(
        key: 'squat',
        exerciseId: 'ex-squat',
        accessory: false,
        sets: [
          const PlannedSet(plannedSetKey: 'A.0.0', targetReps: 5, targetWeightKg: 100, isAmrap: false, isWarmup: false, targetRpe: 8),
          const PlannedSet(plannedSetKey: 'A.0.1', targetReps: 5, targetWeightKg: 90, isAmrap: false, isWarmup: false),
        ],
      ),
    ],
  );

  test('계획의 targetRpe가 세트에 복사되고, 고치거나 다시 읽어도 유지된다', () async {
    await db.into(db.exercises).insert(
      ExercisesCompanion.insert(
        id: 'ex-squat',
        nameKo: '스쿼트',
        type: 'BARBELL',
        primaryMuscle: 'QUADS',
        builtIn: const Value(true),
        updatedAt: t(0),
      ),
    );
    final s = await sessions.startSession(tz: 'Asia/Seoul', plan: plan());
    final sets = s.exercises.single.sets;
    expect(sets[0].targetRpe, 8);
    expect(sets[1].targetRpe, isNull);

    await sessions.updateSet(sets[0].copyWith(reps: () => 4));
    final again = (await sessions.watchSession(s.id).first)!.exercises.single.sets;
    expect(again[0].reps, 4);
    expect(again[0].targetRpe, 8);

    // 서버에서 받은 같은 세트(targetRpe 없음)로 덮어써도 로컬 값은 남는다.
    final fromServer = WorkoutSet.fromJson({...again[0].toJson(), 'reps': 5});
    await db.into(db.workoutSets).insertOnConflictUpdate(
      setCompanion(fromServer, sessionExerciseId: s.exercises.single.id, updatedAt: t(5)),
    );
    final after = (await sessions.watchSession(s.id).first)!.exercises.single.sets;
    expect(after[0].reps, 5);
    expect(after[0].targetRpe, 8);

    // v1.2 W1: 동기화로 나가는 payload에는 실린다(다른 기기에서도 'RPE 8' 칩이 나오게).
    expect(after[0].toJson()['targetRpe'], 8);
    final outbox = await db.select(db.outbox).get();
    expect(outbox.where((o) => (o.payload ?? '').contains('"targetRpe":8')), isNotEmpty);

    // 서버가 값을 돌려주면(다른 기기에서 받은 세트) 그 값을 쓴다.
    final other = WorkoutSet.fromJson({...again[0].toJson(), 'targetRpe': 9});
    await db.into(db.workoutSets).insertOnConflictUpdate(
      setCompanion(other, sessionExerciseId: s.exercises.single.id, updatedAt: t(6)),
    );
    expect((await sessions.watchSession(s.id).first)!.exercises.single.sets[0].targetRpe, 9);
  });
}
