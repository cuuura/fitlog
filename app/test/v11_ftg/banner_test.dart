// v1.1 FTG-1~3 앱 흐름: 컨디션 시트 on/off, 피로도 배너, 낮추기·그대로, 오프라인.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

PlannedWorkout _plan(int seq, double kg) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: seq,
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
          PlannedSet(plannedSetKey: 'A.0.$i', targetReps: 5, targetWeightKg: kg, isAmrap: false, isWarmup: false),
      ],
    ),
  ],
);

Future<Harness> _setup({bool readiness = true}) async {
  final h = Harness(settings: Settings(readinessCheckEnabled: readiness));
  h.programs.instances['i1'] = Instance(
    id: 'i1',
    programId: 'p1',
    name: 'GZCLP',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 1),
    state: const InstanceState(week: 1, cycle: 1, seq: 1),
  );
  h.programs.plans['i1'] = [_plan(2, 100), _plan(3, 100)];
  h.programs.fatigueResults['i1'] = const FatigueResult(
    score: 55,
    level: 'HIGH',
    recommendDeload: true,
    deloadPercent: 0.1,
    reasons: [FatigueReason(code: 'VOLUME_SPIKE', text: '최근 7일 볼륨이 평소보다 42% 많아요')],
  );
  h.programs.deloadReply = _plan(2, 90);
  await h.planCache.refresh();
  return h;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _startAndPick(WidgetTester t) async {
  await t.tap(find.byKey(const Key('plan-start-i1')));
  await _settle(t);
  await t.tap(find.byKey(const Key('readiness-sleep-4')));
  await t.tap(find.byKey(const Key('readiness-energy-3')));
  await t.tap(find.byKey(const Key('readiness-soreness-2')));
  await t.pump();
  await t.tap(find.byKey(const Key('preview-start')));
  await _settle(t);
}

Future<List<WorkoutSet>> _sets(Harness h) async =>
    [for (final e in (await h.sessions.watchActiveSession().first)!.exercises) ...e.sets];

