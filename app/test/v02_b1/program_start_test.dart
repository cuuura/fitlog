// P2: 맞추기 화면(첫 운동·겹침·시작 무게·일정) 동작과 레이아웃.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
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

Map<String, Object?> _def({bool weekdays = true, num? rounding, List<String> days = const ['MON', 'THU']}) => {
  'schemaVersion': 1,
  'name': '테스트 5x5',
  'lifts': {
    'squat': {'exercise': {'id': 'ex-squat'}},
    'bench': {'exercise': {'id': 'ex-bench'}},
  },
  'roundingKg': ?rounding,
  'days': [
    for (var i = 0; i < days.length; i++)
      {
        'key': 'D$i',
        'name': 'Workout ${String.fromCharCode(65 + i)}',
        if (weekdays) 'weekday': days[i],
        'exercises': [
          {'lift': 'squat', 'sets': [{'count': 5, 'reps': 5, 'load': {'type': 'WORKING'}}]},
          if (i == 0) {'lift': 'bench', 'sets': [{'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}}]},
        ],
      },
  ],
};

Program _prog(String id, String name, {bool weekdays = true, num? rounding, List<String>? days}) => Program(
  id: id,
  name: name,
  description: '$name 설명',
  builtIn: true,
  dayCount: (days ?? const ['MON', 'THU']).length,
  definition: _def(weekdays: weekdays, rounding: rounding, days: days ?? const ['MON', 'THU'])..['name'] = name,
);

Instance _inst(String id, String programId, {InstanceStatus status = InstanceStatus.ACTIVE}) => Instance(
  id: id,
  programId: programId,
  name: '진행 $id',
  status: status,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 11, 1),
  state: const InstanceState(week: 1, cycle: 1, seq: 1),
);

class _Repo extends MemoryProgramRepository {
  Object? startError;
  Object? patchError;
  Object? getError;
  Object? candidatesError;
  @override
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId) async {
    if (candidatesError != null) throw candidatesError!;
    return super.inferenceCandidates(exerciseId);
  }

  @override
  Future<Program> getProgram(String id) async {
    if (getError != null) throw getError!;
    return super.getProgram(id);
  }

  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) async {
    if (patchError != null) throw patchError!;
    return super.patchInstance(id, patch);
  }

  @override
  Future<Instance> startInstance(StartInstance start) async {
    if (startError != null) throw startError!;
    return super.startInstance(start);
  }
}

class _Env {
  _Env({this.settings = const Settings(), num? rounding}) {
    programs
      ..programs['p-tpl'] = _prog('p-tpl', '템플릿 5x5', rounding: rounding)
      ..programs['p-other'] = _prog('p-other', '다른 프로그램', days: ['THU', 'SAT'])
      ..programs['p-free'] = _prog('p-free', '다른 요일', days: ['TUE', 'FRI'])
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
  final programs = _Repo();
  late final MemoryPlanCache cache;
  final exercises = MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트'), _ex('ex-bench', '벤치프레스')]);

  Future<void> pump(
    WidgetTester tester,
    String initial, {
    Size size = const Size(800, 1600),
    double textScale = 1.0,
    ThemeMode mode = ThemeMode.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: Routes.home, builder: (_, _) => const Scaffold(body: Text('home-page'))),
        GoRoute(path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
        GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
      ],
    );
    final List<Override> overrides = [
      authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
      settingsProvider.overrideWith(() => FixedSettings(settings)),
      programRepositoryProvider.overrideWithValue(programs),
      planCacheProvider.overrideWithValue(cache),
      exerciseRepositoryProvider.overrideWithValue(exercises),
      sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
      scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository()),
      syncServiceProvider.overrideWithValue(NoopSyncService()),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)), // 2026-11-26 목요일
      deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
          darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          themeMode: mode,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder _field(String id) => find.byKey(ValueKey('start-$id'));
String _text(WidgetTester t, String id) => t.widget<TextField>(_field(id)).controller!.text;

/// TM·작업 무게 칸은 기본이 1RM 입력이라, 정확한 무게를 넣는 테스트는 '직접 입력'으로 바꾼다(토글이라 한 번만).
Future<void> _direct(WidgetTester tester, String id) async {
  await tester.ensureVisible(find.byKey(ValueKey('start-direct-$id')));
  await tester.tap(find.byKey(ValueKey('start-direct-$id')));
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('start-submit')));
  await tester.tap(find.byKey(const Key('start-submit')));
  await tester.pumpAndSettle();
}

/// 일정 카드는 처음부터 펼쳐져 있다(시작일을 바로 고르게). 접혀 있을 때만 펼친다.
Future<void> _openSchedule(WidgetTester tester) async {
  if (find.byKey(const Key('start-date')).evaluate().isEmpty) {
    await tester.ensureVisible(find.text('일정'));
    await tester.tap(find.text('일정'));
  }
  await tester.pumpAndSettle();
}

