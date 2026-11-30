// v1.5 분석 화면 테스트용 가짜 저장소와 계약 예시 JSON(목업 숫자 그대로).
import 'package:fitlog/core/api/analysis_web_dto.dart';
import 'package:fitlog/core/api/api_client.dart' show ApiException;
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/features/analysis/analysis_dashboard_page.dart';
import 'package:fitlog/features/analysis/analysis_detail_page.dart';
import 'package:fitlog/features/analysis/analysis_repository.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider, exerciseMapProvider;
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const benchId = '019b76da-4000-7000-8000-000000000003';
const squatId = '019b76da-4000-7000-8000-000000000001';
const deadId = '019b76da-4000-7000-8000-000000000006';
const ohpId = '019b76da-4000-7000-8000-000000000009';

List<Map<String, Object?>> weeklySeries(List<double> v, {String start = '2026-10-05'}) {
  final s = DateTime.parse(start);
  return [
    for (final (i, x) in v.indexed)
      {
        'weekStart': s.add(Duration(days: 7 * i)).toIso8601String().substring(0, 10),
        'e1rmKg': x,
        'partial': i == v.length - 1,
      },
  ];
}

Map<String, Object?> dashboardJson({int weeks = 12}) => {
  'weeks': weeks,
  'generatedAt': '2026-11-30T12:00:00.000Z',
  'tiles': [
    {
      'key': 'STRENGTH_TREND', 'group': 'STRENGTH', 'value': 437.5, 'unit': 'KG', 'delta': 22.5,
      'series': [415.0, 418.0, 420.0, 423.0, null, 428.0, 430.0, 431.0, 433.0, 435.0, 436.0, 437.5],
      'warn': false, 'status': 'RISING', 'reason': 'STRENGTH_UP',
      'items': [
        {'key': 'SQUAT', 'nameKo': '스쿼트', 'exerciseId': squatId, 'value': 152.0, 'secondary': 12.5},
        {'key': 'BENCH', 'nameKo': '벤치프레스', 'exerciseId': benchId, 'value': 104.5, 'secondary': 4.5},
      ],
    },
    {
      'key': 'PLATEAU', 'group': 'STRENGTH', 'value': 3.0, 'unit': 'WEEKS', 'series': [98.0, 100.0, 102.0, 104.0, 104.0, 104.5, 104.0, 104.5],
      'warn': true, 'status': 'STALLED', 'reason': 'PLATEAU_FOUND', 'count': 2,
      'items': [{'key': 'BENCH', 'nameKo': '벤치프레스', 'exerciseId': benchId, 'value': 0.12, 'secondary': 3.0, 'status': 'STALLED'}],
    },
    {
      'key': 'GOAL_FORECAST', 'group': 'STRENGTH', 'warn': false, 'status': 'ON_TRACK', 'reason': 'GOALS_ON_TRACK', 'count': 3, 'date': '2027-02-10',
      'items': [
        {'key': 'EXERCISE:$squatId', 'nameKo': '스쿼트', 'value': 0.95, 'date': '2027-01-05', 'status': 'ON_TRACK'},
        {'key': 'EXERCISE:$deadId', 'nameKo': '데드리프트', 'value': 0.96, 'date': '2027-02-26', 'status': 'ON_TRACK'},
        {'key': 'EXERCISE:$benchId', 'nameKo': '벤치프레스', 'value': 0.95, 'date': '2027-02-10', 'status': 'ON_TRACK'},
      ],
    },
    {
      'key': 'MUSCLE_FATIGUE', 'group': 'RECOVERY', 'value': 78.0, 'unit': 'SCORE', 'warn': true, 'status': 'HIGH', 'reason': 'UPCOMING_CONFLICT', 'count': 1,
      'series': [20.0, 30.0, 50.0, 78.0],
      'items': [
        {'key': 'CHEST', 'value': 78.0}, {'key': 'QUADS', 'value': 70.0}, {'key': 'SHOULDERS', 'value': 62.0}, {'key': 'LATS', 'value': 30.0},
      ],
    },
    {
      'key': 'INTENSITY', 'group': 'RECOVERY', 'value': 0.11, 'unit': 'PERCENT_FRACTION', 'series': [0.045, 0.045, 0.065, null, 0.04, 0.06, 0.07, 0.09, 0.08, 0.1, 0.095, 0.11],
      'warn': false, 'status': 'RISING', 'reason': 'HEAVY_RISING',
    },
    {
      'key': 'BALANCE', 'group': 'BALANCE', 'value': 0.75, 'unit': 'RATIO', 'warn': true, 'status': 'OUT_OF_RANGE', 'reason': 'OUT_OF_RANGE', 'count': 4,
      'items': [
        {'key': 'PUSH_PULL', 'value': 0.75, 'status': 'LOW'}, {'key': 'SQUAT_DEADLIFT', 'value': 0.84, 'status': 'IN'},
        {'key': 'QUADS_HAMSTRINGS', 'value': 0.4, 'status': 'LOW'},
      ],
    },
    {
      'key': 'BODY', 'group': 'BALANCE', 'value': 78.4, 'unit': 'KG', 'delta': -1.4, 'series': [79.8, 79.6, 79.4, 79.5, 79.1, 79.0, 78.9, 78.8, 78.6, 78.7, 78.5, 78.4],
      'warn': false, 'status': 'DOWN', 'reason': 'WEIGHT_DOWN', 'items': [{'key': 'BODY_FAT_PCT', 'value': 17.2}],
    },
    {
      'key': 'SUCCESS_PATTERNS', 'group': 'HABIT', 'value': 0.89, 'unit': 'PERCENT_FRACTION', 'warn': false, 'status': 'OK', 'reason': 'WEAKEST_CELL',
      'items': [
        {'key': 'REST_0', 'value': 0.76}, {'key': 'REST_1', 'value': 0.89}, {'key': 'REST_2PLUS', 'value': 0.92},
        {'key': 'WEAKEST_CELL', 'exerciseId': benchId, 'nameKo': '벤치프레스', 'value': 0.78, 'secondary': 6.0},
      ],
    },
    {
      'key': 'PROGRAM_REVIEW', 'group': 'HABIT', 'value': 2.3, 'unit': 'KG_PER_WEEK', 'count': 4, 'warn': false, 'status': 'ACTIVE', 'reason': 'OK',
      'items': [
        {'key': 'i1', 'nameKo': 'nSuns', 'value': 2.3, 'secondary': 0.94}, {'key': 'i2', 'nameKo': 'GZCLP', 'value': 2.5, 'secondary': 0.88},
        {'key': 'i3', 'nameKo': 'PPL', 'value': 0.9, 'secondary': 0.61},
      ],
    },
  ],
};

