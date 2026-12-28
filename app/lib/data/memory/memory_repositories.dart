// 메모리 구현. 위젯 테스트와, 로컬 DB가 붙기 전 화면 개발용. 트랙 리드 소유.
import 'dart:async';

import '../../core/api/ai_dto.dart';
import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/api/history_dto.dart';
import '../../core/api/merge_dto.dart';
import '../../core/api/place_dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/api/stats_dto.dart';
import '../../core/ids.dart';
import '../../core/pr_calc.dart';
import '../../core/pr_lower.dart';
import '../../domain/repositories.dart';

class _Bus<T> {
  final _c = StreamController<void>.broadcast();
  Stream<T> watch(T Function() read) async* {
    yield read();
    yield* _c.stream.map((_) => read());
  }

  void emit() => _c.add(null);
}

class MemoryExerciseRepository implements ExerciseRepository {
  final Map<String, Exercise> _items = {};
  final _bus = _Bus<List<Exercise>>();
  final DateTime Function() now;

  MemoryExerciseRepository({List<Exercise> seed = const [], DateTime Function()? now})
    : now = now ?? (() => DateTime.now().toUtc()) {
    for (final e in seed) {
      _items[e.id] = e;
    }
  }

  List<Exercise> _sorted() => _items.values.toList()..sort((a, b) => a.nameKo.compareTo(b.nameKo));

  @override
  Stream<List<Exercise>> watchAll() => _bus.watch(_sorted);

  @override
  Future<List<Exercise>> search({String? query, Muscle? muscle, ExerciseType? type}) async {
    final q = query?.trim().toLowerCase();
    return _sorted().where((e) {
      if (muscle != null && e.primaryMuscle != muscle && !e.secondaryMuscles.contains(muscle)) return false;
      if (type != null && e.type != type) return false;
      if (q != null && q.isNotEmpty) {
        return e.nameKo.toLowerCase().contains(q) || (e.nameEn?.toLowerCase().contains(q) ?? false);
      }
      return true;
    }).toList();
  }

  @override
  Future<Exercise?> byId(String id) async => _items[id];

  Exercise _fromInput(ExerciseInput i) => Exercise(
    id: i.id,
    nameKo: i.nameKo,
    nameEn: i.nameEn,
    type: i.type,
    primaryMuscle: i.primaryMuscle,
    secondaryMuscles: i.secondaryMuscles,
    equipment: i.equipment,
    weightMeaning: i.weightMeaning,
    builtIn: false,
    updatedAt: now(),
  );

  @override
  Future<Exercise> createCustom(ExerciseInput input) async {
    final e = _fromInput(input);
    _items[e.id] = e;
    _bus.emit();
    return e;
  }

  @override
  Future<Exercise> updateCustom(ExerciseInput input) async {
    final old = _items[input.id];
    if (old == null || old.builtIn) throw StateError('not a custom exercise: ${input.id}');
    return createCustom(input);
  }

  @override
  Future<void> deleteCustom(String id) async {
    if (_items[id]?.builtIn ?? true) throw StateError('not a custom exercise: $id');
    _items.remove(id);
    _bus.emit();
  }

  @override
  Future<void> refreshFromServer() async {}
}

class MemorySessionRepository implements SessionRepository {
  final Map<String, Session> _sessions = {};
  final _bus = _Bus<Object?>();
  final DateTime Function() now;
  MemorySessionRepository({DateTime Function()? now}) : now = now ?? (() => DateTime.now().toUtc());

  Session? _active() => _sessions.values.where((s) => s.isActive).firstOrNull;

  ({Session session, int exIndex})? _findSe(String seId) {
    for (final s in _sessions.values) {
      final i = s.exercises.indexWhere((e) => e.id == seId);
      if (i >= 0) return (session: s, exIndex: i);
    }
    return null;
  }

  Session _copy(
    Session s, {
    DateTime? startedAt,
    DateTime? Function()? endedAt,
    String? Function()? note,
    List<SessionExercise>? exercises,
    String? Function()? locationId,
  }) => Session(
    id: s.id,
    startedAt: startedAt ?? s.startedAt,
    endedAt: endedAt != null ? endedAt() : s.endedAt,
    tz: s.tz,
    note: note != null ? note() : s.note,
    source: s.source,
    exercises: exercises ?? s.exercises,
    updatedAt: now(),
    programInstanceId: s.programInstanceId,
    planSeq: s.planSeq,
    planDayKey: s.planDayKey,
    scheduledWorkoutId: s.scheduledWorkoutId,
    readiness: s.readiness,
    locationId: locationId != null ? locationId() : s.locationId,
  );

  SessionExercise _copySe(
    SessionExercise e, {
    int? position,
    String? Function()? note,
    List<WorkoutSet>? sets,
    String? exerciseId,
    String? Function()? supersetGroup,
    ({String? id, String? name})? machine,
  }) => SessionExercise(
    id: e.id,
    exerciseId: exerciseId ?? e.exerciseId,
    position: position ?? e.position,
    note: note != null ? note() : e.note,
    sets: sets ?? e.sets,
    liftKey: e.liftKey,
    accessory: e.accessory,
    supersetGroup: supersetGroup != null ? supersetGroup() : e.supersetGroup,
    machineId: machine != null ? machine.id : e.machineId,
    machineName: machine != null ? machine.name : e.machineName,
  );

  void _put(Session s) {
    _sessions[s.id] = s;
    _bus.emit();
  }

  @override
  Stream<Session?> watchActiveSession() => _bus.watch(_active).cast<Session?>();

  @override
  Stream<Session?> watchSession(String id) => _bus.watch(() => _sessions[id]).cast<Session?>();

  @override
  Stream<List<SessionSummary>> watchRecentSessions({int limit = 20, String? locationFilter}) => _bus.watch(() {
    final list = _sessions.values
        .where((s) => locationFilter == null || (locationFilter == noLocationFilter ? s.locationId == null : s.locationId == locationFilter))
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list.take(limit).map(summarize).toList();
  }).cast<List<SessionSummary>>();

  @override
  Stream<List<SessionSummary>> watchSessionsBetween(DateTime fromUtc, DateTime toUtc) => _bus.watch(() {
    final list = _sessions.values
        .where((s) => s.endedAt != null && !s.startedAt.isBefore(fromUtc) && s.startedAt.isBefore(toUtc))
        .toList()
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    return list.map(summarize).toList();
  }).cast<List<SessionSummary>>();

  @override
  Stream<List<Session>> watchFinishedSessions() => _bus.watch(() {
    final list = _sessions.values.where((s) => s.endedAt != null).toList()
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    return list;
  }).cast<List<Session>>();

  @override
  Stream<Map<String, int>> watchPrCounts(E1rmFormula formula, {Set<String> lowerIsBetter = const {}}) => _bus.watch(() {
    final sets = <PrSet>[];
    for (final s in _sessions.values) {
      for (final e in s.exercises) {
        for (final w in e.sets) {
          final p = PrSet.from(
            sessionId: s.id,
            startedAt: s.startedAt,
            exerciseId: e.exerciseId,
            isWarmup: w.isWarmup,
            completedAt: w.completedAt,
            weightKg: w.weightKg,
            reps: w.reps,
            machineId: e.machineId,
          );
          if (p != null) sets.add(p);
        }
      }
    }
    return prCountsWithLower(sets, formula, lowerIsBetter);
  }).cast<Map<String, int>>();

