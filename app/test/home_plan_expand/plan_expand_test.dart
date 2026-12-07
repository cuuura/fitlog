import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/home/home_page.dart';
import 'package:fitlog/features/home/plan_card_detail.dart';
import 'package:fitlog/features/session/session_controller.dart' show planItemsProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

PlannedSet ps(int i, double kg, {bool warmup = false, int? rir, bool heavy = false}) => PlannedSet(
  plannedSetKey: 'A.0.$i',
  targetReps: 5,
  targetWeightKg: kg,
  isAmrap: false,
  isWarmup: warmup,
  targetRir: rir,
  tooHeavy: heavy,
);

PlannedWorkout planOf() => PlannedWorkout(
  instanceId: 'i1',
  planSeq: 2,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 2,
  cycle: 1,
  confirmed: true,
  exercises: [
    PlannedExercise(
      key: 'squat',
      exerciseId: squat.id,
      accessory: false,
      sets: [ps(0, 60, warmup: true), ps(1, 100, rir: 2), ps(2, 100, rir: 2, heavy: true)],
    ),
  ],
);

Future<void> setup(Harness h, {bool plan = true}) async {
  h.programs.instances['i1'] = Instance(
    id: 'i1',
    programId: 'p1',
    name: 'GZCLP',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 1),
    state: const InstanceState(week: 1, cycle: 1, seq: 1),
  );
  if (plan) h.programs.plans['i1'] = [planOf()];
  await h.planCache.refresh();
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> pumpHome(WidgetTester t, Harness h, {double scale = 1, Size size = const Size(360, 780)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: Routes.home,
    routes: [
      GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
      GoRoute(path: '/instances/:id', builder: (_, s) => Scaffold(body: Text('detail-${s.pathParameters['id']}'))),
      GoRoute(path: Routes.session, builder: (_, _) => const Scaffold(body: Text('session-page'))),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: h.overrides,
      child: Builder(
        builder: (context) {
          h.container = ProviderScope.containerOf(context);
          return MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          );
        },
      ),
    ),
  );
  await settle(t);
}

final card = find.byKey(const Key('plan-card-i1'));
final chevron = find.byKey(const Key('plan-expand-i1'));
final row = find.byKey(const Key('plan-ex-2-squat'));

