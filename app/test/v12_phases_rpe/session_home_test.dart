// v1.2 2차: 운동 화면 'RPE 8' 칩과 RPE 입력 기본 펼침, 홈 카드 진행 표시, 진행 문구.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/programs/program_phase.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

PlannedWorkout _plan({double? rpe}) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: 1,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 1,
  cycle: 1,
  confirmed: true,
  exercises: [
    PlannedExercise(
      key: 'squat',
      exerciseId: squat.id,
      accessory: false,
      sets: [
        for (var i = 0; i < 3; i++)
          PlannedSet(
            plannedSetKey: 'A.0.$i',
            targetReps: 5,
            targetWeightKg: 100,
            isAmrap: false,
            isWarmup: false,
            targetRpe: rpe,
          ),
      ],
    ),
  ],
);

Instance _inst({InstancePhase? phase, int? totalWeeks, int weeksDone = 0}) => Instance(
  id: 'i1',
  programId: 'p1',
  name: '블록 주기화',
  status: InstanceStatus.ACTIVE,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 11, 1),
  state: const InstanceState(week: 2, cycle: 1, seq: 0),
  phase: phase,
  totalWeeks: totalWeeks,
  weeksDone: weeksDone,
);

Future<Session> _active(Harness h) => h.sessions.watchActiveSession().first.then((s) => s!);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _start(Harness h, WidgetTester t, PlannedWorkout plan, {Instance? instance}) async {
  h.programs.instances['i1'] = instance ?? _inst();
  h.programs.plans['i1'] = [plan];
  await h.planCache.refresh();
  await h.pump(t);
  await t.tap(find.byKey(const Key('plan-start-i1')));
  await _settle(t);
    await t.tap(find.byKey(const Key('preview-start')));
    await _settle(t);
}

void main() {
  testWidgets('목표 RPE가 있는 세트: 목표 옆 RPE 8 칩, 설정에서 RPE 입력을 꺼도 입력이 펼쳐진다', (t) async {
    final h = Harness(settings: const Settings(rpeInputEnabled: false));
    await _start(h, t, _plan(rpe: 8));
    final s = await _active(h);
    final first = s.exercises.single.sets.first;
    expect(first.targetRpe, 8);
    expect(find.byKey(Key('target-rpe-${first.id}')), findsOneWidget);
    expect(find.descendant(of: find.byKey(Key('target-rpe-${first.id}')), matching: find.text('RPE 8')), findsOneWidget);
    expect(find.byKey(Key('rpe-${first.id}')), findsOneWidget);
    // 값은 선택: 안 골라도 완료할 수 있고, 고르면 기록 rpe로 들어간다
    await t.tap(find.byKey(Key('rpe-${first.id}-8')));
    await _settle(t);
    expect((await _active(h)).exercises.single.sets.first.rpe, 8);
    // 칩 선택 후에도 목표 RPE는 그대로
    expect((await _active(h)).exercises.single.sets.first.targetRpe, 8);
  });

  testWidgets('RPE 하중이 아닌 세트: 칩이 없고, RPE 입력을 끄면 입력도 없다', (t) async {
    final h = Harness(settings: const Settings(rpeInputEnabled: false));
    await _start(h, t, _plan());
    final first = (await _active(h)).exercises.single.sets.first;
    expect(first.targetRpe, isNull);
    expect(find.byKey(Key('target-rpe-${first.id}')), findsNothing);
    expect(find.byKey(Key('rpe-${first.id}')), findsNothing);
  });

  testWidgets('홈 카드: 전체 주만 있으면 5/12주', (t) async {
    final h = Harness();
    h.programs.instances['i1'] = _inst(totalWeeks: 12, weeksDone: 4);
    h.programs.plans['i1'] = [_plan()];
    await h.planCache.refresh();
    await h.pump(t);
    expect(find.byKey(const Key('plan-progress-i1')), findsOneWidget);
    expect(find.text('5/12주'), findsOneWidget);
  });

  testWidgets('홈 카드: 단계 진행 문구', (t) async {
    final h = Harness();
    h.programs.instances['i1'] = _inst(
      phase: const InstancePhase(index: 0, key: 'hyp', name: '근비대', week: 2, weeks: 4, count: 3),
      totalWeeks: 11,
    );
    h.programs.plans['i1'] = [_plan()];
    await h.planCache.refresh();
    await h.pump(t);
    expect(find.text('근비대 2/4주'), findsOneWidget);
  });

  testWidgets('기간·단계가 없으면 진행 표시가 없다', (t) async {
    final h = Harness();
    h.programs.instances['i1'] = _inst();
    h.programs.plans['i1'] = [_plan()];
    await h.planCache.refresh();
    await h.pump(t);
    expect(find.byKey(const Key('plan-progress-i1')), findsNothing);
  });

  testWidgets('진행 문구: 끝난 인스턴스는 전체 주, 지난 주가 전체보다 많아도 넘지 않는다', (t) async {
    late AppLocalizations l;
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) {
            l = AppLocalizations.of(c);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(instanceProgressText(l, _inst(totalWeeks: 12, weeksDone: 99)), '12/12주');
    expect(instanceProgressText(l, _inst(totalWeeks: 12, weeksDone: 0)), '1/12주');
    expect(instanceProgressText(l, _inst()), isNull);
    final done = Instance(
      id: 'x',
      programId: 'p',
      name: 'n',
      status: InstanceStatus.FINISHED,
      skipPolicy: SkipPolicy.SHIFT,
      startDate: DateTime(2026, 9, 1),
      state: const InstanceState(),
      totalWeeks: 8,
      weeksDone: 8,
    );
    expect(instanceProgressText(l, done), '8/8주');
  });
}
