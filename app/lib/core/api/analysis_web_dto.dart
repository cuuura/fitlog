// contracts/v1.5/analysis.md DTO(웹 분석 대시보드·상세 8종). 서버는 기계 코드만 내리고 문구는 앱이 만든다.
// 모르는 코드는 unknown 으로 읽고, 없는 선택 필드는 null/빈 목록으로 둔다(파싱 때문에 화면이 죽지 않게).

double? _n(Object? v) => v is num ? v.toDouble() : null;
int? _i(Object? v) => v is num ? v.toInt() : null;
String? _s(Object? v) => v is String ? v : null;
Map<String, Object?> _m(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
List<Map<String, Object?>> _ml(Object? v) => [
  for (final e in (v is List ? v : const [])) if (e is Map) e.cast<String, Object?>(),
];

/// SCREAMING_SNAKE 코드를 enum 이름(lowerCamel)으로 바꿔 찾는다. 못 찾으면 [fallback].
T _enum<T extends Enum>(List<T> values, Object? raw, T fallback) {
  if (raw is! String) return fallback;
  final parts = raw.toLowerCase().split('_');
  final camel = parts.first + parts.skip(1).map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1)).join();
  for (final v in values) {
    if (v.name == camel) return v;
  }
  return fallback;
}

// ---------- 대시보드 §1 ----------

enum TileKey {
  strengthTrend,
  plateau,
  goalForecast,
  muscleFatigue,
  intensity,
  balance,
  body,
  successPatterns,
  programReview,
  unknown,
}

enum TileGroup { strength, recovery, balance, habit, unknown }

enum TileUnit { kg, percentFraction, count, score, weeks, ratio, kgPerWeek, unknown }

class TileItem {
  final String key;
  final String? nameKo;
  final String? exerciseId;
  final double? value;
  final double? secondary;
  final String? status;
  final String? date;
  const TileItem({required this.key, this.nameKo, this.exerciseId, this.value, this.secondary, this.status, this.date});

  factory TileItem.fromJson(Map<String, Object?> j) => TileItem(
    key: _s(j['key']) ?? '',
    nameKo: _s(j['nameKo']),
    exerciseId: _s(j['exerciseId']),
    value: _n(j['value']),
    secondary: _n(j['secondary']),
    status: _s(j['status']),
    date: _s(j['date']),
  );
}

class AnalysisTile {
  final TileKey key;
  final TileGroup group;
  final double? value;
  final TileUnit unit;
  final double? delta;

  /// 스파크라인. null 은 빈 주.
  final List<double?> series;
  final bool warn;
  final String status;
  final String reason;
  final int? count;
  final String? date;
  final List<TileItem> items;
  const AnalysisTile({
    required this.key,
    required this.group,
    this.value,
    this.unit = TileUnit.unknown,
    this.delta,
    this.series = const [],
    this.warn = false,
    this.status = '',
    this.reason = '',
    this.count,
    this.date,
    this.items = const [],
  });

  factory AnalysisTile.fromJson(Map<String, Object?> j) => AnalysisTile(
    key: _enum(TileKey.values, j['key'], TileKey.unknown),
    group: _enum(TileGroup.values, j['group'], TileGroup.unknown),
    value: _n(j['value']),
    unit: _enum(TileUnit.values, j['unit'], TileUnit.unknown),
    delta: _n(j['delta']),
    series: [for (final e in (j['series'] is List ? j['series'] as List : const [])) _n(e)],
    warn: j['warn'] == true,
    status: _s(j['status']) ?? '',
    reason: _s(j['reason']) ?? '',
    count: _i(j['count']),
    date: _s(j['date']),
    items: [for (final e in _ml(j['items'])) TileItem.fromJson(e)],
  );
}

class AnalysisDashboard {
  final int weeks;
  final DateTime? generatedAt;
  final List<AnalysisTile> tiles;
  const AnalysisDashboard({required this.weeks, this.generatedAt, this.tiles = const []});

  factory AnalysisDashboard.fromJson(Map<String, Object?> j) => AnalysisDashboard(
    weeks: _i(j['weeks']) ?? 12,
    generatedAt: DateTime.tryParse(_s(j['generatedAt']) ?? ''),
    tiles: [for (final e in _ml(j['tiles'])) AnalysisTile.fromJson(e)],
  );

