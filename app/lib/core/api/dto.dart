// ignore_for_file: constant_identifier_names
// contracts/v0.1/openapi.yaml 스키마를 손으로 옮긴 DTO.
// 규칙(conventions.md): 클래스 이름 = 스키마 이름, JSON 키 = camelCase,
// 시각은 UTC ISO-8601, 무게는 kg. 이 파일은 트랙 리드 소유이며 WP는 바꾸지 않는다.

// ---------- 공통 헬퍼 ----------

DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();
String? _iso(DateTime? v) => v?.toUtc().toIso8601String();
double? _num(Object? v) => v == null ? null : (v as num).toDouble();

/// null 값은 키를 빼고 내보낸다.
Map<String, Object?> _compact(Map<String, Object?> m) => Map.fromEntries(m.entries.where((e) => e.value != null));

T _enumByName<T extends Enum>(List<T> values, Object? name) =>
    values.firstWhere((e) => e.name == name, orElse: () => throw FormatException('unknown enum $name for $T'));

// ---------- enum ----------

enum ExerciseType { BARBELL, DUMBBELL, MACHINE, BODYWEIGHT, BAND, CARDIO }

/// v0.1 화면에 제공하는 기록 유형.
const v01ExerciseTypes = [ExerciseType.BARBELL, ExerciseType.DUMBBELL, ExerciseType.MACHINE, ExerciseType.BODYWEIGHT];

/// v1.1 종목 고르기·내 종목에서 다루는 기록 유형(밴드·유산소 포함, analysis.md §5).
const loggableExerciseTypes = ExerciseType.values;

enum Muscle {
  CHEST,
  BACK,
  LATS,
  TRAPS,
  SHOULDERS,
  REAR_DELTS,
  BICEPS,
  TRICEPS,
  FOREARMS,
  QUADS,
  HAMSTRINGS,
  GLUTES,
  CALVES,
  ADDUCTORS,
  ABS,
  OBLIQUES,
  LOWER_BACK,
  FULL_BODY,
  CARDIO,
}

enum ConsentKind { TERMS, PRIVACY, HEALTH_DATA }

enum WeightUnit { KG, LB }

/// v1.2 3단계: 종목 무게 의미. PER_HAND=덤벨 한 개 무게, ASSISTED=어시스트 기구의 보조 무게(낮을수록 어렵다).
/// 서버 응답의 NORMAL·없음·모르는 값은 모두 null(보통)이다. 설정 덮어쓰기에서만 NORMAL을 명시로 쓴다.
enum WeightMeaning { PER_HAND, ASSISTED }

WeightMeaning? weightMeaningOrNull(Object? v) => WeightMeaning.values.where((e) => e.name == v).firstOrNull;

/// 1RM 추정식 (v0.2 engine.md §9).
enum E1rmFormula { EPLEY, BRZYCKI, LOMBARDI }

/// 서버가 보낸 옛 값 OTHER는 모르는 값으로 보고 '선택 안 함'(null)이 된다.
enum Sex { MALE, FEMALE }

enum UserRole { MEMBER, TRAINER, ADMIN }

/// v1.2 세트 종류(LOG-9). DROP은 판정에서 제외, FAILURE는 일반 세트처럼 판정.
enum SetType { NORMAL, DROP, FAILURE }

enum SessionSource { APP, AI_JSON, AI_MCP, IMPORT }

/// v0.3: AI_JSON·AI_MCP·IMPORT 추가(가져오기로 만든 체중).
enum MeasurementSource { MANUAL, HEALTH_CONNECT, HEALTHKIT, OCR, AI_JSON, AI_MCP, IMPORT }

enum SyncEntity {
  exercise,
  workout_session,
  session_exercise,
  workout_set,
  body_measurement,
  scheduled_workout,

  /// v1.0 신체·근력 수치(body-strength.md §2): 1RM 측정(실측·환산).
  one_rm_measurement,
}

enum ChangeOp { UPSERT, DELETE }

enum ChangeStatus { applied, conflict, rejected }

// ---------- auth / account ----------

class AuthTokens {
  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final bool isNewUser;
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.isNewUser,
  });

  factory AuthTokens.fromJson(Map<String, Object?> j) => AuthTokens(
    accessToken: j['accessToken'] as String,
    refreshToken: j['refreshToken'] as String,
    expiresIn: j['expiresIn'] as int,
    isNewUser: j['isNewUser'] as bool,
  );
  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresIn': expiresIn,
    'isNewUser': isNewUser,
  };
}

/// GET /v1/auth/methods. 로그인 화면에 무엇을 보여줄지(contracts/v1.0/auth-password.md).
class AuthMethods {
  final bool google;
  final bool password;
  final bool passwordSignup;

  /// 서버가 알려 주는 Google "웹 애플리케이션" OAuth 클라이언트 ID. 없으면 null(빌드 값을 쓴다).
  final String? googleClientId;
  const AuthMethods({this.google = true, this.password = false, this.passwordSignup = false, this.googleClientId});

  /// 조회 실패 시 기본값: Google만.
  static const googleOnly = AuthMethods();

  factory AuthMethods.fromJson(Map<String, Object?> j) => AuthMethods(
    google: j['google'] as bool? ?? true,
    password: j['password'] as bool? ?? false,
    passwordSignup: j['passwordSignup'] as bool? ?? false,
    googleClientId: _nonBlank(j['googleClientId']),
  );

  static String? _nonBlank(Object? v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}

/// 로그인 방식. 서버가 모르는 값을 보내면 null로 읽고 email로 판단한다.
enum LoginKind { PASSWORD, GOOGLE }

LoginKind? _loginKindOrNull(Object? v) {
  for (final k in LoginKind.values) {
    if (k.name == v) return k;
  }
  return null;
}

const _passwordEmailSuffix = '@password.local';

class Me {
  final String id;
  final String email;
  final String? displayName;
  final UserRole role;
  final List<ConsentKind> consentsRequired;

  /// 실제 관리자 여부(role과 ADMIN_USERNAMES 합산). 구버전 서버는 false.
  final bool isAdmin;

  /// 임시 비밀번호로 로그인한 상태. 새 비밀번호를 정하기 전에는 다른 화면을 쓸 수 없다.
  final bool mustChangePassword;

  /// v2.0 트레이너 모드(contracts/v2.0/trainer.md 3.1). 구버전 서버는 둘 다 false(숨김).
  final bool trainerEnabled;

  /// false면 설정의 트레이너 모드 켜기를 숨긴다(관리자만 켤 수 있음).
  final bool trainerSelfEnable;
  final LoginKind? _loginKind;
  final String? _username;
  const Me({
    required this.id,
    required this.email,
    this.displayName,
    required this.role,
    required this.consentsRequired,
    LoginKind? loginKind,
    String? username,
    this.isAdmin = false,
    this.mustChangePassword = false,
    this.trainerEnabled = false,
    this.trainerSelfEnable = false,
  }) : _loginKind = loginKind, // ignore: prefer_initializing_formals
       _username = username; // ignore: prefer_initializing_formals

  factory Me.fromJson(Map<String, Object?> j) => Me(
    id: j['id'] as String,
    email: j['email'] as String,
    displayName: j['displayName'] as String?,
    // 서버가 ADMIN 같은 새 값을 보내도 앱이 죽지 않게 MEMBER로 읽는다.
    role: UserRole.values.firstWhere((e) => e.name == j['role'], orElse: () => UserRole.MEMBER),
    consentsRequired: [
      for (final k in (j['consentsRequired'] as List? ?? const [])) _enumByName(ConsentKind.values, k),
    ],
    loginKind: _loginKindOrNull(j['loginKind']),
    username: j['username'] as String?,
    isAdmin: j['isAdmin'] as bool? ?? false,
    mustChangePassword: j['mustChangePassword'] as bool? ?? false,
    trainerEnabled: j['trainerEnabled'] as bool? ?? false,
    trainerSelfEnable: j['trainerSelfEnable'] as bool? ?? false,
  );

