// v2.0 트레이너가 회원에게 프로그램을 배정·시작·고칠 때 쓰는 프로그램 저장소.
// 기존 RemoteProgramRepository 를 그대로 쓰고, 회원 데이터에 닿는 메서드만 회원 경로(/v1/trainer/members/{m}/…)로 돌린다.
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

  // 시작 화면은 "원본" 프로그램(내 프로그램·템플릿)을 내 계정으로 읽는다: getProgram·suggest·previewStart 는 상속 그대로.

  /// 제안값은 트레이너 본인의 1RM 으로 계산된 것이라 회원에게 맞지 않는다. 필요한 칸만 남기고 값은 비워 트레이너가 입력하게 한다.
  @override
  Future<List<SuggestItem>> suggest(String programId) async => [
    for (final i in await super.suggest(programId))
      SuggestItem(
        key: i.key,
        exerciseId: i.exerciseId,
        needs: i.needs,
        optional: i.optional,
        derivedFrom: i.derivedFrom,
        derivedRatio: i.derivedRatio,
        percent: i.percent,
      ),
  ];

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
