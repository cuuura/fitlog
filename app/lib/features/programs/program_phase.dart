// v1.2 2차(phases-rpe.md): 기간·단계·끝 동작을 정의/인스턴스에서 읽는 도우미. 계산은 서버가 하고 앱은 보이기만 한다.
import '../../core/api/program_dto.dart';
import '../../l10n/gen/app_localizations.dart';

/// 정의의 단계 목록(이름·주 수). 없으면 빈 목록. 모양이 틀린 줄은 건너뛴다.
List<({String key, String name, int weeks})> programPhases(Map<String, Object?> def) => [
  for (final p in (def['phases'] as List? ?? const []))
    if (p is Map && p['name'] is String && p['weeks'] is num)
      (key: '${p['key'] ?? ''}', name: p['name'] as String, weeks: (p['weeks'] as num).toInt()),
];

/// 정의의 durationWeeks(없으면 null).
int? programDurationWeeks(Map<String, Object?> def) {
  final v = def['durationWeeks'];
  return v is num ? v.toInt() : null;
}

/// 정의에 적힌 onEnd(없거나 모르는 type이면 null).
OnEnd? programOnEnd(Map<String, Object?> def) => OnEnd.tryParse(def['onEnd']);

/// 정의가 끝 동작을 적지 않았을 때 서버 기본값: 단계가 있으면 다시 처음부터, 아니면 끝내기.
OnEnd programDefaultOnEnd(Map<String, Object?> def) {
  final explicit = programOnEnd(def);
  if (explicit != null) return explicit;
  final hasPhases = def['phases'] is List && (def['phases'] as List).isNotEmpty;
  return OnEnd(hasPhases ? OnEndType.REPEAT : OnEndType.FINISH);
}

bool sameOnEnd(OnEnd a, OnEnd b) =>
    a.type == b.type &&
    (a.type != OnEndType.NEXT_PROGRAM || (a.programId == b.programId && a.carryTm == b.carryTm));

/// 진행 표시: 단계가 있으면 '근비대 2/4주', 아니면 전체 주가 있을 때 '5/12주'. 둘 다 없으면 null.
/// 주 번호는 지금 하는 주(지난 주 수 + 1, 끝난 인스턴스는 전체 주).
String? instanceProgressText(AppLocalizations l, Instance i) {
  final ph = i.phase;
  if (ph != null) return l.instancePhaseProgress(ph.name, ph.week, ph.weeks);
  final total = i.totalWeeks;
  if (total == null || total <= 0) return null;
  final cur = i.status == InstanceStatus.FINISHED ? total : (i.weeksDone + 1).clamp(1, total);
  return l.instanceWeeksProgress(cur, total);
}

/// 끝 동작 한 줄: '다시 처음부터' / '끝내기' / '"○○"로 이어서'. [programName]은 NEXT_PROGRAM 대상 이름(모르면 null).
String onEndText(AppLocalizations l, OnEnd e, {String? programName}) => switch (e.type) {
  OnEndType.REPEAT => l.periodEndRepeat,
  OnEndType.FINISH => l.periodEndFinish,
  OnEndType.NEXT_PROGRAM => programName == null ? l.periodEndNextUnset : l.periodEndNextNamed(programName),
};

/// 요일이 서로 겹치면 안 되는 날 키 묶음. 단계(phases)가 있으면 단계마다 한 묶음(다른 단계끼리는 같은 요일을 써도 된다),
/// 어느 단계에도 없는 날은 따로 한 묶음, 단계가 없으면 전체가 한 묶음(서버 applyWeekdays와 같은 규칙).
List<Set<String>> weekdayGroups(Map<String, Object?> def) {
  final all = <String>{
    for (final d in (def['days'] as List? ?? const []))
      if (d is Map && d['key'] != null) '${d['key']}',
  };
  final groups = <Set<String>>[
    for (final p in (def['phases'] as List? ?? const []))
      if (p is Map && p['days'] is List) {for (final k in p['days'] as List) '$k'},
  ];
  if (groups.isEmpty) return [all];
  final rest = all.difference({for (final g in groups) ...g});
  return [...groups, if (rest.isNotEmpty) rest];
}

/// [dayKey]와 요일이 겹치면 안 되는 다른 날 키.
Set<String> weekdaySiblings(Map<String, Object?> def, String dayKey) => {
  for (final g in weekdayGroups(def))
    if (g.contains(dayKey)) ...g,
}..remove(dayKey);

/// 날 키 → 요일 맵에서 같은 묶음 안에 같은 요일이 두 번 나오면 true.
bool weekdaysConflict(Map<String, Object?> def, Map<String, String> weekdays) {
  for (final g in weekdayGroups(def)) {
    final used = [for (final k in g) ?weekdays[k]];
    if (used.toSet().length < used.length) return true;
  }
  return false;
}