  /// 트레이너 모드만 바꾼 사본.
  Me withTrainerEnabled(bool enabled) => Me(
    id: id,
    email: email,
    displayName: displayName,
    role: role,
    consentsRequired: consentsRequired,
    loginKind: _loginKind,
    username: _username,
    isAdmin: isAdmin,
    mustChangePassword: mustChangePassword,
    trainerEnabled: enabled,
    trainerSelfEnable: trainerSelfEnable,
  );

  static const passwordEmailSuffix = _passwordEmailSuffix;

  /// 서버가 loginKind를 주면 그대로, 없으면(구버전 서버) email 접미사로 판단한다.
  LoginKind get loginKind =>
      _loginKind ?? (email.endsWith(_passwordEmailSuffix) ? LoginKind.PASSWORD : LoginKind.GOOGLE);

  /// 아이디·비밀번호 계정이면 true.
  bool get isPasswordAccount => loginKind == LoginKind.PASSWORD;

  /// 비밀번호 계정이면 아이디, 아니면 null.
  String? get username {
    if (!isPasswordAccount) return null;
    if (_username != null) return _username;
    return email.endsWith(_passwordEmailSuffix)
        ? email.substring(0, email.length - _passwordEmailSuffix.length)
        : null;
  }
}

/// 관리자 화면의 계정 한 줄(contracts/v1.5/account-admin.md).
class AdminUser {
  final String id;
  final LoginKind loginKind;
  final String? username;
  final String email;
  final String? displayName;
  final bool isAdmin;

  /// ADMIN_USERNAMES로 지정된 관리자(화면에서 해제할 수 없다).
  final bool adminByEnv;
  final bool disabled;
  final bool mustChangePassword;
  final bool locked;
  final DateTime? createdAt;
  final DateTime? lastLoginAt;
  const AdminUser({
    required this.id,
    required this.loginKind,
    this.username,
    required this.email,
    this.displayName,
    this.isAdmin = false,
    this.adminByEnv = false,
    this.disabled = false,
    this.mustChangePassword = false,
    this.locked = false,
    this.createdAt,
    this.lastLoginAt,
  });

  factory AdminUser.fromJson(Map<String, Object?> j) {
    final email = j['email'] as String? ?? '';
    return AdminUser(
      id: j['id'] as String,
      loginKind:
          _loginKindOrNull(j['loginKind']) ??
          (email.endsWith(_passwordEmailSuffix) ? LoginKind.PASSWORD : LoginKind.GOOGLE),
      username: j['username'] as String?,
      email: email,
      displayName: j['displayName'] as String?,
      isAdmin: j['isAdmin'] as bool? ?? false,
      adminByEnv: j['adminByEnv'] as bool? ?? false,
      disabled: j['disabled'] as bool? ?? false,
      mustChangePassword: j['mustChangePassword'] as bool? ?? false,
      locked: j['locked'] as bool? ?? false,
      createdAt: _dt(j['createdAt']),
      lastLoginAt: _dt(j['lastLoginAt']),
    );
  }

  bool get isPasswordAccount => loginKind == LoginKind.PASSWORD;

  /// 목록에 보일 이름: 아이디(비밀번호 계정) 또는 이메일.
  String get loginName => username ?? email;
}

/// 계정 만들기·비밀번호 초기화 응답. [temporaryPassword]는 이때 한 번만 알 수 있다.
class AdminCredential {
  final AdminUser user;
  final String temporaryPassword;
  const AdminCredential({required this.user, required this.temporaryPassword});

  factory AdminCredential.fromJson(Map<String, Object?> j) => AdminCredential(
    user: AdminUser.fromJson((j['user'] as Map).cast<String, Object?>()),
    temporaryPassword: j['temporaryPassword'] as String,
  );
}

/// 종목별 중량 단계 모드(contracts/v1.2/prescription-guard.md 1-1).
enum WeightStepMode { STEP, SEGMENTS, LIST }

/// 중량 단계 구간 하나. from~to를 step 간격으로.
class WeightStepSegment {
  final double from;
  final double to;
  final double step;
  const WeightStepSegment({required this.from, required this.to, required this.step});

  factory WeightStepSegment.fromJson(Map<String, Object?> j) =>
      WeightStepSegment(from: _num(j['from']) ?? 0, to: _num(j['to']) ?? 0, step: _num(j['step']) ?? 0);

  Map<String, Object?> toJson() => {'from': from, 'to': to, 'step': step};

  @override
  bool operator ==(Object other) =>
      other is WeightStepSegment && other.from == from && other.to == to && other.step == step;
  @override
  int get hashCode => Object.hash(from, to, step);
}

/// 종목 하나의 중량 단계 프로필. 숫자는 [unit] 기준(저장은 서버가 kg로 비교).
class WeightStepProfile {
  final WeightUnit unit;
  final WeightStepMode mode;
  final double? step;
  final double? min;
  final double? max;
  final List<WeightStepSegment> segments;
  final List<double> values;
  const WeightStepProfile({
    this.unit = WeightUnit.KG,
    required this.mode,
    this.step,
    this.min,
    this.max,
    this.segments = const [],
    this.values = const [],
  });

  /// 모르는 mode·unit이면 null(그 종목은 건너뛴다). 모르는 필드는 무시한다.
  static WeightStepProfile? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, Object?>();
    final mode = WeightStepMode.values.where((e) => e.name == j['mode']).firstOrNull;
    if (mode == null) return null;
    final WeightUnit unit;
    if (j['unit'] == null) {
      unit = WeightUnit.KG;
    } else {
      final u = WeightUnit.values.where((e) => e.name == j['unit']).firstOrNull;
      if (u == null) return null;
      unit = u;
    }
    try {
      return WeightStepProfile(
        unit: unit,
        mode: mode,
        step: _num(j['step']),
        min: _num(j['min']),
        max: _num(j['max']),
        segments: [
          for (final e in (j['segments'] as List? ?? const []))
            WeightStepSegment.fromJson((e as Map).cast<String, Object?>()),
        ],
        values: [for (final e in (j['values'] as List? ?? const [])) (e as num).toDouble()],
      );
    } catch (_) {
      return null;
    }
  }

  /// 모드에 쓰는 필드만 담는다(null은 뺀다).
  Map<String, Object?> toJson() => _compact({
    'unit': unit.name,
    'mode': mode.name,
    'step': mode == WeightStepMode.STEP ? step : null,
    'min': mode == WeightStepMode.LIST ? null : min,
    'max': mode == WeightStepMode.LIST ? null : max,
    'segments': mode == WeightStepMode.SEGMENTS ? [for (final s in segments) s.toJson()] : null,
    'values': mode == WeightStepMode.LIST ? values : null,
  });