  int get warnCount => tiles.where((t) => t.warn).length;
  AnalysisTile? tile(TileKey k) => tiles.where((t) => t.key == k).firstOrNull;
}

// ---------- 정체 구간 §2 ----------

enum PlateauStatus { rising, stalled, falling, unknown }

enum PlateauCause { setsDown, rpeUp, frequencyDown, noClearCause, unknown }

class WeekE1rm {
  final String weekStart;
  final double? e1rmKg;
  final bool partial;
  const WeekE1rm({required this.weekStart, this.e1rmKg, this.partial = false});

  factory WeekE1rm.fromJson(Map<String, Object?> j) =>
      WeekE1rm(weekStart: _s(j['weekStart']) ?? '', e1rmKg: _n(j['e1rmKg']), partial: j['partial'] == true);
}

class CauseStats {
  final double? weeklySets;
  final double? avgRpe;
  final double? sessionsPerWeek;
  const CauseStats({this.weeklySets, this.avgRpe, this.sessionsPerWeek});

  factory CauseStats.fromJson(Map<String, Object?> j) =>
      CauseStats(weeklySets: _n(j['weeklySets']), avgRpe: _n(j['avgRpe']), sessionsPerWeek: _n(j['sessionsPerWeek']));
}

class PlateauCauses {
  final CauseStats recent;
  final CauseStats previous;
  final CauseStats delta;
  final List<PlateauCause> codes;
  const PlateauCauses({
    this.recent = const CauseStats(),
    this.previous = const CauseStats(),
    this.delta = const CauseStats(),
    this.codes = const [],
  });

  factory PlateauCauses.fromJson(Map<String, Object?> j) => PlateauCauses(
    recent: CauseStats.fromJson(_m(j['recent'])),
    previous: CauseStats.fromJson(_m(j['previous'])),
    delta: CauseStats.fromJson(_m(j['delta'])),
    codes: [
      for (final c in (j['codes'] is List ? j['codes'] as List : const []))
        _enum(PlateauCause.values, c, PlateauCause.unknown),
    ],
  );
}

class PlateauExercise {
  final String exerciseId;
  final String nameKo;
  final int sessions;
  final List<WeekE1rm> series;
  final double? bestE1rmKg;
  final String? bestWeekStart;
  final double? slopePctPerWeek;
  final double? slopeKgPerWeek;
  final PlateauStatus status;
  final int stalledWeeks;
  final PlateauCauses? causes;
  const PlateauExercise({
    required this.exerciseId,
    required this.nameKo,
    this.sessions = 0,
    this.series = const [],
    this.bestE1rmKg,
    this.bestWeekStart,
    this.slopePctPerWeek,
    this.slopeKgPerWeek,
    this.status = PlateauStatus.unknown,
    this.stalledWeeks = 0,
    this.causes,
  });

  factory PlateauExercise.fromJson(Map<String, Object?> j) => PlateauExercise(
    exerciseId: _s(j['exerciseId']) ?? '',
    nameKo: _s(j['nameKo']) ?? '',
    sessions: _i(j['sessions']) ?? 0,
    series: [for (final e in _ml(j['series'])) WeekE1rm.fromJson(e)],
    bestE1rmKg: _n(j['bestE1rmKg']),
    bestWeekStart: _s(j['bestWeekStart']),
    slopePctPerWeek: _n(j['slopePctPerWeek']),
    slopeKgPerWeek: _n(j['slopeKgPerWeek']),
    status: _enum(PlateauStatus.values, j['status'], PlateauStatus.unknown),
    stalledWeeks: _i(j['stalledWeeks']) ?? 0,
    causes: j['causes'] is Map ? PlateauCauses.fromJson(_m(j['causes'])) : null,
  );

  /// 시리즈에서 값이 있는 가장 최근 e1RM(없으면 최고값).
  double? get currentE1rmKg => series.reversed.map((w) => w.e1rmKg).whereType<double>().firstOrNull ?? bestE1rmKg;
}

class PlateauResult {
  final int weeks;
  final List<PlateauExercise> exercises;
  const PlateauResult({this.weeks = 8, this.exercises = const []});

  factory PlateauResult.fromJson(Map<String, Object?> j) => PlateauResult(
    weeks: _i(j['weeks']) ?? 8,
    exercises: [for (final e in _ml(j['exercises'])) PlateauExercise.fromJson(e)],
  );
}

