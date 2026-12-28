// v0.2 REST 전용 저장소(프로그램·인스턴스·기록). 트랙 리드 소유. 온라인에서만 동작하고 실패는 ApiException.
import 'dart:async';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/ai_dto.dart';
import '../../core/api/analysis_dto.dart';
import '../../core/api/api_client.dart';
import '../../core/api/history_dto.dart';
import '../../core/api/merge_dto.dart';
import '../../core/api/place_dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/api/stats_dto.dart';
import '../../domain/repositories.dart';

class RemoteProgramRepository implements ProgramRepository {
  final ApiClient api;
  final _changes = StreamController<String>.broadcast();
  RemoteProgramRepository(this.api);

  Future<T> _notify<T>(String id, Future<T> f) async {
    final r = await f;
    _changes.add(id);
    return r;
  }

  @override
  Stream<String> get instanceChanges => _changes.stream;

  @override
  Future<List<ProgramSummary>> listPrograms({ProgramListSource? source}) => api.getPrograms(source: source);
  @override
  Future<Program> getProgram(String id) => api.getProgram(id);
  @override
  Future<Program> createProgram(String id, Map<String, Object?> definition) => api.postProgram(id, definition);
  @override
  Future<Program> validateProgram(Map<String, Object?> definition) => api.validateProgram(definition);
  @override
  Future<Program> updateProgram(String id, {String? name, required Map<String, Object?> definition}) =>
      api.putProgram(id, name: name, definition: definition);
  @override
  Future<Instance> replaceInstanceDefinition(
    String instanceId,
    Map<String, Object?> definition, {
    Map<String, double> tm = const {},
    Map<String, double> working = const {},
  }) => _notify(instanceId, api.putInstanceDefinition(instanceId, definition, tm: tm, working: working));
  @override
  Future<void> deleteProgram(String id) => api.deleteProgram(id);
  @override
  Future<List<ProgramRevisionEntry>> programRevisions(String programId) => api.getProgramRevisions(programId);
  @override
  Future<ProgramRevisionEntry> programRevision(String programId, int revision) => api.getProgramRevision(programId, revision);
  @override
  Future<void> restoreProgramRevision(String programId, int revision, {bool applyToInstances = false, int? expectedRevision}) =>
      api.restoreProgramRevision(programId, revision, applyToInstances: applyToInstances, expectedRevision: expectedRevision);
  @override
  Future<List<InstanceChange>> listInstanceChanges(String instanceId) => api.getInstanceChanges(instanceId);
  @override
  Future<String?> revertInstanceChange(String instanceId, String changeId) =>
      _notify(instanceId, api.revertInstanceChange(instanceId, changeId));
  @override
  Future<List<SuggestItem>> suggest(String programId) => api.suggest(programId);
  @override
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId) => api.inferenceCandidates(exerciseId);
  @override
  Future<StartPreview> previewStart(String programId, StartPreviewRequest request) =>
      api.previewStart(programId, request);

  @override
  Future<List<Instance>> listInstances({InstanceStatus? status}) => api.getInstances(status: status);
  @override
  Future<Instance> getInstance(String id) => api.getInstance(id);
  @override
  Future<Instance> startInstance(StartInstance start) => _notify(start.id, api.startInstance(start));
  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) => _notify(id, api.patchInstance(id, patch));
  @override
  Future<void> deleteInstance(String id) => _notify(id, api.deleteInstance(id));
  @override
  Future<List<PlannedWorkout>> plan(String instanceId, {int count = 3}) => api.getPlan(instanceId, count: count);
  @override
  Future<Instance> skip(String instanceId, int planSeq) => _notify(instanceId, api.skip(instanceId, planSeq));
  @override
  Future<PlannedWorkout> movePlanDate(String instanceId, int planSeq, DateTime date) =>
      _notify(instanceId, api.movePlanDate(instanceId, planSeq, date));
  @override
  Future<void> clearPlanDate(String instanceId, int planSeq) => _notify(instanceId, api.clearPlanDate(instanceId, planSeq));
  @override
  Future<List<Accessory>> accessories(String instanceId) => api.getAccessories(instanceId);
  @override
  Future<List<Accessory>> putAccessories(String instanceId, List<Accessory> list) =>
      _notify(instanceId, api.putAccessories(instanceId, list));
  @override
  Future<List<AccessoryRecommendation>> recommendAccessories(
    String instanceId, {
    String? locationId,
    int limit = 5,
  }) => api.getAccessoryRecommendations(instanceId: instanceId, locationId: locationId, limit: limit);
  @override
  Future<FatigueResult> fatigue(String instanceId, {int? sleep, int? energy, int? soreness}) =>
      api.getFatigue(instanceId, sleep: sleep, energy: energy, soreness: soreness);
  @override
  Future<PlannedWorkout?> deloadToday(String instanceId, int planSeq, {required bool accept}) =>
      api.postDeloadToday(instanceId, planSeq, accept);
  @override
  Future<Instance> swapLift(String instanceId, String liftKey, String exerciseId, {double? working}) =>
      _notify(instanceId, api.swapLift(instanceId, liftKey, exerciseId, working: working));

  @override
  Future<List<SlotCandidate>> slotCandidates(String instanceId, String liftKey, {String? locationId}) =>
      api.getSlotCandidates(instanceId, liftKey, locationId: locationId);
  @override
  Future<Map<String, List<int>>> putDayOrder(String instanceId, String dayKey, List<int> order) =>
      _notify(instanceId, api.putDayOrder(instanceId, dayKey, order));
  @override
  Future<TmSuggestions> tmSuggestions(String exerciseId, {double? oneRmKg}) =>
      api.getTmSuggestions(exerciseId, oneRmKg: oneRmKg);
}

