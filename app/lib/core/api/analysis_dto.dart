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

  /// 쌍 수. null = 충분히 있음(장 수 모름): 원판 조합 계산이 이 원판을 제한 없이 쓴다(계약 gym-registration-fixes 3-2).
  final int? pairs;
  const PlateStock({required this.kg, this.pairs});

  factory PlateStock.fromJson(Map<String, Object?> j) =>
      PlateStock(kg: _num0(j['kg']), pairs: (j['pairs'] as num?)?.toInt());
  Map<String, Object?> toJson() => {'kg': kg, 'pairs': ?pairs};

  @override
  bool operator ==(Object other) => other is PlateStock && other.kg == kg && other.pairs == pairs;
  @override
  int get hashCode => Object.hash(kg, pairs);
}

/// 덤벨·원판 목록이 장소의 전부인지(계약 gym-registration-fixes 1절). 서버가 안 주거나 모르는 값이면 null(= 예전 응답, 전부로 본다).
// ignore: constant_identifier_names
enum ListStatus { COMPLETE, PARTIAL, UNKNOWN }

ListStatus? listStatusFrom(Object? raw) => ListStatus.values.where((k) => k.name == raw).firstOrNull;

/// 장소 점검 항목(계약 5절). [code]가 모르는 값이어도 [message]만 보여 준다.
class ReviewItem {
  final String code;
  final String message;
  final String? machineId;
  final List<({String exerciseId, String name})> suggestions;
  final int? count;
  const ReviewItem({required this.code, this.message = '', this.machineId, this.suggestions = const [], this.count});

  factory ReviewItem.fromJson(Map<String, Object?> j) => ReviewItem(
    code: (j['code'] ?? '').toString(),
    message: (j['message'] as String?) ?? '',
    machineId: j['machineId'] as String?,
    suggestions: [
      for (final s in (j['suggestions'] as List? ?? const []))
        if (s is Map && s['exerciseId'] != null) (exerciseId: s['exerciseId'].toString(), name: (s['name'] ?? '').toString()),
    ],
    count: (j['count'] as num?)?.toInt(),
  );

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    'machineId': ?machineId,
    if (suggestions.isNotEmpty) 'suggestions': [for (final s in suggestions) {'exerciseId': s.exerciseId, 'name': s.name}],
    'count': ?count,
  };

  static const equipmentPartial = 'EQUIPMENT_PARTIAL';
  static const machinesPartial = 'MACHINES_PARTIAL';
  static const isoLateralBasis = 'ISO_LATERAL_BASIS';
  static const dumbbellsPartial = 'DUMBBELLS_PARTIAL';
  static const dumbbellsEmpty = 'DUMBBELLS_EMPTY';
  static const platesAssumed = 'PLATES_ASSUMED';
  static const machineUnlinked = 'MACHINE_UNLINKED';
  static const machinesUnverified = 'MACHINES_UNVERIFIED';
  static const isoLateralNoSingle = 'ISO_LATERAL_NO_SINGLE';
}

/// 덤벨 범위 입력(계약 3-1): from~to 를 step 간격으로, [extra]는 따로 더할 무게. 서버가 목록으로 펼친다(최대 60개, step 0.5~10).
class DumbbellRange {
  final double fromKg;
  final double toKg;
  final double stepKg;
  final List<double> extra;
  const DumbbellRange({required this.fromKg, required this.toKg, required this.stepKg, this.extra = const []});

  /// 서버와 같은 펼침: 중복 없이 오름차순.
  List<double> expand() {
    final out = <double>{};
    if (stepKg > 0 && fromKg <= toKg) {
      for (var k = 0; k < 1000; k++) {
        final v = ((fromKg + k * stepKg) * 100).round() / 100;
        if (v > toKg + 1e-9) break;
        out.add(v);
      }
    }
    out.addAll(extra);
    return out.toList()..sort();
  }

