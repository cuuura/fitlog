import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/calendar/calendar_plan_providers.dart';
import 'package:fitlog/features/history/history_page.dart';
import 'package:fitlog/features/programs/planned_session_lookup.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fitlog/features/calendar/plan_dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

class _FailingPrograms extends MemoryProgramRepository {
  @override
  Future<List<PlannedWorkout>> plan(String instanceId, {int count = 3}) async {
    planRequests.add((instanceId: instanceId, count: count));
    if (count > 1) throw StateError('offline'); // 계획 캐시(count=1)는 되고 달력용 긴 요청만 실패
    return (plans[instanceId] ?? const []).take(count).toList();
  }
}

PlannedWorkout pw(String inst, int seq, DateTime? date, {String name = 'B-1 하체 무릎 우세', String? weekday, int dayIndex = 0, int week = 1, DateTime? expected}) => PlannedWorkout(
  instanceId: inst,
  planSeq: seq,
  dayIndex: dayIndex,
  weekday: weekday,
  dayKey: 'd',
  dayName: name,
  week: week,
  cycle: 1,
  scheduledDate: date,
  expectedDate: expected,
  exercises: [
    PlannedExercise(
      key: 'a',
      exerciseId: 'ex-squat',
      accessory: false,
      sets: [
        for (var i = 0; i < 3; i++)
          PlannedSet(plannedSetKey: 'd.0.$i', targetReps: 5, isAmrap: false, isWarmup: false),
      ],
    ),
    PlannedExercise(
      key: 'b',
      exerciseId: 'ex-legpress',
      accessory: false,
      sets: [PlannedSet(plannedSetKey: 'd.1.0', targetReps: 10, isAmrap: false, isWarmup: false)],
    ),
  ],
);

Instance inst(String id, SkipPolicy p, {int seq = 0}) => Instance(
  id: id,
  programId: 'p',
  name: '프로그램 $id',
  status: InstanceStatus.ACTIVE,
  skipPolicy: p,
  startDate: DateTime(2026, 11, 1),
  state: InstanceState(seq: seq),
);

final today = DateTime(2026, 11, 26);