  @override
  bool operator ==(Object other) =>
      other is WeightStepProfile &&
      other.unit == unit &&
      other.mode == mode &&
      other.step == step &&
      other.min == min &&
      other.max == max &&
      _listEq(other.segments, segments) &&
      _listEq(other.values, values);
  @override
  int get hashCode => Object.hash(unit, mode, step, min, max, Object.hashAll(segments), Object.hashAll(values));
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class Settings {
  final WeightUnit weightUnit;
  final int defaultRestSec;
  final bool keepScreenOn;
  final bool rpeInputEnabled;
  final double? heightCm;
  final Sex? sex;
  final int? birthYear;
  final E1rmFormula e1rmFormula;

  /// v1.1 현재 운동 장소(analysis.md §3). null이면 장소 없음.
  final String? currentLocationId;

  /// v1.1 운동 전 컨디션 묻기(analysis.md §2 FTG-2). 기본 꺼짐.
  final bool readinessCheckEnabled;

  /// 운동별 표시 단위(exerciseId → 단위). 없으면 KG. 저장·전송 값은 항상 kg.
  final Map<String, WeightUnit> exerciseUnits;

  /// 종목별 중량 단계(exerciseId → 프로필). 없으면 기존 반올림. 전용 merge-patch로만 보낸다.
  final Map<String, WeightStepProfile> exerciseWeightSteps;

  /// v1.2 3단계: 종목별 무게 의미 덮어쓰기(exerciseId → PER_HAND|ASSISTED|NORMAL). NORMAL은 '보통으로 덮어씀'.
  /// 없으면 종목 기본값. 전용 merge-patch로만 보낸다. 모르는 값은 건너뛴다(보통 취급).
  final Map<String, String> exerciseWeightMeanings;

  /// 가장 작은 원판 단위(kg). null이면 기본 [defaultMinPlateStepKg]. 허용 [minPlateStepOptions].
  final double? minPlateStepKg;

  /// v1.2 기구 2단계: 장소·종목별 마지막으로 쓴 기구(locationId → exerciseId → machineId). 읽기 전용(서버가 채운다).
  final Map<String, Map<String, String>> lastMachine;

  /// v1.2 기구 4단계: 종목별 기준 기구(exerciseId → machineId). 전용 merge-patch로만 보낸다(null = 지정 해제).
  final Map<String, String> baseMachine;

  static const defaultMinPlateStepKg = 2.5;
  static const minPlateStepOptions = [0.5, 1.0, 1.25, 2.5, 5.0];

  /// 실제 적용 값(null이면 기본).
  double get minStepKg => minPlateStepKg ?? defaultMinPlateStepKg;

  /// 서버 기본값(V1__init.sql user_settings)과 같다.
  const Settings({
    this.weightUnit = WeightUnit.KG,
    this.defaultRestSec = 120,
    this.keepScreenOn = true,
    this.rpeInputEnabled = true,
    this.heightCm,
    this.sex,
    this.birthYear,
    this.e1rmFormula = E1rmFormula.EPLEY,
    this.currentLocationId,
    this.readinessCheckEnabled = false,
    this.exerciseUnits = const {},
    this.exerciseWeightSteps = const {},
    this.exerciseWeightMeanings = const {},
    this.minPlateStepKg,
    this.lastMachine = const {},
    this.baseMachine = const {},
  });

  factory Settings.fromJson(Map<String, Object?> j) => Settings(
    weightUnit: j['weightUnit'] == null ? WeightUnit.KG : _enumByName(WeightUnit.values, j['weightUnit']),
    defaultRestSec: j['defaultRestSec'] as int? ?? 120,
    keepScreenOn: j['keepScreenOn'] as bool? ?? true,
    rpeInputEnabled: j['rpeInputEnabled'] as bool? ?? true,
    heightCm: _num(j['heightCm']),
    sex: Sex.values.where((e) => e.name == j['sex']).firstOrNull,
    birthYear: j['birthYear'] as int?,
    e1rmFormula: j['e1rmFormula'] == null ? E1rmFormula.EPLEY : _enumByName(E1rmFormula.values, j['e1rmFormula']),
    currentLocationId: j['currentLocationId'] as String?,
    readinessCheckEnabled: j['readinessCheckEnabled'] as bool? ?? false,
    exerciseUnits: {
      for (final e in ((j['exerciseUnits'] as Map?) ?? const {}).entries)
        if (e.value != null) e.key as String: _enumByName(WeightUnit.values, e.value),
    },
    exerciseWeightSteps: {
      for (final e in ((j['exerciseWeightSteps'] as Map?) ?? const {}).entries)
        e.key as String: ?WeightStepProfile.tryFromJson(e.value),
    },
    exerciseWeightMeanings: {
      for (final e in ((j['exerciseWeightMeanings'] as Map?) ?? const {}).entries)
        if (e.value is String && (e.value == 'NORMAL' || weightMeaningOrNull(e.value) != null)) e.key as String: e.value as String,
    },
    minPlateStepKg: switch (j['minPlateStepKg']) {
      final num n => n.toDouble(),
      final String t => double.tryParse(t),
      _ => null,
    },
    lastMachine: _lastMachineOf(j['lastMachine']),
    baseMachine: {
      for (final e in ((j['baseMachine'] as Map?) ?? const {}).entries)
        if (e.value is String) e.key.toString(): e.value as String,
    },
  );

  /// v0.2: PUT은 JSON merge-patch. heightCm·sex·birthYear는 null을 명시해서 보내야 서버에서 비워진다.
  Map<String, Object?> toJson() => {
    'weightUnit': weightUnit.name,
    'defaultRestSec': defaultRestSec,
    'keepScreenOn': keepScreenOn,
    'rpeInputEnabled': rpeInputEnabled,
    'heightCm': heightCm,
    'sex': sex?.name,
    'birthYear': birthYear,
    'e1rmFormula': e1rmFormula.name,
    'currentLocationId': currentLocationId,
    'readinessCheckEnabled': readinessCheckEnabled,
    'exerciseUnits': {for (final e in exerciseUnits.entries) e.key: e.value.name},
    'exerciseWeightSteps': {for (final e in exerciseWeightSteps.entries) e.key: e.value.toJson()},
    'exerciseWeightMeanings': exerciseWeightMeanings,
    'minPlateStepKg': minPlateStepKg,
    'lastMachine': lastMachine,
    'baseMachine': baseMachine,
  };

  /// PUT 본문. 전역 weightUnit(무시됨)·exerciseUnits(전용 merge-patch로만 보냄)·읽기 전용 lastMachine은 뺀다.
  Map<String, Object?> toPutJson() => toJson()
    ..remove('weightUnit')
    ..remove('exerciseUnits')
    ..remove('exerciseWeightSteps')
    ..remove('exerciseWeightMeanings')
    ..remove('lastMachine')
    ..remove('baseMachine');

  Settings copyWith({
    WeightUnit? weightUnit,
    int? defaultRestSec,
    bool? keepScreenOn,
    bool? rpeInputEnabled,
    double? Function()? heightCm,
    Sex? Function()? sex,
    int? Function()? birthYear,
    E1rmFormula? e1rmFormula,
    String? Function()? currentLocationId,
    bool? readinessCheckEnabled,
    Map<String, WeightUnit>? exerciseUnits,
    Map<String, WeightStepProfile>? exerciseWeightSteps,
    Map<String, String>? exerciseWeightMeanings,
    double? Function()? minPlateStepKg,
    Map<String, Map<String, String>>? lastMachine,
    Map<String, String>? baseMachine,
  }) => Settings(
    weightUnit: weightUnit ?? this.weightUnit,
    defaultRestSec: defaultRestSec ?? this.defaultRestSec,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    rpeInputEnabled: rpeInputEnabled ?? this.rpeInputEnabled,
    heightCm: heightCm != null ? heightCm() : this.heightCm,
    sex: sex != null ? sex() : this.sex,
    birthYear: birthYear != null ? birthYear() : this.birthYear,
    e1rmFormula: e1rmFormula ?? this.e1rmFormula,
    currentLocationId: currentLocationId != null ? currentLocationId() : this.currentLocationId,
    readinessCheckEnabled: readinessCheckEnabled ?? this.readinessCheckEnabled,
    exerciseUnits: exerciseUnits ?? this.exerciseUnits,
    exerciseWeightSteps: exerciseWeightSteps ?? this.exerciseWeightSteps,
    exerciseWeightMeanings: exerciseWeightMeanings ?? this.exerciseWeightMeanings,
    minPlateStepKg: minPlateStepKg != null ? minPlateStepKg() : this.minPlateStepKg,
    lastMachine: lastMachine ?? this.lastMachine,
    baseMachine: baseMachine ?? this.baseMachine,
  );
}

Map<String, Map<String, String>> _lastMachineOf(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final loc in raw.entries)
      if (loc.value is Map)
        loc.key.toString(): {
          for (final e in (loc.value as Map).entries)
            if (e.value is String) e.key.toString(): e.value as String,
        },
  };
}

