// B3 소유. 로컬 DB(drift). 로컬이 진실의 원천이고 outbox로 서버와 맞춘다(contracts/v0.1/sync.md).
// 시각은 모두 UTC(build.yaml: store_date_time_values_as_text). 무게는 kg.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/api/dto.dart';

part 'app_database.g.dart';

@DataClassName('ExerciseRow')
@TableIndex(name: 'idx_exercises_deleted', columns: {#deletedAt})
class Exercises extends Table {
  TextColumn get id => text()();
  TextColumn get nameKo => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get type => text()();
  TextColumn get primaryMuscle => text()();

  /// 쉼표로 이은 Muscle 이름.
  TextColumn get secondaryMuscles => text().withDefault(const Constant(''))();
  BoolColumn get builtIn => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // v3: 출처
  TextColumn get source => text().nullable()();
  TextColumn get importBatchId => text().nullable()();

  // v7: 필요한 기구 코드(쉼표로 이음, analysis.md §3)
  TextColumn get equipment => text().withDefault(const Constant(''))();

  // v14: 무게 의미(PER_HAND|ASSISTED, null=보통). 서버가 준 유효 값을 그대로 보관한다.
  TextColumn get weightMeaning => text().nullable()();

  // v15: 합쳐진 대상 종목(종목 합치기). null = 합쳐지지 않음.
  TextColumn get mergedIntoId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SessionRow')
@TableIndex(name: 'idx_sessions_started', columns: {#startedAt})
@TableIndex(name: 'idx_sessions_ended', columns: {#endedAt})
class Sessions extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get tz => text()();
  TextColumn get note => text().nullable()();
  TextColumn get source => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // v2: 프로그램 회차 연결
  TextColumn get programInstanceId => text().nullable()();
  IntColumn get planSeq => integer().nullable()();
  TextColumn get planDayKey => text().nullable()();

  // v3
  TextColumn get importBatchId => text().nullable()();

  // v4: 예정 운동으로 시작한 세션(scheduled-workout.md §4)
  TextColumn get scheduledWorkoutId => text().nullable()();

  // v8: 운동 전 컨디션(1~5, analysis.md §2 FTG-2)
  IntColumn get readinessSleep => integer().nullable()();
  IntColumn get readinessEnergy => integer().nullable()();
  IntColumn get readinessSoreness => integer().nullable()();

  // v12: 이 운동을 한 장소(종목–기구 연동 2단계, 소프트 참조)
  TextColumn get locationId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SessionExerciseRow')
@TableIndex(name: 'idx_se_session', columns: {#sessionId})
@TableIndex(name: 'idx_se_exercise', columns: {#exerciseId})
class SessionExercises extends Table {
  TextColumn get id => text()();
  TextColumn get sessionId => text()();
  TextColumn get exerciseId => text()();
  IntColumn get position => integer()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // v2
  TextColumn get liftKey => text().nullable()();
  BoolColumn get accessory => boolean().withDefault(const Constant(false))();

  // v5: 슈퍼세트 묶음(문자열 1~8, 같은 세션에서 같은 값끼리)
  TextColumn get supersetGroup => text().nullable()();

  // v12: 종목을 한 기구(소프트 참조)와 그때의 이름 스냅샷(종목–기구 연동 2단계)
  TextColumn get machineId => text().nullable()();
  TextColumn get machineName => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('WorkoutSetRow')
@TableIndex(name: 'idx_sets_se', columns: {#sessionExerciseId})
class WorkoutSets extends Table {
  TextColumn get id => text()();
  TextColumn get sessionExerciseId => text()();
  IntColumn get position => integer()();
  BoolColumn get isWarmup => boolean().withDefault(const Constant(false))();
  RealColumn get weightKg => real().nullable()();
  RealColumn get addedWeightKg => real().nullable()();
  IntColumn get reps => integer().nullable()();
  IntColumn get durationSec => integer().nullable()();
  RealColumn get distanceM => real().nullable()();
  TextColumn get bandLevel => text().nullable()();
  RealColumn get rpe => real().nullable()();
  IntColumn get rir => integer().nullable()();
  IntColumn get restSec => integer().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // v2: 계획 값(기록 값과 별도)
  TextColumn get plannedSetKey => text().nullable()();
  IntColumn get targetReps => integer().nullable()();
  RealColumn get targetWeightKg => real().nullable()();
  BoolColumn get isAmrap => boolean().withDefault(const Constant(false))();

  // v4: 예정 운동 목표(횟수 범위 상한·RIR·휴식 목표)
  IntColumn get targetRepsMax => integer().nullable()();
  IntColumn get targetRir => integer().nullable()();
  IntColumn get targetRestSec => integer().nullable()();

  // v5: 세트 종류 NORMAL | DROP | FAILURE
  TextColumn get setType => text().withDefault(const Constant('NORMAL'))();

  // v8: 프로그램 계획의 목표 RPE(RPE 하중 세트). 기기 안에서만 쓰고 서버로 보내지 않는다.
  RealColumn get targetRpe => real().nullable()();

  // v10: 시간 세트 목표(초, DOUBLE이면 상한)와 총 반복 목표(최소·최대). 기기 안에서만 쓴다.
  IntColumn get targetDurationSec => integer().nullable()();
  IntColumn get targetDurationMaxSec => integer().nullable()();
  IntColumn get totalRepsMin => integer().nullable()();
  IntColumn get totalRepsMax => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// v4: 하루짜리 예정 운동. 종목·세트는 itemsJson 하나(문서 단위 동기화).
@DataClassName('ScheduledWorkoutRow')
@TableIndex(name: 'idx_scheduled_date', columns: {#plannedDate})
class ScheduledWorkouts extends Table {
  TextColumn get id => text()();

  /// YYYY-MM-DD(현지 날짜).
  TextColumn get plannedDate => text()();
  TextColumn get title => text()();
  TextColumn get note => text().nullable()();

  /// ScheduledItem 목록 JSON.
  TextColumn get itemsJson => text().withDefault(const Constant('[]'))();
  DateTimeColumn get skippedAt => dateTime().nullable()();
  TextColumn get source => text().nullable()();
  TextColumn get importBatchId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BodyMeasurementRow')
@TableIndex(name: 'idx_body_measured', columns: {#measuredAt})
class BodyMeasurements extends Table {
  TextColumn get id => text()();
  DateTimeColumn get measuredAt => dateTime()();

  /// v6: 체중도 비울 수 있다(체지방률·골격근량만 잰 날). 셋 중 하나 이상은 앱이 보장한다.
  RealColumn get weightKg => real().nullable()();
  TextColumn get source => text().withDefault(const Constant('MANUAL'))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // v3
  TextColumn get importBatchId => text().nullable()();

  // v6
  RealColumn get bodyFatPct => real().nullable()();
  RealColumn get skeletalMuscleKg => real().nullable()();

  // v11 체성분 확장(v2.0 body-composition.md §2)
  RealColumn get bodyFatMassKg => real().nullable()();
  RealColumn get leanBodyMassKg => real().nullable()();
  RealColumn get totalBodyWaterKg => real().nullable()();
  RealColumn get proteinKg => real().nullable()();
  RealColumn get mineralKg => real().nullable()();
  RealColumn get boneMassKg => real().nullable()();
  IntColumn get visceralFatLevel => integer().nullable()();
  IntColumn get bmrKcal => integer().nullable()();
  IntColumn get inbodyScore => integer().nullable()();
  TextColumn get externalKey => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// v6: 1RM 측정(실측 TESTED·환산 CALCULATED). 동기화 대상(entity 'one_rm_measurement', body-strength.md §2).
@DataClassName('OneRmRow')
@TableIndex(name: 'idx_one_rm_exercise', columns: {#exerciseId, #measuredAt})
class OneRmMeasurements extends Table {
  TextColumn get id => text()();
  TextColumn get exerciseId => text()();
  RealColumn get weightKg => real()();
  DateTimeColumn get measuredAt => dateTime()();

  /// TESTED | CALCULATED
  TextColumn get method => text().withDefault(const Constant('TESTED'))();
  IntColumn get reps => integer().nullable()();
  RealColumn get sourceWeightKg => real().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get importBatchId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// v13(종목–기구 연동 3단계): 측정에 붙인 기구. 이름은 스냅샷.
  TextColumn get machineId => text().nullable()();
  TextColumn get machineName => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// 아직 서버에 못 보낸 변경. 같은 (entity, entityId)는 한 줄로 합친다.
@DataClassName('OutboxRow')
@TableIndex(name: 'idx_outbox_entity', columns: {#entity, #entityId}, unique: true)
class Outbox extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// [SyncEntity] 이름(workout_session 등).
  TextColumn get entity => text()();
  TextColumn get entityId => text()();

  /// [ChangeOp] 이름.
  TextColumn get op => text()();
  TextColumn get parentId => text().nullable()();

  /// UPSERT의 엔티티 필드 JSON(중첩 없음). DELETE면 null.
  TextColumn get payload => text().nullable()();
  DateTimeColumn get clientUpdatedAt => dateTime()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
}

@DataClassName('SyncStateRow')
class SyncState extends Table {
  /// 항상 1.
  IntColumn get id => integer()();
  IntColumn get lastServerSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Exercises,
    Sessions,
    SessionExercises,
    WorkoutSets,
    BodyMeasurements,
    OneRmMeasurements,
    ScheduledWorkouts,
    Outbox,
    SyncState,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 15;

  /// v11 체성분 확장 열.
  List<GeneratedColumn> get _bodyCompositionColumns => [
    bodyMeasurements.bodyFatMassKg,
    bodyMeasurements.leanBodyMassKg,
    bodyMeasurements.totalBodyWaterKg,
    bodyMeasurements.proteinKg,
    bodyMeasurements.mineralKg,
    bodyMeasurements.boneMassKg,
    bodyMeasurements.visceralFatLevel,
    bodyMeasurements.bmrKcal,
    bodyMeasurements.inbodyScore,
    bodyMeasurements.externalKey,
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await into(syncState).insert(SyncStateCompanion.insert(id: const Value(1)));
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(sessions, sessions.programInstanceId);
        await m.addColumn(sessions, sessions.planSeq);
        await m.addColumn(sessions, sessions.planDayKey);
        await m.addColumn(sessionExercises, sessionExercises.liftKey);
        await m.addColumn(sessionExercises, sessionExercises.accessory);
        await m.addColumn(workoutSets, workoutSets.plannedSetKey);
        await m.addColumn(workoutSets, workoutSets.targetReps);
        await m.addColumn(workoutSets, workoutSets.targetWeightKg);
        await m.addColumn(workoutSets, workoutSets.isAmrap);
      }
      if (from < 3) {
        await m.addColumn(exercises, exercises.source);
        await m.addColumn(exercises, exercises.importBatchId);
        await m.addColumn(sessions, sessions.importBatchId);
        await m.addColumn(bodyMeasurements, bodyMeasurements.importBatchId);
      }
      if (from < 4) {
        await m.createTable(scheduledWorkouts);
        await m.addColumn(sessions, sessions.scheduledWorkoutId);
        await m.addColumn(workoutSets, workoutSets.targetRepsMax);
        await m.addColumn(workoutSets, workoutSets.targetRir);
        await m.addColumn(workoutSets, workoutSets.targetRestSec);
      }
      if (from < 5) {
        await m.addColumn(sessionExercises, sessionExercises.supersetGroup);
        await m.addColumn(workoutSets, workoutSets.setType);
      }
      if (from < 6) {
        // 체중을 NULL 허용으로 바꾸려면 테이블을 다시 만들어야 한다(행은 그대로 옮겨진다).
        await m.alterTable(
          TableMigration(
            bodyMeasurements,
            newColumns: [
              bodyMeasurements.bodyFatPct,
              bodyMeasurements.skeletalMuscleKg,
              // 테이블을 현재 정의로 다시 만들므로 v11 열도 여기서 같이 생긴다(아래 from < 11 은 건너뜀).
              ..._bodyCompositionColumns,
            ],
          ),
        );
        await m.createTable(oneRmMeasurements);
        await m.createIndex(idxOneRmExercise);
      }
      if (from < 7) {
        await m.addColumn(exercises, exercises.equipment);
      }
      if (from < 8) {
        await m.addColumn(sessions, sessions.readinessSleep);
        await m.addColumn(sessions, sessions.readinessEnergy);
        await m.addColumn(sessions, sessions.readinessSoreness);
      }
      if (from < 9) {
        await m.addColumn(workoutSets, workoutSets.targetRpe);
      }
      if (from < 10) {
        await m.addColumn(workoutSets, workoutSets.targetDurationSec);
        await m.addColumn(workoutSets, workoutSets.targetDurationMaxSec);
        await m.addColumn(workoutSets, workoutSets.totalRepsMin);
        await m.addColumn(workoutSets, workoutSets.totalRepsMax);
      }
      if (from >= 6 && from < 11) {
        // v2.0 체성분 확장: 모두 NULL 허용 열이라 addColumn 으로 충분하다.
        for (final c in _bodyCompositionColumns) {
          await m.addColumn(bodyMeasurements, c);
        }
      }
      if (from < 12) {
        // 종목–기구 연동 2단계: 기존 행은 모두 null(장소·기구 모름).
        await m.addColumn(sessions, sessions.locationId);
        await m.addColumn(sessionExercises, sessionExercises.machineId);
        await m.addColumn(sessionExercises, sessionExercises.machineName);
      }
      if (from < 13) {
        // 종목–기구 연동 3단계: 1RM 측정에 기구. 기존 행은 null(기구 지정 안 함).
        // from < 6 이면 위에서 현재 정의로 표를 새로 만들었으므로 열이 이미 있다(있으면 건너뜀).
        final cols = {
          for (final r in await customSelect('PRAGMA table_info(one_rm_measurements)').get()) r.read<String>('name'),
        };
        if (cols.isEmpty) {
          await m.createTable(oneRmMeasurements);
          await m.createIndex(idxOneRmExercise);
        } else {
          if (!cols.contains('machine_id')) await m.addColumn(oneRmMeasurements, oneRmMeasurements.machineId);
          if (!cols.contains('machine_name')) await m.addColumn(oneRmMeasurements, oneRmMeasurements.machineName);
        }
      }
      if (from < 14) {
        // AI 처방 3단계: 종목 무게 의미(PER_HAND·ASSISTED). 기존 행은 null(서버 pull 로 채워짐).
        // 표가 없으면(시험용 부분 스키마) 새로 만들고, 열이 이미 있으면 건너뜀.
        final cols = {
          for (final r in await customSelect('PRAGMA table_info(exercises)').get()) r.read<String>('name'),
        };
        if (cols.isEmpty) {
          await m.createTable(exercises);
        } else if (!cols.contains('weight_meaning')) {
          await m.addColumn(exercises, exercises.weightMeaning);
        }
      }
      if (from < 15) {
        // 종목 합치기: 종목에 mergedIntoId. 열이 이미 있으면 건너뜀(멱등).
        final cols = {for (final r in await customSelect('PRAGMA table_info(exercises)').get()) r.read<String>('name')};
        if (cols.isNotEmpty && !cols.contains('merged_into_id')) {
          await m.addColumn(exercises, exercises.mergedIntoId);
        }
      }
    },
  );

  // ---------- sync_state ----------

  Future<int> getLastServerSeq() async {
    final row = await (select(syncState)..where((t) => t.id.equals(1))).getSingleOrNull();
    return row?.lastServerSeq ?? 0;
  }

  Future<void> setLastServerSeq(int seq) =>
      into(syncState).insertOnConflictUpdate(SyncStateCompanion(id: const Value(1), lastServerSeq: Value(seq)));

  // ---------- outbox ----------

  /// 같은 엔티티의 미전송 항목이 있으면 그 자리(오래된 id)에서 내용만 바꾼다. 부모 먼저 보내는 순서를 유지하려는 것.
  Future<void> enqueue({
    required SyncEntity entity,
    required String entityId,
    required ChangeOp op,
    String? parentId,
    Map<String, Object?>? payload,
    required DateTime clientUpdatedAt,
  }) async {
    final json = op == ChangeOp.DELETE || payload == null ? null : jsonEncode(payload);
    final existing = await (select(
      outbox,
    )..where((t) => t.entity.equals(entity.name) & t.entityId.equals(entityId))).getSingleOrNull();
    if (existing == null) {
      await into(outbox).insert(
        OutboxCompanion.insert(
          entity: entity.name,
          entityId: entityId,
          op: op.name,
          parentId: Value(parentId),
          payload: Value(json),
          clientUpdatedAt: clientUpdatedAt,
        ),
      );
    } else {
      await (update(outbox)..where((t) => t.id.equals(existing.id))).write(
        OutboxCompanion(
          op: Value(op.name),
          parentId: Value(parentId),
          payload: Value(json),
          clientUpdatedAt: Value(clientUpdatedAt),
          attempts: const Value(0),
          lastError: const Value(null),
        ),
      );
    }
  }

  Stream<int> watchOutboxCount() {
    final c = outbox.id.count();
    return (selectOnly(outbox)..addColumns([c])).map((r) => r.read(c) ?? 0).watchSingle();
  }

  Future<int> outboxCount() async {
    final c = outbox.id.count();
    return (selectOnly(outbox)..addColumns([c])).map((r) => r.read(c) ?? 0).getSingle();
  }

  /// 모든 테이블을 비운다(로그아웃·계정 삭제). lastServerSeq도 0으로.
  Future<void> wipe() => transaction(() async {
    for (final t in allTables) {
      await delete(t).go();
    }
    await into(syncState).insert(SyncStateCompanion.insert(id: const Value(1)));
  });
}