Map<String, Object?> plateauJson() => {
  'weeks': 8,
  'exercises': [
    {
      'exerciseId': ohpId, 'nameKo': '오버헤드 프레스', 'sessions': 12, 'series': weeklySeries([60, 61, 62, 62, 61.5, 61, 60.5, 60]),
      'bestE1rmKg': 62.0, 'bestWeekStart': '2026-10-19', 'slopePctPerWeek': -0.9, 'slopeKgPerWeek': -0.55, 'status': 'FALLING', 'stalledWeeks': 4,
    },
    {
      'exerciseId': benchId, 'nameKo': '벤치프레스', 'sessions': 14, 'series': weeklySeries([98, 100, 102, 104, 104, 104.5, 104, 104.5]),
      'bestE1rmKg': 104.5, 'bestWeekStart': '2026-10-26', 'slopePctPerWeek': 0.12, 'slopeKgPerWeek': 0.13, 'status': 'STALLED', 'stalledWeeks': 3,
      'causes': {
        'recent': {'weeklySets': 12.0, 'avgRpe': 8.7, 'sessionsPerWeek': 2.0},
        'previous': {'weeklySets': 18.0, 'avgRpe': 8.1, 'sessionsPerWeek': 2.0},
        'delta': {'weeklySets': -6.0, 'avgRpe': 0.6, 'sessionsPerWeek': 0.0},
        'codes': ['SETS_DOWN', 'RPE_UP'],
      },
    },
    {
      'exerciseId': squatId, 'nameKo': '스쿼트', 'sessions': 16, 'series': weeklySeries([140, 142, 144, 146, 147, 149, 150, 152]),
      'bestE1rmKg': 152.0, 'bestWeekStart': '2026-11-23', 'slopePctPerWeek': 1.1, 'slopeKgPerWeek': 1.6, 'status': 'RISING', 'stalledWeeks': 0,
      'causes': {'codes': <String>[]},
    },
  ],
};