class ConsentInput {
  final ConsentKind kind;
  final String version;
  final bool granted;
  const ConsentInput({required this.kind, required this.version, required this.granted});
  Map<String, Object?> toJson() => {'kind': kind.name, 'version': version, 'granted': granted};
}

class Consent extends ConsentInput {
  final DateTime? createdAt;
  const Consent({required super.kind, required super.version, required super.granted, this.createdAt});
  factory Consent.fromJson(Map<String, Object?> j) => Consent(
    kind: _enumByName(ConsentKind.values, j['kind']),
    version: j['version'] as String,
    granted: j['granted'] as bool,
    createdAt: _dt(j['createdAt']),
  );
}

// ---------- exercise ----------

class ExerciseInput {
  final String id;
  final String nameKo;
  final String? nameEn;
  final ExerciseType type;
  final Muscle primaryMuscle;
  final List<Muscle> secondaryMuscles;

  /// v1.1 필요한 기구 코드(analysis.md §3). 빈 목록이면 장소 필터에서 항상 보인다.
  final List<String> equipment;

  /// v1.2 3단계: 무게 의미(내 종목 폼에서 고른 값, 서버 응답에서는 유효 값). null = 보통.
  final WeightMeaning? weightMeaning;
  const ExerciseInput({
    required this.id,
    required this.nameKo,
    this.nameEn,
    required this.type,
    required this.primaryMuscle,
    this.secondaryMuscles = const [],
    this.equipment = const [],
    this.weightMeaning,
  });

  Map<String, Object?> toJson() => _compact({
    'id': id,
    'nameKo': nameKo,
    'nameEn': nameEn,
    'type': type.name,
    'primaryMuscle': primaryMuscle.name,
    'secondaryMuscles': [for (final m in secondaryMuscles) m.name],
    if (equipment.isNotEmpty) 'equipment': equipment,
    if (weightMeaning != null) 'weightMeaning': weightMeaning!.name,
  });
}

class Exercise extends ExerciseInput {
  final bool builtIn;
  final DateTime updatedAt;

  /// v0.3 출처(내 종목만 의미 있음). null = APP.
  final SessionSource? source;
  final String? importBatchId;

  /// 합쳐진 대상 종목 id(종목 합치기). null = 합쳐지지 않음.
  final String? mergedIntoId;
  const Exercise({
    required super.id,
    required super.nameKo,
    super.nameEn,
    required super.type,
    required super.primaryMuscle,
    super.secondaryMuscles,
    super.equipment,
    super.weightMeaning,
    required this.builtIn,
    required this.updatedAt,
    this.source,
    this.importBatchId,
    this.mergedIntoId,
  });

  factory Exercise.fromJson(Map<String, Object?> j) => Exercise(
    id: j['id'] as String,
    nameKo: j['nameKo'] as String,
    nameEn: j['nameEn'] as String?,
    type: _enumByName(ExerciseType.values, j['type']),
    primaryMuscle: _enumByName(Muscle.values, j['primaryMuscle']),
    secondaryMuscles: [for (final m in (j['secondaryMuscles'] as List? ?? const [])) _enumByName(Muscle.values, m)],
    equipment: [for (final e in (j['equipment'] as List? ?? const [])) e as String],
    weightMeaning: weightMeaningOrNull(j['weightMeaning']),
    builtIn: j['builtIn'] as bool,
    updatedAt: _dt(j['updatedAt'])!,
    source: j['source'] == null ? null : _enumByName(SessionSource.values, j['source']),
    importBatchId: j['importBatchId'] as String?,
    mergedIntoId: j['mergedIntoId'] as String?,
  );

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'builtIn': builtIn, 'updatedAt': _iso(updatedAt)};
}

// ---------- session ----------

class WorkoutSet {
  final String id;
  final int position;
  final bool isWarmup;
  final double? weightKg;
  final double? addedWeightKg;
  final int? reps;
  final int? durationSec;
  final double? distanceM;
  final String? bandLevel;
  final double? rpe;
  final int? rir;
  final int? restSec;
  final String? note;
  final DateTime? completedAt;

  // v0.2 계획 연결(프로그램 세션일 때만). 계획 값은 기록 값과 따로 보관한다.
  final String? plannedSetKey;
  final int? targetReps;
  final double? targetWeightKg;
  final bool isAmrap;

  // v1.0 예정 운동(scheduled-workout.md §4·§5): 목표 횟수 범위 상한, 목표 RIR, 이 세트 뒤 휴식 목표(초).
  final int? targetRepsMax;
  final int? targetRir;
  final int? targetRestSec;

  /// v1.2: 세트 종류(NORMAL 기본). isWarmup과 별개.
  final SetType setType;

  /// v1.2 2차: 프로그램 계획의 목표 RPE(RPE 하중 세트). 서버 동기화 대상(v1.2 W1).
  final double? targetRpe;

  /// v1.2 3차: 시간 세트 목표(초)·DOUBLE 상한, 총 반복 목표(최소·최대). 서버 동기화 대상(v1.2 W1).
  final int? targetDurationSec;
  final int? targetDurationMaxSec;
  final int? totalRepsMin;
  final int? totalRepsMax;

  const WorkoutSet({
    required this.id,
    required this.position,
    this.isWarmup = false,
    this.weightKg,
    this.addedWeightKg,
    this.reps,
    this.durationSec,
    this.distanceM,
    this.bandLevel,
    this.rpe,
    this.rir,
    this.restSec,
    this.note,
    this.completedAt,
    this.plannedSetKey,
    this.targetReps,
    this.targetWeightKg,
    this.isAmrap = false,
    this.targetRepsMax,
    this.targetRir,
    this.targetRestSec,
    this.setType = SetType.NORMAL,
    this.targetRpe,
    this.targetDurationSec,
    this.targetDurationMaxSec,
    this.totalRepsMin,
    this.totalRepsMax,
  });

  bool get isPlanned => plannedSetKey != null;
  bool get isTimedTarget => targetDurationSec != null;
  bool get isTotalReps => totalRepsMin != null;

  bool get isCompleted => completedAt != null;

