// 이번 주 화면 오른쪽 칸의 읽기 Provider(서버 계산 결과를 그대로 읽는다).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/analysis_dto.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/api/muscle_fatigue_dto.dart';
import '../../../data/providers.dart';
import '../../session/session_controller.dart' show deviceTimezoneProvider;
import '../plan/web_plan_data.dart';

/// 진행 중 프로그램들의 전신 피로도 중 가장 높은 것(GET program-instances/{id}/fatigue).
/// 진행 중 프로그램이 없으면 null. 모두 못 읽으면 오류.
final webFatigueProvider = FutureProvider.autoDispose<FatigueResult?>((ref) async {
  final plans = await ref.watch(webInstancePlansProvider(kWebWeekHorizonDays).future);
  if (plans.isEmpty) return null;
  final repo = ref.watch(programRepositoryProvider);
  FatigueResult? best;
  Object? error;
  for (final p in plans) {
    try {
      final r = await repo.fatigue(p.instance.id);
      if (best == null || r.score > best.score) best = r;
    } catch (e) {
      error = e;
    }
  }
  if (best == null && error != null) throw error;
  return best;
}, retry: (_, _) => null);

/// 부위별 피로도의 앞으로 7일 "겹침"(GET analysis/muscle-fatigue). 부가 정보라 화면은 실패하면 그냥 감춘다.
final webMuscleFatigueProvider = FutureProvider.autoDispose<MuscleFatigueResult>((ref) async {
  final tz = await ref.read(deviceTimezoneProvider)();
  return ref.watch(apiClientProvider).getMuscleFatigue(tz: tz);
}, retry: (_, _) => null);
