// v1.2 3단계: ASSISTED(보조) 종목은 가장 낮은 보조 무게가 PR이다. pr_calc.dart를 건드리지 않으려고 따로 둔 작은 도우미.
// pr_calc.dart의 prCountsBySession이 호출 쪽에서 [prCountsWithLower]로 바뀌면(또는 안에서 [lowerPrCounts]를 부르면) 된다.
import 'api/dto.dart' show E1rmFormula;
import 'pr_calc.dart';

/// [sets]를 (종목, 기구 묶음)별로 보고, 세션별로 '이전 모든 세션보다 엄격히 낮은 최저 무게'면 PR 1개로 센다. 추정 1RM은 보지 않는다.
Map<String, int> lowerPrCounts(Iterable<PrSet> sets) {
  // pr_calc.dart와 같은 묶음 키: 종목 + 기구(없으면 빈 문자열).
  final byEx = <String, Map<String, List<PrSet>>>{};
  final started = <String, DateTime>{};
  for (final s in sets) {
    ((byEx['${s.exerciseId}|${s.machineId ?? ''}'] ??= {})[s.sessionId] ??= []).add(s);
    started[s.sessionId] = s.startedAt;
  }
  final out = <String, int>{};
  for (final sessions in byEx.values) {
    final order = sessions.keys.toList()
      ..sort((a, b) {
        final c = started[a]!.compareTo(started[b]!);
        return c != 0 ? c : a.compareTo(b);
      });
    var minW = double.infinity;
    for (final id in order) {
      final top = sessions[id]!.map((s) => s.weightKg).reduce((a, b) => a < b ? a : b);
      if (top < minW) {
        out[id] = (out[id] ?? 0) + 1;
        minW = top;
      }
    }
  }
  return out;
}

/// [prCountsBySession]과 같지만 [lowerIsBetter] 종목은 낮은 값이 PR이다. 비면 prCountsBySession과 똑같다.
Map<String, int> prCountsWithLower(Iterable<PrSet> sets, E1rmFormula formula, Set<String> lowerIsBetter) {
  if (lowerIsBetter.isEmpty) return prCountsBySession(sets, formula);
  final normal = prCountsBySession(sets.where((s) => !lowerIsBetter.contains(s.exerciseId)), formula);
  final lower = lowerPrCounts(sets.where((s) => lowerIsBetter.contains(s.exerciseId)));
  return {
    for (final k in {...normal.keys, ...lower.keys}) k: (normal[k] ?? 0) + (lower[k] ?? 0),
  };
}
