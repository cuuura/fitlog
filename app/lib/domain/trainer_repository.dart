// v2.0 트레이너 모드 저장소(REST 전용, 온라인에서만). 실패는 ApiException.
import '../core/api/dto.dart' show Session;
import '../core/api/trainer_dto.dart';

abstract interface class TrainerRepository {
  // ---- 역할
  Future<bool> setTrainerMode(bool enabled);

  // ---- 회원 쪽: 내 트레이너
  Future<List<MyTrainer>> myTrainers();
  Future<InvitePreview> previewInvite(String code);
  Future<MyTrainer> acceptInvite(String code, {bool shareBody = true});
  Future<MyTrainer> setShareBody(String linkId, bool shareBody);
  Future<void> endMyTrainer(String linkId);

  // ---- 회원 쪽: 피드백
  Future<int> unreadFeedbackCount();
  Future<List<TrainerFeedback>> myFeedback({String? sessionId});
  Future<TrainerFeedback> reply(String parentId, String body);
  Future<void> markRead(List<String> ids);
  Future<TrainerFeedback> editFeedback(String id, String body);
  Future<void> deleteFeedback(String id);

  // ---- 트레이너 쪽
  Future<List<MemberSummary>> members();
  Future<MemberSummary> setMemberLabel(String memberId, String? label);
  Future<void> endMember(String memberId);
  Future<List<Invite>> invites();
  Future<Invite> createInvite({String? note, int maxUses = 1, int expiresInDays = 7});
  Future<void> revokeInvite(String id);
  Future<MemberOverview> overview(String memberId);
  Future<List<MemberSessionRow>> memberSessions(String memberId, {DateTime? before, int limit = 30});
  Future<Session> memberSession(String memberId, String sessionId);
  Future<List<MemberProgramRow>> memberPrograms(String memberId);
  Future<List<MemberInstanceRow>> memberInstances(String memberId);
  Future<String> assignProgram(String memberId, {required String sourceProgramId});
  Future<List<TrainerFeedback>> memberFeedback(String memberId, {String? sessionId});
  Future<TrainerFeedback> postMemberFeedback(
    String memberId, {
    required TrainerFeedbackTarget targetType,
    required String targetId,
    String? parentId,
    required String body,
  });
}
