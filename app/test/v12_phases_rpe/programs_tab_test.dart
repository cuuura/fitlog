// v1.2 2차: 프로그램 탭 — 진행 표시, 끝난 프로그램 접힌 구역(결과 요약·이어진 프로그램 링크·nextError 안내).
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/programs/programs_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Instance _inst(
  String id,
  String name, {
  InstanceStatus status = InstanceStatus.ACTIVE,
  InstancePhase? phase,
  int? totalWeeks,
  int weeksDone = 0,
  String? nextId,
  String? nextError,
  InstanceResult? result,
}) => Instance(
  id: id,
  programId: 'p-$id',
  name: name,
  status: status,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 9, 1),
  state: InstanceState(tm: const {'squat': 100}, e1rm: const {'bench': 90.5}, week: 2, cycle: 1, seq: status == InstanceStatus.FINISHED ? 24 : 3),
  phase: phase,
  totalWeeks: totalWeeks,
  weeksDone: weeksDone,
  finishedAt: status == InstanceStatus.FINISHED ? DateTime.utc(2026, 11, 25, 3) : null,
  nextInstanceId: nextId,
  nextError: nextError,
  result: result,
);

Future<MemoryProgramRepository> _pump(WidgetTester tester, List<Instance> list, {List<Program> programs = const []}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = MemoryProgramRepository();
  for (final i in list) {
    repo.instances[i.id] = i;
  }
  for (final p in programs) {
    repo.programs[p.id] = p;
  }
  final router = GoRouter(
    initialLocation: Routes.programs,
    routes: [
      GoRoute(path: Routes.programs, builder: (_, _) => const ProgramsPage()),
      GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        programRepositoryProvider.overrideWithValue(repo),
        planCacheProvider.overrideWithValue(MemoryPlanCache(repo)),
        exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository(seed: const [])),
        sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
        scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository()),
        syncServiceProvider.overrideWithValue(NoopSyncService()),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
        deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Program _prog(String id, {int? totalWeeks}) => Program(
  id: id,
  name: '내 프로그램 $id',
  builtIn: false,
  dayCount: 3,
  totalWeeks: totalWeeks,
  definition: const {'schemaVersion': 1, 'name': 'x', 'lifts': {}, 'days': []},
);

void main() {
  testWidgets('진행 중 카드: 단계 진행과 전체 주 진행이 보인다', (tester) async {
    await _pump(tester, [
      _inst('a', '블록', phase: const InstancePhase(index: 0, key: 'hyp', name: '근비대', week: 2, weeks: 4, count: 2), totalWeeks: 7),
      _inst('b', '12주', totalWeeks: 12, weeksDone: 4),
      _inst('c', '그냥'),
    ]);
    expect(find.textContaining('근비대 2/4주'), findsOneWidget);
    expect(find.textContaining('5/12주'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('instance-c')), matching: find.textContaining('/')), findsNothing);
  });

  testWidgets('끝난 프로그램: 진행 중 목록에서 빠지고 내 프로그램 탭 아래 접힌 구역에 있다', (tester) async {
    await _pump(
      tester,
      [
        _inst('a', '진행 중 하나'),
        _inst('f1', '끝난 하나', status: InstanceStatus.FINISHED, totalWeeks: 12, weeksDone: 12, nextId: 'n1'),
        _inst('f2', '끝난 둘', status: InstanceStatus.FINISHED, totalWeeks: 8, weeksDone: 8, nextError: '대상 프로그램을 찾지 못했어요'),
      ],
      programs: [_prog('x')],
    );
    expect(find.byKey(const Key('instance-a')), findsOneWidget);
    expect(find.byKey(const Key('instance-f1')), findsNothing);
    expect(find.text('진행 중 1'), findsOneWidget);
    expect(find.byKey(const Key('finished-section')), findsNothing); // 진행 중 탭엔 없다

    await tester.tap(find.descendant(of: find.byKey(const Key('programs-segments')), matching: find.textContaining('내 프로그램')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('finished-section')), findsOneWidget);
    expect(find.text('끝난 프로그램 2'), findsOneWidget);
    // 접힌 상태
    expect(find.byKey(const Key('finished-f1')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('finished-toggle')));
    await tester.tap(find.byKey(const Key('finished-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('finished-f1')), findsOneWidget);
    // 결과 요약: 기간·주·회차, 끝 시점 TM·기준 1RM
    expect(find.byKey(const Key('finished-period-f1')), findsOneWidget);
    final period = tester.widget<Text>(find.byKey(const Key('finished-period-f1'))).data!;
    expect(period, contains('9.1 ~ 11.25'));
    expect(period, contains('12주'));
    expect(period, contains('24회'));
    final result = tester.widget<Text>(find.byKey(const Key('finished-result-f1'))).data!;
    expect(result, contains('squat 100'));
    expect(result, contains('bench 90.5'));
    // 이어진 프로그램 링크와 nextError 한 줄
    expect(find.byKey(const Key('finished-next-f1')), findsOneWidget);
    expect(find.byKey(const Key('finished-next-f2')), findsNothing);
    expect(find.byKey(const Key('finished-error-f2')), findsOneWidget);
    expect(find.textContaining('대상 프로그램을 찾지 못했어요'), findsOneWidget);
    expect(find.byKey(const Key('finished-error-f1')), findsNothing);
  });

  testWidgets('끝난 프로그램: 서버 result 가 있으면 종목별 시작 → 끝 값과 완료 회차를 보인다', (tester) async {
    await _pump(
      tester,
      [
        _inst(
          'f1',
          '끝난 하나',
          status: InstanceStatus.FINISHED,
          totalWeeks: 12,
          weeksDone: 12,
          result: const InstanceResult(
            sessionsDone: 22,
            lifts: [LiftResult(key: 'squat', kind: 'TM', startKg: 80, endKg: 100)],
          ),
        ),
      ],
      programs: [_prog('x')],
    );
    await tester.tap(find.descendant(of: find.byKey(const Key('programs-segments')), matching: find.textContaining('내 프로그램')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('finished-toggle')));
    await tester.tap(find.byKey(const Key('finished-toggle')));
    await tester.pumpAndSettle();
    final result = tester.widget<Text>(find.byKey(const Key('finished-result-f1'))).data!;
    expect(result, 'squat TM 80 → 100kg (+20)');
    final period = tester.widget<Text>(find.byKey(const Key('finished-period-f1'))).data!;
    expect(period, contains('완료 22회'));
    expect(period, isNot(contains('24회')));
  });

  testWidgets('끝난 프로그램이 없으면 구역이 없다', (tester) async {
    await _pump(tester, [_inst('a', '진행')], programs: [_prog('x')]);
    await tester.tap(find.descendant(of: find.byKey(const Key('programs-segments')), matching: find.textContaining('내 프로그램')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('finished-section')), findsNothing);
  });

  testWidgets('내 프로그램 카드: 정의만으로 정해지는 전체 주 수', (tester) async {
    await _pump(tester, const [], programs: [_prog('x', totalWeeks: 12), _prog('y')]);
    await tester.tap(find.descendant(of: find.byKey(const Key('programs-segments')), matching: find.textContaining('내 프로그램')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('program-x')), matching: find.textContaining('12주')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('program-y')), matching: find.textContaining(RegExp(r'\d+주'))), findsNothing);
  });
}
