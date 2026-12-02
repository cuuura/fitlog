// contracts/v1.1/analysis.md DTO(집계 §1, 장소 §3, 보조운동 추천 §4). 서버 계산 결과를 그대로 읽는다.

import 'dto.dart' show WeightStepProfile;

double _num0(Object? v) => v == null ? 0 : (v as num).toDouble();

// ---------- 집계 (STA-5, STA-7, LOG-6) ----------

/// 한 주의 근육 하나: 세트 수(보조근 0.5 포함)와 볼륨(주동근만).
class MuscleVolume {
  final String muscle;
  final double sets;
  final double volumeKg;
  const MuscleVolume({required this.muscle, required this.sets, required this.volumeKg});

  factory MuscleVolume.fromJson(Map<String, Object?> j) =>
      MuscleVolume(muscle: j['muscle'] as String, sets: _num0(j['sets']), volumeKg: _num0(j['volumeKg']));
}

class WeekVolume {
  /// 월요일 yyyy-MM-dd.
  final String weekStart;
  final List<MuscleVolume> muscles;
  final double totalSets;
  final double totalVolumeKg;

  /// 그 주 운동(세션) 횟수. 서버가 안 주면 0.
  final int sessions;
  const WeekVolume({
    required this.weekStart,
    this.muscles = const [],
    this.totalSets = 0,
    this.totalVolumeKg = 0,
    this.sessions = 0,
  });

  factory WeekVolume.fromJson(Map<String, Object?> j) => WeekVolume(
    weekStart: j['weekStart'] as String,
    muscles: [for (final m in (j['muscles'] as List? ?? const [])) MuscleVolume.fromJson((m as Map).cast())],
    totalSets: _num0(j['totalSets']),
    totalVolumeKg: _num0(j['totalVolumeKg']),
    sessions: _num0(j['sessions']).round(),
  );

  double setsOf(String muscle) => muscles.where((m) => m.muscle == muscle).firstOrNull?.sets ?? 0;
}

/// GET /v1/stats/weekly-volume. 오래된 주가 먼저, 최신 주가 마지막.
class WeeklyVolume {
  final List<WeekVolume> weeks;
  const WeeklyVolume(this.weeks);

  factory WeeklyVolume.fromJson(Map<String, Object?> j) =>
      WeeklyVolume([for (final w in (j['weeks'] as List? ?? const [])) WeekVolume.fromJson((w as Map).cast())]);

  WeekVolume? get latest => weeks.lastOrNull;
}

class OneRmChange {
  final String exerciseId;
  final String nameKo;
  final double fromKg;
  final double toKg;
  const OneRmChange({required this.exerciseId, required this.nameKo, required this.fromKg, required this.toKg});

  factory OneRmChange.fromJson(Map<String, Object?> j) => OneRmChange(
    exerciseId: j['exerciseId'] as String,
    nameKo: j['nameKo'] as String? ?? '',
    fromKg: _num0(j['fromKg']),
    toKg: _num0(j['toKg']),
  );

  double get deltaKg => toKg - fromKg;
}

class BodyweightChange {
  final double fromKg;
  final double toKg;
  const BodyweightChange({required this.fromKg, required this.toKg});

  factory BodyweightChange.fromJson(Map<String, Object?> j) =>
      BodyweightChange(fromKg: _num0(j['fromKg']), toKg: _num0(j['toKg']));
}

class PreviousSummary {
  final int sessions;
  final double volumeKg;
  final int? caloriesKcal;
  const PreviousSummary({this.sessions = 0, this.volumeKg = 0, this.caloriesKcal});

  factory PreviousSummary.fromJson(Map<String, Object?> j) => PreviousSummary(
    sessions: (j['sessions'] as num?)?.toInt() ?? 0,
    volumeKg: _num0(j['volumeKg']),
    caloriesKcal: (j['caloriesKcal'] as num?)?.toInt(),
  );
}

