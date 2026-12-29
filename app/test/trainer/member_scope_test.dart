// v2.0 트레이너: 회원 기준 조회(계약 3.6) 경로, 배정 프로그램 직접 고치기, 회원 분석 화면(ProviderScope 덮어쓰기).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/api_providers.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/api/trainer_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/remote/member_program_repository.dart';
import 'package:fitlog/features/analysis/analysis_dashboard_page.dart';
import 'package:fitlog/features/analysis/analysis_detail_page.dart';
import 'package:fitlog/features/trainer/member_analysis_scope.dart';
import 'package:fitlog/features/trainer/member_detail_page.dart';
import 'package:fitlog/features/trainer/trainer_providers.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixed_providers.dart';
import '../v15_analysis/fake_analysis.dart' hide FixedSettings;
import 'fake_trainer_repository.dart';

/// 요청을 기록하고 경로별로 정해 둔 응답을 돌려주는 어댑터. 경로는 forMember 가 바꾼 뒤의 값.
class _Adapter implements HttpClientAdapter {
  final calls = <String>[];
  final Map<String, Object?> replies = {};
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    final key = '${o.method} ${o.path}';
    calls.add(key);
    final hit = replies[key];
    return ResponseBody.fromString(
      jsonEncode(hit ?? {'error': {'code': 'NOT_STUBBED', 'message': key}}),
      hit == null ? 500 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

ApiClient _client(_Adapter a) => ApiClient(Dio(BaseOptions(baseUrl: 'http://test', contentType: 'application/json'))..httpClientAdapter = a);

const _def = {'name': '5x5', 'days': []};
Map<String, Object?> _program(String id) => {'id': id, 'name': '5x5', 'builtIn': false, 'dayCount': 3, 'definition': _def};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('시작 화면 회원 기준 조회(계약 3.6)', () {
    test('forMember 가 추천 경로도 회원 경로로 바꾼다', () {
      expect(ApiClient.memberScopedPath('/v1/recommendations/accessories', 'M'), '/v1/trainer/members/M/recommendations/accessories');
      expect(ApiClient.memberScopedPath('/v1/recommendationsX', 'M'), '/v1/recommendationsX');
    });

    test('프로그램·검증·제안·미리보기·보조·피로도·슬롯 후보·추천이 전부 회원 경로, 제안 무게는 그대로 보존', () async {
      final a = _Adapter();
      const m = '/v1/trainer/members/M';
      a.replies['GET $m/programs/p1'] = _program('p1');
      a.replies['POST $m/programs/validate'] = _program('p1');
      a.replies['GET $m/programs/p1/suggest'] = [
        {'key': 'squat', 'exerciseId': 'e1', 'needs': 'TM', 'oneRmKg': 140.0, 'suggestedKg': 126.0},
      ];
      a.replies['GET $m/program-instances/i1/accessories'] = <Object>[];
      a.replies['GET $m/program-instances/i1/slot-candidates'] = {'items': <Object>[]};
      a.replies['GET $m/recommendations/accessories'] = {'items': <Object>[]};
      final repo = MemberAssigningProgramRepository(_client(a), 'M');

      await repo.getProgram('p1');
      await repo.validateProgram(_def);
      final s = await repo.suggest('p1');
      expect(s.single.suggestedKg, 126.0); // 트레이너 값이 아니라 회원 1RM 기준 값을 지우지 않는다
      expect(s.single.oneRmKg, 140.0);
      await repo.accessories('i1');
      await repo.slotCandidates('i1', 'squat', locationId: 'L');
      await repo.recommendAccessories('i1', limit: 3);
      // 미리보기·피로도는 응답 모양과 무관하게 보낸 경로만 본다.
      await repo.previewStart('p1', StartPreviewRequest(startDate: DateTime.utc(2026, 12, 1), tz: 'Asia/Seoul')).then((_) {}, onError: (_) {});
      await repo.fatigue('i1', sleep: 3).then((_) {}, onError: (_) {});

      expect(a.calls, containsAll([
        'GET $m/programs/p1',
        'POST $m/programs/validate',
        'GET $m/programs/p1/suggest',
        'POST $m/programs/p1/preview',
        'GET $m/program-instances/i1/accessories',
        'GET $m/program-instances/i1/fatigue',
        'GET $m/program-instances/i1/slot-candidates',
        'GET $m/recommendations/accessories',
      ]));
      expect(a.calls.where((c) => !c.contains('/trainer/members/M/')), isEmpty, reason: '내 계정 경로로 샌 요청이 없어야 한다');
    });
  });

  group('배정 프로그램 직접 고치기', () {
    test('updateProgram 은 PUT /v1/trainer/members/{m}/programs/{id} 로 definition 을 보낸다', () async {
      final a = _Adapter();
      a.replies['PUT /v1/trainer/members/M/programs/p1'] = _program('p1');
      final repo = MemberAssigningProgramRepository(_client(a), 'M');
      await repo.updateProgram('p1', definition: _def);
      expect(a.calls, ['PUT /v1/trainer/members/M/programs/p1']);
    });

    List<Override> overrides(FakeTrainerRepository repo) => [
      trainerRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
      settingsProvider.overrideWith(() => FixedSettings()),
    ];

    testWidgets('프로그램 목록: 내가 배정한 것에만 편집 메뉴, 누르면 회원 모드 편집 경로', (tester) async {
      final repo = FakeTrainerRepository(members_: const [])
        ..programRows = const [
          MemberProgramRow(id: 'p-mine', name: '내가 준 5x5', assignedByMe: true),
          MemberProgramRow(id: 'p-own', name: '회원 자체 루틴'),
        ];
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const MemberDetailPage(memberId: 'm1')),
          GoRoute(path: '/members/:id/programs/:pid/edit', builder: (_, s) => Scaffold(body: Text('edit ${s.pathParameters['id']} ${s.pathParameters['pid']}'))),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(repo),
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.light(),
            locale: const Locale('ko'),
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member-tab-programs')));
      await tester.pumpAndSettle();
      expect(find.text('내가 준 5x5'), findsOneWidget);
      expect(find.text('회원 자체 루틴'), findsOneWidget);
      // 더보기(⋮) 메뉴는 내가 배정한 줄에만 있다.
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('member-program-edit-p-mine')), findsOneWidget);
      await tester.tap(find.byKey(const Key('member-program-edit-p-mine')));
      await tester.pumpAndSettle();
      expect(find.text('edit m1 p-mine'), findsOneWidget);
    });
  });

  group('회원 분석(ProviderScope 덮어쓰기)', () {
    testWidgets('대시보드·상세가 /v1/trainer/members/{m}/analysis/* 를 읽고 내 저장소는 건드리지 않는다', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final a = _Adapter();
      a.replies['GET /v1/trainer/members/M/analysis/overview'] = richOverviewJson();
      a.replies['GET /v1/trainer/members/M/analysis/plateau'] = plateauJson();
      final mine = FakeAnalysisRepo(); // 내 분석 저장소: 호출되면 안 된다
      final router = GoRouter(
        initialLocation: '/members/M/analysis',
        routes: [
          GoRoute(path: '/members/:id/analysis', builder: (_, s) => MemberAnalysisScope(memberId: s.pathParameters['id']!, child: const AnalysisDashboardPage())),
          GoRoute(
            path: '/members/:id/analysis/:tool',
            builder: (_, s) => MemberAnalysisScope(memberId: s.pathParameters['id']!, child: AnalysisDetailPage(tool: s.pathParameters['tool']!)),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [...analysisOverrides(mine), apiClientProvider.overrideWithValue(_client(a))],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.light(),
            locale: const Locale('ko'),
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(a.calls, contains('GET /v1/trainer/members/M/analysis/overview'));
      expect(mine.overviewCalls, 0);
      expect(find.text('회원 분석'), findsOneWidget);
      expect(find.text('다음 배정 판단'), findsOneWidget);
      expect(find.byKey(const Key('decision-view-program')), findsNothing, reason: '회원 모드에는 버튼이 없다');

      // '자세히'를 누르면 회원 경로의 상세로, 대시보드로 돌아가기도 회원 경로로.
      await tester.tap(find.byKey(const Key('overview-more-exercises')));
      await tester.pumpAndSettle();
      expect(a.calls, contains('GET /v1/trainer/members/M/analysis/plateau'));
      expect(router.state.uri.path, '/members/M/analysis/plateau');
      expect(find.descendant(of: find.byKey(const Key('analysis-back')), matching: find.text('회원 분석')), findsOneWidget);
      await tester.tap(find.byKey(const Key('analysis-back')));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/members/M/analysis');
      expect(a.calls.where((c) => c.contains('/v1/analysis/')), isEmpty);
    });

    testWidgets('목표 예측은 읽기 전용: 추가 버튼이 없다', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final a = _Adapter();
      a.replies['GET /v1/trainer/members/M/analysis/goal-forecast'] = {'goals': <Object>[], 'items': <Object>[]};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [...analysisOverrides(FakeAnalysisRepo()), apiClientProvider.overrideWithValue(_client(a))],
          child: MaterialApp(
            theme: AppTheme.light(),
            locale: const Locale('ko'),
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MemberAnalysisScope(memberId: 'M', child: AnalysisDetailPage(tool: 'goal')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('goal-add')), findsNothing);
    });
  });
}
