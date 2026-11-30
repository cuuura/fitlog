import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/home/plan_card_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

Exercise _ex(String id, Muscle p, [List<Muscle> sec = const []]) => Exercise(
  id: id,
  nameKo: id,
  type: ExerciseType.BARBELL,
  primaryMuscle: p,
  secondaryMuscles: sec,
  builtIn: true,
  updatedAt: DateTime.utc(2026),
);

PlannedExercise _pe(String id, int sets, {int warmups = 0}) => PlannedExercise(
  key: id,
  exerciseId: id,
  accessory: false,
  sets: [
    for (var i = 0; i < warmups + sets; i++)
      PlannedSet(plannedSetKey: '$id.$i', targetReps: 5, targetWeightKg: 50, isAmrap: false, isWarmup: i < warmups),
  ],
);

PlannedWorkout _plan(List<PlannedExercise> exs) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: 2,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 1,
  cycle: 1,
  confirmed: true,
  exercises: exs,
);

void main() {
  test('daysSince: 오늘 0, 어제 1, 미래는 0', () {
    final today = DateTime(2026, 11, 26);
    expect(daysSince(DateTime(2026, 11, 26, 23), today), 0);
    expect(daysSince(DateTime(2026, 11, 25, 1), today), 1);
    expect(daysSince(DateTime(2026, 11, 20), today), 6);
    expect(daysSince(DateTime(2026, 11, 28), today), 0);
  });

  test('topMuscles: 주동근 1, 보조 0.5 세트 가중, 워밍업 제외, 상위 3개', () {
    final ex = {
      'a': _ex('a', Muscle.CHEST, [Muscle.TRICEPS, Muscle.SHOULDERS]),
      'b': _ex('b', Muscle.TRICEPS),
      'c': _ex('c', Muscle.LATS, [Muscle.BICEPS]),
      'd': _ex('d', Muscle.ABS),
    };
    // CHEST 4, TRICEPS 2+3=5, SHOULDERS 2, LATS 3, BICEPS 1.5, ABS 1(워밍업 5개는 제외)
    final r = topMuscles([_pe('a', 4), _pe('b', 3), _pe('c', 3), _pe('d', 1, warmups: 5)], ex);
    expect(r, [Muscle.TRICEPS, Muscle.CHEST, Muscle.LATS]);
  });

  test('topMuscles: 같은 점수는 먼저 나온 근육, 모르는 종목·빈 슬롯은 건너뜀', () {
    final ex = {'a': _ex('a', Muscle.QUADS), 'b': _ex('b', Muscle.CHEST)};
    final slot = PlannedExercise(key: 's', exerciseId: null, accessory: false, sets: const []);
    expect(topMuscles([slot, _pe('zzz', 3), _pe('a', 3), _pe('b', 3)], ex), [Muscle.QUADS, Muscle.CHEST]);
    expect(topMuscles(const [], ex), isEmpty);
  });

  group('홈 프로그램 카드', () {
    Future<Harness> setup(WidgetTester t, {int? endedDaysAgo}) async {
      final squat2 = _ex('ex-squat', Muscle.QUADS, [Muscle.GLUTES]);
      final h = Harness(seed: [squat2, dbPress]);
      h.programs.instances['i1'] = Instance(
        id: 'i1',
        programId: 'p1',
        name: 'GZCLP',
        status: InstanceStatus.ACTIVE,
        skipPolicy: SkipPolicy.SHIFT,
        startDate: DateTime(2026, 11, 1),
        state: const InstanceState(week: 1, cycle: 1, seq: 1),
      );
      h.programs.programs['p1'] = Program(
        id: 'p1',
        name: 'GZCLP',
        description: '',
        builtIn: true,
        dayCount: 1,
        definition: {'schemaVersion': 1, 'name': 'GZCLP', 'lifts': <String, Object?>{}, 'days': <Object?>[]},
      );
      h.programs.plans['i1'] = [
        _plan([_pe('ex-squat', 3), _pe('ex-dbpress', 2)]),
      ];
      await h.planCache.refresh();
      if (endedDaysAgo != null) {
        final base = h.now;
        h.now = base.subtract(Duration(days: endedDaysAgo));
        final s = await h.sessions.startSession(tz: 'Asia/Seoul', plan: _plan([_pe('ex-squat', 1)]));
        await h.sessions.endSession(s.id);
        h.now = base;
      }
      await h.pump(t);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      return h;
    }

    testWidgets('마지막 수행이 있으면 "마지막 N일 전 · 근육" 한 줄', (t) async {
      await setup(t, endedDaysAgo: 3);
      final txt = t.widget<Text>(find.byKey(const Key('plan-info-i1'))).data!;
      expect(txt, '마지막 3일 전 · 대퇴사두 · 가슴 · 둔근');
    });

    testWidgets('어제 표기', (t) async {
      await setup(t, endedDaysAgo: 1);
      expect(t.widget<Text>(find.byKey(const Key('plan-info-i1'))).data, startsWith('마지막 어제 · '));
    });

    testWidgets('수행 기록이 없으면 마지막 부분 생략, 근육만', (t) async {
      await setup(t);
      expect(t.widget<Text>(find.byKey(const Key('plan-info-i1'))).data, '대퇴사두 · 가슴 · 둔근');
    });
  });
}