// ignore: constant_identifier_names
enum SummaryPeriod { WEEK, MONTH }

/// GET /v1/stats/summary
class PeriodSummary {
  final String from;
  final String to;
  final int sessions;
  final int totalSets;
  final double volumeKg;
  final int durationMin;
  final int? caloriesKcal;
  final int prCount;
  final List<OneRmChange> oneRmChanges;
  final BodyweightChange? bodyweight;
  final PreviousSummary? previous;
  const PeriodSummary({
    required this.from,
    required this.to,
    this.sessions = 0,
    this.totalSets = 0,
    this.volumeKg = 0,
    this.durationMin = 0,
    this.caloriesKcal,
    this.prCount = 0,
    this.oneRmChanges = const [],
    this.bodyweight,
    this.previous,
  });

  factory PeriodSummary.fromJson(Map<String, Object?> j) => PeriodSummary(
    from: j['from'] as String,
    to: j['to'] as String,
    sessions: (j['sessions'] as num?)?.toInt() ?? 0,
    totalSets: (j['totalSets'] as num?)?.toInt() ?? 0,
    volumeKg: _num0(j['volumeKg']),
    durationMin: (j['durationMin'] as num?)?.toInt() ?? 0,
    caloriesKcal: (j['caloriesKcal'] as num?)?.toInt(),
    prCount: (j['prCount'] as num?)?.toInt() ?? 0,
    oneRmChanges: [for (final c in (j['oneRmChanges'] as List? ?? const [])) OneRmChange.fromJson((c as Map).cast())],
    bodyweight: j['bodyweight'] == null ? null : BodyweightChange.fromJson((j['bodyweight'] as Map).cast()),
    previous: j['previous'] == null ? null : PreviousSummary.fromJson((j['previous'] as Map).cast()),
  );
}

// ---------- 장소·기구 (EXR-3, EXR-4, PRG-10) ----------

/// 장소 equipment 코드(계약 §3).
const equipmentCodes = [
  'BARBELL',
  'RACK',
  'BENCH',
  'DUMBBELL',
  'CABLE',
  'MACHINE',
  'SMITH',
  'PULLUP_BAR',
  'DIP_BAR',
  'KETTLEBELL',
  'BAND',
  'CARDIO',
];

/// 원판 한 종류: kg 무게와 쌍 수(한 쌍 = 양쪽 한 장씩).
class PlateStock {
  final double kg;
  final int pairs;
  const PlateStock({required this.kg, required this.pairs});

  factory PlateStock.fromJson(Map<String, Object?> j) =>
      PlateStock(kg: _num0(j['kg']), pairs: (j['pairs'] as num?)?.toInt() ?? 0);
  Map<String, Object?> toJson() => {'kg': kg, 'pairs': pairs};

  @override
  bool operator ==(Object other) => other is PlateStock && other.kg == kg && other.pairs == pairs;
  @override
  int get hashCode => Object.hash(kg, pairs);
}

/// 기구 종류(계약 gym-equipment.md 2절). 모르는 값은 OTHER.
// ignore: constant_identifier_names
enum MachineKind { PIN, PLATE_LOADED, CABLE, SMITH, OTHER }

MachineKind machineKindFrom(Object? raw) => MachineKind.values.where((k) => k.name == raw).firstOrNull ?? MachineKind.OTHER;

/// 무게 표기 방식: 합계 / 한쪽 원판만 / 스택 숫자 그대로. 모르는 값·없음은 null(모름).
// ignore: constant_identifier_names
enum LoadBasis { TOTAL, PER_SIDE, STACK }

LoadBasis? loadBasisFrom(Object? raw) => LoadBasis.values.where((k) => k.name == raw).firstOrNull;