  /// 입력 규칙: 0 < from <= to <= 200, step 0.5~10, 더하는 무게 0~200, 펼친 개수 1~60.
  bool get valid {
    if (fromKg <= 0 || toKg > 200 || fromKg > toKg || stepKg < 0.5 || stepKg > 10) return false;
    for (final e in extra) {
      if (e <= 0 || e > 200) return false;
    }
    final n = expand().length;
    return n >= 1 && n <= 60;
  }

  Map<String, Object?> toJson() => {
    'fromKg': fromKg,
    'toKg': toKg,
    'stepKg': stepKg,
    if (extra.isNotEmpty) 'extra': extra,
  };
}

/// 기구 종류(계약 gym-equipment.md 2절). 모르는 값은 OTHER.
// ignore: constant_identifier_names
enum MachineKind { PIN, PLATE_LOADED, CABLE, SMITH, OTHER }

MachineKind machineKindFrom(Object? raw) => MachineKind.values.where((k) => k.name == raw).firstOrNull ?? MachineKind.OTHER;

/// 무게 표기 방식: 합계 / 한쪽 원판만 / 스택 숫자 그대로. 모르는 값·없음은 null(모름).
// ignore: constant_identifier_names
enum LoadBasis { TOTAL, PER_SIDE, STACK, PER_ARM }

LoadBasis? loadBasisFrom(Object? raw) => LoadBasis.values.where((k) => k.name == raw).firstOrNull;

