// W1 공통 계산: 부위별 세트(주동근 1·보조근 0.5)와 홈 근육 회복 3단계(고정 시계).
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/muscle_sets.dart';
import 'package:fitlog/features/home/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

Exercise _ex(String id, Muscle primary, [List<Muscle> secondary = const []]) => Exercise(
  id: id,
  nameKo: id,
  type: ExerciseType.BARBELL,
  primaryMuscle: primary,
  secondaryMuscles: secondary,
  builtIn: true,
  updatedAt: DateTime.utc(2026),
);

final _bench = _ex('bench', Muscle.CHEST, [Muscle.TRICEPS, Muscle.SHOULDERS, Muscle.TRICEPS]);
final _squat = _ex('squat', Muscle.QUADS, [Muscle.GLUTES, Muscle.QUADS]);
final _row = _ex('row', Muscle.LATS);
final _ex2 = {for (final e in [_bench, _squat, _row]) e.id: e};

Session _session(
  String id,
  DateTime end,
  String exerciseId,
  int sets, {
  Readiness? readiness,
  bool warmup = false,
  DateTime? completedAt,
}) => Session(
  id: id,
  startedAt: end.subtract(const Duration(hours: 1)),
  endedAt: end,
  tz: 'Asia/Seoul',
  readiness: readiness,
  exercises: [
    SessionExercise(
      id: 'se-$id',
      exerciseId: exerciseId,
      position: 0,
      sets: [
        for (var i = 0; i < sets; i++)
          WorkoutSet(
            id: '$id-$i',
            position: i,
            isWarmup: warmup,
            weightKg: 100,
            reps: 5,
            completedAt: completedAt ?? end.subtract(const Duration(minutes: 5)),
          ),
      ],
    ),
  ],
);

