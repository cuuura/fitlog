import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/muscle_sets.dart';
import '../../data/providers.dart';
import '../session/session_controller.dart' show exerciseMapProvider;

/// 근육 회복 3단계(퍼센트 없음). 기록만으로 기기에서 추정한다.
enum RecoveryLevel { recovered, tomorrow, dayAfter }

/// 이 기간(시간)보다 오래된 자극은 카드에 올리지 않는다.
const kRecoveryWindow = Duration(days: 7);

/// 최근 컨디션 줄에 올리는 기간.
const kConditionWindow = Duration(days: 14);

/// 한 번의 운동에서 받은 자극(가중 세트 수)으로 정한 회복 필요 시간.
/// 4세트 미만 24시간, 10세트 미만 48시간, 그 이상 72시간.
Duration recoveryNeed(double sets) =>
    Duration(hours: sets < 4 ? 24 : (sets < 10 ? 48 : 72));

/// 같은 운동으로 묶는 간격: 마지막 자극에서 이만큼 안에 있는 세트를 한 번의 자극으로 센다.
const kRecoveryBout = Duration(hours: 12);

class MuscleRecovery {
  const MuscleRecovery({
    required this.muscle,
    required this.level,
    required this.lastAt,
    required this.sets,
  });
  final Muscle muscle;
  final RecoveryLevel level;
  final DateTime lastAt;

  /// 마지막 자극 때의 가중 세트 수(주동근 1, 보조근 0.5).
  final double sets;
}

class RecentCondition {
  const RecentCondition({required this.readiness, required this.at});
  final Readiness readiness;
  final DateTime at;
}

class RecoverySummary {
  const RecoverySummary({this.muscles = const [], this.condition});
  final List<MuscleRecovery> muscles;
  final RecentCondition? condition;

  /// 아무 기록도 없으면 카드를 숨긴다.
  bool get isEmpty => muscles.isEmpty && condition == null;

  List<MuscleRecovery> at(RecoveryLevel l) => [
    for (final m in muscles)
      if (m.level == l) m,
  ];
}

bool _counts(WorkoutSet s) =>
    !s.isWarmup &&
    s.completedAt != null &&
    ((s.reps ?? 0) > 0 || (s.durationSec ?? 0) > 0);

/// 끝낸 세션들로 부위별 회복 단계를 추정한다. [now]는 UTC로 넘기는 현재 시각(테스트는 고정 시계).
RecoverySummary computeRecovery(
  Iterable<Session> finished,
  Map<String, Exercise> exercises,
  DateTime now,
) {
  final nowUtc = now.toUtc();
  final cutoff = nowUtc.subtract(kRecoveryWindow);
  // 근육 -> (시각, 가중 세트) 자극 목록
  final events = <Muscle, List<(DateTime, double)>>{};
  RecentCondition? condition;
  for (final s in finished) {
    final end = s.endedAt;
    if (end == null) continue;
    final r = s.readiness;
    if (r != null &&
        !r.isEmpty &&
        !end.isBefore(nowUtc.subtract(kConditionWindow)) &&
        (condition == null || end.isAfter(condition.at))) {
      condition = RecentCondition(readiness: r, at: end);
    }
    for (final se in s.exercises) {
      final ex = exercises[se.exerciseId];
      if (ex == null) continue;
      for (final set in se.sets) {
        if (!_counts(set)) continue;
        final at = (set.completedAt ?? end).toUtc();
        if (at.isBefore(cutoff) || at.isAfter(nowUtc)) continue;
        for (final e in muscleSets([muscleSetItem(ex, 1)]).entries) {
          if (e.key == Muscle.FULL_BODY || e.key == Muscle.CARDIO) continue;
          (events[e.key] ??= []).add((at, e.value));
        }
      }
    }
  }
  final out = <MuscleRecovery>[];
  for (final e in events.entries) {
    var last = e.value.first.$1;
    for (final x in e.value) {
      if (x.$1.isAfter(last)) last = x.$1;
    }
    final bout = last.subtract(kRecoveryBout);
    var sets = 0.0;
    for (final x in e.value) {
      if (!x.$1.isBefore(bout)) sets += x.$2;
    }
    final remaining = last.add(recoveryNeed(sets)).difference(nowUtc);
    final level = remaining <= Duration.zero
        ? RecoveryLevel.recovered
        : (remaining <= const Duration(hours: 24)
              ? RecoveryLevel.tomorrow
              : RecoveryLevel.dayAfter);
    out.add(
      MuscleRecovery(muscle: e.key, level: level, lastAt: last, sets: sets),
    );
  }
  out.sort((a, b) {
    final c = b.level.index.compareTo(a.level.index);
    if (c != 0) return c;
    final d = b.sets.compareTo(a.sets);
    return d != 0 ? d : a.muscle.index.compareTo(b.muscle.index);
  });
  return RecoverySummary(muscles: out, condition: condition);
}

/// 홈 근육 회복 카드 데이터. 세션이 바뀌면 다시 계산한다.
final recoverySummaryProvider = Provider<RecoverySummary>((ref) {
  final sessions =
      ref.watch(_finishedSessionsProvider).value ?? const <Session>[];
  final exercises =
      ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
  final now = ref.watch(clockProvider)();
  return computeRecovery(sessions, exercises, now);
});

final _finishedSessionsProvider = StreamProvider<List<Session>>(
  (ref) => ref.watch(sessionRepositoryProvider).watchFinishedSessions(),
);
