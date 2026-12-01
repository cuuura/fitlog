import 'api/dto.dart';

/// 서버 주간 볼륨(AnalysisStats.muscleSets)과 같은 규칙: 주동근 1세트, 보조근 0.5세트.
/// 보조근에 주동근과 같은 근육이 있으면 더하지 않고, 같은 보조근이 겹쳐 있어도 한 번만 센다.
const double kSecondaryMuscleCredit = 0.5;

/// 종목 하나의 세트 수. 워밍업 등 세지 않을 세트는 부르는 쪽에서 빼고 센다.
typedef MuscleSetItem = ({Muscle primary, List<Muscle> secondary, num sets});

MuscleSetItem muscleSetItem(Exercise ex, num sets) =>
    (primary: ex.primaryMuscle, secondary: ex.secondaryMuscles, sets: sets);

/// 종목 목록 -> 부위별 세트 수. 처음 나온 순서를 유지한다(같은 점수 정렬에 쓴다).
Map<Muscle, double> muscleSets(Iterable<MuscleSetItem> items) {
  final out = <Muscle, double>{};
  for (final it in items) {
    if (it.sets <= 0) continue;
    out[it.primary] = (out[it.primary] ?? 0) + it.sets;
    for (final m in it.secondary.toSet()) {
      if (m == it.primary) continue;
      out[m] = (out[m] ?? 0) + it.sets * kSecondaryMuscleCredit;
    }
  }
  return out;
}

/// 점수 내림차순(같으면 먼저 나온 순) 상위 [limit]개.
List<MapEntry<Muscle, double>> topMuscleSets(Map<Muscle, double> sets, {int? limit}) {
  final order = sets.keys.toList();
  final sorted = sets.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : order.indexOf(a.key).compareTo(order.indexOf(b.key));
    });
  return limit == null ? sorted : sorted.take(limit).toList();
}
