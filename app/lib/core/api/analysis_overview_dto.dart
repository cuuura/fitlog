// contracts/v1.5/analysis-overview.md §1 `GET /v1/analysis/overview` DTO. 분석 첫 화면과 근력 추이 상세가 쓴다.
// 서버는 코드와 숫자만 내린다. 모르는 코드는 unknown, 없는 필드는 null/빈 목록.

part of 'analysis_web_dto.dart';

List<String> _sl(Object? v) => [
  for (final e in (v is List ? v : const []))
    if (e is String) e,
];
T? _obj<T>(Object? v, T Function(Map<String, Object?>) f) => v is Map ? f(_m(v)) : null;

enum DecisionHeadline { noRecord, noProgram, finishing, finishingKeep, justStarted, adjust, keepGoing, unknown }

enum DecisionKey { volume, intensity, days, exercise, deload, unknown }

enum DecisionAction { add, reduce, keep, wait, lower, changeReps, replace, deload, unknown }

enum DecisionReason {
  needWeeks,
  fatigueSignals,
  weeksWithoutLight,
  plannedWeek,
  notNeeded,
  needSets,
  successLow,
  liftSuccessLow,
  stalled,
  successHigh,
  successOk,
  needSessions,
  noneStuck,
  holdForRecovery,
  belowTarget,
  aboveRange,
  inRange,
  noProgram,
  attendance,
  attendanceLow,
  attendanceOk,
  unknown,
}

class OverviewProgram {
  final String instanceId;
  final String name;
  final String? startDate;
  final int weekNo;
  final int? totalWeeks;
  final bool repeats;
  final int completed;
  final int daysPerWeek;
  final bool endsSoon;
  const OverviewProgram({
    this.instanceId = '',
    this.name = '',
    this.startDate,
    this.weekNo = 0,
    this.totalWeeks,
    this.repeats = false,
    this.completed = 0,
    this.daysPerWeek = 0,
    this.endsSoon = false,
  });

  factory OverviewProgram.fromJson(Map<String, Object?> j) => OverviewProgram(
    instanceId: _s(j['instanceId']) ?? '',
    name: _s(j['name']) ?? '',
    startDate: _s(j['startDate']),
    weekNo: _i(j['weekNo']) ?? 0,
    totalWeeks: _i(j['totalWeeks']),
    repeats: j['repeats'] == true,
    completed: _i(j['completed']) ?? 0,
    daysPerWeek: _i(j['daysPerWeek']) ?? 0,
    endsSoon: j['endsSoon'] == true,
  );
}

class DecisionStats {
  final double? setSuccessRate;
  final double? attendanceRate;
  final int improving;
  final int tracked;
  const DecisionStats({this.setSuccessRate, this.attendanceRate, this.improving = 0, this.tracked = 0});

  factory DecisionStats.fromJson(Map<String, Object?> j) => DecisionStats(
    setSuccessRate: _n(j['setSuccessRate']),
    attendanceRate: _n(j['attendanceRate']),
    improving: _i(j['improving']) ?? 0,
    tracked: _i(j['tracked']) ?? 0,
  );
}

class DecisionItem {
  final DecisionKey key;
  final DecisionAction action;
  final DecisionReason reason;
  final List<String> muscles;
  final int? sets;
  final double? value;
  final double? target;
  final String? exerciseId;
  final String? nameKo;
  final int? weeks;
  final int? week;
  final int? count;
  final int? days;
  const DecisionItem({
    this.key = DecisionKey.unknown,
    this.action = DecisionAction.unknown,
    this.reason = DecisionReason.unknown,
    this.muscles = const [],
    this.sets,
    this.value,
    this.target,
    this.exerciseId,
    this.nameKo,
    this.weeks,
    this.week,
    this.count,
    this.days,
  });

  /// KEEP·WAIT 이 아니면 '바꿀 것'.
  bool get isChange =>
      action != DecisionAction.keep && action != DecisionAction.wait && action != DecisionAction.unknown;

  factory DecisionItem.fromJson(Map<String, Object?> j) => DecisionItem(
    key: _enum(DecisionKey.values, j['key'], DecisionKey.unknown),
    action: _enum(DecisionAction.values, j['action'], DecisionAction.unknown),
    reason: _enum(DecisionReason.values, j['reason'], DecisionReason.unknown),
    muscles: _sl(j['muscles']),
    sets: _i(j['sets']),
    value: _n(j['value']),
    target: _n(j['target']),
    exerciseId: _s(j['exerciseId']),
    nameKo: _s(j['nameKo']),
    weeks: _i(j['weeks']),
    week: _i(j['week']),
    count: _i(j['count']),
    days: _i(j['days']),
  );
}