// ---------- 부위·근력 균형 §3 ----------

enum RatioStatus { inRange, low, high, noData, unknown }

class BalanceRatio {
  /// PUSH_PULL, CHEST_BACK, QUADS_HAMSTRINGS, FRONT_REAR_DELT, SQUAT_DEADLIFT, BENCH_SQUAT (모르는 키도 그대로 둔다).
  final String key;

  /// SETS | E1RM
  final String kind;
  final double? base;
  final double? other;
  final double? value;
  final double rangeMin;
  final double rangeMax;
  final RatioStatus status;
  final List<String> lackingMuscles;
  const BalanceRatio({
    required this.key,
    this.kind = 'SETS',
    this.base,
    this.other,
    this.value,
    this.rangeMin = 0,
    this.rangeMax = 0,
    this.status = RatioStatus.unknown,
    this.lackingMuscles = const [],
  });

  factory BalanceRatio.fromJson(Map<String, Object?> j) => BalanceRatio(
    key: _s(j['key']) ?? '',
    kind: _s(j['kind']) ?? 'SETS',
    base: _n(j['base']),
    other: _n(j['other']),
    value: _n(j['value']),
    rangeMin: _n(j['rangeMin']) ?? 0,
    rangeMax: _n(j['rangeMax']) ?? 0,
    // 서버 코드는 IN. enum 이름 inRange 에 맞춰 IN_RANGE 로 바꿔 읽는다.
    status: _enum(RatioStatus.values, j['status'] == 'IN' ? 'IN_RANGE' : j['status'], RatioStatus.unknown),
    lackingMuscles: [for (final e in (j['lackingMuscles'] is List ? j['lackingMuscles'] as List : const [])) '$e'],
  );

  bool get outOfRange => status == RatioStatus.low || status == RatioStatus.high;
}

class BalanceSuggestion {
  final String exerciseId;
  final String nameKo;
  final String muscle;
  final String reason;
  final double deficitSets;
  final String? relatedLift;
  const BalanceSuggestion({
    required this.exerciseId,
    required this.nameKo,
    this.muscle = '',
    this.reason = '',
    this.deficitSets = 0,
    this.relatedLift,
  });

  factory BalanceSuggestion.fromJson(Map<String, Object?> j) => BalanceSuggestion(
    exerciseId: _s(j['exerciseId']) ?? '',
    nameKo: _s(j['nameKo']) ?? '',
    muscle: _s(j['muscle']) ?? '',
    reason: _s(j['reason']) ?? '',
    deficitSets: _n(j['deficitSets']) ?? 0,
    relatedLift: _s(j['relatedLift']),
  );
}

class BalanceResult {
  final int weeks;
  final List<BalanceRatio> ratios;
  final List<BalanceSuggestion> suggestions;
  const BalanceResult({this.weeks = 4, this.ratios = const [], this.suggestions = const []});

  factory BalanceResult.fromJson(Map<String, Object?> j) => BalanceResult(
    weeks: _i(j['weeks']) ?? 4,
    ratios: [for (final e in _ml(j['ratios'])) BalanceRatio.fromJson(e)],
    suggestions: [for (final e in _ml(j['suggestions'])) BalanceSuggestion.fromJson(e)],
  );
}

// ---------- 강도 분포 §4 ----------

class IntensityWeek {
  final String weekStart;

  /// 5칸: <60, 60~70, 70~80, 80~90, ≥90 (세트 수).
  final List<int> buckets;
  final int total;
  final int heavySets;
  final double? heavyShare;
  final bool deload;
  final double? deloadBaselineHeavySets;
  final bool partial;
  const IntensityWeek({
    required this.weekStart,
    this.buckets = const [0, 0, 0, 0, 0],
    this.total = 0,
    this.heavySets = 0,
    this.heavyShare,
    this.deload = false,
    this.deloadBaselineHeavySets,
    this.partial = false,
  });

  factory IntensityWeek.fromJson(Map<String, Object?> j) {
    final b = [for (final e in (j['buckets'] is List ? j['buckets'] as List : const [])) _i(e) ?? 0];
    while (b.length < 5) {
      b.add(0);
    }
    return IntensityWeek(
      weekStart: _s(j['weekStart']) ?? '',
      buckets: b,
      total: _i(j['total']) ?? 0,
      heavySets: _i(j['heavySets']) ?? 0,
      heavyShare: _n(j['heavyShare']),
      deload: j['deload'] == true,
      deloadBaselineHeavySets: _n(j['deloadBaselineHeavySets']),
      partial: j['partial'] == true,
    );
  }
}

