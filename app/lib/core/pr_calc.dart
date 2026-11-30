// 세션별 PR 개수. 서버 statsProgress·countPrs(STA-3/4)와 같은 규칙의 순수 함수. contracts/v1.2/pr-display.md
import 'api/dto.dart' show E1rmFormula;
import 'one_rm_calc.dart';

/// PR 판정에 쓰는 끝낸 작업 세트 한 개(워밍업·값 없는 세트는 호출 쪽에서 거른다).
class PrSet {
  const PrSet({required this.sessionId, required this.startedAt, required this.exerciseId, required this.weightKg, required this.reps});
  final String sessionId;
  final DateTime startedAt;
  final String exerciseId;
  final double weightKg;
  final int reps;

  /// 서버 loadStatSets 필터와 같다: 끝냄·워밍업 아님·무게 > 0·횟수 >= 1.
  static PrSet? from({
    required String sessionId,
    required DateTime startedAt,
    required String exerciseId,
    required bool isWarmup,
    required DateTime? completedAt,
    required double? weightKg,
    required int? reps,
  }) {
    if (isWarmup || completedAt == null || weightKg == null || weightKg <= 0 || reps == null || reps < 1) return null;
    return PrSet(sessionId: sessionId, startedAt: startedAt, exerciseId: exerciseId, weightKg: weightKg, reps: reps);
  }
}

/// 서버 estimateOneRm: 1~10회만, 소수 둘째 자리 반올림.
double? prE1rm(E1rmFormula f, double weightKg, int reps) {
  if (reps < oneRmCalcMinReps || reps > oneRmCalcMaxReps) return null;
  final v = calcOneRmRaw(weightKg, reps, f);
  return (v * 100).round() / 100;
}

/// sessionId -> PR 난 종목 수(0은 키 없음).
Map<String, int> prCountsBySession(Iterable<PrSet> sets, E1rmFormula formula) {
  final byEx = <String, Map<String, List<PrSet>>>{};
  final started = <String, DateTime>{};
  for (final s in sets) {
    ((byEx[s.exerciseId] ??= {})[s.sessionId] ??= []).add(s);
    started[s.sessionId] = s.startedAt;
  }
  final out = <String, int>{};
  for (final sessions in byEx.values) {
    final order = sessions.keys.toList()
      ..sort((a, b) {
        final c = started[a]!.compareTo(started[b]!);
        return c != 0 ? c : a.compareTo(b);
      });
    var maxW = double.negativeInfinity;
    var maxE = double.negativeInfinity;
    for (final id in order) {
      final group = sessions[id]!;
      var top = double.negativeInfinity;
      double? e1;
      for (final s in group) {
        if (s.weightKg > top) top = s.weightKg;
        final e = prE1rm(formula, s.weightKg, s.reps);
        if (e != null && (e1 == null || e > e1)) e1 = e;
      }
      if (top > maxW || (e1 != null && e1 > maxE)) out[id] = (out[id] ?? 0) + 1;
      if (top > maxW) maxW = top;
      if (e1 != null && e1 > maxE) maxE = e1;
    }
  }
  return out;
}