  /// SessionSummary 계산 규칙(openapi): setCount·totalVolumeKg는 워밍업 제외, 완료 여부와 무관하게 값이 있는 세트.
  static SessionSummary summarize(Session s) {
    var sets = 0;
    var volume = 0.0;
    for (final e in s.exercises) {
      for (final w in e.sets.where((w) => !w.isWarmup)) {
        sets++;
        volume += (w.weightKg ?? 0) * (w.reps ?? 0);
      }
    }
    return SessionSummary(
      id: s.id,
      startedAt: s.startedAt,
      endedAt: s.endedAt,
      tz: s.tz,
      exerciseCount: s.exercises.length,
      setCount: sets,
      totalVolumeKg: volume,
      locationId: s.locationId,
    );
  }

  @override
  Stream<List<ScheduledLink>> watchScheduledLinks() => _bus.watch(
    () => [
      for (final s in _sessions.values)
        if (s.scheduledWorkoutId != null)
          ScheduledLink(scheduledWorkoutId: s.scheduledWorkoutId!, sessionId: s.id, endedAt: s.endedAt),
    ],
  ).cast<List<ScheduledLink>>();

  @override
  Future<Session> startSession({
    required String tz,
    PlannedWorkout? plan,
    ScheduledWorkout? scheduled,
    Readiness? readiness,
    String? locationId,
  }) async {
    final a = _active();
    if (a != null) return a;
    final s = Session(
      id: newId(),
      locationId: locationId,
      startedAt: now(),
      tz: tz,
      source: SessionSource.APP,
      updatedAt: now(),
      programInstanceId: plan?.instanceId,
      planSeq: plan?.planSeq,
      planDayKey: plan?.dayKey,
      scheduledWorkoutId: plan == null ? scheduled?.id : null,
      readiness: readiness == null || readiness.isEmpty ? null : readiness,
      exercises: [
        if (plan == null && scheduled != null)
          for (var ei = 0; ei < scheduled.items.length; ei++)
            SessionExercise(
              id: newId(),
              exerciseId: scheduled.items[ei].exerciseId,
              position: ei,
              note: scheduled.items[ei].note,
              sets: [
                for (var si = 0; si < scheduled.items[ei].sets.length; si++)
                  scheduled.items[ei].sets[si].toWorkoutSet(
                    id: newId(),
                    position: si,
                    restSec: scheduled.items[ei].restSec,
                  ),
              ],
            ),
        if (plan != null)
          for (var ei = 0; ei < plan.exercises.length; ei++)
            if (plan.exercises[ei].exerciseId != null)
            SessionExercise(
              id: newId(),
              exerciseId: plan.exercises[ei].exerciseId!,
              position: ei,
              liftKey: plan.exercises[ei].key,
              accessory: plan.exercises[ei].accessory,
              supersetGroup: plan.exercises[ei].superset,
              machineId: plan.exercises[ei].machine?.id,
              machineName: plan.exercises[ei].machine?.name,
              sets: [
                for (var si = 0; si < plan.exercises[ei].sets.length; si++)
                  WorkoutSet(
                    id: newId(),
                    position: si,
                    isWarmup: plan.exercises[ei].sets[si].isWarmup,
                    weightKg: plan.exercises[ei].sets[si].targetWeightKg,
                    reps: plan.exercises[ei].sets[si].isTimed || plan.exercises[ei].sets[si].totalReps != null
                        ? null
                        : plan.exercises[ei].sets[si].targetReps,
                    plannedSetKey: plan.exercises[ei].sets[si].plannedSetKey,
                    targetReps: plan.exercises[ei].sets[si].targetReps,
                    targetWeightKg: plan.exercises[ei].sets[si].targetWeightKg,
                    isAmrap: plan.exercises[ei].sets[si].isAmrap,
                    targetRepsMax: plan.exercises[ei].sets[si].targetRepsMax,
                    targetRestSec: plan.exercises[ei].sets[si].restSec,
                    setType: plan.exercises[ei].sets[si].isDrop ? SetType.DROP : SetType.NORMAL,
                    targetRpe: plan.exercises[ei].sets[si].targetRpe,
                    targetDurationSec: plan.exercises[ei].sets[si].targetDurationSec,
                    targetDurationMaxSec: plan.exercises[ei].sets[si].targetDurationMaxSec,
                    totalRepsMin: plan.exercises[ei].sets[si].totalReps?.min,
                    totalRepsMax: plan.exercises[ei].sets[si].totalReps?.max,
                  ),
              ],
            ),
      ],
    );
    _put(s);
    return s;
  }

  @override
  Future<void> reorderExercises(String sessionId, List<String> sessionExerciseIds) async {
    final s = _sessions[sessionId]!;
    final byId = {for (final e in s.exercises) e.id: e};
    _put(
      _copy(
        s,
        exercises: [
          for (var i = 0; i < sessionExerciseIds.length; i++) _copySe(byId[sessionExerciseIds[i]]!, position: i),
        ],
      ),
    );
  }

  @override
  Future<void> reorderSets(String sessionExerciseId, List<String> setIds) async {
    final f = _findSe(sessionExerciseId)!;
    final se = f.session.exercises[f.exIndex];
    final byId = {for (final w in se.sets) w.id: w};
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(
      se,
      sets: [for (var i = 0; i < setIds.length; i++) byId[setIds[i]]!.copyWith(position: i)],
    );
    _put(_copy(f.session, exercises: list));
  }

  @override
  Future<void> updateSessionTimes(String sessionId, {DateTime? startedAt, DateTime? endedAt}) async {
    final s = _sessions[sessionId]!;
    _put(_copy(s, startedAt: startedAt, endedAt: endedAt == null ? null : () => endedAt));
  }

  @override
  Future<Set<int>> planSeqsUsed(String instanceId) async => {
    for (final s in _sessions.values)
      if (s.programInstanceId == instanceId && s.planSeq != null) s.planSeq!,
  };

  @override
  Future<Session?> lastSessionForDay(String instanceId, String dayKey, {String? excludeSessionId}) async {
    final list =
        _sessions.values
            .where(
              (s) =>
                  !s.isActive &&
                  s.programInstanceId == instanceId &&
                  s.planDayKey == dayKey &&
                  s.id != excludeSessionId,
            )
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list.firstOrNull;
  }

  @override
  Future<DateTime?> lastEndedAtForInstance(String instanceId) async {
    DateTime? best;
    for (final s in _sessions.values) {
      final e = s.endedAt;
      if (s.programInstanceId != instanceId || e == null) continue;
      if (best == null || e.isAfter(best)) best = e;
    }
    return best;
  }

  @override
  Future<void> endSession(String sessionId) async => _put(_copy(_sessions[sessionId]!, endedAt: () => now()));

  @override
  Future<void> updateSessionNote(String sessionId, String? note) async =>
      _put(_copy(_sessions[sessionId]!, note: () => note));

  @override
  Future<void> deleteSession(String sessionId) async {
    _sessions.remove(sessionId);
    _bus.emit();
  }

  @override
  Future<SessionExercise> addExercise(
    String sessionId,
    String exerciseId, {
    bool accessory = false,
    String? machineId,
    String? machineName,
  }) async {
    final s = _sessions[sessionId]!;
    final pos = s.exercises.isEmpty ? 0 : s.exercises.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;
    final se = SessionExercise(
      id: newId(),
      exerciseId: exerciseId,
      position: pos,
      accessory: accessory,
      machineId: machineId,
      machineName: machineName,
    );
    _put(_copy(s, exercises: [...s.exercises, se]));
    return se;
  }

