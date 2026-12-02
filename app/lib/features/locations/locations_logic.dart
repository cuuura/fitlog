// EXR-3·4 운동 장소 순수 로직과 Provider.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../data/providers.dart';

/// 현재 운동 장소를 바꾸고(설정 저장) 계획을 다시 읽는다: 처방 무게가 장소의 기구·덤벨 단계에 따라 달라진다.
/// 설정 저장 실패는 던진다. 계획 새로고침 실패는 조용히 넘긴다(오프라인이면 캐시 그대로).
Future<void> setCurrentLocation(WidgetRef ref, String? id) async {
  final s = ref.read(settingsProvider);
  await ref.read(settingsProvider.notifier).update(s.copyWith(currentLocationId: () => id));
  try {
    await ref.read(planCacheProvider).refresh();
  } catch (_) {}
}

/// 현재 장소: 설정의 currentLocationId가 목록에 있으면 그것, 아니면 기본 장소, 없으면 null.
GymLocation? resolveCurrentLocation(List<GymLocation> all, String? currentId) {
  if (currentId != null) {
    final hit = all.where((l) => l.id == currentId).firstOrNull;
    if (hit != null) return hit;
  }
  return all.where((l) => l.isDefault).firstOrNull;
}

/// 규칙 A(v1.2 묶음 2): 종목이 그 장소에서 가능한 근거.
/// 그 장소에 이 종목이 연결된 기구가 있으면 MACHINE, 아니면 장소 장비가 비어 있지 않고 종목 장비가 모두 거기 있으면 EQUIPMENT,
/// 그 밖(장소 없음·장소 장비 비어 있음·종목 장비 비어 있음·모자람)은 null. null 은 "모름"이지 "불가"가 아니다.
AtLocation? atLocationOf(Exercise e, GymLocation? location) {
  if (location == null) return null;
  if (location.machines.any((m) => m.exerciseIds.contains(e.id))) return AtLocation.MACHINE;
  if (location.equipment.isEmpty || e.equipment.isEmpty) return null;
  return e.equipment.every(location.equipment.contains) ? AtLocation.EQUIPMENT : null;
}

/// 장소에서 할 수 있는 종목인가(EXR-4, 규칙 A): 장소가 없으면 모두, 그 장소에 연결된 기구가 있으면 가능,
/// 장소 장비가 비어 있으면 모두, 종목 장비가 비어 있으면(내 종목) 항상, 아니면 종목 장비 ⊆ 장소 장비.
bool exerciseAvailableAt(Exercise e, GymLocation? location) {
  if (location == null) return true;
  if (atLocationOf(e, location) == AtLocation.MACHINE) return true;
  if (location.equipment.isEmpty) return true;
  return e.equipment.every(location.equipment.contains);
}

/// 서버 장소 목록(실패하면 마지막 캐시, 그것도 없으면 빈 목록). 쓰기 뒤에는 invalidate 한다.
final locationsProvider = FutureProvider<List<GymLocation>>((ref) async {
  final repo = ref.watch(locationRepositoryProvider);
  try {
    return await repo.list();
  } catch (_) {
    try {
      return await repo.cached();
    } catch (_) {
      return const <GymLocation>[];
    }
  }
});

/// 지금 운동 장소. 없으면 null.
final currentLocationProvider = Provider<GymLocation?>((ref) {
  final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
  final id = ref.watch(settingsProvider.select((s) => s.currentLocationId));
  return resolveCurrentLocation(all, id);
});
