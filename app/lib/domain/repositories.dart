// 앱 WP 사이의 경계. 트랙 리드 소유.
// - B3가 drift(로컬 DB) + outbox 동기화로 구현한다 (data/local, data/sync).
// - B1·B2 화면은 이 인터페이스만 쓴다. 테스트는 data/memory 구현을 쓴다.
// 모든 쓰기는 로컬에 먼저 저장되고, 동기화는 구현이 알아서 예약한다(sync.md).
// 반환하는 시각은 모두 UTC.

import '../core/api/ai_dto.dart';
import '../core/api/analysis_dto.dart';
import '../core/api/dto.dart';
import '../core/api/history_dto.dart';
import '../core/api/merge_dto.dart';
import '../core/api/place_dto.dart';
import '../core/api/program_dto.dart';
import '../core/api/stats_dto.dart';

/// 기본 종목(서버에서 내려받아 로컬 캐시) + 내 종목.
abstract interface class ExerciseRepository {
  /// 삭제되지 않은 전체 종목. 이름순.
  Stream<List<Exercise>> watchAll();

  /// 이름(한/영, 부분 일치·대소문자 무시)·부위·유형으로 거른다. 로컬에서 동작한다.
  Future<List<Exercise>> search({String? query, Muscle? muscle, ExerciseType? type});

  Future<Exercise?> byId(String id);

  /// EXR-2 내 종목 추가. id는 호출자가 newId()로 만든다.
  Future<Exercise> createCustom(ExerciseInput input);
  Future<Exercise> updateCustom(ExerciseInput input);
  Future<void> deleteCustom(String id);

  /// 서버의 기본 종목 목록을 다시 받아 캐시를 갱신한다. 오프라인이면 조용히 실패해도 된다.
  Future<void> refreshFromServer();
}

/// LOG-1/2/7 세션 기록. v0.1은 진행 중 세션을 하나만 연다.
abstract interface class SessionRepository {
  /// 진행 중(endedAt == null) 세션. 앱 재시작 후에도 로컬 DB에서 복구된다.
  Stream<Session?> watchActiveSession();
  Stream<Session?> watchSession(String id);

  /// 최근 세션 요약(startedAt 내림차순). 진행 중 세션도 포함.
  /// [locationFilter]: null이면 전체, [noLocationFilter]면 장소 없는 세션만, 그 밖에는 그 장소 id의 세션만(로컬 DB라 오프라인 가능).
  Stream<List<SessionSummary>> watchRecentSessions({int limit = 20, String? locationFilter});

  /// 예정 운동을 가리키는(삭제 안 된) 세션들. 예정의 계산 상태(PLANNED·IN_PROGRESS·DONE·SKIPPED)를 구하는 재료.
  Stream<List<ScheduledLink>> watchScheduledLinks();

  /// startedAt이 [fromUtc, toUtc) 안인 끝난(삭제 안 된) 세션 요약, 시작 시각 오름차순. 달력·주간 표시용.
  Stream<List<SessionSummary>> watchSessionsBetween(DateTime fromUtc, DateTime toUtc);

  /// 끝난(삭제 안 된) 모든 세션과 세트, 시작 시각 오름차순. 웹 기록 표(B3)용. 기록이 수천 개여도 한 번에 읽는다.
  Stream<List<Session>> watchFinishedSessions();

  /// 세션 id -> 그 세션에서 PR이 난 종목 수(0은 키 없음). 로컬 전체 기록으로 계산한다(서버 STA-3/4와 같은 규칙, contracts/v1.2/pr-display.md).
  Stream<Map<String, int>> watchPrCounts(E1rmFormula formula, {Set<String> lowerIsBetter = const {}});

