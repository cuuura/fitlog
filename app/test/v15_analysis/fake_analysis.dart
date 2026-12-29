// v1.5 분석 화면 테스트용 가짜 저장소와 계약 예시 JSON(상세는 목업 숫자, 첫 화면은 시안의 세 상태).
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

/// 계약 analysis-overview.md §1 모양의 가짜 응답(시안의 세 상태).
List<Map<String, Object?>> _pts(List<double> v, String start, {int step = 1}) {
  final s = DateTime.utc(int.parse(start.substring(0, 4)), int.parse(start.substring(5, 7)), int.parse(start.substring(8, 10)));
  return [
    for (final (i, x) in v.indexed)
      {'weekStart': s.add(Duration(days: 7 * step * i)).toIso8601String().substring(0, 10), 'kg': x},
  ];
}

Map<String, Object?> _row(String id, String name, String status, int sessions, List<num>? before, List<num> last, {String meaning = 'NORMAL', int? stalledWeeks}) {
  Map<String, Object?> set(List<num> v, String date) => {'date': date, 'weightKg': v[0], 'reps': v[1]};
  return {
    'exerciseId': id, 'nameKo': name, 'meaning': meaning, 'sessions': sessions, 'status': status,
    if (before != null) ...{
      'baseline': set(before, '2026-12-01'),
      'baselineKind': 'WEEKS_AGO',
      'deltaKg': last[0] - before[0],
      'deltaReps': last[1] - before[1],
    },
    'last': set(last, '2026-12-28'),
    'stalledWeeks': ?stalledWeeks,
  };
}

List<Map<String, Object?>> _muscleRows(List<List<num>> v) => [
  for (final (i, m) in const ['CHEST', 'BACK', 'LATS', 'SHOULDERS', 'REAR_DELTS', 'QUADS', 'HAMSTRINGS', 'GLUTES', 'BICEPS', 'TRICEPS', 'CALVES', 'ABS'].indexed)
    {
      'muscle': m,
      'done': v[i][0],
      'planned': v[i][1],
      // 서버의 주간 목표(WEEKLY_SET_TARGETS).
      'target': const ['BICEPS', 'TRICEPS', 'REAR_DELTS', 'CALVES', 'ABS'].contains(m) ? 6 : 10,
      'typical': v[i][0] + v[i][1],
      if (m == 'BACK') ...{'groupDone': v[1][0] > v[2][0] ? v[1][0] : v[2][0], 'groupPlanned': v[1][1] > v[2][1] ? v[1][1] : v[2][1]},
    },
];

Map<String, Object?> _item(String key, String action, String reason, [Map<String, Object?> more = const {}]) => {'key': key, 'action': action, 'reason': reason, ...more};

