// ignore_for_file: constant_identifier_names
// contracts/v1.2/gym-machine-stage5-merge.md 4절 DTO. 응답은 관대하게 읽는다(없는 키·낯선 값은 기본값).

/// 합치기 때 옮긴 기록의 기구. 둘 중 하나: 있는 기구([machineId]) 또는 새 기구 이름([name]).
class MergeMachine {
  final String locationId;
  final String? machineId;
  final String? name;
  const MergeMachine({required this.locationId, this.machineId, this.name});

  /// 있는 기구면 machineId 만, 새 기구면 name 과 locationId.
  Map<String, Object?> toJson() => machineId != null
      ? {'machineId': machineId}
      : {'locationId': locationId, if (name != null) 'name': name};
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

/// 미리보기 경고. 코드: SESSION_OVERLAP · ACTIVE_PROGRAMS · SESSION_IN_PROGRESS. 문자열만 오면 code 는 빈 문자열.
class MergeWarning {
  final String code;
  final String message;
  final int? count;
  const MergeWarning({this.code = '', required this.message, this.count});

  static const sessionInProgress = 'SESSION_IN_PROGRESS';

  static MergeWarning? parse(Object? w) {
    if (w is String) return MergeWarning(message: w);
    if (w is Map) {
      final msg = w['message'];
      final code = w['code'];
      if (msg is! String && code is! String) return null;
      return MergeWarning(
        code: code is String ? code : '',
        message: msg is String ? msg : (code as String),
        count: w['count'] is num ? (w['count'] as num).toInt() : null,
      );
    }
    return null;
  }
}

class MergePreview {
  final MergeCounts counts;
  final List<MergeWarning> warnings;
  const MergePreview({required this.counts, this.warnings = const []});

  bool get sessionInProgress => warnings.any((w) => w.code == MergeWarning.sessionInProgress);

  factory MergePreview.fromJson(Map<String, Object?> j) => MergePreview(
    counts: MergeCounts.fromJson(j['counts']),
    warnings: [
      for (final w in (j['warnings'] as List? ?? const [])) ?MergeWarning.parse(w),
    ],
  );
}

class MergeRef {
  final String id;
  final String name;

  /// 기구일 때만(장소 id·이름).
  final String? locationId;
  final String? locationName;
  const MergeRef({required this.id, required this.name, this.locationId, this.locationName});

  factory MergeRef.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    return MergeRef(
      id: j['id'] is String ? j['id'] as String : '',
      name: j['name'] is String ? j['name'] as String : '',
      locationId: j['locationId'] as String?,
      locationName: j['locationName'] as String?,
    );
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

  /// 되돌릴 때 건너뛴 행 수(되돌린 합치기에만).
  final int? skipped;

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
    this.skipped,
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
    skipped: j['skipped'] is num ? (j['skipped'] as num).toInt() : null,
    source: j['source'] as String?,
    clientName: j['clientName'] as String?,
    reason: j['reason'] as String?,
  );
}

class MergeUndoResult {
  final ExerciseMerge? merge;
  final int skipped;
  const MergeUndoResult({this.merge, this.skipped = 0});

  /// `{merge, skipped}` 도, ExerciseMerge 자체(status UNDONE, skipped)도 읽는다.
  factory MergeUndoResult.fromJson(Map<String, Object?> j) {
    final nested = j['merge'] is Map;
    final ExerciseMerge? merge = nested
        ? ExerciseMerge.fromJson((j['merge'] as Map).cast<String, Object?>())
        : (j['id'] is String ? ExerciseMerge.fromJson(j) : null);
    final skipped = j['skipped'] is num ? (j['skipped'] as num).toInt() : (merge?.skipped ?? 0);
    return MergeUndoResult(merge: merge, skipped: skipped);
  }
}
