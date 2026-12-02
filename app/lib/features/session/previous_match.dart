// "지난 세션 값" 매칭(순수 함수). 세트 순서를 바꿔도 같은 계획 세트·같은 종류 n번째끼리 맞춘다.
import '../../core/api/dto.dart';
import '../../domain/repositories.dart';

/// [current] 안 [index]번째 세트에 대응하는 지난 세트.
/// 1) plannedSetKey가 같고 워밍업 여부가 같은 지난 세트
/// 2) 같은 종류(워밍업/본) 안에서 같은 순번(n번째)
/// 3) 같은 종류의 마지막 세트, 그것도 없으면 지난 세트의 마지막
WorkoutSet? matchPreviousSet(
  List<WorkoutSet> current,
  int index,
  List<WorkoutSet> previous,
) {
  if (previous.isEmpty || index < 0 || index >= current.length) {
    return previous.isEmpty ? null : previous.last;
  }
  final me = current[index];
  final key = me.plannedSetKey;
  if (key != null) {
    for (final p in previous) {
      if (p.plannedSetKey == key && p.isWarmup == me.isWarmup) return p;
    }
  }
  var nth = 0;
  for (var i = 0; i < index; i++) {
    if (current[i].isWarmup == me.isWarmup) nth++;
  }
  final same = [
    for (final p in previous)
      if (p.isWarmup == me.isWarmup) p,
  ];
  if (same.isEmpty) return previous.last;
  return nth < same.length ? same[nth] : same.last;
}

/// 새 세트를 [existing] 끝에 붙일 때 기본값으로 쓸 지난 세트(본 세트 기준).
WorkoutSet? previousForNewSet(
  List<WorkoutSet> existing,
  List<WorkoutSet> previous,
) {
  if (previous.isEmpty) return null;
  final nth = existing.where((w) => !w.isWarmup).length;
  final work = [
    for (final p in previous)
      if (!p.isWarmup) p,
  ];
  if (work.isEmpty) return previous.last;
  return nth < work.length ? work[nth] : work.last;
}

/// 지난 기록 후보 순서(v1.2 묶음 2 1-2): 같은 종목·같은 기구 → 같은 장소 → 아무 곳. 로컬 DB만 쓴다.
/// [machineId]·[locationId]가 없으면 그 단계는 건너뛴다.
Future<LastSets?> lastSetsPreferred(
  SessionRepository repo,
  String exerciseId, {
  String? excludeSessionId,
  String? machineId,
  String? locationId,
}) async {
  if (machineId != null) {
    final r = await repo.lastSetsFor(exerciseId, excludeSessionId: excludeSessionId, machineId: machineId);
    if (r != null) return r;
  }
  if (locationId != null) {
    final r = await repo.lastSetsFor(exerciseId, excludeSessionId: excludeSessionId, locationId: locationId);
    if (r != null) return r;
  }
  return repo.lastSetsFor(exerciseId, excludeSessionId: excludeSessionId);
}

/// 지난 기록이 지금과 다른 장소에서 한 것인가('다른 장소' 표시). 둘 다 장소가 있을 때만 true.
bool lastFromOtherLocation(LastSets? last, String? currentLocationId) =>
    last?.locationId != null && currentLocationId != null && last!.locationId != currentLocationId;