  factory WorkoutSet.fromJson(Map<String, Object?> j) => WorkoutSet(
    id: j['id'] as String,
    position: j['position'] as int,
    isWarmup: j['isWarmup'] as bool? ?? false,
    weightKg: _num(j['weightKg']),
    addedWeightKg: _num(j['addedWeightKg']),
    reps: j['reps'] as int?,
    durationSec: j['durationSec'] as int?,
    distanceM: _num(j['distanceM']),
    bandLevel: j['bandLevel'] as String?,
    rpe: _num(j['rpe']),
    rir: j['rir'] as int?,
    restSec: j['restSec'] as int?,
    note: j['note'] as String?,
    completedAt: _dt(j['completedAt']),
    plannedSetKey: j['plannedSetKey'] as String?,
    targetReps: j['targetReps'] as int?,
    targetWeightKg: _num(j['targetWeightKg']),
    isAmrap: j['isAmrap'] as bool? ?? false,
    targetRepsMax: j['targetRepsMax'] as int?,
    targetRir: j['targetRir'] as int?,
    targetRestSec: j['targetRestSec'] as int?,
    setType: j['setType'] == null ? SetType.NORMAL : _enumByName(SetType.values, j['setType']),
    targetRpe: _num(j['targetRpe']),
    targetDurationSec: (j['targetDurationSec'] as num?)?.toInt(),
    targetDurationMaxSec: (j['targetDurationMaxSec'] as num?)?.toInt(),
    totalRepsMin: (j['totalRepsMin'] as num?)?.toInt(),
    totalRepsMax: (j['totalRepsMax'] as num?)?.toInt(),
  );

  Map<String, Object?> toJson() => _compact({
    'id': id,
    'position': position,
    'isWarmup': isWarmup,
    'weightKg': weightKg,
    'addedWeightKg': addedWeightKg,
    'reps': reps,
    'durationSec': durationSec,
    'distanceM': distanceM,
    'bandLevel': bandLevel,
    'rpe': rpe,
    'rir': rir,
    'restSec': restSec,
    'note': note,
    'completedAt': _iso(completedAt),
    'plannedSetKey': plannedSetKey,
    'targetReps': targetReps,
    'targetWeightKg': targetWeightKg,
    'isAmrap': isAmrap,
    'targetRepsMax': targetRepsMax,
    'targetRir': targetRir,
    'targetRestSec': targetRestSec,
    'setType': setType.name,
    // v1.2 W1: 서버가 보관·동기화한다(구버전 서버는 모르는 키를 무시한다)
    'targetRpe': targetRpe,
    'targetDurationSec': targetDurationSec,
    'targetDurationMaxSec': targetDurationMaxSec,
    'totalRepsMin': totalRepsMin,
    'totalRepsMax': totalRepsMax,
  });

  /// nullable 필드는 `() => null`처럼 함수로 넘겨야 null로 바꿀 수 있다.
  WorkoutSet copyWith({
    String? id,
    int? position,
    bool? isWarmup,
    double? Function()? weightKg,
    double? Function()? addedWeightKg,
    int? Function()? reps,
    int? Function()? durationSec,
    double? Function()? distanceM,
    String? Function()? bandLevel,
    double? Function()? rpe,
    int? Function()? rir,
    int? Function()? restSec,
    String? Function()? note,
    DateTime? Function()? completedAt,
    SetType? setType,
    double? Function()? targetWeightKg,
  }) => WorkoutSet(
    id: id ?? this.id,
    position: position ?? this.position,
    isWarmup: isWarmup ?? this.isWarmup,
    weightKg: weightKg != null ? weightKg() : this.weightKg,
    addedWeightKg: addedWeightKg != null ? addedWeightKg() : this.addedWeightKg,
    reps: reps != null ? reps() : this.reps,
    durationSec: durationSec != null ? durationSec() : this.durationSec,
    distanceM: distanceM != null ? distanceM() : this.distanceM,
    bandLevel: bandLevel != null ? bandLevel() : this.bandLevel,
    rpe: rpe != null ? rpe() : this.rpe,
    rir: rir != null ? rir() : this.rir,
    restSec: restSec != null ? restSec() : this.restSec,
    note: note != null ? note() : this.note,
    completedAt: completedAt != null ? completedAt() : this.completedAt,
    plannedSetKey: plannedSetKey,
    targetReps: targetReps,
    targetWeightKg: targetWeightKg != null ? targetWeightKg() : this.targetWeightKg,
    isAmrap: isAmrap,
    targetRepsMax: targetRepsMax,
    targetRir: targetRir,
    targetRestSec: targetRestSec,
    setType: setType ?? this.setType,
    targetRpe: targetRpe,
    targetDurationSec: targetDurationSec,
    targetDurationMaxSec: targetDurationMaxSec,
    totalRepsMin: totalRepsMin,
    totalRepsMax: totalRepsMax,
  );
}

class SessionExercise {
  final String id;
  final String exerciseId;
  final int position;
  final String? note;
  final List<WorkoutSet> sets;

  /// v0.2: 프로그램 종목이면 lifts 키(인스턴스 보조운동은 `acc:<id>`), 보조운동이면 accessory=true.
  final String? liftKey;
  final bool accessory;

  /// v1.2: 슈퍼세트 묶음(문자열 1~8) 또는 null. 한 세션에서 같은 값끼리 묶인다.
  final String? supersetGroup;

  /// v1.2 기구 2단계: 이 종목을 한 기구(소프트 참조)와 그때의 이름(기구가 지워져도 기록에 남는 표시용 스냅샷).
  /// 기구를 안 고르면 둘 다 null. 보낼 때는 null도 키를 싣는다(서버: 키 없음=유지, null=지움).
  final String? machineId;
  final String? machineName;
  const SessionExercise({
    required this.id,
    required this.exerciseId,
    required this.position,
    this.note,
    this.sets = const [],
    this.liftKey,
    this.accessory = false,
    this.supersetGroup,
    this.machineId,
    this.machineName,
  });

  factory SessionExercise.fromJson(Map<String, Object?> j) => SessionExercise(
    id: j['id'] as String,
    exerciseId: j['exerciseId'] as String,
    position: j['position'] as int,
    note: j['note'] as String?,
    sets: [for (final s in (j['sets'] as List? ?? const [])) WorkoutSet.fromJson((s as Map).cast())],
    liftKey: j['liftKey'] as String?,
    accessory: j['accessory'] as bool? ?? false,
    supersetGroup: j['supersetGroup'] as String?,
    machineId: j['machineId'] as String?,
    machineName: j['machineName'] as String?,
  );
  Map<String, Object?> toJson() => {
    ..._compact({
      'id': id,
      'exerciseId': exerciseId,
      'position': position,
      'note': note,
      'liftKey': liftKey,
      'accessory': accessory,
      'supersetGroup': supersetGroup,
    }),
    'machineId': machineId,
    'machineName': machineName,
    'sets': [for (final s in sets) s.toJson()],
  };
}

/// v1.1 운동 전 컨디션(analysis.md §2 FTG-2). 각 1~5(5가 가장 좋음, soreness 5 = 근육통 없음), 모두 선택.
class Readiness {
  final int? sleep;
  final int? energy;
  final int? soreness;
  const Readiness({this.sleep, this.energy, this.soreness});

  bool get isEmpty => sleep == null && energy == null && soreness == null;

  /// 비어 있으면 null(세션에 아무것도 안 붙인다).
  static Readiness? fromJson(Object? j) {
    if (j is! Map) return null;
    final r = Readiness(sleep: (j['sleep'] as num?)?.toInt(), energy: (j['energy'] as num?)?.toInt(), soreness: (j['soreness'] as num?)?.toInt());
    return r.isEmpty ? null : r;
  }

  Map<String, Object?> toJson() => _compact({'sleep': sleep, 'energy': energy, 'soreness': soreness});

