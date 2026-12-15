// 모든 세트를 끝낸 뒤 "여력이 남았다면" 추천 보조운동.
// 서버 추천(프로그램 세션: programRepository.recommendAccessories)이 있으면 쓰고, 없으면 기기 안 기록으로 계산한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/dto.dart';
import '../../data/providers.dart';
import 'session_controller.dart';

const kAccessorySuggestLimit = 3;

/// 오늘 운동한 근육(완료 세트가 있는 종목의 주동근).
Set<Muscle> musclesWorkedToday(Session session, Map<String, Exercise> exercises) => {
  for (final e in session.exercises)
    if (e.sets.any((w) => w.isCompleted && !w.isWarmup))
      ?exercises[e.exerciseId]?.primaryMuscle,
};

/// 로컬 규칙: 최근 기록에서 보조운동으로 한 종목 중 오늘 쓴 근육을 쓰고 이 세션에 아직 없는 것. 많이 한 순서.
List<String> localAccessoryIds({
  required Session current,
  required List<Session> finished,
  required Map<String, Exercise> exercises,
  int limit = kAccessorySuggestLimit,
  Set<Muscle>? muscles,
}) {
  muscles ??= musclesWorkedToday(current, exercises);
  if (muscles.isEmpty) return const [];
  final inSession = {for (final e in current.exercises) e.exerciseId};
  final recent = [...finished.where((s) => s.id != current.id)]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  final counts = <String, int>{};
  for (final s in recent.take(10)) {
    for (final e in s.exercises) {
      if (!e.accessory || inSession.contains(e.exerciseId)) continue;
      final ex = exercises[e.exerciseId];
      if (ex == null || ex.mergedIntoId != null || !muscles.contains(ex.primaryMuscle)) continue;
      counts.update(e.exerciseId, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final ids = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return ids.take(limit).toList();
}

typedef AccessoryKey = ({String sessionId, String? instanceId, String? locationId, String exerciseIds});

AccessoryKey accessoryKeyOf(Session s) => (
  sessionId: s.id,
  instanceId: s.programInstanceId,
  locationId: s.locationId,
  exerciseIds: s.exercises.map((e) => e.exerciseId).join(','),
);

/// 추천 종목 id 목록(최대 3). 오프라인·오류·추천 없음이면 빈 목록(카드를 숨긴다).
final accessorySuggestionsProvider = FutureProvider.autoDispose.family<List<String>, AccessoryKey>((ref, key) async {
  final inSession = key.exerciseIds.split(',').toSet();
  final exercises = ref.read(exerciseMapProvider).value ?? const <String, Exercise>{};
  try {
    final instanceId = key.instanceId;
    if (instanceId != null) {
      final recs = await ref.read(programRepositoryProvider).recommendAccessories(
        instanceId,
        locationId: key.locationId,
        limit: kAccessorySuggestLimit + inSession.length,
      );
      final ids = [
        for (final r in recs)
          if (!inSession.contains(r.exerciseId)) r.exerciseId,
      ];
      if (ids.isNotEmpty) return ids.take(kAccessorySuggestLimit).toList();
    }
    final repo = ref.read(sessionRepositoryProvider);
    final current = await repo.watchSession(key.sessionId).first;
    if (current == null) return const [];
    final finished = await repo.watchFinishedSessions().first;
    return localAccessoryIds(current: current, finished: finished, exercises: exercises);
  } catch (_) {
    return const [];
  }
}, retry: (_, _) => null);

const kPickerRecommendLimit = 10;

/// 종목 추가 화면의 추천 종목 id(추천 순서). 진행 중 세션 기준: 서버 추천(프로그램 세션) 다음에
/// 최근 기록에서 오늘 종목과 같은 근육을 쓴 보조운동. 세션이 없거나 오류면 빈 목록.
final pickerRecommendationsProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    final repo = ref.read(sessionRepositoryProvider);
    final current = await repo.watchActiveSession().first;
    if (current == null) return const [];
    final exercises = ref.read(exerciseMapProvider).value ?? const <String, Exercise>{};
    final inSession = {for (final e in current.exercises) e.exerciseId};
    final ids = <String>[];
    final instanceId = current.programInstanceId;
    if (instanceId != null) {
      try {
        final recs = await ref.read(programRepositoryProvider).recommendAccessories(
          instanceId,
          locationId: current.locationId,
          limit: kPickerRecommendLimit + inSession.length,
        );
        for (final r in recs) {
          if (!inSession.contains(r.exerciseId) && !ids.contains(r.exerciseId)) ids.add(r.exerciseId);
        }
      } catch (_) {}
    }
    final finished = await repo.watchFinishedSessions().first;
    final local = localAccessoryIds(
      current: current,
      finished: finished,
      exercises: exercises,
      limit: kPickerRecommendLimit,
      // 아직 세트를 끝내지 않았어도 오늘 종목의 근육을 기준으로 삼는다.
      muscles: {for (final e in current.exercises) ?exercises[e.exerciseId]?.primaryMuscle},
    );
    for (final id in local) {
      if (!ids.contains(id)) ids.add(id);
    }
    return ids.take(kPickerRecommendLimit).toList();
  } catch (_) {
    return const [];
  }
}, retry: (_, _) => null);