void main() {
  group('muscleSets', () {
    test('주동근 1, 보조근 0.5(보조근 중복·주동근과 같은 보조근은 한 번만/안 센다)', () {
      final m = muscleSets([muscleSetItem(_bench, 3), muscleSetItem(_squat, 2)]);
      expect(m[Muscle.CHEST], 3);
      expect(m[Muscle.TRICEPS], 1.5);
      expect(m[Muscle.SHOULDERS], 1.5);
      expect(m[Muscle.QUADS], 2);
      expect(m[Muscle.GLUTES], 1);
      expect(m.length, 5);
    });

    test('세트가 0 이하면 아무것도 더하지 않고, 같은 부위는 합친다', () {
      final m = muscleSets([muscleSetItem(_bench, 0), muscleSetItem(_bench, 2), muscleSetItem(_bench, 1)]);
      expect(m[Muscle.CHEST], 3);
      expect(muscleSets([muscleSetItem(_squat, 0)]), isEmpty);
    });

    test('topMuscleSets: 점수 내림차순, 같으면 먼저 나온 순, 개수 제한', () {
      final m = muscleSets([muscleSetItem(_bench, 4), muscleSetItem(_squat, 2)]);
      // CHEST 4, QUADS 2, TRICEPS 2, SHOULDERS 2, GLUTES 1
      expect(topMuscleSets(m, limit: 3).map((e) => e.key), [Muscle.CHEST, Muscle.TRICEPS, Muscle.SHOULDERS]);
      expect(topMuscleSets(m).length, 5);
    });
  });

  group('computeRecovery(고정 시계)', () {
    final now = DateTime.utc(2026, 11, 30, 9);

    MuscleRecovery? rec(RecoverySummary r, Muscle m) {
      for (final x in r.muscles) {
        if (x.muscle == m) return x;
      }
      return null;
    }

    test('필요 시간: 4세트 미만 24h, 10세트 미만 48h, 그 이상 72h', () {
      expect(recoveryNeed(3.5), const Duration(hours: 24));
      expect(recoveryNeed(4), const Duration(hours: 48));
      expect(recoveryNeed(9.5), const Duration(hours: 48));
      expect(recoveryNeed(10), const Duration(hours: 72));
    });

    test('3단계: 회복됨 / 내일 / 모레', () {
      final r = computeRecovery(
        [
          // 가슴 5세트, 어제 같은 시각(24시간 전): 48h 필요 -> 24h 남음 -> 내일
          _session('a', now.subtract(const Duration(hours: 24)), 'bench', 5),
          // 스쿼트 12세트, 12시간 전: 72h 필요 -> 60h 남음 -> 모레
          _session('b', now.subtract(const Duration(hours: 12)), 'squat', 12),
          // 등(광배) 4세트, 5일 전: 48h 필요 -> 이미 지남 -> 회복됨
          _session('c', now.subtract(const Duration(days: 5)), 'row', 4),
        ],
        _ex2,
        now,
      );
      expect(rec(r, Muscle.CHEST)!.level, RecoveryLevel.tomorrow);
      expect(rec(r, Muscle.QUADS)!.level, RecoveryLevel.dayAfter);
      expect(rec(r, Muscle.LATS)!.level, RecoveryLevel.recovered);
    });

    test('보조근만 받은 부위는 세트가 적어 더 빨리 회복된다', () {
      final r = computeRecovery([_session('a', now.subtract(const Duration(hours: 24)), 'bench', 5)], _ex2, now);
      // 가슴 5세트 -> 48h 필요 -> 내일. 삼두·어깨 2.5세트 -> 24h 필요, 24h 지났으니 회복됨.
      expect(rec(r, Muscle.CHEST)!.level, RecoveryLevel.tomorrow);
      expect(rec(r, Muscle.TRICEPS)!.level, RecoveryLevel.recovered);
      expect(rec(r, Muscle.SHOULDERS)!.level, RecoveryLevel.recovered);
    });

    test('큰 자극은 모레, 오래된 자극은 회복됨, 7일 넘으면 빠진다', () {
      final r = computeRecovery(
        [
          _session('b', now.subtract(const Duration(hours: 12)), 'squat', 12),
          _session('old', now.subtract(const Duration(days: 8)), 'bench', 5),
        ],
        _ex2,
        now,
      );
      expect(rec(r, Muscle.QUADS)!.level, RecoveryLevel.dayAfter);
      expect(rec(r, Muscle.QUADS)!.sets, 12);
      expect(rec(r, Muscle.GLUTES)!.level, RecoveryLevel.dayAfter); // 6세트 -> 48h 필요, 12h 지남 -> 36h 남음
      expect(rec(r, Muscle.CHEST), isNull);
      expect(r.at(RecoveryLevel.dayAfter).map((m) => m.muscle), contains(Muscle.QUADS));
    });

    test('시계를 뒤로 가면 같은 기록이 회복됨으로 바뀐다', () {
      final s = [_session('a', now.subtract(const Duration(hours: 24)), 'bench', 5)];
      expect(rec(computeRecovery(s, _ex2, now), Muscle.CHEST)!.level, RecoveryLevel.tomorrow);
      expect(
        rec(computeRecovery(s, _ex2, now.add(const Duration(hours: 24))), Muscle.CHEST)!.level,
        RecoveryLevel.recovered,
      );
    });

    test('워밍업·미완료 세트와 기록 없는 종목은 세지 않고, 기록이 없으면 비어 있다', () {
      final warm = _session('w', now.subtract(const Duration(hours: 2)), 'bench', 5, warmup: true);
      final unknown = _session('u', now.subtract(const Duration(hours: 2)), 'nope', 5);
      expect(computeRecovery([warm, unknown], _ex2, now).isEmpty, isTrue);
      expect(computeRecovery(const [], _ex2, now).isEmpty, isTrue);
    });

    test('최근 컨디션: 가장 늦게 끝난 입력 있는 세션, 14일이 지나면 안 보인다', () {
      const old = Readiness(sleep: 2);
      const fresh = Readiness(sleep: 4, energy: 3, soreness: 2);
      final r = computeRecovery(
        [
          _session('a', now.subtract(const Duration(days: 3)), 'bench', 3, readiness: old),
          _session('b', now.subtract(const Duration(days: 1)), 'bench', 3, readiness: fresh),
          _session('c', now.subtract(const Duration(hours: 5)), 'bench', 3),
        ],
        _ex2,
        now,
      );
      expect(r.condition!.readiness, fresh);
      expect(r.condition!.at, now.subtract(const Duration(days: 1)));
      final stale = computeRecovery(
        [_session('x', now.subtract(const Duration(days: 15)), 'bench', 3, readiness: fresh)],
        _ex2,
        now,
      );
      expect(stale.condition, isNull);
    });
  });
}
