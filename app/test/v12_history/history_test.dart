// v1.2 이력: DTO 관대한 읽기, 프로그램 revision 목록·되돌리기(409 문구), 인스턴스 변경 목록·되돌리기, 원본 변경 안내 줄.
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/history_dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/programs/history/history_common.dart';
import 'package:fitlog/features/programs/instance_detail_page.dart';
import 'package:fitlog/features/programs/program_detail_page.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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

Map<String, Object?> _def(String name, {int days = 2}) => {
  'schemaVersion': 1,
  'name': name,
  'lifts': {
    'squat': {'exercise': {'id': 'ex-squat'}},
  },
  'days': [
    for (var i = 0; i < days; i++)
      {
        'key': 'D$i',
        'name': 'Day $i',
        'exercises': [
          {'lift': 'squat', 'sets': [{'count': 5, 'reps': 5, 'load': {'type': 'WORKING'}}]},
        ],
      },
  ],
};

Program _prog({int? revision, bool builtIn = false}) => Program(
  id: 'p1',
  name: '내 루틴',
  builtIn: builtIn,
  dayCount: 2,
  definition: _def('내 루틴'),
  revision: revision,
);

Instance _inst({bool stale = false, InstanceStatus status = InstanceStatus.ACTIVE}) => Instance(
  id: 'i1',
  programId: 'p1',
  name: '내 진행',
  status: status,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 11, 26),
  state: const InstanceState(tm: {'squat': 100}, working: {'squat': 90}, week: 1, cycle: 1, seq: 0),
  stale: stale,
);

class _Repo extends MemoryProgramRepository {
  Object? restoreError;
  Object? listError;
  @override
  Future<void> restoreProgramRevision(String programId, int revision, {bool applyToInstances = false, int? expectedRevision}) async {
    if (restoreError != null) throw restoreError!;
    return super.restoreProgramRevision(programId, revision, applyToInstances: applyToInstances, expectedRevision: expectedRevision);
  }

  @override
  Future<List<ProgramRevisionEntry>> programRevisions(String programId) async {
    if (listError != null) throw listError!;
    return super.programRevisions(programId);
  }

  @override
  Future<List<InstanceChange>> listInstanceChanges(String instanceId) async {
    if (listError != null) throw listError!;
    return super.listInstanceChanges(instanceId);
  }
}

class _Env {
  _Env() {
    repo.programs['p1'] = _prog(revision: 3);
    repo.revisions['p1'] = [
      ProgramRevisionEntry(
        revision: 3,
        name: '내 루틴',
        actor: 'AI',
        actorLabel: 'ChatGPT',
        reason: '볼륨 줄임',
        createdAt: DateTime.utc(2026, 12, 2, 5, 30),
        definition: _def('내 루틴', days: 3),
      ),
      ProgramRevisionEntry(revision: 2, name: '내 루틴', actor: 'USER', restoredFrom: 1, definition: _def('내 루틴')),
      ProgramRevisionEntry(revision: 1, name: '처음 루틴', actor: 'TRAINER', actorLabel: '김코치', definition: _def('처음 루틴', days: 4)),
    ];
    cache = MemoryPlanCache(repo);
  }

  final repo = _Repo();
  late final MemoryPlanCache cache;
  final exercises = MemoryExerciseRepository(seed: [_ex('ex-squat', '스쿼트')]);

  Future<void> pump(WidgetTester tester, String initial) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/programs/:id', builder: (_, s) => ProgramDetailPage(programId: s.pathParameters['id']!)),
        GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
      ],
    );
    final List<Override> overrides = [
      authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
      settingsProvider.overrideWith(() => FixedSettings(const Settings())),
      programRepositoryProvider.overrideWithValue(repo),
      planCacheProvider.overrideWithValue(cache),
      exerciseRepositoryProvider.overrideWithValue(exercises),
      sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
      scheduledWorkoutRepositoryProvider.overrideWithValue(MemoryScheduledWorkoutRepository()),
      syncServiceProvider.overrideWithValue(NoopSyncService()),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 2, 3)),
      deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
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

Future<void> _openMenu(WidgetTester tester, String menuKey, String itemKey) async {
  await tester.tap(find.byKey(Key(menuKey)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(itemKey)));
  await tester.pumpAndSettle();
}