  @override
  Future<void> removeExercise(String sessionExerciseId) async {
    final f = _findSe(sessionExerciseId)!;
    _put(_copy(f.session, exercises: [...f.session.exercises]..removeAt(f.exIndex)));
  }

  @override
  Future<void> updateExerciseNote(String sessionExerciseId, String? note) async {
    final f = _findSe(sessionExerciseId)!;
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(list[f.exIndex], note: () => note);
    _put(_copy(f.session, exercises: list));
  }

  @override
  Future<void> setExerciseSuperset(String sessionExerciseId, String? group) async {
    final f = _findSe(sessionExerciseId)!;
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(list[f.exIndex], supersetGroup: () => group);
    _put(_copy(f.session, exercises: list));
  }

  @override
  Future<void> swapExercise(String sessionExerciseId, String exerciseId) async {
    final f = _findSe(sessionExerciseId)!;
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(list[f.exIndex], exerciseId: exerciseId);
    _put(_copy(f.session, exercises: list));
  }

  @override
  Future<WorkoutSet> addSet(String sessionExerciseId, WorkoutSet draft) async {
    final f = _findSe(sessionExerciseId)!;
    final se = f.session.exercises[f.exIndex];
    final pos = se.sets.isEmpty ? 0 : se.sets.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;
    final set = draft.copyWith(position: pos);
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(se, sets: [...se.sets, set]);
    _put(_copy(f.session, exercises: list));
    return set;
  }

  void _editSet(String setId, List<WorkoutSet> Function(List<WorkoutSet> sets, int i) edit) {
    for (final s in _sessions.values) {
      for (var ei = 0; ei < s.exercises.length; ei++) {
        final se = s.exercises[ei];
        final i = se.sets.indexWhere((w) => w.id == setId);
        if (i >= 0) {
          final list = [...s.exercises];
          list[ei] = _copySe(se, sets: edit([...se.sets], i));
          _put(_copy(s, exercises: list));
          return;
        }
      }
    }
    throw StateError('set not found: $setId');
  }

  @override
  Future<void> updateSet(WorkoutSet set) async => _editSet(set.id, (sets, i) => sets..[i] = set);

  @override
  Future<void> deleteSet(String setId) async => _editSet(setId, (sets, i) => sets..removeAt(i));

  @override
  Future<LastSets?> lastSetsFor(String exerciseId, {String? excludeSessionId, String? machineId, String? locationId}) async {
    final list = _sessions.values
        .where((s) => !s.isActive && s.id != excludeSessionId && (locationId == null || s.locationId == locationId))
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final s in list) {
      final se = s.exercises
          .where((e) => e.exerciseId == exerciseId && (machineId == null || e.machineId == machineId))
          .firstOrNull;
      if (se != null && se.sets.isNotEmpty) return LastSets(sessionId: s.id, startedAt: s.startedAt, sets: se.sets, locationId: s.locationId);
    }
    return null;
  }

  @override
  Future<void> setSessionLocation(String sessionId, String? locationId) async =>
      _put(_copy(_sessions[sessionId]!, locationId: () => locationId));

  @override
  Future<void> setExerciseMachine(String sessionExerciseId, {String? machineId, String? machineName}) async {
    final f = _findSe(sessionExerciseId)!;
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(list[f.exIndex], machine: (id: machineId, name: machineName));
    _put(_copy(f.session, exercises: list));
  }

  @override
  Future<SessionExercise> splitExercise(
    String sessionExerciseId, {
    required List<String> moveSetIds,
    String? machineId,
    String? machineName,
  }) async {
    final f = _findSe(sessionExerciseId)!;
    final se = f.session.exercises[f.exIndex];
    final moving = [
      for (final w in se.sets)
        if (moveSetIds.contains(w.id)) w,
    ];
    final created = SessionExercise(
      id: newId(),
      exerciseId: se.exerciseId,
      position: se.position + 1,
      liftKey: se.liftKey,
      accessory: se.accessory,
      supersetGroup: se.supersetGroup,
      machineId: machineId,
      machineName: machineName,
      sets: [for (var i = 0; i < moving.length; i++) moving[i].copyWith(id: newId(), position: i)],
    );
    final list = [...f.session.exercises];
    list[f.exIndex] = _copySe(se, sets: [
      for (final w in se.sets)
        if (!moveSetIds.contains(w.id)) w,
    ]);
    list.insert(f.exIndex + 1, created);
    for (var i = 0; i < list.length; i++) {
      if (list[i].position != i) list[i] = _copySe(list[i], position: i);
    }
    _put(_copy(f.session, exercises: list));
    return list[f.exIndex + 1];
  }

  @override
  Future<String?> lastMachineIdFor(String locationId, String exerciseId, {String? excludeSessionId}) async {
    final list = _sessions.values.where((s) => s.locationId == locationId && s.id != excludeSessionId).toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final s in list) {
      final se = s.exercises.where((e) => e.exerciseId == exerciseId && e.machineId != null).firstOrNull;
      if (se != null) return se.machineId;
    }
    return null;
  }
}

class MemoryScheduledWorkoutRepository implements ScheduledWorkoutRepository {
  final Map<String, ScheduledWorkout> _items = {};
  final _bus = _Bus<List<ScheduledWorkout>>();
  final DateTime Function() now;
  MemoryScheduledWorkoutRepository({DateTime Function()? now}) : now = now ?? (() => DateTime.now().toUtc());

  /// 테스트용: 현재 저장된(삭제 포함 안 함) 전부.
  List<ScheduledWorkout> get all => _items.values.toList();

  @override
  Stream<List<ScheduledWorkout>> watchBetween(String fromDate, String toDate) => _bus.watch(
    () => [
      for (final w in _items.values)
        if (w.plannedDate.compareTo(fromDate) >= 0 && w.plannedDate.compareTo(toDate) <= 0) w,
    ]..sort((a, b) => a.plannedDate.compareTo(b.plannedDate)),
  );

  @override
  Future<ScheduledWorkout?> byId(String id) async => _items[id];

  @override
  Future<void> upsert(ScheduledWorkout w) async {
    final old = _items[w.id];
    _items[w.id] = ScheduledWorkout(
      id: w.id,
      plannedDate: w.plannedDate,
      title: w.title,
      note: w.note,
      items: w.items,
      skippedAt: w.skippedAt,
      source: old?.source ?? w.source,
      importBatchId: old?.importBatchId ?? w.importBatchId,
      updatedAt: now(),
    );
    _bus.emit();
  }

  @override
  Future<void> delete(String id) async {
    _items.remove(id);
    _bus.emit();
  }

  @override
  Future<void> setSkipped(String id, bool skipped) async {
    final w = _items[id];
    if (w == null) return;
    _items[id] = w.copyWith(skippedAt: () => skipped ? now() : null);
    _bus.emit();
  }
}

class MemoryBodyRepository implements BodyRepository {
  final Map<String, BodyMeasurement> _items = {};
  final Set<String> _tombstones = {};
  final _bus = _Bus<List<BodyMeasurement>>();

  @override
  Stream<List<BodyMeasurement>> watchMeasurements() =>
      _bus.watch(() => _items.values.toList()..sort((a, b) => b.measuredAt.compareTo(a.measuredAt)));

  @override
  Future<void> add(BodyMeasurement m) async {
    _items[m.id] = m;
    _tombstones.remove(m.id);
    _bus.emit();
  }

  @override
  Future<void> delete(String id) async {
    if (_items.remove(id) != null) _tombstones.add(id);
    _bus.emit();
  }

