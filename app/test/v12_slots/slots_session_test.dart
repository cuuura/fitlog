// v1.2 3차: 홈 카드 슬롯 고르기(swap), 시작 흐름, 409 안내, 총 반복·시간 세트·사다리 운동 화면과 요약.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b2/harness.dart';

PlannedSet _set(String key, {int reps = 5, int? dur, int? durMax, TotalReps? total, double? kg}) => PlannedSet(
  plannedSetKey: key,
  targetReps: reps,
  targetWeightKg: kg,
  isAmrap: false,
  isWarmup: false,
  targetDurationSec: dur,
  targetDurationMaxSec: durMax,
  totalReps: total,
);

PlannedWorkout _plan({required List<PlannedExercise> exercises, int seq = 1}) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: seq,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 1,
  cycle: 1,
  confirmed: true,
  exercises: exercises,
);

Instance _inst() => Instance(
  id: 'i1',
  programId: 'p1',
  name: '슬롯 프로그램',
  status: InstanceStatus.ACTIVE,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 11, 1),
  state: const InstanceState(week: 1, cycle: 1, seq: 0),
);

const _slot = PlannedSlot(label: '당기기', muscles: ['LATS'], type: ['BODYWEIGHT']);

PlannedExercise _squat() => PlannedExercise(
  key: 'squat',
  exerciseId: squat.id,
  accessory: false,
  sets: [_set('A.0.0', kg: 100)],
);

PlannedExercise _unchosen() =>
    PlannedExercise(key: 'pull1', accessory: true, slot: _slot, sets: [_set('A.1.0', reps: 8)]);

Future<Session> _active(Harness h) => h.sessions.watchActiveSession().first.then((s) => s!);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// 운동 끝내기 → 확인 → 요약 화면(다음 회차 계획을 읽을 시간까지 기다린다).
Future<void> _endSession(WidgetTester t) async {
  await t.tap(find.byKey(const Key('end-session')));
  await _settle(t);
  await t.tap(find.byKey(const Key('end-confirm')));
  for (var i = 0; i < 4; i++) {
    await _settle(t);
  }
}

Future<Harness> _home(WidgetTester t, PlannedWorkout plan) async {
  final h = Harness();
  h.programs.instances['i1'] = _inst();
  h.programs.plans['i1'] = [plan];
  await h.planCache.refresh();
  await h.pump(t);
  return h;
}