void main() {
  group('DTO 관대한 읽기', () {
    test('Program·Instance: 새 필드가 없으면 null·false', () {
      final p = Program.fromJson({'id': 'p', 'name': 'n', 'builtIn': false, 'dayCount': 1, 'definition': <String, Object?>{}});
      expect(p.revision, isNull);
      final i = Instance.fromJson({
        'id': 'i',
        'programId': 'p',
        'name': 'n',
        'status': 'ACTIVE',
        'skipPolicy': 'SHIFT',
        'startDate': '2026-12-01',
      });
      expect(i.definitionRevision, isNull);
      expect(i.programRevision, isNull);
      expect(i.stale, isFalse);
    });

    test('Program·Instance: 새 필드를 읽는다', () {
      final p = Program.fromJson({'id': 'p', 'name': 'n', 'builtIn': false, 'dayCount': 1, 'definition': <String, Object?>{}, 'revision': 4});
      expect(p.revision, 4);
      final i = Instance.fromJson({
        'id': 'i',
        'programId': 'p',
        'name': 'n',
        'status': 'ACTIVE',
        'skipPolicy': 'SHIFT',
        'startDate': '2026-12-01',
        'definitionRevision': 2,
        'programRevision': 4,
        'stale': true,
      });
      expect((i.definitionRevision, i.programRevision, i.stale), (2, 4, true));
    });

    test('revision 줄: 빠진 필드는 null, 모르는 주체는 자동, revision이 없으면 버린다', () {
      final e = ProgramRevisionEntry.tryParse({'revision': 2})!;
      expect((e.name, e.actor, e.reason, e.restoredFrom, e.createdAt, e.definition), ('', null, null, null, null, null));
      expect(e.actorText, '자동');
      expect(ProgramRevisionEntry.tryParse({'name': 'x'}), isNull);
      expect(ProgramRevisionEntry.tryParse('x'), isNull);
      final full = ProgramRevisionEntry.tryParse({
        'revision': 3,
        'name': 'n',
        'actor': 'AI',
        'actorLabel': 'ChatGPT',
        'restoredFrom': 1,
        'createdAt': '2026-12-02T05:30:00Z',
      })!;
      expect(full.actorText, 'AI(ChatGPT)');
      expect(full.restoredFrom, 1);
      expect(full.createdAt, DateTime.utc(2026, 12, 2, 5, 30));
    });

    test('주체 문구', () {
      expect(changeActorLabel('TRAINER', '김코치'), '트레이너(김코치)');
      expect(changeActorLabel('TRAINER', null), '트레이너');
      expect(changeActorLabel('USER', null), '나');
      expect(changeActorLabel('SYSTEM', null), '자동');
      expect(changeActorLabel('FUTURE', null), '자동');
    });

    test('변경 줄: 모르는 종류는 other, id 없으면 버리고, 되돌릴 수 있는 줄 판단', () {
      expect(InstanceChange.tryParse({'kind': 'ADJUST'}), isNull);
      final o = InstanceChange.tryParse({'id': 7, 'kind': 'NEW_KIND'})!;
      expect(o.id, '7');
      expect(o.kind, InstanceChangeKind.other);
      expect(o.revertable, isFalse);
      for (final k in ['DEFINITION', 'SWAP', 'ADJUST', 'STATUS']) {
        expect(InstanceChange.tryParse({'id': 'c', 'kind': k})!.revertable, isTrue, reason: k);
        expect(InstanceChange.tryParse({'id': 'c', 'kind': k, 'revertedBy': 'r'})!.revertable, isFalse, reason: k);
      }
      for (final k in ['START', 'REVERT']) {
        expect(InstanceChange.tryParse({'id': 'c', 'kind': k})!.revertable, isFalse, reason: k);
      }
    });

    test('ADJUST 요약은 종목 단위로 표시한다', () {
      final c = InstanceChange.tryParse({
        'id': 'c',
        'kind': 'ADJUST',
        'before': {'working': {'squat': 100}},
        'after': {'working': {'squat': 105}},
      })!;
      String name(String k) => '스쿼트';
      expect(describeChange(c, liftName: name, unitOf: (_) => WeightUnit.KG), '스쿼트 작업 무게 100 → 105kg');
      expect(describeChange(c, liftName: name, unitOf: (_) => WeightUnit.LB), '스쿼트 작업 무게 220.5 → 231.5lb');
    });

    test('상태·정의 요약', () {
      String name(String k) => k;
      WeightUnit unit(String k) => WeightUnit.KG;
      final s = InstanceChange.tryParse({
        'id': 'c',
        'kind': 'STATUS',
        'before': {'status': 'ACTIVE', 'skipPolicy': 'SHIFT'},
        'after': {'status': 'PAUSED', 'skipPolicy': 'SHIFT'},
      })!;
      expect(describeChange(s, liftName: name, unitOf: unit), '진행 중 → 일시정지');
      final d = InstanceChange.tryParse({
        'id': 'c',
        'kind': 'DEFINITION',
        'before': {'definitionRevision': 1},
        'after': {'definitionRevision': 2},
      })!;
      expect(describeChange(d, liftName: name, unitOf: unit), '프로그램 정의 r1 → r2');
      expect(describeChange(InstanceChange.tryParse({'id': 'c', 'kind': 'START'})!, liftName: name, unitOf: unit), isNull);
    });
  });

  group('프로그램 변경 이력', () {
    testWidgets('내 프로그램만 메뉴에 나오고, 목록에 시각·주체·사유·되돌림이 보인다', (tester) async {
      final env = _Env();
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      expect(find.text('r3 · 내 루틴'), findsOneWidget);
      expect(find.textContaining('AI(ChatGPT)'), findsOneWidget);
      expect(find.text('볼륨 줄임'), findsOneWidget);
      expect(find.text('되돌림: r1'), findsOneWidget);
      expect(find.textContaining('트레이너(김코치)'), findsOneWidget);
      expect(find.textContaining('나'), findsWidgets);
      expect(find.text('현재'), findsOneWidget);
      // 시각은 기기 시간대(테스트는 UTC 아닐 수도 있어 형식만 확인).
      expect(find.textContaining(RegExp(r'12/\d \d\d:\d\d · AI\(ChatGPT\)')), findsOneWidget);
    });

    testWidgets('기본 템플릿에는 변경 이력 메뉴가 없다', (tester) async {
      final env = _Env();
      env.repo.programs['p1'] = _prog(builtIn: true);
      await env.pump(tester, '/programs/p1');
      await tester.tap(find.byKey(const Key('program-detail-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('program-copy-edit')), findsOneWidget);
      expect(find.byKey(const Key('program-history')), findsNothing);
    });

    testWidgets('옛 서버(404)는 친절한 빈 상태', (tester) async {
      final env = _Env();
      env.repo.listError = const ApiException(statusCode: 404, code: 'NOT_FOUND', message: 'x');
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      expect(find.byKey(const Key('history-unsupported')), findsOneWidget);
      expect(find.text('서버가 아직 지원하지 않아요'), findsOneWidget);
    });

    testWidgets('목록이 비면 안내', (tester) async {
      final env = _Env();
      env.repo.revisions['p1'] = [];
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      expect(find.byKey(const Key('history-empty')), findsOneWidget);
    });

    testWidgets('한 버전 요약 → 되돌리기 확인(진행 중에도 적용 기본 켬) → restore 호출', (tester) async {
      final env = _Env();
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      await tester.tap(find.byKey(const Key('revision-row-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('revision-name')), findsOneWidget);
      expect(find.text('처음 루틴'), findsOneWidget);
      expect(find.textContaining('4일 구성'), findsOneWidget);
      expect(find.byKey(const Key('program-day-D3')), findsOneWidget);
      await tester.tap(find.byKey(const Key('revision-restore')));
      await tester.pumpAndSettle();
      final box = tester.widget<CheckboxListTile>(find.byKey(const Key('restore-apply-instances')));
      expect(box.value, isTrue);
      await tester.tap(find.byKey(const Key('restore-confirm-ok')));
      await tester.pumpAndSettle();
      final call = env.repo.restoreCalls.single;
      expect((call.programId, call.revision, call.applyToInstances, call.expectedRevision), ('p1', 1, true, 3));
      expect(find.text('r1 버전으로 되돌렸어요'), findsOneWidget);
    });

    testWidgets('체크를 끄면 applyToInstances false', (tester) async {
      final env = _Env();
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      await tester.tap(find.byKey(const Key('revision-row-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('revision-restore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('restore-apply-instances')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('restore-confirm-ok')));
      await tester.pumpAndSettle();
      expect(env.repo.restoreCalls.single.applyToInstances, isFalse);
    });

    testWidgets('409면 다른 곳에서 먼저 바뀌었다는 문구를 보이고 시트는 유지', (tester) async {
      final env = _Env();
      env.repo.restoreError = const ApiException(statusCode: 409, code: 'CONFLICT', message: 'revision 4');
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      await tester.tap(find.byKey(const Key('revision-row-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('revision-restore')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('restore-confirm-ok')));
      await tester.pumpAndSettle();
      expect(find.text('다른 곳에서 먼저 바뀌었어요. 새로고침해 주세요'), findsOneWidget);
      expect(find.byKey(const Key('revision-restore')), findsOneWidget);
    });

    testWidgets('현재 버전에는 되돌리기 버튼이 눌리지 않는다', (tester) async {
      final env = _Env();
      await env.pump(tester, '/programs/p1');
      await _openMenu(tester, 'program-detail-menu', 'program-history');
      await tester.tap(find.byKey(const Key('revision-row-3')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('revision-restore'))).onPressed, isNull);
    });
  });

  group('인스턴스', () {
    testWidgets('stale이면 배너와 최신 정의 적용(확인 후 원본 정의로 교체)', (tester) async {
      final env = _Env();
      env.repo.instances['i1'] = _inst(stale: true);
      env.repo.plans['i1'] = const [];
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.text('원본 프로그램이 바뀌었어요'), findsOneWidget);
      await tester.tap(find.byKey(const Key('instance-stale-apply')));
      await tester.pumpAndSettle();
      expect(env.repo.instanceDefinitions, isEmpty, reason: '확인 전에는 보내지 않는다');
      await tester.tap(find.byKey(const Key('stale-apply-confirm-ok')));
      await tester.pumpAndSettle();
      expect(env.repo.instanceDefinitions['i1'], env.repo.programs['p1']!.definition);
    });

    testWidgets('stale이 아니거나 끝난 진행에는 배너가 없다', (tester) async {
      final env = _Env();
      env.repo.instances['i1'] = _inst();
      env.repo.plans['i1'] = const [];
      await env.pump(tester, Routes.instanceDetail('i1'));
      expect(find.byKey(const Key('instance-stale-banner')), findsNothing);

      final env2 = _Env();
      env2.repo.instances['i1'] = _inst(stale: true, status: InstanceStatus.FINISHED);
      env2.repo.plans['i1'] = const [];
      await env2.pump(tester, Routes.instanceDetail('i1'));
      expect(find.byKey(const Key('instance-stale-banner')), findsNothing);
    });

    testWidgets('변경 목록: 종류·주체·요약, 되돌림 표시, 되돌릴 수 있는 줄만 버튼', (tester) async {
      final env = _Env();
      env.repo.instances['i1'] = _inst();
      env.repo.plans['i1'] = const [];
      env.repo.changes['i1'] = [
        InstanceChange.tryParse({
          'id': 'c3',
          'kind': 'ADJUST',
          'actor': 'AI',
          'actorLabel': 'ChatGPT',
          'before': {'working': {'squat': 100}},
          'after': {'working': {'squat': 105}},
        })!,
        InstanceChange.tryParse({'id': 'c2', 'kind': 'DEFINITION', 'actor': 'USER', 'revertedBy': 'c4'})!,
        InstanceChange.tryParse({'id': 'c1', 'kind': 'START', 'actor': 'USER'})!,
      ];
      await env.pump(tester, Routes.instanceDetail('i1'));
      await _openMenu(tester, 'instance-menu', 'instance-history');
      expect(find.text('무게 조정'), findsOneWidget);
      expect(find.text('스쿼트 작업 무게 100 → 105kg'), findsOneWidget);
      expect(find.textContaining('AI(ChatGPT)'), findsOneWidget);
      expect(find.text('정의 변경'), findsOneWidget);
      expect(find.text('시작'), findsOneWidget);
      expect(find.byKey(const Key('change-reverted-c2')), findsOneWidget);
      expect(find.byKey(const Key('change-revert-c3')), findsOneWidget);
      expect(find.byKey(const Key('change-revert-c2')), findsNothing);
      expect(find.byKey(const Key('change-revert-c1')), findsNothing);

      await tester.tap(find.byKey(const Key('change-revert-c3')));
      await tester.pumpAndSettle();
      expect(env.repo.revertCalls, isEmpty);
      await tester.tap(find.byKey(const Key('revert-confirm-ok')));
      await tester.pumpAndSettle();
      expect(env.repo.revertCalls.single, (instanceId: 'i1', changeId: 'c3'));
    });

    testWidgets('옛 서버(404)는 친절한 빈 상태', (tester) async {
      final env = _Env();
      env.repo.instances['i1'] = _inst();
      env.repo.plans['i1'] = const [];
      env.repo.listError = const ApiException(statusCode: 404, code: 'NOT_FOUND', message: '');
      await env.pump(tester, Routes.instanceDetail('i1'));
      await _openMenu(tester, 'instance-menu', 'instance-history');
      expect(find.text('서버가 아직 지원하지 않아요'), findsOneWidget);
    });
  });
}
