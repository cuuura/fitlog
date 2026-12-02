// 종목–기구 연동 2단계(contracts/v1.2/gym-machine-stage2.md 2절) 순수 로직: 자동 선택 순서, 기구 변경 계획(무게 내림).
// 화면·저장소를 모른다. 컨트롤러와 시트가 이 함수들의 결과를 쓴다.
import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart' show PlannedMachine;
import '../../core/weight_steps.dart';
import 'machine_ratio.dart' show ratioWeightKg;
import 'previous_match.dart';

/// 카드에 붙는 기구(id + 그때의 이름 스냅샷).
class MachineRef {
  const MachineRef(this.id, this.name);
  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is MachineRef && other.id == id && other.name == name;
  @override
  int get hashCode => Object.hash(id, name);
}

/// 장소에서 [exerciseId]에 연결된 기구들(서버가 준 순서: position, 같으면 이름).
List<GymMachine> machinesFor(GymLocation? loc, String exerciseId) {
  if (loc == null) return const [];
  final list = [
    for (final m in loc.machines)
      if (m.exerciseIds.contains(exerciseId)) m,
  ];
  list.sort((a, b) {
    final c = (a.position ?? 1 << 30).compareTo(b.position ?? 1 << 30);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return list;
}

/// 모든 장소에서 기구 [id]를 찾는다. 없으면 null.
({GymLocation location, GymMachine machine})? locateMachine(List<GymLocation> all, String? id) {
  if (id == null) return null;
  for (final loc in all) {
    for (final m in loc.machines) {
      if (m.id == id) return (location: loc, machine: m);
    }
  }
  return null;
}

/// 세션의 장소 id → 장소. 장소 목록에 없으면 null.
GymLocation? locationById(List<GymLocation> all, String? id) =>
    id == null ? null : all.where((l) => l.id == id).firstOrNull;

/// 자동 선택(2-2): 프로그램 회차면 계획의 machine → 이 장소·종목의 마지막 기구(기기의 기록, 없으면 서버 lastMachine)
/// → 연결 기구가 하나뿐이면 그것 → 없음(null).
/// [localLastId]·[serverLastId]는 그 장소에 실제로 있는 기구일 때만 쓴다(지워졌으면 건너뛴다).
MachineRef? autoSelectMachine({
  required String exerciseId,
  required GymLocation? location,
  PlannedMachine? planned,
  String? localLastId,
  String? serverLastId,
}) {
  if (planned != null) return MachineRef(planned.id, planned.name);
  if (location == null) return null;
  MachineRef? known(String? id) {
    if (id == null) return null;
    final m = location.machines.where((e) => e.id == id).firstOrNull;
    return m == null ? null : MachineRef(m.id, m.name);
  }

  final last = known(localLastId) ?? known(serverLastId);
  if (last != null) return last;
  final linked = machinesFor(location, exerciseId);
  if (linked.length == 1) return MachineRef(linked.first.id, linked.first.name);
  return null;
}

/// 장소 덤벨 목록으로 내림할 때 쓰는 규칙(목록과 상태). 계약 gym-registration-fixes 2절.
class DumbbellFloor {
  const DumbbellFloor(this.list, this.status);
  final List<double> list;
  final ListStatus? status;

  double? floor(double kg) => floorToDumbbellsKg(list, status, kg);
}

/// 기구 변경이 남은 세트에 미치는 영향(시트 미리보기·적용 공통).
class MachineChangePlan {
  const MachineChangePlan({
    required this.unfinished,
    required this.newWeights,
    required this.newTargets,
    required this.previewFromKg,
    required this.previewToKg,
    required this.fromHistory,
    this.ratioPercent,
  });

  /// 아직 안 끝낸 세트(카드 안 순서대로).
  final List<WorkoutSet> unfinished;

  /// [unfinished]와 같은 순서의 새 무게(kg). null이면 바꾸지 않는다.
  final List<double?> newWeights;

  /// 계획 목표 무게를 같이 옮길 세트의 새 목표(kg, 목표가 있는 세트만). null이면 바꾸지 않는다.
  final List<double?> newTargets;

  /// 미리보기 "55 → 50 kg": 첫 본 세트의 현재·새 무게. 바뀌는 게 없으면 둘 다 null.
  final double? previewFromKg;
  final double? previewToKg;

  /// true면 새 기구의 지난 기록 기준, false면 새 기구 단계로 내림.
  final bool fromHistory;

  /// 기구 4단계: 기준 기구 무게 × 비율로 정했으면 그 비율(퍼센트 정수). 아니면 null.
  final int? ratioPercent;

  bool get fromRatio => ratioPercent != null;

  bool get changesWeights => newWeights.any((w) => w != null);
}

/// 기구를 바꿀 때 남은 세트의 무게를 정한다.
/// - 새 기구로 이 종목의 지난 기록([lastOnNewMachine])이 있으면 그 작업 무게(같은 계획 세트·같은 순번 매칭).
/// - 없으면 현재 무게를 새 기구 단계([profile])로 **내림**(profile 이 없으면 그대로).
/// 무게가 없는 세트(맨몸·시간)는 건드리지 않는다.
///
/// 기구 4단계: 새 기구의 비율([newRatio])이 UNKNOWN 이 아니고 그 세트의 기준 기구 무게([baseWeights], plannedSetKey 기준)가
/// 있으면 `기준 무게 × 비율`을 새 기구 단계로 내림해 쓴다(지난 기록보다 우선). 비율이 UNKNOWN 이거나 기준 무게가 없으면 위 규칙 그대로.
MachineChangePlan planMachineChange({
  required List<WorkoutSet> sets,
  WeightStepProfile? profile,
  DumbbellFloor? dumbbells,
  List<WorkoutSet>? lastOnNewMachine,
  MachineRatio? newRatio,
  Map<String, double> baseWeights = const {},
}) {
  final ratioUsable = newRatio != null && !newRatio.isUnknown;
  var usedRatio = false;
  final unfinished = [
    for (final w in sets)
      if (w.completedAt == null) w,
  ];
  final hasHistory = lastOnNewMachine != null && lastOnNewMachine.any((w) => !w.isWarmup && w.weightKg != null);
  final weights = <double?>[];
  final targets = <double?>[];
  double? from;
  double? to;
  for (final w in unfinished) {
    final cur = w.weightKg;
    double? next;
    final base = w.plannedSetKey == null ? null : baseWeights[w.plannedSetKey];
    if (cur != null) {
      if (ratioUsable && base != null) {
        next = dumbbells != null && profile == null
            ? (dumbbells.floor(base * newRatio.value) ?? ratioWeightKg(base, newRatio.value, null))
            : ratioWeightKg(base, newRatio.value, profile);
        usedRatio = true;
      } else if (hasHistory && !w.isWarmup) {
        final idx = sets.indexWhere((e) => e.id == w.id);
        next = matchPreviousSet(sets, idx, lastOnNewMachine)?.weightKg;
      } else if (profile != null) {
        next = floorToStepKg(profile, cur);
      } else if (dumbbells != null) {
        next = dumbbells.floor(cur);
      }
    }
    final changed = next != null && (next - (cur ?? next)).abs() > 1e-9;
    weights.add(changed ? next : null);
    targets.add(changed && w.targetWeightKg != null ? next : null);
    if (from == null && !w.isWarmup && cur != null) {
      from = cur;
      to = changed ? next : cur;
    }
  }
  final any = weights.any((w) => w != null);
  return MachineChangePlan(
    unfinished: unfinished,
    newWeights: weights,
    newTargets: targets,
    previewFromKg: any ? from : null,
    previewToKg: any ? to : null,
    fromHistory: hasHistory && !usedRatio,
    ratioPercent: usedRatio ? newRatio?.percent : null,
  );
}

/// 카드의 기구가 '정해졌나'(칩에 이름이 있고 단계 출처 줄에서 장소·기구 이름을 뺀다).
bool hasMachine(SessionExercise se) => se.machineId != null || (se.machineName?.isNotEmpty ?? false);