Map<String, Object?> balanceJson() => {
  'weeks': 4,
  'ratios': [
    {'key': 'PUSH_PULL', 'kind': 'SETS', 'base': 24.5, 'other': 18.0, 'value': 0.735, 'rangeMin': 1.0, 'rangeMax': 1.2, 'status': 'LOW', 'lackingMuscles': ['BACK', 'LATS', 'REAR_DELTS', 'BICEPS']},
    {'key': 'CHEST_BACK', 'kind': 'SETS', 'base': 14.0, 'other': 11.0, 'value': 0.8, 'rangeMin': 1.0, 'rangeMax': 1.3, 'status': 'LOW', 'lackingMuscles': ['BACK', 'LATS']},
    {'key': 'SQUAT_DEADLIFT', 'kind': 'E1RM', 'base': 182.0, 'other': 152.0, 'value': 0.84, 'rangeMin': 0.8, 'rangeMax': 0.9, 'status': 'IN', 'lackingMuscles': <String>[]},
    {'key': 'BENCH_SQUAT', 'kind': 'E1RM', 'base': 152.0, 'other': 104.5, 'value': 0.69, 'rangeMin': 0.65, 'rangeMax': 0.75, 'status': 'IN', 'lackingMuscles': <String>[]},
    {'key': 'QUADS_HAMSTRINGS', 'kind': 'SETS', 'base': 20.0, 'other': 8.0, 'value': 0.4, 'rangeMin': 0.6, 'rangeMax': 1.0, 'status': 'LOW', 'lackingMuscles': ['HAMSTRINGS']},
    {'key': 'FRONT_REAR_DELT', 'kind': 'SETS', 'base': 10.0, 'other': 5.0, 'value': 0.5, 'rangeMin': 0.8, 'rangeMax': 1.2, 'status': 'LOW', 'lackingMuscles': ['REAR_DELTS']},
  ],
  'suggestions': [
    {'exerciseId': 'x1', 'nameKo': '체스트 서포티드 로우', 'muscle': 'BACK', 'reason': '최근 7일 등 3/10세트', 'deficitSets': 6.0},
    {'exerciseId': 'x2', 'nameKo': '루마니안 데드리프트', 'muscle': 'HAMSTRINGS', 'reason': 'r', 'deficitSets': 4.0},
  ],
};

Map<String, Object?> fatigueJson() => {
  'asOf': '2026-11-30T12:00:00.000Z',
  'muscles': [
    {'muscle': 'CHEST', 'score': 78, 'rawLoad': 3.12, 'referenceLoad': 4.0, 'hoursToRecovered': 48, 'series': [for (var i = 0; i < 14; i++) {'date': '2026-11-${17 + i}', 'score': 20 + i * 4}]},
    {'muscle': 'QUADS', 'score': 70, 'rawLoad': 2.8, 'referenceLoad': 4.0, 'hoursToRecovered': 60, 'series': <Object>[]},
    {'muscle': 'SHOULDERS', 'score': 62, 'rawLoad': 2.5, 'referenceLoad': 4.0, 'hoursToRecovered': 36, 'series': <Object>[]},
    {'muscle': 'LATS', 'score': 30, 'rawLoad': 1.2, 'referenceLoad': 4.0, 'hoursToRecovered': 12, 'series': <Object>[]},
    {'muscle': 'REAR_DELTS', 'score': 15, 'rawLoad': 0.6, 'referenceLoad': 4.0, 'hoursToRecovered': 0, 'series': <Object>[]},
    {'muscle': 'BICEPS', 'score': 35, 'rawLoad': 1.4, 'referenceLoad': 4.0, 'hoursToRecovered': 12, 'series': <Object>[]},
  ],
  'upcomingConflicts': [
    {
      'source': 'PROGRAM', 'refId': 'inst1', 'planSeq': 5, 'title': 'BBB 스쿼트', 'date': '2026-12-02', 'dateEstimated': false,
      'muscles': [{'muscle': 'QUADS', 'predictedScore': 62}, {'muscle': 'GLUTES', 'predictedScore': 55}],
    },
  ],
};

