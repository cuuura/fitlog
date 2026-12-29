// 실제 화면 확인용: 기록 탭 '그래프 비교 > 회차 비교'(무게 PR 비교 포함). 사용자 캡처(레그 프레스 175×8·150×10)와 같은 값.
// 빌드: flutter build web -t tool/preview/compare_preview.dart --no-web-resources-cdn
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart' show RecordPoint;
import 'package:fitlog/core/api/stats_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/progress/session_comparison_page.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/fixed_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DateTime now() => DateTime.now().toUtc();
  final exercises = MemoryExerciseRepository(
    seed: [
      Exercise(id: 'ex-lp', nameKo: '레그 프레스', type: ExerciseType.MACHINE, primaryMuscle: Muscle.QUADS, builtIn: true, updatedAt: DateTime.utc(2026)),
    ],
  );
  Snap snap(DateTime at, List<SnapSet> sets, double top, double e1rm) =>
      Snap(sessionId: 's', startedAt: at, sets: sets, setCount: sets.length, topWeightKg: top, bestE1rmKg: e1rm, volumeKg: 0);
  final stats = MemoryStatsRepository()
    ..comparisonBySession['s1'] = SessionComparison(
      sessionId: 's1',
      formula: 'EPLEY',
      exercises: [
        ExerciseComparison(
          exerciseId: 'ex-lp',
          current: snap(DateTime.utc(2026, 12, 29, 11), const [SnapSet(175, 8), SnapSet(150, 10)], 175, 221.67),
          previous: snap(DateTime.utc(2026, 12, 15, 11), const [SnapSet(175, 7), SnapSet(150, 8), SnapSet(150, 8)], 175, 215.83),
          bestWeight: RecordPoint(weightKg: 180, reps: 8, e1rmKg: 228, sessionId: 'x', setId: 'y', achievedAt: DateTime.utc(2026, 12, 8)),
          bestE1rm: RecordPoint(weightKg: 180, reps: 8, e1rmKg: 228, sessionId: 'x', setId: 'y', achievedAt: DateTime.utc(2026, 12, 8)),
        ),
      ],
    );
  final router = GoRouter(
    initialLocation: '/sessions/s1/comparison',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
      GoRoute(path: '/sessions/:id/comparison', builder: (_, s) => SessionComparisonPage(sessionId: s.pathParameters['id']!)),
    ],
  );
  runApp(
    ProviderScope(
      overrides: [
        exerciseRepositoryProvider.overrideWithValue(exercises),
        sessionRepositoryProvider.overrideWithValue(MemorySessionRepository(now: now)),
        scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository(now: now)),
        recordsRepositoryProvider.overrideWithValue(MemoryRecordsRepository()),
        statsRepositoryProvider.overrideWithValue(stats),
        syncServiceProvider.overrideWithValue(NoopSyncService()),
        clockProvider.overrideWithValue(now),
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
