// v2.0 트레이너 모드 테스트용 대역 저장소. 서버 없이 상태를 메모리에 둔다.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart' show Session;
import 'package:fitlog/core/api/trainer_dto.dart';
import 'package:fitlog/domain/trainer_repository.dart';

class FakeTrainerRepository implements TrainerRepository {
  FakeTrainerRepository({
    this.trainers = const [],
    this.members_ = const [],
    this.invitesList = const [],
    this.feedback = const [],
    this.unread = 0,
    this.sessions = const {},
  });

  List<MyTrainer> trainers;
  List<MemberSummary> members_;
  List<Invite> invitesList;
  List<TrainerFeedback> feedback;
  int unread;
  Map<String, Session> sessions;
  List<MemberProgramRow> programRows = const [];
  List<MemberInstanceRow> instanceRows = const [];

  /// 켜기·끄기가 이 오류로 실패하게(활성 회원 있음 등).
  ApiException? modeError;
  bool mode = false;

  /// 미리보기·수락이 이 오류로 실패하게.
  ApiException? inviteError;

  final calls = <String>[];
  final read = <String>[];

  @override
  Future<bool> setTrainerMode(bool enabled) async {
    calls.add('mode:$enabled');
    if (modeError != null) throw modeError!;
    return mode = enabled;
  }

  @override
  Future<List<MyTrainer>> myTrainers() async => trainers;

  @override
  Future<InvitePreview> previewInvite(String code) async {
    calls.add('preview:$code');
    if (inviteError != null) throw inviteError!;
    return InvitePreview(code: code, trainer: const UserRef(id: 't1', displayName: '박트레'));
  }

  @override
  Future<MyTrainer> acceptInvite(String code, {bool shareBody = true}) async {
    calls.add('accept:$code:$shareBody');
    if (inviteError != null) throw inviteError!;
    final t = MyTrainer(linkId: 'l1', trainer: const UserRef(id: 't1', displayName: '박트레'), shareBody: shareBody);
    trainers = [...trainers, t];
    return t;
  }

  @override
  Future<MyTrainer> setShareBody(String linkId, bool shareBody) async {
    calls.add('share:$linkId:$shareBody');
    trainers = [for (final t in trainers) t.linkId == linkId ? t.copyWith(shareBody: shareBody) : t];
    return trainers.firstWhere((t) => t.linkId == linkId);
  }

  @override
  Future<void> endMyTrainer(String linkId) async {
    calls.add('endTrainer:$linkId');
    trainers = [for (final t in trainers) if (t.linkId != linkId) t];
  }

  @override
  Future<int> unreadFeedbackCount() async => unread;

  @override
  Future<List<TrainerFeedback>> myFeedback({String? sessionId}) async => [
    for (final f in feedback) if (sessionId == null || f.sessionId == sessionId) f,
  ];

  @override
  Future<TrainerFeedback> reply(String parentId, String body) async {
    calls.add('reply:$parentId:$body');
    final parent = feedback.firstWhere((f) => f.id == parentId);
    final f = TrainerFeedback(
      id: 'r${feedback.length}',
      memberId: parent.memberId,
      author: const TrainerFeedbackAuthor(id: 'me', displayName: '나'),
      targetType: parent.targetType,
      targetId: parent.targetId,
      sessionId: parent.sessionId,
      parentId: parentId,
      body: body,
      createdAt: DateTime.utc(2026, 12, 2, 10),
    );
    feedback = [...feedback, f];
    return f;
  }

  @override
  Future<void> markRead(List<String> ids) async {
    read.addAll(ids);
  }

  @override
  Future<TrainerFeedback> editFeedback(String id, String body) async => feedback.firstWhere((f) => f.id == id);

  @override
  Future<void> deleteFeedback(String id) async => feedback = [for (final f in feedback) if (f.id != id) f];

  @override
  Future<List<MemberSummary>> members() async => members_;

  @override
  Future<MemberSummary> setMemberLabel(String memberId, String? label) async => members_.firstWhere((m) => m.member.id == memberId);

  @override
  Future<void> endMember(String memberId) async {
    calls.add('endMember:$memberId');
    members_ = [for (final m in members_) if (m.member.id != memberId) m];
  }

  @override
  Future<List<Invite>> invites() async => invitesList;

  @override
  Future<Invite> createInvite({String? note, int maxUses = 1, int expiresInDays = 7}) async {
    calls.add('createInvite:${note ?? ''}:$maxUses:$expiresInDays');
    final i = Invite(id: 'i${invitesList.length}', code: 'ABCD2345', note: note, maxUses: maxUses);
    invitesList = [i, ...invitesList];
    return i;
  }

  @override
  Future<void> revokeInvite(String id) async {
    calls.add('revoke:$id');
    invitesList = [
      for (final i in invitesList)
        i.id == id
            ? Invite(id: i.id, code: i.code, note: i.note, maxUses: i.maxUses, usedCount: i.usedCount, state: InviteState.REVOKED)
            : i,
    ];
  }

  @override
  Future<MemberOverview> overview(String memberId) async =>
      MemberOverview(member: members_.firstWhere((m) => m.member.id == memberId).member);

  @override
  Future<List<MemberSessionRow>> memberSessions(String memberId, {DateTime? before, int limit = 30}) async => [];

  @override
  Future<Session> memberSession(String memberId, String sessionId) async => sessions[sessionId]!;

  @override
  Future<List<MemberProgramRow>> memberPrograms(String memberId) async => programRows;

  @override
  Future<List<MemberInstanceRow>> memberInstances(String memberId) async => instanceRows;

  @override
  Future<String> assignProgram(String memberId, {required String sourceProgramId}) async => 'assigned-$sourceProgramId';

  @override
  Future<List<TrainerFeedback>> memberFeedback(String memberId, {String? sessionId}) async => [
    for (final f in feedback) if (sessionId == null || f.sessionId == sessionId) f,
  ];

  @override
  Future<TrainerFeedback> postMemberFeedback(
    String memberId, {
    required TrainerFeedbackTarget targetType,
    required String targetId,
    String? parentId,
    required String body,
  }) async {
    calls.add('post:${targetType.name}:$targetId:$body');
    final f = TrainerFeedback(
      id: 'n${feedback.length}',
      memberId: memberId,
      author: const TrainerFeedbackAuthor(id: 't1', displayName: '박트레', isTrainer: true),
      targetType: targetType,
      targetId: targetId,
      sessionId: sessionsOf(targetId),
      parentId: parentId,
      body: body,
      createdAt: DateTime.utc(2026, 12, 2, 10),
    );
    feedback = [...feedback, f];
    return f;
  }

  /// 대상 id → 세션 id(대상이 세션·종목·세트 어느 것이든 첫 세션으로 본다. 테스트는 세션 하나만 쓴다).
  String? sessionsOf(String targetId) => sessions.keys.isEmpty ? null : sessions.keys.first;
}
