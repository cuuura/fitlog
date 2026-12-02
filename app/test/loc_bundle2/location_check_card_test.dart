// 묶음 2 1-4: 프로그램 시작 화면의 장소 줄 + '이 헬스장에 없을 수 있는 종목 N개' 카드, locationCheck 관대한 파싱.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/location_check_dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Exercise _ex(String id, String ko, {Muscle m = Muscle.LATS, ExerciseType t = ExerciseType.DUMBBELL}) =>
    Exercise(id: id, nameKo: ko, type: t, primaryMuscle: m, builtIn: true, updatedAt: DateTime.utc(2026));

Program _prog() => Program(
  id: 'lcprog',
  name: '장소 프로그램',
  builtIn: true,
  dayCount: 1,
  definition: {
    'schemaVersion': 1,
    'name': '장소 프로그램',
    'lifts': {
      'squat': {
        'exercise': {'id': 'ex-squat'},
      },
      'pull1': {
        'exercise': {'id': 'ex-bbrow'},
        'slot': {
          'label': '당기기',
          'muscles': ['LATS', 'BACK'],
        },
      },
    },
    'days': [
      {
        'key': 'A',
        'name': 'A 날',
        'exercises': [
          {
            'lift': 'squat',
            'sets': [
              {
                'count': 3,
                'reps': 5,
                'load': {'type': 'WORKING'},
              },
            ],
          },
          {
            'lift': 'pull1',
            'sets': [
              {
                'count': 1,
                'reps': 8,
                'load': {'type': 'NONE'},
              },
            ],
          },
        ],
      },
    ],
  },
);

const _check = {
  'locationId': 'loc1',
  'locationName': '덤벨짐',
  'unavailable': [
    {
      'liftKey': 'squat',
      'exerciseId': 'ex-squat',
      'exerciseName': '스쿼트',
      'reason': 'NO_EQUIPMENT',
      'missing': ['BARBELL', 'RACK'],
      'alternatives': [
        {'exerciseId': 'ex-goblet', 'name': '고블릿 스쿼트', 'atLocation': 'EQUIPMENT'},
      ],
    },
    {
      'liftKey': 'pull1',
      'exerciseId': 'ex-bbrow',
      'exerciseName': '바벨 로우',
      'reason': 'NO_EQUIPMENT',
      'missing': ['BARBELL'],
      'alternatives': [
        {'exerciseId': 'ex-dbrow', 'name': '덤벨 로우', 'atLocation': 'MACHINE'},
      ],
    },
  ],
};

Future<MemoryProgramRepository> _pump(WidgetTester tester, Object? locationCheck) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = MemoryProgramRepository();
  repo.programs['lcprog'] = _prog();
  repo.suggestions['lcprog'] = const [
    SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, suggestedKg: 100),
  ];
  repo.previews['lcprog'] = StartPreview(
    inputsTm: const {'squat': 100},
    locationCheck: LocationCheck.tryParse(locationCheck),
  );
  final router = GoRouter(
    initialLocation: '/programs/lcprog/start',
    routes: [
      GoRoute(
        path: Routes.home,
        builder: (_, _) => const Scaffold(body: Text('home-page')),
      ),
      GoRoute(
        path: '/programs/:id/start',
        builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!),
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
            seed: [
              _ex('ex-squat', '스쿼트', m: Muscle.QUADS, t: ExerciseType.BARBELL),
              _ex('ex-bbrow', '바벨 로우', t: ExerciseType.BARBELL),
              _ex('ex-dbrow', '덤벨 로우'),
              _ex('ex-goblet', '고블릿 스쿼트', m: Muscle.QUADS),
            ],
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
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('locationCheck 파싱', () {
    test('모양이 이상하면 null, 모르는 필드·깨진 항목은 건너뛴다', () {
      expect(LocationCheck.tryParse(null), isNull);
      expect(LocationCheck.tryParse('x'), isNull);
      expect(LocationCheck.tryParse({'unavailable': []}), isNull);
      final c = LocationCheck.tryParse({
        'locationName': '짐',
        'future': 1,
        'unavailable': [
          'bad',
          {'exerciseName': 'id 없음'},
          {
            'exerciseId': 'e1',
            'exerciseName': '스쿼트',
            'missing': 'x',
            'alternatives': [
              null,
              {'exerciseId': 'a'},
              {'exerciseId': 'a1', 'name': '고블릿', 'atLocation': 'ZZZ'},
            ],
          },
        ],
      })!;
      expect(c.locationName, '짐');
      expect(c.unavailable.length, 1);
      expect(c.unavailable.single.alternatives.single.name, '고블릿');
      expect(c.unavailable.single.alternatives.single.atLocation, isNull);
      expect(c.unavailable.single.liftKey, isNull);
    });

    test('StartPreview.fromJson 이 locationCheck 를 읽고 없으면 null', () {
      expect(StartPreview.fromJson({'workouts': []}).locationCheck, isNull);
      expect(StartPreview.fromJson({'workouts': [], 'locationCheck': _check}).locationCheck!.unavailable.length, 2);
    });
  });

  group('시작 화면 카드', () {
    testWidgets('장소 줄 + 개수 카드, 펼치면 종목별 대체 후보, 슬롯 줄 대체는 slotChoices 로 바뀐다', (tester) async {
      final repo = await _pump(tester, _check);
      expect(find.byKey(const Key('loc-check-line')), findsOneWidget);
      expect(find.textContaining('덤벨짐'), findsOneWidget);
      expect(find.text('이 헬스장에 없을 수 있는 종목 2개'), findsOneWidget);
      // 접힌 상태에서는 대체 후보가 안 보인다
      expect(find.byKey(const Key('loc-check-alt-ex-dbrow')), findsNothing);
      await tester.tap(find.byKey(const Key('loc-check-expansion')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('loc-check-item-squat')), findsOneWidget);
      expect(find.text('고블릿 스쿼트'), findsOneWidget);
      // 고정 종목(스쿼트)은 시작 뒤 교체 안내, 누를 수 없다
      expect(find.text('시작한 뒤 프로그램 화면에서 종목을 바꿀 수 있어요'), findsOneWidget);
      expect(tester.widget<ActionChip>(find.byKey(const Key('loc-check-alt-ex-goblet'))).onPressed, isNull);

      // 슬롯 줄 대체를 누르면 요청의 slotChoices 가 바뀐다
      final before = repo.previewRequests.length;
      await tester.ensureVisible(find.byKey(const Key('loc-check-alt-ex-dbrow')));
      await tester.tap(find.byKey(const Key('loc-check-alt-ex-dbrow')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(repo.previewRequests.length, greaterThan(before));
      expect(repo.previewRequests.last.slotChoices, {'pull1': 'ex-dbrow'});
    });

    testWidgets('못 하는 종목이 없으면 장소 줄만, locationCheck 가 없으면 아무것도 없다', (tester) async {
      await _pump(tester, {'locationId': 'l', 'locationName': '풀짐', 'unavailable': []});
      expect(find.byKey(const Key('loc-check-line')), findsOneWidget);
      expect(find.byKey(const Key('loc-check-card')), findsNothing);
    });

    testWidgets('locationCheck 필드가 없는 서버 응답에서도 화면이 그대로다', (tester) async {
      await _pump(tester, null);
      expect(find.byKey(const Key('loc-check-line')), findsNothing);
      expect(find.byKey(const Key('loc-check-card')), findsNothing);
      expect(find.byKey(const Key('start-submit')), findsOneWidget);
    });
  });
}