  @override
  Future<Set<String>> tombstoneIds() async => Set.of(_tombstones);
}

class NoopSyncService implements SyncService {
  @override
  Stream<SyncStatus> watchStatus() => Stream.value(const SyncStatus());
  @override
  Future<void> syncNow() async {}
  @override
  void schedule({Duration delay = const Duration(seconds: 5)}) {}
}

class NoopLocalDataStore implements LocalDataStore {
  @override
  Future<void> clearAll() async {}
}

/// 테스트용 프로그램 저장소. programs/instances/plans를 직접 채워 쓴다.
class MemoryProgramRepository implements ProgramRepository {
  final Map<String, Program> programs = {};
  final Map<String, Instance> instances = {};
  final Map<String, List<PlannedWorkout>> plans = {};
  final Map<String, List<SuggestItem>> suggestions = {};

  /// 테스트가 exerciseId별 유추 기준 후보를 넣는다.
  final Map<String, List<InferenceCandidate>> inferenceCandidatesBy = {};
  final Map<String, List<Accessory>> accessoryLists = {};
  final _changes = StreamController<String>.broadcast();

  void _changed(String id) => _changes.add(id);

  @override
  Stream<String> get instanceChanges => _changes.stream;

  @override
  Future<List<ProgramSummary>> listPrograms({ProgramListSource? source}) async => [
    for (final p in programs.values)
      if (source == null || (source == ProgramListSource.TEMPLATE) == p.builtIn) p,
  ];

  @override
  Future<Program> getProgram(String id) async => programs[id] ?? (throw StateError('no program $id'));

  @override
  Future<Program> createProgram(String id, Map<String, Object?> definition) async => programs[id] = Program(
    id: id,
    name: definition['name'] as String? ?? id,
    builtIn: false,
    dayCount: (definition['days'] as List?)?.length ?? 0,
    source: ProgramSource.USER,
    definition: definition,
  );

  @override
  Future<Program> validateProgram(Map<String, Object?> definition) async => Program(
    id: '',
    name: definition['name'] as String? ?? '',
    builtIn: false,
    dayCount: (definition['days'] as List?)?.length ?? 0,
    definition: definition,
  );

  @override
  Future<Program> updateProgram(String id, {String? name, required Map<String, Object?> definition}) async {
    final old = programs[id] ?? (throw StateError('no program $id'));
    return programs[id] = Program(
      id: id,
      name: name ?? definition['name'] as String? ?? old.name,
      description: definition['description'] as String?,
      builtIn: old.builtIn,
      dayCount: (definition['days'] as List?)?.length ?? 0,
      source: old.source,
      definition: definition,
      activeInstanceIds: [
        for (final i in instances.values)
          if (i.programId == id && i.status != InstanceStatus.FINISHED) i.id,
      ],
    );
  }

  /// 인스턴스에 교체해 넣은 정의(테스트 확인용).
  final Map<String, Map<String, Object?>> instanceDefinitions = {};

  @override
  Future<Instance> replaceInstanceDefinition(
    String instanceId,
    Map<String, Object?> definition, {
    Map<String, double> tm = const {},
    Map<String, double> working = const {},
  }) async {
    final i = instances[instanceId] ?? (throw StateError('no instance $instanceId'));
    instanceDefinitions[instanceId] = definition;
    _changed(instanceId);
    return i;
  }

  @override
  Future<void> deleteProgram(String id) async => programs.remove(id);

  /// v1.2 이력(테스트용): 프로그램별 revision 목록·인스턴스별 변경 목록을 직접 채운다.
  final Map<String, List<ProgramRevisionEntry>> revisions = {};
  final Map<String, List<InstanceChange>> changes = {};
  final List<({String programId, int revision, bool applyToInstances, int? expectedRevision})> restoreCalls = [];
  final List<({String instanceId, String changeId})> revertCalls = [];

  @override
  Future<List<ProgramRevisionEntry>> programRevisions(String programId) async => revisions[programId] ?? const [];

  @override
  Future<ProgramRevisionEntry> programRevision(String programId, int revision) async =>
      (revisions[programId] ?? const []).firstWhere((e) => e.revision == revision);

  @override
  Future<void> restoreProgramRevision(
    String programId,
    int revision, {
    bool applyToInstances = false,
    int? expectedRevision,
  }) async {
    restoreCalls.add((programId: programId, revision: revision, applyToInstances: applyToInstances, expectedRevision: expectedRevision));
  }

  @override
  Future<List<InstanceChange>> listInstanceChanges(String instanceId) async => changes[instanceId] ?? const [];

  @override
  Future<String?> revertInstanceChange(String instanceId, String changeId) async {
    revertCalls.add((instanceId: instanceId, changeId: changeId));
    return null;
  }

  @override
  Future<List<SuggestItem>> suggest(String programId) async => suggestions[programId] ?? const [];

