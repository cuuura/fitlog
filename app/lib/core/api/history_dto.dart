// contracts/v1.2/program-history.md 2·3절: 프로그램 revision 목록과 인스턴스 변경 이력.
// 모든 필드는 선택이다. 옛 서버가 보내지 않거나 모르는 값이어도 읽기에서 터지지 않는다.

DateTime? _dt(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;
String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;
Map<String, Object?>? _map(Object? v) => v is Map ? v.cast<String, Object?>() : null;

/// 변경 주체 표시: AI(라벨)·트레이너(라벨)·나·자동. 모르는 값은 '자동'.
String changeActorLabel(String? actor, String? label) {
  final l = (label ?? '').trim();
  return switch (actor) {
    'AI' => l.isEmpty ? 'AI' : 'AI($l)',
    'TRAINER' => l.isEmpty ? '트레이너' : '트레이너($l)',
    'USER' => '나',
    _ => '자동',
  };
}

/// GET /v1/programs/{id}/revisions 한 줄. [definition]은 /revisions/{rev} 에만 있다.
class ProgramRevisionEntry {
  final int revision;
  final String name;
  final String? actor;
  final String? actorLabel;
  final String? reason;
  final int? restoredFrom;
  final DateTime? createdAt;
  final Map<String, Object?>? definition;
  const ProgramRevisionEntry({
    required this.revision,
    required this.name,
    this.actor,
    this.actorLabel,
    this.reason,
    this.restoredFrom,
    this.createdAt,
    this.definition,
  });

  String get actorText => changeActorLabel(actor, actorLabel);

  /// revision이 없거나 숫자가 아니면 null(그 줄은 버린다).
  static ProgramRevisionEntry? tryParse(Object? v) {
    final j = _map(v);
    if (j == null || j['revision'] is! num) return null;
    return ProgramRevisionEntry(
      revision: (j['revision'] as num).toInt(),
      name: j['name'] is String ? j['name'] as String : '',
      actor: _str(j['actor']),
      actorLabel: _str(j['actorLabel']),
      reason: _str(j['reason']),
      restoredFrom: j['restoredFrom'] is num ? (j['restoredFrom'] as num).toInt() : null,
      createdAt: _dt(j['createdAt']),
      definition: _map(j['definition']),
    );
  }
}

/// 인스턴스 변경 종류. 모르는 값은 [other].
enum InstanceChangeKind { start, definition, swap, adjust, status, revert, other }

InstanceChangeKind _kindOf(Object? v) => switch (v) {
  'START' => InstanceChangeKind.start,
  'DEFINITION' => InstanceChangeKind.definition,
  'SWAP' => InstanceChangeKind.swap,
  'ADJUST' => InstanceChangeKind.adjust,
  'STATUS' => InstanceChangeKind.status,
  'REVERT' => InstanceChangeKind.revert,
  _ => InstanceChangeKind.other,
};

/// GET /v1/program-instances/{id}/changes 한 줄.
class InstanceChange {
  final String id;
  final InstanceChangeKind kind;
  final String? actor;
  final String? actorLabel;
  final String? reason;
  final Map<String, Object?>? before;
  final Map<String, Object?>? after;
  final String? revertedBy;
  final DateTime? createdAt;
  const InstanceChange({
    required this.id,
    required this.kind,
    this.actor,
    this.actorLabel,
    this.reason,
    this.before,
    this.after,
    this.revertedBy,
    this.createdAt,
  });

  String get actorText => changeActorLabel(actor, actorLabel);

  /// 되돌릴 수 있나: DEFINITION·SWAP·ADJUST·STATUS 이면서 아직 안 되돌렸을 때.
  bool get revertable =>
      revertedBy == null &&
      (kind == InstanceChangeKind.definition ||
          kind == InstanceChangeKind.swap ||
          kind == InstanceChangeKind.adjust ||
          kind == InstanceChangeKind.status);

  /// id가 없으면 null(그 줄은 버린다).
  static InstanceChange? tryParse(Object? v) {
    final j = _map(v);
    if (j == null || j['id'] == null) return null;
    return InstanceChange(
      id: '${j['id']}',
      kind: _kindOf(j['kind']),
      actor: _str(j['actor']),
      actorLabel: _str(j['actorLabel']),
      reason: _str(j['reason']),
      before: _map(j['before']),
      after: _map(j['after']),
      revertedBy: j['revertedBy'] == null ? null : '${j['revertedBy']}',
      createdAt: _dt(j['createdAt']),
    );
  }
}
