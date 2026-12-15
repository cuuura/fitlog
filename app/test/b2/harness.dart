import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/domain/repositories.dart';
import 'package:fitlog/features/exercise_picker/exercise_picker_page.dart';
import 'package:fitlog/features/home/home_page.dart';
import 'package:fitlog/features/session/active_session_page.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:fitlog/features/session/session_detail_page.dart';
import 'package:fitlog/features/session/session_summary_page.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:go_router/go_router.dart';

import '../support/fixed_providers.dart';

import 'package:material_ui/material_ui.dart';
import 'package:fitlog/features/web/picker_route.dart' show pickerRecommendExtra;

Exercise ex(
  String id,
  String ko,
  ExerciseType t,
  Muscle m, {
  String? en,
  bool builtIn = true,
}) => Exercise(
  id: id,
  nameKo: ko,
  nameEn: en,
  type: t,
  primaryMuscle: m,
  builtIn: builtIn,
  updatedAt: DateTime.utc(2026),
);

final squat = ex(
  'ex-squat',
  '스쿼트',
  ExerciseType.BARBELL,
  Muscle.QUADS,
  en: 'Squat',
);
final dbPress = ex(
  'ex-dbpress',
  '덤벨 프레스',
  ExerciseType.DUMBBELL,
  Muscle.CHEST,
  en: 'Dumbbell Press',
);
final pullUp = ex(
  'ex-pullup',
  '풀업',
  ExerciseType.BODYWEIGHT,
  Muscle.LATS,
  en: 'Pull-up',
);
final legPress = ex(
  'ex-legpress',
  '레그 프레스',
  ExerciseType.MACHINE,
  Muscle.QUADS,
);

class Harness {
  Harness({
    this.settings = const Settings(),
    List<Exercise>? seed,
    DateTime? start,
  }) : now = start ?? DateTime.utc(2026, 11, 26, 9, 0, 0) {
    exercises = MemoryExerciseRepository(
      seed: seed ?? [squat, dbPress, pullUp, legPress],
    );
    sessions = MemorySessionRepository(now: () => now);
    scheduled = MemoryScheduledWorkoutRepository(now: () => now);
    programs = MemoryProgramRepository();
    planCache = MemoryPlanCache(programs);
  }

  DateTime now;
  final Settings settings;
  late final MemoryExerciseRepository exercises;
  late final MemorySessionRepository sessions;
  late final MemoryScheduledWorkoutRepository scheduled;
  late final MemoryProgramRepository programs;
  late final PlanCache planCache;
  late final ProviderContainer container;

  /// 테스트가 세션 저장소를 바꿔 끼울 수 있게 하는 지점.
  SessionRepository get sessionRepo => sessions;

  List<Override> get overrides => [
    exerciseRepositoryProvider.overrideWithValue(exercises),
    sessionRepositoryProvider.overrideWithValue(sessionRepo),
    scheduledWorkoutRepositoryProvider.overrideWithValue(scheduled),
    programRepositoryProvider.overrideWithValue(programs),
    planCacheProvider.overrideWithValue(planCache),
    locationRepositoryProvider.overrideWithValue(MemoryLocationRepository()),
    deletionRequestRepositoryProvider.overrideWithValue(
      MemoryDeletionRequestRepository(),
    ),
    exerciseMergeRepositoryProvider.overrideWithValue(MemoryExerciseMergeRepository()),
    syncServiceProvider.overrideWithValue(NoopSyncService()),
    clockProvider.overrideWithValue(() => now),
    deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
    settingsProvider.overrideWith(() => FixedSettings(settings)),
    authControllerProvider.overrideWith(
      () => FixedAuthStatus(AuthStatus.signedIn),
    ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    String initial = Routes.home,
    List<RouteBase> extraRoutes = const [],
  }) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        ...extraRoutes,
        GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
        GoRoute(
          path: Routes.session,
          builder: (_, _) => const ActiveSessionPage(),
        ),
        GoRoute(
          path: Routes.pickExercise,
          builder: (_, s) => ExercisePickerPage(recommend: s.extra == pickerRecommendExtra),
        ),
        GoRoute(
          path: '/sessions/:id/summary',
          builder: (_, s) =>
              SessionSummaryPage(sessionId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: '/sessions/:id',
          builder: (_, s) =>
              SessionDetailPage(sessionId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: Routes.settings,
          builder: (_, _) => const Scaffold(body: Text('settings-page')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ko'),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 오늘 종목 아코디언에서 [seId] 종목이 접혀 있으면 눌러 펼친다(이미 펼쳐져 있으면 그대로).
Future<void> expandExercise(WidgetTester t, String seId) async {
  final chevron = find.byKey(Key('playlist-chevron-$seId'));
  if (chevron.evaluate().isEmpty) return;
  final icon = t.widget<Icon>(chevron).icon;
  if (icon == Icons.expand_more) {
    await t.tap(find.byKey(Key('playlist-row-$seId')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
  }
}