Map<String, Object?> intensityJson() => {
  'bucketEdges': [0.6, 0.7, 0.8, 0.9],
  'weeks': [
    for (var i = 0; i < 12; i++)
      {
        'weekStart': DateTime(2026, 9, 7).add(Duration(days: 7 * i)).toIso8601String().substring(0, 10),
        'buckets': [8, 15, 18 + i % 3, 13, 3 + i ~/ 2],
        'total': 57 + i % 3 + i ~/ 2,
        'heavySets': 16 + i ~/ 2,
        'heavyShare': (3 + i ~/ 2) / (57 + i % 3 + i ~/ 2),
        'deload': i == 3,
        if (i == 3) 'deloadBaselineHeavySets': 12.5,
        'partial': i == 11,
      },
  ],
};

Map<String, Object?> programReviewJson() => {
  'programs': [
    {
      'instanceId': 'i1', 'programId': 'p1', 'name': 'nSuns 5/3/1 LP 4일', 'status': 'ACTIVE', 'startDate': '2026-09-22', 'weeks': 10,
      'attendance': {'completed': 36, 'skipped': 2, 'planned': 40, 'rate': 0.9}, 'setSuccess': {'sets': 420, 'successes': 382, 'rate': 0.91},
      'big3': {'startKg': 415.0, 'endKg': 437.5, 'gainPerWeekKg': 2.25}, 'endFatigue': {'score': 38, 'level': 'MODERATE'},
      'mostFailedExercise': {'exerciseId': ohpId, 'nameKo': '오버헤드 프레스', 'sets': 40, 'successRate': 0.74},
    },
    {
      'instanceId': 'i2', 'programId': 'p2', 'name': 'GZCLP', 'status': 'FINISHED', 'startDate': '2026-07-01', 'endDate': '2026-09-14', 'weeks': 11,
      'attendance': {'completed': 30, 'skipped': 3, 'planned': 33, 'rate': 0.88}, 'setSuccess': {'sets': 300, 'successes': 258, 'rate': 0.86},
      'big3': {'startKg': 385.0, 'endKg': 412.5, 'gainPerWeekKg': 2.5}, 'endFatigue': {'score': 52, 'level': 'HIGH'},
    },
  ],
  'highlights': {
    'bestGain': {'instanceId': 'i2', 'gainPerWeekKg': 2.5}, 'mostConsistent': {'instanceId': 'i1', 'rate': 0.9},
    'mostFailedExercise': {'exerciseId': ohpId, 'nameKo': '오버헤드 프레스', 'sets': 120, 'successRate': 0.74},
  },
};

List<Map<String, Object?>> forecastJson() => [
  {
    'key': 'EXERCISE:$benchId', 'type': 'EXERCISE', 'exerciseId': benchId, 'nameKo': '벤치프레스', 'targetKg': 110.0, 'startKg': 100.0, 'currentKg': 104.5,
    'status': 'ON_TRACK', 'sampleWeeks': 6, 'slopeKgPerWeek': 0.6, 'slopeStdErrKgPerWeek': 0.25,
    'predictedDate': '2027-02-10', 'optimisticDate': '2027-01-27', 'pessimisticDate': '2027-03-16',
    'series': [
      for (final (i, v) in [100.0, 101.5, 102.0, 103.5, 104.0, 104.5, 104.0, 104.5, 104.5].indexed)
        {'weekStart': DateTime(2026, 10, 5).add(Duration(days: 7 * i)).toIso8601String().substring(0, 10), 'valueKg': v, 'excluded': i == 3},
    ],
  },
  {'key': 'EXERCISE:$squatId', 'type': 'EXERCISE', 'exerciseId': squatId, 'nameKo': '스쿼트', 'targetKg': 160.0, 'currentKg': 152.0, 'status': 'ON_TRACK', 'predictedDate': '2027-01-05', 'series': <Object>[]},
  {'key': 'BIG3_TOTAL', 'type': 'BIG3_TOTAL', 'nameKo': '3대 합계', 'targetKg': 450.0, 'currentKg': 437.5, 'status': 'REACHED', 'series': <Object>[]},
  {'key': 'BODY_WEIGHT', 'type': 'BODY_WEIGHT', 'nameKo': '체중', 'targetKg': 75.0, 'currentKg': 78.4, 'status': 'NO_TREND', 'reason': 'FLAT_OR_WRONG_DIRECTION', 'series': <Object>[]},
];