class IntensityResult {
  final List<IntensityWeek> weeks;
  final List<double> bucketEdges;
  const IntensityResult({this.weeks = const [], this.bucketEdges = const [0.6, 0.7, 0.8, 0.9]});

  factory IntensityResult.fromJson(Map<String, Object?> j) => IntensityResult(
    weeks: [for (final e in _ml(j['weeks'])) IntensityWeek.fromJson(e)],
    bucketEdges: [for (final e in (j['bucketEdges'] is List ? j['bucketEdges'] as List : const [])) ?_n(e)],
  );

  IntensityWeek? get current => weeks.lastOrNull;

  /// 가장 최근에 디로드 판정을 받은 주.
  IntensityWeek? get latestDeload => weeks.where((w) => w.deload).lastOrNull;
}

// ---------- 프로그램 회고 §5 ----------

enum ProgramStatus { active, paused, finished, ended, none, unknown }

class Attendance {
  final int completed;
  final int skipped;
  final int planned;
  final double? rate;
  const Attendance({this.completed = 0, this.skipped = 0, this.planned = 0, this.rate});

  factory Attendance.fromJson(Map<String, Object?> j) => Attendance(
    completed: _i(j['completed']) ?? 0,
    skipped: _i(j['skipped']) ?? 0,
    planned: _i(j['planned']) ?? 0,
    rate: _n(j['rate']),
  );
}

class SetSuccess {
  final int sets;
  final int successes;
  final double? rate;
  const SetSuccess({this.sets = 0, this.successes = 0, this.rate});

  factory SetSuccess.fromJson(Map<String, Object?> j) =>
      SetSuccess(sets: _i(j['sets']) ?? 0, successes: _i(j['successes']) ?? 0, rate: _n(j['rate']));
}

class Big3Change {
  final double? startKg;
  final double? endKg;
  final double? gainPerWeekKg;
  const Big3Change({this.startKg, this.endKg, this.gainPerWeekKg});

  factory Big3Change.fromJson(Map<String, Object?> j) =>
      Big3Change(startKg: _n(j['startKg']), endKg: _n(j['endKg']), gainPerWeekKg: _n(j['gainPerWeekKg']));
}

class EndFatigue {
  final int score;

  /// LOW | MODERATE | HIGH
  final String level;
  const EndFatigue({this.score = 0, this.level = ''});

  factory EndFatigue.fromJson(Map<String, Object?> j) =>
      EndFatigue(score: _i(j['score']) ?? 0, level: _s(j['level']) ?? '');
}

class FailedExercise {
  final String exerciseId;
  final String nameKo;
  final int sets;
  final double? successRate;
  const FailedExercise({required this.exerciseId, required this.nameKo, this.sets = 0, this.successRate});

  factory FailedExercise.fromJson(Map<String, Object?> j) => FailedExercise(
    exerciseId: _s(j['exerciseId']) ?? '',
    nameKo: _s(j['nameKo']) ?? '',
    sets: _i(j['sets']) ?? 0,
    successRate: _n(j['successRate']),
  );
}

class ProgramReviewItem {
  final String instanceId;
  final String programId;
  final String name;
  final ProgramStatus status;
  final String? startDate;
  final String? endDate;
  final int weeks;
  final Attendance attendance;
  final SetSuccess setSuccess;
  final Big3Change big3;
  final EndFatigue? endFatigue;
  final FailedExercise? mostFailedExercise;
  const ProgramReviewItem({
    required this.instanceId,
    this.programId = '',
    required this.name,
    this.status = ProgramStatus.unknown,
    this.startDate,
    this.endDate,
    this.weeks = 1,
    this.attendance = const Attendance(),
    this.setSuccess = const SetSuccess(),
    this.big3 = const Big3Change(),
    this.endFatigue,
    this.mostFailedExercise,
  });

