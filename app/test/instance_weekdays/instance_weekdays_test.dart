import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';

Map<String, Object?> _def({Map<String, String?> weekdays = const {'A': 'MON', 'B': 'WED', 'C': 'FRI', 'D': 'SUN'}}) => {
  'schemaVersion': 1,
  'name': 'T',
  'lifts': {
    'squat': {
      'exercise': {'id': 'ex-a'},
    },
  },
  'days': [
    for (final k in ['A', 'B', 'C', 'D'])
      {
        'key': k,
        'name': 'Day $k',
        if (weekdays[k] != null) 'weekday': weekdays[k],
        'exercises': [
          {
            'lift': 'squat',
            'sets': [
              {
                'count': 5,
                'reps': 5,
                'load': {'type': 'WORKING'},
              },
            ],
          },
        ],
      },
  ],
};

class _Repo extends MemoryProgramRepository {
  bool fail = false;
  @override
  Future<Instance> patchInstance(String id, InstancePatch patch) async {
    if (fail && (patch.weekdays.isNotEmpty)) {
      patchCalls.add((instanceId: id, patch: patch));
      throw StateError('boom');
    }
    return super.patchInstance(id, patch);
  }
}

Future<_Repo> _pump(
  WidgetTester tester, {
  Map<String, Object?>? def,
  Size size = const Size(800, 2400),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = _Repo();
  repo.programs['p'] = Program(
    id: 'p',
    name: 'T',
    description: '',
    builtIn: false,
    dayCount: 4,
    definition: def ?? _def(),
  );
  repo.instances['i1'] = Instance(
    id: 'i1',
    programId: 'p',
    name: 'Inst',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 26),
    state: const InstanceState(tm: {'squat': 100}, working: {'squat': 90}, week: 1, cycle: 1, seq: 0),
  );
  final router = GoRouter(
    initialLocation: Routes.instanceDetail('i1'),
    routes: [
      GoRoute(
        path: '/instances/:id',
        builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!),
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
              Exercise(
                id: 'ex-a',
                nameKo: 'AAA',
                type: ExerciseType.BARBELL,
                primaryMuscle: Muscle.QUADS,
                builtIn: true,
                updatedAt: DateTime.utc(2026),
              ),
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _openSheet(WidgetTester tester) async {
  final edit = find.byKey(const Key('instance-weekdays-edit'));
  await tester.ensureVisible(edit);
  await tester.pumpAndSettle();
  await tester.tap(edit);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String day, String code) async {
  final chip = find.byKey(Key('instance-weekday-$day-$code'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

bool _chipSelected(WidgetTester tester, String day, String code) =>
    tester.widget<ChoiceChip>(find.byKey(Key('instance-weekday-$day-$code'))).selected;

FilledButton _submit(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const Key('sheet-submit')));

void main() {
  testWidgets('요약 줄에 날별 요일이 보인다', (tester) async {
    await _pump(tester);
    final summary = find.byKey(const Key('instance-weekdays-summary'));
    await tester.ensureVisible(summary);
    expect(tester.widget<Text>(summary).data, 'A 월 · B 수 · C 금 · D 일');
  });

  testWidgets('요일이 없으면 정해지지 않음', (tester) async {
    await _pump(tester, def: _def(weekdays: const {}));
    final summary = find.byKey(const Key('instance-weekdays-summary'));
    await tester.ensureVisible(summary);
    expect(tester.widget<Text>(summary).data, '정해지지 않음');
  });

  testWidgets('시트는 지금 선택을 보여 준다', (tester) async {
    await _pump(tester);
    await _openSheet(tester);
    expect(_chipSelected(tester, 'A', 'MON'), isTrue);
    expect(_chipSelected(tester, 'B', 'WED'), isTrue);
    expect(_chipSelected(tester, 'C', 'FRI'), isTrue);
    expect(_chipSelected(tester, 'D', 'SUN'), isTrue);
    expect(_chipSelected(tester, 'B', 'TUE'), isFalse);
    // '프로그램 기본 요일로도 저장'이 기본으로 켜져 있어 바뀐 게 없어도 저장할 수 있고, 끄면 비활성.
    expect(_submit(tester).onPressed, isNotNull);
    await tester.ensureVisible(find.byKey(const Key('instance-weekdays-to-program')));
    await tester.tap(find.byKey(const Key('instance-weekdays-to-program')));
    await tester.pumpAndSettle();
    expect(_submit(tester).onPressed, isNull);
  });

  testWidgets('같은 요일이 겹치면 저장이 막히고 안내가 보인다', (tester) async {
    final repo = await _pump(tester);
    await _openSheet(tester);
    await _pick(tester, 'B', 'MON');
    expect(find.byKey(const Key('instance-weekdays-duplicate')), findsOneWidget);
    expect(_submit(tester).onPressed, isNull);
    await _pick(tester, 'B', 'TUE');
    expect(find.byKey(const Key('instance-weekdays-duplicate')), findsNothing);
    expect(_submit(tester).onPressed, isNotNull);
    expect(repo.patchCalls, isEmpty);
  });

  testWidgets('저장은 바뀐 날만 보내고 요약이 바뀐다', (tester) async {
    final repo = await _pump(tester);
    await _openSheet(tester);
    await _pick(tester, 'B', 'TUE');
    await _pick(tester, 'C', 'THU');
    await _pick(tester, 'D', 'FRI');
    await tester.tap(find.byKey(const Key('sheet-submit')));
    await tester.pumpAndSettle();
    expect(repo.patchCalls, hasLength(1));
    final p = repo.patchCalls.single.patch;
    expect(p.weekdays, {'B': 'TUE', 'C': 'THU', 'D': 'FRI'});
    expect(p.skipPolicy, isNull);
    expect(p.toJson(), {
      'saveWeekdaysToProgram': true,
      'weekdays': {'B': 'TUE', 'C': 'THU', 'D': 'FRI'},
    });
    expect(find.byKey(const Key('instance-weekday-A-MON')), findsNothing);
    final summary = find.byKey(const Key('instance-weekdays-summary'));
    await tester.ensureVisible(summary);
    expect(tester.widget<Text>(summary).data, 'A 월 · B 화 · C 목 · D 금');
  });

  testWidgets('요일이 없는 프로그램에서 요일 고정을 고르면 시트가 먼저 열리고 한 번에 보낸다', (tester) async {
    final repo = await _pump(tester, def: _def(weekdays: const {}));
    final seg = find.descendant(of: find.byKey(const Key('instance-skip-policy')), matching: find.text('날짜 고정'));
    await tester.ensureVisible(seg);
    await tester.tap(seg);
    await tester.pumpAndSettle();
    expect(repo.patchCalls, isEmpty);
    expect(find.byKey(const Key('instance-weekday-A-MON')), findsOneWidget);
    // 일부만 고르면 저장할 수 없다.
    await _pick(tester, 'A', 'MON');
    expect(_submit(tester).onPressed, isNull);
    await _pick(tester, 'B', 'TUE');
    await _pick(tester, 'C', 'THU');
    await _pick(tester, 'D', 'FRI');
    expect(_submit(tester).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('sheet-submit')));
    await tester.pumpAndSettle();
    expect(repo.patchCalls, hasLength(1));
    final p = repo.patchCalls.single.patch;
    expect(p.weekdays, {'A': 'MON', 'B': 'TUE', 'C': 'THU', 'D': 'FRI'});
    expect(p.skipPolicy, SkipPolicy.FIXED_DATE);
    expect(repo.instances['i1']!.skipPolicy, SkipPolicy.FIXED_DATE);
  });

  testWidgets('요일이 있으면 요일 고정은 시트 없이 정책만 보낸다', (tester) async {
    final repo = await _pump(tester);
    final seg = find.descendant(of: find.byKey(const Key('instance-skip-policy')), matching: find.text('날짜 고정'));
    await tester.ensureVisible(seg);
    await tester.tap(seg);
    await tester.pumpAndSettle();
    expect(repo.patchCalls, hasLength(1));
    expect(repo.patchCalls.single.patch.weekdays, isEmpty);
    expect(repo.patchCalls.single.patch.skipPolicy, SkipPolicy.FIXED_DATE);
  });

  testWidgets('저장 실패는 시트 안에 보이고 입력이 유지된다', (tester) async {
    final repo = await _pump(tester);
    repo.fail = true;
    await _openSheet(tester);
    await _pick(tester, 'B', 'TUE');
    await tester.tap(find.byKey(const Key('sheet-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheet-error')), findsOneWidget);
    expect(_chipSelected(tester, 'B', 'TUE'), isTrue);
    expect(find.byKey(const Key('instance-weekday-A-MON')), findsOneWidget);
  });

  testWidgets('360x780, 글자 1.3배에서 넘치지 않는다', (tester) async {
    await _pump(tester, size: const Size(360, 780), textScale: 1.3);
    expect(tester.takeException(), isNull);
    await _openSheet(tester);
    expect(tester.takeException(), isNull);
    await _pick(tester, 'B', 'MON');
    expect(find.byKey(const Key('instance-weekdays-duplicate')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
