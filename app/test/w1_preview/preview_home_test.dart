// W1 E 시작 전 미리보기 시트(프로그램·예정 운동)와 F 홈 근육 회복 카드.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

final _bench = Exercise(
  id: 'ex-bench',
  nameKo: '벤치 프레스',
  nameEn: 'Bench Press',
  type: ExerciseType.BARBELL,
  primaryMuscle: Muscle.CHEST,
  secondaryMuscles: const [Muscle.TRICEPS, Muscle.SHOULDERS],
  builtIn: true,
  updatedAt: DateTime.utc(2026),
);

PlannedWorkout _plan(int seq) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: seq,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 3,
  cycle: 1,
  confirmed: true,
  exercises: [
    PlannedExercise(
      key: 'bench',
      exerciseId: _bench.id,
      accessory: false,
      sets: [
        for (var i = 0; i < 4; i++)
          PlannedSet(
            plannedSetKey: 'A.0.$i',
            targetReps: 5,
            targetWeightKg: 100,
            isAmrap: false,
            isWarmup: false,
            restSec: 60,
          ),
      ],
    ),
    PlannedExercise(
      key: 'squat',
      exerciseId: squat.id,
      accessory: false,
      sets: [
        // 워밍업은 막대에서 빠지고 시간에는 들어간다
        const PlannedSet(plannedSetKey: 'A.1.0', targetReps: 5, targetWeightKg: 40, isAmrap: false, isWarmup: true, restSec: 20),
        for (var i = 1; i < 3; i++)
          PlannedSet(plannedSetKey: 'A.1.$i', targetReps: 5, targetWeightKg: 120, isAmrap: false, isWarmup: false),
      ],
    ),
  ],
);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<Harness> _setup({bool readiness = false}) async {
  final h = Harness(settings: Settings(readinessCheckEnabled: readiness), seed: [squat, dbPress, pullUp, legPress, _bench]);
  h.programs.instances['i1'] = Instance(
    id: 'i1',
    programId: 'p1',
    name: 'nSuns',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 1),
    state: const InstanceState(week: 3, cycle: 1, seq: 1),
  );
  h.programs.plans['i1'] = [_plan(2), _plan(3)];
  h.programs.fatigueResults['i1'] = const FatigueResult();
  await h.planCache.refresh();
  return h;
}