  factory ProgramReviewItem.fromJson(Map<String, Object?> j) => ProgramReviewItem(
    instanceId: _s(j['instanceId']) ?? '',
    programId: _s(j['programId']) ?? '',
    name: _s(j['name']) ?? '',
    status: _enum(ProgramStatus.values, j['status'], ProgramStatus.unknown),
    startDate: _s(j['startDate']),
    endDate: _s(j['endDate']),
    weeks: _i(j['weeks']) ?? 1,
    attendance: Attendance.fromJson(_m(j['attendance'])),
    setSuccess: SetSuccess.fromJson(_m(j['setSuccess'])),
    big3: Big3Change.fromJson(_m(j['big3'])),
    endFatigue: j['endFatigue'] is Map ? EndFatigue.fromJson(_m(j['endFatigue'])) : null,
    mostFailedExercise: j['mostFailedExercise'] is Map ? FailedExercise.fromJson(_m(j['mostFailedExercise'])) : null,
  );
}

class ProgramHighlights {
  final String? bestGainInstanceId;
  final double? bestGainPerWeekKg;
  final String? mostConsistentInstanceId;
  final double? mostConsistentRate;
  final FailedExercise? mostFailedExercise;
  const ProgramHighlights({
    this.bestGainInstanceId,
    this.bestGainPerWeekKg,
    this.mostConsistentInstanceId,
    this.mostConsistentRate,
    this.mostFailedExercise,
  });

  factory ProgramHighlights.fromJson(Map<String, Object?> j) => ProgramHighlights(
    bestGainInstanceId: _s(_m(j['bestGain'])['instanceId']),
    bestGainPerWeekKg: _n(_m(j['bestGain'])['gainPerWeekKg']),
    mostConsistentInstanceId: _s(_m(j['mostConsistent'])['instanceId']),
    mostConsistentRate: _n(_m(j['mostConsistent'])['rate']),
    mostFailedExercise: j['mostFailedExercise'] is Map ? FailedExercise.fromJson(_m(j['mostFailedExercise'])) : null,
  );
}

class ProgramReview {
  final List<ProgramReviewItem> programs;
  final ProgramHighlights highlights;
  const ProgramReview({this.programs = const [], this.highlights = const ProgramHighlights()});

  factory ProgramReview.fromJson(Map<String, Object?> j) => ProgramReview(
    programs: [for (final e in _ml(j['programs'])) ProgramReviewItem.fromJson(e)],
    highlights: ProgramHighlights.fromJson(_m(j['highlights'])),
  );

  ProgramReviewItem? byId(String? id) => programs.where((p) => p.instanceId == id).firstOrNull;
}

// ---------- 목표 §6, 예측 §7 ----------

enum GoalType { exercise, big3Total, bodyWeight }

enum GoalStatus { onTrack, noTrend, reached, unknown }

/// 서버 코드(EXERCISE | BIG3_TOTAL | BODY_WEIGHT).
String goalTypeCode(GoalType t) => switch (t) {
  GoalType.exercise => 'EXERCISE',
  GoalType.big3Total => 'BIG3_TOTAL',
  GoalType.bodyWeight => 'BODY_WEIGHT',
};

class AnalysisGoal {
  final String key;
  final GoalType type;
  final String? exerciseId;
  final String nameKo;
  final double targetKg;
  final double? startKg;
  const AnalysisGoal({
    required this.key,
    required this.type,
    this.exerciseId,
    this.nameKo = '',
    required this.targetKg,
    this.startKg,
  });

  factory AnalysisGoal.fromJson(Map<String, Object?> j) => AnalysisGoal(
    key: _s(j['key']) ?? '',
    type: _enum(GoalType.values, j['type'], GoalType.exercise),
    exerciseId: _s(j['exerciseId']),
    nameKo: _s(j['nameKo']) ?? '',
    targetKg: _n(j['targetKg']) ?? 0,
    startKg: _n(j['startKg']),
  );
}

class GoalSeriesPoint {
  final String weekStart;
  final double? valueKg;
  final bool excluded;
  const GoalSeriesPoint({required this.weekStart, this.valueKg, this.excluded = false});

  factory GoalSeriesPoint.fromJson(Map<String, Object?> j) =>
      GoalSeriesPoint(weekStart: _s(j['weekStart']) ?? '', valueKg: _n(j['valueKg']), excluded: j['excluded'] == true);
}

