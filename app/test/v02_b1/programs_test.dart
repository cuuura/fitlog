import 'package:fitlog/features/program_editor/editor_common.dart' show fmtPercent;
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/row_menu.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/programs/planned_session_page.dart';
import 'package:fitlog/features/programs/program_detail_page.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
import 'package:fitlog/features/programs/programs_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Exercise _ex(String id, String ko) => Exercise(
  id: id,
  nameKo: ko,
  type: ExerciseType.BARBELL,
  primaryMuscle: Muscle.QUADS,
  builtIn: true,
  updatedAt: DateTime.utc(2026),
);

Map<String, Object?> _def({bool weekdays = true}) => {
  'schemaVersion': 1,
  'name': '테스트 5x5',
  'lifts': {
    'squat': {'exercise': {'id': 'ex-squat'}},
    'bench': {'exercise': {'id': 'ex-bench'}},
  },
  'days': [
    {
      'key': 'A',
      'name': 'Workout A',
      if (weekdays) 'weekday': 'MON',
      'exercises': [
        {'lift': 'squat', 'sets': [{'count': 5, 'reps': 5, 'load': {'type': 'WORKING'}}]},
        {
          'lift': 'bench',
          'sets': [
            {'reps': 8, 'load': {'type': 'PERCENT_TM', 'value': 0.65}},
            {'reps': 6, 'load': {'type': 'PERCENT_TM', 'value': 0.75}},
            {'count': 3, 'reps': 4, 'load': {'type': 'PERCENT_TM', 'value': 0.85}},
            {'reps': 8, 'amrap': true, 'load': {'type': 'PERCENT_TM', 'value': 0.85}},
          ],
        },
      ],
    },
    {
      'key': 'B',
      'name': 'Workout B',
      if (weekdays) 'weekday': 'THU',
      'exercises': [
        {'lift': 'squat', 'sets': [{'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}}]},
      ],
    },
  ],
};

Program _prog(String id, String name, {bool builtIn = true, bool weekdays = true}) => Program(
  id: id,
  name: name,
  description: '$name 설명',
  builtIn: builtIn,
  dayCount: 2,
  definition: _def(weekdays: weekdays)..['name'] = name,
);

PlannedWorkout _pw(String inst, int seq, String day) => PlannedWorkout(
  instanceId: inst,
  planSeq: seq,
  dayIndex: seq - 1,
  dayKey: day,
  dayName: 'Workout $day',
  week: 1,
  cycle: 1,
  exercises: [
    PlannedExercise(
      key: 'squat',
      exerciseId: 'ex-squat',
      accessory: false,
      sets: [
        for (var i = 0; i < 5; i++)
          const PlannedSet(plannedSetKey: 'k', targetReps: 5, targetWeightKg: 100, isAmrap: false, isWarmup: false),
      ],
    ),
  ],
);


PlannedSet _ps(String key, int reps, double? kg, {bool warm = false, bool amrap = false, int? max, int? rest, double? rpe}) =>
    PlannedSet(
      plannedSetKey: key,
      targetReps: reps,
      targetRepsMax: max,
      targetWeightKg: kg,
      isAmrap: amrap,
      isWarmup: warm,
      restSec: rest,
      targetRpe: rpe,
    );

/// 세트 표 확인용: 벤치(워밍업 1 + 100kg×5 다섯 세트), 스쿼트(AMRAP 포함).
PlannedWorkout _rich(String inst, int seq, String day, {DateTime? date}) => PlannedWorkout(
  instanceId: inst,
  planSeq: seq,
  dayIndex: seq - 1,
  dayKey: day,
  dayName: 'Workout $day',
  week: 1,
  cycle: 1,
  scheduledDate: date,
  exercises: [
    PlannedExercise(
      key: 'bench',
      exerciseId: 'ex-bench',
      accessory: false,
      sets: [
        _ps('$day$seq.b.w', 5, 45.36, warm: true, rest: 90),
        for (var i = 0; i < 5; i++) _ps('$day$seq.b.$i', 5, 90.72, rest: 150),
      ],
    ),
    PlannedExercise(
      key: 'squat',
      exerciseId: 'ex-squat',
      accessory: true,
      sets: [
        _ps('$day$seq.s.0', 3, 87.5),
        _ps('$day$seq.s.1', 6, 100, max: 8),
        _ps('$day$seq.s.2', 3, 112.5, amrap: true),
      ],
    ),
  ],
);

Instance _inst(String id, {InstanceStatus status = InstanceStatus.ACTIVE, int seq = 0}) => Instance(
  id: id,
  programId: 'p-tpl',
  name: '내 5x5',
  status: status,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 11, 26),
  state: InstanceState(tm: const {'squat': 100}, working: const {'squat': 90}, week: 2, cycle: 1, seq: seq),
);

class _FailingRepo extends MemoryProgramRepository {
  Object? listError;
  Object? startError;
  Object? putError;
  Object? patchError;
  Object? deleteError;
  @override
  Future<List<ProgramSummary>> listPrograms({ProgramListSource? source}) async {
    if (listError != null) throw listError!;
    return super.listPrograms(source: source);
  }

  @override
  Future<List<Accessory>> putAccessories(String instanceId, List<Accessory> list) async {
    if (putError != null) throw putError!;
    return super.putAccessories(instanceId, list);
  }

  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) async {
    if (patchError != null) throw patchError!;
    return super.patchInstance(id, patch);
  }

  @override
  Future<void> deleteProgram(String id) async {
    if (deleteError != null) throw deleteError!;
    return super.deleteProgram(id);
  }

  @override
  Future<Instance> startInstance(StartInstance start) async {
    if (startError != null) throw startError!;
    return super.startInstance(start);
  }
}

Future<void> _mineSeg(WidgetTester tester) async {
  await tester.tap(find.descendant(of: find.byKey(const Key('programs-segments')), matching: find.textContaining('내 프로그램')));
  await tester.pumpAndSettle();
}

class _Env {
  _Env({this.settings = const Settings()}) {
    programs
      ..programs['p-tpl'] = _prog('p-tpl', '템플릿 5x5')
      ..programs['p-mine'] = _prog('p-mine', '내 루틴', builtIn: false)
      ..programs['p-opt'] = _prog('p-opt', '더블')
      ..programs['p-noday'] = _prog('p-noday', '요일 없음', weekdays: false)
      ..suggestions['p-tpl'] = const [
        SuggestItem(
          key: 'squat',
          exerciseId: 'ex-squat',
          needs: SuggestNeeds.TM,
          oneRmKg: 120,
          oneRmSource: OneRmSource.MEASURED,
          suggestedKg: 100,
        ),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING),
      ]
      ..suggestions['p-opt'] = const [
        SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.WORKING, optional: true),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.TM, suggestedKg: 80),
      ]
      ..suggestions['p-noday'] = const [];
    cache = MemoryPlanCache(programs);
  }

  final Settings settings;
  final programs = _FailingRepo();
  final sessions = MemorySessionRepository();
  late final MemoryPlanCache cache;
  final exercises = MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트'), _ex('ex-bench', '벤치프레스')]);

  List<Override> get overrides => [
    authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
    settingsProvider.overrideWith(() => FixedSettings(settings)),
    programRepositoryProvider.overrideWithValue(programs),
    planCacheProvider.overrideWithValue(cache),
    exerciseRepositoryProvider.overrideWithValue(exercises),
    sessionRepositoryProvider.overrideWithValue(sessions),
    scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository()),
    syncServiceProvider.overrideWithValue(NoopSyncService()),
    clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
    deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
  ];

  Future<void> pump(
    WidgetTester tester,
    String initial, {
    List<RouteBase> extraRoutes = const [],
    Size size = const Size(800, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        ...extraRoutes,
        GoRoute(path: Routes.home, builder: (_, _) => const Scaffold(body: Text('home-page'))),
        GoRoute(path: Routes.programs, builder: (_, _) => const ProgramsPage()),
        GoRoute(path: '/programs/:id', builder: (_, s) => ProgramDetailPage(programId: s.pathParameters['id']!)),
        GoRoute(path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
        GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
        GoRoute(
          path: '/instances/:id/plan/:planSeq',
          builder: (_, s) => PlannedSessionPage(
            instanceId: s.pathParameters['id']!,
            planSeq: int.parse(s.pathParameters['planSeq']!),
          ),
        ),
        GoRoute(path: Routes.session, builder: (_, _) => const Scaffold(body: Text('session-page'))),
        GoRoute(
          path: Routes.pickExercise,
          builder: (c, _) => Scaffold(
            body: TextButton(onPressed: () => c.pop('ex-bench'), child: const Text('pick-bench')),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  group('목록', () {
    testWidgets('두 구분: 진행 중 인스턴스와 내 프로그램, 템플릿 구분은 없다', (tester) async {
      final env = _Env();
      env.programs.instances['i1'] = Instance(
        id: 'i1',
        programId: 'p-tpl',
        name: '내 5x5',
        status: InstanceStatus.PAUSED,
        skipPolicy: SkipPolicy.SHIFT,
        startDate: DateTime(2026, 11, 1),
        state: const InstanceState(week: 2, cycle: 1, seq: 3),
        next: _pw('i1', 4, 'B'),
      );
      env.programs.instances['i2'] = _inst('i2', status: InstanceStatus.FINISHED);
      await env.pump(tester, Routes.programs);
      expect(find.text('내 5x5'), findsOneWidget);
      expect(find.textContaining('일시정지'), findsOneWidget);
      expect(find.textContaining('2주차'), findsOneWidget);
      expect(find.textContaining('다음: Workout B'), findsOneWidget);

      expect(find.text('진행 중 1'), findsOneWidget);
      expect(find.text('템플릿'), findsNothing);
      expect(find.byKey(const Key('programs-import-ai')), findsNothing, reason: 'AI 가져오기는 시트 안으로');
      expect(find.byKey(const Key('programs-add')), findsOneWidget);
      await _mineSeg(tester);
      expect(find.text('내 루틴'), findsOneWidget);
      expect(find.text('템플릿 5x5'), findsNothing);
      // 내 프로그램에만 ⋮ 메뉴가 있고 늘 보이는 휴지통은 없다
      expect(find.byType(RowMenu<String>), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);

      // 자세히 → 상세 화면
      await tester.tap(find.byKey(const Key('program-detail-p-mine')));
      await tester.pumpAndSettle();
      expect(find.text('내 루틴 설명'), findsOneWidget);
      expect(find.text('월'), findsOneWidget);
    });

    testWidgets('진행 중이 비면 첫 프로그램 고르기 버튼이 시트를 연다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programs);
      expect(find.byKey(const Key('programs-first-pick')), findsOneWidget);
      await tester.tap(find.byKey(const Key('programs-first-pick')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('program-p-tpl')), findsOneWidget);
    });

    testWidgets('FAB로 시트를 열어 카드를 펼치고 이걸로 정하면 맞추기 화면', (tester) async {
      final env = _Env();
      env.programs.instances['i1'] = _inst('i1');
      await env.pump(tester, Routes.programs);
      await tester.tap(find.byKey(const Key('programs-add')));
      await tester.pumpAndSettle();
      // 템플릿 구분이 기본, 내 프로그램은 다른 구분
      expect(find.byKey(const Key('program-p-tpl')), findsOneWidget);
      expect(find.byKey(const Key('program-p-mine')), findsNothing);
      // 이미 진행 중인 프로그램에만 칩
      expect(find.byKey(const Key('program-running-p-tpl')), findsOneWidget);
      expect(find.byKey(const Key('program-running-p-opt')), findsNothing);
      // 펼치기 전에는 구조가 없다
      expect(find.byKey(const Key('program-pick-p-tpl')), findsNothing);
      await tester.tap(find.text('템플릿 5x5'));
      await tester.pumpAndSettle();
      expect(find.text('월'), findsOneWidget);
      expect(find.textContaining('스쿼트  5×5'), findsOneWidget);
      expect(find.text('이걸로 정하고 무게 맞추기'), findsOneWidget);
      // 한 번에 하나만 펼친다
      await tester.tap(find.text('더블'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('program-pick-p-tpl')), findsNothing);
      expect(find.byKey(const Key('program-pick-p-opt')), findsOneWidget);
      await tester.tap(find.text('템플릿 5x5'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('program-pick-p-tpl')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('program-add-segments')), findsNothing, reason: '시트는 닫힌다');
      expect(find.text('프로그램 시작'), findsOneWidget);
    });

    testWidgets('시트 맨 아래 다른 방법: AI로 가져오기와 하루만 예약', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programs, extraRoutes: [
        GoRoute(path: Routes.importJson, builder: (_, _) => const Scaffold(body: Text('import-page'))),
        GoRoute(path: Routes.scheduledNew, builder: (_, _) => const Scaffold(body: Text('scheduled-new-page'))),
      ]);
      await tester.tap(find.byKey(const Key('programs-add')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('programs-import-ai')), 200, scrollable: find.descendant(of: find.byKey(const Key('program-add-list')), matching: find.byType(Scrollable)));
      expect(find.text('다른 방법으로 추가'), findsOneWidget);
      expect(find.byKey(const Key('programs-scheduled-new')), findsOneWidget);
      await tester.tap(find.byKey(const Key('programs-import-ai')));
      await tester.pumpAndSettle();
      expect(find.text('import-page'), findsOneWidget);
    });

    testWidgets('시트 맨 아래 직접 만들기는 프로그램 편집기를 연다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programs, extraRoutes: [
        GoRoute(path: Routes.programEditor, builder: (_, _) => const Scaffold(body: Text('editor-page'))),
      ]);
      await tester.tap(find.byKey(const Key('programs-add')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('programs-create-custom')), 200, scrollable: find.descendant(of: find.byKey(const Key('program-add-list')), matching: find.byType(Scrollable)));
      expect(find.text('직접 만들기'), findsOneWidget);
      await tester.tap(find.byKey(const Key('programs-create-custom')));
      await tester.pumpAndSettle();
      expect(find.text('editor-page'), findsOneWidget);
    });

    testWidgets('오프라인이면 시트에 안내와 다시 시도', (tester) async {
      final env = _Env();
      env.programs.listError = const ApiException(code: 'NETWORK', message: 'x');
      await env.pump(tester, Routes.programs);
      await tester.tap(find.byKey(const Key('programs-add')));
      await tester.pumpAndSettle();
      expect(find.textContaining('서버에 연결할 수 없어요'), findsOneWidget);
      env.programs.listError = null;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('템플릿 5x5'), findsOneWidget);
    });

    testWidgets('오프라인이면 내 프로그램에도 안내와 다시 시도', (tester) async {
      final env = _Env();
      env.programs.listError = const ApiException(code: 'NETWORK', message: 'x');
      await env.pump(tester, Routes.programs);
      await tester.tap(find.byKey(const Key('programs-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('program-add-close')));
      await tester.pumpAndSettle();
      await _mineSeg(tester);
      expect(find.textContaining('서버에 연결할 수 없어요'), findsOneWidget);
      env.programs.listError = null;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('내 루틴'), findsOneWidget);
    });

    testWidgets('삭제 실패 스낵바는 FAB를 가리지 않는다(이 탭 전용 메신저)', (tester) async {
      final env = _Env();
      env.programs.deleteError = const ApiException(code: 'X', message: '삭제 실패요');
      await env.pump(tester, Routes.programs);
      await _mineSeg(tester);
      await tester.tap(find.byType(RowMenu<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('program-delete-p-mine')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-ok')));
      await tester.pumpAndSettle();
      expect(find.text('삭제 실패요'), findsOneWidget);
      final fab = tester.getRect(find.byKey(const Key('programs-add')));
      final snack = tester.getRect(find.byType(SnackBar));
      expect(fab.overlaps(snack), isFalse);
    });

    testWidgets('내 프로그램 삭제는 확인 후', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programs);
      await _mineSeg(tester);
      await tester.tap(find.byType(RowMenu<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('program-delete-p-mine')));
      await tester.pumpAndSettle();
      expect(find.text("'내 루틴' 프로그램을 삭제할까요?"), findsOneWidget);
      expect(env.programs.programs.containsKey('p-mine'), isTrue, reason: '확인 전에는 지우지 않는다');
      // 파괴적 확인은 OutlinedButton
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(OutlinedButton)), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-ok')));
      await tester.pumpAndSettle();
      expect(env.programs.programs.containsKey('p-mine'), isFalse);
      expect(find.text('내 루틴'), findsNothing);
    });

    testWidgets('내 프로그램 삭제 확인에서 취소하면 그대로', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programs);
      await _mineSeg(tester);
      await tester.tap(find.byType(RowMenu<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('program-delete-p-mine')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(env.programs.programs.containsKey('p-mine'), isTrue);
    });
  });

  testWidgets('상세: 날과 종목·세트 요약, 시작 버튼', (tester) async {
    final env = _Env();
    await env.pump(tester, Routes.programDetail('p-tpl'));
    expect(find.text('템플릿 5x5 설명'), findsOneWidget);
    expect(find.text('월'), findsOneWidget);
    // 날마다 종목 카드, 세트는 한 줄씩(세트×횟수 · 무게 기준)
    expect(find.text('Workout A'), findsOneWidget);
    expect(find.text('스쿼트'), findsNWidgets(2));
    expect(find.text('5×5 · 작업 무게'), findsOneWidget);
    expect(find.text('1×8 · TM 65%'), findsOneWidget);
    expect(find.text('3×4 · TM 85%'), findsOneWidget);
    expect(find.text('3–5'), findsOneWidget, reason: '묶음 세트 번호');
    expect(find.text('1×8 · TM 85% · AMRAP'), findsOneWidget);
    expect(find.text('3×5 · 작업 무게'), findsOneWidget);
    await tester.tap(find.byKey(const Key('program-start')));
    await tester.pumpAndSettle();
    expect(find.text('프로그램 시작'), findsOneWidget);
  });

  testWidgets('상세: 내 1RM 제안이 있으면 작업 무게·TM 세트에 예상 무게, 비율은 정수로', (tester) async {
    final env = _Env();
    env.programs.suggestions['p-tpl'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.WORKING, oneRmKg: 104, suggestedKg: 82.5),
      SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.TM, oneRmKg: 100, suggestedKg: 90),
    ];
    await env.pump(tester, Routes.programDetail('p-tpl'));
    expect(find.text('5×5 · 작업 무게 · 약 82.5 kg'), findsOneWidget);
    // 90 × 0.65 = 58.5 → 2.5 단위 57.5(가까운 값, 반이면 아래)
    expect(find.text('1×8 · TM 65% · 약 57.5 kg'), findsOneWidget);
    expect(find.text('3×4 · TM 85% · 약 77.5 kg'), findsOneWidget);
  });

  test('비율 표시: 0.5 단위는 그대로, 아니면 정수로 반올림', () {
    expect(fmtPercent(0.857143), '86');
    expect(fmtPercent(0.625), '62.5');
    expect(fmtPercent(0.85), '85');
  });

  group('인스턴스 상세', () {
    _Env withInstance() {
      final env = _Env();
      env.programs.instances['i1'] = _inst('i1');
      env.programs.plans['i1'] = [_pw('i1', 1, 'A'), _pw('i1', 2, 'B'), _pw('i1', 3, 'A')];
      return env;
    }

    testWidgets('같은 프로그램이 더 진행 중이면 줄이 보이고 누르면 그 진행으로 간다', (tester) async {
      final env = withInstance();
      final base = env.programs.instances['i1']!;
      env.programs.instances['i1'] = Instance(
        id: base.id,
        programId: base.programId,
        name: base.name,
        status: base.status,
        skipPolicy: base.skipPolicy,
        startDate: base.startDate,
        state: base.state,
        sameProgramActive: const ['i2', 'i3'],
      );
      env.programs.instances['i2'] = _inst('i2');
      env.programs.plans['i2'] = [_pw('i2', 1, 'A')];
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.text('같은 프로그램이 2개 더 진행 중이에요'), findsOneWidget);
      await tester.tap(find.byKey(const Key('instance-same-program-banner')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('instance-same-program-banner')), findsNothing);
    });

    testWidgets('같은 프로그램 줄은 없으면 안 보인다', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.byKey(const Key('instance-same-program-banner')), findsNothing);
    });

    testWidgets('상태·무게·다음 회차 미리보기', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.text('2주차 · 1사이클'), findsOneWidget);
      expect(find.textContaining('TM 100 kg · 작업 90 kg'), findsOneWidget);
      // 현재 회차는 세트 표로 펼치고, 다음 회차는 한 줄 목록에 이름만(현재는 목록에서 빠진다).
      expect(find.text('현재 회차'), findsOneWidget);
      expect(find.text('Workout A'), findsNWidgets(3), reason: '현재 카드 제목 + 3번째 회차 목록 줄 + 보조운동 요일 제목');
      expect(find.byKey(const Key('plan-unit-1-squat')), findsOneWidget);
      expect(find.text('kg'), findsOneWidget);
      expect(find.text('1–5'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
    });


    group('현재·다음 회차', () {
      _Env rich({Settings settings = const Settings(), DateTime? today}) {
        final env = _Env(settings: settings);
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [
          _rich('i1', 1, 'A', date: today),
          _rich('i1', 2, 'B'),
          _rich('i1', 3, 'C'),
        ];
        return env;
      }

      testWidgets('현재 카드: 종목 단위 머리글(lb)과 세트 줄(워밍업·묶음·범위·AMRAP)', (tester) async {
        final env = rich(
          settings: const Settings(exerciseUnits: {'ex-bench': WeightUnit.LB}),
          today: DateTime(2026, 11, 26),
        );
        await env.pump(tester, Routes.instanceDetail('i1'));
        final card = find.byKey(const Key('plan-current-1'));
        expect(card, findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Workout A')), findsOneWidget);
        expect(find.byKey(const Key('plan-today-chip')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('오늘')), findsOneWidget);
        expect(find.text('1주차 · 11월 26일 (목) · 2종목 · 9세트 · 약 26분'), findsOneWidget);
        expect(tester.widget<Text>(find.byKey(const Key('plan-unit-1-bench'))).data, 'lb');
        expect(tester.widget<Text>(find.byKey(const Key('plan-unit-1-squat'))).data, 'kg');
        expect(find.text('W1'), findsOneWidget);
        expect(find.text('200'), findsOneWidget, reason: '90.72kg 는 lb 종목에서 200으로');
        expect(find.text('100'), findsWidgets, reason: '45.36kg 워밍업 = 100lb');
        expect(find.text('1–5'), findsOneWidget, reason: '같은 다섯 세트는 한 줄');
        expect(find.text('6–8'), findsOneWidget);
        expect(find.text('3+'), findsOneWidget);
        expect(find.text('보조'), findsOneWidget);
        expect(find.byKey(const Key('plan-rest-1-bench')), findsOneWidget);
        expect(tester.widget<Text>(find.byKey(const Key('plan-rest-1-bench'))).data, '2:30');
        // 시작 전: 시작 버튼, 완료 열 없음
        expect(find.byKey(const Key('instance-start')), findsOneWidget);
        expect(find.widgetWithText(FilledButton, '시작'), findsOneWidget);
        expect(find.byKey(const Key('instance-continue')), findsNothing);
        expect(find.byIcon(Icons.check), findsNothing);
      });

      testWidgets('다음 회차 목록은 현재 회차를 뺀 한 줄씩', (tester) async {
        final env = rich();
        await env.pump(tester, Routes.instanceDetail('i1'));
        expect(find.byKey(const Key('plan-next-1')), findsNothing);
        expect(find.byKey(const Key('plan-next-2')), findsOneWidget);
        expect(find.byKey(const Key('plan-next-3')), findsOneWidget);
        expect(
          find.descendant(of: find.byKey(const Key('plan-next-2')), matching: find.text('Workout B')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: find.byKey(const Key('plan-next-2')), matching: find.text('2종목 · 9세트 · 약 26분')),
          findsOneWidget,
        );
        // 목록 줄에는 세트 표가 없다(현재 회차 하나만 펼침).
        expect(find.byKey(const Key('plan-ex-2-bench')), findsNothing);
      });

      testWidgets('폰: 다음 회차 줄을 누르면 회차 화면(세트 표), 바로 다음이 아니면 건너뛰기 없음', (tester) async {
        final env = rich();
        await env.pump(tester, Routes.instanceDetail('i1'));
        await tester.ensureVisible(find.byKey(const Key('plan-next-2')));
        await tester.tap(find.byKey(const Key('plan-next-2')));
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byType(AppBar), matching: find.text('Workout B')), findsOneWidget);
        expect(find.byKey(const Key('plan-ex-2-bench')), findsOneWidget);
        expect(find.byKey(const Key('plan-unit-2-bench')), findsOneWidget);
        expect(find.text('1–5'), findsOneWidget);
        expect(find.text('3+'), findsOneWidget);
        expect(find.byKey(const Key('plan-skip')), findsNothing);
      });

      testWidgets('회차 화면: 건너뛸 수 있는 바로 다음 회차에만 건너뛰기 버튼', (tester) async {
        final env = rich();
        await env.pump(tester, '/instances/i1/plan/1');
        expect(find.byKey(const Key('plan-ex-1-bench')), findsOneWidget);
        await tester.tap(find.byKey(const Key('plan-skip')));
        await tester.pumpAndSettle();
        expect(find.text('다음 회차를 건너뛸까요?'), findsOneWidget);
        await tester.tap(find.text('다음 회차 건너뛰기').last);
        await tester.pumpAndSettle();
        expect(env.programs.plans['i1']!.first.planSeq, 2);
      });

      testWidgets('운동 중: 완료 세트는 실제 기록과 ✓, 진행 막대, 이어서 운동', (tester) async {
        final env = rich(today: DateTime(2026, 11, 26));
        final s = await env.sessions.startSession(tz: 'Asia/Seoul', plan: env.programs.plans['i1']!.first);
        final bench = s.exercises.firstWhere((e) => e.liftKey == 'bench');
        // 워밍업과 첫 본 세트를 실제 값으로 완료
        await env.sessions.updateSet(
          bench.sets[0].copyWith(completedAt: () => DateTime.utc(2026, 11, 26, 3, 5)),
        );
        await env.sessions.updateSet(
          bench.sets[1].copyWith(
            weightKg: () => 92,
            reps: () => 7,
            completedAt: () => DateTime.utc(2026, 11, 26, 3, 9),
          ),
        );
        await env.pump(tester, Routes.instanceDetail('i1'));
        expect(find.text('2/9세트 완료 · 운동 중'), findsOneWidget);
        expect(find.byKey(const Key('plan-progress-bar')), findsOneWidget);
        expect(find.byIcon(Icons.check), findsNWidgets(2));
        expect(find.byKey(const Key('plan-check-1-bench-0')), findsOneWidget);
        expect(find.byKey(const Key('plan-check-1-bench-1')), findsOneWidget);
        // 줄을 합치지 않고, 완료 세트는 실제 값(92 kg × 7)
        expect(find.text('92'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);
        expect(find.byKey(const Key('plan-row-1-bench-5')), findsOneWidget);
        expect(find.text('1–5'), findsNothing);
        expect(find.byKey(const Key('instance-start')), findsNothing);
        await tester.ensureVisible(find.byKey(const Key('instance-continue')));
        expect(find.widgetWithText(FilledButton, '이어서 운동'), findsOneWidget);
        await tester.tap(find.byKey(const Key('instance-continue')));
        await tester.pumpAndSettle();
        expect(find.text('session-page'), findsOneWidget);
      });

      testWidgets('넓은 화면(1280×900): 왼쪽 현재 카드, 오른쪽 다음 목록과 펼친 표', (tester) async {
        final env = rich();
        await env.pump(tester, Routes.instanceDetail('i1'), size: const Size(1280, 900));
        final cur = tester.getRect(find.byKey(const Key('plan-current-1')));
        final list = tester.getRect(find.byKey(const Key('plan-next-2')));
        expect(cur.right <= list.left, isTrue, reason: '현재 카드와 다음 목록이 좌우로 나란히');
        // 첫 다음 회차가 기본으로 펼쳐지고(화면 이동 없음), 다른 줄을 누르면 바뀐다.
        expect(find.byKey(const Key('plan-selected-2')), findsOneWidget);
        expect(find.byKey(const Key('plan-ex-2-bench')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('plan-next-3')));
        await tester.tap(find.byKey(const Key('plan-next-3')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('plan-selected-3')), findsOneWidget);
        expect(find.byKey(const Key('plan-selected-2')), findsNothing);
        expect(find.byKey(const Key('plan-ex-3-bench')), findsOneWidget);
        expect(find.byType(InstanceDetailPage), findsOneWidget);
      });
    });

    testWidgets('상태 버튼 줄과 맨 아래 삭제 버튼 없이 ⋮ 메뉴로 모았다', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.widgetWithText(OutlinedButton, '일시정지'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, '종료'), findsNothing);
      expect(find.text('프로그램 연결 삭제'), findsNothing);
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('instance-pause')), findsOneWidget);
      expect(find.byKey(const Key('instance-resume')), findsNothing);
      expect(find.byKey(const Key('instance-finish')), findsOneWidget);
      expect(find.byKey(const Key('instance-delete')), findsOneWidget);
    });

    testWidgets('일시정지 후 재개', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-pause')));
      await tester.pumpAndSettle();
      expect(env.programs.instances['i1']!.status, InstanceStatus.PAUSED);
      // 일시정지 상태의 주 행동: 본문 "재개" 버튼
      expect(find.byKey(const Key('instance-resume-button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('instance-resume-button')));
      await tester.pumpAndSettle();
      expect(env.programs.instances['i1']!.status, InstanceStatus.ACTIVE);
      // 메뉴에서도 재개할 수 있다
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-pause')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('instance-resume')), findsOneWidget);
    });

    testWidgets('다음 회차 건너뛰기는 확인 후 planSeq=seq+1로', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      await tester.ensureVisible(find.byKey(const Key('instance-skip')));
      await tester.tap(find.byKey(const Key('instance-skip')));
      await tester.pumpAndSettle();
      expect(find.text('다음 회차를 건너뛸까요?'), findsOneWidget);
      await tester.tap(find.text('다음 회차 건너뛰기').last);
      await tester.pumpAndSettle();
      expect(env.programs.plans['i1']!.first.planSeq, 2);
    });

    testWidgets('종료는 확인을 거친다', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.instanceDetail('i1'));
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-finish')));
      await tester.pumpAndSettle();
      expect(find.text('프로그램을 종료할까요?'), findsOneWidget);
      // 끝내기는 파괴적이 아니므로 채움 버튼
      await tester.tap(find.widgetWithText(FilledButton, '종료'));
      await tester.pumpAndSettle();
      expect(env.programs.instances['i1']!.status, InstanceStatus.FINISHED);
    });

    testWidgets('보조운동 시트: 무게·횟수 입력칸이 가감 버튼 한가운데에 있다', (tester) async {
      final env = _Env();
      env.programs.instances['i1'] = _inst('i1');
      await env.pump(tester, Routes.instanceDetail('i1'));
      final add = find.byKey(const ValueKey('add-accessory-A'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('pick-bench'));
      await tester.pumpAndSettle();
      for (final k in ['acc-weight', 'acc-reps']) {
        final field = tester.getCenter(find.byKey(ValueKey(k))).dx;
        expect(tester.getCenter(find.byKey(ValueKey('$k-m1'))).dx < field, isTrue);
        expect(tester.getCenter(find.byKey(ValueKey('$k-p1'))).dx > field, isTrue);
      }
      await tester.tap(find.byKey(const ValueKey('acc-weight-p5')));
      await tester.tap(find.byKey(const ValueKey('acc-reps-m1')));
      expect(tester.widget<TextField>(find.byKey(const ValueKey('acc-weight'))).controller!.text, '5');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('acc-reps'))).controller!.text, '9');
    });

    testWidgets('보조운동 추가는 종목 선택 후 저장(kg)', (tester) async {
      final env = _Env(settings: const Settings(exerciseUnits: {'ex-bench': WeightUnit.LB}));
      env.programs.instances['i1'] = _inst('i1');
      await env.pump(tester, Routes.instanceDetail('i1'));
      final add = find.byKey(const ValueKey('add-accessory-A'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('pick-bench'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('acc-sets')), '4');
      await tester.enterText(find.byKey(const ValueKey('acc-reps')), '12');
      await tester.enterText(find.byKey(const ValueKey('acc-weight')), '45');
      await tester.pump();
      await tester.tap(find.byKey(const Key('sheet-submit')));
      await tester.pumpAndSettle();
      final saved = env.programs.accessoryLists['i1']!.single;
      expect(saved.dayKey, 'A');
      expect(saved.exerciseId, 'ex-bench');
      expect((saved.sets, saved.reps), (4, 12));
      expect(saved.weightKg, closeTo(20.41, 0.001));
      expect(find.text('벤치프레스'), findsOneWidget);
      expect(find.textContaining('4×12 · 45 lb'), findsOneWidget);

      // 지울 때는 확인 없이 지우고 되돌리기를 보여 준다
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(env.programs.accessoryLists['i1'], isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('되돌리기'));
      await tester.pumpAndSettle();
      final back = env.programs.accessoryLists['i1']!.single;
      expect((back.exerciseId, back.sets, back.reps, back.position), ('ex-bench', 4, 12, 0));
      expect(find.text('벤치프레스'), findsOneWidget);
    });

    testWidgets('보조운동 저장이 실패하면 시트와 입력이 남고 오류가 보인다', (tester) async {
      final env = _Env();
      env.programs.instances['i1'] = _inst('i1');
      env.programs.putError = const ApiException(code: 'NETWORK', message: 'x');
      await env.pump(tester, Routes.instanceDetail('i1'));
      final add = find.byKey(const ValueKey('add-accessory-A'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('pick-bench'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('acc-sets')), '5');
      await tester.tap(find.byKey(const Key('sheet-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sheet-error')), findsOneWidget);
      expect(find.widgetWithText(TextField, '5'), findsOneWidget);
      env.programs.putError = null;
      await tester.tap(find.byKey(const Key('sheet-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sheet-error')), findsNothing);
      expect(env.programs.accessoryLists['i1']!.single.sets, 5);
    });

    testWidgets('기준 무게 조정은 시트에서 저장하고, 실패하면 입력이 남는다', (tester) async {
      final env = withInstance();
      env.programs.patchError = const ApiException(code: 'NETWORK', message: 'x');
      await env.pump(tester, Routes.instanceDetail('i1'));
      final adjust = find.text('TM·작업 무게 조정');
      await tester.ensureVisible(adjust);
      await tester.tap(adjust);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('adjust-tm-squat')), '105');
      await tester.tap(find.byKey(const Key('sheet-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sheet-error')), findsOneWidget);
      expect(find.widgetWithText(TextField, '105'), findsOneWidget);
      env.programs.patchError = null;
      await tester.tap(find.byKey(const Key('sheet-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sheet-submit')), findsNothing);
      expect(env.programs.instances['i1']!.state.tm['squat'], 105);
    });

    testWidgets('삭제는 확인 후 연결을 끊고 돌아간다', (tester) async {
      final env = withInstance();
      await env.pump(tester, Routes.programs);
      await tester.tap(find.text('내 5x5'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instance-delete')));
      await tester.pumpAndSettle();
      expect(find.text("'내 5x5' 진행을 삭제할까요?"), findsOneWidget);
      expect(find.text('기록은 그대로 남고, 프로그램 연결만 끊어요.'), findsOneWidget);
      expect(env.programs.instances, isNotEmpty, reason: '확인 전에는 지우지 않는다');
      await tester.tap(find.widgetWithText(OutlinedButton, '삭제'));
      await tester.pumpAndSettle();
      expect(env.programs.instances, isEmpty);
      expect(find.text('내 5x5'), findsNothing);
    });

    group('1RM 기준 시작 무게(v1.2)', () {
      PlannedWorkout heavyPlan() => PlannedWorkout(
        instanceId: 'i1',
        planSeq: 1,
        dayIndex: 0,
        dayKey: 'A',
        dayName: 'Workout A',
        week: 1,
        cycle: 1,
        exercises: [
          PlannedExercise(
            key: 'squat',
            exerciseId: 'ex-squat',
            accessory: false,
            sets: const [
              PlannedSet(
                plannedSetKey: 'A1.s.0',
                targetReps: 8,
                targetWeightKg: 100,
                isAmrap: false,
                isWarmup: false,
                tooHeavy: true,
                maxKgForReps: 82.5,
                targetRir: 3,
              ),
              PlannedSet(
                plannedSetKey: 'A1.s.1',
                targetReps: 8,
                targetWeightKg: 75,
                isAmrap: false,
                isWarmup: false,
                targetRir: 3,
              ),
            ],
          ),
        ],
      );

      test('PlannedSet DTO는 새 필드가 없어도 읽고, 있으면 읽는다', () {
        final old = PlannedSet.fromJson({'plannedSetKey': 'k', 'targetReps': 5});
        expect(old.tooHeavy, isFalse);
        expect(old.maxKgForReps, isNull);
        expect(old.targetRir, isNull);
        final n = PlannedSet.fromJson({
          'plannedSetKey': 'k',
          'targetReps': 8,
          'tooHeavy': true,
          'maxKgForReps': 82,
          'targetRir': 3,
        });
        expect(n.tooHeavy, isTrue);
        expect(n.maxKgForReps, 82.0);
        expect(n.targetRir, 3);
      });

      testWidgets('현재 회차: tooHeavy 세트에 경고 아이콘·한계 문구, RIR 열', (tester) async {
        final env = _Env();
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [heavyPlan()];
        await env.pump(tester, Routes.instanceDetail('i1'));
        expect(find.byKey(const Key('plan-tooheavy-1-squat')), findsOneWidget);
        expect(find.text('1RM 기준 8회로는 약 82.5 kg까지예요'), findsOneWidget);
        // 같은 무게·횟수여도 tooHeavy가 다르면 줄을 합치지 않는다.
        expect(find.byKey(const Key('plan-heavy-1-squat-0')), findsOneWidget);
        expect(find.byKey(const Key('plan-heavy-1-squat-1')), findsNothing);
        expect(find.byKey(const Key('plan-row-1-squat-1')), findsOneWidget);
        expect(find.text('RIR'), findsOneWidget);
        expect(find.text('3'), findsNWidgets(2));
      });

      testWidgets('320dp 폭에서도 경고·RIR 줄이 넘치지 않는다', (tester) async {
        tester.view.physicalSize = const Size(320 * 3, 640 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final env = _Env();
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [heavyPlan()];
        await env.pump(tester, Routes.instanceDetail('i1'));
        expect(find.byKey(const Key('plan-tooheavy-1-squat')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('조정 시트: 내 1RM으로 다시 계산이 제안값 있는 줄을 채운다', (tester) async {
        final env = _Env();
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [_pw('i1', 1, 'A')];
        env.programs.suggestions['p-tpl'] = const [
          SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, suggestedKg: 107.5, percent: 0.9),
          SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.WORKING, oneRmKg: 120, suggestedKg: 87.5, percent: 0.73),
        ];
        await env.pump(tester, Routes.instanceDetail('i1'));
        final adjust = find.text('TM·작업 무게 조정');
        await tester.ensureVisible(adjust);
        await tester.tap(adjust);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('adjust-recalc')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sheet-submit')));
        await tester.pumpAndSettle();
        final st = env.programs.instances['i1']!.state;
        expect(st.tm['squat'], 107.5);
        expect(st.working['squat'], 87.5);
      });

      testWidgets('조정 시트: 1RM으로 계산은 1RM × 비율을 원판 단위로 채우고 안내를 보인다', (tester) async {
        final env = _Env();
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [_pw('i1', 1, 'A')];
        env.programs.suggestions['p-tpl'] = const [
          SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, suggestedKg: 107.5, percent: 0.9),
          SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.WORKING, oneRmKg: 104, suggestedKg: 75, percent: 0.732),
        ];
        await env.pump(tester, Routes.instanceDetail('i1'));
        final adjust = find.text('TM·작업 무게 조정');
        await tester.ensureVisible(adjust);
        await tester.tap(adjust);
        await tester.pumpAndSettle();
        // 줄 순서: TM 먼저, 작업 무게 다음.
        await tester.tap(find.byKey(const ValueKey('adjust-rm-squat')).last);
        await tester.pumpAndSettle();
        // 알려진 1RM으로 미리 채워지되 값 칸은 그대로.
        expect(find.widgetWithText(TextField, '104'), findsOneWidget);
        expect(tester.widget<TextField>(find.byKey(const ValueKey('adjust-working-squat'))).controller!.text, '90');
        await tester.enterText(find.byKey(const ValueKey('adjust-rm-field-squat')), '104');
        await tester.pumpAndSettle();
        // 104 × 0.732 = 76.1 → 75
        expect(tester.widget<TextField>(find.byKey(const ValueKey('adjust-working-squat'))).controller!.text, '75');
        expect(find.text('→ 75 kg (1RM의 73%)'), findsOneWidget);
      });

      testWidgets('조정 시트: 값이 1RM의 97% 이상이면 경고', (tester) async {
        final env = _Env();
        env.programs.instances['i1'] = _inst('i1');
        env.programs.plans['i1'] = [_pw('i1', 1, 'A')];
        env.programs.suggestions['p-tpl'] = const [
          SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.WORKING, oneRmKg: 104, percent: 0.75),
        ];
        await env.pump(tester, Routes.instanceDetail('i1'));
        final adjust = find.text('TM·작업 무게 조정');
        await tester.ensureVisible(adjust);
        await tester.tap(adjust);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('adjust-near1rm-squat')), findsNothing);
        await tester.enterText(find.byKey(const ValueKey('adjust-working-squat')), '104');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('adjust-near1rm-squat')), findsOneWidget);
      });
    });
  });
}