  @override
  bool operator ==(Object other) =>
      other is Readiness && other.sleep == sleep && other.energy == energy && other.soreness == soreness;
  @override
  int get hashCode => Object.hash(sleep, energy, soreness);
}

class Session {
  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String tz;
  final String? note;
  final SessionSource? source;
  final List<SessionExercise> exercises;
  final DateTime? updatedAt;

  /// v0.2: 프로그램 회차로 시작한 세션이면 채워진다. 자유 세션이면 null.
  final String? programInstanceId;
  final int? planSeq;
  final String? planDayKey;

  /// v0.3: 가져오기 묶음으로 만든 세션이면 그 묶음 id(readOnly). 출처 배지·되돌리기용.
  final String? importBatchId;

  /// v1.0: 예정 운동으로 시작한 세션이면 그 예정 id(scheduled-workout.md §4). 예정이 지워져도 그대로 남는다.
  final String? scheduledWorkoutId;

  /// v1.1 서버가 계산한 칼로리 추정(readOnly, analysis.md §1 LOG-6). 서버에서 읽은 세션에만 있고 null 가능.
  final int? caloriesKcal;
  final bool caloriesEstimated;

  /// v1.1 운동 전 컨디션(없으면 null, 보낼 때 생략).
  final Readiness? readiness;

  /// v1.2 기구 2단계: 이 운동을 한 장소(소프트 참조). 보낼 때는 null도 키를 싣는다.
  final String? locationId;

  /// v1.2 장소 확장 묶음 1: 서버가 풀어 준 장소 이름·삭제 여부(readOnly, 보내지 않는다). 로컬 세션에는 없다.
  final String? locationName;
  final bool locationDeleted;
  const Session({
    required this.id,
    required this.startedAt,
    this.endedAt,
    required this.tz,
    this.note,
    this.source,
    this.exercises = const [],
    this.updatedAt,
    this.programInstanceId,
    this.planSeq,
    this.planDayKey,
    this.importBatchId,
    this.scheduledWorkoutId,
    this.caloriesKcal,
    this.caloriesEstimated = false,
    this.readiness,
    this.locationId,
    this.locationName,
    this.locationDeleted = false,
  });

  /// AI가 넣은 데이터(출처 배지 대상).
  bool get isFromAi => source == SessionSource.AI_JSON || source == SessionSource.AI_MCP;

  bool get isProgram => programInstanceId != null;

  bool get isActive => endedAt == null;

  factory Session.fromJson(Map<String, Object?> j) => Session(
    id: j['id'] as String,
    startedAt: _dt(j['startedAt'])!,
    endedAt: _dt(j['endedAt']),
    tz: j['tz'] as String,
    note: j['note'] as String?,
    source: j['source'] == null ? null : _enumByName(SessionSource.values, j['source']),
    exercises: [for (final e in (j['exercises'] as List? ?? const [])) SessionExercise.fromJson((e as Map).cast())],
    updatedAt: _dt(j['updatedAt']),
    programInstanceId: j['programInstanceId'] as String?,
    planSeq: j['planSeq'] as int?,
    planDayKey: j['planDayKey'] as String?,
    importBatchId: j['importBatchId'] as String?,
    scheduledWorkoutId: j['scheduledWorkoutId'] as String?,
    caloriesKcal: (j['caloriesKcal'] as num?)?.toInt(),
    caloriesEstimated: j['caloriesEstimated'] as bool? ?? false,
    readiness: Readiness.fromJson(j['readiness']),
    locationId: j['locationId'] as String?,
    locationName: j['locationName'] as String?,
    locationDeleted: j['locationDeleted'] as bool? ?? false,
  );

  /// source, updatedAt, importBatchId는 readOnly라 보내지 않는다. locationId는 null이어도 키를 싣는다.
  Map<String, Object?> toJson() => {
    ..._compact({
      'id': id,
      'startedAt': _iso(startedAt),
      'endedAt': _iso(endedAt),
      'tz': tz,
      'note': note,
      'programInstanceId': programInstanceId,
      'planSeq': planSeq,
      'planDayKey': planDayKey,
      'scheduledWorkoutId': scheduledWorkoutId,
      'readiness': readiness == null || readiness!.isEmpty ? null : readiness!.toJson(),
    }),
    'locationId': locationId,
    'exercises': [for (final e in exercises) e.toJson()],
  };
}

class SessionSummary {
  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String tz;
  final int exerciseCount;
  final int setCount;
  final double totalVolumeKg;

  /// v1.2 장소: 세션의 장소 id, 서버가 풀어 준 이름(삭제된 장소도), 삭제 여부. 로컬 요약은 id만 채운다.
  final String? locationId;
  final String? locationName;
  final bool locationDeleted;
  const SessionSummary({
    required this.id,
    required this.startedAt,
    this.endedAt,
    required this.tz,
    required this.exerciseCount,
    required this.setCount,
    required this.totalVolumeKg,
    this.locationId,
    this.locationName,
    this.locationDeleted = false,
  });

  factory SessionSummary.fromJson(Map<String, Object?> j) => SessionSummary(
    id: j['id'] as String,
    startedAt: _dt(j['startedAt'])!,
    endedAt: _dt(j['endedAt']),
    tz: j['tz'] as String,
    exerciseCount: j['exerciseCount'] as int,
    setCount: j['setCount'] as int,
    totalVolumeKg: _num(j['totalVolumeKg'])!,
    locationId: j['locationId'] as String?,
    locationName: j['locationName'] as String?,
    locationDeleted: j['locationDeleted'] as bool? ?? false,
  );
}

class LastSets {
  final String sessionId;
  final DateTime startedAt;
  final List<WorkoutSet> sets;

  /// 그 지난 세션의 장소(로컬 DB에서 채움). '다른 장소' 표시 판정용.
  final String? locationId;
  const LastSets({required this.sessionId, required this.startedAt, required this.sets, this.locationId});
  factory LastSets.fromJson(Map<String, Object?> j) => LastSets(
    sessionId: j['sessionId'] as String,
    startedAt: _dt(j['startedAt'])!,
    sets: [for (final s in (j['sets'] as List? ?? const [])) WorkoutSet.fromJson((s as Map).cast())],
  );
}

// ---------- scheduled workout (contracts/v1.0/scheduled-workout.md §2) ----------

/// 계산 상태(저장하지 않는다). 앱은 로컬 세션에서 구한다.
enum ScheduledStatus { PLANNED, IN_PROGRESS, DONE, SKIPPED }

class ScheduledSet {
  final bool isWarmup;
  final double? targetWeightKg;
  final int? targetReps;

  /// 있으면 targetReps도 있어야 하고 targetRepsMax >= targetReps(범위 "12~15").
  final int? targetRepsMax;
  final int? targetRir;
  final double? targetRpe;
  final int? targetDurationSec;
  const ScheduledSet({
    this.isWarmup = false,
    this.targetWeightKg,
    this.targetReps,
    this.targetRepsMax,
    this.targetRir,
    this.targetRpe,
    this.targetDurationSec,
  });

  factory ScheduledSet.fromJson(Map<String, Object?> j) => ScheduledSet(
    isWarmup: j['isWarmup'] as bool? ?? false,
    targetWeightKg: _num(j['targetWeightKg']),
    targetReps: j['targetReps'] as int?,
    targetRepsMax: j['targetRepsMax'] as int?,
    targetRir: j['targetRir'] as int?,
    targetRpe: _num(j['targetRpe']),
    targetDurationSec: j['targetDurationSec'] as int?,
  );