double? _numOrNull(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

const maxMachinesPerLocation = 60;
const maxMachineExercises = 20;

/// v1.2 기구 4단계: 기준 기구 대비 환산 비율과 그 출처.
class MachineRatio {
  /// 기준 기구 무게 × [value] = 이 기구 무게.
  final double value;

  /// MANUAL | BASE | AUTO | UNKNOWN | NONE(모르는 값도 그대로 둔다).
  final String source;
  final int? basisSessions;

  /// 기준이 되는 기구(없으면 null).
  final ({String id, String name})? baseMachine;
  const MachineRatio({required this.value, this.source = 'UNKNOWN', this.basisSessions, this.baseMachine});

  bool get isManual => source == 'MANUAL';
  bool get isBase => source == 'BASE';
  bool get isAuto => source == 'AUTO';
  bool get isUnknown => source == 'UNKNOWN';
  bool get isNone => source == 'NONE';

  /// 기구 칩 옆에 "기준 대비 85%"를 보여 줄 비율인가(BASE·NONE 은 숨긴다).
  bool get showsOnCard => !isBase && !isNone;

  /// 퍼센트 정수(0.85 → 85).
  int get percent => (value * 100).round();

  static MachineRatio? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final v = raw['value'];
    final value = v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
    if (value == null || value <= 0) return null;
    final bm = raw['baseMachine'];
    return MachineRatio(
      value: value,
      source: raw['source'] is String ? raw['source'] as String : 'UNKNOWN',
      basisSessions: (raw['basisSessions'] as num?)?.toInt(),
      baseMachine: bm is Map && bm['id'] is String ? (id: bm['id'] as String, name: (bm['name'] as String?) ?? '') : null,
    );
  }

  Map<String, Object?> toJson() => {
    'value': value,
    'source': source,
    'basisSessions': ?basisSessions,
    if (baseMachine != null) 'baseMachine': {'id': baseMachine!.id, 'name': baseMachine!.name},
  };

  @override
  bool operator ==(Object other) =>
      other is MachineRatio &&
      other.value == value &&
      other.source == source &&
      other.basisSessions == basisSessions &&
      other.baseMachine == baseMachine;
  @override
  int get hashCode => Object.hash(value, source, basisSessions, baseMachine);
}

/// 장소의 보유 기구 하나.
class GymMachine {
  final String id;
  final String name;
  final MachineKind kind;
  final List<String> exerciseIds;
  final WeightStepProfile? weightSteps;
  final String? note;

  /// 빈 무게(kg, 썰매·스미스 바). 없으면 null.
  final double? emptyWeightKg;

  /// 무게 표기 방식. null = 모름.
  final LoadBasis? loadBasis;

  /// v1.2 기구 4단계: 사용자가 정한 기준 대비 비율(0.30~3.00). null = 자동.
  final double? ratioOverride;

  /// v1.2 기구 4단계: 서버가 계산한 연결 종목별 비율(exerciseId → 비율). 읽기 전용.
  final Map<String, MachineRatio> ratios;

  /// 서버가 채우는 값(보낼 때는 쓰지 않는다).
  final int? position;
  final String? locationId;
  final String? updatedAt;
  const GymMachine({
    required this.id,
    required this.name,
    this.kind = MachineKind.OTHER,
    this.exerciseIds = const [],
    this.weightSteps,
    this.note,
    this.emptyWeightKg,
    this.loadBasis,
    this.ratioOverride,
    this.ratios = const {},
    this.position,
    this.locationId,
    this.updatedAt,
  });

  factory GymMachine.fromJson(Map<String, Object?> j) => GymMachine(
    id: (j['id'] as String?) ?? '',
    name: (j['name'] as String?) ?? '',
    kind: machineKindFrom(j['kind']),
    exerciseIds: [for (final e in (j['exerciseIds'] as List? ?? const [])) e.toString()],
    weightSteps: WeightStepProfile.tryFromJson(j['weightSteps']),
    note: j['note'] as String?,
    emptyWeightKg: _numOrNull(j['emptyWeightKg']),
    loadBasis: loadBasisFrom(j['loadBasis']),
    ratioOverride: _numOrNull(j['ratioOverride']),
    ratios: _ratiosFrom(j['ratios']),
    position: (j['position'] as num?)?.toInt(),
    locationId: j['locationId'] as String?,
    updatedAt: j['updatedAt']?.toString(),
  );