class RemoteRecordsRepository implements RecordsRepository {
  final ApiClient api;
  RemoteRecordsRepository(this.api);

  @override
  Future<ExerciseRecords> records(String exerciseId, {String? machineId}) =>
      api.getRecords(exerciseId, machineId: machineId);
  @override
  Future<List<OneRmMeasurement>> oneRms(String exerciseId) => api.getOneRms(exerciseId);
  @override
  Future<OneRmMeasurement> addOneRm(String exerciseId, OneRmMeasurement m) => api.postOneRm(exerciseId, m);
  @override
  Future<void> deleteOneRm(String id) => api.deleteOneRm(id);
}

class RemoteStatsRepository implements StatsRepository {
  final ApiClient api;
  RemoteStatsRepository(this.api);

  @override
  Future<ExerciseProgress> progress(String exerciseId, {DateTime? from, DateTime? to, int? limit, String? machineId}) =>
      api.getProgress(exerciseId, from: from, to: to, limit: limit, machineId: machineId);
  @override
  Future<SessionComparison> comparison(String sessionId) => api.getComparison(sessionId);
  @override
  Future<WeeklyVolume> weeklyVolume({int weeks = 8, String? tz}) => api.getWeeklyVolume(weeks: weeks, tz: tz);
  @override
  Future<PeriodSummary> summary(SummaryPeriod period, DateTime date, {String? tz}) =>
      api.getSummary(period, date, tz: tz);
  @override
  Future<int?> sessionCalories(String sessionId) async => (await api.getSession(sessionId)).caloriesKcal;
}

const locationsCacheKey = 'locations.v1';

/// 운동 장소(EXR-3). 서버가 진실이고, 마지막 응답을 shared_preferences에 캐시한다.
class RemoteLocationRepository implements LocationRepository {
  final ApiClient api;
  RemoteLocationRepository(this.api);

  Future<void> _save(List<GymLocation> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(locationsCacheKey, jsonEncode([for (final l in list) l.toJson()]));
    } catch (_) {}
  }

  @override
  Future<List<GymLocation>> cached() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(locationsCacheKey);
      if (raw == null) return const [];
      return [for (final j in jsonDecode(raw) as List) GymLocation.fromJson((j as Map).cast())];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<GymLocation>> list() async {
    try {
      final r = await api.getLocations();
      await _save(r);
      return r;
    } on ApiException catch (e) {
      if (e.code == 'NETWORK' || (e.statusCode ?? 0) >= 500) return cached();
      rethrow;
    }
  }

  Future<void> _refreshCache() async {
    try {
      await _save(await api.getLocations());
    } catch (_) {}
  }

  @override
  Future<GymLocation> create(GymLocation location) async {
    final r = await api.postLocation(location);
    await _refreshCache();
    return r;
  }

  @override
  Future<GymLocation> update(GymLocation location, {Map<String, Object?>? place, DumbbellRange? dumbbellRange}) async {
    final r = await api.putLocation(location, place: place, dumbbellRange: dumbbellRange);
    await _refreshCache();
    return r;
  }

  @override
  Future<void> delete(String id) async {
    await api.deleteLocation(id);
    await _refreshCache();
  }

  @override
  Future<GymLocation> copy(String id, String name) async {
    final r = await api.copyLocation(id, name);
    await _refreshCache();
    return r;
  }

  @override
  Future<GymMachine> createMachine(String locationId, GymMachine machine) async {
    final r = await api.postMachine(locationId, machine);
    await _refreshCache();
    return r;
  }

  @override
  Future<GymMachine> patchMachine(String locationId, GymMachine before, GymMachine after) async {
    final patch = GymMachine.patchBody(before, after);
    if (patch.isEmpty) return after;
    final r = await api.patchMachine(locationId, after.id, patch);
    await _refreshCache();
    return r;
  }

  @override
  Future<void> deleteMachine(String locationId, String machineId) async {
    await api.deleteMachine(locationId, machineId);
    await _refreshCache();
  }

  @override
  Future<void> verifyMachines(String locationId, {List<String>? machineIds}) async {
    await api.verifyMachines(locationId, machineIds: machineIds);
    await _refreshCache();
  }

  PlacesConfig? _placesConfig;

  @override
  Future<PlacesConfig> getPlacesConfig() async {
    final hit = _placesConfig;
    if (hit != null) return hit;
    try {
      return _placesConfig = await api.getPlacesConfig();
    } catch (_) {
      return PlacesConfig.off; // 캐시하지 않는다: 다음에 다시 읽어 본다.
    }
  }

  @override
  Future<PlaceSearchPage> searchPlaces({String? query, double? lat, double? lng, int? radius, int? page}) =>
      api.searchPlaces(query: query, lat: lat, lng: lng, radius: radius, page: page);
}