  Map<String, Object?> toJson() => _compact({
    'isWarmup': isWarmup,
    'targetWeightKg': targetWeightKg,
    'targetReps': targetReps,
    'targetRepsMax': targetRepsMax,
    'targetRir': targetRir,
    'targetRpe': targetRpe,
    'targetDurationSec': targetDurationSec,
  });

  /// 세션 세트로 옮긴다(scheduled-workout.md §5). 기록 값은 프로그램 시작과 같이 목표로 미리 채운다(미완료).
  /// [restSec]은 종목의 restSec(= targetRestSec).
  WorkoutSet toWorkoutSet({required String id, required int position, int? restSec}) => WorkoutSet(
    id: id,
    position: position,
    isWarmup: isWarmup,
    weightKg: targetWeightKg,
    reps: targetReps,
    targetWeightKg: targetWeightKg,
    targetReps: targetReps,
    targetRepsMax: targetRepsMax,
    targetRir: targetRir,
    targetRestSec: restSec,
  );

  ScheduledSet copyWith({
    bool? isWarmup,
    double? Function()? targetWeightKg,
    int? Function()? targetReps,
    int? Function()? targetRepsMax,
    int? Function()? targetRir,
  }) => ScheduledSet(
    isWarmup: isWarmup ?? this.isWarmup,
    targetWeightKg: targetWeightKg != null ? targetWeightKg() : this.targetWeightKg,
    targetReps: targetReps != null ? targetReps() : this.targetReps,
    targetRepsMax: targetRepsMax != null ? targetRepsMax() : this.targetRepsMax,
    targetRir: targetRir != null ? targetRir() : this.targetRir,
    targetRpe: targetRpe,
    targetDurationSec: targetDurationSec,
  );
}

class ScheduledItem {
  final String exerciseId;
  final String? note;

  /// 0~3600초. 이 종목 세트 뒤 휴식 목표(선택).
  final int? restSec;
  final List<ScheduledSet> sets;
  const ScheduledItem({required this.exerciseId, this.note, this.restSec, this.sets = const []});

  factory ScheduledItem.fromJson(Map<String, Object?> j) => ScheduledItem(
    exerciseId: j['exerciseId'] as String,
    note: j['note'] as String?,
    restSec: j['restSec'] as int?,
    sets: [for (final s in (j['sets'] as List? ?? const [])) ScheduledSet.fromJson((s as Map).cast())],
  );

  Map<String, Object?> toJson() => _compact({
    'exerciseId': exerciseId,
    'note': note,
    'restSec': restSec,
    'sets': [for (final s in sets) s.toJson()],
  });
}

class ScheduledWorkout {
  final String id;

  /// YYYY-MM-DD(사용자 현지 날짜).
  final String plannedDate;
  final String title;
  final String? note;
  final List<ScheduledItem> items;
  final DateTime? skippedAt;

  /// null = APP.
  final SessionSource? source;
  final String? importBatchId;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  const ScheduledWorkout({
    required this.id,
    required this.plannedDate,
    required this.title,
    this.note,
    this.items = const [],
    this.skippedAt,
    this.source,
    this.importBatchId,
    this.updatedAt,
    this.deletedAt,
  });

  int get setCount => items.fold(0, (a, i) => a + i.sets.length);

  factory ScheduledWorkout.fromJson(Map<String, Object?> j) => ScheduledWorkout(
    id: j['id'] as String,
    plannedDate: j['plannedDate'] as String,
    title: j['title'] as String,
    note: j['note'] as String?,
    items: [for (final i in (j['items'] as List? ?? const [])) ScheduledItem.fromJson((i as Map).cast())],
    skippedAt: _dt(j['skippedAt']),
    source: j['source'] == null ? null : _enumByName(SessionSource.values, j['source']),
    importBatchId: j['importBatchId'] as String?,
    updatedAt: _dt(j['updatedAt']),
    deletedAt: _dt(j['deletedAt']),
  );

  /// sync payload. source·importBatchId·updatedAt은 readOnly, deletedAt은 DELETE 변경으로 보내므로 뺀다.
  Map<String, Object?> toJson() => _compact({
    'id': id,
    'plannedDate': plannedDate,
    'title': title,
    'note': note,
    'items': [for (final i in items) i.toJson()],
    'skippedAt': _iso(skippedAt),
  });

  ScheduledWorkout copyWith({
    String? plannedDate,
    String? title,
    String? Function()? note,
    List<ScheduledItem>? items,
    DateTime? Function()? skippedAt,
  }) => ScheduledWorkout(
    id: id,
    plannedDate: plannedDate ?? this.plannedDate,
    title: title ?? this.title,
    note: note != null ? note() : this.note,
    items: items ?? this.items,
    skippedAt: skippedAt != null ? skippedAt() : this.skippedAt,
    source: source,
    importBatchId: importBatchId,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );
}

// ---------- body ----------

class BodyMeasurement {
  final String id;
  final DateTime measuredAt;

  /// v1.0(body-strength.md): 체중·체지방률·골격근량 중 하나 이상이 있다(셋 다 선택).
  final double? weightKg;
  final double? bodyFatPct;
  final double? skeletalMuscleKg;

  /// v2.0 체성분 확장(body-composition.md §2). 모두 선택.
  final double? bodyFatMassKg;
  final double? leanBodyMassKg;
  final double? totalBodyWaterKg;
  final double? proteinKg;
  final double? mineralKg;
  final double? boneMassKg;
  final int? visceralFatLevel;
  final int? bmrKcal;
  final int? inbodyScore;

  /// 외부 출처 식별(예: `HEALTH_CONNECT:2026-11-30T00:12Z`). 표시·중복 확인용.
  final String? externalKey;
  final MeasurementSource source;

  /// v0.3 readOnly.
  final String? importBatchId;
  const BodyMeasurement({
    required this.id,
    required this.measuredAt,
    this.weightKg,
    this.bodyFatPct,
    this.skeletalMuscleKg,
    this.bodyFatMassKg,
    this.leanBodyMassKg,
    this.totalBodyWaterKg,
    this.proteinKg,
    this.mineralKg,
    this.boneMassKg,
    this.visceralFatLevel,
    this.bmrKcal,
    this.inbodyScore,
    this.externalKey,
    this.source = MeasurementSource.MANUAL,
    this.importBatchId,
  });

  /// 모르는 필드는 무시하고, 모르는 source 값은 MANUAL 로 읽는다(옛 APK 보호, v2.0 README).
  factory BodyMeasurement.fromJson(Map<String, Object?> j) => BodyMeasurement(
    id: j['id'] as String,
    measuredAt: _dt(j['measuredAt'])!,
    weightKg: _num(j['weightKg']),
    bodyFatPct: _num(j['bodyFatPct']),
    skeletalMuscleKg: _num(j['skeletalMuscleKg']),
    bodyFatMassKg: _num(j['bodyFatMassKg']),
    leanBodyMassKg: _num(j['leanBodyMassKg']),
    totalBodyWaterKg: _num(j['totalBodyWaterKg']),
    proteinKg: _num(j['proteinKg']),
    mineralKg: _num(j['mineralKg']),
    boneMassKg: _num(j['boneMassKg']),
    visceralFatLevel: _num(j['visceralFatLevel'])?.round(),
    bmrKcal: _num(j['bmrKcal'])?.round(),
    inbodyScore: _num(j['inbodyScore'])?.round(),
    externalKey: j['externalKey'] as String?,
    source: MeasurementSource.values.where((e) => e.name == j['source']).firstOrNull ?? MeasurementSource.MANUAL,
    importBatchId: j['importBatchId'] as String?,
  );

