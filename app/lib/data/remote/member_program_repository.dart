// v2.0 트레이너가 회원에게 프로그램을 배정·시작·고칠 때 쓰는 프로그램 저장소.
// 기존 RemoteProgramRepository 를 그대로 쓰고, 회원 데이터에 닿는 메서드만 회원 경로(/v1/trainer/members/{m}/…)로 돌린다.
import '../../core/api/analysis_dto.dart' show AccessoryRecommendation, FatigueResult;
import '../../core/api/api_client.dart';
import '../../core/api/program_dto.dart';
import 'remote_repositories.dart';

class MemberAssigningProgramRepository extends RemoteProgramRepository {
  MemberAssigningProgramRepository(this.trainerApi, this.memberId)
    : member = trainerApi.forMember(memberId),
      super(trainerApi);

  final ApiClient trainerApi;
  final String memberId;

  /// 같은 호출을 회원 경로로 보내는 클라이언트.
  final ApiClient member;

  // 계약 3.6: 읽기·계산은 회원 기준 경로로 보낸다. 원본 프로그램(트레이너 본인 것·템플릿·회원 것)을 서버가 범위 안에서 읽고,
  // 제안 무게·미리보기는 회원의 1RM·단위 설정으로 계산된다. 아무것도 저장하지 않는다.
  @override
  Future<Program> getProgram(String id) => member.getProgram(id);

  @override
  Future<Program> validateProgram(Map<String, Object?> definition) => member.validateProgram(definition);

  @override
  Future<List<SuggestItem>> suggest(String programId) => member.suggest(programId);

  /// 회원 기준 후보 조회 경로는 계약에 없다. 트레이너 본인의 1RM이 회원 값으로 쓰이지 않게 부르지 않는다(화면에도 버튼이 없다).
  @override
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId) async => const [];

  @override
  Future<StartPreview> previewStart(String programId, StartPreviewRequest request) => member.previewStart(programId, request);

  /// 내가 배정한 회원 프로그램 고치기(PUT /v1/trainer/members/{m}/programs/{id}). 서버가 assigned_by 를 확인한다.
  @override
  Future<Program> updateProgram(String id, {String? name, required Map<String, Object?> definition}) =>
      member.putProgram(id, name: name, definition: definition);

  @override
  Future<List<Accessory>> accessories(String instanceId) => member.getAccessories(instanceId);

  @override
  Future<FatigueResult> fatigue(String instanceId, {int? sleep, int? energy, int? soreness}) =>
      member.getFatigue(instanceId, sleep: sleep, energy: energy, soreness: soreness);

  @override
  Future<List<SlotCandidate>> slotCandidates(String instanceId, String liftKey, {String? locationId}) =>
      member.getSlotCandidates(instanceId, liftKey, locationId: locationId);

  @override
  Future<List<AccessoryRecommendation>> recommendAccessories(String instanceId, {String? locationId, int limit = 5}) =>
      member.getAccessoryRecommendations(instanceId: instanceId, locationId: locationId, limit: limit);

  /// 겹침 안내·현재 진행 목록은 회원의 인스턴스.
  @override
  Future<List<Instance>> listInstances({InstanceStatus? status}) => member.getInstances(status: status);

  @override
  Future<Instance> getInstance(String id) => member.getInstance(id);

  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) => member.patchInstance(id, patch);

  @override
  Future<Instance> replaceInstanceDefinition(
    String instanceId,
    Map<String, Object?> definition, {
    Map<String, double> tm = const {},
    Map<String, double> working = const {},
  }) => member.putInstanceDefinition(instanceId, definition, tm: tm, working: working);

  @override
  Future<List<PlannedWorkout>> plan(String instanceId, {int count = 3}) => member.getPlan(instanceId, count: count);

  /// 배정 + 시작: 원본 프로그램을 회원 소유로 복사(assignedBy=나)한 뒤 그 프로그램으로 인스턴스를 시작한다.
  @override
  Future<Instance> startInstance(StartInstance start) async {
    final assigned = await trainerApi.assignProgram(memberId, sourceProgramId: start.programId);
    return member.startInstance(
      StartInstance(
        id: start.id,
        programId: assigned,
        startDate: start.startDate,
        tz: start.tz,
        skipPolicy: start.skipPolicy,
        tm: start.tm,
        working: start.working,
        weekdays: start.weekdays,
        e1rm: start.e1rm,
        durationWeeks: start.durationWeeks,
        onEnd: start.onEnd,
        slotChoices: start.slotChoices,
      ),
    );
  }
}
