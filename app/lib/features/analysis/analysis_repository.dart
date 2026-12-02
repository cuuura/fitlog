// v1.5 웹 분석 저장소. /v1/analysis/* 를 읽는 온라인 전용 REST. 실패는 ApiException(오프라인이면 isNetwork).
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_providers.dart';
import '../../core/api/program_dto.dart';
import '../../data/providers.dart';
import '../session/session_controller.dart' show deviceTimezoneProvider;

abstract interface class AnalysisRepository {
  Future<AnalysisDashboard> dashboard({int weeks = 12, String? tz});
  Future<PlateauResult> plateau({int weeks = 8, String? tz});
  Future<BalanceResult> balance({int weeks = 4, String? tz});
  Future<IntensityResult> intensity({int weeks = 12, String? tz});
  Future<ProgramReview> programReview({int limit = 20, String? tz});
  Future<List<AnalysisGoal>> goals();

  /// 목표를 저장한다(같은 type·exerciseId 면 덮어쓴다). 값은 항상 kg.
  Future<AnalysisGoal> putGoal({required GoalType type, String? exerciseId, required double targetKg});
  Future<void> deleteGoal({required GoalType type, String? exerciseId});
  Future<List<GoalForecast>> goalForecast({String? tz});
  Future<SuccessPatterns> successPatterns({int weeks = 26, String? tz});
  Future<MuscleFatigueResult> muscleFatigue({String? tz});
}

class RemoteAnalysisRepository implements AnalysisRepository {
  RemoteAnalysisRepository(this.api);
  final ApiClient api;

  Dio get _dio => api.dio;

  Future<Map<String, Object?>> _get(String path, [Map<String, Object?> query = const {}]) async {
    try {
      final res = await _dio.get(path, queryParameters: {for (final e in query.entries) if (e.value != null) e.key: e.value});
      return (res.data as Map).cast<String, Object?>();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } on TypeError {
      throw const ApiException(code: ApiException.badResponseCode, message: 'bad analysis response');
    }
  }

  @override
  Future<AnalysisDashboard> dashboard({int weeks = 12, String? tz}) async =>
      AnalysisDashboard.fromJson(await _get('/v1/analysis/dashboard', {'weeks': weeks, 'tz': tz}));
  @override
  Future<PlateauResult> plateau({int weeks = 8, String? tz}) async =>
      PlateauResult.fromJson(await _get('/v1/analysis/plateau', {'weeks': weeks, 'tz': tz}));
  @override
  Future<BalanceResult> balance({int weeks = 4, String? tz}) async =>
      BalanceResult.fromJson(await _get('/v1/analysis/balance', {'weeks': weeks, 'tz': tz}));
  @override
  Future<IntensityResult> intensity({int weeks = 12, String? tz}) async =>
      IntensityResult.fromJson(await _get('/v1/analysis/intensity', {'weeks': weeks, 'tz': tz}));
  @override
  Future<ProgramReview> programReview({int limit = 20, String? tz}) async =>
      ProgramReview.fromJson(await _get('/v1/analysis/program-review', {'limit': limit, 'tz': tz}));
  @override
  Future<List<AnalysisGoal>> goals() async {
    final j = await _get('/v1/analysis/goals');
    return [for (final e in (j['goals'] as List? ?? const [])) if (e is Map) AnalysisGoal.fromJson(e.cast())];
  }