  /// 세션 시작. 이미 진행 중 세션이 있으면 그것을 돌려준다(plan은 무시). tz는 기기의 IANA 시간대.
  /// plan이 있으면(v0.2) 프로그램 회차 세션: programInstanceId·planSeq·planDayKey를 채우고, 계획 종목을
  /// 순서대로 만들며(liftKey=key, accessory) 계획 세트마다 세트를 만든다:
  /// plannedSetKey·targetReps·targetWeightKg·isAmrap·isWarmup을 복사하고, 기록 값 weightKg=targetWeightKg,
  /// reps=targetReps로 미리 채운다(미완료). 무게 없는 계획(NONE)은 weightKg=null로 두고 화면이 지난 기록으로 채운다.
  ///
  /// scheduled가 있으면(v1.0 예정 운동, scheduled-workout.md §5) 예정 세션: scheduledWorkoutId를 채우고
  /// programInstanceId는 null로 두며, items 순서대로 종목(note 복사)과 세트를 만든다. 세트는 isWarmup·targetWeightKg·
  /// targetReps·targetRepsMax·targetRir·targetRestSec(=item.restSec)을 복사하고, 기록 값은 프로그램 시작과 같이
  /// weightKg=targetWeightKg, reps=targetReps로 미리 채운다(미완료). 진행 중 세션이 있으면 그것을 돌려준다.
  ///
  /// readiness(v1.1)가 있으면 세션에 운동 전 컨디션으로 저장한다.
  ///
  /// locationId(v1.2 기구 2단계)는 세션에 저장하는 운동 장소. plan 종목에 machine 이 있으면 그 종목의 기구(id·이름)로 채운다.
  Future<Session> startSession({
    required String tz,
    PlannedWorkout? plan,
    ScheduledWorkout? scheduled,
    Readiness? readiness,
    String? locationId,
  });

  /// v1.2 기구 2단계: 세션의 운동 장소를 바꾼다(null이면 지움).
  Future<void> setSessionLocation(String sessionId, String? locationId);

  /// v1.2 기구 2단계: 종목 카드의 기구를 정한다. 둘 다 null이면 '기구 지정 안 함'(서버에는 null 키로 간다).
  Future<void> setExerciseMachine(String sessionExerciseId, {String? machineId, String? machineName});

  /// v1.2 기구 2단계: 기구를 바꿀 때 카드를 나눈다. [moveSetIds]의 세트를 새 id로 복사해 같은 종목의 새 카드(바로 아래,
  /// 같은 liftKey·accessory·supersetGroup)로 옮기고 원래 세트는 지운다. 새 카드는 [machineId]·[machineName] 기구.
  Future<SessionExercise> splitExercise(
    String sessionExerciseId, {
    required List<String> moveSetIds,
    String? machineId,
    String? machineName,
  });

  /// v1.2 기구 2단계: 이 장소에서 이 종목에 마지막으로 쓴 기구 id(없으면 null). 현재 세션은 제외한다.
  Future<String?> lastMachineIdFor(String locationId, String exerciseId, {String? excludeSessionId});
  Future<void> endSession(String sessionId);
  Future<void> updateSessionNote(String sessionId, String? note);

  /// 소프트 삭제.
  Future<void> deleteSession(String sessionId);

  /// 세션 끝에 종목을 붙인다(position 자동). 프로그램 세션에 즉석으로 붙이는 보조운동이면 accessory=true(LOG-11).
  /// [machineId]·[machineName](v1.2 기구 2단계)을 주면 카드의 기구로 저장한다.
  Future<SessionExercise> addExercise(
    String sessionId,
    String exerciseId, {
    bool accessory = false,
    String? machineId,
    String? machineName,
  });

  /// 종목 순서 변경. ids는 그 세션의 (삭제 안 된) 종목 id 전체를 새 순서로. position을 0부터 다시 매긴다.
  Future<void> reorderExercises(String sessionId, List<String> sessionExerciseIds);

  /// 세트 순서 변경(LOG-3). ids는 그 종목의 세트 id 전체를 새 순서로.
  Future<void> reorderSets(String sessionExerciseId, List<String> setIds);

  /// 지난 세션 시각 수정(LOG-10). null이면 그대로.
  Future<void> updateSessionTimes(String sessionId, {DateTime? startedAt, DateTime? endedAt});

  /// 이 인스턴스에 연결된(삭제 안 된) 로컬 세션들의 planSeq. 오프라인 계획 선택용(sync.md v0.2).
  Future<Set<int>> planSeqsUsed(String instanceId);

  /// 같은 인스턴스·같은 dayKey로 끝난 가장 최근 세션(지난 같은 세션 비교용). 없으면 null.
  Future<Session?> lastSessionForDay(String instanceId, String dayKey, {String? excludeSessionId});

  /// 이 인스턴스로 끝낸(삭제 안 된) 가장 최근 세션의 종료 시각(UTC). 없으면 null. 홈 프로그램 카드의 "마지막" 표시용.
  Future<DateTime?> lastEndedAtForInstance(String instanceId);
  Future<void> removeExercise(String sessionExerciseId);
  Future<void> updateExerciseNote(String sessionExerciseId, String? note);