class Decision {
  final DecisionHeadline headline;
  final int sessionsToJudge;
  final int changes;
  final DecisionStats stats;
  final List<DecisionItem> items;
  const Decision({
    this.headline = DecisionHeadline.unknown,
    this.sessionsToJudge = 0,
    this.changes = 0,
    this.stats = const DecisionStats(),
    this.items = const [],
  });

  factory Decision.fromJson(Map<String, Object?> j) => Decision(
    headline: _enum(DecisionHeadline.values, j['headline'], DecisionHeadline.unknown),
    sessionsToJudge: _i(j['sessionsToJudge']) ?? 0,
    changes: _i(j['changes']) ?? 0,
    stats: DecisionStats.fromJson(_m(j['stats'])),
    items: [for (final e in _ml(j['items'])) DecisionItem.fromJson(e)],
  );
}

enum StrengthSource { measured, calculated, estimated, inferred, plan, none, unknown }

enum ProgressStatus { up, same, stalled, down, first, unknown }

/// 'NEW' 는 Dart 예약어라 first 로 읽는다.
ProgressStatus _progressStatus(Object? raw) =>
    raw == 'NEW' ? ProgressStatus.first : _enum(ProgressStatus.values, raw, ProgressStatus.unknown);

class StrengthBasis {
  final String? exerciseId;
  final String? nameKo;
  final double? weightKg;
  final int? reps;
  final String? date;
  final double? ratio;
  const StrengthBasis({this.exerciseId, this.nameKo, this.weightKg, this.reps, this.date, this.ratio});

  factory StrengthBasis.fromJson(Map<String, Object?> j) => StrengthBasis(
    exerciseId: _s(j['exerciseId']),
    nameKo: _s(j['nameKo']),
    weightKg: _n(j['weightKg']),
    reps: _i(j['reps']),
    date: _s(j['date']),
    ratio: _n(j['ratio']),
  );
}

class KgPoint {
  final String weekStart;
  final double kg;
  const KgPoint(this.weekStart, this.kg);

  static List<KgPoint> list(Object? v) => [
    for (final e in _ml(v))
      if (_s(e['weekStart']) != null && _n(e['kg']) != null) KgPoint(_s(e['weekStart'])!, _n(e['kg'])!),
  ];
}

enum ForecastKind { trend, plan, unknown }

class LiftForecast {
  final ForecastKind kind;
  final String? date;
  final double kg;
  final double? lowKg;
  final double? highKg;
  const LiftForecast({this.kind = ForecastKind.unknown, this.date, required this.kg, this.lowKg, this.highKg});

  static LiftForecast? fromJson(Object? v) {
    final j = _m(v);
    final kg = _n(j['kg']);
    if (kg == null) return null;
    return LiftForecast(
      kind: _enum(ForecastKind.values, j['kind'], ForecastKind.unknown),
      date: _s(j['date']),
      kg: kg,
      lowKg: _n(j['lowKg']),
      highKg: _n(j['highKg']),
    );
  }
}

class StrengthLift {
  /// SQUAT | BENCH | DEADLIFT
  final String key;
  final String? exerciseId;
  final String nameKo;
  final double? currentKg;
  final StrengthSource source;
  final bool estimated;
  final double? lowKg;
  final double? highKg;
  final StrengthBasis? basis;
  final ProgressStatus status;
  final List<KgPoint> series;
  final LiftForecast? forecast;
  const StrengthLift({
    this.key = '',
    this.exerciseId,
    this.nameKo = '',
    this.currentKg,
    this.source = StrengthSource.unknown,
    this.estimated = false,
    this.lowKg,
    this.highKg,
    this.basis,
    this.status = ProgressStatus.unknown,
    this.series = const [],
    this.forecast,
  });

  /// 다른 종목·계획에서 끌어온 값. 경고 판단에 쓰지 않는다.
  bool get derived => source == StrengthSource.inferred || source == StrengthSource.plan;

  factory StrengthLift.fromJson(Map<String, Object?> j) => StrengthLift(
    key: _s(j['key']) ?? '',
    exerciseId: _s(j['exerciseId']),
    nameKo: _s(j['nameKo']) ?? '',
    currentKg: _n(j['currentKg']),
    source: _enum(StrengthSource.values, j['source'], StrengthSource.unknown),
    estimated: j['estimated'] == true,
    lowKg: _n(j['lowKg']),
    highKg: _n(j['highKg']),
    basis: _obj(j['basis'], StrengthBasis.fromJson),
    status: _progressStatus(j['status']),
    series: KgPoint.list(j['series']),
    forecast: LiftForecast.fromJson(j['forecast']),
  );
}