Future<Harness> open(
  WidgetTester tester, {
  required Map<String, Instance> instances,
  required Map<String, List<PlannedWorkout>> plans,
  MemoryProgramRepository? repo,
  bool expand = false,
  Size? size,
  double textScale = 1.0,
}) async {
  final h = Harness(start: DateTime(2026, 11, 26, 9).toUtc());
  final programs = repo ?? h.programs;
  programs.instances.addAll(instances);
  programs.plans.addAll(plans);
  final cache = repo == null ? h.planCache : MemoryPlanCache(repo);
  await cache.refresh();
  programs.planRequests.clear();
  tester.view.physicalSize = size ?? const Size(800, 1800);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final router = GoRouter(
    initialLocation: Routes.history,
    routes: [
      GoRoute(path: Routes.history, builder: (_, _) => const HistoryPage()),
      GoRoute(
        path: '/instances/:id/plan/:planSeq',
        builder: (_, s) => Scaffold(body: Text('plan-page ${s.pathParameters['id']} ${s.pathParameters['planSeq']}')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: h.overrides,
      child: ProviderScope(
        overrides: [
          if (repo != null) programRepositoryProvider.overrideWithValue(repo),
          if (repo != null) planCacheProvider.overrideWithValue(cache),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  if (expand) {
    await tester.tap(find.byKey(const Key('history-cal-expand')));
  }
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  return h;
}

Map<String, List<PlannedWorkout>> fixedPlans() => {
  'a': [
    pw('a', 1, DateTime(2026, 11, 26)),
    pw('a', 2, DateTime(2026, 11, 28)),
    pw('a', 3, DateTime(2026, 11, 30)),
    pw('a', 4, DateTime(2026, 12, 2)),
    pw('a', 5, DateTime(2026, 12, 5)),
    pw('a', 6, DateTime(2026, 12, 20)), // 이 달 달력 밖
  ],
};

void main() {
  testWidgets('month grid marks every dated program session in range', (tester) async {
    final h = await open(
      tester,
      instances: {'a': inst('a', SkipPolicy.FIXED_DATE)},
      plans: fixedPlans(),
      expand: true,
    );
    expect(find.byKey(const Key('month-calendar')), findsOneWidget);
    for (final k in ['2026-11-26', '2026-11-28', '2026-11-30', '2026-12-02', '2026-12-05']) {
      expect(find.byKey(Key('cal-sched-$k')), findsOneWidget, reason: k);
    }
    expect(find.byKey(const Key('cal-sched-2026-11-27')), findsNothing);
    expect(find.byKey(const Key('cal-sched-2026-12-20')), findsNothing);
    // 월 달력 한 번에 인스턴스당 계획 요청 1번.
    expect(h.programs.planRequests.where((r) => r.instanceId == 'a').length, 1);
  });

  testWidgets('week strip marks later dated sessions too, not only the next one', (tester) async {
    await open(tester, instances: {'a': inst('a', SkipPolicy.FIXED_DATE)}, plans: fixedPlans());
    // 이번 주 월~일: 11/23~11/29. 다음 회차는 오늘(11/26), 11/28은 그 다음 회차.
    expect(find.byKey(const Key('week-planned-2026-11-26')), findsOneWidget);
    expect(find.byKey(const Key('week-planned-2026-11-28')), findsOneWidget);
    expect(find.byKey(const Key('week-planned-2026-11-27')), findsNothing);
  });

  testWidgets('worked and planned today: worked dot kept, label mentions both', (tester) async {
    final sem = tester.ensureSemantics();
    final h = Harness(start: DateTime(2026, 11, 26, 9).toUtc());
    h.now = DateTime(2026, 11, 26, 8).toUtc();
    final s = await h.sessions.startSession(tz: 'Asia/Seoul');
    await h.sessions.endSession(s.id);
    h.now = DateTime(2026, 11, 26, 9).toUtc();
    h.programs.instances['a'] = inst('a', SkipPolicy.FIXED_DATE);
    h.programs.plans['a'] = fixedPlans()['a']!;
    await h.planCache.refresh();
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: Routes.history,
      routes: [GoRoute(path: Routes.history, builder: (_, _) => const HistoryPage())],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byKey(const Key('week-dot-2026-11-26')), findsOneWidget);
    expect(find.byKey(const Key('week-planned-2026-11-26')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'11/26 운동함.*예정')), findsOneWidget);
    sem.dispose();
  });

  testWidgets('selecting a day shows plan tile and tapping opens the planned session', (tester) async {
    await open(tester, instances: {'a': inst('a', SkipPolicy.FIXED_DATE)}, plans: fixedPlans(), expand: true);
    await tester.tap(find.byKey(const Key('cal-day-2026-11-28')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final tile = find.byKey(const Key('day-plan-a-2'));
    expect(tile, findsOneWidget);
    expect(find.text('프로그램 a'), findsOneWidget);
    expect(find.text('B-1 하체 무릎 우세 · 종목 2개 · 4세트'), findsOneWidget);
    expect(find.byKey(const Key('day-plan-a-3')), findsNothing);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('plan-page a 2'), findsOneWidget);
  });

  testWidgets('SHIFT instance with weekdays shows estimated sessions on those weekdays', (tester) async {
    const wds = ['MON', 'TUE', 'THU', 'FRI'];
    await open(
      tester,
      instances: {'s': inst('s', SkipPolicy.SHIFT)},
      plans: {
        // 오늘은 2026-11-26(목). 다음 회차가 목요일 날(dayIndex 2)부터: 목·금·월·화·목·금
        's': [for (var i = 1; i <= 6; i++) pw('s', i, null, weekday: wds[(i + 1) % 4], dayIndex: (i + 1) % 4)],
      },
      expand: true,
    );
    for (final d in ['2026-11-26', '2026-11-27', '2026-11-30', '2026-12-01', '2026-12-03', '2026-12-04']) {
      expect(find.byKey(Key('cal-sched-$d')), findsOneWidget, reason: d);
    }
    for (final d in ['2026-11-28', '2026-11-29', '2026-12-02']) {
      expect(find.byKey(Key('cal-sched-$d')), findsNothing, reason: d);
    }
    await tester.tap(find.byKey(const Key('cal-day-2026-11-27')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final tile = find.byKey(const Key('day-plan-s-2'));
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.textContaining('예상')), findsOneWidget);
  });

  test('datedPlan: 서버 날짜는 그대로, 밀기는 요일을 따르고, 요일이 없으면 간격으로 어림한다', () {
    final t = DateTime(2026, 11, 26); // 목
    final i = inst('s', SkipPolicy.SHIFT);
    // 요일 있음: 금 → 월 → 금(다음 주)
    final a = datedPlan(i, [pw('s', 1, null, weekday: 'FRI'), pw('s', 2, null, weekday: 'MON', dayIndex: 1), pw('s', 3, null, weekday: 'FRI')], t);
    expect([for (final e in a) e.date], [DateTime(2026, 11, 27), DateTime(2026, 11, 30), DateTime(2026, 12, 4)]);
    expect(a.every((e) => e.estimated), isTrue);
    // 서버 날짜(옮긴 날짜 등)는 추정이 아니고, 그 뒤 회차는 그 날짜 다음부터 찾는다
    final b = datedPlan(i, [pw('s', 1, DateTime(2026, 12, 2)), pw('s', 2, null, weekday: 'MON', dayIndex: 1)], t);
    expect(b[0].estimated, isFalse);
    expect(b[1].date, DateTime(2026, 12, 7));
    // 요일 없음, 주당 횟수를 모름: 주 3회로 보고 2일 간격, 오늘부터
    final c = datedPlan(i, [pw('s', 1, null), pw('s', 2, null, dayIndex: 1), pw('s', 3, null)], t);
    expect([for (final e in c) e.date], [DateTime(2026, 11, 26), DateTime(2026, 11, 28), DateTime(2026, 11, 30)]);
    // 요일 없음, 주 4회(단계마다 날 키가 달라 날이 8개여도): 매일이 아니라 7일에 4번
    final d = datedPlan(i, [for (var n = 0; n < 8; n++) pw('s', n + 1, null, dayIndex: n, week: n ~/ 4 + 1)], t);
    expect(sessionsPerWeek(i, [for (final e in d) e.plan]), 4);
    expect([for (final e in d) e.date.difference(t).inDays], [0, 1, 3, 5, 7, 8, 10, 12]);
  });

  test('datedPlan: 서버 expectedDate를 쓰고(지난 날은 오늘로), 없으면 기존 어림으로 돌아간다', () {
    final t = DateTime(2026, 11, 26);
    final i = inst('s', SkipPolicy.SHIFT);
    final a = datedPlan(i, [
      pw('s', 1, DateTime(2026, 11, 26), expected: DateTime(2026, 11, 26)),
      pw('s', 2, null, dayIndex: 1, expected: DateTime(2026, 11, 29)),
      pw('s', 3, null, dayIndex: 2, expected: DateTime(2026, 11, 20)), // 지난 날 → 오늘
    ], t);
    expect([for (final e in a) e.date], [DateTime(2026, 11, 26), DateTime(2026, 11, 29), DateTime(2026, 11, 26)]);
    expect([for (final e in a) e.estimated], [false, true, true]);
    // expectedDate가 없는 구버전 서버 응답은 기존 어림(주 3회 2일 간격)
    final b = datedPlan(i, [pw('s', 1, null), pw('s', 2, null, dayIndex: 1), pw('s', 3, null)], t);
    expect([for (final e in b) e.date], [DateTime(2026, 11, 26), DateTime(2026, 11, 28), DateTime(2026, 11, 30)]);
  });

  testWidgets('plan load failure leaves the calendar working', (tester) async {
    final repo = _FailingPrograms();
    await open(
      tester,
      instances: {'a': inst('a', SkipPolicy.FIXED_DATE)},
      plans: fixedPlans(),
      repo: repo,
      expand: true,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('month-calendar')), findsOneWidget);
    expect(find.byKey(const Key('cal-day-2026-11-28')), findsOneWidget);
    expect(find.byKey(const Key('cal-sched-2026-11-28')), findsNothing);
    await tester.tap(find.byKey(const Key('cal-day-2026-11-28')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('cal-empty')), findsOneWidget);
  });

  testWidgets('no overflow at 360x780 with 1.3x text (month and day tile)', (tester) async {
    await open(
      tester,
      instances: {'a': inst('a', SkipPolicy.FIXED_DATE)},
      plans: {
        'a': [pw('a', 1, DateTime(2026, 11, 28), name: 'B-1 하체 무릎 우세 아주 긴 이름의 하루 이름 입니다')],
      },
      expand: true,
      size: const Size(360, 780),
      textScale: 1.3,
    );
    await tester.tap(find.byKey(const Key('cal-day-2026-11-28')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('day-plan-a-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('calendarPlanCount buckets and bounds', () {
    expect(calendarPlanCount(inst('a', SkipPolicy.FIXED_DATE), 10), 42);
    expect(calendarPlanCount(inst('a', SkipPolicy.FIXED_DATE), 41), 42);
    expect(calendarPlanCount(inst('a', SkipPolicy.FIXED_DATE), 60), 84);
    expect(calendarPlanCount(inst('a', SkipPolicy.FIXED_DATE), 500), 84);
  });

  test('planned session lookup finds sessions beyond the first five', () async {
    final h = Harness();
    h.programs.programs['p'] = const Program(id: 'p', name: 'P', builtIn: false, dayCount: 1, definition: {'days': []});
    h.programs.instances['a'] = inst('a', SkipPolicy.FIXED_DATE);
    h.programs.plans['a'] = [for (var i = 1; i <= 12; i++) pw('a', i, DateTime(2026, 12, i))];
    final c = ProviderContainer(overrides: h.overrides);
    addTearDown(c.dispose);
    final near = await c.read(plannedSessionViewProvider((id: 'a', seq: 3)).future);
    expect(near.plan.any((w) => w.planSeq == 3), isTrue);
    final far = await c.read(plannedSessionViewProvider((id: 'a', seq: 9)).future);
    expect(far.plan.single.planSeq, 9);
    expect(far.exerciseNames.containsKey('ex-squat'), isTrue);
    final none = await c.read(plannedSessionViewProvider((id: 'a', seq: 99)).future);
    expect(none.plan.any((w) => w.planSeq == 99), isFalse);
  });
}
