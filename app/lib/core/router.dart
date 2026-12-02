// B1 소유(로그인 상태에 따른 redirect). 다른 WP의 화면 클래스 이름은 바꾸지 않는다.
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/ai_prompt/program_prompt_page.dart';
import '../features/admin/admin_page.dart';
import '../features/auth/change_password_page.dart';
import '../features/auth/consent_page.dart';
import '../features/me/account_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/splash_page.dart';
import '../features/ai_connect/ai_connect_page.dart';
import '../features/ai_connect/ai_hub_page.dart';
import '../features/ai_history/ai_history_detail_page.dart';
import '../features/ai_history/ai_history_page.dart';
import '../features/deletion_requests/deletion_requests_page.dart';
import '../features/exercise_merge/exercise_merge_page.dart';
import '../features/exercise_merge/merged_exercises_page.dart';
import '../features/exercise_picker/exercise_picker_page.dart';
import '../features/export/export_page.dart';
import '../features/csv_import/csv_import_page.dart';
import '../features/importing/import_page.dart';
import '../features/history/history_page.dart';
import '../features/history/session_edit_page.dart';
import '../features/first_setup/first_setup_host.dart';
import '../features/first_setup/first_setup_page.dart';
import '../features/me/me_page.dart';
import '../features/locations/locations_page.dart';
import '../features/stats/muscle_volume_page.dart';
import '../features/stats/summary_page.dart';
import '../features/shell/app_shell.dart';
import '../features/program_editor/program_editor_page.dart';
import '../features/programs/instance_detail_page.dart';
import '../features/programs/planned_session_page.dart';
import '../features/programs/program_detail_page.dart';
import '../features/programs/program_start_page.dart';
import '../features/programs/programs_page.dart';
import '../features/records/exercise_records_page.dart';
import '../features/scheduled/scheduled_edit_page.dart';
import '../features/scheduled/scheduled_list_page.dart';
import '../features/session/session_summary_page.dart';
import '../features/home/home_page.dart';
import '../features/profile/body_weight_page.dart';
import '../features/profile/profile_page.dart';
import '../features/session/active_session_page.dart';
import '../features/session/session_detail_page.dart';
import '../features/settings/settings_page.dart';
import 'auth/auth_controller.dart';
import 'routes.dart';
import '../features/progress/exercise_progress_page.dart';
import '../features/progress/session_comparison_page.dart';
import '../features/analysis/analysis_dashboard_page.dart';
import '../features/analysis/analysis_detail_page.dart';
import '../features/trainer/member_analysis_scope.dart';
import '../features/web/big3/web_big3_page.dart';
import '../features/web/plan/web_plan_page.dart';
import '../features/web/web_history_page.dart';
import '../features/web/web_mode.dart';
import '../features/web/week/web_week_page.dart';
import '../features/trainer/member_detail_page.dart';
import '../features/trainer/members_page.dart';
import '../features/trainer/my_trainers_page.dart';
import '../features/trainer/invites_page.dart';

/// 로그인 상태에 따른 이동. null이면 그대로 둔다.
String? authRedirect(AuthStatus status, String location, {String home = Routes.home}) {
  const gate = {Routes.splash, Routes.login, Routes.consent, Routes.changePassword};
  switch (status) {
    case AuthStatus.unknown:
      return location == Routes.splash ? null : Routes.splash;
    case AuthStatus.signedOut:
      return location == Routes.login ? null : Routes.login;
    case AuthStatus.needsConsent:
      return location == Routes.consent ? null : Routes.consent;
    case AuthStatus.needsPasswordChange:
      return location == Routes.changePassword ? null : Routes.changePassword;
    case AuthStatus.signedIn:
      return gate.contains(location) ? home : null;
  }
}