void main() {
  group('E 시작 전 미리보기', () {
    testWidgets('프로그램: 제목·종목 수·예상 분·부위별 막대·종목 줄이 보이고, 시작하면 세션이 만들어진다', (t) async {
      final h = await _setup();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);

      expect(find.byKey(const Key('start-preview')), findsOneWidget);
      expect(find.byKey(const Key('preview-title')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('start-preview')), matching: find.text('nSuns')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('start-preview')), matching: find.text('3주차 · 데이 A · 오늘 예정')), findsOneWidget);
      // 세트 7개: 벤치 4×(40+60) + 스쿼트 워밍업 (40+20) + 2×(40+기본 휴식 120) = 400+60+320 = 780초 = 13분
      expect(find.text('2종목 · 약 13분'), findsOneWidget);
      // 부위별(워밍업 제외): 가슴 4, 대퇴사두 2, 삼두·어깨 2(보조 0.5×4)
      expect(find.byKey(const Key('preview-bar-CHEST')), findsOneWidget);
      expect(find.byKey(const Key('preview-bar-QUADS')), findsOneWidget);
      expect(find.byKey(const Key('preview-bar-TRICEPS')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('preview-bar-CHEST')), matching: find.text('4')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('preview-bar-TRICEPS')), matching: find.text('2')), findsOneWidget);
      expect(find.byKey(const Key('preview-exercise-0')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('preview-exercise-0')), matching: find.text('4세트 · 100 kg')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('preview-exercise-1')), matching: find.text('2세트 · 120 kg')), findsOneWidget);
      // 이 시점엔 아직 세션이 없다
      expect(await h.sessions.watchActiveSession().first, isNull);

      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final s = (await h.sessions.watchActiveSession().first)!;
      expect(s.programInstanceId, 'i1');
      expect(s.readiness, isNull);
    });

    testWidgets('시트를 그냥 닫으면 시작하지 않는다', (t) async {
      final h = await _setup();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tapAt(const Offset(10, 10));
      await _settle(t);
      expect(find.byKey(const Key('start-preview')), findsNothing);
      expect(await h.sessions.watchActiveSession().first, isNull);
    });

    testWidgets('설정이 꺼져 있으면 컨디션 칸이 없다', (t) async {
      final off = await _setup();
      await off.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      expect(find.byKey(const Key('readiness-sleep-3')), findsNothing);
      expect(find.text('오늘 컨디션 · 선택'), findsNothing);
    });

    testWidgets('켜면 시트 아래 선택 입력으로 붙고, 비워도 시작된다', (t) async {
      final on = await _setup(readiness: true);
      await on.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      expect(find.text('오늘 컨디션 · 선택'), findsOneWidget);
      expect(find.byKey(const Key('readiness-sleep-3')), findsOneWidget);
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      expect((await on.sessions.watchActiveSession().first)!.readiness, isNull);
    });

    testWidgets('컨디션 입력은 전과 같이 세션에 저장되고 피로도 쿼리로 간다', (t) async {
      final h = await _setup(readiness: true);
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.ensureVisible(find.byKey(const Key('readiness-sleep-4')));
      await t.tap(find.byKey(const Key('readiness-sleep-4')));
      await t.tap(find.byKey(const Key('readiness-energy-3')));
      await t.tap(find.byKey(const Key('readiness-soreness-2')));
      await t.pump();
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      expect((await h.sessions.watchActiveSession().first)!.readiness, const Readiness(sleep: 4, energy: 3, soreness: 2));
      final c = h.programs.fatigueCalls.single;
      expect((c.instanceId, c.sleep, c.energy, c.soreness), ('i1', 4, 3, 2));
    });

    testWidgets('수정을 누르면 시작하지 않고 회차 관리 화면으로 간다', (t) async {
      final h = await _setup();
      await h.pump(t);
      await t.tap(find.byKey(const Key('plan-start-i1')));
      await _settle(t);
      await t.tap(find.byKey(const Key('preview-edit')));
      await _settle(t);
      expect(find.byKey(const Key('start-preview')), findsNothing);
      expect(await h.sessions.watchActiveSession().first, isNull);
    });

    testWidgets('예정 운동 시작도 미리보기를 거치고, 컨디션이 세션에 저장된다', (t) async {
      final h = Harness(settings: const Settings(readinessCheckEnabled: true));
      await h.scheduled.upsert(
        ScheduledWorkout(
          id: 'sw1',
          plannedDate: '2026-11-26',
          title: '하체 데이',
          items: [
            ScheduledItem(
              exerciseId: squat.id,
              restSec: 180,
              sets: const [ScheduledSet(targetWeightKg: 80, targetReps: 10), ScheduledSet(targetWeightKg: 80, targetReps: 10)],
            ),
            ScheduledItem(exerciseId: dbPress.id, sets: const [ScheduledSet(targetWeightKg: 20, targetReps: 10)]),
          ],
        ),
      );
      await h.pump(t);
      await _settle(t);
      await t.tap(find.byKey(const Key('sched-start-sw1')));
      await _settle(t);
      expect(find.text('하체 데이'), findsWidgets);
      // 2×(40+180) + (40+120) = 600초 = 10분
      expect(find.text('2종목 · 약 10분'), findsOneWidget);
      expect(find.byKey(const Key('preview-bar-QUADS')), findsOneWidget);
      expect(await h.sessions.watchActiveSession().first, isNull);
      await t.tap(find.byKey(const Key('readiness-energy-5')));
      await t.pump();
      await t.tap(find.byKey(const Key('preview-start')));
      await _settle(t);
      final s = (await h.sessions.watchActiveSession().first)!;
      expect(s.scheduledWorkoutId, 'sw1');
      expect(s.readiness, const Readiness(energy: 5));
    });
  });

  group('F 홈 근육 회복 카드', () {
    Future<void> logSquat(Harness h, DateTime at, {Readiness? readiness, int sets = 4}) async {
      h.now = at;
      final s = await h.sessions.startSession(tz: 'Asia/Seoul', readiness: readiness);
      final se = await h.sessions.addExercise(s.id, squat.id);
      for (var i = 0; i < sets; i++) {
        await h.sessions.addSet(
          se.id,
          WorkoutSet(id: 'ws-${at.millisecondsSinceEpoch}-$i', position: i, weightKg: 100, reps: 5, completedAt: at),
        );
      }
      await h.sessions.endSession(s.id);
    }

    testWidgets('기록이 없으면 카드가 숨겨진다', (t) async {
      final h = Harness();
      await h.pump(t);
      await _settle(t);
      expect(find.byKey(const Key('home-recovery-card')), findsNothing);
    });

    testWidgets('어제 하체 4세트: 대퇴사두는 내일, 둔근 없음, 추정 표기와 최근 컨디션 한 줄', (t) async {
      final h = Harness();
      final noon = DateTime.utc(2026, 11, 26, 9);
      await logSquat(h, noon.subtract(const Duration(hours: 24)), readiness: const Readiness(sleep: 4, energy: 3, soreness: 2));
      h.now = noon;
      await h.pump(t);
      await _settle(t);
      expect(find.byKey(const Key('home-recovery-card')), findsOneWidget);
      expect(find.text('근육 회복'), findsOneWidget);
      expect(find.text('최근 기록 기준 추정'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('recovery-row-tomorrow')), matching: find.text('대퇴사두')), findsOneWidget);
      expect(find.byKey(const Key('recovery-row-recovered')), findsNothing);
      expect(find.byKey(const Key('recovery-row-dayAfter')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('recovery-condition'))).data, '최근 컨디션 · 수면 4/5 · 컨디션 3/5 · 근육통 2/5 · 어제 입력');
    });

    testWidgets('시계가 하루 더 가면 같은 기록이 회복됨으로 보인다', (t) async {
      final h = Harness();
      final at = DateTime.utc(2026, 11, 24, 9);
      await logSquat(h, at);
      h.now = at.add(const Duration(hours: 60));
      await h.pump(t);
      await _settle(t);
      expect(find.descendant(of: find.byKey(const Key('recovery-row-recovered')), matching: find.text('대퇴사두')), findsOneWidget);
      expect(find.byKey(const Key('recovery-condition')), findsNothing);
    });
  });
}
