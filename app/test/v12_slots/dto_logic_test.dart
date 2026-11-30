// v1.2 3차: 슬롯(exerciseId 생략)·시간 세트·총 반복·사다리 DTO 파싱, 요청 직렬화, 판정·표시 순수 함수.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/programs/program_common.dart';
import 'package:fitlog/features/programs/slot_ui.dart';
import 'package:fitlog/features/session/current_set.dart';
import 'package:fitlog/features/session/plan_logic.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_test/flutter_test.dart';

final _plannedJson = <String, Object?>{
  'planSeq': 3,
  'dayIndex': 0,
  'dayKey': 'A',
  'dayName': '풀 데이',
  'week': 1,
  'cycle': 1,
  'confirmed': true,
  'exercises': [
    {
      // exerciseId 생략 = 아직 안 고른 슬롯
      'key': 'pull1',
      'accessory': true,
      'slot': {'label': '당기기', 'muscles': ['BACK', 'LATS'], 'type': ['DUMBBELL', 'MACHINE']},
      'sets': [
        {
          'plannedSetKey': 'A.0.0',
          'targetReps': 50,
          'totalReps': {'min': 50, 'max': 100},
        },
      ],
    },
    {
      'key': 'push',
      'exerciseId': 'ex-pushup',
      'accessory': false,
      'ladder': {'index': 1, 'count': 3},
      'sets': [
        {'plannedSetKey': 'A.1.0', 'targetReps': 0, 'targetDurationSec': 30, 'targetDurationMaxSec': 45},
        {'plannedSetKey': 'A.1.1', 'targetReps': 0, 'targetDurationSec': 45},
      ],
    },
    {
      // 서버가 모르는 필드·enum 은 무시하고 읽는다
      'key': 'row',
      'exerciseId': 'ex-row',
      'accessory': false,
      'slot': {'label': '로우', 'muscles': ['BACK'], 'futureField': 1},
      'sets': [],
      'futureThing': true,
    },
  ],
};

