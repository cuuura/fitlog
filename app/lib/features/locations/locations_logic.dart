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

/// 장소에서 할 수 있는 종목인가(EXR-4): 장소가 없거나 장소 기구가 비어 있으면 모두, 종목 기구가 비어 있으면(내 종목) 항상,
/// 아니면 종목 기구 ⊆ 장소 기구.
bool exerciseAvailableAt(Exercise e, GymLocation? location) {
  if (location == null || location.equipment.isEmpty) return true;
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