Map<String, Object?> patternsJson() => {
  'weeks': 26, 'overall': {'sets': 1284, 'successes': 1143, 'rate': 0.89},
  'exercises': [
    {'exerciseId': squatId, 'nameKo': '스쿼트', 'sets': 340}, {'exerciseId': benchId, 'nameKo': '벤치프레스', 'sets': 300}, {'exerciseId': ohpId, 'nameKo': '오버헤드 프레스', 'sets': 120},
  ],
  'weekdayExercise': [
    {'weekday': 1, 'exerciseId': squatId, 'sets': 28, 'successes': 26, 'rate': 0.92},
    {'weekday': 3, 'exerciseId': squatId, 'sets': 28, 'successes': 26, 'rate': 0.95},
    {'weekday': 1, 'exerciseId': benchId, 'sets': 28, 'successes': 25, 'rate': 0.9},
    {'weekday': 6, 'exerciseId': benchId, 'sets': 28, 'successes': 22, 'rate': 0.786},
    {'weekday': 6, 'exerciseId': ohpId, 'sets': 10, 'successes': 7, 'rate': 0.7},
  ],
  'restDays': [
    {'bucket': '0', 'sets': 210, 'successes': 160, 'rate': 0.762}, {'bucket': '1', 'sets': 600, 'successes': 534, 'rate': 0.89}, {'bucket': '2PLUS', 'sets': 300, 'successes': 276, 'rate': 0.92},
  ],
  'readiness': [
    {'bucket': 'LOW', 'sets': 50, 'successes': 36, 'rate': 0.71}, {'bucket': 'HIGH', 'sets': 120, 'successes': 112, 'rate': 0.933},
  ],
};

class FakeAnalysisRepo implements AnalysisRepository {
  FakeAnalysisRepo({
    this.dash,
    this.plateauData,
    this.balanceData,
    this.intensityData,
    this.reviewData,
    List<Map<String, Object?>>? forecasts,
    this.patternsData,
    this.fatigueData,
    this.failWith,
  }) : _forecasts = forecasts ?? [];

  Map<String, Object?>? dash;
  Map<String, Object?>? plateauData;
  Map<String, Object?>? balanceData;
  Map<String, Object?>? intensityData;
  Map<String, Object?>? reviewData;
  List<Map<String, Object?>> _forecasts;
  Map<String, Object?>? patternsData;
  Map<String, Object?>? fatigueData;

  /// 설정하면 모든 읽기가 이 오류로 실패한다(재시도 테스트용).
  Object? failWith;
  int dashboardCalls = 0;
  final putCalls = <({GoalType type, String? exerciseId, double targetKg})>[];
  final deleteCalls = <({GoalType type, String? exerciseId})>[];
  int? lastWeeks;

  T _ok<T>(T Function() f) {
    if (failWith != null) throw failWith!;
    return f();
  }

  @override
  Future<AnalysisDashboard> dashboard({int weeks = 12, String? tz}) async {
    dashboardCalls++;
    lastWeeks = weeks;
    return _ok(() => AnalysisDashboard.fromJson(dash ?? dashboardJson(weeks: weeks)));
  }

