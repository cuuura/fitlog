// ignore_for_file: constant_identifier_names
// contracts/v0.2/openapi.yaml 스키마를 손으로 옮긴 DTO(프로그램·인스턴스·계획·기록). 트랙 리드 소유.
// 프로그램 정의(program.schema.json)는 앱이 해석하지 않고 Map 그대로 다룬다(계산은 서버에서만).
import 'analysis_dto.dart' show AtLocation, GymMachine, LoadBasis, MachineRatio, atLocationFrom, loadBasisFrom, machineNamesFrom;
import 'dto.dart' show WeightStepProfile;
import 'trainer_dto.dart' show UserRef;
import 'location_check_dto.dart' show LocationCheck;

DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();
double? _num(Object? v) => v == null ? null : (v as num).toDouble();
T _enumByName<T extends Enum>(List<T> values, Object? name) =>
    values.firstWhere((e) => e.name == name, orElse: () => throw FormatException('unknown enum $name for $T'));
Map<String, double> _kgMap(Object? v) => {
  for (final e in ((v as Map?) ?? const {}).entries) e.key as String: (e.value as num).toDouble(),
};
Map<String, int> _intMap(Object? v) => {
  for (final e in ((v as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt(),
};

/// `startDate`, `scheduledDate` 같은 날짜(시간 없음). 'YYYY-MM-DD'.
String formatDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

/// v1.1: 회당 운동 시간 어림(분). min==max면 한 값.
class SessionMinutes {
  final int min;
  final int max;
  const SessionMinutes({required this.min, required this.max});

  /// 객체가 아니거나 숫자가 아니면 null(숨김).
  static SessionMinutes? tryParse(Object? v) {
    if (v is! Map) return null;
    final a = v['min'], b = v['max'];
    if (a is! num || b is! num) return null;
    final lo = a.toInt(), hi = b.toInt();
    if (lo <= 0 || hi < lo) return null;
    return SessionMinutes(min: lo, max: hi);
  }
}

enum ProgramSource { TEMPLATE, USER, AI_JSON, AI_MCP }

/// GET /v1/programs?source=
enum ProgramListSource { TEMPLATE, MINE }

enum InstanceStatus { ACTIVE, PAUSED, FINISHED }

enum SkipPolicy { SHIFT, FIXED_DATE }

enum SuggestNeeds { TM, WORKING, E1RM }

/// v1.2 2차: 끝 동작. 모르는 값은 null(무시).
enum OnEndType { REPEAT, FINISH, NEXT_PROGRAM }

OnEndType? _onEndTypeOrNull(Object? v) => OnEndType.values.where((e) => e.name == v).firstOrNull;

/// 끝 동작(정의 onEnd·시작 요청 onEnd 공용). NEXT_PROGRAM만 programId·carryTm을 쓴다.
class OnEnd {
  final OnEndType type;
  final String? programId;
  final bool carryTm;
  const OnEnd(this.type, {this.programId, this.carryTm = true});

  /// 객체가 아니거나 모르는 type이면 null.
  static OnEnd? tryParse(Object? v) {
    if (v is! Map) return null;
    final t = _onEndTypeOrNull(v['type']);
    if (t == null) return null;
    return OnEnd(t, programId: v['programId'] as String?, carryTm: v['carryTm'] as bool? ?? true);
  }

  Map<String, Object?> toJson() => {
    'type': type.name,
    if (type == OnEndType.NEXT_PROGRAM) ...{'programId': ?programId, if (!carryTm) 'carryTm': false},
  };
}

/// v1.2 2차: 인스턴스의 현재 단계. week는 단계 안 주.
class InstancePhase {
  final int index;
  final String key;
  final String name;
  final int week;
  final int weeks;
  final int count;
  const InstancePhase({
    required this.index,
    required this.key,
    required this.name,
    required this.week,
    required this.weeks,
    required this.count,
  });

  static InstancePhase? tryParse(Object? v) {
    if (v is! Map) return null;
    final name = v['name'];
    if (name is! String || v['week'] is! num || v['weeks'] is! num) return null;
    return InstancePhase(
      index: (v['index'] as num?)?.toInt() ?? 0,
      key: v['key'] as String? ?? '',
      name: name,
      week: (v['week'] as num).toInt(),
      weeks: (v['weeks'] as num).toInt(),
      count: (v['count'] as num?)?.toInt() ?? 1,
    );
  }
}

/// v1.0(body-strength.md §3): MEASURED(실측)·CALCULATED(환산)·ESTIMATED(기록 자동 추정)·INFERRED(다른 종목에서 유추).
enum OneRmSource { MEASURED, CALCULATED, ESTIMATED, INFERRED }

/// v1.2 3단계: 1RM 신뢰도. 모르는 값은 null.
enum OneRmConfidence { HIGH, MEDIUM, LOW }

/// v1.2 3단계: 현재 1RM의 나이·신뢰도·최근 추정·오래됨 경고. 모든 필드가 선택이다(옛 서버면 전부 null).
class OneRmFreshness {
  const OneRmFreshness({this.ageDays, this.confidence, this.recentEstimateKg, this.staleWarning});
  final int? ageDays;
  final OneRmConfidence? confidence;
  final double? recentEstimateKg;

  /// STALE_ONE_RM 경고. 서버가 문자열·객체({message})·true 어느 쪽으로 줘도 '있음'이며, 메시지가 없으면 빈 문자열.
  final String? staleWarning;

  static const none = OneRmFreshness();

  bool get isEmpty => ageDays == null && confidence == null && recentEstimateKg == null && staleWarning == null;

  /// 값이 'currentOneRm' 객체든 항목 자체든, 있는 필드만 읽는다. 형식이 달라도 예외 없이 null.
  factory OneRmFreshness.fromJson(Map<String, Object?>? j) {
    if (j == null) return none;
    final w = j['staleWarning'];
    final warn = switch (w) {
      final String t when t.isNotEmpty => t,
      final Map m => (m['message'] ?? m['code'] ?? '').toString(),
      true => '',
      _ => null,
    };
    final age = j['ageDays'];
    final recent = j['recentEstimateKg'];
    return OneRmFreshness(
      ageDays: age is num ? age.toInt() : null,
      confidence: OneRmConfidence.values.where((e) => e.name == j['confidence']).firstOrNull,
      recentEstimateKg: recent is num ? recent.toDouble() : null,
      staleWarning: warn,
    );
  }
}

class ProgramSummary {
  final String id;
  final String? templateKey;
  final String name;
  final String? description;
  final bool builtIn;
  final int dayCount;
  final ProgramSource? source;

  /// v0.3: 가져오기로 만든 프로그램이면 묶음 id.
  final String? importBatchId;

  /// BODYBUILDING | POWERBUILDING | POWERLIFTING | GENERAL_STRENGTH | BODYWEIGHT.
  /// 옛 서버는 보내지 않고, 미래 값이 올 수 있어 enum이 아닌 문자열로 둔다.
  final String? category;

  /// BEGINNER | INTERMEDIATE | ADVANCED. 미래 값이 올 수 있어 문자열로 둔다.
  final String? level;

  /// 같은 기준 무게 체계의 변형 묶음 키와 묶음 안 구성 이름.
  final String? family;
  final String? variantLabel;

  /// 흔히 부르는 이름(검색용). 없으면 빈 목록.
  final List<String> aka;

  /// 쉬운 말 규칙 세 줄. 없거나 형식이 틀리면 null.
  final ProgramRules? rules;

  /// v1.1: 회당 시간 어림. 없으면 null.
  final SessionMinutes? sessionMinutes;

  /// v1.2 2차: 정의만으로 정해지는 전체 주 수와 단계 수. 없으면 null.
  final int? totalWeeks;
  final int? phaseCount;

  /// v1.2 4차: 필요한 기구 코드(슬롯 제외). 옛 서버는 보내지 않으므로 null = 모름(필터에서 가능으로 본다).
  final List<String>? equipment;

  /// v2.0: 트레이너가 배정한 프로그램이면 그 트레이너. 없으면 null.
  final UserRef? assignedBy;
  const ProgramSummary({
    required this.id,
    this.templateKey,
    required this.name,
    this.description,
    required this.builtIn,
    required this.dayCount,
    this.source,
    this.importBatchId,
    this.category,
    this.level,
    this.family,
    this.variantLabel,
    this.aka = const [],
    this.rules,
    this.sessionMinutes,
    this.totalWeeks,
    this.phaseCount,
    this.equipment,
    this.assignedBy,
  });

  factory ProgramSummary.fromJson(Map<String, Object?> j) => ProgramSummary(
    id: j['id'] as String? ?? '', // POST /programs/validate 응답은 id 생략
    templateKey: j['templateKey'] as String?,
    name: j['name'] as String,
    description: j['description'] as String?,
    builtIn: j['builtIn'] as bool,
    dayCount: j['dayCount'] as int,
    source: j['source'] == null ? null : _enumByName(ProgramSource.values, j['source']),
    importBatchId: j['importBatchId'] as String?,
    category: j['category'] is String ? j['category'] as String : null,
    level: j['level'] is String ? j['level'] as String : null,
    family: j['family'] is String ? j['family'] as String : null,
    variantLabel: j['variantLabel'] is String ? j['variantLabel'] as String : null,
    aka: j['aka'] is List ? [for (final e in j['aka'] as List) if (e is String) e] : const [],
    rules: ProgramRules.tryParse(j['rules']),
    sessionMinutes: SessionMinutes.tryParse(j['sessionMinutes']),
    totalWeeks: j['totalWeeks'] is num ? (j['totalWeeks'] as num).toInt() : null,
    phaseCount: j['phaseCount'] is num ? (j['phaseCount'] as num).toInt() : null,
    equipment: j['equipment'] is List ? [for (final e in j['equipment'] as List) if (e is String) e] : null,
    assignedBy: UserRef.tryParse(j['assignedBy']),
  );
}

/// 템플릿 규칙 세 줄(오르면 / 실패하면 / 낮출 때). 서버가 ko 로 내려준다.
class ProgramRules {
  final String progress;
  final String failure;
  final String deload;
  const ProgramRules({required this.progress, required this.failure, required this.deload});

  /// 객체가 아니거나 세 줄 중 하나라도 문자열이 아니면 null.
  static ProgramRules? tryParse(Object? v) {
    if (v is! Map) return null;
    final p = v['progress'], f = v['failure'], d = v['deload'];
    if (p is String && f is String && d is String) return ProgramRules(progress: p, failure: f, deload: d);
    return null;
  }
}

class Program extends ProgramSummary {
  /// program.schema.json 형식 그대로. 화면 표시에 필요한 부분만 읽는다(days[].name, days[].exercises[].lift, lifts 등).
  final Map<String, Object?> definition;

  /// v1.2: PUT /v1/programs/{id} 응답에만 있다. 이 프로그램의 ACTIVE·PAUSED 인스턴스 id.
  final List<String> activeInstanceIds;

  /// v1.2 이력: 정의가 바뀔 때마다 오르는 버전. 옛 서버는 보내지 않으므로 null.
  final int? revision;
  const Program({
    required super.id,
    super.templateKey,
    required super.name,
    super.description,
    required super.builtIn,
    required super.dayCount,
    super.source,
    super.importBatchId,
    super.category,
    super.level,
    super.family,
    super.variantLabel,
    super.aka,
    super.rules,
    super.sessionMinutes,
    super.totalWeeks,
    super.phaseCount,
    super.equipment,
    super.assignedBy,
    required this.definition,
    this.activeInstanceIds = const [],
    this.revision,
  });

  factory Program.fromJson(Map<String, Object?> j) {
    final s = ProgramSummary.fromJson(j);
    return Program(
      id: s.id,
      templateKey: s.templateKey,
      name: s.name,
      description: s.description,
      builtIn: s.builtIn,
      dayCount: s.dayCount,
      source: s.source,
      importBatchId: s.importBatchId,
      category: s.category,
      level: s.level,
      family: s.family,
      variantLabel: s.variantLabel,
      aka: s.aka,
      rules: s.rules,
      sessionMinutes: s.sessionMinutes,
      totalWeeks: s.totalWeeks,
      phaseCount: s.phaseCount,
      equipment: s.equipment,
      assignedBy: s.assignedBy,
      definition: (j['definition'] as Map).cast<String, Object?>(),
      activeInstanceIds: j['activeInstanceIds'] is List
          ? [for (final e in j['activeInstanceIds'] as List) if (e is String) e]
          : const [],
      revision: j['revision'] is num ? (j['revision'] as num).toInt() : null,
    );
  }
}

/// GET /v1/programs/{id}/suggest 한 줄.
/// v1.2: 다른 종목에서 유추할 때 기준으로 쓸 수 있는 내 종목(계약 start-weight-inference.md §3).
class InferenceCandidate {
  const InferenceCandidate({required this.exerciseId, required this.oneRmKg, required this.oneRmSource, this.suggestedRatio});

  final String exerciseId;
  final double oneRmKg;
  final OneRmSource oneRmSource;

  /// 대상 1RM ≈ [oneRmKg] × 값. 비율표로 구할 수 없으면 null.
  final double? suggestedRatio;

  factory InferenceCandidate.fromJson(Map<String, Object?> j) => InferenceCandidate(
    exerciseId: j['exerciseId'] as String,
    oneRmKg: (j['oneRmKg'] as num).toDouble(),
    // 모르는 출처는 기록 추정으로 본다(실측처럼 보이지 않게).
    oneRmSource: OneRmSource.values.where((e) => e.name == j['oneRmSource']).firstOrNull ?? OneRmSource.ESTIMATED,
    suggestedRatio: (j['suggestedRatio'] as num?)?.toDouble(),
  );
}

class SuggestItem {
  final String key;
  final String exerciseId;
  final SuggestNeeds needs;
  final double? oneRmKg;
  final OneRmSource? oneRmSource;

  /// null이면 사용자가 입력해야 한다.
  final double? suggestedKg;

  /// v1.1: true면 시작 시 값을 비워둘 수 있다(첫 운동 기록으로 정함).
  final bool optional;

  /// v1.1: 자동 계산 종목이면 기준 종목 키와 비율(예: squat, 0.8). 아니면 null.
  final String? derivedFrom;
  final double? derivedRatio;

  /// v1.0: oneRmSource가 INFERRED일 때 기준 종목 id와 비율.
  final String? inferredFrom;
  final double? inferenceRatio;

  /// v1.2: 1RM에 곱해 이 칸 값을 만드는 비율(TM 0.9·작업 무게 0.8 등). 옛 서버면 null.
  final double? percent;

  /// v1.2 3단계: 1RM 나이·신뢰도·오래됨 경고(없으면 [OneRmFreshness.none]).
  final OneRmFreshness freshness;
  const SuggestItem({
    required this.key,
    required this.exerciseId,
    required this.needs,
    this.oneRmKg,
    this.oneRmSource,
    this.suggestedKg,
    this.optional = false,
    this.derivedFrom,
    this.derivedRatio,
    this.inferredFrom,
    this.inferenceRatio,
    this.percent,
    this.freshness = OneRmFreshness.none,
  });

  /// 1RM → 이 칸 값 비율. 서버가 안 주면 엔진 기본값(TM 0.9, 작업 무게 0.8).
  double get percentOrDefault => percent ?? switch (needs) {
    SuggestNeeds.TM => 0.9,
    SuggestNeeds.WORKING => 0.8,
    SuggestNeeds.E1RM => 1.0,
  };

  /// 자동 계산 종목(기준 종목이 있음).
  bool get isDerived => derivedFrom != null;

  /// 비워도 시작할 수 있는 종목(첫 운동에서 정하기·자동 계산).
  bool get canSkip => optional || isDerived;

  /// 모르는 needs 값(앞으로 추가될 수 있음)이면 null. 목록은 이걸로 읽어 그 줄만 건너뛴다.
  static SuggestItem? tryParse(Map<String, Object?> j) =>
      SuggestNeeds.values.any((e) => e.name == j['needs']) ? SuggestItem.fromJson(j) : null;

  factory SuggestItem.fromJson(Map<String, Object?> j) => SuggestItem(
    key: j['key'] as String,
    exerciseId: j['exerciseId'] as String,
    needs: _enumByName(SuggestNeeds.values, j['needs']),
    oneRmKg: _num(j['oneRmKg']),
    // 모르는 출처 값(앞으로 추가될 수 있음)은 예외 대신 null.
    oneRmSource: OneRmSource.values.where((e) => e.name == j['oneRmSource']).firstOrNull,
    suggestedKg: _num(j['suggestedKg']),
    optional: j['optional'] as bool? ?? false,
    derivedFrom: j['derivedFrom'] is String ? j['derivedFrom'] as String : null,
    derivedRatio: j['derivedRatio'] is num ? (j['derivedRatio'] as num).toDouble() : null,
    inferredFrom: j['inferredFrom'] is String ? j['inferredFrom'] as String : null,
    inferenceRatio: j['inferenceRatio'] is num ? (j['inferenceRatio'] as num).toDouble() : null,
    percent: j['percent'] is num && (j['percent'] as num) > 0 ? (j['percent'] as num).toDouble() : null,
    freshness: OneRmFreshness.fromJson(j),
  );
}

class StartInstance {
  final String id;
  final String programId;
  final DateTime startDate;
  final String tz;
  final SkipPolicy skipPolicy;
  final Map<String, double> tm;
  final Map<String, double> working;

  /// v1.1: 날 키 → 요일(MON~SUN). 바꾼 날만 담는다. 비면 보내지 않는다.
  final Map<String, String> weekdays;

  /// v1.2 2차: RPE 하중의 기준 1RM(키 → kg). 비면 보내지 않는다.
  final Map<String, double> e1rm;

  /// v1.2 2차: 기간(주, 1~104)과 끝 동작. null이면 보내지 않는다(기본값 통과).
  final int? durationWeeks;
  final OnEnd? onEnd;

  /// v1.2 3차: 슬롯 lift 키 → 고른 종목 id. 비면 보내지 않는다.
  final Map<String, String> slotChoices;
  const StartInstance({
    required this.id,
    required this.programId,
    required this.startDate,
    required this.tz,
    this.skipPolicy = SkipPolicy.SHIFT,
    this.tm = const {},
    this.working = const {},
    this.weekdays = const {},
    this.e1rm = const {},
    this.durationWeeks,
    this.onEnd,
    this.slotChoices = const {},
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'programId': programId,
    'startDate': formatDate(startDate),
    'tz': tz,
    'skipPolicy': skipPolicy.name,
    if (tm.isNotEmpty) 'tm': tm,
    if (working.isNotEmpty) 'working': working,
    if (weekdays.isNotEmpty) 'weekdays': weekdays,
    if (e1rm.isNotEmpty) 'e1rm': e1rm,
    'durationWeeks': ?durationWeeks,
    if (onEnd != null) 'onEnd': onEnd!.toJson(),
    if (slotChoices.isNotEmpty) 'slotChoices': slotChoices,
  };
}

/// POST /v1/programs/{id}/preview 요청: StartInstance에서 id·programId를 뺀 모양 + count.
class StartPreviewRequest {
  final DateTime startDate;
  final String tz;
  final SkipPolicy skipPolicy;
  final Map<String, double> tm;
  final Map<String, double> working;
  final Map<String, String> weekdays;
  final int count;
  final Map<String, double> e1rm;
  final int? durationWeeks;
  final OnEnd? onEnd;
  final Map<String, String> slotChoices;
  const StartPreviewRequest({
    required this.startDate,
    required this.tz,
    this.skipPolicy = SkipPolicy.SHIFT,
    this.tm = const {},
    this.working = const {},
    this.weekdays = const {},
    this.count = 1,
    this.e1rm = const {},
    this.durationWeeks,
    this.onEnd,
    this.slotChoices = const {},
  });

  Map<String, Object?> toJson() => {
    'startDate': formatDate(startDate),
    'tz': tz,
    'skipPolicy': skipPolicy.name,
    'tm': tm,
    'working': working,
    if (weekdays.isNotEmpty) 'weekdays': weekdays,
    'count': count,
    if (e1rm.isNotEmpty) 'e1rm': e1rm,
    'durationWeeks': ?durationWeeks,
    if (onEnd != null) 'onEnd': onEnd!.toJson(),
    if (slotChoices.isNotEmpty) 'slotChoices': slotChoices,
  };
}

/// 슬롯 후보(GET slot-candidates). 알 수 없는 type 은 문자열 그대로 둔다.
class SlotCandidate {
  final String exerciseId;
  final String nameKo;
  final String? primaryMuscle;
  final String? type;
  final bool recent;

  /// v1.2 묶음 2: 이 장소에서 가능한 근거(없으면 모름)와 연결된 기구 이름.
  final AtLocation? atLocation;
  final List<String> machineNames;
  const SlotCandidate({
    required this.exerciseId,
    required this.nameKo,
    this.primaryMuscle,
    this.type,
    this.recent = false,
    this.atLocation,
    this.machineNames = const [],
  });
  factory SlotCandidate.fromJson(Map<String, Object?> j) => SlotCandidate(
    exerciseId: j['exerciseId'] as String,
    nameKo: j['nameKo'] as String? ?? '',
    primaryMuscle: j['primaryMuscle'] as String?,
    type: j['type'] as String?,
    recent: j['recent'] as bool? ?? false,
    atLocation: atLocationFrom(j['atLocation']),
    machineNames: machineNamesFrom(j['machineNames']),
  );
}

/// 미리 계산 응답. 저장하지 않는다.
class StartPreview {
  final List<PlannedWorkout> workouts;

  /// 실제로 시작될 값(자동 계산이 채운 값 포함).
  final Map<String, double> inputsTm;
  final Map<String, double> inputsWorking;
  final Map<String, double> inputsE1rm;

  /// inputs 중 요청에 없어서 서버가 채운 키.
  final List<String> derived;

  /// 묶음 2 1-4: 이 장소에서 못 하는 종목(없으면 null).
  final LocationCheck? locationCheck;
  const StartPreview({
    this.workouts = const [],
    this.inputsTm = const {},
    this.inputsWorking = const {},
    this.inputsE1rm = const {},
    this.derived = const [],
    this.locationCheck,
  });

  factory StartPreview.fromJson(Map<String, Object?> j) {
    final inputs = j['inputs'] is Map ? (j['inputs'] as Map).cast<String, Object?>() : const <String, Object?>{};
    Map<String, double> kg(Object? v) => v is Map
        ? {for (final e in v.entries) if (e.value is num) '${e.key}': (e.value as num).toDouble()}
        : const {};
    return StartPreview(
      workouts: [
        for (final w in (j['workouts'] as List? ?? const []))
          if (w is Map) PlannedWorkout.fromJson(w.cast()),
      ],
      inputsTm: kg(inputs['tm']),
      inputsWorking: kg(inputs['working']),
      inputsE1rm: kg(inputs['e1rm']),
      derived: [for (final d in (j['derived'] as List? ?? const [])) if (d is String) d],
      locationCheck: LocationCheck.tryParse(j['locationCheck']),
    );
  }
}

class InstanceState {
  final Map<String, double> tm;
  final Map<String, double> working;
  final Map<String, int> stage;
  final Map<String, int> failStreak;

  /// v1.2 2차: RPE 하중의 기준 1RM. 없으면 빈 맵.
  final Map<String, double> e1rm;
  final int? week;
  final int? cycle;
  final int? seq;
  const InstanceState({
    this.tm = const {},
    this.working = const {},
    this.stage = const {},
    this.failStreak = const {},
    this.e1rm = const {},
    this.week,
    this.cycle,
    this.seq,
  });

  factory InstanceState.fromJson(Map<String, Object?> j) => InstanceState(
    tm: _kgMap(j['tm']),
    working: _kgMap(j['working']),
    stage: _intMap(j['stage']),
    failStreak: _intMap(j['failStreak']),
    e1rm: _kgMap(j['e1rm']),
    week: j['week'] as int?,
    cycle: j['cycle'] as int?,
    seq: j['seq'] as int?,
  );
  Map<String, Object?> toJson() => {
    'tm': tm,
    'working': working,
    'stage': stage,
    'failStreak': failStreak,
    if (e1rm.isNotEmpty) 'e1rm': e1rm,
    'week': ?week,
    'cycle': ?cycle,
    'seq': ?seq,
  };
}

class Instance {
  final String id;
  final String programId;
  final String name;
  final InstanceStatus status;
  final SkipPolicy skipPolicy;
  final DateTime startDate;
  final InstanceState state;
  final PlannedWorkout? next;

  /// v1.2: 서버가 인스턴스에 저장한 정의(시작 시점 스냅샷). 없으면 null.
  final Map<String, Object?>? definition;
  /// v1.2: 날(dayKey)별 기억한 운동 순서(정의 인덱스 순열). 없으면 빈 맵.
  final Map<String, List<int>> dayOrder;

  /// v1.2 2차: 현재 단계(phases가 없으면 null), 지난 주 수 합계, 전체 주(끝이 없으면 null).
  final InstancePhase? phase;
  final int weeksDone;
  final int? totalWeeks;
  final DateTime? finishedAt;

  /// NEXT_PROGRAM으로 이어진 앞·뒤 인스턴스와 이어가지 못한 사유(서버 문구).
  final String? previousInstanceId;
  final String? nextInstanceId;
  final String? nextError;

  /// v1.2 W1: 끝난(FINISHED) 인스턴스의 종목별 시작→끝 값·완료 회차. 구버전 서버·진행 중이면 null.
  final InstanceResult? result;

  /// v2.0: 트레이너가 배정했으면 그 트레이너.
  final UserRef? assignedBy;

  /// v1.2 이력: 이 진행이 쓰는 정의의 프로그램 revision(진행만 고쳤으면 null), 원본의 현재 revision, 원본이 더 새로우면 true.
  /// 옛 서버·템플릿 인스턴스는 보내지 않으므로 null·null·false.
  final int? definitionRevision;
  final int? programRevision;
  final bool stale;

  /// 같은 프로그램의 다른 ACTIVE·PAUSED 진행 id. 구버전 서버는 보내지 않으므로 빈 목록.
  final List<String> sameProgramActive;
  const Instance({
    required this.id,
    required this.programId,
    required this.name,
    required this.status,
    required this.skipPolicy,
    required this.startDate,
    required this.state,
    this.next,
    this.definition,
    this.dayOrder = const {},
    this.phase,
    this.weeksDone = 0,
    this.totalWeeks,
    this.finishedAt,
    this.previousInstanceId,
    this.nextInstanceId,
    this.nextError,
    this.result,
    this.assignedBy,
    this.definitionRevision,
    this.programRevision,
    this.stale = false,
    this.sameProgramActive = const [],
  });

  factory Instance.fromJson(Map<String, Object?> j) => Instance(
    id: j['id'] as String,
    programId: j['programId'] as String,
    name: j['name'] as String,
    status: _enumByName(InstanceStatus.values, j['status']),
    skipPolicy: _enumByName(SkipPolicy.values, j['skipPolicy']),
    startDate: _date(j['startDate'])!,
    state: InstanceState.fromJson(((j['state'] as Map?) ?? const {}).cast()),
    next: j['next'] == null ? null : PlannedWorkout.fromJson((j['next'] as Map).cast()),
    definition: j['definition'] is Map ? (j['definition'] as Map).cast<String, Object?>() : null,
    dayOrder: {
      for (final e in ((j['dayOrder'] as Map?) ?? const {}).entries)
        e.key as String: [for (final i in (e.value as List)) (i as num).toInt()],
    },
    phase: InstancePhase.tryParse(j['phase']),
    weeksDone: (j['weeksDone'] as num?)?.toInt() ?? 0,
    totalWeeks: (j['totalWeeks'] as num?)?.toInt(),
    finishedAt: _dt(j['finishedAt']),
    previousInstanceId: j['previousInstanceId'] as String?,
    nextInstanceId: j['nextInstanceId'] as String?,
    nextError: j['nextError'] as String?,
    result: j['result'] is Map ? InstanceResult.fromJson((j['result'] as Map).cast()) : null,
    assignedBy: UserRef.tryParse(j['assignedBy']),
    definitionRevision: j['definitionRevision'] is num ? (j['definitionRevision'] as num).toInt() : null,
    programRevision: j['programRevision'] is num ? (j['programRevision'] as num).toInt() : null,
    stale: j['stale'] == true,
    sameProgramActive: [for (final e in (j['sameProgramActive'] as List? ?? const [])) if (e is String) e],
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'programId': programId,
    'name': name,
    'status': status.name,
    'skipPolicy': skipPolicy.name,
    'startDate': formatDate(startDate),
    'state': state.toJson(),
    if (next != null) 'next': next!.toJson(),
    if (dayOrder.isNotEmpty) 'dayOrder': dayOrder,
    if (phase != null)
      'phase': {
        'index': phase!.index,
        'key': phase!.key,
        'name': phase!.name,
        'week': phase!.week,
        'weeks': phase!.weeks,
        'count': phase!.count,
      },
    if (weeksDone != 0) 'weeksDone': weeksDone,
    'totalWeeks': ?totalWeeks,
    if (finishedAt != null) 'finishedAt': finishedAt!.toUtc().toIso8601String(),
    'previousInstanceId': ?previousInstanceId,
    'nextInstanceId': ?nextInstanceId,
    'nextError': ?nextError,
    if (result != null) 'result': result!.toJson(),
    'definitionRevision': ?definitionRevision,
    'programRevision': ?programRevision,
    if (stale) 'stale': true,
    if (sameProgramActive.isNotEmpty) 'sameProgramActive': sameProgramActive,
  };
}

/// v1.2 W1: 끝난 인스턴스 결과(contracts/v1.2/sync-targets.md 3절). 서버가 계산한다.
class InstanceResult {
  final int sessionsDone;
  final List<LiftResult> lifts;
  const InstanceResult({required this.sessionsDone, this.lifts = const []});
  factory InstanceResult.fromJson(Map<String, Object?> j) => InstanceResult(
    sessionsDone: (j['sessionsDone'] as num?)?.toInt() ?? 0,
    lifts: [
      for (final l in (j['lifts'] as List? ?? const []))
        if (l is Map) LiftResult.fromJson(l.cast()),
    ],
  );
  Map<String, Object?> toJson() => {'sessionsDone': sessionsDone, 'lifts': [for (final l in lifts) l.toJson()]};
}

/// kind: TM | WORKING | E1RM (모르는 값은 그대로 문자열로 두고 화면이 TM처럼 다룬다).
class LiftResult {
  final String key;
  final String? exerciseId;
  final String kind;
  final double? startKg;
  final double endKg;
  const LiftResult({required this.key, this.exerciseId, required this.kind, this.startKg, required this.endKg});
  factory LiftResult.fromJson(Map<String, Object?> j) => LiftResult(
    key: j['key'] as String,
    exerciseId: j['exerciseId'] as String?,
    kind: j['kind'] as String? ?? 'TM',
    startKg: _num(j['startKg']),
    endKg: _num(j['endKg']) ?? 0,
  );
  Map<String, Object?> toJson() => {
    'key': key,
    if (exerciseId != null) 'exerciseId': exerciseId,
    'kind': kind,
    if (startKg != null) 'startKg': startKg,
    'endKg': endKg,
  };
}

/// PATCH /v1/program-instances/{id}. null인 필드는 보내지 않는다.
class InstancePatch {
  final InstanceStatus? status;
  final SkipPolicy? skipPolicy;
  final Map<String, double>? adjustTm;
  final Map<String, double>? adjustWorking;
  final Map<String, double>? adjustE1rm;

  /// v1.2: 날 키 → 요일(MON..SUN). 바뀐 날만 보낸다. 비면 보내지 않는다.
  final Map<String, String> weekdays;
  const InstancePatch({
    this.status,
    this.skipPolicy,
    this.adjustTm,
    this.adjustWorking,
    this.adjustE1rm,
    this.weekdays = const {},
    this.saveWeekdaysToProgram = false,
  });

  /// instance-weekdays.md 7절: 이 진행의 요일을 원본 프로그램의 기본 요일로도 저장(내 프로그램일 때만).
  final bool saveWeekdaysToProgram;

  Map<String, Object?> toJson() => {
    if (status != null) 'status': status!.name,
    if (saveWeekdaysToProgram) 'saveWeekdaysToProgram': true,
    if (skipPolicy != null) 'skipPolicy': skipPolicy!.name,
    if (weekdays.isNotEmpty) 'weekdays': weekdays,
    if (adjustTm != null || adjustWorking != null || adjustE1rm != null)
      'adjust': {'tm': ?adjustTm, 'working': ?adjustWorking, 'e1rm': ?adjustE1rm},
  };
}

class PlannedSet {
  /// "{dayKey}.{exerciseIndex}.{setIndex}". 기록 세트(WorkoutSet.plannedSetKey)와 잇는 키.
  final String plannedSetKey;
  final int targetReps;

  /// null이면 무게 없음(NONE: 앱이 지난 기록으로 채움) 또는 맨몸.
  final double? targetWeightKg;
  final bool isAmrap;
  final bool isWarmup;

  /// v1.1: 범위 상한(없으면 null).
  final int? targetRepsMax;

  /// v1.2 3차: 시간 세트면 목표 초(targetReps 는 0). 없으면 null.
  final int? targetDurationSec;

  /// 시간 세트 DOUBLE 범위 상한(초).
  final int? targetDurationMaxSec;

  /// 총 반복 세트(PRG-20): 그날 합계 목표. 있으면 세트는 하나로 오고 사용자가 세트를 더한다.
  final TotalReps? totalReps;

  /// v1.1: 세트 휴식(초). 없으면 null(앱 기본 휴식).
  final int? restSec;

  /// v1.2: "DROP"이면 드롭 세트(없으면 null = 일반).
  final String? setType;

  /// v1.2 2차: RPE 하중이면 목표 RPE(없으면 null).
  final double? targetRpe;

  /// v1.2 4차: 1RM 기준으로 이 횟수에 너무 무거운 세트면 true(없으면 false).
  final bool tooHeavy;

  /// v1.2 4차: 그 횟수로 가능한 최대 추정 무게(kg). 없으면 null.
  final double? maxKgForReps;

  /// v1.2 4차: 목표 여유 횟수(RIR). 없으면 null.
  final int? targetRir;

  /// v1.2 기구: 중량 단계로 내리기 전 계산 무게(kg). 단계가 적용된 세트에만 있다. 없으면 null.
  final double? rawWeightKg;

  /// v1.2 기구: 단계 출처 "LOCATION_MACHINE"|"EXERCISE"|"LOCATION_DUMBBELLS"|"LOCATION_PLATES". 모르는 값도 그대로 둔다.
  final String? stepSource;

  /// v1.2 기구: 사람이 읽는 출처("장소 · 기구", "장소 덤벨"). 없으면 null.
  final String? stepLabel;

  /// v1.2 기구 4단계: 기구 비율을 곱하기 전 기준 기구 무게(kg). 없으면 null(옛 서버·기구 없음·바벨).
  final double? baseWeightKg;

  /// v1.2 원판 보정: 서버가 준 한쪽 원판 조합(stepSource LOCATION_PLATES). 없으면 null.
  final PlannedPlateLoadout? plateLoadout;

  /// v1.2 원판 보정: "PLATES_UNKNOWN" = 장소 원판이 등록되지 않아 보정하지 못함. 모르는 값은 그대로 둔다.
  final String? stepWarning;
  const PlannedSet({
    required this.plannedSetKey,
    required this.targetReps,
    this.targetWeightKg,
    required this.isAmrap,
    required this.isWarmup,
    this.targetRepsMax,
    this.targetDurationSec,
    this.targetDurationMaxSec,
    this.totalReps,
    this.restSec,
    this.setType,
    this.targetRpe,
    this.tooHeavy = false,
    this.maxKgForReps,
    this.targetRir,
    this.rawWeightKg,
    this.stepSource,
    this.stepLabel,
    this.baseWeightKg,
    this.plateLoadout,
    this.stepWarning,
  });

  bool get platesUnknown => stepWarning == 'PLATES_UNKNOWN';

  bool get isDrop => setType == 'DROP';
  bool get isTimed => targetDurationSec != null;

  factory PlannedSet.fromJson(Map<String, Object?> j) => PlannedSet(
    plannedSetKey: j['plannedSetKey'] as String,
    targetReps: j['targetReps'] as int,
    targetWeightKg: _num(j['targetWeightKg']),
    isAmrap: j['isAmrap'] as bool? ?? false,
    isWarmup: j['isWarmup'] as bool? ?? false,
    targetRepsMax: j['targetRepsMax'] as int?,
    targetDurationSec: (j['targetDurationSec'] as num?)?.toInt(),
    targetDurationMaxSec: (j['targetDurationMaxSec'] as num?)?.toInt(),
    totalReps: j['totalReps'] is Map ? TotalReps.fromJson((j['totalReps'] as Map).cast()) : null,
    restSec: j['restSec'] as int?,
    setType: j['setType'] as String?,
    targetRpe: _num(j['targetRpe']),
    tooHeavy: j['tooHeavy'] as bool? ?? false,
    maxKgForReps: _num(j['maxKgForReps']),
    targetRir: (j['targetRir'] as num?)?.toInt(),
    rawWeightKg: _num(j['rawWeightKg']),
    stepSource: j['stepSource'] as String?,
    stepLabel: j['stepLabel'] as String?,
    baseWeightKg: _num(j['baseWeightKg']),
    plateLoadout: j['plateLoadout'] is Map ? PlannedPlateLoadout.fromJson((j['plateLoadout'] as Map).cast()) : null,
    stepWarning: j['stepWarning'] as String?,
  );
  Map<String, Object?> toJson() => {
    'plannedSetKey': plannedSetKey,
    'targetReps': targetReps,
    'targetRepsMax': ?targetRepsMax,
    'targetDurationSec': ?targetDurationSec,
    'targetDurationMaxSec': ?targetDurationMaxSec,
    if (totalReps != null) 'totalReps': totalReps!.toJson(),
    'targetWeightKg': ?targetWeightKg,
    'isAmrap': isAmrap,
    'isWarmup': isWarmup,
    'restSec': ?restSec,
    'setType': ?setType,
    'targetRpe': ?targetRpe,
    if (tooHeavy) 'tooHeavy': true,
    'maxKgForReps': ?maxKgForReps,
    'targetRir': ?targetRir,
    'rawWeightKg': ?rawWeightKg,
    'stepSource': ?stepSource,
    'stepLabel': ?stepLabel,
    'baseWeightKg': ?baseWeightKg,
    if (plateLoadout != null) 'plateLoadout': plateLoadout!.toJson(),
    'stepWarning': ?stepWarning,
  };
}

/// 서버가 계산한 원판 조합(계약 plate-loadout.md 3절). [perSideKg]는 한쪽(PER_ARM 이면 한 팔) 원판, 큰 것부터.
class PlannedPlateLoadout {
  final List<double> perSideKg;

  /// "TOTAL"|"PER_SIDE"|"PER_ARM". 모르는 값도 그대로 둔다.
  final String? basis;
  final double emptyKg;
  const PlannedPlateLoadout({required this.perSideKg, this.basis, this.emptyKg = 0});
  factory PlannedPlateLoadout.fromJson(Map<String, Object?> j) => PlannedPlateLoadout(
    perSideKg: [for (final v in (j['perSideKg'] as List? ?? const [])) (v as num).toDouble()],
    basis: j['basis'] as String?,
    emptyKg: _num(j['emptyKg']) ?? 0,
  );
  Map<String, Object?> toJson() => {'perSideKg': perSideKg, 'basis': ?basis, 'emptyKg': emptyKg};
}

/// 총 반복 목표(min~max).
class TotalReps {
  final int min;
  final int? max;
  const TotalReps({required this.min, this.max});
  factory TotalReps.fromJson(Map<String, Object?> j) =>
      TotalReps(min: (j['min'] as num?)?.toInt() ?? 0, max: (j['max'] as num?)?.toInt());
  Map<String, Object?> toJson() => {'min': min, 'max': ?max};
}

/// 선택형 슬롯 정의(PRG-20).
class PlannedSlot {
  final String label;
  final List<String> muscles;
  final List<String> type;
  const PlannedSlot({required this.label, this.muscles = const [], this.type = const []});
  factory PlannedSlot.fromJson(Map<String, Object?> j) => PlannedSlot(
    label: j['label'] as String? ?? '',
    muscles: [for (final m in (j['muscles'] as List? ?? const [])) m.toString()],
    type: [for (final m in (j['type'] as List? ?? const [])) m.toString()],
  );
  Map<String, Object?> toJson() => {
    'label': label,
    'muscles': muscles,
    if (type.isNotEmpty) 'type': type,
  };
}

/// 맨몸 사다리 단계(PRG-21).
class PlannedLadder {
  final int index; // 0-based
  final int count;
  const PlannedLadder({required this.index, required this.count});
  factory PlannedLadder.fromJson(Map<String, Object?> j) =>
      PlannedLadder(index: (j['index'] as num?)?.toInt() ?? 0, count: (j['count'] as num?)?.toInt() ?? 1);
  Map<String, Object?> toJson() => {'index': index, 'count': count};
}

/// v1.2 기구 2단계: 계획이 고른 기구. source = LAST_USED(마지막으로 쓴 기구) | ONLY(하나뿐) | FIRST(순서 첫째).
class PlannedMachine {
  final String id;
  final String name;
  final String source;

  /// v1.2 기구 4단계: 기준 기구 대비 환산 비율. 없으면 null.
  final MachineRatio? ratio;
  const PlannedMachine({required this.id, required this.name, this.source = 'FIRST', this.ratio});

  static PlannedMachine? tryFromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    return PlannedMachine(
      id: raw['id'] as String,
      name: (raw['name'] as String?) ?? '',
      source: (raw['source'] as String?) ?? 'FIRST',
      ratio: MachineRatio.tryFromJson(raw['ratio']),
    );
  }

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'source': source, if (ratio != null) 'ratio': ratio!.toJson()};
}

/// v1.2 기구 2단계: 그 장소에서 그 종목에 연결된 기구 하나(앱이 오프라인으로 기구를 바꿀 때 단계 내림 계산용).
class PlannedMachineOption {
  final String id;
  final String name;
  final WeightStepProfile? weightSteps;
  final double? emptyWeightKg;
  final LoadBasis? loadBasis;

  /// v1.2 기구 4단계: 이 기구의 환산 비율(앱이 오프라인으로 기구를 바꿀 때 쓴다).
  final MachineRatio? ratio;
  const PlannedMachineOption({
    required this.id,
    required this.name,
    this.weightSteps,
    this.emptyWeightKg,
    this.loadBasis,
    this.ratio,
  });

  static PlannedMachineOption? tryFromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    return PlannedMachineOption(
      id: raw['id'] as String,
      name: (raw['name'] as String?) ?? '',
      weightSteps: WeightStepProfile.tryFromJson(raw['weightSteps']),
      emptyWeightKg: (raw['emptyWeightKg'] as num?)?.toDouble(),
      loadBasis: loadBasisFrom(raw['loadBasis']),
      ratio: MachineRatio.tryFromJson(raw['ratio']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (weightSteps != null) 'weightSteps': weightSteps!.toJson(),
    'emptyWeightKg': ?emptyWeightKg,
    if (loadBasis != null) 'loadBasis': loadBasis!.name,
    if (ratio != null) 'ratio': ratio!.toJson(),
  };

  /// 장소 캐시의 기구와 같은 모양으로(내림 계산·표시에 같이 쓴다).
  GymMachine toMachine(String exerciseId) => GymMachine(
    id: id,
    name: name,
    exerciseIds: [exerciseId],
    weightSteps: weightSteps,
    emptyWeightKg: emptyWeightKg,
    loadBasis: loadBasis,
  );
}

class PlannedExercise {
  /// lifts 키. 인스턴스 보조운동은 `acc:<accessoryId>`.
  final String key;

  /// 아직 안 고른 슬롯이면 null(서버가 생략).
  final String? exerciseId;
  final bool accessory;
  final List<PlannedSet> sets;

  /// v1.2: 슈퍼세트 묶음(같은 날 같은 값끼리). 없으면 null.
  final String? superset;

  /// v1.2 3차: 슬롯 lift(고른 뒤에도 나옴).
  final PlannedSlot? slot;

  /// v1.2 3차: 사다리 lift.
  final PlannedLadder? ladder;

  /// v1.2 기구 2단계: 현재(또는 요청) 장소에서 이 종목에 쓸 기구. 연결 기구가 없으면 null(서버가 생략).
  final PlannedMachine? machine;

  /// v1.2 기구 2단계: 그 장소에서 이 종목에 연결된 기구 전부. 없으면 빈 목록.
  final List<PlannedMachineOption> machineOptions;

  /// v1.2 기구 4단계: "FIRST_USE"면 처음 쓰는 기구(기록 적음). 모르는 값도 그대로 둔다.
  final String? machineNote;
  const PlannedExercise({
    required this.key,
    this.exerciseId,
    required this.accessory,
    required this.sets,
    this.superset,
    this.slot,
    this.ladder,
    this.machine,
    this.machineOptions = const [],
    this.machineNote,
  });

  bool get firstUseMachine => machineNote == 'FIRST_USE';

  /// 슬롯인데 아직 종목을 안 골랐다.
  bool get unchosen => exerciseId == null;

  factory PlannedExercise.fromJson(Map<String, Object?> j) => PlannedExercise(
    key: j['key'] as String,
    exerciseId: j['exerciseId'] as String?,
    accessory: j['accessory'] as bool? ?? false,
    sets: [for (final s in (j['sets'] as List? ?? const [])) PlannedSet.fromJson((s as Map).cast())],
    superset: j['superset'] as String?,
    slot: j['slot'] is Map ? PlannedSlot.fromJson((j['slot'] as Map).cast()) : null,
    ladder: j['ladder'] is Map ? PlannedLadder.fromJson((j['ladder'] as Map).cast()) : null,
    machine: PlannedMachine.tryFromJson(j['machine']),
    machineOptions: [
      for (final o in (j['machineOptions'] as List? ?? const [])) ?PlannedMachineOption.tryFromJson(o),
    ],
    machineNote: j['machineNote'] is String ? j['machineNote'] as String : null,
  );
  Map<String, Object?> toJson() => {
    'key': key,
    'exerciseId': ?exerciseId,
    if (slot != null) 'slot': slot!.toJson(),
    if (ladder != null) 'ladder': ladder!.toJson(),
    if (machine != null) 'machine': machine!.toJson(),
    if (machineOptions.isNotEmpty) 'machineOptions': [for (final o in machineOptions) o.toJson()],
    'machineNote': ?machineNote,
    'accessory': accessory,
    'superset': ?superset,
    'sets': [for (final s in sets) s.toJson()],
  };
}

class PlannedWorkout {
  final String instanceId;
  final int planSeq;
  final int dayIndex;
  final String dayKey;
  final String dayName;
  final int week;
  final int cycle;
  final DateTime? scheduledDate;

  /// 서버가 계산한 밀기(SHIFT) 회차의 예상 날짜. scheduledDate가 있으면 같은 값. 구버전 서버·날짜 고정 진행은 null.
  final DateTime? expectedDate;

  /// v1.5: 사용자가 이 회차의 날짜를 옮겼으면 true(scheduledDate가 옮긴 날짜). plan-move.md.
  final bool moved;

  /// v1.5: 옮겼고 FIXED_DATE일 때만, 옮기기 전 예정일.
  final DateTime? originalDate;

  /// 이 회차 날의 요일(MON~SUN, 진행에서 바꾼 요일 포함). 요일이 없는 날이면 null. instance-weekdays.md.
  final String? weekday;

  /// true = 첫 회차(확정). false = 모두 성공 가정 예상치(오프라인 캐시용).
  final bool confirmed;

  /// v1.1: 회차 시간 어림(분). 없으면 null.
  final int? estimatedMinutes;
  final List<PlannedExercise> exercises;

  /// v1.2 2차: phases가 있는 정의의 단계 키·이름.
  final String? phaseKey;
  final String? phaseName;
  const PlannedWorkout({
    required this.instanceId,
    required this.planSeq,
    required this.dayIndex,
    required this.dayKey,
    required this.dayName,
    required this.week,
    required this.cycle,
    this.scheduledDate,
    this.expectedDate,
    this.moved = false,
    this.originalDate,
    this.weekday,
    this.confirmed = false,
    this.estimatedMinutes,
    required this.exercises,
    this.phaseKey,
    this.phaseName,
  });

  factory PlannedWorkout.fromJson(Map<String, Object?> j) => PlannedWorkout(
    instanceId: j['instanceId'] as String? ?? '', // 미리 계산 응답은 instanceId 없음
    planSeq: j['planSeq'] as int,
    dayIndex: j['dayIndex'] as int,
    dayKey: j['dayKey'] as String,
    dayName: j['dayName'] as String,
    week: j['week'] as int,
    cycle: j['cycle'] as int,
    scheduledDate: _date(j['scheduledDate']),
    expectedDate: _date(j['expectedDate']),
    moved: j['moved'] as bool? ?? false,
    originalDate: _date(j['originalDate']),
    weekday: j['weekday'] as String?,
    confirmed: j['confirmed'] as bool? ?? false,
    estimatedMinutes: j['estimatedMinutes'] is num ? (j['estimatedMinutes'] as num).toInt() : null,
    exercises: [for (final e in (j['exercises'] as List? ?? const [])) PlannedExercise.fromJson((e as Map).cast())],
    phaseKey: j['phaseKey'] as String?,
    phaseName: j['phaseName'] as String?,
  );
  Map<String, Object?> toJson() => {
    'instanceId': instanceId,
    'planSeq': planSeq,
    'dayIndex': dayIndex,
    'dayKey': dayKey,
    'dayName': dayName,
    'week': week,
    'cycle': cycle,
    if (scheduledDate != null) 'scheduledDate': formatDate(scheduledDate!),
    if (expectedDate != null) 'expectedDate': formatDate(expectedDate!),
    if (moved) 'moved': true,
    if (originalDate != null) 'originalDate': formatDate(originalDate!),
    'weekday': ?weekday,
    'confirmed': confirmed,
    'estimatedMinutes': ?estimatedMinutes,
    'exercises': [for (final e in exercises) e.toJson()],
    'phaseKey': ?phaseKey,
    'phaseName': ?phaseName,
  };

  /// 오프라인에서 캐시를 다 썼을 때: 같은 무게·횟수로 planSeq만 바꾼 사본.
  PlannedWorkout withPlanSeq(int seq) => PlannedWorkout(
    instanceId: instanceId,
    planSeq: seq,
    dayIndex: dayIndex,
    dayKey: dayKey,
    dayName: dayName,
    week: week,
    cycle: cycle,
    scheduledDate: scheduledDate,
    moved: moved,
    originalDate: originalDate,
    weekday: weekday,
    confirmed: false,
    estimatedMinutes: estimatedMinutes,
    exercises: exercises,
    phaseKey: phaseKey,
    phaseName: phaseName,
  );
}

/// 인스턴스 보조운동(PRG-8).
class Accessory {
  final String id;
  final String dayKey;
  final String exerciseId;
  final int position;
  final int sets;
  final int reps;
  final double? weightKg;
  const Accessory({
    required this.id,
    required this.dayKey,
    required this.exerciseId,
    required this.position,
    required this.sets,
    required this.reps,
    this.weightKg,
  });

  factory Accessory.fromJson(Map<String, Object?> j) => Accessory(
    id: j['id'] as String,
    dayKey: j['dayKey'] as String,
    exerciseId: j['exerciseId'] as String,
    position: j['position'] as int,
    sets: j['sets'] as int,
    reps: j['reps'] as int,
    weightKg: _num(j['weightKg']),
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'dayKey': dayKey,
    'exerciseId': exerciseId,
    'position': position,
    'sets': sets,
    'reps': reps,
    'weightKg': ?weightKg,
  };
}

/// 1RM 기록 방식: TESTED(실측) | CALCULATED(무게×횟수를 설정 추정식으로 환산).
enum OneRmMethod { TESTED, CALCULATED }

class OneRmMeasurement {
  final String id;
  final String? exerciseId;
  final double weightKg;
  final DateTime measuredAt;
  final String? note;

  /// v1.0: 방식. 서버가 모르는 값을 주면 TESTED로 본다.
  final OneRmMethod method;

  /// 환산일 때 근거(횟수 1~10, 무게).
  final int? reps;
  final double? sourceWeightKg;

  /// 종목–기구 연동 3단계: 측정에 붙인 기구(선택). 이름은 스냅샷이라 삭제된 기구도 보인다.
  final String? machineId;
  final String? machineName;
  const OneRmMeasurement({
    required this.id,
    this.exerciseId,
    required this.weightKg,
    required this.measuredAt,
    this.note,
    this.method = OneRmMethod.TESTED,
    this.reps,
    this.sourceWeightKg,
    this.machineId,
    this.machineName,
  });

  bool get calculated => method == OneRmMethod.CALCULATED;

  factory OneRmMeasurement.fromJson(Map<String, Object?> j) => OneRmMeasurement(
    id: j['id'] as String,
    exerciseId: j['exerciseId'] as String?,
    weightKg: _num(j['weightKg'])!,
    measuredAt: _dt(j['measuredAt'])!,
    note: j['note'] as String?,
    method: OneRmMethod.values.where((e) => e.name == j['method']).firstOrNull ?? OneRmMethod.TESTED,
    reps: (j['reps'] as num?)?.toInt(),
    sourceWeightKg: _num(j['sourceWeightKg']),
    machineId: j['machineId'] is String ? j['machineId'] as String : null,
    machineName: j['machineName'] is String ? j['machineName'] as String : null,
  );

  /// REST용: exerciseId는 readOnly라 보내지 않는다.
  Map<String, Object?> toJson() => {
    'id': id,
    'weightKg': weightKg,
    'measuredAt': measuredAt.toUtc().toIso8601String(),
    'note': ?note,
    'method': method.name,
    'reps': ?reps,
    'sourceWeightKg': ?sourceWeightKg,
    'machineId': ?machineId,
    'machineName': ?machineName,
  };

  /// 동기화 payload(body-strength.md §2): exerciseId를 포함한다. id는 Change.id가 따로 가진다.
  Map<String, Object?> toSyncPayload({required String exerciseId}) => {
    'exerciseId': exerciseId,
    'weightKg': weightKg,
    'measuredAt': measuredAt.toUtc().toIso8601String(),
    'method': method.name,
    'reps': ?reps,
    'sourceWeightKg': ?sourceWeightKg,
    'note': ?note,
    // 서버 보존 규칙(키 없음=유지, null=지움) 때문에 기구는 null 이어도 키를 항상 보낸다.
    'machineId': machineId,
    'machineName': machineName,
  };
}

class RecordPoint {
  final double weightKg;
  final int reps;
  final double? e1rmKg;
  final String sessionId;
  final String setId;
  final DateTime achievedAt;

  /// 3단계: 그 세트의 기구(없으면 기구 미지정). 옛 서버는 주지 않는다.
  final String? machineId;
  final String? machineName;
  const RecordPoint({
    required this.weightKg,
    required this.reps,
    this.e1rmKg,
    required this.sessionId,
    required this.setId,
    required this.achievedAt,
    this.machineId,
    this.machineName,
  });

  factory RecordPoint.fromJson(Map<String, Object?> j) => RecordPoint(
    weightKg: _num(j['weightKg'])!,
    reps: j['reps'] as int,
    e1rmKg: _num(j['e1rmKg']),
    sessionId: j['sessionId'] as String,
    setId: j['setId'] as String,
    achievedAt: _dt(j['achievedAt'])!,
    machineId: j['machineId'] is String ? j['machineId'] as String : null,
    machineName: j['machineName'] is String ? j['machineName'] as String : null,
  );
}

/// 종목 기록에 나온 기구 묶음 한 개(3단계 `machines[]`). [machineId] null = '기구 미지정'.
class RecordMachine {
  final String? machineId;
  final String machineName;
  final String? locationName;
  final double? bestWeightKg;

  /// 최고 무게를 든 횟수. 서버가 최고 무게를 점(객체)으로 주면 채워진다.
  final int? bestWeightReps;
  final double? bestE1rmKg;
  final DateTime? lastAt;
  final int sessionCount;
  const RecordMachine({
    this.machineId,
    required this.machineName,
    this.locationName,
    this.bestWeightKg,
    this.bestWeightReps,
    this.bestE1rmKg,
    this.lastAt,
    this.sessionCount = 0,
  });

  /// 묶음 키: 기구 id, 미지정은 'none'(서버 쿼리 값과 같다).
  String get key => machineId ?? noMachineKey;

  /// 최고값은 숫자 또는 {weightKg, reps, e1rmKg} 점 둘 다 받는다.
  static (double?, int?) _best(Object? v, {bool e1rm = false}) {
    if (v is num) return (v.toDouble(), null);
    if (v is Map) {
      final w = e1rm ? (v['e1rmKg'] ?? v['weightKg']) : v['weightKg'];
      return (w is num ? w.toDouble() : null, v['reps'] is num ? (v['reps'] as num).toInt() : null);
    }
    return (null, null);
  }

  factory RecordMachine.fromJson(Map<String, Object?> j) {
    final bw = _best(j['bestWeight']);
    final be = _best(j['bestE1rm'], e1rm: true);
    final id = j['machineId'];
    final name = j['machineName'];
    return RecordMachine(
      machineId: id is String && id.isNotEmpty ? id : null,
      machineName: name is String ? name : '',
      locationName: j['locationName'] is String ? j['locationName'] as String : null,
      bestWeightKg: bw.$1,
      bestWeightReps: bw.$2,
      bestE1rmKg: be.$1,
      lastAt: j['lastAt'] is String ? DateTime.tryParse(j['lastAt'] as String)?.toUtc() : null,
      sessionCount: j['sessionCount'] is num ? (j['sessionCount'] as num).toInt() : 0,
    );
  }
}

/// records·progress 의 machineId 쿼리 값: 기구 미지정 묶음.
const noMachineKey = 'none';

class ExerciseRecords {
  final String exerciseId;
  final String formula;
  final RecordPoint? bestWeight;
  final RecordPoint? bestE1rm;
  final OneRmMeasurement? latestMeasured;

  /// 횟수(1~10)별 최고 무게.
  final List<({int reps, RecordPoint point})> byReps;

  /// v1.0(body-strength.md §3): 서버가 정한 현재 1RM과 출처. 본인 기록이 없고 다른 종목에서 유추한 값이면
  /// source=INFERRED, [inferredFrom]·[inferenceRatio]가 같이 온다. 서버가 주지 않으면 모두 null.
  final double? oneRmKg;
  final OneRmSource? oneRmSource;
  final String? inferredFrom;
  final double? inferenceRatio;

  /// v1.2 3단계: 현재 1RM의 나이·신뢰도·오래됨 경고(currentOneRm 안).
  final OneRmFreshness freshness;

  /// v1.2 3단계: true면 최고 무게가 '가장 낮은 보조 무게'(ASSISTED 종목).
  final bool lowerIsBetter;
  /// 3단계: 이 종목 기록에 나온 기구 묶음(최근 순). 옛 서버·기구 없는 종목은 빈 목록.
  final List<RecordMachine> machines;
  const ExerciseRecords({
    required this.exerciseId,
    required this.formula,
    this.bestWeight,
    this.bestE1rm,
    this.latestMeasured,
    this.byReps = const [],
    this.oneRmKg,
    this.oneRmSource,
    this.inferredFrom,
    this.inferenceRatio,
    this.freshness = OneRmFreshness.none,
    this.lowerIsBetter = false,
    this.machines = const [],
  });

  factory ExerciseRecords.fromJson(Map<String, Object?> j) {
    // 서버는 현재 1RM을 currentOneRm {oneRmKg, source, inferredFrom?, inferenceRatio?} 로 준다.
    final c = j['currentOneRm'] is Map ? (j['currentOneRm'] as Map).cast<String, Object?>() : null;
    return ExerciseRecords._fromJson(j, c);
  }

  factory ExerciseRecords._fromJson(Map<String, Object?> j, Map<String, Object?>? c) => ExerciseRecords(
    exerciseId: j['exerciseId'] as String,
    formula: j['formula'] as String,
    bestWeight: j['bestWeight'] == null ? null : RecordPoint.fromJson((j['bestWeight'] as Map).cast()),
    bestE1rm: j['bestE1rm'] == null ? null : RecordPoint.fromJson((j['bestE1rm'] as Map).cast()),
    latestMeasured: j['latestMeasured'] == null ? null : OneRmMeasurement.fromJson((j['latestMeasured'] as Map).cast()),
    byReps: [
      for (final r in (j['byReps'] as List? ?? const []))
        (reps: (r as Map)['reps'] as int, point: RecordPoint.fromJson((r['point'] as Map).cast())),
    ],
    oneRmKg: _num(c?['oneRmKg'] ?? j['oneRmKg']),
    oneRmSource: OneRmSource.values.where((e) => e.name == (c?['source'] ?? j['oneRmSource'])).firstOrNull,
    inferredFrom: (c?['inferredFrom'] ?? j['inferredFrom']) is String ? (c?['inferredFrom'] ?? j['inferredFrom']) as String : null,
    inferenceRatio: (c?['inferenceRatio'] ?? j['inferenceRatio']) is num ? ((c?['inferenceRatio'] ?? j['inferenceRatio']) as num).toDouble() : null,
    freshness: OneRmFreshness.fromJson(c ?? j),
    lowerIsBetter: j['lowerIsBetter'] == true,
    machines: [
      for (final m in (j['machines'] is List ? j['machines'] as List : const []))
        if (m is Map) RecordMachine.fromJson(m.cast()),
    ],
  );
}

/// GET /v1/program-instances/tm-suggestions 한 줄(body-strength.md §4).
class TmSuggestion {
  final String instanceId;
  final String programName;
  final String liftKey;
  final double currentTmKg;
  final double suggestedTmKg;
  final double? tmPercent;
  const TmSuggestion({
    required this.instanceId,
    required this.programName,
    required this.liftKey,
    required this.currentTmKg,
    required this.suggestedTmKg,
    this.tmPercent,
  });

  factory TmSuggestion.fromJson(Map<String, Object?> j) => TmSuggestion(
    instanceId: j['instanceId'] as String,
    programName: j['programName'] as String? ?? '',
    liftKey: j['liftKey'] as String,
    currentTmKg: _num(j['currentTmKg'])!,
    suggestedTmKg: _num(j['suggestedTmKg'])!,
    tmPercent: _num(j['tmPercent']),
  );
}

class TmSuggestions {
  final double? oneRmKg;
  final List<TmSuggestion> suggestions;
  const TmSuggestions({this.oneRmKg, this.suggestions = const []});

  factory TmSuggestions.fromJson(Map<String, Object?> j) => TmSuggestions(
    oneRmKg: _num(j['oneRmKg']),
    suggestions: [
      for (final e in (j['suggestions'] as List? ?? const [])) TmSuggestion.fromJson((e as Map).cast()),
    ],
  );
}