class GoalForecast {
  final String key;
  final GoalType type;
  final String? exerciseId;
  final String nameKo;
  final double targetKg;
  final double? startKg;
  final double? currentKg;
  final GoalStatus status;
  final String? reason;
  final int sampleWeeks;
  final double? slopeKgPerWeek;
  final double? slopeStdErrKgPerWeek;
  final String? predictedDate;
  final String? optimisticDate;
  final String? pessimisticDate;
  final List<GoalSeriesPoint> series;
  const GoalForecast({
    required this.key,
    required this.type,
    this.exerciseId,
    this.nameKo = '',
    required this.targetKg,
    this.startKg,
    this.currentKg,
    this.status = GoalStatus.unknown,
    this.reason,
    this.sampleWeeks = 0,
    this.slopeKgPerWeek,
    this.slopeStdErrKgPerWeek,
    this.predictedDate,
    this.optimisticDate,
    this.pessimisticDate,
    this.series = const [],
  });

  factory GoalForecast.fromJson(Map<String, Object?> j) => GoalForecast(
    key: _s(j['key']) ?? '',
    type: _enum(GoalType.values, j['type'], GoalType.exercise),
    exerciseId: _s(j['exerciseId']),
    nameKo: _s(j['nameKo']) ?? '',
    targetKg: _n(j['targetKg']) ?? 0,
    startKg: _n(j['startKg']),
    currentKg: _n(j['currentKg']),
    status: _enum(GoalStatus.values, j['status'], GoalStatus.unknown),
    reason: _s(j['reason']),
    sampleWeeks: _i(j['sampleWeeks']) ?? 0,
    slopeKgPerWeek: _n(j['slopeKgPerWeek']),
    slopeStdErrKgPerWeek: _n(j['slopeStdErrKgPerWeek']),
    predictedDate: _s(j['predictedDate']),
    optimisticDate: _s(j['optimisticDate']),
    pessimisticDate: _s(j['pessimisticDate']),
    series: [for (final e in _ml(j['series'])) GoalSeriesPoint.fromJson(e)],
  );
}

// ---------- 성공 패턴 §8 ----------

class PatternOverall {
  final int sets;
  final int successes;
  final double? rate;
  const PatternOverall({this.sets = 0, this.successes = 0, this.rate});

  factory PatternOverall.fromJson(Map<String, Object?> j) =>
      PatternOverall(sets: _i(j['sets']) ?? 0, successes: _i(j['successes']) ?? 0, rate: _n(j['rate']));
}

class PatternExercise {
  final String exerciseId;
  final String nameKo;
  final int sets;
  const PatternExercise({required this.exerciseId, this.nameKo = '', this.sets = 0});

  factory PatternExercise.fromJson(Map<String, Object?> j) =>
      PatternExercise(exerciseId: _s(j['exerciseId']) ?? '', nameKo: _s(j['nameKo']) ?? '', sets: _i(j['sets']) ?? 0);
}

class PatternCell {
  /// 1=월 ~ 7=일.
  final int weekday;
  final String exerciseId;
  final int sets;
  final int successes;
  final double? rate;
  const PatternCell({required this.weekday, required this.exerciseId, this.sets = 0, this.successes = 0, this.rate});

  factory PatternCell.fromJson(Map<String, Object?> j) => PatternCell(
    weekday: _i(j['weekday']) ?? 0,
    exerciseId: _s(j['exerciseId']) ?? '',
    sets: _i(j['sets']) ?? 0,
    successes: _i(j['successes']) ?? 0,
    rate: _n(j['rate']),
  );
}

class PatternBucket {
  /// 쉰 날: "0" | "1" | "2PLUS", 컨디션: LOW | MID | HIGH.
  final String bucket;
  final int sets;
  final int successes;
  final double? rate;
  const PatternBucket({required this.bucket, this.sets = 0, this.successes = 0, this.rate});

  factory PatternBucket.fromJson(Map<String, Object?> j) => PatternBucket(
    bucket: _s(j['bucket']) ?? '',
    sets: _i(j['sets']) ?? 0,
    successes: _i(j['successes']) ?? 0,
    rate: _n(j['rate']),
  );
}

class SuccessPatterns {
  final int weeks;
  final PatternOverall overall;
  final List<PatternExercise> exercises;
  final List<PatternCell> weekdayExercise;
  final List<PatternBucket> restDays;
  final List<PatternBucket> readiness;
  const SuccessPatterns({
    this.weeks = 26,
    this.overall = const PatternOverall(),
    this.exercises = const [],
    this.weekdayExercise = const [],
    this.restDays = const [],
    this.readiness = const [],
  });