  @override
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId) async => inferenceCandidatesBy[exerciseId] ?? const [];

  /// 테스트가 programId별 미리 계산 결과를 넣는다. 없으면 입력을 그대로 돌려주고 workouts는 비운다.
  final Map<String, StartPreview> previews = {};
  final List<StartPreviewRequest> previewRequests = [];

  @override
  Future<StartPreview> previewStart(String programId, StartPreviewRequest request) async {
    previewRequests.add(request);
    return previews[programId] ?? StartPreview(inputsTm: request.tm, inputsWorking: request.working, inputsE1rm: request.e1rm);
  }

  @override
  Future<List<Instance>> listInstances({InstanceStatus? status}) async => [
    for (final i in instances.values)
      if (status == null || i.status == status) i,
  ];

  @override
  Future<Instance> getInstance(String id) async => instances[id] ?? (throw StateError('no instance $id'));

  @override
  Future<Instance> startInstance(StartInstance start) async {
    final p = programs[start.programId]!;
    final i = Instance(
      id: start.id,
      programId: p.id,
      name: p.name,
      status: InstanceStatus.ACTIVE,
      skipPolicy: start.skipPolicy,
      startDate: start.startDate,
      state: InstanceState(tm: start.tm, working: start.working, e1rm: start.e1rm, week: 1, cycle: 1, seq: 0),
    );
    instances[i.id] = i;
    _changed(i.id);
    return i;
  }

  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) async {
    patchCalls.add((instanceId: id, patch: patch));
    final old = instances[id]!;
    final st = old.state;
    // 요일은 인스턴스 정의 사본에만 반영한다(원본 프로그램은 그대로).
    Map<String, Object?>? def = old.definition;
    if (patch.weekdays.isNotEmpty) {
      final base = old.definition ?? instanceDefinitions[id] ?? programs[old.programId]!.definition;
      def = {
        ...base,
        'days': [
          for (final d in (base['days'] as List? ?? const []))
            {
              ...(d as Map).cast<String, Object?>(),
              if (patch.weekdays[d['key']] != null) 'weekday': patch.weekdays[d['key']],
            },
        ],
      };
      instanceDefinitions[id] = def;
    }
    final i = Instance(
      id: old.id,
      programId: old.programId,
      name: old.name,
      status: patch.status ?? old.status,
      skipPolicy: patch.skipPolicy ?? old.skipPolicy,
      startDate: old.startDate,
      definition: def,
      state: InstanceState(
        tm: {...st.tm, ...?patch.adjustTm},
        working: {...st.working, ...?patch.adjustWorking},
        e1rm: {...st.e1rm, ...?patch.adjustE1rm},
        stage: st.stage,
        failStreak: st.failStreak,
        week: st.week,
        cycle: st.cycle,
        seq: st.seq,
      ),
      next: old.next,
      phase: old.phase,
      weeksDone: old.weeksDone,
      totalWeeks: old.totalWeeks,
      finishedAt: old.finishedAt,
      previousInstanceId: old.previousInstanceId,
      nextInstanceId: old.nextInstanceId,
      nextError: old.nextError,
    );
    instances[id] = i;
    _changed(id);
    return i;
  }

  @override
  Future<void> deleteInstance(String id) async {
    instances.remove(id);
    _changed(id);
  }

  /// 테스트가 plan 호출(요청한 회차 수)을 확인할 때 쓴다.
  final planRequests = <({String instanceId, int count})>[];

  @override
  Future<List<PlannedWorkout>> plan(String instanceId, {int count = 3}) async {
    planRequests.add((instanceId: instanceId, count: count));
    return (plans[instanceId] ?? const []).take(count).toList();
  }

  @override
  Future<Instance> skip(String instanceId, int planSeq) async {
    final list = plans[instanceId];
    if (list != null && list.isNotEmpty && list.first.planSeq == planSeq) list.removeAt(0);
    _changed(instanceId);
    return instances[instanceId]!;
  }

  PlannedWorkout _withDate(PlannedWorkout w, {DateTime? date, required bool moved, DateTime? original}) => PlannedWorkout(
    instanceId: w.instanceId,
    planSeq: w.planSeq,
    dayIndex: w.dayIndex,
    dayKey: w.dayKey,
    dayName: w.dayName,
    week: w.week,
    cycle: w.cycle,
    scheduledDate: date,
    moved: moved,
    originalDate: original,
    confirmed: w.confirmed,
    estimatedMinutes: w.estimatedMinutes,
    exercises: w.exercises,
    phaseKey: w.phaseKey,
    phaseName: w.phaseName,
  );

  /// 서버 규칙을 흉내 낸다: 옮기면 moved=true·scheduledDate=date, FIXED_DATE면 originalDate에 원래 날짜를 둔다.
  /// 있으면 movePlanDate가 이 예외를 던진다(테스트용).
  Object? moveFailure;

  @override
  Future<PlannedWorkout> movePlanDate(String instanceId, int planSeq, DateTime date) async {
    if (moveFailure != null) throw moveFailure!;
    final list = plans[instanceId] ?? (throw StateError('no plan'));
    final i = list.indexWhere((w) => w.planSeq == planSeq);
    if (i < 0) throw StateError('no plan row');
    final w = list[i];
    final fixed = instances[instanceId]?.skipPolicy == SkipPolicy.FIXED_DATE;
    final out = _withDate(w, date: date, moved: true, original: w.moved ? w.originalDate : (fixed ? w.scheduledDate : null));
    list[i] = out;
    _changed(instanceId);
    return out;
  }

  @override
  Future<void> clearPlanDate(String instanceId, int planSeq) async {
    final list = plans[instanceId];
    final i = list?.indexWhere((w) => w.planSeq == planSeq) ?? -1;
    if (list == null || i < 0 || !list[i].moved) return;
    final w = list[i];
    list[i] = _withDate(w, date: w.originalDate, moved: false);
    _changed(instanceId);
  }

  @override
  Future<List<Accessory>> accessories(String instanceId) async => accessoryLists[instanceId] ?? const [];

  /// 테스트가 넣어 두는 추천. [recommendFailure]가 있으면 그 예외를 던진다.
  final Map<String, List<AccessoryRecommendation>> recommendations = {};
  Object? recommendFailure;
  final recommendCalls = <({String instanceId, String? locationId})>[];

  @override
  Future<List<AccessoryRecommendation>> recommendAccessories(
    String instanceId, {
    String? locationId,
    int limit = 5,
  }) async {
    recommendCalls.add((instanceId: instanceId, locationId: locationId));
    if (recommendFailure != null) throw recommendFailure!;
    return (recommendations[instanceId] ?? const []).take(limit).toList();
  }

  /// 테스트용 피로도 응답·호출 기록.
  final Map<String, FatigueResult> fatigueResults = {};
  Object? fatigueFailure;
  final List<({String instanceId, int? sleep, int? energy, int? soreness})> fatigueCalls = [];
  PlannedWorkout? deloadReply;
  Object? deloadFailure;
  final List<({String instanceId, int planSeq, bool accept})> deloadCalls = [];

  @override
  Future<FatigueResult> fatigue(String instanceId, {int? sleep, int? energy, int? soreness}) async {
    fatigueCalls.add((instanceId: instanceId, sleep: sleep, energy: energy, soreness: soreness));
    if (fatigueFailure != null) throw fatigueFailure!;
    return fatigueResults[instanceId] ?? const FatigueResult();
  }

  @override
  Future<PlannedWorkout?> deloadToday(String instanceId, int planSeq, {required bool accept}) async {
    deloadCalls.add((instanceId: instanceId, planSeq: planSeq, accept: accept));
    if (deloadFailure != null) throw deloadFailure!;
    return accept ? deloadReply : null;
  }

  @override
  Future<List<Accessory>> putAccessories(String instanceId, List<Accessory> list) async {
    accessoryLists[instanceId] = list;
    _changed(instanceId);
    return list;
  }

  /// 테스트용 기록: 호출된 swap·day-order와 실패 주입.
  final List<({String instanceId, String liftKey, String exerciseId})> swapCalls = [];
  final List<({String instanceId, String dayKey, List<int> order})> dayOrderCalls = [];

  /// v1.0 TM 제안: 종목 id별로 돌려줄 값. [tmSuggestionsFailure]를 넣으면 그 예외를 던진다(오프라인 흉내).
  final Map<String, TmSuggestions> tmSuggestionsByExercise = {};
  Object? tmSuggestionsFailure;
  final List<({String exerciseId, double? oneRmKg})> tmSuggestionCalls = [];
  final List<({String instanceId, InstancePatch patch})> patchCalls = [];
  Object? swapError;
  Object? dayOrderError;

  @override
  Future<Instance> swapLift(String instanceId, String liftKey, String exerciseId, {double? working}) async {
    if (swapError != null) throw swapError!;
    swapCalls.add((instanceId: instanceId, liftKey: liftKey, exerciseId: exerciseId));
    swapWorking.add(working);
    _changed(instanceId);
    return instances[instanceId]!;
  }

  /// 테스트용: 슬롯 후보(liftKey별)와 호출 기록.
  final Map<String, List<SlotCandidate>> slotCandidateLists = {};
  final List<({String instanceId, String liftKey, String? locationId})> slotCandidateCalls = [];
  final List<double?> swapWorking = [];
  Object? slotCandidatesError;

  @override
  Future<List<SlotCandidate>> slotCandidates(String instanceId, String liftKey, {String? locationId}) async {
    slotCandidateCalls.add((instanceId: instanceId, liftKey: liftKey, locationId: locationId));
    if (slotCandidatesError != null) throw slotCandidatesError!;
    return slotCandidateLists[liftKey] ?? const [];
  }

  @override
  Future<TmSuggestions> tmSuggestions(String exerciseId, {double? oneRmKg}) async {
    tmSuggestionCalls.add((exerciseId: exerciseId, oneRmKg: oneRmKg));
    if (tmSuggestionsFailure != null) throw tmSuggestionsFailure!;
    return tmSuggestionsByExercise[exerciseId] ?? const TmSuggestions();
  }

  @override
  Future<Map<String, List<int>>> putDayOrder(String instanceId, String dayKey, List<int> order) async {
    if (dayOrderError != null) throw dayOrderError!;
    dayOrderCalls.add((instanceId: instanceId, dayKey: dayKey, order: order));
    _changed(instanceId);
    return {dayKey: order};
  }
}

