// v1.2 3차: 계획 → 로컬 세션(drift). 안 고른 슬롯은 빠지고, 시간·총 반복 목표는 기기에 저장된다(서버로는 안 간다).
import 'package:drift/native.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/ids.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

void main() {
  late AppDatabase db;
  late DriftSessionRepository sessions;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    sessions = DriftSessionRepository(db, SpySync(), clock: () => DateTime.utc(2026, 11, 30, 9));
  });
  tearDown(() => db.close());

  PlannedSet set(String key, {int reps = 0, int? dur, int? durMax, TotalReps? total}) => PlannedSet(
    plannedSetKey: key,
    targetReps: reps,
    isAmrap: false,
    isWarmup: false,
    targetDurationSec: dur,
    targetDurationMaxSec: durMax,
    totalReps: total,
  );

  test('안 고른 슬롯은 세션에서 빠지고, 시간·총 반복 목표는 저장되며 횟수는 미리 채우지 않는다', () async {
    final plan = PlannedWorkout(
      instanceId: 'i1',
      planSeq: 1,
      dayIndex: 0,
      dayKey: 'A',
      dayName: 'A',
      week: 1,
      cycle: 1,
      exercises: [
        PlannedExercise(key: 'pull1', accessory: true, slot: const PlannedSlot(label: '당기기'), sets: [set('A.0.0', reps: 8)]),
        PlannedExercise(
          key: 'plank',
          exerciseId: newId(),
          accessory: false,
          sets: [set('A.1.0', dur: 30, durMax: 45)],
        ),
        PlannedExercise(
          key: 'row',
          exerciseId: newId(),
          accessory: false,
          sets: [set('A.2.0', reps: 50, total: const TotalReps(min: 50, max: 100))],
        ),
      ],
    );
    // 외래키는 쓰지 않는 로컬 스키마라 종목 행 없이도 저장된다.
    final s = await sessions.startSession(tz: 'Asia/Seoul', plan: plan);
    final got = (await sessions.watchSession(s.id).first)!;
    expect(got.exercises.map((e) => e.liftKey), ['plank', 'row']);
    final timed = got.exercises[0].sets.single;
    expect((timed.targetDurationSec, timed.targetDurationMaxSec, timed.reps), (30, 45, null));
    final total = got.exercises[1].sets.single;
    expect((total.totalRepsMin, total.totalRepsMax, total.reps, total.targetReps), (50, 100, null, 50));
    expect(timed.isTimedTarget, isTrue);
    expect(total.isTotalReps, isTrue);

    // v1.2 W1: 서버로 가는 payload 에 시간·총 반복 목표가 실린다
    expect(timed.toJson()['targetDurationSec'], 30);
    expect(timed.toJson()['targetDurationMaxSec'], 45);
    expect(total.toJson()['totalRepsMin'], 50);
    expect(total.toJson()['totalRepsMax'], 100);

    // 기록(durationSec)을 쓰면 목표는 그대로 남는다
    await sessions.updateSet(timed.copyWith(durationSec: () => 48));
    final after = (await sessions.watchSession(s.id).first)!.exercises[0].sets.single;
    expect((after.durationSec, after.targetDurationSec), (48, 30));
  });
}
