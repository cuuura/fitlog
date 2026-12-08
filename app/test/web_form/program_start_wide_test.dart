// PC 웹 넓은 화면: 프로그램 시작 화면이 WebFormFrame(제목 줄 버튼 + 2칸)을 쓰고, 좁은 화면은 기존 레이아웃을 유지한다.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/bottom_action_bar.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/program_start_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

Program _prog() => Program(
  id: 'p1',
  name: '테스트 5x5',
  description: '설명',
  builtIn: true,
  dayCount: 1,
  definition: {
    'schemaVersion': 1,
    'name': '테스트 5x5',
    'lifts': {
      'squat': {'exercise': {'id': 'ex-squat'}},
      'bench': {'exercise': {'id': 'ex-bench'}},
    },
    'days': [
      {
        'key': 'D0',
        'name': 'Workout A',
        'weekday': 'MON',
        'exercises': [
          {'lift': 'squat', 'sets': [{'count': 5, 'reps': 5, 'load': {'type': 'WORKING'}}]},
          {'lift': 'bench', 'sets': [{'count': 5, 'reps': 5, 'load': {'type': 'WORKING'}}]},
        ],
      },
    ],
  },
);

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final programs = MemoryProgramRepository()
    ..programs['p1'] = _prog()
    ..suggestions['p1'] = const [
      SuggestItem(key: 'squat', exerciseId: 'ex-squat', needs: SuggestNeeds.TM, oneRmKg: 120, oneRmSource: OneRmSource.MEASURED, suggestedKg: 100),
      SuggestItem(key: 'bench', exerciseId: 'ex-bench', needs: SuggestNeeds.WORKING),
    ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isWebProvider.overrideWithValue(true),
        authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        programRepositoryProvider.overrideWithValue(programs),
        planCacheProvider.overrideWithValue(MemoryPlanCache(programs)),
        exerciseRepositoryProvider.overrideWithValue(
          MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트'), _ex('ex-bench', '벤치프레스')]),
        ),
        sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
        scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository()),
        syncServiceProvider.overrideWithValue(NoopSyncService()),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
        deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
        home: const ProgramStartPage(programId: 'p1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('wide: WebFormFrame, start button in header, compact fields, no bottom bar', (tester) async {
    await _pump(tester, const Size(1440, 900));
    expect(find.byKey(const Key('web-form-frame')), findsOneWidget);
    expect(find.byKey(const Key('start-submit')), findsOneWidget);
    expect(find.byType(BottomActionBar), findsNothing);
    expect(find.byKey(const Key('start-weights-card')), findsOneWidget);
    // 입력 칸이 카드 끝까지 늘어나지 않는다.
    expect(tester.getSize(find.byKey(const ValueKey('start-TM:squat'))).width, lessThanOrEqualTo(160));
    // 종목 카드가 2열: 두 번째 카드가 첫 카드 오른쪽에 놓인다(위쪽 근처).
    final a = tester.getTopLeft(find.byKey(const ValueKey('start-TM:squat')));
    final b = tester.getTopLeft(find.byKey(const ValueKey('start-WORKING:bench')));
    expect(b.dx, greaterThan(a.dx + 200));
    expect((a.dy - b.dy).abs(), lessThan(80));
    // 시작 버튼은 오른쪽 위(제목 줄).
    expect(tester.getTopLeft(find.byKey(const Key('start-submit'))).dy, lessThan(100));
  });

  testWidgets('narrow: old layout with bottom bar', (tester) async {
    await _pump(tester, const Size(400, 900));
    expect(find.byKey(const Key('web-form-frame')), findsNothing);
    expect(find.byType(BottomActionBar), findsOneWidget);
    expect(find.byKey(const Key('start-submit')), findsOneWidget);
  });
}