/// 시안 A: 프로그램 3주차, 머신 위주라 3대는 유추.
Map<String, Object?> overviewJson({int weeks = 12}) => {
  'weeks': weeks,
  'generatedAt': '2026-12-29T06:00:00.000Z',
  'today': '2026-12-29',
  'program': {
    'instanceId': 'inst1', 'name': 'Balanced Strength Powerbuilding V2', 'startDate': '2026-12-14', 'weekNo': 3, 'totalWeeks': 12,
    'repeats': true, 'completed': 10, 'daysPerWeek': 4, 'endsSoon': false,
  },
  'decision': {
    'headline': 'JUST_STARTED', 'sessionsToJudge': 6, 'changes': 1,
    'stats': {'setSuccessRate': 1.0, 'attendanceRate': 1.0, 'improving': 4, 'tracked': 5},
    'items': [
      _item('VOLUME', 'ADD', 'BELOW_TARGET', {'muscles': ['HAMSTRINGS', 'BICEPS'], 'sets': 4, 'value': 6.0, 'target': 10.0}),
      _item('DELOAD', 'KEEP', 'PLANNED_WEEK', {'week': 8}),
      _item('INTENSITY', 'KEEP', 'SUCCESS_HIGH', {'value': 1.0}),
      _item('EXERCISE', 'KEEP', 'NONE_STUCK'),
      _item('DAYS', 'KEEP', 'ATTENDANCE_OK', {'days': 4, 'value': 1.0}),
    ],
  },
  'strength': {
    'totalKg': 318.68, 'lowKg': 270.88, 'highKg': 366.48, 'estimated': true, 'forecastTotalKg': 358.5, 'forecastDate': '2027-03-07',
    'lifts': [
      _inferred('SQUAT', squatId, '스쿼트', 107.1, '레그 프레스', 120, [103.0, 105.0, 107.1], 120),
      _inferred('BENCH', benchId, '벤치프레스', 88.89, '체스트 프레스 머신', 60, [85.2, 86.7, 88.89], 100),
      _inferred('DEADLIFT', deadId, '데드리프트', 122.7, '루마니안 데드리프트', 60, [113.0, 118.0, 122.7], 138),
    ],
  },
  'exercises': [
    _row('e1', '레그 프레스', 'UP', 3, [115, 10], [120, 10]),
    _row('e2', '체스트 프레스 머신', 'UP', 3, [57.5, 10], [60, 10]),
    _row('e3', '루마니안 데드리프트', 'UP', 3, [55, 10], [60, 10]),
    _row('e4', '랫 풀다운', 'UP', 3, [50, 12], [50, 13]),
    _row('e5', '레그 컬', 'SAME', 2, [35, 12], [35, 12]),
    _row('e6', '사이드 레터럴 레이즈', 'NEW', 1, null, [8, 15]),
  ],
  'muscles': _muscleRows([
    [6, 4, 10], [3, 5, 10], [6, 4, 10], [3, 7, 10], [3, 3, 10], [4, 6, 10], [3, 3, 10], [3, 3, 10], [3, 2, 6], [3, 3, 6], [2, 2, 8], [0, 3, 8],
  ]),
  'musclesBasis': 'PLAN',
  'body': {
    'status': 'LOSING_MOSTLY_FAT', 'weightKg': 91.0, 'deltaKg': -1.3, 'from': '2026-11-24', 'to': '2026-12-28', 'pctPerWeek': -0.29, 'fatPct': 25.0,
    'composition': {
      'from': {'date': '2026-11-24', 'weightKg': 92.3, 'leanKg': 68.5, 'fatKg': 23.8},
      'to': {'date': '2026-12-28', 'weightKg': 91.0, 'leanKg': 68.3, 'fatKg': 22.7},
    },
    'series': _pts([92.3, 92.0, 91.6, 91.3, 91.0], '2026-11-30'),
  },
  'flow': {
    'weeks': [
      for (var i = 0; i < 12; i++)
        {
          'weekStart': DateTime.utc(2026, 12, 14).add(Duration(days: 7 * i)).toIso8601String().substring(0, 10),
          'weekNo': i + 1,
          'done': [34, 40, 22, 0, 0, 0, 0, 0, 0, 0, 0, 0][i],
          'planned': [0, 0, 20, 42, 44, 44, 46, 26, 44, 46, 46, 40][i],
          'current': i == 2,
          'light': i == 7,
        },
    ],
    'currentDone': 22, 'currentPlanned': 20, 'weeksSinceLight': 2, 'nextLightWeekNo': 8,
  },
};

Map<String, Object?> _inferred(String key, String id, String name, double kg, String from, num weight, List<double> series, double forecast) => {
  'key': key, 'exerciseId': id, 'nameKo': name, 'currentKg': kg, 'source': 'INFERRED', 'estimated': true,
  'lowKg': kg * 0.85, 'highKg': kg * 1.15,
  'basis': {'exerciseId': 'from-$key', 'nameKo': from, 'weightKg': weight, 'reps': 10, 'date': '2026-12-28', 'ratio': 1.111},
  'status': 'NEW',
  'series': _pts(series, '2026-12-14'),
  'forecast': {'kind': 'PLAN', 'date': '2027-03-07', 'kg': forecast, 'lowKg': forecast * 0.85, 'highKg': forecast * 1.15},
};

