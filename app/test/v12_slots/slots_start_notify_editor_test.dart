// v1.2 3차: 맞추기 화면 슬롯 줄(slotChoices), 인스턴스 상세 슬롯 고르기, 알림 탭 → 홈, 편집기 문구(ARB).
import 'dart:convert';
import 'dart:io';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/reminders/notification_tap.dart';
import 'package:fitlog/core/reminders/reminder_service.dart';
import 'package:fitlog/core/router.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/program_editor/program_editor.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
import 'package:fitlog/features/rest_timer/rest_timer_notifier.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:fitlog/l10n/gen/app_localizations_en.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Exercise _ex(String id, String ko, {Muscle m = Muscle.LATS, ExerciseType t = ExerciseType.BODYWEIGHT}) => Exercise(
  id: id,
  nameKo: ko,
  type: t,
  primaryMuscle: m,
  builtIn: true,
  updatedAt: DateTime.utc(2026),
);

Program _prog() => Program(
  id: 'slotprog',
  name: '슬롯 프로그램',
  builtIn: true,
  dayCount: 1,
  definition: {
    'schemaVersion': 1,
    'name': '슬롯 프로그램',
    'lifts': {
      'squat': {'exercise': {'id': 'ex-squat'}},
      'pull1': {
        'slot': {'label': '당기기', 'muscles': ['LATS', 'BACK']},
      },
    },
    'days': [
      {
        'key': 'A',
        'name': 'A 날',
        'exercises': [
          {'lift': 'squat', 'sets': [{'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}}]},
          {'lift': 'pull1', 'sets': [{'count': 1, 'reps': 8, 'load': {'type': 'NONE'}}]},
        ],
      },
    ],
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

Future<_Repo> _pump(WidgetTester tester, String initial) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = _Repo();
  repo.programs['slotprog'] = _prog();
  repo.suggestions['slotprog'] = const [
    SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, suggestedKg: 100),
  ];
  repo.instances['i1'] = Instance(
    id: 'i1',
    programId: 'slotprog',
    name: '슬롯 프로그램',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 1),
    state: const InstanceState(week: 1, cycle: 1, seq: 0),
  );
  repo.plans['i1'] = [
    PlannedWorkout(
      instanceId: 'i1',
      planSeq: 1,
      dayIndex: 0,
      dayKey: 'A',
      dayName: 'A 날',
      week: 1,
      cycle: 1,
      confirmed: true,
      exercises: const [
        PlannedExercise(
          key: 'squat',
          exerciseId: 'ex-squat',
          accessory: false,
          sets: [PlannedSet(plannedSetKey: 'A.0.0', targetReps: 5, targetWeightKg: 100, isAmrap: false, isWarmup: false)],
        ),
        PlannedExercise(
          key: 'pull1',
          accessory: false,
          slot: PlannedSlot(label: '당기기'),
          sets: [PlannedSet(plannedSetKey: 'A.1.0', targetReps: 8, isAmrap: false, isWarmup: false)],
        ),
      ],
    ),
  ];
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: Routes.home, builder: (_, _) => const Scaffold(body: Text('home-page'))),
      GoRoute(path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
      GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
      GoRoute(
        path: Routes.pickExercise,
        builder: (c, _) => Scaffold(body: TextButton(onPressed: () => c.pop('ex-row'), child: const Text('pick-row'))),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        programRepositoryProvider.overrideWithValue(repo),
        planCacheProvider.overrideWithValue(MemoryPlanCache(repo)),
        exerciseRepositoryProvider.overrideWithValue(
          MemoryExerciseRepository(
            seed: [_ex('ex-squat', '스쿼트', m: Muscle.QUADS, t: ExerciseType.BARBELL), _ex('ex-row', '바벨 로우')],
          ),
        ),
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

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('맞추기 화면 슬롯 줄', () {
    testWidgets('보조 종목 카드에 슬롯 줄(라벨 + 고르기/나중에) — 고른 종목이 preview·시작 요청의 slotChoices 로 간다', (tester) async {
      final repo = await _pump(tester, '/programs/slotprog/start');
      await _tap(tester, find.byKey(const Key('start-accessories')));
      expect(find.byKey(const Key('start-slot-pull1')), findsOneWidget);
      expect(find.textContaining('당기기'), findsWidgets);
      expect(find.descendant(of: find.byKey(const Key('start-slot-pull1')), matching: find.text('나중에')), findsOneWidget);
      // 안 고르면 slotChoices 가 없다
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      for (final r in repo.previewRequests) {
        expect(r.toJson().containsKey('slotChoices'), isFalse);
      }

      await _tap(tester, find.byKey(const Key('start-slot-pick-pull1')));
      await _tap(tester, find.text('pick-row'));
      expect(find.descendant(of: find.byKey(const Key('start-slot-pull1')), matching: find.text('바벨 로우')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(repo.previewRequests.last.slotChoices, {'pull1': 'ex-row'});

      // 나중에로 되돌리면 다시 빠진다
      await _tap(tester, find.byKey(const Key('start-slot-clear-pull1')));
      expect(find.byKey(const Key('start-slot-clear-pull1')), findsNothing);
      await _tap(tester, find.byKey(const Key('start-slot-pick-pull1')));
      await _tap(tester, find.text('pick-row'));
      await _tap(tester, find.byKey(const Key('start-submit')));
      await _tap(tester, find.byKey(const Key('dup-start-together'))); // 같은 프로그램이 이미 진행 중이라 묻는다
      expect(repo.starts.single.slotChoices, {'pull1': 'ex-row'});
      expect(repo.starts.single.toJson()['slotChoices'], {'pull1': 'ex-row'});
    });

    testWidgets('슬롯을 안 골라도 시작할 수 있고 요청에 slotChoices 가 없다', (tester) async {
      final repo = await _pump(tester, '/programs/slotprog/start');
      await _tap(tester, find.byKey(const Key('start-submit')));
      await _tap(tester, find.byKey(const Key('dup-start-together'))); // 같은 프로그램이 이미 진행 중이라 묻는다
      expect(repo.starts.single.slotChoices, isEmpty);
      expect(repo.starts.single.toJson().containsKey('slotChoices'), isFalse);
    });
  });

  group('인스턴스 상세', () {
    testWidgets('안 고른 슬롯 계획 줄: 깨지지 않고 \'종목 고르기\' → 후보 → swap', (tester) async {
      final repo = await _pump(tester, '/instances/i1');
      expect(find.byKey(const Key('plan-unchosen-1-pull1')), findsOneWidget);
      expect(find.textContaining('당기기 · 아직 안 골랐어요'), findsOneWidget);
      repo.slotCandidateLists['pull1'] = const [
        SlotCandidate(exerciseId: 'ex-row', nameKo: '바벨 로우', recent: true),
      ];
      await _tap(tester, find.byKey(const Key('plan-choose-1-pull1')));
      expect(find.byKey(const ValueKey('slot-recent-ex-row')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('slot-cand-ex-row')));
      await tester.pumpAndSettle();
      expect(repo.swapCalls.single, (instanceId: 'i1', liftKey: 'pull1', exerciseId: 'ex-row'));
    });
  });

  group('알림 탭 → 홈(오늘 탭)', () {
    test('운동 알림 payload 만 홈으로 보낸다', () {
      final router = GoRouter(
        initialLocation: '/other',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
        ],
      );
      routeNotificationTap(router, null);
      routeNotificationTap(router, 'something-else');
      expect(router.routeInformationProvider.value.uri.path, '/other');
      routeNotificationTap(router, reminderNotificationPayload);
      expect(router.routeInformationProvider.value.uri.path, '/');
    });

    for (final cold in [false, true]) {
      testWidgets(cold ? '콜드 스타트(알림으로 앱이 열림): 시작하자마자 홈' : '앱이 떠 있을 때 알림을 누르면 홈', (tester) async {
        final tap = _TapNotifier(launchPayload: cold ? reminderNotificationPayload : null);
        final router = GoRouter(
          initialLocation: '/other',
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('home-tab'))),
            GoRoute(path: '/other', builder: (_, _) => const Scaffold(body: Text('other-page'))),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
              programRepositoryProvider.overrideWithValue(MemoryProgramRepository()),
              syncServiceProvider.overrideWithValue(NoopSyncService()),
              restTimerNotifierProvider.overrideWithValue(tap),
              routerProvider.overrideWithValue(router),
            ],
            child: Consumer(
              builder: (context, ref, _) => ReminderLifecycle(child: MaterialApp.router(routerConfig: ref.watch(routerProvider))),
            ),
          ),
        );
        await tester.pump();
        if (cold) {
          expect(find.text('home-tab'), findsOneWidget);
        } else {
          expect(find.text('other-page'), findsOneWidget);
          tap.fire('rest-timer-something'); // 다른 알림은 무시
          await tester.pump();
          expect(find.text('other-page'), findsOneWidget);
          tap.fire(reminderNotificationPayload);
          await tester.pumpAndSettle();
          expect(find.text('home-tab'), findsOneWidget);
        }
        // 재예약 디바운스 타이머 정리
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('편집기 문구는 ARB', () {
    test('ko 의 ed* 키는 모두 en 에도 있고 en 은 비어 있지 않다', () {
      Map<String, dynamic> load(String lang) =>
          jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;
      final ko = load('ko');
      final en = load('en');
      final keys = [for (final k in ko.keys) if (k.startsWith('ed') && k.length > 2 && k[2] == k[2].toUpperCase() && !k.startsWith('@')) k];
      expect(keys.length, greaterThan(100));
      for (final k in keys) {
        expect(en.containsKey(k), isTrue, reason: 'en 에 $k 없음');
        expect((en[k] as String).isNotEmpty || ko[k] == ' (내 버전)', isTrue, reason: k);
      }
      expect(File('lib/features/program_editor/editor_text.dart').existsSync(), isFalse);
    });

    test('기존 한국어 문구가 그대로다', () {
      final ko = AppLocalizationsKo();
      expect(ko.edTitleNew, '프로그램 만들기');
      expect(ko.edCopySuffix, ' (내 버전)');
      expect(ko.edPhaseLine(2, '근력', 3), '2. 근력 · 3주');
      expect(ko.edApplyConfirmTitle(2), '진행 중인 2개에도 다음 회차부터 적용할까요?');
      expect(ko.edLoadValueKg('kg'), '무게(kg)');
      expect(AppLocalizationsEn().edTitleNew, 'Create program');
    });

    testWidgets('영어 로케일: 프로그램 만들기 화면이 영어로 나온다', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final repo = MemoryProgramRepository();
      final router = GoRouter(
        initialLocation: Routes.programEditor,
        routes: [
          GoRoute(path: Routes.programs, builder: (_, _) => const Scaffold(body: Text('programs-page'))),
          GoRoute(path: Routes.programEditor, builder: (_, _) => const ProgramEditorPage()),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
            settingsProvider.overrideWith(() => FixedSettings(const Settings())),
            programRepositoryProvider.overrideWithValue(repo),
            exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository(seed: [])),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
            deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create program'), findsOneWidget);
      expect(find.text('Basics'), findsOneWidget);
      expect(find.text('프로그램 만들기'), findsNothing);
    });
  });
}

/// 알림 탭을 흉내 내는 알림 구현. [launchPayload]가 있으면 listen 때 바로 부른다(콜드 스타트).
class _TapNotifier extends NoopRestTimerNotifier implements NotificationTapSource {
  _TapNotifier({this.launchPayload});
  final String? launchPayload;
  void Function(String?)? _handler;

  @override
  Future<void> listen(void Function(String? payload) handler) async {
    _handler = handler;
    if (launchPayload != null) handler(launchPayload);
  }

  void fire(String? payload) => _handler?.call(payload);
}
