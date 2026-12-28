// 실제 화면 확인용: 프로그램 시작 화면(시작 무게 카드). 보조 무게 종목(어시스트 풀업)과 보통 종목을 함께 띄운다.
// 빌드: flutter build web -t tool/preview/start_preview.dart --no-web-resources-cdn
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/fixed_providers.dart';

Exercise _ex(String id, String ko, {WeightMeaning? meaning}) => Exercise(
  id: id,
  nameKo: ko,
  type: ExerciseType.MACHINE,
  primaryMuscle: Muscle.LATS,
  builtIn: true,
  weightMeaning: meaning,
  updatedAt: DateTime.utc(2026),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DateTime now() => DateTime.now().toUtc();
  final exercises = MemoryExerciseRepository(
    seed: [
      _ex('ex-pull', '랫 풀다운'),
      _ex('ex-assist', '어시스트 풀업 머신', meaning: WeightMeaning.ASSISTED),
      _ex('ex-face', '페이스 풀'),
    ],
  );
  final def = <String, Object?>{
    'schemaVersion': 1,
    'name': 'Balanced Strength Powerbuilding V1',
    'lifts': {
      'pull': {'exercise': {'id': 'ex-pull'}},
      'assist': {'exercise': {'id': 'ex-assist'}},
      'face': {'exercise': {'id': 'ex-face'}},
    },
    'days': [
      {
        'key': 'A',
        'name': 'A-2 상체 당기기',
        'weekday': 'MON',
        'exercises': [
          for (final k in ['pull', 'assist', 'face'])
            {'lift': k, 'sets': [{'count': 3, 'reps': 8, 'load': {'type': 'WORKING'}}]},
        ],
      },
    ],
  };
  final programs = MemoryProgramRepository()
    ..programs['p1'] = Program(
      id: 'p1',
      name: 'Balanced Strength Powerbuilding V1',
      description: '',
      builtIn: false,
      dayCount: 1,
      definition: def,
    )
    ..suggestions['p1'] = const [
      SuggestItem(key: 'pull', exerciseId: 'ex-pull', needs: SuggestNeeds.WORKING),
      SuggestItem(key: 'assist', exerciseId: 'ex-assist', needs: SuggestNeeds.WORKING),
      SuggestItem(key: 'face', exerciseId: 'ex-face', needs: SuggestNeeds.WORKING),
    ]
    ..inferenceCandidatesBy['ex-face'] = const [
      InferenceCandidate(exerciseId: 'ex-pull', oneRmKg: 60, oneRmSource: OneRmSource.ESTIMATED, suggestedRatio: 0.4),
    ];
  final router = GoRouter(
    initialLocation: Routes.programStart('p1'),
    routes: [
      GoRoute(path: Routes.home, builder: (_, _) => const Scaffold()),
      GoRoute(path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
    ],
  );
  runApp(
    ProviderScope(
      overrides: [
        exerciseRepositoryProvider.overrideWithValue(exercises),
        sessionRepositoryProvider.overrideWithValue(MemorySessionRepository(now: now)),
        scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository(now: now)),
        programRepositoryProvider.overrideWithValue(programs),
        planCacheProvider.overrideWithValue(MemoryPlanCache(programs)),
        syncServiceProvider.overrideWithValue(NoopSyncService()),
        clockProvider.overrideWithValue(now),
        deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
}