  /// v1.2 슈퍼세트 묶음 값 바꾸기(null이면 묶음 해제). 같은 값끼리 한 묶음.
  Future<void> setExerciseSuperset(String sessionExerciseId, String? group);

  /// v1.2 종목 바꾸기: exerciseId만 바꾸고 liftKey·세트 기록·순서는 그대로 둔다.
  Future<void> swapExercise(String sessionExerciseId, String exerciseId);

  /// 종목 끝에 세트를 붙인다. draft.position은 무시하고 구현이 매긴다. id는 호출자가 만든다.
  Future<WorkoutSet> addSet(String sessionExerciseId, WorkoutSet draft);

  /// 세트 값 수정(완료 처리 = completedAt 채우기 포함).
  Future<void> updateSet(WorkoutSet set);
  Future<void> deleteSet(String setId);

  /// 이 종목을 한 가장 최근의 "끝난" 세션의 세트들. 없으면 null. 세트 입력 기본값용.
  ///
  /// [machineId]를 주면(v1.2 기구 2단계) 같은 기구로 한 세션만 본다("지난번 이 기구").
  Future<LastSets?> lastSetsFor(String exerciseId, {String? excludeSessionId, String? machineId, String? locationId});
}

/// 예정 운동 하나와 그것으로 시작한 세션 하나의 연결(상태 계산용).
class ScheduledLink {
  final String scheduledWorkoutId;
  final String sessionId;
  final DateTime? endedAt;
  const ScheduledLink({required this.scheduledWorkoutId, required this.sessionId, this.endedAt});

  bool get isActive => endedAt == null;
}

/// v1.0 하루짜리 예정 운동(LOG-13). 로컬에 먼저 저장하고 outbox로 동기화한다. 삭제는 소프트 삭제.
/// plannedDate는 YYYY-MM-DD 문자열이라 사전순 비교가 날짜 비교다.
abstract interface class ScheduledWorkoutRepository {
  /// plannedDate가 [fromDate, toDate](포함)인 삭제 안 된 예정. 날짜 오름차순, 같은 날은 만든 순.
  Stream<List<ScheduledWorkout>> watchBetween(String fromDate, String toDate);

  /// 삭제 안 된 예정 하나. 없거나 삭제됐으면 null.
  Future<ScheduledWorkout?> byId(String id);

  /// 만들기·전체 교체. id는 호출자가 newId()로 만든다. 건너뜀 상태(skippedAt)는 넘긴 값을 그대로 쓴다.
  Future<void> upsert(ScheduledWorkout workout);

  Future<void> delete(String id);

  /// skippedAt 채우기·비우기.
  Future<void> setSkipped(String id, bool skipped);
}

/// v0.2 프로그램·인스턴스(REST 전용, 온라인에서만 변경. 동기화 대상 아님). 실패는 ApiException.
abstract interface class ProgramRepository {
  Future<List<ProgramSummary>> listPrograms({ProgramListSource? source});
  Future<Program> getProgram(String id);
  Future<Program> createProgram(String id, Map<String, Object?> definition);
  Future<Program> validateProgram(Map<String, Object?> definition);

  /// v1.2: 내 프로그램 고치기(본인 것만). 결과의 activeInstanceIds는 진행 중 인스턴스.
  Future<Program> updateProgram(String id, {String? name, required Map<String, Object?> definition});

  /// v1.2: 진행 중 인스턴스에 새 정의를 다음 회차부터 적용.
  Future<Instance> replaceInstanceDefinition(
    String instanceId,
    Map<String, Object?> definition, {
    Map<String, double> tm = const {},
    Map<String, double> working = const {},
  });
  Future<void> deleteProgram(String id);

  /// v1.2 이력: 프로그램 revision 목록(최신 먼저)·한 버전(정의 포함)·그 버전으로 되돌리기. 온라인 필요, 옛 서버는 404.
  Future<List<ProgramRevisionEntry>> programRevisions(String programId);
  Future<ProgramRevisionEntry> programRevision(String programId, int revision);
  Future<void> restoreProgramRevision(String programId, int revision, {bool applyToInstances = false, int? expectedRevision});

  /// v1.2 이력: 인스턴스 변경 목록(최신 먼저)과 되돌리기(서버 안내 문구를 돌려준다).
  Future<List<InstanceChange>> listInstanceChanges(String instanceId);
  Future<String?> revertInstanceChange(String instanceId, String changeId);
  Future<List<SuggestItem>> suggest(String programId);