Map<String, Object?> _own(String key, String id, String name, double kg, num weight, List<double> series, double forecast, {String status = 'UP'}) => {
  'key': key, 'exerciseId': id, 'nameKo': name, 'currentKg': kg, 'source': 'ESTIMATED', 'estimated': false,
  'basis': {'weightKg': weight, 'reps': 5, 'date': '2026-12-27'},
  'status': status,
  'series': _pts(series, '2026-10-05', step: 2),
  'forecast': {'kind': 'TREND', 'date': '2027-01-24', 'kg': forecast, 'lowKg': forecast * 0.97, 'highKg': forecast * 1.03},
};

/// 시안 B: 8주 프로그램의 마지막 주, 기록이 15주 쌓였고 벤치가 멈췄다.
Map<String, Object?> richOverviewJson({int weeks = 12}) => {
  'weeks': weeks,
  'generatedAt': '2026-12-29T06:00:00.000Z',
  'today': '2026-12-29',
  'program': {
    'instanceId': 'inst1', 'name': '근력·근비대 상하체 4일', 'startDate': '2026-11-09', 'weekNo': 8, 'totalWeeks': 8,
    'repeats': false, 'completed': 30, 'daysPerWeek': 4, 'endsSoon': true,
  },
  'decision': {
    'headline': 'FINISHING', 'changes': 3,
    'stats': {'setSuccessRate': 0.9, 'attendanceRate': 0.93, 'improving': 4, 'tracked': 6},
    'items': [
      _item('DELOAD', 'DELOAD', 'WEEKS_WITHOUT_LIGHT', {'count': 8}),
      _item('INTENSITY', 'CHANGE_REPS', 'STALLED', {'exerciseId': benchId, 'nameKo': '벤치프레스', 'weeks': 4}),
      _item('EXERCISE', 'REPLACE', 'SUCCESS_LOW', {'exerciseId': 'inc', 'nameKo': '인클라인 벤치프레스', 'value': 0.62}),
      _item('VOLUME', 'KEEP', 'IN_RANGE'),
      _item('DAYS', 'KEEP', 'ATTENDANCE_OK', {'days': 4, 'value': 0.93}),
    ],
  },
  'strength': {
    'totalKg': 411.0, 'estimated': false, 'deltaKg': 90.0, 'forecastTotalKg': 421.0, 'forecastDate': '2027-01-24',
    'lifts': [
      _own('SQUAT', squatId, '스쿼트', 143, 122.5, [111, 114, 120, 126, 131, 137, 143], 148),
      _own('BENCH', benchId, '벤치프레스', 93, 80, [76, 76, 82, 88, 93, 93, 93], 93, status: 'STALLED'),
      _own('DEADLIFT', deadId, '데드리프트', 175, 150, [134, 140, 146, 152, 158, 164, 175], 180),
    ],
  },
  'exercises': [
    _row('inc', '인클라인 벤치프레스', 'DOWN', 8, [65, 10], [65, 8], stalledWeeks: 4),
    _row(benchId, '벤치프레스', 'STALLED', 9, [80, 5], [80, 5], stalledWeeks: 4),
    _row(deadId, '데드리프트', 'UP', 8, [135, 5], [150, 5]),
    _row(squatId, '스쿼트', 'UP', 9, [112.5, 5], [122.5, 5]),
    _row('row', '바벨 로우', 'UP', 8, [65, 5], [70, 5]),
    _row('assist', '어시스트 풀업 머신', 'UP', 7, [20, 8], [15, 8], meaning: 'ASSISTED'),
    _row('plank', '플랭크', 'SAME', 3, null, [0, 0], meaning: 'DURATION'),
    _row('dips', '딥스', 'SAME', 3, null, [0, 12], meaning: 'BODYWEIGHT'),
  ],
  'muscles': _muscleRows([
    [12, 2, 10], [10, 2, 10], [9, 2, 10], [9, 3, 10], [6, 2, 10], [8, 3, 10], [7, 3, 10], [8, 3, 10], [5, 2, 6], [7, 2, 6], [6, 2, 8], [4, 2, 8],
  ]),
  'musclesBasis': 'PLAN',
  'body': {
    'status': 'GAINING_MOSTLY_LEAN', 'weightKg': 78.3, 'deltaKg': 1.9, 'from': '2026-10-06', 'to': '2026-12-28', 'pctPerWeek': 0.21, 'fatPct': 19.2,
    'composition': {
      'from': {'date': '2026-10-06', 'weightKg': 76.4, 'leanKg': 61.6, 'fatKg': 14.8},
      'to': {'date': '2026-12-28', 'weightKg': 78.3, 'leanKg': 63.3, 'fatKg': 15.0},
    },
    'series': _pts([76.4, 77.0, 77.5, 78.3], '2026-10-05', step: 4),
  },
  'flow': {
    'weeks': [
      for (var i = 0; i < 8; i++)
        {
          'weekStart': DateTime.utc(2026, 11, 9).add(Duration(days: 7 * i)).toIso8601String().substring(0, 10),
          'weekNo': i + 1,
          'done': [52, 50, 42, 52, 44, 44, 54, 30][i],
          'planned': i == 7 ? 12 : 0,
          'current': i == 7,
          'light': false,
        },
    ],
    'currentDone': 30, 'currentPlanned': 12, 'weeksSinceLight': 8,
  },
};

