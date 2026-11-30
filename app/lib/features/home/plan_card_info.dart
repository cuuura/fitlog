import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/dto.dart';
import '../../data/providers.dart';
import '../session/session_controller.dart' show recentSessionsProvider;
import '../../core/api/program_dto.dart';

/// 마지막 수행이 며칠 전인지(로컬 날짜 기준). 0=오늘, 1=어제.
int daysSince(DateTime lastEnded, DateTime today) {
  final l = lastEnded.toLocal();
  final d = DateTime(l.year, l.month, l.day);
  final t = DateTime(today.year, today.month, today.day);
  final n = t.difference(d).inDays;
  return n < 0 ? 0 : n;
}

/// 오늘 계획 종목들의 주동근 상위 [limit]개. 세트 수 가중: 주동근 1, 보조 0.5(워밍업 세트 제외).
/// 같은 점수면 먼저 나온 근육이 앞. 종목을 모르거나 아직 안 고른 슬롯은 건너뛴다.
List<Muscle> topMuscles(List<PlannedExercise> plan, Map<String, Exercise> exercises, {int limit = 3}) {
  final score = <Muscle, double>{};
  for (final p in plan) {
    final ex = p.exerciseId == null ? null : exercises[p.exerciseId];
    if (ex == null) continue;
    final n = p.sets.where((s) => !s.isWarmup).length;
    if (n == 0) continue;
    score[ex.primaryMuscle] = (score[ex.primaryMuscle] ?? 0) + n;
    for (final m in ex.secondaryMuscles.toSet()) {
      score[m] = (score[m] ?? 0) + n * 0.5;
    }
  }
  final order = score.keys.toList();
  final sorted = [...order]..sort((a, b) {
    final c = score[b]!.compareTo(score[a]!);
    return c != 0 ? c : order.indexOf(a).compareTo(order.indexOf(b));
  });
  return sorted.take(limit).toList();
}

/// 이 프로그램 인스턴스로 끝낸 가장 최근 세션의 종료 시각. 세션이 바뀌면(recent 스트림) 다시 읽는다.
final lastProgramEndedProvider = FutureProvider.family<DateTime?, String>((ref, instanceId) {
  ref.watch(recentSessionsProvider);
  return ref.watch(sessionRepositoryProvider).lastEndedAtForInstance(instanceId);
});