class MemoryRecordsRepository implements RecordsRepository {
  final Map<String, ExerciseRecords> recordsByExercise = {};

  /// 기구로 거른 응답('종목id|기구id 또는 none'). 없으면 [recordsByExercise].
  final Map<String, ExerciseRecords> recordsByMachine = {};
  final List<({String exerciseId, String? machineId})> recordsCalls = [];
  final Map<String, List<OneRmMeasurement>> measured = {};

  @override
  Future<ExerciseRecords> records(String exerciseId, {String? machineId}) async {
    recordsCalls.add((exerciseId: exerciseId, machineId: machineId));
    if (machineId != null) {
      final byMachine = recordsByMachine['$exerciseId|$machineId'];
      if (byMachine != null) return byMachine;
    }
    return recordsByExercise[exerciseId] ?? ExerciseRecords(exerciseId: exerciseId, formula: 'EPLEY');
  }

  @override
  Future<List<OneRmMeasurement>> oneRms(String exerciseId) async =>
      (measured[exerciseId] ?? const []).toList()..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));

  @override
  Future<OneRmMeasurement> addOneRm(String exerciseId, OneRmMeasurement m) async {
    final saved = OneRmMeasurement(
      id: m.id,
      exerciseId: exerciseId,
      weightKg: m.weightKg,
      measuredAt: m.measuredAt,
      note: m.note,
      method: m.method,
      reps: m.reps,
      sourceWeightKg: m.sourceWeightKg,
      machineId: m.machineId,
      machineName: m.machineName,
    );
    (measured[exerciseId] ??= []).add(saved);
    return saved;
  }

  @override
  Future<void> deleteOneRm(String id) async {
    for (final l in measured.values) {
      l.removeWhere((m) => m.id == id);
    }
  }
}

/// 테스트용 그래프 저장소: 넣어 둔 값을 돌려준다. [failure]를 넣으면 그 예외를 던진다(오프라인 흉내).
class MemoryStatsRepository implements StatsRepository {
  final Map<String, ExerciseProgress> progressByExercise = {};
  final Map<String, SessionComparison> comparisonBySession = {};
  Object? failure;
  final List<({String exerciseId, String? machineId})> progressCalls = [];

  @override
  Future<ExerciseProgress> progress(String exerciseId, {DateTime? from, DateTime? to, int? limit, String? machineId}) async {
    if (failure != null) throw failure!;
    progressCalls.add((exerciseId: exerciseId, machineId: machineId));
    final p = progressByExercise[exerciseId] ?? ExerciseProgress(exerciseId: exerciseId, formula: 'EPLEY');
    final pts = p.points
        .where((e) => (from == null || !e.startedAt.isBefore(from)) && (to == null || !e.startedAt.isAfter(to)))
        .where((e) => machineId == null || (e.machineId ?? noMachineKey) == machineId)
        .toList();
    final cut = limit != null && pts.length > limit ? pts.sublist(pts.length - limit) : pts;
    return ExerciseProgress(
      exerciseId: p.exerciseId,
      formula: p.formula,
      points: cut,
      bestWeight: p.bestWeight,
      bestE1rm: p.bestE1rm,
    );
  }

  @override
  Future<SessionComparison> comparison(String sessionId) async {
    if (failure != null) throw failure!;
    return comparisonBySession[sessionId] ?? SessionComparison(sessionId: sessionId, formula: 'EPLEY');
  }

  /// v1.1 집계: 넣어 둔 값을 돌려준다.
  WeeklyVolume weekly = const WeeklyVolume([]);
  final Map<SummaryPeriod, PeriodSummary> summaries = {};
  final Map<String, int?> calories = {};
  final summaryCalls = <(SummaryPeriod, DateTime)>[];

  @override
  Future<WeeklyVolume> weeklyVolume({int weeks = 8, String? tz}) async {
    if (failure != null) throw failure!;
    return weekly;
  }

  @override
  Future<PeriodSummary> summary(SummaryPeriod period, DateTime date, {String? tz}) async {
    summaryCalls.add((period, date));
    if (failure != null) throw failure!;
    return summaries[period] ?? PeriodSummary(from: formatDate(date), to: formatDate(date));
  }

  @override
  Future<int?> sessionCalories(String sessionId) async {
    if (failure != null) throw failure!;
    return calories[sessionId];
  }
}

/// 테스트용 운동 장소 저장소: 메모리 목록. [failure]가 있으면 쓰기와 읽기가 그 예외를 던진다.
class MemoryLocationRepository implements LocationRepository {
  final List<GymLocation> items = [];
  Object? failure;

  @override
  Future<List<GymLocation>> list() async {
    if (failure != null) throw failure!;
    return [...items];
  }

  @override
  Future<List<GymLocation>> cached() async => [...items];

  void _single(GymLocation l) {
    if (!l.isDefault) return;
    for (var i = 0; i < items.length; i++) {
      if (items[i].id != l.id && items[i].isDefault) items[i] = items[i].copyWith(isDefault: false);
    }
  }

  @override
  Future<GymLocation> create(GymLocation location) async {
    if (failure != null) throw failure!;
    _single(location);
    items.add(location);
    return location;
  }

  @override
  Future<GymLocation> update(GymLocation location, {Map<String, Object?>? place, DumbbellRange? dumbbellRange}) async {
    if (failure != null) throw failure!;
    updateRanges.add(dumbbellRange);
    final i = items.indexWhere((e) => e.id == location.id);
    final old = i >= 0 ? items[i] : null;
    // 서버처럼: 안 보낸 기구(PUT은 기구를 안 보낸다)·장소는 그대로 둔다. 범위는 목록으로 펼쳐 통째 교체(상태를 안 보냈으면 전부).
    var next = location;
    if (dumbbellRange != null) {
      next = next.copyWith(dumbbells: dumbbellRange.expand(), dumbbellsStatus: location.dumbbellsStatus ?? ListStatus.COMPLETE);
    }
    if (old != null) next = next.copyWith(machines: old.machines);
    if (place != null) {
      next = GymLocation(
        id: next.id,
        name: next.name,
        isDefault: next.isDefault,
        barKg: next.barKg,
        plates: next.plates,
        dumbbells: next.dumbbells,
        equipment: next.equipment,
        address: place['address'] as String?,
        lat: (place['lat'] as num?)?.toDouble(),
        lng: (place['lng'] as num?)?.toDouble(),
        placeProvider: place['provider'] as String?,
        placeId: place['placeId'] as String?,
        machines: next.machines,
        dumbbellsStatus: next.dumbbellsStatus,
        platesStatus: next.platesStatus,
        equipmentStatus: next.equipmentStatus,
        machinesStatus: next.machinesStatus,
        platesAssumed: next.platesAssumed,
        reviewItems: next.reviewItems,
      );
    } else if (old != null) {
      next = GymLocation(
        id: next.id,
        name: next.name,
        isDefault: next.isDefault,
        barKg: next.barKg,
        plates: next.plates,
        dumbbells: next.dumbbells,
        equipment: next.equipment,
        address: old.address,
        lat: old.lat,
        lng: old.lng,
        placeProvider: old.placeProvider,
        placeId: old.placeId,
        machines: next.machines,
        dumbbellsStatus: next.dumbbellsStatus,
        platesStatus: next.platesStatus,
        equipmentStatus: next.equipmentStatus,
        machinesStatus: next.machinesStatus,
        platesAssumed: next.platesAssumed,
        reviewItems: next.reviewItems,
      );
    }
    _single(next);
    if (i >= 0) items[i] = next;
    return next;
  }