double? _numOrNull(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

String? _blankNull(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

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

  /// 계약 gym-registration-fixes 3-3: 제조사·모델(모르면 null), 좌우 독립 기구 여부.
  final String? brand;
  final String? model;
  final bool isoLateral;

  /// 서버가 채우는 값(보낼 때는 쓰지 않는다): 만든 곳 USER|AI|IMPORT(없으면 모름), 사용자가 확인했는가.
  final String? source;
  final bool verified;

  /// AI 가 만들었고 아직 확인 안 한 기구('확인 필요' 배지).
  bool get needsReview => source == 'AI' && !verified;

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
    this.brand,
    this.model,
    this.isoLateral = false,
    this.source,
    this.verified = false,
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
    brand: _blankNull(j['brand']),
    model: _blankNull(j['model']),
    isoLateral: j['isoLateral'] == true,
    source: j['source'] as String?,
    verified: j['verified'] == true,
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
    'brand': ?brand,
    'model': ?model,
    if (isoLateral) 'isoLateral': true,
  };

  /// 기기 캐시 모양: 본문 + 서버가 계산한 비율(오프라인 기구 변경·표시용).
  Map<String, Object?> toCacheJson() => {
    ...toJson(),
    'source': ?source,
    if (verified) 'verified': true,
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
    bool? verified,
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
    brand: brand,
    model: model,
    isoLateral: isoLateral,
    source: source,
    verified: verified ?? this.verified,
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
      if (before.brand != after.brand) 'brand': after.brand,
      if (before.model != after.model) 'model': after.model,
      if (before.isoLateral != after.isoLateral) 'isoLateral': after.isoLateral,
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
      other.brand == brand &&
      other.model == model &&
      other.isoLateral == isoLateral &&
      other.source == source &&
      other.verified == verified &&
      other.weightSteps == weightSteps &&
      other.exerciseIds.length == exerciseIds.length &&
      [for (var i = 0; i < exerciseIds.length; i++) exerciseIds[i] == other.exerciseIds[i]].every((e) => e);
  @override
  int get hashCode => Object.hash(id, name, kind, note, weightSteps, emptyWeightKg, loadBasis, ratioOverride, Object.hash(brand, model, isoLateral, source, verified), Object.hashAll(exerciseIds));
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

  /// 계약 gym-registration-fixes: 덤벨·원판 목록 상태(null = 서버가 안 줌 → 전부로 본다), 원판이 비어 있을 때 "STANDARD"(표준 원판 기준), 서버가 계산한 점검 목록.
  final ListStatus? dumbbellsStatus;
  final ListStatus? platesStatus;

  /// 계약 gym-registration-fixes2: 장비·기구 목록 상태(null = 서버가 안 줌 → 전부로 본다).
  final ListStatus? equipmentStatus;
  final ListStatus? machinesStatus;
  final String? platesAssumed;
  final List<ReviewItem> reviewItems;

  /// 덤벨 목록을 내림에 쓸 때의 상태: 모르면(예전 응답) 지금까지처럼 전부.
  ListStatus get effectiveDumbbellsStatus => dumbbellsStatus ?? ListStatus.COMPLETE;
  ListStatus get effectiveEquipmentStatus => equipmentStatus ?? ListStatus.COMPLETE;
  ListStatus get effectiveMachinesStatus => machinesStatus ?? ListStatus.COMPLETE;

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
    this.dumbbellsStatus,
    this.platesStatus,
    this.equipmentStatus,
    this.machinesStatus,
    this.platesAssumed,
    this.reviewItems = const [],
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
    dumbbellsStatus: listStatusFrom(j['dumbbellsStatus']),
    platesStatus: listStatusFrom(j['platesStatus']),
    equipmentStatus: listStatusFrom(j['equipmentStatus']),
    machinesStatus: listStatusFrom(j['machinesStatus']),
    platesAssumed: j['platesAssumed'] as String?,
    reviewItems: [
      for (final r in (j['reviewItems'] as List? ?? const []))
        if (r is Map) ReviewItem.fromJson(r.cast()),
    ],
  );

  bool get hasPlace => address != null || lat != null || lng != null || placeProvider != null || placeId != null;

  /// 기기 캐시용: 모든 필드.
  Map<String, Object?> toJson() => {
    ...toRequestJson(sendMachines: true, sendPlace: true),
    'machines': [for (final m in machines) m.toCacheJson()],
    'platesAssumed': ?platesAssumed,
    if (reviewItems.isNotEmpty) 'reviewItems': [for (final r in reviewItems) r.toJson()],
  };

  /// 장소 PUT·POST 본문. 기구·장소 정보는 사용자가 건드렸을 때만 보낸다(안 보내면 서버가 그대로 둔다).
  /// [place]를 주면 그 내용으로 place를 보낸다(빈 맵이면 지우기). 없고 [sendPlace]면 현재 값으로 보낸다.
  /// [dumbbellRange]를 주면 `dumbbells` 대신 보낸다(서버가 목록으로 펼쳐 통째 교체. 같이 보내면 400).
  Map<String, Object?> toRequestJson({
    bool sendMachines = false,
    bool sendPlace = false,
    Map<String, Object?>? place,
    DumbbellRange? dumbbellRange,
  }) => {
    'id': id,
    'name': name,
    'isDefault': isDefault,
    'barKg': barKg,
    'plates': [for (final p in plates) p.toJson()],
    if (dumbbellRange != null) 'dumbbellRange': dumbbellRange.toJson() else 'dumbbells': dumbbells,
    'dumbbellsStatus': ?dumbbellsStatus?.name,
    'platesStatus': ?platesStatus?.name,
    'equipmentStatus': ?equipmentStatus?.name,
    'machinesStatus': ?machinesStatus?.name,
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
    ListStatus? dumbbellsStatus,
    ListStatus? platesStatus,
    ListStatus? equipmentStatus,
    ListStatus? machinesStatus,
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
    dumbbellsStatus: dumbbellsStatus ?? this.dumbbellsStatus,
    platesStatus: platesStatus ?? this.platesStatus,
    equipmentStatus: equipmentStatus ?? this.equipmentStatus,
    machinesStatus: machinesStatus ?? this.machinesStatus,
    platesAssumed: platesAssumed,
    reviewItems: reviewItems,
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