  /// 값이 있는 필드만 보낸다(옛 서버·옛 앱과도 weightKg 하나만으로 그대로 동작).
  Map<String, Object?> toJson() => {
    'id': id,
    'measuredAt': _iso(measuredAt),
    'weightKg': ?weightKg,
    'bodyFatPct': ?bodyFatPct,
    'skeletalMuscleKg': ?skeletalMuscleKg,
    'bodyFatMassKg': ?bodyFatMassKg,
    'leanBodyMassKg': ?leanBodyMassKg,
    'totalBodyWaterKg': ?totalBodyWaterKg,
    'proteinKg': ?proteinKg,
    'mineralKg': ?mineralKg,
    'boneMassKg': ?boneMassKg,
    'visceralFatLevel': ?visceralFatLevel,
    'bmrKcal': ?bmrKcal,
    'inbodyScore': ?inbodyScore,
    'externalKey': ?externalKey,
    'source': source.name,
  };

  BodyMeasurement copyWith({double? weightKg, double? bodyFatPct, double? skeletalMuscleKg, DateTime? measuredAt}) =>
      BodyMeasurement(
        id: id,
        measuredAt: measuredAt ?? this.measuredAt,
        weightKg: weightKg ?? this.weightKg,
        bodyFatPct: bodyFatPct ?? this.bodyFatPct,
        skeletalMuscleKg: skeletalMuscleKg ?? this.skeletalMuscleKg,
        bodyFatMassKg: bodyFatMassKg,
        leanBodyMassKg: leanBodyMassKg,
        totalBodyWaterKg: totalBodyWaterKg,
        proteinKg: proteinKg,
        mineralKg: mineralKg,
        boneMassKg: boneMassKg,
        visceralFatLevel: visceralFatLevel,
        bmrKcal: bmrKcal,
        inbodyScore: inbodyScore,
        externalKey: externalKey,
        source: source,
        importBatchId: importBatchId,
      );

  /// 같은 값에 새 id 를 붙인 복사본(삭제 되돌리기용).
  BodyMeasurement withId(String newId) => BodyMeasurement(
    id: newId,
    measuredAt: measuredAt,
    weightKg: weightKg,
    bodyFatPct: bodyFatPct,
    skeletalMuscleKg: skeletalMuscleKg,
    bodyFatMassKg: bodyFatMassKg,
    leanBodyMassKg: leanBodyMassKg,
    totalBodyWaterKg: totalBodyWaterKg,
    proteinKg: proteinKg,
    mineralKg: mineralKg,
    boneMassKg: boneMassKg,
    visceralFatLevel: visceralFatLevel,
    bmrKcal: bmrKcal,
    inbodyScore: inbodyScore,
    externalKey: externalKey,
    source: source,
    importBatchId: importBatchId,
  );
}

// ---------- body OCR (v2.0 body-composition.md §4.1) ----------

/// 결과지 한 항목: 값·원문 줄·신뢰도. HIGH 가 아니면(모르는 값 포함) 조심 쪽인 LOW 로 본다.
class OcrField {
  final double value;
  final String? raw;
  final bool high;
  const OcrField({required this.value, this.raw, this.high = true});

  factory OcrField.fromJson(Map<String, Object?> j) =>
      OcrField(value: _num(j['value'])!, raw: j['raw'] as String?, high: j['confidence'] == 'HIGH');
}

class OcrWarning {
  final String code;
  final String message;
  const OcrWarning({required this.code, this.message = ''});
}

/// `POST /v1/body/ocr/parse` 응답. fields 키는 BodyMeasurement 필드 이름(모르는 키는 무시).
class BodyOcrResult {
  final Map<String, OcrField> fields;
  final DateTime? measuredAt;
  final double? bmi;
  final List<OcrWarning> warnings;
  const BodyOcrResult({this.fields = const {}, this.measuredAt, this.bmi, this.warnings = const []});

  bool get nothingFound => fields.isEmpty;

  factory BodyOcrResult.fromJson(Map<String, Object?> j) {
    final out = <String, OcrField>{};
    final f = j['fields'];
    if (f is Map) {
      for (final e in f.entries) {
        final v = e.value;
        if (e.key is! String || v is! Map || v['value'] is! num) continue;
        out[e.key as String] = OcrField.fromJson(v.cast<String, Object?>());
      }
    }
    DateTime? at;
    try {
      at = _dt(j['measuredAt']);
    } catch (_) {}
    return BodyOcrResult(
      fields: out,
      measuredAt: at,
      bmi: j['bmi'] is num ? (j['bmi'] as num).toDouble() : null,
      warnings: [
        for (final w in (j['warnings'] as List? ?? const []))
          if (w is Map) OcrWarning(code: '${w['code']}', message: '${w['message'] ?? ''}'),
      ],
    );
  }
}

// ---------- sync ----------

class Change {
  final SyncEntity entity;
  final String id;
  final ChangeOp op;
  final String? parentId;
  final Map<String, Object?>? payload;
  final DateTime clientUpdatedAt;
  final int? serverSeq;
  const Change({
    required this.entity,
    required this.id,
    required this.op,
    this.parentId,
    this.payload,
    required this.clientUpdatedAt,
    this.serverSeq,
  });

  factory Change.fromJson(Map<String, Object?> j) => Change(
    entity: _enumByName(SyncEntity.values, j['entity']),
    id: j['id'] as String,
    op: _enumByName(ChangeOp.values, j['op']),
    parentId: j['parentId'] as String?,
    payload: (j['payload'] as Map?)?.cast<String, Object?>(),
    clientUpdatedAt: _dt(j['clientUpdatedAt'])!,
    serverSeq: j['serverSeq'] as int?,
  );
  Map<String, Object?> toJson() => _compact({
    'entity': entity.name,
    'id': id,
    'op': op.name,
    'parentId': parentId,
    'payload': op == ChangeOp.DELETE ? null : payload,
    'clientUpdatedAt': _iso(clientUpdatedAt),
  });
}

class ChangeResult {
  final String id;
  final ChangeStatus status;
  final String? code;
  final Change? server;

  /// 합쳐진 종목 id 로 올린 기록을 서버가 대상 id 로 바꿔 저장했을 때의 저장된 종목 id.
  final String? exerciseId;
  const ChangeResult({required this.id, required this.status, this.code, this.server, this.exerciseId});
  factory ChangeResult.fromJson(Map<String, Object?> j) => ChangeResult(
    id: j['id'] as String,
    status: _enumByName(ChangeStatus.values, j['status']),
    code: j['code'] as String?,
    server: j['server'] == null ? null : Change.fromJson((j['server'] as Map).cast()),
    exerciseId: j['exerciseId'] as String?,
  );
}

class PullResult {
  final List<Change> changes;
  final int nextSince;
  final bool hasMore;
  const PullResult({required this.changes, required this.nextSince, required this.hasMore});
  factory PullResult.fromJson(Map<String, Object?> j) => PullResult(
    // 이 앱 버전이 모르는 entity(서버가 먼저 새 종류를 추가한 경우)는 건너뛴다. 한 줄 때문에 동기화 전체가 멈추지 않게.
    changes: [
      for (final c in (j['changes'] as List))
        if (SyncEntity.values.any((e) => e.name == (c as Map)['entity'])) Change.fromJson((c as Map).cast()),
    ],
    nextSince: j['nextSince'] as int,
    hasMore: j['hasMore'] as bool,
  );
}