/// 기록도 프로그램도 없는 새 사용자.
Map<String, Object?> emptyOverviewJson() => {
  'weeks': 12,
  'today': '2026-12-29',
  'decision': {
    'headline': 'NO_RECORD', 'changes': 0, 'stats': {'improving': 0, 'tracked': 0},
    'items': [
      _item('VOLUME', 'WAIT', 'NEED_WEEKS'),
      _item('INTENSITY', 'WAIT', 'NEED_SETS', {'count': 20}),
      _item('DAYS', 'WAIT', 'NEED_WEEKS'),
      _item('EXERCISE', 'WAIT', 'NEED_SESSIONS'),
      _item('DELOAD', 'WAIT', 'NEED_WEEKS'),
    ],
  },
  'strength': {
    'estimated': false,
    'lifts': [
      for (final (k, id, n) in const [('SQUAT', squatId, '스쿼트'), ('BENCH', benchId, '벤치프레스'), ('DEADLIFT', deadId, '데드리프트')])
        {'key': k, 'exerciseId': id, 'nameKo': n, 'source': 'NONE', 'estimated': false, 'status': 'NEW', 'series': <Object>[]},
    ],
  },
  'exercises': <Object>[],
  'muscles': _muscleRows([for (var i = 0; i < 12; i++) [0, 0]]),
  'musclesBasis': 'NONE',
  'body': {'status': 'NO_DATA', 'series': <Object>[]},
  'flow': {'weeks': <Object>[], 'currentDone': 0, 'currentPlanned': 0, 'weeksSinceLight': 0},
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
    this.overviewData,
    this.plateauData,
    this.balanceData,
    this.intensityData,
    this.reviewData,
    List<Map<String, Object?>>? forecasts,
    this.patternsData,
    this.fatigueData,
    this.failWith,
  }) : _forecasts = forecasts ?? [];

  Map<String, Object?>? overviewData;
  Map<String, Object?>? plateauData;
  Map<String, Object?>? balanceData;
  Map<String, Object?>? intensityData;
  Map<String, Object?>? reviewData;
  List<Map<String, Object?>> _forecasts;
  Map<String, Object?>? patternsData;
  Map<String, Object?>? fatigueData;

  /// 설정하면 모든 읽기가 이 오류로 실패한다(재시도 테스트용).
  Object? failWith;
  int overviewCalls = 0;
  final putCalls = <({GoalType type, String? exerciseId, double targetKg})>[];
  final deleteCalls = <({GoalType type, String? exerciseId})>[];
  int? lastWeeks;

  T _ok<T>(T Function() f) {
    if (failWith != null) throw failWith!;
    return f();
  }

  @override
  Future<AnalysisOverview> overview({int weeks = 12, String? tz}) async {
    overviewCalls++;
    lastWeeks = weeks;
    return _ok(() => AnalysisOverview.fromJson(overviewData ?? overviewJson(weeks: weeks)));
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
Widget analysisApp({String initial = '/analysis', ThemeData? theme, Locale locale = const Locale('ko'), double textScale = 1}) {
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
    theme: theme ?? AppTheme.light(),
    debugShowCheckedModeBanner: false,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    routerConfig: router,
    localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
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