  /// 기구 단위 POST 본문이자 기기 캐시 모양. 서버가 채우는 position·updatedAt은 뺀다.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'exerciseIds': exerciseIds,
    if (weightSteps != null) 'weightSteps': weightSteps!.toJson(),
    if (note != null && note!.isNotEmpty) 'note': note,
    'emptyWeightKg': ?emptyWeightKg,
    if (loadBasis != null) 'loadBasis': loadBasis!.name,
    'ratioOverride': ?ratioOverride,
  };

  /// 기기 캐시 모양: 본문 + 서버가 계산한 비율(오프라인 기구 변경·표시용).
  Map<String, Object?> toCacheJson() => {
    ...toJson(),
    if (ratios.isNotEmpty)
      'ratios': [
        for (final e in ratios.entries) {'exerciseId': e.key, ...e.value.toJson()},
      ],
  };

  /// 종목 [exerciseId]의 비율(없으면 null).
  MachineRatio? ratioFor(String exerciseId) => ratios[exerciseId];

  GymMachine copyWith({
    String? name,
    MachineKind? kind,
    List<String>? exerciseIds,
    int? position,
    double? Function()? ratioOverride,
  }) => GymMachine(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    exerciseIds: exerciseIds ?? this.exerciseIds,
    weightSteps: weightSteps,
    note: note,
    emptyWeightKg: emptyWeightKg,
    loadBasis: loadBasis,
    ratioOverride: ratioOverride != null ? ratioOverride() : this.ratioOverride,
    ratios: ratios,
    position: position ?? this.position,
    locationId: locationId,
    updatedAt: updatedAt,
  );

  /// PATCH 본문: [before]와 달라진 필드만. 종목 연결은 통째 목록 대신 addExerciseIds/removeExerciseIds.
  /// 지운 값(단계·빈 무게·표기·메모)은 명시적 null.
  static Map<String, Object?> patchBody(GymMachine before, GymMachine after) {
    String? n(String? s) => (s == null || s.isEmpty) ? null : s;
    final add = [
      for (final e in after.exerciseIds)
        if (!before.exerciseIds.contains(e)) e,
    ];
    final remove = [
      for (final e in before.exerciseIds)
        if (!after.exerciseIds.contains(e)) e,
    ];
    return {
      if (before.name != after.name) 'name': after.name,
      if (before.kind != after.kind) 'kind': after.kind.name,
      if (before.weightSteps != after.weightSteps) 'weightSteps': after.weightSteps?.toJson(),
      if (before.emptyWeightKg != after.emptyWeightKg) 'emptyWeightKg': after.emptyWeightKg,
      if (before.loadBasis != after.loadBasis) 'loadBasis': after.loadBasis?.name,
      if (n(before.note) != n(after.note)) 'note': n(after.note),
      if (before.ratioOverride != after.ratioOverride) 'ratioOverride': after.ratioOverride,
      if (add.isNotEmpty) 'addExerciseIds': add,
      if (remove.isNotEmpty) 'removeExerciseIds': remove,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is GymMachine &&
      other.id == id &&
      other.emptyWeightKg == emptyWeightKg &&
      other.loadBasis == loadBasis &&
      other.ratioOverride == ratioOverride &&
      other.name == name &&
      other.kind == kind &&
      other.note == note &&
      other.weightSteps == weightSteps &&
      other.exerciseIds.length == exerciseIds.length &&
      [for (var i = 0; i < exerciseIds.length; i++) exerciseIds[i] == other.exerciseIds[i]].every((e) => e);
  @override
  int get hashCode => Object.hash(id, name, kind, note, weightSteps, emptyWeightKg, loadBasis, ratioOverride, Object.hashAll(exerciseIds));
}

class GymLocation {
  final String id;
  final String name;
  final bool isDefault;
  final double barKg;
  final List<PlateStock> plates;
  final List<double> dumbbells;
  final List<String> equipment;

  /// v1.2 장소 정보(모두 선택). 지도 연동 전에는 address만 쓴다.
  final String? address;
  final double? lat;
  final double? lng;
  final String? placeProvider;
  final String? placeId;

  /// 보유 기구(없으면 빈 목록).
  final List<GymMachine> machines;
  const GymLocation({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.barKg = 20,
    this.plates = const [],
    this.dumbbells = const [],
    this.equipment = const [],
    this.address,
    this.lat,
    this.lng,
    this.placeProvider,
    this.placeId,
    this.machines = const [],
  });

  factory GymLocation.fromJson(Map<String, Object?> j) => GymLocation(
    id: j['id'] as String,
    name: j['name'] as String,
    isDefault: j['isDefault'] as bool? ?? false,
    barKg: j['barKg'] == null ? 20 : _num0(j['barKg']),
    plates: [for (final p in (j['plates'] as List? ?? const [])) PlateStock.fromJson((p as Map).cast())],
    dumbbells: [for (final d in (j['dumbbells'] as List? ?? const [])) (d as num).toDouble()],
    equipment: [for (final e in (j['equipment'] as List? ?? const [])) e as String],
    address: j['address'] as String?,
    lat: (j['lat'] as num?)?.toDouble(),
    lng: (j['lng'] as num?)?.toDouble(),
    placeProvider: j['placeProvider'] as String?,
    placeId: j['placeId'] as String?,
    machines: [
      for (final m in (j['machines'] as List? ?? const []))
        if (m is Map) GymMachine.fromJson(m.cast()),
    ],
  );

  bool get hasPlace => address != null || lat != null || lng != null || placeProvider != null || placeId != null;

  /// 기기 캐시용: 모든 필드.
  Map<String, Object?> toJson() => {
    ...toRequestJson(sendMachines: true, sendPlace: true),
    'machines': [for (final m in machines) m.toCacheJson()],
  };

  /// 장소 PUT·POST 본문. 기구·장소 정보는 사용자가 건드렸을 때만 보낸다(안 보내면 서버가 그대로 둔다).
  /// [place]를 주면 그 내용으로 place를 보낸다(빈 맵이면 지우기). 없고 [sendPlace]면 현재 값으로 보낸다.
  Map<String, Object?> toRequestJson({bool sendMachines = false, bool sendPlace = false, Map<String, Object?>? place}) => {
    'id': id,
    'name': name,
    'isDefault': isDefault,
    'barKg': barKg,
    'plates': [for (final p in plates) p.toJson()],
    'dumbbells': dumbbells,
    'equipment': equipment,
    if (sendMachines) 'machines': [for (final m in machines) m.toJson()],
    if (place != null)
      'place': place
    else if (sendPlace)
      'place': placeJson(),
  };

  /// 서버 place 객체 모양.
  Map<String, Object?> placeJson() => {
    'address': ?address,
    'lat': ?lat,
    'lng': ?lng,
    'provider': ?placeProvider,
    'placeId': ?placeId,
  };

  GymLocation copyWith({
    String? name,
    bool? isDefault,
    double? barKg,
    List<PlateStock>? plates,
    List<double>? dumbbells,
    List<String>? equipment,
    String? Function()? address,
    List<GymMachine>? machines,
  }) => GymLocation(
    id: id,
    name: name ?? this.name,
    isDefault: isDefault ?? this.isDefault,
    barKg: barKg ?? this.barKg,
    plates: plates ?? this.plates,
    dumbbells: dumbbells ?? this.dumbbells,
    equipment: equipment ?? this.equipment,
    address: address != null ? address() : this.address,
    lat: lat,
    lng: lng,
    placeProvider: placeProvider,
    placeId: placeId,
    machines: machines ?? this.machines,
  );
}

/// 사용자당 최대 장소 수(계약 §3).
const maxLocations = 10;

// ---------- 이 장소에서 가능(규칙 A, v1.2 묶음 2 1-3) ----------

/// 종목이 그 장소에서 가능한 근거: 연결된 기구가 있음(MACHINE) / 종목 장비가 모두 장소에 있음(EQUIPMENT).
/// 서버가 안 주거나 모르는 값이면 null(모름).
// ignore: constant_identifier_names
enum AtLocation { MACHINE, EQUIPMENT }

AtLocation? atLocationFrom(Object? v) => switch (v) {
  'MACHINE' => AtLocation.MACHINE,
  'EQUIPMENT' => AtLocation.EQUIPMENT,
  _ => null,
};

List<String> machineNamesFrom(Object? v) =>
    v is List ? [for (final e in v) if (e is String) e] : const <String>[];

// ---------- 보조운동 추천 (PRG-9) ----------

class AccessoryRecommendation {
  final String exerciseId;
  final String nameKo;
  final String muscle;
  final String reason;
  final double deficitSets;
  final String? relatedLift;

  /// v1.2 묶음 2: 이 장소에서 가능한 근거(없으면 모름)와 연결된 기구 이름(최대 3).
  final AtLocation? atLocation;
  final List<String> machineNames;
  const AccessoryRecommendation({
    required this.exerciseId,
    required this.nameKo,
    required this.muscle,
    required this.reason,
    this.deficitSets = 0,
    this.relatedLift,
    this.atLocation,
    this.machineNames = const [],
  });

  factory AccessoryRecommendation.fromJson(Map<String, Object?> j) => AccessoryRecommendation(
    exerciseId: j['exerciseId'] as String,
    nameKo: j['nameKo'] as String? ?? '',
    muscle: j['muscle'] as String? ?? '',
    reason: j['reason'] as String? ?? '',
    deficitSets: _num0(j['deficitSets']),
    relatedLift: j['relatedLift'] as String?,
    atLocation: atLocationFrom(j['atLocation']),
    machineNames: machineNamesFrom(j['machineNames']),
  );
}


// ---------- 피로도·디로드 (FTG-1~3, §2) ----------

class FatigueReason {
  final String code;
  final String text;
  const FatigueReason({required this.code, required this.text});
  factory FatigueReason.fromJson(Map<String, Object?> j) =>
      FatigueReason(code: j['code'] as String? ?? '', text: j['text'] as String? ?? '');
}

/// GET /v1/program-instances/{id}/fatigue. 없는 키는 null·기본값으로 읽는다.
class FatigueResult {
  final int score;
  final String? level;
  final bool recommendDeload;
  final double deloadPercent;
  final List<FatigueReason> reasons;
  final bool suppressed;
  const FatigueResult({
    this.score = 0,
    this.level,
    this.recommendDeload = false,
    this.deloadPercent = 0.1,
    this.reasons = const [],
    this.suppressed = false,
  });

  factory FatigueResult.fromJson(Map<String, Object?> j) => FatigueResult(
    score: (j['score'] as num?)?.toInt() ?? 0,
    level: j['level'] as String?,
    recommendDeload: j['recommendDeload'] as bool? ?? false,
    deloadPercent: (j['deloadPercent'] as num?)?.toDouble() ?? 0.1,
    reasons: [for (final r in (j['reasons'] as List? ?? const [])) FatigueReason.fromJson((r as Map).cast())],
    suppressed: j['suppressed'] as bool? ?? false,
  );

  /// 배너를 보일지: 추천이고 최근 결정으로 억제되지 않았을 때만.
  bool get showBanner => recommendDeload && !suppressed;
}

Map<String, MachineRatio> _ratiosFrom(Object? raw) {
  if (raw is! List) return const {};
  return {
    for (final e in raw)
      if (e is Map && e['exerciseId'] is String) e['exerciseId'] as String: ?MachineRatio.tryFromJson(e),
  };
}