  @override
  Future<AnalysisGoal> putGoal({required GoalType type, String? exerciseId, required double targetKg}) async {
    try {
      final res = await _dio.put(
        '/v1/analysis/goals',
        data: {'type': goalTypeCode(type), 'exerciseId': ?exerciseId, 'targetKg': targetKg},
      );
      return AnalysisGoal.fromJson((res.data as Map).cast());
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  @override
  Future<void> deleteGoal({required GoalType type, String? exerciseId}) async {
    try {
      await _dio.delete('/v1/analysis/goals', queryParameters: {'type': goalTypeCode(type), 'exerciseId': ?exerciseId});
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  @override
  Future<List<GoalForecast>> goalForecast({String? tz}) async {
    final j = await _get('/v1/analysis/goal-forecast', {'tz': tz});
    return [for (final e in (j['goals'] as List? ?? const [])) if (e is Map) GoalForecast.fromJson(e.cast())];
  }

  @override
  Future<SuccessPatterns> successPatterns({int weeks = 26, String? tz}) async =>
      SuccessPatterns.fromJson(await _get('/v1/analysis/success-patterns', {'weeks': weeks, 'tz': tz}));
  @override
  Future<MuscleFatigueResult> muscleFatigue({String? tz}) async =>
      MuscleFatigueResult.fromJson(await _get('/v1/analysis/muscle-fatigue', {'tz': tz}));
}

/// 트레이너가 회원의 분석을 볼 때 ProviderScope 가 회원 id 로 덮어쓴다. null 이면 내 분석.
/// 회원 모드에서는 화면 이동이 회원 경로로 가고, 목표 편집 같은 쓰기 버튼은 숨는다(읽기 전용).
final analysisMemberIdProvider = Provider<String?>((ref) => null);

final analysisRepositoryProvider = Provider<AnalysisRepository>(
  (ref) => RemoteAnalysisRepository(ref.watch(apiClientProvider)),
);

/// 기기 시간대. 못 구하면 null(서버가 기본값을 쓴다).
Future<String?> _tz(Ref ref) async {
  try {
    return await ref.read(deviceTimezoneProvider)();
  } catch (_) {
    return null;
  }
}

// 오류 때 자동 재시도 없이 화면의 '다시 시도'로만 다시 읽는다(retry: null).
final analysisDashboardProvider = FutureProvider.autoDispose.family<AnalysisDashboard, int>(
  (ref, weeks) async => ref.watch(analysisRepositoryProvider).dashboard(weeks: weeks, tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisPlateauProvider = FutureProvider.autoDispose<PlateauResult>(
  (ref) async => ref.watch(analysisRepositoryProvider).plateau(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisBalanceProvider = FutureProvider.autoDispose<BalanceResult>(
  (ref) async => ref.watch(analysisRepositoryProvider).balance(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisIntensityProvider = FutureProvider.autoDispose<IntensityResult>(
  (ref) async => ref.watch(analysisRepositoryProvider).intensity(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisProgramReviewProvider = FutureProvider.autoDispose<ProgramReview>(
  (ref) async => ref.watch(analysisRepositoryProvider).programReview(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisGoalsProvider = FutureProvider.autoDispose<List<AnalysisGoal>>(
  (ref) => ref.watch(analysisRepositoryProvider).goals(),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisGoalForecastProvider = FutureProvider.autoDispose<List<GoalForecast>>(
  (ref) async => ref.watch(analysisRepositoryProvider).goalForecast(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisPatternsProvider = FutureProvider.autoDispose<SuccessPatterns>(
  (ref) async => ref.watch(analysisRepositoryProvider).successPatterns(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);
final analysisMuscleFatigueProvider = FutureProvider.autoDispose<MuscleFatigueResult>(
  (ref) async => ref.watch(analysisRepositoryProvider).muscleFatigue(tz: await _tz(ref)),
  retry: (_, _) => null,
  dependencies: [analysisRepositoryProvider],
);

/// 진행 중 프로그램 인스턴스 id(바로 적용 버튼이 기존 화면으로 보내는 대상). 없거나 못 읽으면 null.
final analysisActiveInstanceIdProvider = FutureProvider.autoDispose<String?>((ref) async {
  try {
    final list = await ref.watch(programRepositoryProvider).listInstances(status: InstanceStatus.ACTIVE);
    return list.firstOrNull?.id;
  } catch (_) {
    return null;
  }
}, retry: (_, _) => null, dependencies: [programRepositoryProvider]);
