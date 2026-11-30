// v1.2 2차: 편집기 — RPE 하중 종류(rpe/rir) 왕복, '기간' 항목, 단계 읽기 전용 표시와 저장 때 유지.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/program_editor/editor_common.dart';
import 'package:fitlog/features/program_editor/program_editor_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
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

Map<String, Object?> _def({bool phases = false}) => {
  'schemaVersion': 1,
  'name': '내 루틴',
  'lifts': {
    'squat': {'exercise': {'id': 'ex-squat'}},
  },
  'days': [
    {
      'key': 'A',
      'name': '하체',
      'exercises': [
        {
          'lift': 'squat',
          'sets': [
            {'count': 3, 'reps': 5, 'load': {'type': 'WORKING'}},
          ],
        },
      ],
    },
    {'key': 'B', 'name': '상체', 'exercises': <Object?>[]},
  ],
  if (phases) ...{
    'phases': [
      {'key': 'hyp', 'name': '근비대', 'weeks': 4, 'days': ['A']},
      {'key': 'str', 'name': '근력', 'weeks': 3, 'days': ['B']},
    ],
    'onEnd': {'type': 'REPEAT'},
  },
};

class _Repo extends MemoryProgramRepository {
  final updated = <Map<String, Object?>>[];
  @override
  Future<Program> updateProgram(String id, {String? name, required Map<String, Object?> definition}) async {
    updated.add(definition);
    return super.updateProgram(id, name: name, definition: definition);
  }
}

