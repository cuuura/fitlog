// 참고 앱 방식 P1(A·B). 세트 채우기 칩, '남은 세트도', 종목 볼륨 비교의 순수 함수.
import '../../core/api/dto.dart';
import 'session_format.dart';
import 'set_inputs.dart' show setHasDurationOnly;

/// 무게×횟수로 입력하는 세트인가(밴드·유산소·시간·총 반복 세트는 아님).
bool isWeightRepsSet(ExerciseType type, WorkoutSet s) =>
    type != ExerciseType.BAND &&
    type != ExerciseType.CARDIO &&
    !s.isTimedTarget &&
    !s.isTotalReps &&
    !(type == ExerciseType.BODYWEIGHT && setHasDurationOnly(s));

/// 칩이 채울 값: 무게(맨몸이면 추가 무게)와 횟수.
class FillValue {
  const FillValue(this.weightKg, this.reps);
  final double? weightKg;
  final int reps;
  @override
  bool operator ==(Object other) => other is FillValue && other.weightKg == weightKg && other.reps == reps;
  @override
  int get hashCode => Object.hash(weightKg, reps);
}

/// '지난번' 칩 값. 횟수가 없거나 무게가 없으면(맨몸 제외) null.
FillValue? lastFillValue(ExerciseType type, WorkoutSet? prev) {
  if (prev == null || !isWeightRepsSet(type, prev) || prev.reps == null) return null;
  if (type == ExerciseType.BODYWEIGHT) return FillValue(prev.addedWeightKg ?? 0, prev.reps!);
  if (prev.weightKg == null) return null;
  return FillValue(prev.weightKg, prev.reps!);
}

/// '계획' 칩 값: 목표 무게 × 목표 횟수(범위·AMRAP이면 최소 횟수). 계획이 없으면 null.
FillValue? planFillValue(ExerciseType type, WorkoutSet s) {
  if (type == ExerciseType.BODYWEIGHT) return null; // 맨몸은 계획 무게가 없다
  if (!isWeightRepsSet(type, s) || s.targetReps == null || s.targetWeightKg == null) return null;
  return FillValue(s.targetWeightKg, s.targetReps!);
}

/// '남은 세트도 이 값으로'로 바뀔 세트. [current] 뒤의 미완료 본 세트(워밍업·드롭 제외) 중
/// 값이 다른 것. 미완료 세트들의 계획 무게가 서로 다르면 빈 목록(버튼 숨김).
List<WorkoutSet> restSetsToChange(
  ExerciseType type,
  List<WorkoutSet> sets,
  WorkoutSet current,
  FillValue value,
) {
  final at = sets.indexWhere((w) => w.id == current.id);
  if (at < 0) return const [];
  bool open(WorkoutSet w) =>
      !w.isCompleted && !w.isWarmup && w.setType != SetType.DROP && isWeightRepsSet(type, w);
  final planned = <double>{
    for (final w in sets)
      if (open(w) && w.targetWeightKg != null) w.targetWeightKg!,
  };
  if (planned.length > 1) return const [];
  bool same(WorkoutSet w) {
    final cur = type == ExerciseType.BODYWEIGHT ? w.addedWeightKg : w.weightKg;
    return w.reps == value.reps && cur == value.weightKg;
  }

  return [
    for (var i = at + 1; i < sets.length; i++)
      if (open(sets[i]) && !same(sets[i])) sets[i],
  ];
}

/// [w]에 [value]를 적용한 세트.
WorkoutSet applyFill(ExerciseType type, WorkoutSet w, FillValue value) => type == ExerciseType.BODYWEIGHT
    ? w.copyWith(addedWeightKg: () => value.weightKg, reps: () => value.reps)
    : w.copyWith(weightKg: () => value.weightKg, reps: () => value.reps);

/// 종목 볼륨(kg): 완료한 본 세트(워밍업 제외)의 무게×횟수 합.
double doneVolumeKg(Iterable<WorkoutSet> sets) => [
  for (final w in sets)
    if (w.isCompleted && !w.isWarmup) setVolumeKg(w),
].fold(0.0, (a, b) => a + b);

/// 종목 카드 머리의 볼륨 비교.
class VolumeCompare {
  const VolumeCompare({required this.todayKg, this.lastKg, required this.allDone});
  final double todayKg;

  /// 지난번 볼륨. 지난 기록이 없거나 0이면 null.
  final double? lastKg;

  /// 종목의 모든 세트를 끝냈다.
  final bool allDone;

  /// 진행 막대 값(0~1). 지난번이 없으면 null.
  double? get ratio => lastKg == null ? null : (todayKg / lastKg!).clamp(0.0, 1.0);

  /// 오늘 - 지난번(kg). 지난번이 없으면 null.
  double? get deltaKg => lastKg == null ? null : todayKg - lastKg!;
}

/// 오늘 볼륨이 0이고 지난번도 없으면(맨몸·유산소 등) null → 줄을 숨긴다.
/// 지난번 볼륨은 직전 세션의 완료한 본 세트 합.
VolumeCompare? volumeCompare(List<WorkoutSet> today, List<WorkoutSet>? last) {
  final t = doneVolumeKg(today);
  final l = last == null ? 0.0 : doneVolumeKg(last);
  final lastKg = l > 0 ? l : null;
  if (t <= 0 && lastKg == null) return null;
  return VolumeCompare(
    todayKg: t,
    lastKg: lastKg,
    allDone: today.isNotEmpty && today.every((w) => w.isCompleted),
  );
}

/// 종목의 휴식 설정(초): 본 세트의 목표 휴식 첫 값, 없으면 워밍업 포함 첫 값, 없으면 null.
int? exerciseRestSec(List<WorkoutSet> sets) {
  for (final w in sets) {
    if (!w.isWarmup && w.targetRestSec != null) return w.targetRestSec;
  }
  for (final w in sets) {
    if (w.targetRestSec != null) return w.targetRestSec;
  }
  return null;
}