  factory SuccessPatterns.fromJson(Map<String, Object?> j) => SuccessPatterns(
    weeks: _i(j['weeks']) ?? 26,
    overall: PatternOverall.fromJson(_m(j['overall'])),
    exercises: [for (final e in _ml(j['exercises'])) PatternExercise.fromJson(e)],
    weekdayExercise: [for (final e in _ml(j['weekdayExercise'])) PatternCell.fromJson(e)],
    restDays: [for (final e in _ml(j['restDays'])) PatternBucket.fromJson(e)],
    readiness: [for (final e in _ml(j['readiness'])) PatternBucket.fromJson(e)],
  );

  PatternCell? cell(String exerciseId, int weekday) =>
      weekdayExercise.where((c) => c.exerciseId == exerciseId && c.weekday == weekday).firstOrNull;
}

// ---------- 부위별 피로도 §9 ----------

class FatigueDay {
  final String date;
  final int score;
  const FatigueDay({required this.date, this.score = 0});

  factory FatigueDay.fromJson(Map<String, Object?> j) =>
      FatigueDay(date: _s(j['date']) ?? '', score: _i(j['score']) ?? 0);
}

class MuscleFatigue {
  final String muscle;
  final int score;
  final double rawLoad;
  final double referenceLoad;
  final int hoursToRecovered;
  final List<FatigueDay> series;
  const MuscleFatigue({
    required this.muscle,
    this.score = 0,
    this.rawLoad = 0,
    this.referenceLoad = 0,
    this.hoursToRecovered = 0,
    this.series = const [],
  });

  factory MuscleFatigue.fromJson(Map<String, Object?> j) => MuscleFatigue(
    muscle: _s(j['muscle']) ?? '',
    score: _i(j['score']) ?? 0,
    rawLoad: _n(j['rawLoad']) ?? 0,
    referenceLoad: _n(j['referenceLoad']) ?? 0,
    hoursToRecovered: _i(j['hoursToRecovered']) ?? 0,
    series: [for (final e in _ml(j['series'])) FatigueDay.fromJson(e)],
  );
}

enum ConflictSource { scheduled, program, unknown }

class ConflictMuscle {
  final String muscle;
  final int predictedScore;
  const ConflictMuscle({required this.muscle, this.predictedScore = 0});

  factory ConflictMuscle.fromJson(Map<String, Object?> j) =>
      ConflictMuscle(muscle: _s(j['muscle']) ?? '', predictedScore: _i(j['predictedScore']) ?? 0);
}

class UpcomingConflict {
  final ConflictSource source;
  final String refId;
  final int? planSeq;
  final String title;
  final String date;
  final bool dateEstimated;
  final List<ConflictMuscle> muscles;
  const UpcomingConflict({
    required this.source,
    this.refId = '',
    this.planSeq,
    this.title = '',
    this.date = '',
    this.dateEstimated = false,
    this.muscles = const [],
  });

  factory UpcomingConflict.fromJson(Map<String, Object?> j) => UpcomingConflict(
    source: _enum(ConflictSource.values, j['source'], ConflictSource.unknown),
    refId: _s(j['refId']) ?? '',
    planSeq: _i(j['planSeq']),
    title: _s(j['title']) ?? '',
    date: _s(j['date']) ?? '',
    dateEstimated: j['dateEstimated'] == true,
    muscles: [for (final e in _ml(j['muscles'])) ConflictMuscle.fromJson(e)],
  );
}

class MuscleFatigueResult {
  final DateTime? asOf;
  final List<MuscleFatigue> muscles;
  final List<UpcomingConflict> upcomingConflicts;
  const MuscleFatigueResult({this.asOf, this.muscles = const [], this.upcomingConflicts = const []});

  factory MuscleFatigueResult.fromJson(Map<String, Object?> j) => MuscleFatigueResult(
    asOf: DateTime.tryParse(_s(j['asOf']) ?? ''),
    muscles: [for (final e in _ml(j['muscles'])) MuscleFatigue.fromJson(e)],
    upcomingConflicts: [for (final e in _ml(j['upcomingConflicts'])) UpcomingConflict.fromJson(e)],
  );
}
