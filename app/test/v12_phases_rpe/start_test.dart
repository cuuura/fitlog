// v1.2 2차: 맞추기 화면의 '기간·단계'·'RPE' 카드. 기본값 통과, 고른 값, 단계 목록, 기준 1RM 입력.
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

Program _prog(String id, String name, {Map<String, Object?> extra = const {}, bool builtIn = true}) => Program(
  id: id,
  name: name,
  builtIn: builtIn,
  dayCount: 2,
  definition: {
    'schemaVersion': 1,
    'name': name,
    'lifts': {
      'squat': {'exercise': {'id': 'ex-squat'}},
      'bench': {'exercise': {'id': 'ex-bench'}},
    },
    'days': [
      for (final (i, k) in ['A', 'B'].indexed)
        {
          'key': k,
          'name': '$k 날',
          'exercises': [
            {'lift': i == 0 ? 'squat' : 'bench', 'sets': [{'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}}]},
          ],
        },
    ],
    ...extra,
  },
);

class _Repo extends MemoryProgramRepository {
  final starts = <StartInstance>[];
  @override
  Future<Instance> startInstance(StartInstance start) {
    starts.add(start);
    return super.startInstance(start);
  }
}

class _Env {
  _Env() {
    programs.programs['plain'] = _prog('plain', '평범');
    programs.suggestions['plain'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, suggestedKg: 100),
    ];
    programs.programs['phased'] = _prog(
      'phased',
      '블록',
      extra: {
        'phases': [
          {'key': 'hyp', 'name': '근비대', 'weeks': 4, 'days': ['A']},
          {'key': 'str', 'name': '근력', 'weeks': 3, 'days': ['B']},
        ],
      },
    );
    programs.suggestions['phased'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, suggestedKg: 100),
    ];
    programs.programs['rpe'] = _prog('rpe', 'RPE 상하체');
    programs.suggestions['rpe'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.E1RM, suggestedKg: 140, oneRmKg: 140, oneRmSource: OneRmSource.MEASURED),
      SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.TM, suggestedKg: 80),
      SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.E1RM, suggestedKg: 90, oneRmKg: 90, oneRmSource: OneRmSource.ESTIMATED),
    ];
    programs.programs['timed'] = _prog('timed', '12주', extra: {'durationWeeks': 12});
    programs.suggestions['timed'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, suggestedKg: 100),
    ];
    programs.programs['mine'] = _prog('mine', '내 다음 프로그램', builtIn: false);
  }

  final programs = _Repo();
  final exercises = MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트'), _ex('ex-bench', '벤치프레스')]);

  Future<void> pump(WidgetTester tester, String id) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/programs/$id/start',
      routes: [
        GoRoute(path: Routes.home, builder: (_, _) => const Scaffold(body: Text('home-page'))),
        GoRoute(path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
        GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
          settingsProvider.overrideWith(() => FixedSettings(const Settings())),
          programRepositoryProvider.overrideWithValue(programs),
          planCacheProvider.overrideWithValue(MemoryPlanCache(programs)),
          exerciseRepositoryProvider.overrideWithValue(exercises),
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
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester) => _tap(tester, find.byKey(const Key('start-submit')));

Future<void> _debounce(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('기본값 통과: 안 건드리면 시작·preview 요청에 새 필드가 없다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'plain');
    // 카드는 있고, 접힌 요약은 '계속 진행'
    expect(find.byKey(const Key('start-period-card')), findsOneWidget);
    expect(find.byKey(const Key('start-rpe-card')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('start-period-card')), matching: find.text('계속 진행')), findsOneWidget);
    await _debounce(tester);
    for (final r in env.programs.previewRequests) {
      final j = r.toJson();
      expect(['e1rm', 'durationWeeks', 'onEnd'].any(j.containsKey), isFalse);
    }
    await _submit(tester);
    expect(env.programs.starts, hasLength(1));
    final j = env.programs.starts.single.toJson();
    expect(['e1rm', 'durationWeeks', 'onEnd'].any(j.containsKey), isFalse);
  });

  testWidgets('N주 후 선택: 스테퍼로 고른 기간과 끝 동작이 preview·시작 요청에 실린다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'plain');
    await _tap(tester, find.byKey(const Key('start-period-card')));
    // 끝 동작은 N주를 고르기 전엔 보이지 않는다
    expect(find.byKey(const Key('start-onend')), findsNothing);
    await _tap(tester, find.descendant(of: find.byKey(const Key('start-period-mode')), matching: find.text('N주 후')));
    expect(find.byKey(const Key('start-weeks-value')), findsOneWidget);
    expect(find.text('12주'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('start-weeks-up')));
    await _tap(tester, find.byKey(const Key('start-weeks-up')));
    expect(find.text('14주'), findsOneWidget);
    // 기본 끝 동작(끝내기)을 그대로 두면 onEnd는 안 보낸다
    await _debounce(tester);
    expect(env.programs.previewRequests.last.durationWeeks, 14);
    expect(env.programs.previewRequests.last.onEnd, isNull);
    // 다시 처음부터로 바꾸면 보낸다
    await _tap(tester, find.descendant(of: find.byKey(const Key('start-onend')), matching: find.text('다시 처음부터')));
    expect(find.byKey(const Key('start-period-summary')), findsOneWidget);
    expect(find.text('14주 · 끝나면 다시 처음부터'), findsOneWidget);
    await _debounce(tester);
    expect(env.programs.previewRequests.last.onEnd!.type, OnEndType.REPEAT);
    await _submit(tester);
    final s = env.programs.starts.single;
    expect(s.durationWeeks, 14);
    expect(s.onEnd!.type, OnEndType.REPEAT);
    expect(s.toJson()['onEnd'], {'type': 'REPEAT'});
  });

  testWidgets('4주 아래·52주 위로는 못 간다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'plain');
    await _tap(tester, find.byKey(const Key('start-period-card')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('start-period-mode')), matching: find.text('N주 후')));
    for (var i = 0; i < 10; i++) {
      final f = find.byKey(const Key('start-weeks-down'));
      if (tester.widget<IconButton>(f).onPressed == null) break;
      await tester.tap(f);
      await tester.pump();
    }
    expect(find.text('4주'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('start-weeks-down'))).onPressed, isNull);
  });

  testWidgets('단계가 있는 정의: 단계 목록·합계가 보이고 기간은 보내지 않는다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'phased');
    expect(find.text('2단계 · 7주 · 끝나면 다시 처음부터'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('start-period-card')));
    expect(find.text('1. 근비대 · 4주'), findsOneWidget);
    expect(find.text('2. 근력 · 3주'), findsOneWidget);
    expect(find.byKey(const Key('start-phase-total')), findsOneWidget);
    expect(find.text('합계 7주'), findsOneWidget);
    expect(find.byKey(const Key('start-period-mode')), findsNothing);
    await _submit(tester);
    final j = env.programs.starts.single.toJson();
    expect(['durationWeeks', 'onEnd'].any(j.containsKey), isFalse);
  });

  testWidgets('다른 프로그램으로 이어서: 내 프로그램·템플릿 고르기, TM 이어받기 끔', (tester) async {
    final env = _Env();
    await env.pump(tester, 'phased');
    await _tap(tester, find.byKey(const Key('start-period-card')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('start-onend')), matching: find.textContaining('다른 프로그램')));
    // 시트가 자동으로 열린다: 내 프로그램과 템플릿, 지금 프로그램은 빠진다
    expect(find.text('내 프로그램'), findsOneWidget);
    expect(find.text('템플릿'), findsOneWidget);
    expect(find.byKey(const Key('next-program-phased')), findsNothing);
    expect(find.byKey(const Key('next-program-mine')), findsOneWidget);
    await tester.tap(find.byKey(const Key('next-program-mine')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('next-program-submit')));
    await tester.pumpAndSettle();
    expect(find.text('내 다음 프로그램'), findsWidgets);
    await _tap(tester, find.byKey(const Key('start-onend-carry')));
    await _submit(tester);
    final s = env.programs.starts.single;
    expect(s.onEnd!.type, OnEndType.NEXT_PROGRAM);
    expect(s.onEnd!.programId, 'mine');
    expect(s.onEnd!.carryTm, isFalse);
    expect(s.toJson()['onEnd'], {'type': 'NEXT_PROGRAM', 'programId': 'mine', 'carryTm': false});
  });

  testWidgets('이어갈 프로그램을 안 골랐으면 시작하지 않고 안내한다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'phased');
    await _tap(tester, find.byKey(const Key('start-period-card')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('start-onend')), matching: find.textContaining('다른 프로그램')));
    await tester.tapAt(const Offset(10, 10)); // 시트 닫기
    await tester.pumpAndSettle();
    await _submit(tester);
    expect(env.programs.starts, isEmpty);
    expect(find.text('끝난 뒤 이어갈 프로그램을 골라 주세요'), findsOneWidget);
  });

  testWidgets('정의가 기간을 정해 둔 경우 계속 진행 칸이 없고, 안 바꾸면 보내지 않는다', (tester) async {
    final env = _Env();
    await env.pump(tester, 'timed');
    expect(find.text('12주 · 끝나면 끝내기'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('start-period-card')));
    expect(find.descendant(of: find.byKey(const Key('start-period-mode')), matching: find.text('계속 진행')), findsNothing);
    await _submit(tester);
    expect(['durationWeeks', 'onEnd'].any(env.programs.starts.single.toJson().containsKey), isFalse);
  });

  testWidgets('RPE 카드: E1RM 항목만 모아 기준 1RM을 입력하고 e1rm으로 보낸다(TM과 따로)', (tester) async {
    final env = _Env();
    await env.pump(tester, 'rpe');
    expect(find.byKey(const Key('start-rpe-card')), findsOneWidget);
    expect(find.byKey(const Key('start-weights-card')), findsOneWidget);
    expect(find.text('RPE 8 = 2회 더 할 수 있는 무게예요. 기준 1RM으로 세트마다 무게를 계산해요.'), findsOneWidget);
    // 칸 이름이 겹치지 않는다: TM:bench와 E1RM:bench
    expect(find.byKey(const ValueKey('start-E1RM:squat')), findsOneWidget);
    expect(find.byKey(const ValueKey('start-E1RM:bench')), findsOneWidget);
    expect(find.byKey(const ValueKey('start-TM:bench')), findsOneWidget);
    expect(find.byKey(const ValueKey('start-TM:squat')), findsNothing);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('start-E1RM:squat'))).controller!.text, '140');
    // 값을 바꾸면 그 값이 e1rm으로 간다
    await tester.enterText(find.byKey(const ValueKey('start-E1RM:squat')), '145');
    await _debounce(tester);
    expect(env.programs.previewRequests.last.e1rm, {'squat': 145.0, 'bench': 90.0});
    expect(env.programs.previewRequests.last.tm, {'bench': 80.0});
    await _submit(tester);
    final s = env.programs.starts.single;
    expect(s.e1rm, {'squat': 145.0, 'bench': 90.0});
    expect(s.tm, {'bench': 80.0});
    expect(s.working, isEmpty);
  });

  testWidgets('RPE 카드 값이 비면 시작하지 않고 그 칸으로 안내한다', (tester) async {
    final env = _Env();
    env.programs.suggestions['rpe'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.E1RM),
    ];
    await env.pump(tester, 'rpe');
    await _submit(tester);
    expect(env.programs.starts, isEmpty);
    expect(find.textContaining('스쿼트'), findsWidgets);
  });
}