  /// update 호출마다 보낸 dumbbellRange(없으면 null, 테스트용).
  final List<DumbbellRange?> updateRanges = [];

  /// 복제 호출 기록(테스트용).
  final List<({String id, String name})> copies = [];

  @override
  Future<GymLocation> copy(String id, String name) async {
    if (failure != null) throw failure!;
    copies.add((id: id, name: name));
    final src = items.firstWhere((e) => e.id == id);
    final made = GymLocation(
      id: 'copy-${copies.length}-$id',
      name: name,
      barKg: src.barKg,
      plates: src.plates,
      dumbbells: src.dumbbells,
      equipment: src.equipment,
      machines: src.machines,
    );
    items.add(made);
    return made;
  }

  @override
  Future<void> delete(String id) async {
    if (failure != null) throw failure!;
    items.removeWhere((e) => e.id == id);
  }

  /// 기구 단위 호출 기록(테스트용).
  final List<String> machineCalls = [];
  final List<Map<String, Object?>> patchBodies = [];

  int _locIndex(String locationId) {
    final i = items.indexWhere((e) => e.id == locationId);
    if (i < 0) throw StateError('no location $locationId');
    return i;
  }

  @override
  Future<GymMachine> createMachine(String locationId, GymMachine machine) async {
    machineCalls.add('POST $locationId/${machine.id}');
    if (failure != null) throw failure!;
    final i = _locIndex(locationId);
    final saved = machine.copyWith(position: items[i].machines.length);
    items[i] = items[i].copyWith(machines: [...items[i].machines, saved]);
    return saved;
  }

  @override
  Future<GymMachine> patchMachine(String locationId, GymMachine before, GymMachine after) async {
    final patch = GymMachine.patchBody(before, after);
    machineCalls.add('PATCH $locationId/${after.id}');
    patchBodies.add(patch);
    if (failure != null) throw failure!;
    final i = _locIndex(locationId);
    // 서버처럼: 앱에서 고치면 출처 USER·확인 처리. 연결 종목이 생기면 그 기구의 미연결 점검 항목이 사라진다.
    final saved = after.copyWith(verified: true);
    final src = GymMachine(
      id: saved.id,
      name: saved.name,
      kind: saved.kind,
      exerciseIds: saved.exerciseIds,
      weightSteps: saved.weightSteps,
      note: saved.note,
      emptyWeightKg: saved.emptyWeightKg,
      loadBasis: saved.loadBasis,
      ratioOverride: saved.ratioOverride,
      ratios: saved.ratios,
      brand: saved.brand,
      model: saved.model,
      isoLateral: saved.isoLateral,
      source: 'USER',
      verified: true,
      position: saved.position,
      locationId: saved.locationId,
      updatedAt: saved.updatedAt,
    );
    final loc = items[i];
    items[i] = GymLocation(
      id: loc.id,
      name: loc.name,
      isDefault: loc.isDefault,
      barKg: loc.barKg,
      plates: loc.plates,
      dumbbells: loc.dumbbells,
      equipment: loc.equipment,
      address: loc.address,
      lat: loc.lat,
      lng: loc.lng,
      placeProvider: loc.placeProvider,
      placeId: loc.placeId,
      machines: [for (final m in loc.machines) m.id == after.id ? src : m],
      dumbbellsStatus: loc.dumbbellsStatus,
      platesStatus: loc.platesStatus,
      equipmentStatus: loc.equipmentStatus,
      machinesStatus: loc.machinesStatus,
      platesAssumed: loc.platesAssumed,
      reviewItems: [
        for (final r in loc.reviewItems)
          if (!(r.code == ReviewItem.machineUnlinked && r.machineId == after.id && after.exerciseIds.isNotEmpty)) r,
      ],
    );
    return src;
  }

  @override
  Future<void> deleteMachine(String locationId, String machineId) async {
    machineCalls.add('DELETE $locationId/$machineId');
    if (failure != null) throw failure!;
    final i = _locIndex(locationId);
    items[i] = items[i].copyWith(machines: [for (final m in items[i].machines) if (m.id != machineId) m]);
  }

  /// 확인 처리 호출 기록: 기구 id 목록, 전부면 null(테스트용).
  final List<List<String>?> verifyCalls = [];

  @override
  Future<void> verifyMachines(String locationId, {List<String>? machineIds}) async {
    machineCalls.add('VERIFY $locationId');
    verifyCalls.add(machineIds);
    if (failure != null) throw failure!;
    final i = _locIndex(locationId);
    final loc = items[i];
    final next = loc.copyWith(
      machines: [for (final m in loc.machines) machineIds == null || machineIds.contains(m.id) ? m.copyWith(verified: true) : m],
    );
    // 서버가 다시 계산하는 점검 목록: 미확인이 남았는지 보고 그 항목을 지운다.
    final left = next.machines.where((m) => m.needsReview).length;
    items[i] = GymLocation(
      id: next.id,
      name: next.name,
      isDefault: next.isDefault,
      barKg: next.barKg,
      plates: next.plates,
      dumbbells: next.dumbbells,
      equipment: next.equipment,
      address: next.address,
      lat: next.lat,
      lng: next.lng,
      placeProvider: next.placeProvider,
      placeId: next.placeId,
      machines: next.machines,
      dumbbellsStatus: next.dumbbellsStatus,
      platesStatus: next.platesStatus,
      equipmentStatus: next.equipmentStatus,
      machinesStatus: next.machinesStatus,
      platesAssumed: next.platesAssumed,
      reviewItems: [
        for (final r in next.reviewItems)
          if (r.code != ReviewItem.machinesUnverified) r
          else if (left > 0)
            ReviewItem(code: r.code, message: r.message, count: left),
      ],
    );
  }

  /// 테스트가 바꾸는 지도 설정. 기본은 꺼짐.
  PlacesConfig placesConfig = PlacesConfig.off;
  List<PlaceResult> placeResults = [];
  Object? placesConfigFailure;
  int placesConfigCalls = 0;

  @override
  Future<PlacesConfig> getPlacesConfig() async {
    placesConfigCalls++;
    if (placesConfigFailure != null) throw placesConfigFailure!;
    return placesConfig;
  }

  @override
  Future<PlaceSearchPage> searchPlaces({String? query, double? lat, double? lng, int? radius, int? page}) async {
    if (failure != null) throw failure!;
    return PlaceSearchPage(items: placeResults);
  }
}

/// 테스트용 계획 캐시: 프로그램 저장소의 ACTIVE 인스턴스와 첫 계획을 그대로 보여준다.
class MemoryPlanCache implements PlanCache {
  final ProgramRepository programs;
  final _bus = StreamController<void>.broadcast();
  List<InstancePlan> _items = const [];
  MemoryPlanCache(this.programs);

  @override
  Stream<List<InstancePlan>> watchActive() async* {
    yield _items;
    yield* _bus.stream.map((_) => _items);
  }

  @override
  Future<void> refresh({String? instanceId}) async {
    final list = await programs.listInstances(status: InstanceStatus.ACTIVE);
    _items = [for (final i in list) InstancePlan(instance: i, next: (await programs.plan(i.id, count: 1)).firstOrNull)];
    _bus.add(null);
  }

  @override
  Future<PlannedWorkout?> nextPlan(String instanceId) async => (await programs.plan(instanceId, count: 1)).firstOrNull;
}

