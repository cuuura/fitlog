// B3 소유. drift 구현 Provider. data/providers.dart(리드 소유)가 이 Provider들을 읽도록 바꿔야 한다
// (정확한 변경은 B3 보고서 참고).
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_providers.dart';
import '../../core/clock.dart';
import '../../domain/repositories.dart';
import '../remote/remote_repositories.dart';
import '../sync/sync_engine.dart';
import 'app_database.dart';
import 'drift_repositories.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  // 웹은 web/sqlite3.wasm, web/drift_worker.js를 쓴다(web/README.md 참고). 모바일은 옵션을 무시한다.
  final db = AppDatabase(
    driftDatabase(
      name: 'fitlog',
      web: DriftWebOptions(sqlite3Wasm: Uri.parse('sqlite3.wasm'), driftWorker: Uri.parse('drift_worker.js')),
    ),
  );
  ref.onDispose(db.close);
  return db;
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    db: ref.watch(appDatabaseProvider),
    api: ref.watch(apiClientProvider),
    clock: ref.watch(clockProvider),
  );
  ref.onDispose(engine.dispose);
  return engine;
});

final driftExerciseRepositoryProvider = Provider<ExerciseRepository>(
  (ref) => DriftExerciseRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEngineProvider),
    ref.watch(apiClientProvider),
    clock: ref.watch(clockProvider),
  ),
);

final driftSessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => DriftSessionRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEngineProvider),
    clock: ref.watch(clockProvider),
  ),
);

final driftScheduledWorkoutRepositoryProvider = Provider<ScheduledWorkoutRepository>(
  (ref) => DriftScheduledWorkoutRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEngineProvider),
    clock: ref.watch(clockProvider),
  ),
);

final driftBodyRepositoryProvider = Provider<BodyRepository>(
  (ref) => DriftBodyRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEngineProvider),
    clock: ref.watch(clockProvider),
  ),
);

final driftLocalDataStoreProvider = Provider<LocalDataStore>(
  (ref) => DriftLocalDataStore(ref.watch(appDatabaseProvider), engine: ref.watch(syncEngineProvider)),
);

/// 1RM 기록은 로컬 우선, 서버 집계(records)는 원격 저장소에서.
final driftRecordsRepositoryProvider = Provider<RecordsRepository>(
  (ref) => LocalFirstRecordsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEngineProvider),
    RemoteRecordsRepository(ref.watch(apiClientProvider)),
    clock: ref.watch(clockProvider),
  ),
);