void main() {
  group('첫 운동', () {
    testWidgets('날짜와 그날 종목만 보이고, 밀기·날짜 고정 모두 첫째 날 요일에 맞춘다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      // 첫째 날이 월요일이라 밀기도 다음 월요일(30일)부터(instance-weekdays.md 10절)
      expect(find.text('첫 운동 · 11월 30일(월)'), findsOneWidget);
      expect(find.text('Workout A · 스쿼트 · 벤치프레스'), findsOneWidget);
      // 세트·무게 미리보기는 없다
      expect(find.textContaining('5×5'), findsNothing);
      await _openSchedule(tester);
      await tester.tap(find.text('날짜 고정'));
      await tester.pumpAndSettle();
      // 첫째 날이 월요일이라 다음 월요일(30일)부터
      expect(find.text('첫 운동 · 11월 30일(월)'), findsOneWidget);
    });
  });

  testWidgets('시작일: 해를 넘긴 날짜(다음 해 1월 4일)도 고를 수 있다', (tester) async {
    // 2026-12-29 신고: 시작일 달력에서 1월 4일이 비활성. 끝 날짜가 다음 해 1월 1일로 잡혀 있었다.
    final env = _Env();
    await env.pump(tester, Routes.programStart('p-tpl'));
    await _openSchedule(tester);
    await tester.ensureVisible(find.byKey(const Key('start-date')));
    await tester.tap(find.byKey(const Key('start-date')));
    await tester.pumpAndSettle();
    // 오늘은 2026-11-26. 다음 달로 두 번 넘겨 2027년 1월
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('다음 달'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1월 4일'), findsWidgets);
  });

  group('시작 무게', () {
    testWidgets('제안 미리 채움, 출처 칩·근거, 빈 필수칸이 있어도 버튼은 눌리고 그 칸을 보여 준다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      // 기본은 1RM 칸: 측정 1RM(120)이 미리 채워진다. 제안 시작 무게(100)는 직접 입력으로 바꾸면 보인다.
      expect(_text(tester, 'TM:squat'), '120');
      expect(find.byKey(const Key('start-source-TM:squat')), findsOneWidget);
      expect(find.textContaining('최근 측정 1RM 120 kg'), findsOneWidget);
      expect(find.text('1개 입력 필요'), findsOneWidget);
      final btn = tester.widget<FilledButton>(find.byKey(const Key('start-submit')));
      expect(btn.onPressed, isNotNull);
      await _submit(tester);
      expect(env.programs.instances, isEmpty);
      expect(find.text('무게를 입력해 주세요'), findsOneWidget);
      expect(find.text('벤치프레스 무게를 넣어 주세요'), findsWidgets); // 카드 요약과 아래 막대
      // 빠진 칸으로 초점이 간다
      final focus = tester.widget<TextField>(_field('WORKING:bench')).focusNode!;
      expect(focus.hasFocus, isTrue);
      // 입력하면 요약·칩만 바뀐다(1RM 칸에 넣으면 시작 무게는 1RM×80%)
      await tester.enterText(_field('WORKING:bench'), '75');
      await tester.pump();
      expect(find.text('2개 준비됨'), findsOneWidget);
    });

    testWidgets('접힌 카드에 빠진 칸이 있으면 펼친다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.tap(find.text('시작 무게').first);
      await tester.pumpAndSettle();
      expect(_field('WORKING:bench'), findsNothing);
      await _submit(tester);
      expect(_field('WORKING:bench'), findsOneWidget);
      expect(find.text('무게를 입력해 주세요'), findsOneWidget);
    });

    testWidgets('+5/-5 · +0.5/+1 즉시 가감, 제안대로·10% 가볍게', (tester) async {
      final env = _Env(rounding: 5);
      await env.pump(tester, Routes.programStart('p-tpl'));
      // 기본(1RM 칸)에서는 가감이 1RM 칸에 적용된다
      await tester.tap(find.byKey(const Key('start-p5-TM:squat')));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '125');
      await _direct(tester, 'TM:squat');
      // 직접 입력: 시작 무게(제안 100)에 적용
      await tester.tap(find.text('제안대로'));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '100');
      await tester.tap(find.byKey(const Key('start-p5-TM:squat')));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '105');
      await tester.tap(find.text('제안대로'));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '100');
      await tester.tap(find.text('10% 가볍게'));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '90');
      await tester.tap(find.byKey(const Key('start-m5-TM:squat')));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '85');
      await tester.tap(find.byKey(const Key('start-p0.5-TM:squat')));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '85.5');
      await tester.tap(find.byKey(const Key('start-m1-TM:squat')));
      await tester.pump();
      expect(_text(tester, 'TM:squat'), '84.5');
    });

    testWidgets('제안과 40% 넘게 다르면 확인 문구', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, 'TM:squat');
      await tester.enterText(_field('TM:squat'), '140');
      await tester.pump();
      expect(find.byKey(const Key('start-far-TM:squat')), findsNothing);
      await tester.enterText(_field('TM:squat'), '141');
      await tester.pump();
      // 1RM(120)의 97% 이상이면 '1RM을 넣은 것 같다' 경고가 '제안과 다름'보다 먼저 뜬다.
      expect(find.byKey(const Key('start-near1rm-TM:squat')), findsOneWidget);
      await tester.enterText(_field('TM:squat'), '55');
      await tester.pump();
      expect(find.byKey(const Key('start-far-TM:squat')), findsOneWidget);
      expect(find.text('제안(100 kg)과 많이 달라요. 맞는지 확인해 주세요'), findsOneWidget);
      await tester.enterText(_field('TM:squat'), '60');
      await tester.pump();
      expect(find.byKey(const Key('start-far-TM:squat')), findsNothing);
    });

    testWidgets('1RM 칸(기본)에 1RM을 넣으면 1RM×80%가 결과 줄에 보이고 그 값으로 시작한다', (tester) async {
      final env = _Env();
      env.programs.suggestions['p-tpl'] = const [
        SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, oneRmSource: OneRmSource.MEASURED, suggestedKg: 110),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING, oneRmKg: 104, oneRmSource: OneRmSource.MEASURED, suggestedKg: 82.5, percent: 0.8),
      ];
      await env.pump(tester, Routes.programStart('p-tpl'));
      // 기본(1RM 칸): 1RM이 미리 채워지고 결과 줄에 시작 무게가 보인다
      expect(_text(tester, 'WORKING:bench'), '104');
      await tester.enterText(_field('WORKING:bench'), '104');
      await tester.pump();
      // 104 × 0.8 = 83.2 → 2.5 단위 82.5
      expect(find.text('→ 시작 무게 82.5 kg (1RM의 80%)로 시작해요'), findsOneWidget);
      expect(find.byKey(const Key('start-near1rm-WORKING:bench')), findsNothing);
      await _submit(tester);
      expect(env.programs.instances.values.single.state.working, {'bench': 82.5});
    });

    testWidgets('보조 무게 종목(어시스트)은 1RM×비율 없이 넣은 보조 무게 그대로 시작한다', (tester) async {
      // 2026-12-28 실사용: 어시스트 풀업 1RM 15 → "시작 무게 12.5 (1RM의 80%)"로 더 힘든 값이 나왔다.
      // 서버는 보조 종목에 percent 를 주지 않는다(사고 상태 그대로).
      final env = _Env(settings: const Settings(exerciseWeightMeanings: {'ex-bench': 'ASSISTED'}));
      env.programs.suggestions['p-tpl'] = const [
        SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, oneRmSource: OneRmSource.MEASURED, suggestedKg: 110),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING),
      ];
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.text('보조 무게'), findsOneWidget);
      expect(find.byKey(const ValueKey('start-direct-WORKING:bench')), findsNothing);
      expect(find.byKey(const ValueKey('start-calc-WORKING:bench')), findsNothing);
      await tester.enterText(_field('WORKING:bench'), '15');
      await tester.pump();
      expect(find.textContaining('1RM의 80%'), findsNothing);
      expect(find.textContaining('보조 무게는 적을수록 힘들어요'), findsOneWidget);
      await _submit(tester);
      expect(env.programs.instances.values.single.state.working, {'bench': 15.0});
    });

    testWidgets('직접 입력에 1RM을 넣으면 경고하고, 제안이 있어도 1RM(횟수 1)으로 계산할 수 있다', (tester) async {
      final env = _Env();
      env.programs.suggestions['p-tpl'] = const [
        SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, oneRmSource: OneRmSource.MEASURED, suggestedKg: 110),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING, oneRmKg: 104, oneRmSource: OneRmSource.MEASURED, suggestedKg: 82.5, percent: 0.8),
      ];
      await env.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, 'WORKING:bench');
      await _direct(tester, 'TM:squat');
      expect(find.text('첫 본세트에 실제로 들 무게예요(1RM 아님)'), findsOneWidget);
      expect(find.text('보통 1RM의 90%예요(1RM 아님)'), findsOneWidget);
      await tester.enterText(_field('WORKING:bench'), '104');
      await tester.pump();
      expect(find.byKey(const Key('start-near1rm-WORKING:bench')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('start-calc-WORKING:bench')));
      await tester.tap(find.byKey(const Key('start-calc-WORKING:bench')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('start-calc-w-WORKING:bench')), '104');
      await tester.enterText(find.byKey(const Key('start-calc-r-WORKING:bench')), '1');
      await tester.tap(find.byKey(const Key('start-calc-ok-WORKING:bench')));
      await tester.pumpAndSettle();
      // 104 × 0.8 = 83.2 → 2.5 단위 82.5
      expect(_text(tester, 'WORKING:bench'), '82.5');
      expect(find.byKey(const Key('start-near1rm-WORKING:bench')), findsNothing);
    });

    testWidgets('제안이 없으면 든 무게×횟수로 계산(Epley, 12회 이하)하고 빈 봉으로 채울 수 있다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.tap(find.byKey(const Key('start-calc-WORKING:bench')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('start-calc-w-WORKING:bench')), '60');
      await tester.enterText(find.byKey(const Key('start-calc-r-WORKING:bench')), '13');
      await tester.tap(find.byKey(const Key('start-calc-ok-WORKING:bench')));
      await tester.pumpAndSettle();
      expect(find.text('무게와 횟수(12회 이하)를 넣어 주세요'), findsOneWidget);
      expect(_text(tester, 'WORKING:bench'), '');
      await tester.enterText(find.byKey(const Key('start-calc-r-WORKING:bench')), '5');
      await tester.tap(find.byKey(const Key('start-calc-ok-WORKING:bench')));
      await tester.pumpAndSettle();
      // 기본(1RM 칸): 60×(1+5/30)=70이 1RM 칸에 들어가고, 시작 무게는 70×80%=56 → 2.5 단위 55
      expect(_text(tester, 'WORKING:bench'), '70');
      expect(find.text('→ 시작 무게 55 kg (1RM의 80%)로 시작해요'), findsOneWidget);

      await tester.enterText(_field('WORKING:bench'), '');
      await tester.pump();
      await tester.tap(find.byKey(const Key('start-fill-bar')));
      await tester.pump();
      // 빈 봉 20 kg가 시작 무게로 들어가고 1RM 칸은 역산(20/0.8=25)
      expect(_text(tester, 'WORKING:bench'), '25');

      // 직접 입력: 같은 계산이 1RM×80%를 시작 무게 칸에 넣고 근거 문구를 보인다
      await _direct(tester, 'WORKING:bench');
      expect(_text(tester, 'WORKING:bench'), '20');
      await tester.ensureVisible(find.byKey(const Key('start-calc-WORKING:bench')));
      await tester.tap(find.byKey(const Key('start-calc-WORKING:bench')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('start-calc-w-WORKING:bench')), '60');
      await tester.enterText(find.byKey(const Key('start-calc-r-WORKING:bench')), '5');
      await tester.tap(find.byKey(const Key('start-calc-ok-WORKING:bench')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'WORKING:bench'), '55');
      expect(find.text('1RM 약 70 kg × 80%로 넣었어요'), findsOneWidget);
    });

    testWidgets('optional 칸은 접힌 묶음에 있고 비워도 시작되며 요청에서 빠진다', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-opt'));
      // 주 종목(필수: bench)이 위, optional(squat)은 접힘
      expect(_field('TM:bench'), findsOneWidget);
      expect(_field('WORKING:squat'), findsNothing);
      await tester.tap(find.byKey(const Key('start-optional-toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('비워두면 첫 운동 기록으로 정합니다'), findsOneWidget);
      await _submit(tester);
      final i = env.programs.instances.values.single;
      expect(i.state.tm, {'bench': 80});
      expect(i.state.working, isEmpty);
    });

    testWidgets('kg로 저장하고 인스턴스 화면으로 이동', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, 'TM:squat');
      await _direct(tester, 'WORKING:bench');
      await tester.enterText(_field('WORKING:bench'), '60');
      await tester.pump();
      await _submit(tester);
      final i = env.programs.instances.values.single;
      expect(i.state.tm, {'squat': 100});
      expect(i.state.working, {'bench': 60});
      expect(i.startDate, DateTime(2026, 11, 26));
      expect(i.skipPolicy, SkipPolicy.SHIFT);
      expect(find.byKey(const Key('instance-menu')), findsOneWidget);
    });

    testWidgets('1RM을 넣으면 TM·작업 무게는 1RM×비율을 원판 단위로 반올림해 저장', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.enterText(_field('TM:squat'), '120');
      await tester.enterText(_field('WORKING:bench'), '104');
      await tester.pump();
      // 120×0.9=108 → 107.5, 104×0.8=83.2 → 82.5
      expect(find.text('→ 기준 무게 107.5 kg (1RM의 90%)로 시작해요'), findsOneWidget);
      expect(find.text('→ 시작 무게 82.5 kg (1RM의 80%)로 시작해요'), findsOneWidget);
      await _submit(tester);
      final i = env.programs.instances.values.single;
      expect(i.state.tm, {'squat': 107.5});
      expect(i.state.working, {'bench': 82.5});
    });

    testWidgets('lb 입력은 kg로 변환해 저장', (tester) async {
      final env = _Env(settings: const Settings(exerciseUnits: {'ex-squat': WeightUnit.LB, 'ex-bench': WeightUnit.LB}));
      await env.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, 'TM:squat');
      await _direct(tester, 'WORKING:bench');
      expect(_text(tester, 'TM:squat'), '220.5');
      await tester.enterText(_field('TM:squat'), '225');
      await tester.enterText(_field('WORKING:bench'), '135');
      await tester.pump();
      await _submit(tester);
      final i = env.programs.instances.values.single;
      expect(i.state.tm['squat'], closeTo(102.06, 0.001));
      expect(i.state.working['bench'], closeTo(61.23, 0.001));
    });

    testWidgets('출처를 모르는 값(null)이어도 칩·근거 없이 그려진다', (tester) async {
      final env = _Env();
      env.programs.suggestions['p-tpl'] = const [
        SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, suggestedKg: 100),
        SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING, suggestedKg: 60),
      ];
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('start-source-TM:squat')), findsNothing);
      expect(find.textContaining('1RM 120'), findsNothing); // 근거 줄 없음(입력 안내·계산 링크의 '1RM' 글자는 별개)
      await _submit(tester);
      expect(env.programs.instances.values.single.state.tm, {'squat': 100});
    });

    testWidgets('400 VALIDATION_FAILED details를 칸 옆에 보여준다', (tester) async {
      final env = _Env();
      env.programs.startError = const ApiException(
        statusCode: 400,
        code: 'VALIDATION_FAILED',
        message: 'bad',
        details: [(path: '/working/bench', message: '너무 가벼워요')],
      );
      await env.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, 'WORKING:bench');
      await tester.enterText(_field('WORKING:bench'), '1');
      await tester.pump();
      await _submit(tester);
      expect(find.text('너무 가벼워요'), findsOneWidget);
      expect(find.text('입력값을 확인해 주세요'), findsOneWidget);
      expect(env.programs.instances, isEmpty);
    });
  });

  group('일정', () {
    testWidgets('요일이 없는 프로그램은 날짜 고정 비활성, 있으면 선택해서 저장', (tester) async {
      bool fixedEnabled() => tester
          .widget<SegmentedButton<SkipPolicy>>(find.byKey(const Key('start-skip-policy')))
          .segments
          .firstWhere((s) => s.value == SkipPolicy.FIXED_DATE)
          .enabled;
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-noday'));
      await _openSchedule(tester);
      expect(fixedEnabled(), isFalse);
      expect(find.textContaining('요일이 정해져 있지 않아'), findsWidgets);
      expect(find.text('첫 운동 · 11월 26일(목)'), findsOneWidget);

      final env2 = _Env();
      await env2.pump(tester, Routes.programStart('p-tpl'));
      await _openSchedule(tester);
      expect(fixedEnabled(), isTrue);
      await tester.enterText(_field('WORKING:bench'), '60');
      await tester.tap(find.text('날짜 고정'));
      await tester.pump();
      await _submit(tester);
      expect(env2.programs.instances.values.single.skipPolicy, SkipPolicy.FIXED_DATE);
    });

    testWidgets('접힌 요약 한 줄: 시작일·요일·방식', (tester) async {
      final env = _Env();
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.text('오늘부터 · 월·목 · 다음 날로 밀기'), findsOneWidget);
    });

    testWidgets('요일 줄에 다른 진행 중 프로그램의 요일이 겹치면 칩과 표시', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other'); // 목·토
      await env.pump(tester, Routes.programStart('p-tpl')); // 월·목
      expect(find.text('1일 겹침'), findsOneWidget);
      await _openSchedule(tester);
      expect(find.byKey(const Key('start-weekdays')), findsOneWidget);
      expect(find.bySemanticsLabel('목요일, 두 프로그램이 겹침'), findsOneWidget);
      expect(find.bySemanticsLabel('월요일, 이 프로그램 운동일'), findsOneWidget);
      expect(find.bySemanticsLabel('토요일, 다른 진행 중 프로그램 있음'), findsOneWidget);
      // 기존 것 일시정지를 고르면 그 요일은 겹치지 않는다
      await tester.tap(find.text('기존 것 일시정지'));
      await tester.pumpAndSettle();
      expect(find.text('1일 겹침'), findsNothing);
    });
  });

  group('겹침 알림', () {
    testWidgets('겹치지 않으면 알림이 없다', (tester) async {
      final env = _Env();
      env.programs.instances['i-f'] = _inst('i-f', 'p-free'); // 화·금
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.byKey(const Key('start-overlap')), findsNothing);
    });

    testWidgets('요일이 겹치면 알리고, 기본은 같이 진행(일시정지 안 함)', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other');
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.text('진행 중인 "진행 i-o" 프로그램과 목요일이 겹쳐요'), findsOneWidget);
      expect(find.text('두 프로그램이 따로 진행돼요. 무게는 프로그램마다 따로 관리돼요.'), findsOneWidget);
      await tester.enterText(_field('WORKING:bench'), '60');
      await _submit(tester);
      expect(env.programs.instances['i-o']!.status, InstanceStatus.ACTIVE);
      expect(env.programs.instances.length, 2);
    });

    testWidgets('같은 프로그램 중복 시작도 알린다', (tester) async {
      final env = _Env();
      env.programs.instances['i-s'] = _inst('i-s', 'p-tpl');
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.text('"진행 i-s" 프로그램이 이미 진행 중이에요'), findsOneWidget);
    });

    group('같은 프로그램 중복 시작 확인창', () {
      Future<_Env> setup(WidgetTester tester) async {
        final env = _Env();
        env.programs.instances['i-s'] = _inst('i-s', 'p-tpl');
        await env.pump(tester, Routes.programStart('p-tpl'));
        await tester.enterText(_field('WORKING:bench'), '60');
        await _submit(tester);
        expect(find.byKey(const Key('dup-start-dialog')), findsOneWidget);
        expect(find.text('이미 진행 중인 프로그램이에요'), findsOneWidget);
        expect(find.textContaining('2026-11-01'), findsOneWidget);
        return env;
      }

      testWidgets('취소하면 시작하지 않는다', (tester) async {
        final env = await setup(tester);
        await tester.tap(find.byKey(const Key('dup-start-cancel')));
        await tester.pumpAndSettle();
        expect(env.programs.instances.length, 1);
        expect(env.programs.instances['i-s']!.status, InstanceStatus.ACTIVE);
      });

      testWidgets('같이 진행: 새로 시작하고 기존 것은 그대로', (tester) async {
        final env = await setup(tester);
        await tester.tap(find.byKey(const Key('dup-start-together')));
        await tester.pumpAndSettle();
        expect(env.programs.instances.length, 2);
        expect(env.programs.instances['i-s']!.status, InstanceStatus.ACTIVE);
      });

      testWidgets('기존 진행 끝내고 시작: 새로 시작하고 기존 것은 FINISHED', (tester) async {
        final env = await setup(tester);
        await tester.tap(find.byKey(const Key('dup-start-end-old')));
        await tester.pumpAndSettle();
        expect(env.programs.instances.length, 2);
        expect(env.programs.instances['i-s']!.status, InstanceStatus.FINISHED);
      });
    });

    testWidgets('기존 것 일시정지: 시작 성공 뒤에 겹치는 기존 인스턴스만 일시정지', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other');
      env.programs.instances['i-f'] = _inst('i-f', 'p-free');
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.tap(find.text('기존 것 일시정지'));
      await tester.pumpAndSettle();
      expect(find.text('기존 프로그램은 일시정지하고 이 프로그램만 진행해요. 기록과 무게는 그대로 남아요.'), findsOneWidget);
      await tester.enterText(_field('WORKING:bench'), '60');
      await _submit(tester);
      expect(env.programs.instances['i-o']!.status, InstanceStatus.PAUSED);
      expect(env.programs.instances['i-f']!.status, InstanceStatus.ACTIVE);
      expect(env.programs.instances.length, 3);
    });

    testWidgets('시작이 실패하면 기존 것은 그대로', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other');
      env.programs.startError = const ApiException(statusCode: 500, code: 'X', message: '서버 오류');
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.tap(find.text('기존 것 일시정지'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('WORKING:bench'), '60');
      await _submit(tester);
      expect(env.programs.instances['i-o']!.status, InstanceStatus.ACTIVE);
      expect(env.programs.instances.length, 1);
      expect(find.text('서버 오류'), findsOneWidget);
    });

    testWidgets('일시정지가 실패해도 시작은 유지하고 알린다', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other');
      env.programs.patchError = const ApiException(statusCode: 500, code: 'X', message: 'no');
      await env.pump(tester, Routes.programStart('p-tpl'));
      await tester.tap(find.text('기존 것 일시정지'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('WORKING:bench'), '60');
      await _submit(tester);
      expect(env.programs.instances.length, 2);
      expect(find.textContaining('일시정지하지 못했어요'), findsOneWidget);
    });

    testWidgets('이미 일시정지된 것은 선택 없이 안내만', (tester) async {
      final env = _Env();
      env.programs.instances['i-o'] = _inst('i-o', 'p-other', status: InstanceStatus.PAUSED);
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.byKey(const Key('start-keep')), findsNothing);
      expect(find.text('일시정지된 프로그램이에요. 그대로 두고 새로 시작해요.'), findsOneWidget);
      // 일시정지된 것은 요일 줄에도 표시하지 않는다
      expect(find.text('1일 겹침'), findsNothing);
    });
  });

  group('오프라인', () {
    testWidgets('연결이 없으면 안내와 다시 시도', (tester) async {
      final env = _Env();
      env.programs.getError = const ApiException(statusCode: 0, code: 'NETWORK', message: 'x');
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.byKey(const Key('start-offline')), findsOneWidget);
      expect(find.textContaining('서버에 연결해야'), findsOneWidget);
      env.programs.getError = null;
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('start-submit')), findsOneWidget);
    });
  });

  group('레이아웃', () {
    for (final (name, mode, scale) in [
      ('라이트 1.0', ThemeMode.light, 1.0),
      ('다크 1.3', ThemeMode.dark, 1.3),
      ('다크 2.0', ThemeMode.dark, 2.0),
    ]) {
      testWidgets('360×780 $name: 넘침 없음(겹침·일정·계산 펼침)', (tester) async {
        final env = _Env();
        env.programs.instances['i-o'] = _inst('i-o', 'p-other');
        await env.pump(tester, Routes.programStart('p-tpl'), size: const Size(360, 780), textScale: scale, mode: mode);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const Key('start-calc-WORKING:bench')));
        await tester.tap(find.byKey(const Key('start-calc-WORKING:bench')));
        await tester.pumpAndSettle();
        await _openSchedule(tester);
        await tester.ensureVisible(find.byKey(const Key('start-weekdays')));
        await tester.pumpAndSettle();
        await _submit(tester); // 빠진 칸 오류 표시까지
        expect(tester.takeException(), isNull);
        // 아이콘 버튼은 tooltip, 가감 버튼은 높이 40 이상(가운데 배치 한 줄이라 폭은 좁다)
        for (final b in tester.widgetList<IconButton>(find.byType(IconButton))) {
          expect(b.tooltip, isNotNull);
        }
        for (final k in ['start-p5-TM:squat', 'start-m5-TM:squat']) {
          final f = find.byKey(Key(k));
          if (f.evaluate().isEmpty) continue;
          expect(tester.getSize(f).height, greaterThanOrEqualTo(40));
        }
      });
    }
  });

  group('다른 종목에서 유추(v1.2)', () {
    const id = 'WORKING:bench';
    Finder link() => find.byKey(const Key('start-infer-$id'));
    String note(WidgetTester t) => t.widget<Text>(find.byKey(const Key('start-infer-note-$id'))).data!;

    Future<void> open(WidgetTester tester) async {
      await tester.ensureVisible(link());
      await tester.tap(link());
      await tester.pumpAndSettle();
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    _Env env({double? ratio = 0.8, Settings settings = const Settings()}) {
      final e = _Env(settings: settings);
      e.programs.inferenceCandidatesBy['ex-bench'] = [
        InferenceCandidate(exerciseId: 'ex-squat', oneRmKg: 100, oneRmSource: OneRmSource.ESTIMATED, suggestedRatio: ratio),
      ];
      return e;
    }

    testWidgets('제안 비율이 미리 채워지고, 적용하면 1RM 칸·시작 무게·근거가 채워지며 그 값으로 시작한다', (tester) async {
      final e = env();
      await e.pump(tester, Routes.programStart('p-tpl'));
      await open(tester);
      expect(find.text('1RM 100 kg · 기록 추정'), findsOneWidget);
      await tapKey(tester, 'infer-cand-ex-squat');
      expect(tester.widget<TextField>(find.byKey(const Key('infer-ratio'))).controller!.text, '80');
      expect(find.byKey(const Key('infer-pct-80')), findsNothing);
      expect(find.text('유추 1RM = 스쿼트 1RM 100 kg × 80% = 80 kg'), findsOneWidget);
      await tapKey(tester, 'sheet-submit');

      expect(_text(tester, id), '80');
      expect(find.textContaining('65 kg (1RM의 80%)'), findsOneWidget);
      expect(note(tester), '스쿼트 1RM 100 kg × 80%로 유추했어요');
      expect(
        find.descendant(of: find.byKey(const Key('start-source-$id')), matching: find.text('다른 종목에서 유추')),
        findsOneWidget,
      );
      await _submit(tester);
      expect(e.programs.instances.values.single.state.working['bench'], 65.0);
    });

    testWidgets('직접 입력 중에 적용하면 1RM 입력으로 돌아가고, 고쳐 쓸 수 있다', (tester) async {
      final e = env();
      await e.pump(tester, Routes.programStart('p-tpl'));
      await _direct(tester, id);
      await tester.enterText(_field(id), '65');
      await open(tester);
      await tapKey(tester, 'infer-cand-ex-squat');
      await tapKey(tester, 'sheet-submit');
      expect(_text(tester, id), '80');
      expect(find.textContaining('65 kg (1RM의 80%)'), findsOneWidget);
      await tester.enterText(_field(id), '100');
      await tester.pump();
      expect(find.textContaining('80 kg (1RM의 80%)'), findsOneWidget);
      await _submit(tester);
      expect(e.programs.instances.values.single.state.working['bench'], 80.0);
    });

    testWidgets('비율이 없으면 빠른 선택으로 고르고, 범위 밖이면 적용할 수 없다', (tester) async {
      final e = env(ratio: null);
      await e.pump(tester, Routes.programStart('p-tpl'));
      await open(tester);
      await tapKey(tester, 'infer-cand-ex-squat');
      bool enabled() => tester.widget<FilledButton>(find.byKey(const Key('sheet-submit'))).onPressed != null;
      expect(tester.widget<TextField>(find.byKey(const Key('infer-ratio'))).controller!.text, '');
      expect(enabled(), isFalse);
      await tester.enterText(find.byKey(const Key('infer-ratio')), '301');
      await tester.pump();
      expect(find.text('1~300% 사이로 입력해 주세요'), findsOneWidget);
      expect(enabled(), isFalse);
      await tapKey(tester, 'infer-pct-70');
      expect(find.text('유추 1RM = 스쿼트 1RM 100 kg × 70% = 70 kg'), findsOneWidget);
      await tapKey(tester, 'sheet-submit');
      expect(_text(tester, id), '70');
      expect(note(tester), '스쿼트 1RM 100 kg × 70%로 유추했어요');
    });

    testWidgets('후보가 없으면 안내만 보인다', (tester) async {
      final e = _Env();
      await e.pump(tester, Routes.programStart('p-tpl'));
      await open(tester);
      expect(find.text('기록이나 1RM이 있는 종목이 아직 없어요'), findsOneWidget);
      expect(find.byKey(const Key('infer-ratio')), findsNothing);
    });

    testWidgets('불러오기에 실패하면 다시 시도할 수 있다', (tester) async {
      final e = env();
      e.programs.candidatesError = StateError('offline');
      await e.pump(tester, Routes.programStart('p-tpl'));
      await open(tester);
      expect(find.byKey(const Key('infer-retry')), findsOneWidget);
      e.programs.candidatesError = null;
      await tapKey(tester, 'infer-retry');
      expect(find.byKey(const Key('infer-cand-ex-squat')), findsOneWidget);
    });

    testWidgets('보조 무게 종목에는 버튼이 없다', (tester) async {
      final e = env(settings: const Settings(exerciseWeightMeanings: {'ex-bench': 'ASSISTED'}));
      await e.pump(tester, Routes.programStart('p-tpl'));
      expect(link(), findsNothing);
    });

    testWidgets('360×780 글자 1.3: 버튼·시트·근거 줄이 넘치지 않는다', (tester) async {
      final e = env();
      await e.pump(tester, Routes.programStart('p-tpl'), size: const Size(360, 780), textScale: 1.3);
      await open(tester);
      await tapKey(tester, 'infer-cand-ex-squat');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'sheet-submit');
      expect(find.byKey(const Key('start-infer-note-$id')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('출처 라벨(body-strength)', () {
    testWidgets('환산은 환산 칩, 서버 유추는 회색 유추 칩과 기준 종목·비율 근거 문구', (tester) async {
      final env = _Env();
      env.programs.suggestions['p-tpl'] = const [
        SuggestItem(
          key: 'squat',
          exerciseId: 'ex-squat',
          needs: SuggestNeeds.TM,
          oneRmKg: 120,
          oneRmSource: OneRmSource.CALCULATED,
          suggestedKg: 108,
        ),
        SuggestItem(
          key: 'bench',
          exerciseId: 'ex-bench',
          needs: SuggestNeeds.WORKING,
          oneRmKg: 80,
          oneRmSource: OneRmSource.INFERRED,
          suggestedKg: 60,
          inferredFrom: 'ex-squat',
          inferenceRatio: 0.8,
        ),
      ];
      await env.pump(tester, Routes.programStart('p-tpl'));
      expect(find.descendant(of: find.byKey(const Key('start-source-TM:squat')), matching: find.text('환산')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const Key('start-source-WORKING:bench')), matching: find.text('다른 종목에서 유추')),
        findsOneWidget,
      );
      // 기준 1RM = 80 ÷ 0.8 = 100
      expect(find.text('스쿼트 1RM 100 kg × 80%로 유추했어요'), findsOneWidget);
      expect(find.textContaining('환산 1RM'), findsOneWidget);
    });
  });
}
