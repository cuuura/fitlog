import 'dart:convert';

import 'package:fitlog/core/api/history_dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/programs/instance_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedWorkout _pw(int seq, {DateTime? expected}) => PlannedWorkout(
  instanceId: 'i',
  planSeq: seq,
  dayIndex: 0,
  dayKey: 'A',
  dayName: 'A',
  week: 1,
  cycle: 1,
  expectedDate: expected,
  exercises: const [],
);

void main() {
  test('진단 정보: 필드·상한(계획 8, 이력 5)·JSON 변환', () {
    final inst = Instance(
      id: 'i',
      programId: 'p',
      name: '5x5',
      status: InstanceStatus.ACTIVE,
      skipPolicy: SkipPolicy.SHIFT,
      startDate: DateTime(2026, 11, 26),
      state: const InstanceState(),
      definition: const {
        'days': [
          {'key': 'A', 'weekday': 'MON'},
          {'key': 'B'},
        ],
      },
      sameProgramActive: const ['j'],
    );
    final m = buildInstanceDiagnostics(
      instance: inst,
      plan: [for (var n = 1; n <= 12; n++) _pw(n, expected: n == 1 ? DateTime(2026, 11, 28) : null)],
      history: [
        for (var n = 0; n < 7; n++)
          InstanceChange(id: 'c$n', kind: InstanceChangeKind.status, actor: 'USER', createdAt: DateTime.utc(2026, 11, 1 + n)),
      ],
      now: DateTime(2026, 12, 4, 9),
      apiBaseUrl: 'http://x',
    );
    final back = jsonDecode(instanceDiagnosticsJson(m)) as Map<String, dynamic>;
    expect(back['apiBaseUrl'], 'http://x');
    expect(back['instance']['id'], 'i');
    expect(back['instance']['startDate'], '2026-11-26');
    expect(back['instance']['sameProgramActive'], ['j']);
    expect(back['instance']['days'], [
      {'key': 'A', 'weekday': 'MON'},
      {'key': 'B', 'weekday': null},
    ]);
    expect((back['plan'] as List).length, 8);
    expect(back['plan'][0]['expectedDate'], '2026-11-28');
    expect(back['plan'][1]['expectedDate'], isNull);
    expect((back['history'] as List).length, 5);
    expect(back['history'][0]['at'], startsWith('2026-11-07')); // 최근 것부터
    expect(back['history'][0]['kind'], 'status');
  });
}