  /// v1.2: [exerciseId]의 1RM을 유추할 때 기준으로 쓸 수 있는 내 종목 목록. 온라인 필요.
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId);

  /// v1.1: 시작 전 미리 계산(저장 안 함). 필수 입력이 빠지면 400.
  Future<StartPreview> previewStart(String programId, StartPreviewRequest request);

  Future<List<Instance>> listInstances({InstanceStatus? status});
  Future<Instance> getInstance(String id);
  Future<Instance> startInstance(StartInstance start);
  Future<Instance> patchInstance(String id, InstancePatch patch);
  Future<void> deleteInstance(String id);
  Future<List<PlannedWorkout>> plan(String instanceId, {int count = 3});
  Future<Instance> skip(String instanceId, int planSeq);

  /// v1.5 plan-move: 프로그램 회차 하나의 예정 날짜를 옮긴다(온라인 전용, 동기화 대상 아님). 응답은 옮긴 회차.
  Future<PlannedWorkout> movePlanDate(String instanceId, int planSeq, DateTime date);

  /// v1.5 plan-move: 옮긴 날짜를 원래대로(없어도 성공).
  Future<void> clearPlanDate(String instanceId, int planSeq);
  Future<List<Accessory>> accessories(String instanceId);
  Future<List<Accessory>> putAccessories(String instanceId, List<Accessory> list);

  /// v1.1 PRG-9 추천 보조운동(서버 계산). [locationId] 생략 시 서버가 설정의 현재 장소를 쓴다. 온라인 필요.
  Future<List<AccessoryRecommendation>> recommendAccessories(String instanceId, {String? locationId, int limit = 5});

  /// v1.1 FTG-1 피로도(서버 계산, 온라인 전용). 컨디션은 선택.
  Future<FatigueResult> fatigue(String instanceId, {int? sleep, int? energy, int? soreness});

  /// v1.1 FTG-3 오늘 디로드 결정(온라인 전용). 수락이면 무게를 낮춘 계획, 거절이면 null.
  Future<PlannedWorkout?> deloadToday(String instanceId, int planSeq, {required bool accept});

  /// v1.2 종목 교체(PRG-7, 앞으로 계속): lifts[liftKey].exercise만 바꾼다. 온라인 필요.
  /// 슬롯이면 [working]으로 시작 무게를 정할 수 있다. 진행 중 세션이 있으면 서버가 409.
  Future<Instance> swapLift(String instanceId, String liftKey, String exerciseId, {double? working});

  /// v1.2 3차 슬롯 후보(최근 한 것 먼저, 장소 필터는 서버). 온라인 필요.
  Future<List<SlotCandidate>> slotCandidates(String instanceId, String liftKey, {String? locationId});

  /// v1.2 운동 순서 기억: dayKey 하루의 정의 인덱스 순열을 저장한다. 응답은 인스턴스의 dayOrder 전체.
  Future<Map<String, List<int>>> putDayOrder(String instanceId, String dayKey, List<int> order);

  /// v1.0 1RM을 저장한 뒤 TM을 바꿀 만한 진행 중 인스턴스(body-strength.md §4). 온라인 필요. 수락은 [patchInstance]의 adjustTm.
  Future<TmSuggestions> tmSuggestions(String exerciseId, {double? oneRmKg});

  /// 인스턴스가 바뀔 때(시작·일시정지·재개·종료·건너뛰기·조정·삭제) 알린다. 계획 캐시가 듣고 갱신한다.
  Stream<String> get instanceChanges;
}

/// v0.2 PR·1RM. v1.0부터 1RM 기록(실측·환산)은 로컬 우선: 저장은 로컬 DB + 동기화 outbox, 읽기는 로컬.
/// [records]의 자동 추정(ESTIMATED)·최고 무게는 서버 집계라 온라인이 필요하고, 오프라인이면 측정값만 돌려준다.
abstract interface class RecordsRepository {
  /// [machineId]: 기구 id 또는 `none`(기구 미지정). 주면 그 묶음 세트만으로 최고 기록을 계산한다(3단계).
  Future<ExerciseRecords> records(String exerciseId, {String? machineId});
  Future<List<OneRmMeasurement>> oneRms(String exerciseId);
  Future<OneRmMeasurement> addOneRm(String exerciseId, OneRmMeasurement m);
  Future<void> deleteOneRm(String id);
}

