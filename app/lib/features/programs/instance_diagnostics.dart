// 진행 중 프로그램의 진단 정보(문제 신고용). 사용자가 직접 복사해 보낸다. 개인 정보 없이 id·요일·날짜만 담는다.
import 'dart:convert';

import '../../core/api/history_dto.dart';
import '../../core/api/program_dto.dart';

/// [plan]은 앞의 8개, [history]는 최근 5개만 담는다. 앱 버전은 앱이 노출하는 곳이 없어 넣지 않는다.
Map<String, Object?> buildInstanceDiagnostics({
  required Instance instance,
  required List<PlannedWorkout> plan,
  List<InstanceChange> history = const [],
  required DateTime now,
  required String apiBaseUrl,
}) {
  final defDays = instance.definition?['days'];
  final days = <Map<String, Object?>>[
    if (defDays is List)
      for (final d in defDays)
        if (d is Map) {'key': d['key'], 'weekday': d['weekday']},
  ];
  final recent = [...history]
    ..sort((a, b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
  return {
    'apiBaseUrl': apiBaseUrl,
    'copiedAt': now.toLocal().toIso8601String(),
    'instance': {
      'id': instance.id,
      'programId': instance.programId,
      'name': instance.name,
      'status': instance.status.name,
      'skipPolicy': instance.skipPolicy.name,
      'startDate': formatDate(instance.startDate),
      'weekdays': [for (final d in days) d['weekday']],
      'previousInstanceId': instance.previousInstanceId,
      'nextInstanceId': instance.nextInstanceId,
      'definitionRevision': instance.definitionRevision,
      'programRevision': instance.programRevision,
      'stale': instance.stale,
      'sameProgramActive': instance.sameProgramActive,
      if (instance.definition != null) 'days': days,
    },
    'plan': [
      for (final w in plan.take(8))
        {
          'planSeq': w.planSeq,
          'dayKey': w.dayKey,
          'weekday': w.weekday,
          'scheduledDate': w.scheduledDate == null ? null : formatDate(w.scheduledDate!),
          'expectedDate': w.expectedDate == null ? null : formatDate(w.expectedDate!),
        },
    ],
    'history': [
      for (final c in recent.take(5)) {'kind': c.kind.name, 'actor': c.actor, 'at': c.createdAt?.toUtc().toIso8601String()},
    ],
  };
}

String instanceDiagnosticsJson(Map<String, Object?> m) => const JsonEncoder.withIndent('  ').convert(m);
