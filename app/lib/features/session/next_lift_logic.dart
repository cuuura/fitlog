// 세션 요약의 "오늘 한 종목의 다음 무게": 오늘 한 프로그램 종목마다, 앞으로 예정된 회차 중
// 같은 종목(lift 키, 없으면 exerciseId)이 처음 나오는 회차의 계획 무게를 찾는다. 순수 함수.
import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import 'plan_logic.dart' show topWeight;

/// 오늘 한 세트 하나(가장 무거운 작업 세트).
typedef TopSet = ({double? weightKg, int reps});

/// 다음 회차에서 이 종목의 계획 값.
class NextLift {
  const NextLift({required this.plan, required this.exercise, required this.weightKg, required this.reps, required this.repsMax, required this.amrap});
  final PlannedWorkout plan;
  final PlannedExercise exercise;
  final double? weightKg;
  final int? reps;
  final int? repsMax;
  final bool amrap;
}

/// 오늘 한 종목 한 줄.
class LiftOutcome {
  const LiftOutcome({required this.exerciseId, required this.liftKey, required this.today, required this.next});
  final String exerciseId;
  final String? liftKey;
  final TopSet today;

  /// null이면 살펴본 예정 회차에 같은 종목이 없다("예정 없음").
  final NextLift? next;
  String get id => liftKey ?? exerciseId;
}

/// 완료한 작업 세트(워밍업 제외) 중 가장 무거운(같으면 횟수 많은) 세트. 없으면 null.
TopSet? todayTopSet(SessionExercise se) {
  TopSet? best;
  for (final s in se.sets) {
    if (!s.isCompleted || s.isWarmup || s.reps == null) continue;
    final w = s.weightKg;
    final cand = (weightKg: w, reps: s.reps!);
    if (best == null) {
      best = cand;
      continue;
    }
    final bw = best.weightKg ?? -1, cw = w ?? -1;
    if (cw > bw || (cw == bw && cand.reps > best.reps)) best = cand;
  }
  return best;
}

bool _sameLift(SessionExercise se, PlannedExercise e) {
  if (e.exerciseId == null) return false;
  if (se.liftKey != null) return e.key == se.liftKey;
  return e.exerciseId == se.exerciseId;
}

/// [upcoming]은 가까운 회차부터. 오늘 한 보조 종목·프로그램 밖 종목(liftKey 없음 포함 시 exerciseId로 대조)은
/// 보조가 아닌 것만 본다. 같은 lift가 두 번 이상 나왔으면 한 줄로 합친다.
List<LiftOutcome> nextLiftOutcomes(Session session, List<PlannedWorkout> upcoming) {
  final out = <LiftOutcome>[];
  final seen = <String>{};
  for (final se in session.exercises) {
    if (se.accessory) continue;
    final top = todayTopSet(se);
    if (top == null) continue;
    final id = se.liftKey ?? se.exerciseId;
    if (!seen.add(id)) continue;
    NextLift? next;
    for (final p in upcoming) {
      PlannedExercise? hit;
      for (final e in p.exercises) {
        if (_sameLift(se, e) && !e.accessory) {
          hit = e;
          break;
        }
      }
      if (hit == null) continue;
      final w = topWeight(hit);
      final work = hit.sets.where((s) => !s.isWarmup).toList();
      PlannedSet? ref;
      for (final s in work) {
        if (w != null && s.targetWeightKg == w) ref = s;
      }
      ref ??= work.isEmpty ? null : work.last;
      next = NextLift(
        plan: p,
        exercise: hit,
        weightKg: w,
        reps: ref?.targetReps,
        repsMax: ref?.targetRepsMax,
        amrap: ref?.isAmrap ?? false,
      );
      break;
    }
    out.add(LiftOutcome(exerciseId: se.exerciseId, liftKey: se.liftKey, today: top, next: next));
  }
  return out;
}

/// 다음 무게 변화: 1 올림, -1 내림, 0 같음, null 비교 불가.
int? weightTrend(double? today, double? next) {
  if (today == null || next == null) return null;
  final d = next - today;
  if (d.abs() < 1e-9) return 0;
  return d > 0 ? 1 : -1;
}