Future<_Repo> _pump(WidgetTester tester, {bool phases = false}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = _Repo();
  repo.programs['p'] = Program(id: 'p', name: '내 루틴', builtIn: false, dayCount: 2, definition: _def(phases: phases));
  repo.programs['t'] = Program(id: 't', name: '템플릿 하나', builtIn: true, dayCount: 2, definition: _def());
  final router = GoRouter(
    initialLocation: Routes.programEditorFor(programId: 'p'),
    routes: [
      GoRoute(path: Routes.programs, builder: (_, _) => const Scaffold(body: Text('programs-page'))),
      GoRoute(
        path: Routes.programEditor,
        builder: (_, s) => ProgramEditorPage(programId: s.uri.queryParameters['programId']),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
        settingsProvider.overrideWith(() => FixedSettings(const Settings())),
        programRepositoryProvider.overrideWithValue(repo),
        exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트')])),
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

Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('editor-save')));
  await tester.tap(find.byKey(const Key('editor-save')));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  test('세트 요약: RPE·RIR 하중', () {
    expect(setSummary(AppLocalizationsKo(), {'count': 1, 'reps': 5, 'load': {'type': 'RPE', 'rpe': 8, 'of': 'squat'}}, WeightUnit.KG), '1×5 · RPE 8');
    expect(setSummary(AppLocalizationsKo(), {'count': 3, 'reps': 5, 'load': {'type': 'RPE', 'rir': 3}}, WeightUnit.KG), '3×5 · RIR 3');
    expect(setSummary(AppLocalizationsKo(), {'count': 1, 'reps': 5, 'load': {'type': 'RPE', 'rpe': 7.5}}, WeightUnit.KG), '1×5 · RPE 7.5');
  });

  testWidgets('RPE 하중: 종류를 고르면 rpe 기본 8, 값을 바꾸고 RIR로 바꿔 저장하면 정의에 그대로 들어간다', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, find.byKey(const Key('day-card-0')));
    await _tap(tester, find.byKey(const Key('ex-add-set-0')));

    await _tap(tester, find.byKey(const Key('set-loadType-WORKING')));
    await tester.tap(find.text('RPE(힘든 정도)').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('set-rpe-mode')), findsOneWidget);
    expect(tester.widget<TextField>(find.descendant(of: find.byKey(const Key('set-rpe-rpe')), matching: find.byType(TextField))).controller!.text, '8');
    await tester.enterText(find.byKey(const Key('set-rpe-rpe')), '8.5');
    await tester.tap(find.byKey(const Key('sheet-submit')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('set-line-0-1'))).data, contains('RPE 8.5'));

    // 두 번째 세트: RIR 3
    await _tap(tester, find.byKey(const Key('ex-add-set-0')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('set-rpe-mode')), matching: find.text('RIR')));
    await tester.enterText(find.byKey(const Key('set-rpe-rir')), '3');
    await tester.tap(find.byKey(const Key('sheet-submit')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('set-line-0-2'))).data, contains('RIR 3'));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await _save(tester);
    final sets = ((((repo.updated.single['days'] as List)[0] as Map)['exercises'] as List)[0] as Map)['sets'] as List;
    expect((sets[1] as Map)['load'], {'type': 'RPE', 'rpe': 8.5});
    expect((sets[2] as Map)['load'], {'type': 'RPE', 'rir': 3});
  });

  testWidgets('기간: N주를 고르면 durationWeeks·onEnd가 저장되고, 계속으로 돌리면 둘 다 빠진다', (tester) async {
    final repo = await _pump(tester);
    expect(find.byKey(const Key('editor-durationWeeks')), findsNothing);
    expect(find.byKey(const Key('editor-onend')), findsNothing);
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-period-mode')), matching: find.text('N주')));
    expect(find.byKey(const Key('editor-durationWeeks')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('editor-durationWeeks')), '8');
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-onend')), matching: find.text('다시 처음부터')));
    await _save(tester);
    expect(repo.updated.last['durationWeeks'], 8);
    expect(repo.updated.last['onEnd'], {'type': 'REPEAT'});
  });

  testWidgets('기간: 다른 프로그램으로 이어서 + TM 이어받기 끔', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-period-mode')), matching: find.text('N주')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-onend')), matching: find.textContaining('다른 프로그램')));
    // 고르기 시트가 자동으로 열린다
    await tester.tap(find.byKey(const Key('next-program-t')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('next-program-submit')));
    await tester.pumpAndSettle();
    expect(find.text('템플릿 하나'), findsWidgets);
    await _tap(tester, find.byKey(const Key('editor-onend-carry')));
    await _save(tester);
    expect(repo.updated.last['durationWeeks'], 12);
    expect(repo.updated.last['onEnd'], {'type': 'NEXT_PROGRAM', 'programId': 't', 'carryTm': false});
  });

  testWidgets('기간: 계속으로 돌리면 durationWeeks·onEnd가 둘 다 빠진다', (tester) async {
    final repo = await _pump(tester);
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-period-mode')), matching: find.text('N주')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-onend')), matching: find.text('끝내기')));
    await _tap(tester, find.descendant(of: find.byKey(const Key('editor-period-mode')), matching: find.text('계속')));
    expect(find.byKey(const Key('editor-onend')), findsNothing);
    await _save(tester);
    expect(repo.updated.last.containsKey('durationWeeks'), isFalse);
    expect(repo.updated.last.containsKey('onEnd'), isFalse);
  });

  testWidgets('단계가 있는 정의: 읽기 전용으로 보이고 저장하면 그대로 유지된다', (tester) async {
    final repo = await _pump(tester, phases: true);
    expect(find.byKey(const Key('editor-phases-note')), findsOneWidget);
    expect(find.text('1. 근비대 · 4주'), findsOneWidget);
    expect(find.text('2. 근력 · 3주'), findsOneWidget);
    // 기간(N주) 선택은 단계 정의엔 없다
    expect(find.byKey(const Key('editor-period-mode')), findsNothing);
    await tester.enterText(find.byKey(const Key('editor-name')), '이름만 바꿈');
    await _save(tester);
    final out = repo.updated.single;
    expect(out['phases'], _def(phases: true)['phases']);
    expect(out['onEnd'], {'type': 'REPEAT'});
    expect(out.containsKey('durationWeeks'), isFalse);
  });
}