/// 테스트용 가져오기 저장소. nextPreview/nextOutcome을 채워 서버 응답을 흉내 낸다.
class MemoryImportRepository implements ImportRepository {
  ImportPreview nextPreview = const ImportPreview(valid: true);

  /// null이면 저장 성공(새 묶음)으로 응답한다.
  ImportOutcome? nextOutcome;
  final List<ImportRequest> submitted = [];
  final List<ImportBatch> batches = [];
  final Map<String, List<ImportItem>> items = {};
  final DateTime Function() now;
  MemoryImportRepository({DateTime Function()? now}) : now = now ?? (() => DateTime.now().toUtc());

  @override
  String get importSchemaUrl => 'https://api.test/v1/public/schema/import.json';
  @override
  String get programSchemaUrl => 'https://api.test/v1/public/schema/program.json';

  @override
  Future<ImportPreview> preview(ImportRequest request) async => nextPreview;

  @override
  Future<ImportOutcome> submit(ImportRequest request) async {
    submitted.add(request);
    final o = nextOutcome;
    if (o != null) return o;
    final b = ImportBatch(
      id: newId(),
      createdAt: now(),
      channel: ImportChannel.APP_JSON,
      clientName: request.clientName,
      summary: {'sessions': (request.bundle['sessions'] as List?)?.length ?? 0},
    );
    batches.insert(0, b);
    return ImportOutcome.saved(b);
  }

  @override
  Future<List<ImportBatch>> history({DateTime? before, int limit = 20}) async =>
      batches.where((b) => before == null || b.createdAt.isBefore(before)).take(limit).toList();

  @override
  Future<ImportBatchDetail> detail(String batchId) async {
    final b = batches.firstWhere((b) => b.id == batchId);
    return ImportBatchDetail(
      id: b.id,
      createdAt: b.createdAt,
      channel: b.channel,
      clientName: b.clientName,
      note: b.note,
      summary: b.summary,
      revertedAt: b.revertedAt,
      items: items[batchId] ?? const [],
    );
  }

  @override
  Future<ImportBatch> revert(String batchId) async {
    final i = batches.indexWhere((b) => b.id == batchId);
    final b = batches[i];
    if (b.isReverted) return b;
    final r = ImportBatch(
      id: b.id,
      createdAt: b.createdAt,
      channel: b.channel,
      clientName: b.clientName,
      note: b.note,
      summary: b.summary,
      revertedAt: now(),
    );
    batches[i] = r;
    return r;
  }
}

class MemoryDeletionRequestRepository implements DeletionRequestRepository {
  final List<DeletionRequest> requests = [];
  final DateTime Function() now;
  MemoryDeletionRequestRepository({DateTime Function()? now}) : now = now ?? (() => DateTime.now().toUtc());

  @override
  Future<List<DeletionRequest>> list({DeletionStatus? status}) async => [
    for (final r in requests)
      if (status == null || r.status == status) r,
  ];

  @override
  Future<int> pendingCount() async => requests.where((r) => r.status == DeletionStatus.PENDING).length;

  Future<DeletionRequest> _decide(String id, DeletionStatus to) async {
    final i = requests.indexWhere((r) => r.id == id);
    final r = requests[i];
    final d = DeletionRequest(
      id: r.id,
      entity: r.entity,
      entityId: r.entityId,
      label: r.label,
      reason: r.reason,
      clientName: r.clientName,
      status: to,
      note: r.note,
      createdAt: r.createdAt,
      expiresAt: r.expiresAt,
      decidedAt: now(),
    );
    requests[i] = d;
    return d;
  }

  @override
  Future<DeletionRequest> approve(String id) => _decide(id, DeletionStatus.APPROVED);
  @override
  Future<DeletionRequest> reject(String id) => _decide(id, DeletionStatus.REJECTED);
}

/// 테스트용 합치기 저장소. 미리보기·합치기 결과·오류를 주입하고, 호출을 기록한다.
class MemoryExerciseMergeRepository implements ExerciseMergeRepository {
  MergePreview previewResult = const MergePreview(counts: MergeCounts());
  Object? previewError;
  Object? mergeError;
  Object? undoError;
  int undoSkipped = 0;
  final List<ExerciseMerge> merges = [];
  final List<({String from, String into, MergeMachine? machine})> mergeCalls = [];
  final List<String> undoCalls = [];
  final List<String> approveCalls = [];
  final List<String> rejectCalls = [];
  DateTime Function() now;
  MemoryExerciseMergeRepository({DateTime Function()? now}) : now = now ?? (() => DateTime.now().toUtc());

  @override
  Future<MergePreview> preview(String fromId, String intoId, {MergeMachine? machine}) async {
    if (previewError != null) throw previewError!;
    return previewResult;
  }

  @override
  Future<ExerciseMerge> merge(String fromId, String intoId, {MergeMachine? machine}) async {
    if (mergeError != null) throw mergeError!;
    mergeCalls.add((from: fromId, into: intoId, machine: machine));
    final m = ExerciseMerge(
      id: 'merge-${merges.length + 1}',
      from: MergeRef(id: fromId, name: fromId),
      into: MergeRef(id: intoId, name: intoId),
      counts: previewResult.counts,
      status: MergeStatus.DONE,
      undoUntil: now().add(const Duration(days: 30)),
      source: 'APP',
    );
    merges.add(m);
    return m;
  }

  ExerciseMerge _set(String id, MergeStatus st) {
    final i = merges.indexWhere((m) => m.id == id);
    final m = merges[i];
    return merges[i] = ExerciseMerge(
      id: m.id,
      from: m.from,
      into: m.into,
      machine: m.machine,
      counts: m.counts,
      status: st,
      undoUntil: m.undoUntil,
      createdAt: m.createdAt,
      source: m.source,
      clientName: m.clientName,
      reason: m.reason,
    );
  }

  @override
  Future<MergeUndoResult> undo(String mergeId) async {
    if (undoError != null) throw undoError!;
    undoCalls.add(mergeId);
    return MergeUndoResult(merge: _set(mergeId, MergeStatus.UNDONE), skipped: undoSkipped);
  }

  @override
  Future<List<ExerciseMerge>> list({MergeStatus? status}) async => [
    for (final m in merges)
      if (status == null || m.status == status) m,
  ];

  @override
  Future<ExerciseMerge> approve(String mergeId) async {
    approveCalls.add(mergeId);
    return _set(mergeId, MergeStatus.DONE);
  }

  @override
  Future<ExerciseMerge> reject(String mergeId) async {
    rejectCalls.add(mergeId);
    return _set(mergeId, MergeStatus.REJECTED);
  }
}

class MemoryAiConnectionRepository implements AiConnectionRepository {
  McpInfo info = const McpInfo(mcpUrl: 'https://api.test/mcp');
  final List<AiConnection> list = [];

  @override
  Future<McpInfo> mcpInfo() async => info;
  @override
  Future<List<AiConnection>> connections() async => List.of(list);
  @override
  Future<void> disconnect(String connectionId) async => list.removeWhere((c) => c.id == connectionId);
}

class MemoryExportRepository implements ExportRepository {
  String json = '{"schemaVersion":1}';
  String setsCsv = '\uFEFFdate,session_id\n';
  String bodyCsv = '\uFEFFdate,weight_kg,source\n';

  @override
  Future<String> exportJson() async => json;
  @override
  Future<String> exportCsv(CsvKind kind) async => kind == CsvKind.sets ? setsCsv : bodyCsv;
}
