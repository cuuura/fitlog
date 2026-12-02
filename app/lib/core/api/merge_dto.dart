// ignore_for_file: constant_identifier_names
// contracts/v1.2/gym-machine-stage5-merge.md 4절 DTO. 응답은 관대하게 읽는다(없는 키·낯선 값은 기본값).

/// 합치기 때 옮긴 기록의 기구. 둘 중 하나: 있는 기구([machineId]) 또는 새 기구 이름([name]).
class MergeMachine {
  final String locationId;
  final String? machineId;
  final String? name;
  const MergeMachine({required this.locationId, this.machineId, this.name});

  Map<String, Object?> toJson() => {
    'locationId': locationId,
    if (machineId != null) 'machineId': machineId,
    if (machineId == null && name != null) 'name': name,
  };
}

class MergeCounts {
  final int sessions;
  final int sets;
  final int oneRms;
  final int programs;
  final int scheduled;
  final int machines;
  const MergeCounts({
    this.sessions = 0,
    this.sets = 0,
    this.oneRms = 0,
    this.programs = 0,
    this.scheduled = 0,
    this.machines = 0,
  });

  static int _n(Object? v) => v is num ? v.toInt() : 0;

  factory MergeCounts.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return MergeCounts(
      sessions: _n(j['sessions']),
      sets: _n(j['sets']),
      oneRms: _n(j['oneRms']),
      programs: _n(j['programs']),
      scheduled: _n(j['scheduled']),
      machines: _n(j['machines']),
    );
  }
}

class MergePreview {
  final MergeCounts counts;
  final List<String> warnings;
  const MergePreview({required this.counts, this.warnings = const []});

  factory MergePreview.fromJson(Map<String, Object?> j) => MergePreview(
    counts: MergeCounts.fromJson(j['counts']),
    warnings: [
      for (final w in (j['warnings'] as List? ?? const []))
        if (w is String) w,
    ],
  );
}

class MergeRef {
  final String id;
  final String name;
  const MergeRef({required this.id, required this.name});

  factory MergeRef.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return MergeRef(id: (j['id'] ?? '') as String, name: (j['name'] ?? '') as String);
  }
}

/// PENDING(AI 요청 승인 대기) · DONE · UNDONE · REJECTED · EXPIRED. 낯선 값은 [unknown].
enum MergeStatus {
  PENDING,
  DONE,
  UNDONE,
  REJECTED,
  EXPIRED,
  unknown;

  static MergeStatus parse(Object? v) => MergeStatus.values.firstWhere((e) => e.name == v, orElse: () => unknown);
}

class ExerciseMerge {
  final String id;
  final MergeRef from;
  final MergeRef into;
  final MergeRef? machine;
  final MergeCounts counts;
  final MergeStatus status;
  final DateTime? undoUntil;
  final DateTime? createdAt;

  /// APP | AI. 없으면 null.
  final String? source;
  final String? clientName;
  final String? reason;
  const ExerciseMerge({
    required this.id,
    required this.from,
    required this.into,
    this.machine,
    this.counts = const MergeCounts(),
    required this.status,
    this.undoUntil,
    this.createdAt,
    this.source,
    this.clientName,
    this.reason,
  });

  bool get isAi => source == 'AI';

  static DateTime? _dt(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

  factory ExerciseMerge.fromJson(Map<String, Object?> j) => ExerciseMerge(
    id: j['id'] as String,
    from: MergeRef.fromJson(j['from']),
    into: MergeRef.fromJson(j['into']),
    machine: j['machine'] is Map ? MergeRef.fromJson(j['machine']) : null,
    counts: MergeCounts.fromJson(j['counts']),
    status: MergeStatus.parse(j['status']),
    undoUntil: _dt(j['undoUntil']),
    createdAt: _dt(j['createdAt']),
    source: j['source'] as String?,
    clientName: j['clientName'] as String?,
    reason: j['reason'] as String?,
  );
}

class MergeUndoResult {
  final ExerciseMerge? merge;
  final int skipped;
  const MergeUndoResult({this.merge, this.skipped = 0});

  factory MergeUndoResult.fromJson(Map<String, Object?> j) => MergeUndoResult(
    merge: j['merge'] is Map ? ExerciseMerge.fromJson((j['merge'] as Map).cast<String, Object?>()) : null,
    skipped: j['skipped'] is num ? (j['skipped'] as num).toInt() : 0,
  );
}