class OverviewStrength {
  final double? totalKg;
  final double? lowKg;
  final double? highKg;
  final bool estimated;
  final double? deltaKg;
  final double? forecastTotalKg;
  final String? forecastDate;
  final List<StrengthLift> lifts;
  const OverviewStrength({
    this.totalKg,
    this.lowKg,
    this.highKg,
    this.estimated = false,
    this.deltaKg,
    this.forecastTotalKg,
    this.forecastDate,
    this.lifts = const [],
  });

  factory OverviewStrength.fromJson(Map<String, Object?> j) => OverviewStrength(
    totalKg: _n(j['totalKg']),
    lowKg: _n(j['lowKg']),
    highKg: _n(j['highKg']),
    estimated: j['estimated'] == true,
    deltaKg: _n(j['deltaKg']),
    forecastTotalKg: _n(j['forecastTotalKg']),
    forecastDate: _s(j['forecastDate']),
    lifts: [for (final e in _ml(j['lifts'])) StrengthLift.fromJson(e)],
  );
}

enum ExerciseMeaning { normal, assisted, bodyweight, duration, unknown }

enum BaselineKind { first, weeksAgo, unknown }

class BestSet {
  final String? date;
  final double? weightKg;
  final int? reps;
  final int? durationSec;
  const BestSet({this.date, this.weightKg, this.reps, this.durationSec});

  factory BestSet.fromJson(Map<String, Object?> j) =>
      BestSet(date: _s(j['date']), weightKg: _n(j['weightKg']), reps: _i(j['reps']), durationSec: _i(j['durationSec']));
}

class ExerciseProgressRow {
  final String exerciseId;
  final String nameKo;
  final ExerciseMeaning meaning;
  final int sessions;
  final ProgressStatus status;
  final BestSet? baseline;
  final BaselineKind baselineKind;
  final BestSet? last;
  final double? deltaKg;
  final int? deltaReps;
  final int? deltaSec;
  final int? stalledWeeks;
  const ExerciseProgressRow({
    this.exerciseId = '',
    this.nameKo = '',
    this.meaning = ExerciseMeaning.unknown,
    this.sessions = 0,
    this.status = ProgressStatus.unknown,
    this.baseline,
    this.baselineKind = BaselineKind.unknown,
    this.last,
    this.deltaKg,
    this.deltaReps,
    this.deltaSec,
    this.stalledWeeks,
  });

  factory ExerciseProgressRow.fromJson(Map<String, Object?> j) => ExerciseProgressRow(
    exerciseId: _s(j['exerciseId']) ?? '',
    nameKo: _s(j['nameKo']) ?? '',
    meaning: _enum(ExerciseMeaning.values, j['meaning'], ExerciseMeaning.unknown),
    sessions: _i(j['sessions']) ?? 0,
    status: _progressStatus(j['status']),
    baseline: _obj(j['baseline'], BestSet.fromJson),
    baselineKind: _enum(BaselineKind.values, j['baselineKind'], BaselineKind.unknown),
    last: _obj(j['last'], BestSet.fromJson),
    deltaKg: _n(j['deltaKg']),
    deltaReps: _i(j['deltaReps']),
    deltaSec: _i(j['deltaSec']),
    stalledWeeks: _i(j['stalledWeeks']),
  );
}

class MuscleSets {
  final String muscle;
  final double done;
  final double planned;
  final double target;
  final double? typical;

  /// BACK 행에만: 등+광배근을 한 부위로 센 값(판단에 쓴다).
  final double? groupDone;
  final double? groupPlanned;
  const MuscleSets({
    this.muscle = '',
    this.done = 0,
    this.planned = 0,
    this.target = 0,
    this.typical,
    this.groupDone,
    this.groupPlanned,
  });

  factory MuscleSets.fromJson(Map<String, Object?> j) => MuscleSets(
    muscle: _s(j['muscle']) ?? '',
    done: _n(j['done']) ?? 0,
    planned: _n(j['planned']) ?? 0,
    target: _n(j['target']) ?? 0,
    typical: _n(j['typical']),
    groupDone: _n(j['groupDone']),
    groupPlanned: _n(j['groupPlanned']),
  );
}

enum MusclesBasis { plan, recent, none, unknown }

enum BodyStatus {
  noData,
  single,
  fastLoss,
  losingMostlyFat,
  losingLean,
  gainingMostlyLean,
  gainingFat,
  weightDown,
  weightUp,
  stable,
  notShared,
  unknown,
}

class BodyPoint {
  final String? date;
  final double weightKg;
  final double leanKg;
  final double fatKg;
  const BodyPoint({this.date, required this.weightKg, required this.leanKg, required this.fatKg});

