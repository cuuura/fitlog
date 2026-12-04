// 패키지 E(웹 이번 주·계획 달력) 테스트 공통: 가짜 데이터와 작은 라우터.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/muscle_fatigue_dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/ids.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/features/web/week/web_week_providers.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/app_env.dart';

/// 오늘 = 2026-11-30(월). 기기 시간대와 상관없이 같은 날이 되도록 정오 근처 UTC.
DateTime get webToday => DateTime.utc(2026, 11, 30, 3);

PlannedWorkout pw(
  String inst,
  int seq,
  String dayKey,
  String dayName, {
  required int dayIndex,
  int week = 3,
  DateTime? date,
  String exerciseId = 'ex-bench',
  double weight = 95,
  int reps = 1,
  bool amrap = true,
  String? phaseKey,
}) => PlannedWorkout(
  instanceId: inst,
  planSeq: seq,
  dayIndex: dayIndex,
  dayKey: dayKey,
  dayName: dayName,
  week: week,
  cycle: 1,
  scheduledDate: date,
  phaseKey: phaseKey,
  phaseName: phaseKey,
  exercises: [
    PlannedExercise(
      key: 'main',
      exerciseId: exerciseId,
      accessory: false,
      sets: [
        PlannedSet(plannedSetKey: 'w', targetReps: 5, targetWeightKg: weight * 0.6, isAmrap: false, isWarmup: true),
        PlannedSet(plannedSetKey: 'a', targetReps: 5, targetWeightKg: weight - 10, isAmrap: false, isWarmup: false),
        PlannedSet(plannedSetKey: 'b', targetReps: reps, targetWeightKg: weight, isAmrap: amrap, isWarmup: false),
      ],
    ),
    const PlannedExercise(
      key: 'acc',
      exerciseId: 'ex-pullup',
      accessory: true,
      sets: [PlannedSet(plannedSetKey: 'c', targetReps: 10, isAmrap: false, isWarmup: false)],
    ),
  ],
);

Instance webInstance(
  String id,
  String name, {
  SkipPolicy policy = SkipPolicy.FIXED_DATE,
  int weeksDone = 2,
  int? totalWeeks = 12,
  int seq = 3,
  List<String>? weekdays,
}) => Instance(
  id: id,
  programId: 'p-$id',
  name: name,
  status: InstanceStatus.ACTIVE,
  skipPolicy: policy,
  startDate: DateTime(2026, 11, 9),
  state: InstanceState(week: 3, cycle: 1, seq: seq),
  weeksDone: weeksDone,
  totalWeeks: totalWeeks,
  definition: {
    'days': weekdays == null
        ? [
            for (var i = 0; i < 3; i++) {'key': 'D$i'},
          ]
        : [
            for (var i = 0; i < weekdays.length; i++) {'key': 'D$i', 'weekday': weekdays[i]},
          ],
  },
);

/// 목업과 같은 모양의 한 주: nSuns(FIXED_DATE) 3회, 5/3/1 BBB(SHIFT) 2회, 12/2 예정 운동 1건.
Future<AppEnv> seedWeek({bool programs = true, bool scheduled = true}) async {
  final env = AppEnv(start: webToday);
  if (programs) {
    final a = webInstance('inst-a', 'nSuns 5/3/1 LP');
    final b = webInstance('inst-b', '5/3/1 BBB', policy: SkipPolicy.SHIFT, weeksDone: 1, totalWeeks: 4, seq: 1);
    env.programs.instances[a.id] = a;
    env.programs.instances[b.id] = b;
    env.programs.plans[a.id] = [
      pw(a.id, 4, 'D1', '벤치', dayIndex: 1, date: DateTime(2026, 11, 30)),
      pw(a.id, 5, 'D2', '데드', dayIndex: 2, date: DateTime(2026, 12, 3), exerciseId: 'ex-squat', weight: 170),
      pw(a.id, 6, 'D3', '벤치 2', dayIndex: 3, date: DateTime(2026, 12, 5), weight: 92.5, reps: 3, amrap: false),
    ];
    env.programs.plans[b.id] = [
      pw(b.id, 2, 'S', '스쿼트', dayIndex: 0, week: 2, exerciseId: 'ex-squat', weight: 130, reps: 3, phaseKey: 'main'),
      pw(b.id, 3, 'S2', '디로드 날', dayIndex: 1, week: 2, exerciseId: 'ex-squat', weight: 110, phaseKey: 'deload'),
    ];
    env.programs.fatigueResults[a.id] = const FatigueResult(
      score: 38,
      level: 'MODERATE',
      reasons: [FatigueReason(code: 'RPE', text: 'RPE 평균 8.1')],
    );
  }
  if (scheduled) {
    await env.scheduled.upsert(
      ScheduledWorkout(
        id: 'sw-1',
        plannedDate: '2026-12-02',
        title: '하체 A',
        items: [
          ScheduledItem(
            exerciseId: 'ex-squat',
            sets: [
              const ScheduledSet(targetWeightKg: 130, targetReps: 5),
              const ScheduledSet(targetWeightKg: 130, targetReps: 5),
            ],
          ),
        ],
      ),
    );
  }
  env.stats.weekly = const WeeklyVolume([
    WeekVolume(
      weekStart: '2026-11-30',
      muscles: [
        MuscleVolume(muscle: 'CHEST', sets: 8, volumeKg: 3000),
        MuscleVolume(muscle: 'QUADS', sets: 4, volumeKg: 2000),
      ],
      totalSets: 12,
    ),
  ]);
  return env;
}

/// 끝난 세션 하나: 목표 5회 중 [reps]회를 한 세트.
Future<String> doneSession(AppEnv env, DateTime start, {required int reps}) async {
  env.now = start;
  final s = await env.sessions.startSession(tz: 'Asia/Seoul');
  final se = await env.sessions.addExercise(s.id, 'ex-bench');
  await env.sessions.addSet(
    se.id,
    WorkoutSet(id: newId(), position: 0, weightKg: 100, reps: reps, targetReps: 5, completedAt: start),
  );
  env.now = start.add(const Duration(hours: 1));
  await env.sessions.endSession(s.id);
  env.now = webToday;
  return s.id;
}

class WebHarness {
  WebHarness(this.env);
  final AppEnv env;
  late GoRouter router;
  String get location {
    final cfg = router.routerDelegate.currentConfiguration;
    final last = cfg.last;
    // context.push로 연 화면은 명령형 매치라 마지막 매치의 uri가 실제 주소다.
    return last is ImperativeRouteMatch ? last.matches.uri.toString() : cfg.uri.toString();
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(1280, 900),
    List<Override> extra = const [],
    MuscleFatigueResult? conflicts,
    Key? boundaryKey,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    router = GoRouter(
      initialLocation: '/page',
      routes: [
        GoRoute(path: '/page', builder: (_, _) => page),
        GoRoute(path: '/plan', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/programs', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/program-editor', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/scheduled/new', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/scheduled/:id/edit', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/sessions/:id', builder: (_, _) => const SizedBox()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...env.overrides,
          webMuscleFatigueProvider.overrideWith((ref) async => conflicts ?? const MuscleFatigueResult()),
          ...extra,
        ],
        child: RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
          locale: const Locale('ko'),
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
        ),
        ),
      ),
    );
    await settle(tester, 12);
  }
}
