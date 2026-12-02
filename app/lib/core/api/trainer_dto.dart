// ignore_for_file: constant_identifier_names
// contracts/v2.0/trainer.md 3절 DTO. 모르는 필드·모르는 enum 값은 무시하거나 UNKNOWN 으로 읽는다(옛 APK 보호).
import 'dto.dart' show BodyMeasurement, SessionSummary;

DateTime? _dt(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;
Map<String, Object?> _m(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
List<Map<String, Object?>> _items(Object? v) => [
  for (final e in (v is Map ? (v['items'] as List? ?? const []) : (v is List ? v : const []))) if (e is Map) e.cast<String, Object?>(),
];

/// `{ id, displayName }`. 트레이너·작성자 표시용.
class UserRef {
  final String id;
  final String displayName;
  const UserRef({required this.id, required this.displayName});

  factory UserRef.fromJson(Map<String, Object?> j) =>
      UserRef(id: j['id'] as String? ?? '', displayName: j['displayName'] as String? ?? '');

  /// 없거나 모양이 틀리면 null(프로그램·인스턴스의 assignedBy).
  static UserRef? tryParse(Object? v) => v is Map && v['id'] is String ? UserRef.fromJson(v.cast()) : null;
}

/// `{ id, displayName, email }`.
class MemberRef {
  final String id;
  final String displayName;
  final String email;
  const MemberRef({required this.id, required this.displayName, this.email = ''});

  factory MemberRef.fromJson(Map<String, Object?> j) => MemberRef(
    id: j['id'] as String? ?? '',
    displayName: j['displayName'] as String? ?? '',
    email: j['email'] as String? ?? '',
  );

  /// 화면에 보일 이름. 이름이 없으면 이메일.
  String get label => displayName.isNotEmpty ? displayName : email;
}

enum InviteState { ACTIVE, USED_UP, EXPIRED, REVOKED, UNKNOWN }

InviteState _inviteState(Object? v) => InviteState.values.firstWhere((e) => e.name == v, orElse: () => InviteState.UNKNOWN);

class Invite {
  final String id;
  final String code;
  final String? note;
  final int maxUses;
  final int usedCount;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final InviteState state;
  const Invite({
    required this.id,
    required this.code,
    this.note,
    this.maxUses = 1,
    this.usedCount = 0,
    this.expiresAt,
    this.createdAt,
    this.state = InviteState.ACTIVE,
  });

  factory Invite.fromJson(Map<String, Object?> j) => Invite(
    id: j['id'] as String,
    code: j['code'] as String,
    note: j['note'] as String?,
    maxUses: (j['maxUses'] as num?)?.toInt() ?? 1,
    usedCount: (j['usedCount'] as num?)?.toInt() ?? 0,
    expiresAt: _dt(j['expiresAt']),
    createdAt: _dt(j['createdAt']),
    state: _inviteState(j['state']),
  );

  /// 취소할 수 있는 초대(아직 쓸 수 있음).
  bool get revocable => state == InviteState.ACTIVE;

  static List<Invite> listFrom(Object? body) => [for (final j in _items(body)) Invite.fromJson(j)];
}

/// 회원이 코드를 넣었을 때 연결 전 미리보기.
class InvitePreview {
  final String code;
  final UserRef trainer;
  final DateTime? expiresAt;
  const InvitePreview({required this.code, required this.trainer, this.expiresAt});

  factory InvitePreview.fromJson(Map<String, Object?> j) => InvitePreview(
    code: j['code'] as String? ?? '',
    trainer: UserRef.fromJson(_m(j['trainer'])),
    expiresAt: _dt(j['expiresAt']),
  );
}

/// 내가 연결된 트레이너 한 명.
class MyTrainer {
  final String linkId;
  final UserRef trainer;
  final bool shareBody;
  final DateTime? since;
  const MyTrainer({required this.linkId, required this.trainer, this.shareBody = true, this.since});

  factory MyTrainer.fromJson(Map<String, Object?> j) => MyTrainer(
    linkId: j['linkId'] as String,
    trainer: UserRef.fromJson(_m(j['trainer'])),
    shareBody: j['shareBody'] as bool? ?? true,
    since: _dt(j['since']),
  );

  MyTrainer copyWith({bool? shareBody}) =>
      MyTrainer(linkId: linkId, trainer: trainer, shareBody: shareBody ?? this.shareBody, since: since);

  static List<MyTrainer> listFrom(Object? body) => [for (final j in _items(body)) MyTrainer.fromJson(j)];
}

class ActiveProgramRef {
  final String instanceId;
  final String name;
  final bool assignedByMe;
  const ActiveProgramRef({required this.instanceId, required this.name, this.assignedByMe = false});

  factory ActiveProgramRef.fromJson(Map<String, Object?> j) => ActiveProgramRef(
    instanceId: j['instanceId'] as String? ?? '',
    name: j['name'] as String? ?? '',
    assignedByMe: j['assignedByMe'] as bool? ?? false,
  );

  static List<ActiveProgramRef> listFrom(Object? v) => [
    for (final e in (v is List ? v : const [])) if (e is Map) ActiveProgramRef.fromJson(e.cast()),
  ];
}

class MemberSummary {
  final String linkId;
  final MemberRef member;
  final String? label;
  final bool shareBody;
  final DateTime? since;
  final DateTime? lastSessionAt;
  final int sessionsLast7d;
  final List<ActiveProgramRef> activePrograms;
  final int unreadFeedback;
  const MemberSummary({
    required this.linkId,
    required this.member,
    this.label,
    this.shareBody = true,
    this.since,
    this.lastSessionAt,
    this.sessionsLast7d = 0,
    this.activePrograms = const [],
    this.unreadFeedback = 0,
  });

  factory MemberSummary.fromJson(Map<String, Object?> j) => MemberSummary(
    linkId: j['linkId'] as String? ?? '',
    member: MemberRef.fromJson(_m(j['member'])),
    label: j['label'] as String?,
    shareBody: j['shareBody'] as bool? ?? true,
    since: _dt(j['since']),
    lastSessionAt: _dt(j['lastSessionAt']),
    sessionsLast7d: (j['sessionsLast7d'] as num?)?.toInt() ?? 0,
    activePrograms: ActiveProgramRef.listFrom(j['activePrograms']),
    unreadFeedback: (j['unreadFeedback'] as num?)?.toInt() ?? 0,
  );

  /// 트레이너가 붙인 별칭이 있으면 별칭, 없으면 회원 이름.
  String get title => (label != null && label!.trim().isNotEmpty) ? label!.trim() : member.label;

  static List<MemberSummary> listFrom(Object? body) => [for (final j in _items(body)) MemberSummary.fromJson(j)];
}

/// 3대 운동 한 줄(서버 StrengthSummary.lifts).
class Big3Lift {
  final String key;
  final String exerciseId;
  final double? oneRmKg;
  final String? source;
  const Big3Lift({required this.key, required this.exerciseId, this.oneRmKg, this.source});

  factory Big3Lift.fromJson(Map<String, Object?> j) => Big3Lift(
    key: j['key'] as String? ?? '',
    exerciseId: j['exerciseId'] as String? ?? '',
    oneRmKg: (j['oneRmKg'] as num?)?.toDouble(),
    source: j['source'] as String?,
  );
}

/// overview.big3 (회원 strength-summary 와 같은 모양).
class Big3Summary {
  final List<Big3Lift> lifts;
  final double? totalKg;
  final bool totalIncludesEstimate;
  final double? bodyweightKg;
  final double? bodyweightMultiple;
  const Big3Summary({
    this.lifts = const [],
    this.totalKg,
    this.totalIncludesEstimate = false,
    this.bodyweightKg,
    this.bodyweightMultiple,
  });

  static Big3Summary? tryParse(Object? v) {
    if (v is! Map) return null;
    return Big3Summary(
      lifts: [for (final e in (v['lifts'] as List? ?? const [])) if (e is Map) Big3Lift.fromJson(e.cast())],
      totalKg: (v['totalKg'] as num?)?.toDouble(),
      totalIncludesEstimate: v['totalIncludesEstimate'] as bool? ?? false,
      bodyweightKg: (v['bodyweightKg'] as num?)?.toDouble(),
      bodyweightMultiple: (v['bodyweightMultiple'] as num?)?.toDouble(),
    );
  }
}

class MemberOverview {
  final MemberRef member;
  final bool shareBody;
  final Big3Summary? big3;
  final BodyMeasurement? latestBody;
  final List<ActiveProgramRef> activePrograms;
  final List<SessionSummary> recentSessions;
  const MemberOverview({
    required this.member,
    this.shareBody = true,
    this.big3,
    this.latestBody,
    this.activePrograms = const [],
    this.recentSessions = const [],
  });

  factory MemberOverview.fromJson(Map<String, Object?> j) => MemberOverview(
    member: MemberRef.fromJson(_m(j['member'])),
    shareBody: j['shareBody'] as bool? ?? true,
    big3: Big3Summary.tryParse(j['big3']),
    latestBody: j['latestBody'] is Map ? BodyMeasurement.fromJson(_m(j['latestBody'])) : null,
    activePrograms: ActiveProgramRef.listFrom(j['activePrograms']),
    recentSessions: [
      for (final e in (j['recentSessions'] as List? ?? const [])) if (e is Map) SessionSummary.fromJson(e.cast()),
    ],
  );
}

/// 트레이너 쪽 세션 목록 한 줄: 기존 SessionSummary + feedbackCount.
class MemberSessionRow {
  final SessionSummary summary;
  final int feedbackCount;
  const MemberSessionRow(this.summary, this.feedbackCount);

  factory MemberSessionRow.fromJson(Map<String, Object?> j) =>
      MemberSessionRow(SessionSummary.fromJson(j), (j['feedbackCount'] as num?)?.toInt() ?? 0);
}

/// 회원에게 보이는 내 프로그램 목록 한 줄(`GET /trainer/members/{m}/programs`).
class MemberProgramRow {
  final String id;
  final String name;
  final bool assignedByMe;
  final UserRef? assignedBy;
  const MemberProgramRow({required this.id, required this.name, this.assignedByMe = false, this.assignedBy});

  factory MemberProgramRow.fromJson(Map<String, Object?> j) => MemberProgramRow(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    assignedByMe: j['assignedByMe'] as bool? ?? false,
    assignedBy: UserRef.tryParse(j['assignedBy']),
  );
}

/// 회원의 진행 중 인스턴스 한 줄(트레이너 화면용): 기존 Instance 모양에서 필요한 것만.
class MemberInstanceRow {
  final String id;
  final String name;
  final String status;
  final bool assignedByMe;
  final UserRef? assignedBy;
  const MemberInstanceRow({
    required this.id,
    required this.name,
    this.status = 'ACTIVE',
    this.assignedByMe = false,
    this.assignedBy,
  });

  factory MemberInstanceRow.fromJson(Map<String, Object?> j) => MemberInstanceRow(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    status: j['status'] as String? ?? 'ACTIVE',
    assignedByMe: j['assignedByMe'] as bool? ?? false,
    assignedBy: UserRef.tryParse(j['assignedBy']),
  );

  bool get finished => status == 'FINISHED';
}

enum TrainerFeedbackTarget { SESSION, SESSION_EXERCISE, SET, PROGRAM_INSTANCE, UNKNOWN }

TrainerFeedbackTarget trainerFeedbackTargetOf(Object? v) =>
    TrainerFeedbackTarget.values.firstWhere((e) => e.name == v, orElse: () => TrainerFeedbackTarget.UNKNOWN);

class TrainerFeedbackAuthor {
  final String id;
  final String displayName;
  final bool isTrainer;
  const TrainerFeedbackAuthor({required this.id, required this.displayName, this.isTrainer = false});

  factory TrainerFeedbackAuthor.fromJson(Map<String, Object?> j) => TrainerFeedbackAuthor(
    id: j['id'] as String? ?? '',
    displayName: j['displayName'] as String? ?? '',
    isTrainer: j['isTrainer'] as bool? ?? false,
  );
}

class TrainerFeedback {
  final String id;
  final String memberId;
  final TrainerFeedbackAuthor author;
  final TrainerFeedbackTarget targetType;
  final String targetId;
  final String? sessionId;
  final String? parentId;
  final String body;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// 요청자 기준 읽음.
  final bool read;
  const TrainerFeedback({
    required this.id,
    required this.memberId,
    required this.author,
    required this.targetType,
    required this.targetId,
    this.sessionId,
    this.parentId,
    required this.body,
    this.createdAt,
    this.updatedAt,
    this.read = true,
  });

  factory TrainerFeedback.fromJson(Map<String, Object?> j) => TrainerFeedback(
    id: j['id'] as String,
    memberId: j['memberId'] as String? ?? '',
    author: TrainerFeedbackAuthor.fromJson(_m(j['author'])),
    targetType: trainerFeedbackTargetOf(j['targetType']),
    targetId: j['targetId'] as String? ?? '',
    sessionId: j['sessionId'] as String?,
    parentId: j['parentId'] as String?,
    body: j['body'] as String? ?? '',
    createdAt: _dt(j['createdAt']),
    updatedAt: _dt(j['updatedAt']),
    read: j['read'] as bool? ?? true,
  );

  static List<TrainerFeedback> listFrom(Object? body) => [for (final j in _items(body)) TrainerFeedback.fromJson(j)];
}

/// `PUT /v1/me/trainer` 응답.
class TrainerModeResult {
  final bool trainerEnabled;
  const TrainerModeResult(this.trainerEnabled);
  factory TrainerModeResult.fromJson(Map<String, Object?> j) => TrainerModeResult(j['trainerEnabled'] as bool? ?? false);
}