  static BodyPoint? fromJson(Object? v) {
    final j = _m(v);
    final w = _n(j['weightKg']), lean = _n(j['leanKg']), fat = _n(j['fatKg']);
    if (w == null || lean == null || fat == null) return null;
    return BodyPoint(date: _s(j['date']), weightKg: w, leanKg: lean, fatKg: fat);
  }
}

class OverviewBody {
  final BodyStatus status;
  final double? weightKg;
  final double? deltaKg;
  final String? from;
  final String? to;
  final double? pctPerWeek;
  final double? fatPct;
  final BodyPoint? compositionFrom;
  final BodyPoint? compositionTo;
  final List<KgPoint> series;
  const OverviewBody({
    this.status = BodyStatus.unknown,
    this.weightKg,
    this.deltaKg,
    this.from,
    this.to,
    this.pctPerWeek,
    this.fatPct,
    this.compositionFrom,
    this.compositionTo,
    this.series = const [],
  });

  factory OverviewBody.fromJson(Map<String, Object?> j) => OverviewBody(
    status: _enum(BodyStatus.values, j['status'], BodyStatus.unknown),
    weightKg: _n(j['weightKg']),
    deltaKg: _n(j['deltaKg']),
    from: _s(j['from']),
    to: _s(j['to']),
    pctPerWeek: _n(j['pctPerWeek']),
    fatPct: _n(j['fatPct']),
    compositionFrom: BodyPoint.fromJson(_m(j['composition'])['from']),
    compositionTo: BodyPoint.fromJson(_m(j['composition'])['to']),
    series: KgPoint.list(j['series']),
  );
}

class FlowWeek {
  final String weekStart;
  final int? weekNo;
  final int done;
  final int planned;
  final bool current;
  final bool light;
  const FlowWeek({
    this.weekStart = '',
    this.weekNo,
    this.done = 0,
    this.planned = 0,
    this.current = false,
    this.light = false,
  });

  factory FlowWeek.fromJson(Map<String, Object?> j) => FlowWeek(
    weekStart: _s(j['weekStart']) ?? '',
    weekNo: _i(j['weekNo']),
    done: _i(j['done']) ?? 0,
    planned: _i(j['planned']) ?? 0,
    current: j['current'] == true,
    light: j['light'] == true,
  );
}

class OverviewFlow {
  final List<FlowWeek> weeks;
  final int currentDone;
  final int currentPlanned;
  final int weeksSinceLight;
  final int? nextLightWeekNo;
  const OverviewFlow({
    this.weeks = const [],
    this.currentDone = 0,
    this.currentPlanned = 0,
    this.weeksSinceLight = 0,
    this.nextLightWeekNo,
  });

  factory OverviewFlow.fromJson(Map<String, Object?> j) => OverviewFlow(
    weeks: [for (final e in _ml(j['weeks'])) FlowWeek.fromJson(e)],
    currentDone: _i(j['currentDone']) ?? 0,
    currentPlanned: _i(j['currentPlanned']) ?? 0,
    weeksSinceLight: _i(j['weeksSinceLight']) ?? 0,
    nextLightWeekNo: _i(j['nextLightWeekNo']),
  );
}

class AnalysisOverview {
  final int weeks;
  final DateTime? generatedAt;
  final String? today;
  final OverviewProgram? program;
  final Decision decision;
  final OverviewStrength strength;
  final List<ExerciseProgressRow> exercises;
  final List<MuscleSets> muscles;
  final MusclesBasis musclesBasis;
  final OverviewBody body;
  final OverviewFlow flow;
  const AnalysisOverview({
    this.weeks = 12,
    this.generatedAt,
    this.today,
    this.program,
    this.decision = const Decision(),
    this.strength = const OverviewStrength(),
    this.exercises = const [],
    this.muscles = const [],
    this.musclesBasis = MusclesBasis.unknown,
    this.body = const OverviewBody(),
    this.flow = const OverviewFlow(),
  });

  factory AnalysisOverview.fromJson(Map<String, Object?> j) => AnalysisOverview(
    weeks: _i(j['weeks']) ?? 12,
    generatedAt: DateTime.tryParse(_s(j['generatedAt']) ?? ''),
    today: _s(j['today']),
    program: _obj(j['program'], OverviewProgram.fromJson),
    decision: Decision.fromJson(_m(j['decision'])),
    strength: OverviewStrength.fromJson(_m(j['strength'])),
    exercises: [for (final e in _ml(j['exercises'])) ExerciseProgressRow.fromJson(e)],
    muscles: [for (final e in _ml(j['muscles'])) MuscleSets.fromJson(e)],
    musclesBasis: _enum(MusclesBasis.values, j['musclesBasis'], MusclesBasis.unknown),
    body: OverviewBody.fromJson(_m(j['body'])),
    flow: OverviewFlow.fromJson(_m(j['flow'])),
  );
}
