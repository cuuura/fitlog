// v1.2 2차(phases-rpe.md 4절): DTO — 새 필드 파싱, 모르는 값 방어, 요청 본문(기본값 통과).
import 'package:fitlog/core/api/dto.dart' show WorkoutSet;
import 'package:fitlog/core/api/program_dto.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _inst(Map<String, Object?> extra) => {
  'id': 'i1',
  'programId': 'p1',
  'name': '블록',
  'status': 'ACTIVE',
  'skipPolicy': 'SHIFT',
  'startDate': '2026-11-01',
  'state': {'tm': {'squat': 100}, 'e1rm': {'squat': 120.5}, 'week': 2, 'cycle': 1, 'seq': 5},
  ...extra,
};

void main() {
  test('Instance: 단계·기간·이어짐 필드, 없으면 null/0', () {
    final i = Instance.fromJson(
      _inst({
        'phase': {'index': 0, 'key': 'hyp', 'name': '근비대', 'week': 2, 'weeks': 4, 'count': 3},
        'weeksDone': 5,
        'totalWeeks': 12,
        'finishedAt': '2026-12-01T03:00:00Z',
        'previousInstanceId': 'i0',
        'nextInstanceId': 'i2',
        'nextError': '대상 없음',
      }),
    );
    expect(i.phase!.name, '근비대');
    expect(i.phase!.week, 2);
    expect(i.phase!.weeks, 4);
    expect(i.phase!.count, 3);
    expect(i.weeksDone, 5);
    expect(i.totalWeeks, 12);
    expect(i.finishedAt, DateTime.utc(2026, 12, 1, 3));
    expect(i.previousInstanceId, 'i0');
    expect(i.nextInstanceId, 'i2');
    expect(i.nextError, '대상 없음');
    expect(i.state.e1rm['squat'], 120.5);

    final plain = Instance.fromJson(_inst({}));
    expect(plain.phase, isNull);
    expect(plain.weeksDone, 0);
    expect(plain.totalWeeks, isNull);
    expect(plain.finishedAt, isNull);
    expect(plain.nextInstanceId, isNull);

    // 캐시 왕복(toJson → fromJson)
    final back = Instance.fromJson(i.toJson());
    expect(back.phase!.key, 'hyp');
    expect(back.totalWeeks, 12);
    expect(back.nextInstanceId, 'i2');
    expect(back.state.e1rm['squat'], 120.5);
  });

  test('모르는 값은 던지지 않는다: needs·onEnd.type·phase 모양', () {
    expect(SuggestItem.tryParse({'key': 'a', 'exerciseId': 'x', 'needs': 'WARP'}), isNull);
    expect(SuggestItem.tryParse({'key': 'a', 'exerciseId': 'x', 'needs': 'E1RM'})!.needs, SuggestNeeds.E1RM);
    expect(OnEnd.tryParse({'type': 'SOMETHING_NEW'}), isNull);
    expect(OnEnd.tryParse('x'), isNull);
    expect(OnEnd.tryParse({'type': 'NEXT_PROGRAM', 'programId': 'p', 'carryTm': false})!.carryTm, isFalse);
    expect(InstancePhase.tryParse({'name': 1}), isNull);
    expect(Instance.fromJson(_inst({'phase': 'oops'})).phase, isNull);
  });

  test('계획: targetRpe·phaseKey·phaseName 왕복', () {
    final w = PlannedWorkout.fromJson({
      'planSeq': 1,
      'dayIndex': 0,
      'dayKey': 'A',
      'dayName': 'A',
      'week': 1,
      'cycle': 1,
      'phaseKey': 'hyp',
      'phaseName': '근비대',
      'exercises': [
        {
          'key': 'squat',
          'exerciseId': 'e',
          'sets': [
            {'plannedSetKey': 'A.0.0', 'targetReps': 5, 'targetWeightKg': 100.0, 'targetRpe': 8.0},
            {'plannedSetKey': 'A.0.1', 'targetReps': 5},
          ],
        },
      ],
    });
    expect(w.phaseName, '근비대');
    expect(w.exercises.single.sets[0].targetRpe, 8);
    expect(w.exercises.single.sets[1].targetRpe, isNull);
    final back = PlannedWorkout.fromJson(w.toJson());
    expect(back.phaseKey, 'hyp');
    expect(back.exercises.single.sets[0].targetRpe, 8);
  });

  test('계획: 아직 고르지 않은 선택형 슬롯(exerciseId 없음)은 unchosen 으로 읽는다', () {
    final w = PlannedWorkout.fromJson({
      'planSeq': 1,
      'dayIndex': 0,
      'dayKey': 'A',
      'dayName': 'A',
      'week': 1,
      'cycle': 1,
      'exercises': [
        {'key': 'pull', 'exerciseId': 'e', 'sets': [{'plannedSetKey': 'A.0.0', 'targetReps': 5}]},
        {'key': 'acc', 'accessory': true, 'slot': {'optional': true}, 'sets': [{'plannedSetKey': 'A.1.0', 'targetReps': 10}]},
      ],
    });
    expect(w.exercises.map((e) => e.key), ['pull', 'acc']);
    expect(w.exercises.map((e) => e.unchosen), [false, true]);
  });

  test('ProgramSummary: totalWeeks·phaseCount', () {
    final p = ProgramSummary.fromJson({
      'id': 'a',
      'name': 'n',
      'builtIn': true,
      'dayCount': 4,
      'totalWeeks': 12,
      'phaseCount': 4,
    });
    expect(p.totalWeeks, 12);
    expect(p.phaseCount, 4);
    expect(ProgramSummary.fromJson({'id': 'a', 'name': 'n', 'builtIn': true, 'dayCount': 4}).totalWeeks, isNull);
  });

  test('시작·preview 요청: 기본값은 새 필드를 싣지 않는다', () {
    final s = StartInstance(id: 'i', programId: 'p', startDate: DateTime(2026, 12, 1), tz: 'UTC').toJson();
    for (final k in ['e1rm', 'durationWeeks', 'onEnd']) {
      expect(s.containsKey(k), isFalse, reason: k);
    }
    final r = StartPreviewRequest(startDate: DateTime(2026, 12, 1), tz: 'UTC').toJson();
    for (final k in ['e1rm', 'durationWeeks', 'onEnd']) {
      expect(r.containsKey(k), isFalse, reason: k);
    }
  });

  test('시작·preview 요청: 고른 값이 실린다', () {
    final s = StartInstance(
      id: 'i',
      programId: 'p',
      startDate: DateTime(2026, 12, 1),
      tz: 'UTC',
      e1rm: const {'squat': 140},
      durationWeeks: 12,
      onEnd: const OnEnd(OnEndType.NEXT_PROGRAM, programId: 'next', carryTm: false),
    ).toJson();
    expect(s['e1rm'], {'squat': 140});
    expect(s['durationWeeks'], 12);
    expect(s['onEnd'], {'type': 'NEXT_PROGRAM', 'programId': 'next', 'carryTm': false});
    final r = StartPreviewRequest(
      startDate: DateTime(2026, 12, 1),
      tz: 'UTC',
      durationWeeks: 8,
      onEnd: const OnEnd(OnEndType.FINISH),
    ).toJson();
    expect(r['durationWeeks'], 8);
    expect(r['onEnd'], {'type': 'FINISH'});
    expect(const OnEnd(OnEndType.NEXT_PROGRAM, programId: 'n').toJson(), {'type': 'NEXT_PROGRAM', 'programId': 'n'});
  });

  test('preview 응답 inputs.e1rm, adjust e1rm', () {
    final r = StartPreview.fromJson({
      'workouts': [],
      'inputs': {'tm': {}, 'working': {}, 'e1rm': {'squat': 140}},
    });
    expect(r.inputsE1rm['squat'], 140);
    expect(const InstancePatch(adjustE1rm: {'squat': 150}).toJson(), {
      'adjust': {'e1rm': {'squat': 150}},
    });
  });

  test('WorkoutSet.targetRpe는 서버 동기화 대상이라 toJson에 싣고, 없으면 키를 생략한다', () {
    const s = WorkoutSet(id: 's', position: 0, targetRpe: 8);
    expect(s.toJson()['targetRpe'], 8);
    expect(s.copyWith(reps: () => 5).targetRpe, 8);
    expect(const WorkoutSet(id: 's', position: 0).toJson().containsKey('targetRpe'), isFalse);
  });
}
