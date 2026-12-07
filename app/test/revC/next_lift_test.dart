// 세션 요약 "오늘 한 종목의 다음 무게": lift 키로 앞으로의 회차에서 같은 종목을 찾는다.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/session/next_lift_logic.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedSet ps(int i, double kg, {bool warmup = false, int reps = 5}) =>
    PlannedSet(plannedSetKey: 'k$i', targetReps: reps, targetWeightKg: kg, isAmrap: false, isWarmup: warmup);

PlannedWorkout plan(int seq, String day, List<PlannedExercise> ex, {DateTime? date}) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: seq,
  dayIndex: seq,
  dayKey: day,
  dayName: day,
  week: 1,
  cycle: 1,
  scheduledDate: date,
  confirmed: true,
  exercises: ex,
);

SessionExercise se(String exId, String? lift, List<WorkoutSet> sets, {bool acc = false}) =>
    SessionExercise(id: 'se-$exId', exerciseId: exId, position: 0, sets: sets, liftKey: lift, accessory: acc);

WorkoutSet done(double kg, int reps, {bool warmup = false}) => WorkoutSet(
  id: 'w$kg$reps$warmup',
  position: 0,
  weightKg: kg,
  reps: reps,
  completedAt: DateTime.utc(2026, 12, 7),
  isWarmup: warmup,
);

Session session(List<SessionExercise> ex) =>
    Session(id: 's', startedAt: DateTime.utc(2026, 12, 7), tz: 'Asia/Seoul', exercises: ex, programInstanceId: 'i1');

void main() {
  test('오늘 한 상체 종목은 같은 lift 가 나오는 다음 회차에서 찾고, 하체 회차는 건너뛴다', () {
    final upcoming = [
      plan(2, '하체', [PlannedExercise(key: 'squat', exerciseId: 'sq', accessory: false, sets: [ps(0, 100)])]),
      plan(3, '상체', [PlannedExercise(key: 'bench', exerciseId: 'bp', accessory: false, sets: [ps(0, 62.5)])],
          date: DateTime(2026, 12, 14)),
    ];
    final out = nextLiftOutcomes(session([se('bp', 'bench', [done(60, 5)])]), upcoming);
    expect(out, hasLength(1));
    expect(out.single.today.weightKg, 60);
    expect(out.single.next!.plan.planSeq, 3);
    expect(out.single.next!.weightKg, 62.5);
    expect(weightTrend(60, 62.5), 1);
    expect(weightTrend(60, 57.5), -1);
    expect(weightTrend(60, 60), 0);
  });

  test('window 안에 같은 종목이 없으면 next 가 null(예정 없음)', () {
    final upcoming = [plan(2, '하체', [PlannedExercise(key: 'squat', exerciseId: 'sq', accessory: false, sets: [ps(0, 100)])])];
    final out = nextLiftOutcomes(session([se('bp', 'bench', [done(60, 5)])]), upcoming);
    expect(out.single.next, isNull);
  });

  test('liftKey 가 없으면 exerciseId 로, 보조·워밍업·미완료는 제외하고 가장 무거운 세트가 오늘 값', () {
    final upcoming = [plan(2, 'A', [PlannedExercise(key: 'x', exerciseId: 'bp', accessory: false, sets: [ps(0, 50), ps(1, 70)])])];
    final s = session([
      se('bp', null, [done(40, 10, warmup: true), done(60, 5), done(65, 3), const WorkoutSet(id: 'u', position: 3, weightKg: 90, reps: 1)]),
      se('curl', 'acc:curl', [done(10, 12)], acc: true),
    ]);
    final out = nextLiftOutcomes(s, upcoming);
    expect(out, hasLength(1));
    expect(out.single.today.weightKg, 65);
    expect(out.single.today.reps, 3);
    expect(out.single.next!.weightKg, 70);
  });
}