/// 서버 데이터가 바뀐 뒤 앱이 할 일(동기화 pull, 계획 캐시 갱신). providers에서 연결한다.
typedef AfterServerChange = Future<void> Function();

class RemoteImportRepository implements ImportRepository {
  final ApiClient api;
  final AfterServerChange afterChange;
  RemoteImportRepository(this.api, {required this.afterChange});

  @override
  String get importSchemaUrl => api.importSchemaUrl;
  @override
  String get programSchemaUrl => api.programSchemaUrl;

  @override
  Future<ImportPreview> preview(ImportRequest request) => api.previewImport(request);

  @override
  Future<ImportOutcome> submit(ImportRequest request) async {
    final r = await api.submitImport(request);
    if (r.saved) await afterChange();
    return r;
  }

  @override
  Future<List<ImportBatch>> history({DateTime? before, int limit = 20}) => api.getImports(before: before, limit: limit);
  @override
  Future<ImportBatchDetail> detail(String batchId) => api.getImport(batchId);

  @override
  Future<ImportBatch> revert(String batchId) async {
    final r = await api.revertImport(batchId);
    await afterChange();
    return r;
  }
}

class RemoteDeletionRequestRepository implements DeletionRequestRepository {
  final ApiClient api;
  final AfterServerChange afterChange;
  RemoteDeletionRequestRepository(this.api, {required this.afterChange});

  @override
  Future<List<DeletionRequest>> list({DeletionStatus? status}) => api.getDeletionRequests(status: status);
  @override
  Future<int> pendingCount() => api.getPendingDeletionCount();

  @override
  Future<DeletionRequest> approve(String id) async {
    final r = await api.approveDeletion(id);
    await afterChange();
    return r;
  }

  @override
  Future<DeletionRequest> reject(String id) => api.rejectDeletion(id);
}

class RemoteExerciseMergeRepository implements ExerciseMergeRepository {
  final ApiClient api;
  final AfterServerChange afterChange;
  RemoteExerciseMergeRepository(this.api, {required this.afterChange});

  @override
  Future<MergePreview> preview(String fromId, String intoId, {MergeMachine? machine}) =>
      api.previewExerciseMerge(fromId, intoId, machine: machine);

  @override
  Future<ExerciseMerge> merge(String fromId, String intoId, {MergeMachine? machine}) async {
    final r = await api.mergeExercise(fromId, intoId, machine: machine);
    await afterChange();
    return r;
  }

  @override
  Future<MergeUndoResult> undo(String mergeId) async {
    final r = await api.undoExerciseMerge(mergeId);
    await afterChange();
    return r;
  }

  @override
  Future<List<ExerciseMerge>> list({MergeStatus? status}) => api.getExerciseMerges(status: status);

  @override
  Future<ExerciseMerge> approve(String mergeId) async {
    final r = await api.approveExerciseMerge(mergeId);
    await afterChange();
    return r;
  }

  @override
  Future<ExerciseMerge> reject(String mergeId) => api.rejectExerciseMerge(mergeId);
}

class RemoteAiConnectionRepository implements AiConnectionRepository {
  final ApiClient api;
  RemoteAiConnectionRepository(this.api);
  @override
  Future<McpInfo> mcpInfo() => api.getMcpInfo();
  @override
  Future<List<AiConnection>> connections() => api.getAiConnections();
  @override
  Future<void> disconnect(String connectionId) => api.deleteAiConnection(connectionId);
}

class RemoteExportRepository implements ExportRepository {
  final ApiClient api;
  RemoteExportRepository(this.api);
  @override
  Future<String> exportJson() => api.exportJson();
  @override
  Future<String> exportCsv(CsvKind kind) => api.exportCsv(kind);
}