void main() {
  group('PlannedWorkout 파싱', () {
    test('exerciseId 생략(안 고른 슬롯)을 null로 읽고 slot·ladder·시간·총 반복을 읽는다', () {
      final w = PlannedWorkout.fromJson(_plannedJson);
      final slot = w.exercises[0];
      expect(slot.exerciseId, isNull);
      expect(slot.unchosen, isTrue);
      expect(slot.slot!.label, '당기기');
      expect(slot.slot!.muscles, ['BACK', 'LATS']);
      expect(slot.slot!.type, ['DUMBBELL', 'MACHINE']);
      final total = slot.sets.single;
      expect(total.targetReps, 50);
      expect(total.totalReps!.min, 50);
      expect(total.totalReps!.max, 100);

      final push = w.exercises[1];
      expect(push.exerciseId, 'ex-pushup');
      expect(push.unchosen, isFalse);
      expect(push.ladder!.index, 1);
      expect(push.ladder!.count, 3);
      expect(push.sets[0].isTimed, isTrue);
      expect(push.sets[0].targetDurationSec, 30);
      expect(push.sets[0].targetDurationMaxSec, 45);
      expect(push.sets[1].targetDurationMaxSec, isNull);

      // 고른 뒤에도 slot 이 나온다
      expect(w.exercises[2].slot!.label, '로우');
      expect(w.exercises[2].exerciseId, 'ex-row');
    });

    test('toJson 은 exerciseId 를 만들지 않고(null), 다시 읽으면 같다 — 계획 캐시 왕복', () {
      final w = PlannedWorkout.fromJson(_plannedJson);
      final j = w.toJson();
      final ex0 = (j['exercises'] as List).first as Map;
      expect(ex0.containsKey('exerciseId'), isFalse);
      final back = PlannedWorkout.fromJson(j);
      expect(back.exercises.first.exerciseId, isNull);
      expect(back.exercises.first.sets.single.totalReps!.max, 100);
      expect(back.exercises[1].ladder!.count, 3);
      expect(back.exercises[1].sets[0].targetDurationMaxSec, 45);
    });

    test('필드가 없는 평범한 계획은 새 필드가 모두 null', () {
      final w = PlannedWorkout.fromJson({
        'planSeq': 1,
        'dayIndex': 0,
        'dayKey': 'A',
        'dayName': 'A',
        'week': 1,
        'cycle': 1,
        'exercises': [
          {
            'key': 'squat',
            'exerciseId': 'ex-squat',
            'accessory': false,
            'sets': [
              {'plannedSetKey': 'A.0.0', 'targetReps': 5, 'targetWeightKg': 100},
            ],
          },
        ],
      });
      final e = w.exercises.single;
      expect(e.slot, isNull);
      expect(e.ladder, isNull);
      expect(e.sets.single.isTimed, isFalse);
      expect(e.sets.single.totalReps, isNull);
      expect(e.toJson().containsKey('slot'), isFalse);
    });
  });

  group('요청 직렬화', () {
    test('slotChoices: 있을 때만 보내고 비면 키 자체가 없다', () {
      final start = StartInstance(id: 'i', programId: 'p', startDate: DateTime(2026, 11, 30), tz: 'Asia/Seoul');
      expect(start.toJson().containsKey('slotChoices'), isFalse);
      final withChoice = StartInstance(
        id: 'i',
        programId: 'p',
        startDate: DateTime(2026, 11, 30),
        tz: 'Asia/Seoul',
        slotChoices: const {'pull1': 'ex-row'},
      );
      expect(withChoice.toJson()['slotChoices'], {'pull1': 'ex-row'});

      final prev = StartPreviewRequest(startDate: DateTime(2026, 11, 30), tz: 'Asia/Seoul');
      expect(prev.toJson().containsKey('slotChoices'), isFalse);
      final prev2 = StartPreviewRequest(
        startDate: DateTime(2026, 11, 30),
        tz: 'Asia/Seoul',
        slotChoices: const {'pull1': 'ex-row'},
      );
      expect(prev2.toJson()['slotChoices'], {'pull1': 'ex-row'});
    });

    test('후보 응답을 읽는다(모르는 type 도 문자열로)', () {
      final c = SlotCandidate.fromJson({
        'exerciseId': 'e1',
        'nameKo': '덤벨 로우',
        'primaryMuscle': 'BACK',
        'type': 'NEW_TYPE',
        'recent': true,
      });
      expect(c.nameKo, '덤벨 로우');
      expect(c.type, 'NEW_TYPE');
      expect(c.recent, isTrue);
      expect(SlotCandidate.fromJson({'exerciseId': 'e2', 'nameKo': 'x'}).recent, isFalse);
    });
  });

  group('표시·판정', () {
    final l = AppLocalizationsKo();

    test('계획 요약: 시간 세트 3×45초, DOUBLE 30~45초, 총 반복 총 50~100회', () {
      final w = PlannedWorkout.fromJson(_plannedJson);
      expect(summarizePlannedSets([w.exercises[1].sets[1], w.exercises[1].sets[1]], WeightUnit.KG, l), '2×45초');
      expect(plannedSetTarget(w.exercises[1].sets[0], l), '30~45초');
      expect(plannedSetTarget(w.exercises[0].sets.single, l), '총 50~100회');
    });

    test('plannedTitle: 안 고른 슬롯은 라벨, 사다리는 2/3단계', () {
      final w = PlannedWorkout.fromJson(_plannedJson);
      expect(plannedTitle(l, w.exercises[0], null), '당기기');
      expect(plannedTitle(l, w.exercises[1], '푸시업'), '푸시업 · 2/3단계');
      expect(plannedTitle(l, w.exercises[2], '덤벨 로우'), '덤벨 로우');
    });

    test('판정: 시간 세트는 기록 초 ≥ 목표 초', () {
      const s = WorkoutSet(id: 's', position: 0, targetReps: 0, targetDurationSec: 45, durationSec: 44);
      expect(metTarget(s), isFalse);
      expect(metTarget(const WorkoutSet(id: 's', position: 0, targetReps: 0, targetDurationSec: 45, durationSec: 45)), isTrue);
      expect(planCellText(s, WeightUnit.KG, l), '45초');
    });

    test('총 반복: 완료한 본 세트의 합으로 남은 반복을 센다(워밍업·미완료 제외)', () {
      final done = DateTime.utc(2026, 11, 30);
      final se = SessionExercise(
        id: 'se',
        exerciseId: 'e',
        position: 0,
        sets: [
          WorkoutSet(id: 'a', position: 0, targetReps: 50, totalRepsMin: 50, totalRepsMax: 100, reps: 20, completedAt: done),
          WorkoutSet(id: 'b', position: 1, reps: 15, completedAt: done),
          WorkoutSet(id: 'c', position: 2, reps: 99), // 미완료
          WorkoutSet(id: 'd', position: 3, reps: 30, isWarmup: true, completedAt: done),
        ],
      );
      final p = totalRepsProgress(se)!;
      expect(p.sum, 35);
      expect(p.remaining, 15);
      expect(p.targetText, '50~100');
      expect(totalRepsProgress(const SessionExercise(id: 'x', exerciseId: 'e', position: 0, sets: [])), isNull);
    });
  });
}