/// 활성 인스턴스와 그 다음 계획(오프라인 캐시 포함).
class InstancePlan {
  final Instance instance;

  /// 다음에 할 회차. 캐시도 없으면 null.
  final PlannedWorkout? next;

  /// true면 오프라인 캐시에서 고른 예상 계획.
  final bool fromCache;
  const InstancePlan({required this.instance, this.next, this.fromCache = false});
}

/// v0.2 계획 캐시(sync.md "계획 캐시"). B2가 data/plan_cache에 구현한다.
/// v1.0 STA-4 그래프 데이터. 서버 집계 전용(온라인). 실패는 ApiException(오프라인이면 isNetwork).
abstract interface class StatsRepository {
  Future<ExerciseProgress> progress(String exerciseId, {DateTime? from, DateTime? to, int? limit, String? machineId});
  Future<SessionComparison> comparison(String sessionId);

  /// v1.1 STA-7 최근 [weeks]주(1~26) 근육별 세트·볼륨. 오래된 주부터.
  Future<WeeklyVolume> weeklyVolume({int weeks = 8, String? tz});

  /// v1.1 STA-5 [date]가 든 주·달 요약(이전 기간 비교 포함).
  Future<PeriodSummary> summary(SummaryPeriod period, DateTime date, {String? tz});

  /// v1.1 LOG-6 서버가 추정한 세션 칼로리(kcal). 체중이 없거나 못 구하면 null.
  Future<int?> sessionCalories(String sessionId);
}

/// v1.1 EXR-3 운동 장소(기구·원판·덤벨). 온라인 REST, 마지막 응답은 기기에 캐시해 오프라인에서도 보여 준다.
/// 쓰기 실패는 ApiException.
abstract interface class LocationRepository {
  /// 서버 목록(성공하면 캐시 갱신). 오프라인이면 캐시, 캐시도 없으면 빈 목록.
  Future<List<GymLocation>> list();

  /// 마지막으로 받은 목록(없으면 빈 목록). 네트워크를 쓰지 않는다.
  Future<List<GymLocation>> cached();
  Future<GymLocation> create(GymLocation location);

  /// 장소 자체 필드 수정(기구는 보내지 않는다: createMachine·patchMachine·deleteMachine).
  /// [place]: 주소 등을 고쳤으면 그 내용(빈 맵이면 지우기). 안 주면 서버가 주소를 그대로 둔다.
  /// [dumbbellRange]를 주면 `dumbbells` 대신 범위를 보낸다(서버가 펼쳐 목록을 통째 교체, 계약 gym-registration-fixes 3-1).
  Future<GymLocation> update(GymLocation location, {Map<String, Object?>? place, DumbbellRange? dumbbellRange});
  Future<void> delete(String id);

  /// v1.2 묶음 3: 장소 복제(POST /v1/locations/{id}/copy). 지도 위치·주소는 비우고 나머지는 새 id 로 복사한다. 온라인 필요.
  Future<GymLocation> copy(String id, String name);

  /// v1.2 기구 단위 쓰기(동시 편집 덮어쓰기 방지). 서버가 돌려준 기구를 반환한다.
  Future<GymMachine> createMachine(String locationId, GymMachine machine);

  /// [before]와 달라진 필드만 PATCH 한다(종목 연결은 add/remove 차이만). 달라진 게 없으면 호출하지 않는다.
  Future<GymMachine> patchMachine(String locationId, GymMachine before, GymMachine after);
  Future<void> deleteMachine(String locationId, String machineId);

  /// AI 가 만든 기구를 확인 처리한다(POST /v1/locations/{id}/machines/verify). [machineIds]를 주면 그 기구만, 아니면 전부(`all`). 온라인 필요.
  Future<void> verifyMachines(String locationId, {List<String>? machineIds});

  /// v1.2 지도 기능 설정(search·map). 앱을 켜 두는 동안 한 번만 읽고, 못 읽으면 둘 다 false(다음에 다시 시도).
  Future<PlacesConfig> getPlacesConfig();

  /// v1.2 장소 검색(카카오 프록시). 온라인 필요, 실패는 ApiException.
  Future<PlaceSearchPage> searchPlaces({String? query, double? lat, double? lng, int? radius, int? page});
}

