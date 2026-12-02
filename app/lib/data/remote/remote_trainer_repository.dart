import '../../core/api/api_client.dart';
import '../../core/api/dto.dart' show Session;
import '../../core/api/trainer_dto.dart';
import '../../domain/trainer_repository.dart';

class RemoteTrainerRepository implements TrainerRepository {
  RemoteTrainerRepository(this.api);
  final ApiClient api;

  @override
  Future<bool> setTrainerMode(bool enabled) async => (await api.putTrainerMode(enabled)).trainerEnabled;

  @override
  Future<List<MyTrainer>> myTrainers() => api.getMyTrainers();
  @override
  Future<InvitePreview> previewInvite(String code) => api.previewInvite(code);
  @override
  Future<MyTrainer> acceptInvite(String code, {bool shareBody = true}) => api.acceptInvite(code, shareBody: shareBody);
  @override
  Future<MyTrainer> setShareBody(String linkId, bool shareBody) => api.patchMyTrainer(linkId, shareBody: shareBody);
  @override
  Future<void> endMyTrainer(String linkId) => api.deleteMyTrainer(linkId);

  @override
  Future<int> unreadFeedbackCount() => api.getFeedbackUnreadCount();
  @override
  Future<List<TrainerFeedback>> myFeedback({String? sessionId}) => api.getFeedback(sessionId: sessionId);
  @override
  Future<TrainerFeedback> reply(String parentId, String body) => api.replyFeedback(parentId, body);
  @override
  Future<void> markRead(List<String> ids) => ids.isEmpty ? Future.value() : api.markFeedbackRead(ids);
  @override
  Future<TrainerFeedback> editFeedback(String id, String body) => api.patchFeedback(id, body);
  @override
  Future<void> deleteFeedback(String id) => api.deleteFeedback(id);

  @override
  Future<List<MemberSummary>> members() => api.getTrainerMembers();
  @override
  Future<MemberSummary> setMemberLabel(String memberId, String? label) => api.patchTrainerMember(memberId, label: label);
  @override
  Future<void> endMember(String memberId) => api.deleteTrainerMember(memberId);
  @override
  Future<List<Invite>> invites() => api.getInvites();
  @override
  Future<Invite> createInvite({String? note, int maxUses = 1, int expiresInDays = 7}) =>
      api.createInvite(note: note, maxUses: maxUses, expiresInDays: expiresInDays);
  @override
  Future<void> revokeInvite(String id) => api.revokeInvite(id);
  @override
  Future<MemberOverview> overview(String memberId) => api.getMemberOverview(memberId);
  @override
  Future<List<MemberSessionRow>> memberSessions(String memberId, {DateTime? before, int limit = 30}) =>
      api.getMemberSessions(memberId, before: before, limit: limit);
  @override
  Future<Session> memberSession(String memberId, String sessionId) => api.forMember(memberId).getSession(sessionId);
  @override
  Future<List<MemberProgramRow>> memberPrograms(String memberId) => api.getMemberPrograms(memberId);
  @override
  Future<List<MemberInstanceRow>> memberInstances(String memberId) => api.getMemberInstances(memberId);
  @override
  Future<String> assignProgram(String memberId, {required String sourceProgramId}) =>
      api.assignProgram(memberId, sourceProgramId: sourceProgramId);
  @override
  Future<List<TrainerFeedback>> memberFeedback(String memberId, {String? sessionId}) =>
      api.getMemberFeedback(memberId, sessionId: sessionId);
  @override
  Future<TrainerFeedback> postMemberFeedback(
    String memberId, {
    required TrainerFeedbackTarget targetType,
    required String targetId,
    String? parentId,
    required String body,
  }) => api.postMemberFeedback(memberId, targetType: targetType.name, targetId: targetId, parentId: parentId, body: body);
}
