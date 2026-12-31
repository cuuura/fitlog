// 실제 화면 확인용 진입점(서버·로그인 없이 메모리 저장소로 운동 화면을 띄운다).
// 빌드: flutter build web -t tool/preview/main_preview.dart  → 브라우저로 열어 눈으로 확인·캡처한다.
// 프로그램 회차를 시작한 직후와 같은 세션(워밍업 + 범위 목표 8~12)을 만들어 둔다.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/exercise_picker/exercise_picker_page.dart';
import 'package:fitlog/features/home/home_page.dart';
import 'package:fitlog/features/session/active_session_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/features/session/session_summary_page.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/fixed_providers.dart';

Exercise _ex(String id, String ko, ExerciseType t, Muscle m) =>
    Exercise(id: id, nameKo: ko, type: t, primaryMuscle: m, builtIn: true, updatedAt: DateTime.utc(2026));

Map<String, Object?> _set(String key, int reps, double kg, {int? max, bool warmup = false}) => {
  'plannedSetKey': key,
  'targetReps': reps,
  'targetWeightKg': kg,
  'isAmrap': false,
  'isWarmup': warmup,
  'targetRepsMax': ?max,
  'restSec': warmup ? 60 : 120,
};

// --dart-define=PREVIEW_HOME=true 면 운동을 시작하지 않고 홈('오늘') 화면을 띄운다.
const _home = bool.fromEnvironment('PREVIEW_HOME');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DateTime now() => DateTime.now().toUtc();
  final exercises = MemoryExerciseRepository(
    seed: [
      _ex('ex-row', '체스트 서포티드 T바 로우', ExerciseType.MACHINE, Muscle.LATS),
      _ex('ex-pull', '랫 풀다운', ExerciseType.MACHINE, Muscle.LATS),
      _ex('ex-curl', '덤벨 컬', ExerciseType.DUMBBELL, Muscle.BICEPS),
      _ex('ex-face', '페이스 풀', ExerciseType.MACHINE, Muscle.LATS),
      _ex('ex-ham', '레그 컬', ExerciseType.MACHINE, Muscle.HAMSTRINGS),
    ],
  );
  final sessions = MemorySessionRepository(now: now);
  final programs = MemoryProgramRepository();
  final plan = PlannedWorkout.fromJson({
    'instanceId': 'inst-1',
    'planSeq': 8,
    'dayIndex': 3,
    'dayKey': 'B2',
    'dayName': 'A-2 상체 당기기',
    'week': 2,
    'cycle': 1,
    if (_home) 'scheduledDate': DateTime.now().toUtc().toIso8601String(),
    'exercises': [
      {
        'key': 'row',
        'exerciseId': 'ex-row',
        'sets': [
          _set('B2.0.0', 10, 15, warmup: true),
          _set('B2.0.1', 8, 25, warmup: true),
          for (var i = 2; i < 5; i++) _set('B2.0.$i', 8, 35, max: 12),
        ],
      },
      {
        'key': 'pull',
        'exerciseId': 'ex-pull',
        'sets': [
          _set('B2.1.0', 10, 25, warmup: true),
          for (var i = 1; i < 4; i++) _set('B2.1.$i', 8, 45, max: 12),
        ],
      },
      {
        'key': 'curl',
        'exerciseId': 'ex-curl',
        'accessory': true,
        'sets': [
          _set('B2.2.0', 12, 6, warmup: true),
          for (var i = 1; i < 4; i++) _set('B2.2.$i', 10, 10, max: 15),
        ],
      },
      {
        'key': 'face',
        'exerciseId': 'ex-face',
        'accessory': true,
        'sets': [
          _set('B2.3.0', 15, 10, warmup: true),
          _set('B2.3.1', 12, 15, warmup: true),
          for (var i = 2; i < 5; i++) _set('B2.3.$i', 12, 20, max: 15),
        ],
      },
      {
        'key': 'ham',
        'exerciseId': 'ex-ham',
        'accessory': true,
        'sets': [
          _set('B2.4.0', 12, 15, warmup: true),
          for (var i = 1; i < 4; i++) _set('B2.4.$i', 8, 30, max: 12),
        ],
      },
    ],
  });
  final cache = MemoryPlanCache(programs);
  if (_home) {
    // 홈 화면 확인: 요일 고정 진행의 '오늘 예정' 카드
    // 시작일이 아직 안 된 프로그램(홈에서는 카드 대신 한 줄 안내, 2026-12-31)
    final soon = DateTime.now().add(const Duration(days: 4));
    programs.instances['inst-0'] = Instance(
      id: 'inst-0',
      programId: 'p0',
      name: 'Balanced Strength Powerbuilding V2.1',
      status: InstanceStatus.ACTIVE,
      skipPolicy: SkipPolicy.FIXED_DATE,
      startDate: DateTime(soon.year, soon.month, soon.day),
      state: const InstanceState(week: 1, cycle: 1, seq: 1),
    );
    programs.plans['inst-0'] = [
      PlannedWorkout.fromJson({
        ...plan.toJson(),
        'instanceId': 'inst-0',
        'planSeq': 1,
        'week': 1,
        'scheduledDate': soon.toUtc().toIso8601String(),
      }),
    ];
    programs.instances['inst-1'] = Instance(
      id: 'inst-1',
      programId: 'p1',
      name: 'Balanced Strength Powerbuilding V1',
      status: InstanceStatus.ACTIVE,
      skipPolicy: SkipPolicy.FIXED_DATE,
      startDate: DateTime(2026, 12, 7),
      state: const InstanceState(week: 2, cycle: 1, seq: 7),
    );
    programs.plans['inst-1'] = [plan];
    await cache.refresh();
  } else {
    await sessions.startSession(tz: 'Asia/Seoul', plan: plan);
  }

  final router = GoRouter(
    initialLocation: _home ? Routes.home : Routes.session,
    routes: [
      GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
      GoRoute(path: Routes.session, builder: (_, _) => const ActiveSessionPage()),
      GoRoute(path: Routes.pickExercise, builder: (_, _) => const ExercisePickerPage()),
      GoRoute(
        path: '/sessions/:id/summary',
        builder: (_, s) => SessionSummaryPage(sessionId: s.pathParameters['id']!),
      ),
    ],
  );
  runApp(
    ProviderScope(
      overrides: [
        exerciseRepositoryProvider.overrideWithValue(exercises),
        sessionRepositoryProvider.overrideWithValue(sessions),
        scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository(now: now)),
        programRepositoryProvider.overrideWithValue(programs),
        planCacheProvider.overrideWithValue(cache),
        locationRepositoryProvider.overrideWithValue(MemoryLocationRepository()),
        deletionRequestRepositoryProvider.overrideWithValue(MemoryDeletionRequestRepository()),
        exerciseMergeRepositoryProvider.overrideWithValue(MemoryExerciseMergeRepository()),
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