abstract interface class PlanCache {
  /// 활성(ACTIVE) 인스턴스와 다음 계획. 오프라인이면 캐시 기준.
  Stream<List<InstancePlan>> watchActive();

  /// 서버에서 인스턴스 목록과 계획(count=3)을 다시 받는다. instanceId를 주면 그것만. 오프라인이면 조용히 끝낸다.
  Future<void> refresh({String? instanceId});

  /// 이 인스턴스로 지금 세션을 시작할 때 쓸 계획. 온라인이면 확정 계획, 오프라인이면 아직 안 쓴 가장 앞 planSeq.
  Future<PlannedWorkout?> nextPlan(String instanceId);
}

/// v0.3 가져오기(AI-1, AI-6). REST 전용. 저장·되돌리기가 성공하면 구현이 동기화(pull)와 계획 캐시 갱신을 건다.
abstract interface class ImportRepository {
  Future<ImportPreview> preview(ImportRequest request);

  /// 충돌이 없거나 모두 해결됐으면 saved, 아니면 needsResolution(새 충돌 목록).
  Future<ImportOutcome> submit(ImportRequest request);
  Future<List<ImportBatch>> history({DateTime? before, int limit = 20});
  Future<ImportBatchDetail> detail(String batchId);
  Future<ImportBatch> revert(String batchId);

  /// 프롬프트 복사용 공개 스키마 주소.
  String get importSchemaUrl;
  String get programSchemaUrl;
}

/// v0.3 AI 삭제 요청 승인(AI-5).
abstract interface class DeletionRequestRepository {
  Future<List<DeletionRequest>> list({DeletionStatus? status});
  Future<int> pendingCount();

  /// 승인하면 서버가 삭제하고, 구현이 동기화를 건다. 409(이미 결정)·410(만료)은 ApiException.
  Future<DeletionRequest> approve(String id);
  Future<DeletionRequest> reject(String id);
}

/// v1.2 종목 합치기(stage5-merge.md). 온라인 전용. 합치기·되돌리기·승인 뒤에는 구현이 전체 동기화 pull 을 건다.
abstract interface class ExerciseMergeRepository {
  Future<MergePreview> preview(String fromId, String intoId, {MergeMachine? machine});
  Future<ExerciseMerge> merge(String fromId, String intoId, {MergeMachine? machine});
  Future<MergeUndoResult> undo(String mergeId);
  Future<List<ExerciseMerge>> list({MergeStatus? status});
  Future<ExerciseMerge> approve(String mergeId);
  Future<ExerciseMerge> reject(String mergeId);
}

/// v0.3 AI 연결(AI-3)과 내보내기(DAT-1, DAT-2).
abstract interface class AiConnectionRepository {
  Future<McpInfo> mcpInfo();
  Future<List<AiConnection>> connections();
  Future<void> disconnect(String connectionId);
}

abstract interface class ExportRepository {
  Future<String> exportJson();
  Future<String> exportCsv(CsvKind kind);
}

/// BDY-1 체중.
abstract interface class BodyRepository {
  /// measuredAt 내림차순.
  Stream<List<BodyMeasurement>> watchMeasurements();
  Future<void> add(BodyMeasurement m);
  Future<void> delete(String id);

  /// 지운 기록의 id(묘비). Health Connect 가져오기가 지운 기록을 되살리지 않는 데 쓴다(v2.0 §3).
  Future<Set<String>> tombstoneIds();
}

enum SyncPhase { idle, syncing, offline, error }

class SyncStatus {
  final SyncPhase phase;

  /// 아직 서버에 못 보낸 변경 수.
  final int pending;
  final DateTime? lastSyncedAt;
  final String? lastError;
  const SyncStatus({this.phase = SyncPhase.idle, this.pending = 0, this.lastSyncedAt, this.lastError});
}

/// LOG-8 동기화.
abstract interface class SyncService {
  Stream<SyncStatus> watchStatus();

  /// 즉시 push → pull. 이미 도는 중이면 그 결과를 기다린다.
  Future<void> syncNow();

  /// 디바운스해서 나중에 동기화한다(세트 완료 후 5초 등).
  void schedule({Duration delay = const Duration(seconds: 5)});
}

/// 로그아웃·계정 삭제 시 로컬 데이터를 지운다.
abstract interface class LocalDataStore {
  Future<void> clearAll();
}

/// [SessionRepository.watchRecentSessions]의 '장소 없음' 필터 값.
const noLocationFilter = 'none';