void main() {
  testWidgets('설정이 꺼져 있으면 미리보기에 컨디션 칸이 없고 피로도 호출도 없다', (t) async {
    final h = await _setup(readiness: false);
    await h.pump(t);
    await t.tap(find.byKey(const Key('plan-start-i1')));
    await _settle(t);
    expect(find.byKey(const Key('readiness-sleep-4')), findsNothing);
    await t.tap(find.byKey(const Key('preview-start')));
    await _settle(t);
    expect(find.byKey(const Key('deload-banner')), findsNothing);
    expect(h.programs.fatigueCalls, isEmpty);
    expect((await h.sessions.watchActiveSession().first)!.readiness, isNull);
  });

  testWidgets('켜면 시트(수면·컨디션·근육통, 5=없음 표시) -> 값이 세션에 저장되고 피로도 쿼리로 간다', (t) async {
    final h = await _setup();
    await h.pump(t);
    await t.tap(find.byKey(const Key('plan-start-i1')));
    await _settle(t);
    expect(find.text('수면'), findsOneWidget);
    expect(find.text('컨디션'), findsOneWidget);
    expect(find.text('근육통'), findsOneWidget);
    expect(find.text('5 없음'), findsOneWidget);
    expect(find.text('5 좋음'), findsNWidgets(2));
    expect(find.byKey(const Key('preview-start')), findsOneWidget); // 컨디션은 미리보기 시트 안에 붙는다
    await t.tap(find.byKey(const Key('readiness-sleep-4')));
    await t.tap(find.byKey(const Key('readiness-energy-3')));
    await t.tap(find.byKey(const Key('readiness-soreness-2')));
    await t.pump();
    await t.tap(find.byKey(const Key('preview-start')));
    await _settle(t);
    final s = (await h.sessions.watchActiveSession().first)!;
    expect(s.readiness, const Readiness(sleep: 4, energy: 3, soreness: 2));
    final c = h.programs.fatigueCalls.single;
    expect((c.instanceId, c.sleep, c.energy, c.soreness), ('i1', 4, 3, 2));
    expect(find.byKey(const Key('deload-banner')), findsOneWidget);
    expect(find.text('피로가 쌓였어요 · 오늘 무게 10% 낮추기'), findsOneWidget);
  });

  testWidgets('건너뛰기: 컨디션 없이 시작하고 피로도는 쿼리 없이 부른다', (t) async {
    final h = await _setup();
    await h.pump(t);
    await t.tap(find.byKey(const Key('plan-start-i1')));
    await _settle(t);
    await t.tap(find.byKey(const Key('preview-start')));
    await _settle(t);
    expect((await h.sessions.watchActiveSession().first)!.readiness, isNull);
    final c = h.programs.fatigueCalls.single;
    expect((c.sleep, c.energy, c.soreness), (null, null, null));
  });

  testWidgets('이유 펼쳐 보기', (t) async {
    final h = await _setup();
    await h.pump(t);
    await _startAndPick(t);
    expect(find.textContaining('42%'), findsNothing);
    await t.tap(find.byKey(const Key('deload-reasons-toggle')));
    await t.pump();
    expect(find.text('• 최근 7일 볼륨이 평소보다 42% 많아요'), findsOneWidget);
  });

  testWidgets('낮추기: POST accept:true -> 아직 안 한 세트 목표·입력 무게가 바뀌고 배너가 사라진다', (t) async {
    final h = await _setup();
    await h.pump(t);
    await _startAndPick(t);
    // 첫 세트는 이미 끝낸 것으로 둔다(바뀌면 안 됨).
    final before = await _sets(h);
    expect(before.map((e) => e.targetWeightKg), [100, 100, 100]);
    await h.sessions.updateSet(before.first.copyWith(completedAt: () => DateTime.utc(2026, 11, 26, 9, 5)));

    await t.tap(find.byKey(const Key('deload-accept')));
    await _settle(t);
    final call = h.programs.deloadCalls.single;
    expect((call.instanceId, call.planSeq, call.accept), ('i1', 2, true));
    final after = await _sets(h);
    expect(after.map((e) => e.targetWeightKg), [100, 90, 90]);
    expect(after.map((e) => e.weightKg), [100, 90, 90]);
    expect(find.byKey(const Key('deload-banner')), findsNothing);
  });

  testWidgets('그대로: POST accept:false, 무게는 그대로, 배너가 사라진다', (t) async {
    final h = await _setup();
    await h.pump(t);
    await _startAndPick(t);
    await t.tap(find.byKey(const Key('deload-keep')));
    await _settle(t);
    final call = h.programs.deloadCalls.single;
    expect((call.planSeq, call.accept), (2, false));
    expect((await _sets(h)).map((e) => e.targetWeightKg), [100, 100, 100]);
    expect(find.byKey(const Key('deload-banner')), findsNothing);
  });

  testWidgets('오프라인(피로도 호출 실패)이면 배너 없이 운동이 시작된다', (t) async {
    final h = await _setup();
    h.programs.fatigueFailure = Exception('offline');
    await h.pump(t);
    await _startAndPick(t);
    expect(h.programs.fatigueCalls, hasLength(1));
    expect(find.byKey(const Key('deload-banner')), findsNothing);
    expect(await h.sessions.watchActiveSession().first, isNotNull);
  });

  testWidgets('억제됨·추천 아님이면 배너가 없다', (t) async {
    final h = await _setup();
    h.programs.fatigueResults['i1'] = const FatigueResult(recommendDeload: true, suppressed: true);
    await h.pump(t);
    await _startAndPick(t);
    expect(find.byKey(const Key('deload-banner')), findsNothing);
  });

  testWidgets('결정 호출이 실패하면 배너가 남고 안내가 뜬다', (t) async {
    final h = await _setup();
    await h.pump(t);
    await _startAndPick(t);
    h.programs.deloadFailure = Exception('offline');
    await t.tap(find.byKey(const Key('deload-accept')));
    await _settle(t);
    expect(find.byKey(const Key('deload-banner')), findsOneWidget);
    expect(find.text('적용하지 못했어요. 인터넷 연결을 확인해 주세요'), findsOneWidget);
  });
}
