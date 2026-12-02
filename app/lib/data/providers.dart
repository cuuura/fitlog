// 저장소 Provider. 화면은 이 Provider만 읽는다. 테스트는 overrideWithValue로
// data/memory 구현을 끼운다. 실제 구현은 drift 로컬 DB + outbox 동기화(data/local, data/sync).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/repositories.dart';
import '../features/ai_prompt/ai_prompt_repository.dart';
import '../core/api/api_providers.dart';
import '../core/settings/settings_controller.dart';
import 'local/local_providers.dart';
import 'plan_cache/plan_cache_providers.dart';
import 'remote/remote_repositories.dart';

final exerciseRepositoryProvider = Provider<ExerciseRepository>((ref) => ref.watch(driftExerciseRepositoryProvider));
final sessionRepositoryProvider = Provider<SessionRepository>((ref) => ref.watch(driftSessionRepositoryProvider));
final scheduledWorkoutRepositoryProvider = Provider<ScheduledWorkoutRepository>(
  (ref) => ref.watch(driftScheduledWorkoutRepositoryProvider),
);
final bodyRepositoryProvider = Provider<BodyRepository>((ref) => ref.watch(driftBodyRepositoryProvider));
final syncServiceProvider = Provider<SyncService>((ref) => ref.watch(syncEngineProvider));
final localDataStoreProvider = Provider<LocalDataStore>((ref) => ref.watch(driftLocalDataStoreProvider));

// v0.2
final programRepositoryProvider = Provider<ProgramRepository>(
  (ref) => RemoteProgramRepository(ref.watch(apiClientProvider)),
);
final recordsRepositoryProvider = Provider<RecordsRepository>(
  (ref) => ref.watch(driftRecordsRepositoryProvider),
);
final planCacheProvider = Provider<PlanCache>((ref) => ref.watch(planCacheImplProvider));

// v0.3
Future<void> _afterServerChange(Ref ref) async {
  await ref.read(syncServiceProvider).syncNow();
  await ref.read(planCacheProvider).refresh();
  await ref.read(settingsProvider.notifier).refreshFromServer(); // 가져온 묶음의 운동별 단위 반영(실패는 내부에서 무시)
}

final importRepositoryProvider = Provider<ImportRepository>(
  (ref) => RemoteImportRepository(ref.watch(apiClientProvider), afterChange: () => _afterServerChange(ref)),
);
final deletionRequestRepositoryProvider = Provider<DeletionRequestRepository>(
  (ref) => RemoteDeletionRequestRepository(ref.watch(apiClientProvider), afterChange: () => _afterServerChange(ref)),
);
final exerciseMergeRepositoryProvider = Provider<ExerciseMergeRepository>(
  (ref) => RemoteExerciseMergeRepository(ref.watch(apiClientProvider), afterChange: () => _afterServerChange(ref)),
);
final aiConnectionRepositoryProvider = Provider<AiConnectionRepository>(
  (ref) => RemoteAiConnectionRepository(ref.watch(apiClientProvider)),
);
final exportRepositoryProvider = Provider<ExportRepository>(
  (ref) => RemoteExportRepository(ref.watch(apiClientProvider)),
);

// v1.0
final statsRepositoryProvider = Provider<StatsRepository>((ref) => RemoteStatsRepository(ref.watch(apiClientProvider)));

// v1.1
final locationRepositoryProvider = Provider<LocationRepository>(
  (ref) => RemoteLocationRepository(ref.watch(apiClientProvider)),
);

// v1.2
final aiPromptRepositoryProvider = Provider<AiPromptRepository>(
  (ref) => RemoteAiPromptRepository(ref.watch(apiClientProvider)),
);