void main() {
  testWidgets('기본은 접힘, 카드 본문을 누르면 펼쳐지고 다시 누르면 접힌다', (t) async {
    final h = Harness();
    await setup(h);
    await pumpHome(t, h);
    expect(chevron, findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    expect(row, findsNothing);
    expect(find.byKey(const Key('plan-detail-i1')), findsNothing);

    await t.tap(find.text('GZCLP'));
    await t.pump(const Duration(milliseconds: 100));
    expect(row, findsOneWidget);
    // 종목은 한 줄로 접혀 있고(요약만), 눌러야 세트 표(W1, 1, 2-3 …)가 열린다.
    expect(find.text('W1'), findsNothing);
    expect(find.byKey(const Key('plan-summary-2-squat')), findsOneWidget);
    await t.tap(find.byKey(const Key('plan-toggle-2-squat')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('W1'), findsOneWidget);
    expect(find.byKey(const Key('plan-heavy-2-squat-2')), findsOneWidget);
    expect(find.byKey(const Key('plan-tooheavy-2-squat')), findsOneWidget);
    expect(find.text('RIR'), findsWidgets);
    expect(find.byIcon(Icons.expand_less), findsWidgets); // 카드 화살표 + 펼친 종목 줄

    await t.tap(find.text('GZCLP'));
    await t.pump(const Duration(milliseconds: 100));
    expect(row, findsNothing);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });

  testWidgets('화살표 버튼으로도 토글하고 툴팁이 있다', (t) async {
    final h = Harness();
    await setup(h);
    await pumpHome(t, h);
    expect(t.widget<IconButton>(chevron).tooltip, '운동 펼치기');
    await t.tap(chevron);
    await t.pump(const Duration(milliseconds: 100));
    expect(row, findsOneWidget);
    expect(t.widget<IconButton>(chevron).tooltip, '운동 접기');
    expect(t.getSize(chevron).width, greaterThanOrEqualTo(48));
    expect(t.getSize(chevron).height, greaterThanOrEqualTo(48));
  });

  testWidgets('시작 버튼은 펼침을 바꾸지 않고 시작 흐름을 연다', (t) async {
    final h = Harness();
    await setup(h);
    await pumpHome(t, h);
    await t.tap(find.byKey(const Key('plan-start-i1')));
    await settle(t);
    expect(h.container.read(planCardExpandedProvider), isEmpty);
    expect(find.byKey(const Key('preview-start')), findsOneWidget);
  });

  testWidgets('프로그램 자세히는 인스턴스 상세로 이동한다', (t) async {
    final h = Harness();
    await setup(h);
    await pumpHome(t, h);
    await t.tap(chevron);
    await t.pump(const Duration(milliseconds: 100));
    await t.ensureVisible(find.byKey(const Key('plan-detail-i1')));
    await t.tap(find.byKey(const Key('plan-detail-i1')));
    await settle(t);
    expect(find.text('detail-i1'), findsOneWidget);
  });

  testWidgets('다음 회차가 없으면 화살표도 탭 동작도 없다', (t) async {
    final h = Harness();
    await setup(h, plan: false);
    await pumpHome(t, h);
    expect(card, findsOneWidget);
    expect(chevron, findsNothing);
    await t.tap(find.text('GZCLP'));
    await t.pump(const Duration(milliseconds: 100));
    expect(h.container.read(planCardExpandedProvider), isEmpty);
  });

  testWidgets('계획이 다시 불러와져도 펼침이 유지된다', (t) async {
    final h = Harness();
    await setup(h);
    await pumpHome(t, h);
    await t.tap(chevron);
    await t.pump(const Duration(milliseconds: 100));
    expect(row, findsOneWidget);
    await h.planCache.refresh();
    h.container.invalidate(planItemsProvider);
    await settle(t);
    expect(row, findsOneWidget);
  });

  for (final open in [false, true]) {
    for (final w in [320.0, 360.0]) {
      testWidgets('가로 ${w.toInt()} 글씨 1.3배 ${open ? '펼침' : '접힘'}에서 넘치지 않는다', (t) async {
        final h = Harness();
        await setup(h);
        await pumpHome(t, h, scale: 1.3, size: Size(w, 780));
        if (open) {
          await t.tap(chevron);
          await t.pump(const Duration(milliseconds: 100));
          expect(row, findsOneWidget);
        }
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('여러 종목: 한 줄로 접힘·요약·모두 펼치기/접기 (360dp, 글자 1.3배)', (t) async {
    final h = Harness();
    await setup(h);
    h.programs.plans['i1'] = [
      PlannedWorkout(
        instanceId: 'i1',
        planSeq: 2,
        dayIndex: 0,
        dayKey: 'A',
        dayName: '데이 A',
        week: 2,
        cycle: 1,
        confirmed: true,
        exercises: [
          PlannedExercise(
            key: 'squat',
            exerciseId: squat.id,
            accessory: false,
            sets: [ps(0, 60, warmup: true), ps(1, 100), ps(2, 100), ps(3, 100)],
          ),
          PlannedExercise(key: 'acc', exerciseId: squat.id, accessory: true, sets: [ps(0, 20), ps(1, 20)]),
        ],
      ),
    ];
    await h.planCache.refresh();
    await pumpHome(t, h, scale: 1.3);
    await t.tap(find.text('GZCLP'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('오늘 종목'), findsOneWidget);
    expect(find.byKey(const Key('plan-expand-all-2')), findsOneWidget);
    expect(find.text('모두 펼치기'), findsOneWidget);
    // 접힌 줄: 작업 세트 수 · 최고 무게 · 횟수
    expect(t.widget<Text>(find.byKey(const Key('plan-summary-2-squat'))).data, '3세트 · 100 kg · 5회');
    expect(find.text('W1'), findsNothing);
    await t.tap(find.byKey(const Key('plan-expand-all-2')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('plan-summary-2-squat')), findsNothing);
    expect(find.text('W1'), findsOneWidget);
    expect(find.text('모두 접기'), findsOneWidget);
    await t.tap(find.byKey(const Key('plan-expand-all-2')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('plan-summary-2-squat')), findsOneWidget);
    expect(find.text('W1'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('진행 중인 세션이 이 카드의 것이면 "진행 중인 운동 이어하기"로 세션을 연다', (t) async {
    final h = Harness();
    await setup(h);
    await h.sessions.startSession(tz: 'Asia/Seoul', plan: planOf());
    await pumpHome(t, h, scale: 1.3);
    final btn = find.byKey(const Key('plan-start-i1'));
    expect(find.descendant(of: btn, matching: find.text('진행 중인 운동 이어하기')), findsOneWidget);
    expect(find.byKey(const Key('plan-start-hint-i1')), findsNothing);
    await t.tap(btn);
    await settle(t);
    expect(find.text('session-page'), findsOneWidget);
  });
}