void main() {
  group('안 고른 슬롯(exerciseId 생략)', () {
    testWidgets('홈 카드가 깨지지 않고 슬롯 라벨과 \'종목 고르기\' 칩을 보인다', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      expect(find.byKey(const Key('plan-card-i1')), findsOneWidget);
      expect(find.byKey(const Key('plan-choose-i1-pull1')), findsOneWidget);
      expect(find.textContaining('당기기'), findsWidgets);
      expect(h.programs.swapCalls, isEmpty);
    });

    testWidgets('고르기 → 후보(최근 먼저·최근 표시) → 고르면 swap(liftKey, exerciseId) 호출', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      h.programs.slotCandidateLists['pull1'] = const [
        SlotCandidate(exerciseId: 'ex-pullup', nameKo: '풀업', recent: true),
        SlotCandidate(exerciseId: 'ex-row', nameKo: '바벨 로우'),
      ];
      await t.tap(find.byKey(const Key('plan-choose-i1-pull1')));
      await _settle(t);
      expect(h.programs.slotCandidateCalls.single.liftKey, 'pull1');
      expect(find.byKey(const ValueKey('slot-recent-ex-pullup')), findsOneWidget);
      expect(find.byKey(const ValueKey('slot-recent-ex-row')), findsNothing);
      // 시작 흐름이 아니므로 '건너뛰기'는 없다
      expect(find.byKey(const ValueKey('slot-skip')), findsNothing);
      await t.tap(find.byKey(const ValueKey('slot-cand-ex-pullup')));
      await _settle(t);
      expect(h.programs.swapCalls.single, (instanceId: 'i1', liftKey: 'pull1', exerciseId: 'ex-pullup'));
    });

    testWidgets('진행 중 세션이 있어 서버가 409면 안내 문구를 보인다', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      h.programs.slotCandidateLists['pull1'] = const [SlotCandidate(exerciseId: 'ex-pullup', nameKo: '풀업')];
      h.programs.swapError = const ApiException(statusCode: 409, code: 'CONFLICT', message: 'in progress');
      await t.tap(find.byKey(const Key('plan-choose-i1-pull1')));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('slot-cand-ex-pullup')));
      await _settle(t);
      expect(find.textContaining('진행 중인 운동이 있어'), findsOneWidget);
    });

    testWidgets('운동 시작: 고르지 않으면 건너뛰고 시작 — 그 종목은 세션에서 빠진다', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      h.programs.slotCandidateLists['pull1'] = const [SlotCandidate(exerciseId: 'ex-pullup', nameKo: '풀업')];
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      // 시작 전에 고르기 시트가 먼저 뜬다
      expect(find.byKey(const ValueKey('slot-skip')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('slot-skip')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final s = await _active(h);
      expect(s.exercises.map((e) => e.exerciseId), [squat.id]);
      expect(h.programs.swapCalls, isEmpty);
    });

    testWidgets('운동 시작: 시트를 그냥 닫으면 시작을 취소한다', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      expect(find.byKey(const ValueKey('slot-skip')), findsOneWidget);
      await t.tapAt(const Offset(10, 10)); // 시트 바깥
      await _settle(t);
      expect(await h.sessions.watchActiveSession().first, isNull);
    });

    testWidgets('운동 시작: 시트에서 종목을 고르면 swap 뒤 시작한다', (t) async {
      final h = await _home(t, _plan(exercises: [_squat(), _unchosen()]));
      h.programs.slotCandidateLists['pull1'] = const [SlotCandidate(exerciseId: 'ex-pullup', nameKo: '풀업')];
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const ValueKey('slot-cand-ex-pullup')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      expect(h.programs.swapCalls.single.exerciseId, 'ex-pullup');
      expect(await _active(h), isNotNull);
    });
  });

  group('운동 화면', () {
    testWidgets('총 반복: 남은 반복 N회(목표 50~100) 표시, 세트를 더하면 합이 줄어든다', (t) async {
      final h = await _home(
        t,
        _plan(
          exercises: [
            PlannedExercise(
              key: 'push',
              exerciseId: pullUp.id,
              accessory: false,
              sets: [_set('A.0.0', reps: 50, total: const TotalReps(min: 50, max: 100))],
            ),
          ],
        ),
      );
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final s = await _active(h);
      final se = s.exercises.single;
      // 횟수는 미리 채우지 않는다
      expect(se.sets.single.reps, isNull);
      expect(se.sets.single.totalRepsMin, 50);
      expect(find.text('남은 반복 50회 (목표 50~100)'), findsOneWidget);
      final now = DateTime.utc(2026, 11, 26, 9);
      await h.sessions.updateSet(se.sets.single.copyWith(reps: () => 20, completedAt: () => now));
      await _settle(t);
      expect(find.text('남은 반복 30회 (목표 50~100)'), findsOneWidget);
      // 세트를 마음대로 더하고(계획 밖) 그 횟수도 합에 들어간다
      await t.tap(find.byKey(Key('add-set-${se.id}')));
      await _settle(t);
      final added = (await _active(h)).exercises.single.sets.last;
      await h.sessions.updateSet(added.copyWith(reps: () => 40, completedAt: () => now));
      await _settle(t);
      expect(find.text('남은 반복 -10회'), findsNothing);
      expect(find.text('목표 달성 · 합계 60회 (목표 50~100)'), findsOneWidget);
    });

    testWidgets('시간 세트: 목표 45초, 시작/정지 타이머가 durationSec 를 기록하고 직접 입력도 된다', (t) async {
      final h = await _home(
        t,
        _plan(
          exercises: [
            PlannedExercise(
              key: 'plank',
              exerciseId: pullUp.id,
              accessory: false,
              sets: [_set('A.0.0', reps: 0, dur: 45), _set('A.0.1', reps: 0, dur: 45)],
            ),
          ],
        ),
      );
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final first = (await _active(h)).exercises.single.sets.first;
      expect(first.reps, isNull);
      expect(first.targetDurationSec, 45);
      // 첫 세트는 펼쳐져 있어 접힌 줄(계획 열)은 둘째 세트에서 본다
      final second = (await _active(h)).exercises.single.sets[1];
      expect(t.widget<Text>(find.byKey(Key('plan-${second.id}'))).data, '45초');
      expect(find.text('목표 45초'), findsOneWidget);

      await t.tap(find.byKey(Key('timed-start-${first.id}')));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(Key('timed-stop-${first.id}')), findsOneWidget);
      await t.tap(find.byKey(Key('timed-stop-${first.id}')));
      await _settle(t);
      expect((await _active(h)).exercises.single.sets.first.durationSec, 3);

      // 직접 입력(0:50)
      await t.enterText(find.byKey(Key('duration-${first.id}')), '0:50');
      await _settle(t);
      expect((await _active(h)).exercises.single.sets.first.durationSec, 50);
    });

    testWidgets('시간 세트: 목표 미달로 완료하면 실패 판정(sec 기준), 목표 이상이면 통과', (t) async {
      final h = await _home(
        t,
        _plan(
          exercises: [
            PlannedExercise(
              key: 'plank',
              exerciseId: pullUp.id,
              accessory: false,
              sets: [_set('A.0.0', reps: 0, dur: 45)],
            ),
          ],
        ),
      );
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final first = (await _active(h)).exercises.single.sets.first;
      final now = DateTime.utc(2026, 11, 26, 9);
      await h.sessions.updateSet(first.copyWith(durationSec: () => 30, completedAt: () => now));
      await _settle(t);
      expect(find.byKey(Key('failed-${first.id}')), findsOneWidget);
      await h.sessions.updateSet(first.copyWith(durationSec: () => 45, completedAt: () => now));
      await _settle(t);
      expect(find.byKey(Key('failed-${first.id}')), findsNothing);
    });

    testWidgets('사다리: 종목 이름 옆에 \'2/3단계\', 요약에는 다음 계획 단계가 오르면 \'다음엔 …\' 한 줄', (t) async {
      PlannedExercise push(int idx, String id) => PlannedExercise(
        key: 'push',
        exerciseId: id,
        accessory: false,
        ladder: PlannedLadder(index: idx, count: 3),
        sets: [_set('A.0.0', reps: 8)],
      );
      final h = Harness(seed: [squat, dbPress, pullUp, legPress]);
      h.programs.instances['i1'] = _inst();
      h.programs.plans['i1'] = [_plan(exercises: [push(1, pullUp.id)])];
      await h.planCache.refresh();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final s = await _active(h);
      expect(find.text('풀업 · 2/3단계'), findsOneWidget);
      expect(find.byKey(Key('exercise-title-${s.exercises.single.id}')), findsOneWidget);

      // 세션을 끝내고, 서버가 단계가 오른 다음 계획을 돌려준다고 가정
      h.programs.plans['i1'] = [_plan(seq: 2, exercises: [push(2, dbPress.id)])];
      await _endSession(t);
      expect(find.byKey(const Key('summary-ladder-next-push')), findsOneWidget);
      expect(find.text('다음엔 덤벨 프레스'), findsOneWidget);
    });

    testWidgets('사다리: 앱을 껐다 켜서 메모리가 비어도(기기 저장소에서) 같은 단계와 \'다음엔 …\' 이 보인다', (t) async {
      SharedPreferences.setMockInitialValues({});
      PlannedExercise push(int idx, String id) => PlannedExercise(
        key: 'push',
        exerciseId: id,
        accessory: false,
        ladder: PlannedLadder(index: idx, count: 3),
        sets: [_set('A.0.0', reps: 8)],
      );
      final h = Harness(seed: [squat, dbPress, pullUp, legPress]);
      h.programs.instances['i1'] = _inst();
      h.programs.plans['i1'] = [_plan(exercises: [push(1, pullUp.id)])];
      await h.planCache.refresh();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      await _active(h);
      // 재시작 흉내: 메모리 캐시를 비우고 provider 를 다시 만든다. 화면은 저장소에서 다시 읽는다.
      final session = await _active(h);
      h.container.read(planLaddersProvider).clear();
      h.container.invalidate(sessionLaddersProvider(session.id));
      await _settle(t);
      expect(find.text('풀업 · 2/3단계'), findsOneWidget);

      h.container.read(planLaddersProvider).clear();
      h.container.invalidate(sessionLaddersProvider(session.id));
      h.programs.plans['i1'] = [_plan(seq: 2, exercises: [push(2, dbPress.id)])];
      await _endSession(t);
      expect(find.text('다음엔 덤벨 프레스'), findsOneWidget);
    });

    testWidgets('사다리 단계가 그대로면 \'다음엔\' 한 줄이 없다', (t) async {
      PlannedExercise push(int idx) => PlannedExercise(
        key: 'push',
        exerciseId: pullUp.id,
        accessory: false,
        ladder: PlannedLadder(index: idx, count: 3),
        sets: [_set('A.0.0', reps: 8)],
      );
      final h = Harness();
      h.programs.instances['i1'] = _inst();
      h.programs.plans['i1'] = [_plan(exercises: [push(1)])];
      await h.planCache.refresh();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      await _active(h);
      h.programs.plans['i1'] = [_plan(seq: 2, exercises: [push(1)])];
      await _endSession(t);
      expect(find.byKey(const Key('summary-next')), findsOneWidget);
      expect(find.byKey(const Key('summary-ladder-next-push')), findsNothing);
    });
  });
}