/// 웹은 운동 수행(/session)과 오늘 화면(/)이 없어 "이번 주"로 보낸다. 웹이 아니면 null.
String? webRedirect(String location) =>
    (location == Routes.home || location == Routes.session) ? Routes.week : null;

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AuthStatus>(ref.read(authControllerProvider));
  ref.listen<AuthStatus>(authControllerProvider, (_, next) => auth.value = next);
  ref.onDispose(auth.dispose);
  final web = ref.read(isWebProvider);
  final scheduledRoutes = <RouteBase>[
    // 하루짜리 예정 운동: 오늘 탭 아래라 하단 내비가 그대로 보인다.
    GoRoute(path: Routes.scheduled, builder: (_, _) => const ScheduledListPage()),
    GoRoute(
      path: Routes.scheduledNew,
      builder: (_, s) => ScheduledEditPage(initialDate: s.uri.queryParameters['date']),
    ),
    GoRoute(
      path: '/scheduled/:id/edit',
      builder: (_, s) => ScheduledEditPage(scheduledId: s.pathParameters['id']!),
    ),
  ];
  final historyRoutes = <RouteBase>[
    GoRoute(path: '/sessions/:id', builder: (_, s) => SessionDetailPage(sessionId: s.pathParameters['id']!)),
    GoRoute(path: '/sessions/:id/edit', builder: (_, s) => SessionEditPage(sessionId: s.pathParameters['id']!)),
    GoRoute(
        path: '/sessions/:id/summary', builder: (_, s) => SessionSummaryPage(sessionId: s.pathParameters['id']!)),
    GoRoute(
        path: '/sessions/:id/comparison',
        builder: (_, s) => SessionComparisonPage(sessionId: s.pathParameters['id']!)),
    GoRoute(
        path: '/exercises/:id/records', builder: (_, s) => ExerciseRecordsPage(exerciseId: s.pathParameters['id']!)),
    GoRoute(
        path: '/exercises/:id/progress',
        builder: (_, s) => ExerciseProgressPage(exerciseId: s.pathParameters['id']!)),
  ];
  final programRoutes = <RouteBase>[
    GoRoute(path: Routes.programs, builder: (_, _) => const ProgramsPage()),
    GoRoute(
      path: Routes.programEditor,
      builder: (_, s) => ProgramEditorPage(
        programId: s.uri.queryParameters['programId'],
        copyFromProgramId: s.uri.queryParameters['copyFrom'],
        instanceId: s.uri.queryParameters['instanceId'],
      ),
    ),
    GoRoute(path: '/programs/:id', builder: (_, s) => ProgramDetailPage(programId: s.pathParameters['id']!)),
    GoRoute(
        path: '/programs/:id/start', builder: (_, s) => ProgramStartPage(programId: s.pathParameters['id']!)),
    GoRoute(path: '/instances/:id', builder: (_, s) => InstanceDetailPage(instanceId: s.pathParameters['id']!)),
    GoRoute(
      path: '/instances/:id/plan/:planSeq',
      builder: (_, s) => PlannedSessionPage(
        instanceId: s.pathParameters['id']!,
        planSeq: int.tryParse(s.pathParameters['planSeq']!) ?? 0,
      ),
    ),
  ];
  final meRoutes = <RouteBase>[
    GoRoute(path: Routes.me, builder: (_, _) => const MePage()),
    GoRoute(path: Routes.account, builder: (_, _) => const AccountPage()),
    GoRoute(path: Routes.admin, builder: (_, _) => const AdminPage()),
    GoRoute(path: Routes.big3, builder: (_, _) => const Big3Entry()),
    GoRoute(path: Routes.locations, builder: (_, _) => const LocationsPage()),
    GoRoute(path: Routes.summary, builder: (_, _) => const SummaryPage()),
    GoRoute(path: Routes.muscleVolume, builder: (_, _) => const MuscleVolumePage()),
    GoRoute(path: Routes.settings, builder: (_, _) => const SettingsPage()),
    GoRoute(path: Routes.profile, builder: (_, _) => const ProfilePage()),
    GoRoute(path: Routes.body, builder: (_, _) => const BodyWeightPage()),
    GoRoute(path: Routes.ai, builder: (_, _) => const AiHubPage()),
    GoRoute(path: Routes.importJson, builder: (_, _) => const ImportPage()),
    GoRoute(path: Routes.aiProgramPrompt, builder: (_, _) => const ProgramPromptPage()),
    GoRoute(path: Routes.aiHistory, builder: (_, _) => const AiHistoryPage()),
    GoRoute(path: '/ai/history/:id', builder: (_, s) => AiHistoryDetailPage(batchId: s.pathParameters['id']!)),
    GoRoute(path: Routes.deletionRequests, builder: (_, _) => const DeletionRequestsPage()),
    GoRoute(path: Routes.aiConnect, builder: (_, _) => const AiConnectPage()),
    GoRoute(path: Routes.export, builder: (_, _) => const ExportPage()),
    GoRoute(path: Routes.mergedExercises, builder: (_, _) => const MergedExercisesPage()),
    GoRoute(
      path: '/exercise-merge',
      builder: (_, s) => ExerciseMergePage(
        fromId: s.uri.queryParameters['from'],
        intoId: s.uri.queryParameters['into'],
        locationId: s.uri.queryParameters['locationId'],
        machineId: s.uri.queryParameters['machineId'],
      ),
    ),
    GoRoute(path: Routes.csvImport, builder: (_, _) => const CsvImportPage()),
    GoRoute(path: Routes.myTrainers, builder: (_, _) => const MyTrainersPage()),
  ];
  // v2.0 트레이너 '회원' 탭(마지막 가지). 트레이너 모드가 꺼져 있으면 내비에 안 보이고 화면도 안내만 보인다.
  final memberRoutes = <RouteBase>[
    GoRoute(path: Routes.members, builder: (_, _) => const MembersPage()),
    GoRoute(path: Routes.memberInvites, builder: (_, _) => const InvitesPage()),
    GoRoute(path: '/members/:id', builder: (_, s) => MemberDetailPage(memberId: s.pathParameters['id']!)),
    GoRoute(
      path: '/members/:id/sessions/:sid',
      builder: (_, s) => SessionDetailPage(sessionId: s.pathParameters['sid']!, memberId: s.pathParameters['id']),
    ),
    GoRoute(
      path: '/members/:id/programs/:pid/start',
      builder: (_, s) => ProgramStartPage(programId: s.pathParameters['pid']!, memberId: s.pathParameters['id']),
    ),
    GoRoute(
      path: '/members/:id/programs/:pid/edit',
      builder: (_, s) => ProgramEditorPage(programId: s.pathParameters['pid'], memberId: s.pathParameters['id']),
    ),
    GoRoute(
      path: '/members/:id/analysis',
      builder: (_, s) => MemberAnalysisScope(memberId: s.pathParameters['id']!, child: const AnalysisDashboardPage()),
    ),
    GoRoute(
      path: '/members/:id/analysis/:tool',
      builder: (_, s) => MemberAnalysisScope(
        memberId: s.pathParameters['id']!,
        child: AnalysisDetailPage(tool: s.pathParameters['tool']!),
      ),
    ),
    GoRoute(
      path: '/members/:id/instances/:iid/edit',
      builder: (_, s) => ProgramEditorPage(instanceId: s.pathParameters['iid'], memberId: s.pathParameters['id']),
    ),
  ];
  final branches = web
      ? [
          // 웹: 이번 주 · 계획 · 프로그램 · 기록 · 분석, 그리고 내비에 없는 설정·MY 하위 화면.
          StatefulShellBranch(routes: [GoRoute(path: Routes.week, builder: (_, _) => const WebWeekPage())]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.plan, builder: (_, _) => const WebPlanPage()),
            ...scheduledRoutes,
          ]),
          StatefulShellBranch(routes: programRoutes),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.history,
              builder: (_, s) => WebHistoryPage(date: s.uri.queryParameters['date']),
            ),
            ...historyRoutes,
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.analysis, builder: (_, _) => const AnalysisDashboardPage()),
            GoRoute(
              path: '/analysis/:tool',
              builder: (_, s) => AnalysisDetailPage(tool: s.pathParameters['tool']!),
            ),
          ]),
          StatefulShellBranch(routes: meRoutes),
          StatefulShellBranch(routes: memberRoutes),
        ]
      : [
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
            ...scheduledRoutes,
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: Routes.history, builder: (_, _) => const HistoryPage()),
            ...historyRoutes,
          ]),
          StatefulShellBranch(routes: programRoutes),
          StatefulShellBranch(routes: meRoutes),
          StatefulShellBranch(routes: memberRoutes),
        ];
  return GoRouter(
    initialLocation: web ? Routes.week : Routes.home,
    refreshListenable: auth,
    redirect: (context, state) {
      final path = state.uri.path;
      final r = authRedirect(auth.value, path, home: web ? Routes.week : Routes.home);
      if (r != null) return r;
      return web ? webRedirect(path) : null;
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginPage()),
      GoRoute(path: Routes.consent, builder: (_, _) => const ConsentPage()),
      GoRoute(path: Routes.changePassword, builder: (_, _) => const ChangePasswordPage()),
      GoRoute(path: Routes.firstSetup, builder: (_, _) => const FirstSetupPage()),
      GoRoute(path: Routes.session, builder: (_, _) => const ActiveSessionPage()),
      GoRoute(path: Routes.pickExercise, builder: (_, _) => const ExercisePickerPage()),
      // 하단 내비가 보이는 화면들. 하위 화면은 속한 탭 아래에 둔다.
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => FirstSetupHost(child: AppShell(navigationShell: shell)),
        branches: branches,
      ),
    ],
  );
});