  @override
  Future<PlateauResult> plateau({int weeks = 8, String? tz}) async =>
      _ok(() => PlateauResult.fromJson(plateauData ?? {'weeks': 8, 'exercises': <Object>[]}));
  @override
  Future<BalanceResult> balance({int weeks = 4, String? tz}) async =>
      _ok(() => BalanceResult.fromJson(balanceData ?? {'weeks': 4, 'ratios': <Object>[]}));
  @override
  Future<IntensityResult> intensity({int weeks = 12, String? tz}) async =>
      _ok(() => IntensityResult.fromJson(intensityData ?? {'weeks': <Object>[]}));
  @override
  Future<ProgramReview> programReview({int limit = 20, String? tz}) async =>
      _ok(() => ProgramReview.fromJson(reviewData ?? {'programs': <Object>[]}));
  @override
  Future<List<AnalysisGoal>> goals() async => _ok(() => [for (final g in _forecasts) AnalysisGoal.fromJson(g)]);
  @override
  Future<AnalysisGoal> putGoal({required GoalType type, String? exerciseId, required double targetKg}) async {
    putCalls.add((type: type, exerciseId: exerciseId, targetKg: targetKg));
    final json = <String, Object?>{
      'key': type == GoalType.exercise ? 'EXERCISE:$exerciseId' : goalTypeCode(type),
      'type': goalTypeCode(type), 'exerciseId': exerciseId, 'nameKo': '벤치프레스', 'targetKg': targetKg, 'status': 'NO_TREND', 'series': <Object>[],
    };
    _forecasts = [..._forecasts.where((g) => g['key'] != json['key']), json];
    return AnalysisGoal.fromJson(json);
  }

  @override
  Future<void> deleteGoal({required GoalType type, String? exerciseId}) async {
    deleteCalls.add((type: type, exerciseId: exerciseId));
    _forecasts = [
      for (final g in _forecasts)
        if (!(g['type'] == goalTypeCode(type) && g['exerciseId'] == exerciseId)) g,
    ];
  }

  @override
  Future<List<GoalForecast>> goalForecast({String? tz}) async => _ok(() => [for (final g in _forecasts) GoalForecast.fromJson(g)]);
  @override
  Future<SuccessPatterns> successPatterns({int weeks = 26, String? tz}) async =>
      _ok(() => SuccessPatterns.fromJson(patternsData ?? {'overall': {'sets': 0, 'successes': 0}}));
  @override
  Future<MuscleFatigueResult> muscleFatigue({String? tz}) async =>
      _ok(() => MuscleFatigueResult.fromJson(fatigueData ?? {'muscles': <Object>[], 'upcomingConflicts': <Object>[]}));
}

class FixedSettings extends SettingsController {
  FixedSettings(this.initial);
  final Settings initial;
  @override
  Settings build() => initial;
}

/// 분석 두 화면만 라우팅한 앱. 다른 화면으로 push 되는 경로는 '이동함' 글자만 보이는 빈 화면.
Widget analysisApp({String initial = '/analysis'}) {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: '/analysis', builder: (_, _) => const AnalysisDashboardPage()),
      GoRoute(path: '/analysis/:tool', builder: (_, s) => AnalysisDetailPage(tool: s.pathParameters['tool']!)),
      GoRoute(path: '/instances/:id', builder: (_, s) => Scaffold(body: Text('instance ${s.pathParameters['id']}'))),
      GoRoute(path: '/program-editor', builder: (_, s) => Scaffold(body: Text('editor ${s.uri.queryParameters['instanceId']}'))),
    ],
  );
  return MaterialApp.router(
    theme: AppTheme.light(),
    routerConfig: router,
    localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
  );
}

Exercise _ex(String id, String name, Muscle m) =>
    Exercise(id: id, nameKo: name, type: ExerciseType.BARBELL, primaryMuscle: m, builtIn: true, updatedAt: DateTime.utc(2026));

List<Override> analysisOverrides(FakeAnalysisRepo repo, {Settings settings = const Settings(), String? activeInstance = 'inst1'}) => [
  analysisRepositoryProvider.overrideWithValue(repo),
  deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
  settingsProvider.overrideWith(() => FixedSettings(settings)),
  analysisActiveInstanceIdProvider.overrideWith((ref) async => activeInstance),
  exerciseMapProvider.overrideWith(
    (ref) => Stream.value({
      benchId: _ex(benchId, '벤치프레스', Muscle.CHEST),
      squatId: _ex(squatId, '스쿼트', Muscle.QUADS),
    }),
  ),
];

ApiException networkError() => const ApiException(code: 'NETWORK', message: 'offline');
