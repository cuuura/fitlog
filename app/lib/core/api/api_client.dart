import 'package:dio/dio.dart';

import '../integrity/integrity.dart';
import 'ai_dto.dart';
import 'ai_prompt_dto.dart';
import 'analysis_dto.dart';
import 'csv_import_dto.dart';
import 'dto.dart';
import 'history_dto.dart';
import 'merge_dto.dart';
import 'muscle_fatigue_dto.dart';
import 'place_dto.dart';
import 'program_dto.dart';
import 'stats_dto.dart';
import 'trainer_dto.dart';

/// 계약의 에러 형식 `{ "error": { code, message, field } }`.
class ApiException implements Exception {
  final int? statusCode;

  /// VALIDATION_FAILED, UNAUTHENTICATED, FORBIDDEN, NOT_FOUND, CONFLICT, RATE_LIMITED, PARENT_MISSING.
  /// 네트워크 오류면 `NETWORK`.
  final String code;
  final String message;
  final String? field;

  /// v0.2 프로그램 검증 실패: JSON 포인터 경로별 메시지.
  final List<({String path, String message})> details;

  /// 429 RATE_LIMITED의 Retry-After(초). 없거나 다른 오류면 null.
  final Duration? retryAfter;
  const ApiException({
    this.statusCode,
    required this.code,
    required this.message,
    this.field,
    this.details = const [],
    this.retryAfter,
  });

  /// 서버가 응답했지만 앱 DTO로 읽을 수 없을 때의 [code].
  static const badResponseCode = 'BAD_RESPONSE';

  bool get isNetwork => code == 'NETWORK';
  bool get isBadResponse => code == badResponseCode;
  bool get isUnauthenticated => statusCode == 401;
  bool get isRateLimited => statusCode == 429 || code == 'RATE_LIMITED';

  static Duration? _retryAfter(Response res) {
    final v = res.headers.value('retry-after');
    final s = v == null ? null : int.tryParse(v.trim());
    return s == null ? null : Duration(seconds: s);
  }

  factory ApiException.fromDio(DioException e) {
    final res = e.response;
    if (res == null) {
      return ApiException(code: 'NETWORK', message: e.message ?? e.type.name);
    }
    final data = res.data;
    if (data is Map && data['error'] is Map) {
      final err = (data['error'] as Map).cast<String, Object?>();
      return ApiException(
        statusCode: res.statusCode,
        code: err['code'] as String? ?? 'UNKNOWN',
        message: err['message'] as String? ?? '',
        field: err['field'] as String?,
        retryAfter: _retryAfter(res),
        details: [
          for (final d in (err['details'] as List? ?? const []))
            (path: (d as Map)['path'] as String? ?? '', message: d['message'] as String? ?? ''),
        ],
      );
    }
    return ApiException(
      statusCode: res.statusCode,
      code: res.statusCode == 429 ? 'RATE_LIMITED' : 'HTTP_${res.statusCode}',
      message: res.statusMessage ?? '',
      retryAfter: _retryAfter(res),
    );
  }

  @override
  String toString() => 'ApiException($statusCode $code: $message${field == null ? '' : ' @$field'})';
}

/// openapi.yaml 엔드포인트를 손으로 옮긴 클라이언트.
/// 인증 헤더와 토큰 갱신은 [Dio] 인터셉터(core/auth)가 붙인다. 이 클래스는 상태가 없다.
class ApiClient {
  final Dio dio;

  /// v1.0: 인증 요청에 붙일 Play Integrity 토큰(contracts/v1.0/security.md).
  final IntegrityTokenSource integrity;
  ApiClient(this.dio, {this.integrity = const NoIntegrity()});

  /// v2.0 트레이너가 회원 [memberId] 의 데이터를 보는 클라이언트. 같은 메서드를 그대로 부르되
  /// 회원 경로(프로그램·인스턴스·세션·신체·통계·분석)가 `/v1/trainer/members/{m}/…` 로 바뀐다
  /// (contracts/v2.0/trainer.md 3.3~3.4: 기존 경로를 트레이너 접두사로 그대로 노출). 인증·재시도 인터셉터는 그대로 쓴다.
  ApiClient forMember(String memberId) {
    final d = dio.clone();
    d.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (o, h) {
          o.path = memberScopedPath(o.path, memberId);
          h.next(o);
        },
      ),
    );
    return ApiClient(d, integrity: integrity);
  }

  /// [forMember] 가 바꾸는 경로 규칙. 해당 없는 경로는 그대로.
  static String memberScopedPath(String path, String memberId) {
    const roots = ['/v1/programs', '/v1/program-instances', '/v1/sessions', '/v1/body/measurements', '/v1/stats/', '/v1/analysis/', '/v1/recommendations/'];
    for (final r in roots) {
      if (path == r || path.startsWith(r.endsWith('/') ? r : '$r/') || path.startsWith('$r?')) {
        return '/v1/trainer/members/$memberId${path.substring('/v1'.length)}';
      }
    }
    return path;
  }

  Future<Options> _integrityOptions(String bodyToken) async {
    final t = await integrity.token(integrityRequestHash(bodyToken));
    return Options(headers: {integrityHeader: ?t});
  }

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } on TypeError catch (e) {
      // 응답이 DTO와 안 맞을 때(필드 누락·타입 다름). 화면이 '로딩 중'에 멈추지 않게 같은 오류 형식으로 올린다.
      throw ApiException(code: ApiException.badResponseCode, message: e.toString());
    } on FormatException catch (e) {
      throw ApiException(code: ApiException.badResponseCode, message: e.message);
    }
  }

  Map<String, Object?> _map(Response r) => (r.data as Map).cast<String, Object?>();
  List<Map<String, Object?>> _list(Response r) => [for (final e in r.data as List) (e as Map).cast<String, Object?>()];

  // auth (security: [])
  Future<AuthTokens> authGoogle(String idToken) => _call(
    () async => AuthTokens.fromJson(
      _map(await dio.post('/v1/auth/google', data: {'idToken': idToken}, options: await _integrityOptions(idToken))),
    ),
  );
  /// [timeout]: 무료 서버가 잠에서 깨는 동안(최대 1분) 기다릴 수 있게 응답 대기 시간을 늘린다.
  Future<AuthMethods> authMethods({Duration? timeout}) => _call(
    () async => AuthMethods.fromJson(
      _map(await dio.get('/v1/auth/methods', options: timeout == null ? null : Options(receiveTimeout: timeout))),
    ),
  );
  Future<AuthTokens> authPasswordLogin(String username, String password) => _call(
    () async => AuthTokens.fromJson(
      _map(
        await dio.post(
          '/v1/auth/password/login',
          data: {'username': username, 'password': password},
          options: await _integrityOptions(username),
        ),
      ),
    ),
  );
  Future<AuthTokens> authPasswordRegister(String username, String password, String signupCode, {String? displayName}) =>
      _call(
        () async => AuthTokens.fromJson(
          _map(
            await dio.post(
              '/v1/auth/password/register',
              data: {
                'username': username,
                'password': password,
                'signupCode': signupCode,
                if (displayName != null && displayName.isNotEmpty) 'displayName': displayName,
              },
              options: await _integrityOptions(username),
            ),
          ),
        ),
      );
  Future<AuthTokens> authRefresh(String refreshToken) => _call(
    () async => AuthTokens.fromJson(
      _map(
        await dio.post(
          '/v1/auth/refresh',
          data: {'refreshToken': refreshToken},
          options: await _integrityOptions(refreshToken),
        ),
      ),
    ),
  );
  Future<void> authLogout(String refreshToken) =>
      _call(() async => dio.post('/v1/auth/logout', data: {'refreshToken': refreshToken}));

  // account
  Future<Me> getMe() => _call(() async => Me.fromJson(_map(await dio.get('/v1/me'))));
  /// 이름 바꾸기. 앞뒤 공백은 서버도 지우지만 보내기 전에 한 번 지운다.
  Future<Me> patchMe({required String displayName}) =>
      _call(() async => Me.fromJson(_map(await dio.patch('/v1/me', data: {'displayName': displayName.trim()}))));

  /// 비밀번호 변경. 서버가 리프레시 토큰을 모두 폐기하고 새 토큰을 준다(호출한 쪽이 저장한다).
  Future<AuthTokens> changePassword(String currentPassword, String newPassword) => _call(
    () async => AuthTokens.fromJson(
      _map(await dio.post('/v1/me/password', data: {'currentPassword': currentPassword, 'newPassword': newPassword})),
    ),
  );

  // admin (관리자만, 아니면 403)
  Future<List<AdminUser>> adminListUsers({String query = '', int limit = 200}) => _call(
    () async => [
      for (final j in ((_map(
                await dio.get(
                  '/v1/admin/users',
                  queryParameters: {if (query.trim().isNotEmpty) 'query': query.trim(), 'limit': limit},
                ),
              )['items']
              as List?) ??
          const []))
        AdminUser.fromJson((j as Map).cast<String, Object?>()),
    ],
  );
  Future<AdminCredential> adminCreateUser({required String username, String? displayName, String? password}) => _call(
    () async => AdminCredential.fromJson(
      _map(
        await dio.post(
          '/v1/admin/users',
          data: {
            'username': username.trim(),
            if (displayName != null && displayName.trim().isNotEmpty) 'displayName': displayName.trim(),
            if (password != null && password.isNotEmpty) 'password': password,
          },
        ),
      ),
    ),
  );

  /// 키를 준 것만 바꾼다.
  Future<AdminUser> adminPatchUser(
    String id, {
    String? displayName,
    String? username,
    bool? disabled,
    bool? isAdmin,
  }) => _call(
    () async => AdminUser.fromJson(
      _map(
        await dio.patch(
          '/v1/admin/users/$id',
          data: {'displayName': ?displayName?.trim(), 'username': ?username?.trim(), 'disabled': ?disabled, 'isAdmin': ?isAdmin},
        ),
      ),
    ),
  );
  Future<AdminCredential> adminResetPassword(String id, {String? password}) => _call(
    () async => AdminCredential.fromJson(
      _map(
        await dio.post(
          '/v1/admin/users/$id/password-reset',
          data: {if (password != null && password.isNotEmpty) 'password': password},
        ),
      ),
    ),
  );
  Future<void> adminDeleteUser(String id) => _call(() async => dio.delete('/v1/admin/users/$id'));

  Future<void> deleteMe() => _call(() async => dio.delete('/v1/me'));
  Future<Settings> getSettings() => _call(() async => Settings.fromJson(_map(await dio.get('/v1/me/settings'))));
  Future<Settings> putSettings(Settings s) =>
      _call(() async => Settings.fromJson(_map(await dio.put('/v1/me/settings', data: s.toPutJson()))));
  /// 운동별 단위 merge-patch. [unit]이 null이면 키를 지운다(= 기본 KG).
  Future<Settings> putExerciseUnit(String exerciseId, WeightUnit? unit) => _call(
    () async => Settings.fromJson(
      _map(await dio.put('/v1/me/settings', data: {'exerciseUnits': {exerciseId: unit?.name}})),
    ),
  );
  /// 종목별 중량 단계 merge-patch. [profile]이 null이면 그 종목 프로필을 지운다.
  Future<Settings> putExerciseWeightStep(String exerciseId, WeightStepProfile? profile) => _call(
    () async => Settings.fromJson(
      _map(
        await dio.put(
          '/v1/me/settings',
          data: {
            'exerciseWeightSteps': {exerciseId: profile?.toJson()},
          },
        ),
      ),
    ),
  );
  /// v1.2 기구 4단계: 종목별 기준 기구 merge-patch. [machineId]가 null이면 그 종목 지정을 푼다.
  Future<Settings> putBaseMachine(String exerciseId, String? machineId) => _call(
    () async => Settings.fromJson(
      _map(
        await dio.put(
          '/v1/me/settings',
          data: {
            'baseMachine': {exerciseId: machineId},
          },
        ),
      ),
    ),
  );
  /// 종목별 무게 의미 merge-patch. [meaning]은 'PER_HAND'|'ASSISTED'|'NORMAL', null이면 덮어쓰기를 지운다(= 종목 기본값).
  Future<Settings> putExerciseWeightMeaning(String exerciseId, String? meaning) => _call(
    () async => Settings.fromJson(
      _map(
        await dio.put(
          '/v1/me/settings',
          data: {
            'exerciseWeightMeanings': {exerciseId: meaning},
          },
        ),
      ),
    ),
  );
  Future<List<Consent>> getConsents() =>
      _call(() async => [for (final j in _list(await dio.get('/v1/me/consents'))) Consent.fromJson(j)]);
  Future<Consent> postConsent(ConsentInput c) =>
      _call(() async => Consent.fromJson(_map(await dio.post('/v1/me/consents', data: c.toJson()))));

  // exercise
  Future<List<Exercise>> getExercises({String? q, Muscle? muscle, ExerciseType? type, String? locationId}) => _call(
    () async => [
      for (final j in _list(
        await dio.get(
          '/v1/exercises',
          queryParameters: {'q': ?q, 'muscle': ?muscle?.name, 'type': ?type?.name, 'locationId': ?locationId},
        ),
      ))
        Exercise.fromJson(j),
    ],
  );
  Future<Exercise> postExercise(ExerciseInput e) =>
      _call(() async => Exercise.fromJson(_map(await dio.post('/v1/exercises', data: e.toJson()))));
  Future<Exercise> putExercise(ExerciseInput e) =>
      _call(() async => Exercise.fromJson(_map(await dio.put('/v1/exercises/${e.id}', data: e.toJson()))));
  Future<void> deleteExercise(String id) => _call(() async => dio.delete('/v1/exercises/$id'));
  Future<LastSets?> getLastSets(String exerciseId) => _call(() async {
    try {
      return LastSets.fromJson(_map(await dio.get('/v1/exercises/$exerciseId/last')));
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  });

  // session
  Future<List<SessionSummary>> getSessions({DateTime? before, int limit = 20}) => _call(
    () async => [
      for (final j in _list(
        await dio.get('/v1/sessions', queryParameters: {'before': ?before?.toUtc().toIso8601String(), 'limit': limit}),
      ))
        SessionSummary.fromJson(j),
    ],
  );
  Future<Session> getSession(String id) => _call(() async => Session.fromJson(_map(await dio.get('/v1/sessions/$id'))));
  Future<Session> putSession(Session s) =>
      _call(() async => Session.fromJson(_map(await dio.put('/v1/sessions/${s.id}', data: s.toJson()))));
  Future<void> deleteSession(String id) => _call(() async => dio.delete('/v1/sessions/$id'));

  // body
  Future<List<BodyMeasurement>> getMeasurements({DateTime? from, DateTime? to}) => _call(
    () async => [
      for (final j in _list(
        await dio.get(
          '/v1/body/measurements',
          queryParameters: {'from': ?from?.toUtc().toIso8601String(), 'to': ?to?.toUtc().toIso8601String()},
        ),
      ))
        BodyMeasurement.fromJson(j),
    ],
  );
  Future<BodyMeasurement> postMeasurement(BodyMeasurement m) =>
      _call(() async => BodyMeasurement.fromJson(_map(await dio.post('/v1/body/measurements', data: m.toJson()))));
  Future<void> deleteMeasurement(String id) => _call(() async => dio.delete('/v1/body/measurements/$id'));

  /// v2.0 결과지 글자 해석(body-composition.md §4.1). 인식한 글자만 보낸다(사진은 보내지 않음).
  Future<BodyOcrResult> parseBodyOcr(String text, {List<String>? lines, String locale = 'ko'}) => _call(
    () async => BodyOcrResult.fromJson(
      _map(await dio.post('/v1/body/ocr/parse', data: {'text': text, 'lines': ?lines, 'locale': locale})),
    ),
  );

  // sync
  Future<List<ChangeResult>> syncPush(List<Change> changes) {
    assert(changes.length <= 200, 'push는 최대 200개');
    return _call(() async {
      final r = _map(
        await dio.post(
          '/v1/sync/push',
          data: {
            'changes': [for (final c in changes) c.toJson()],
          },
        ),
      );
      return [for (final j in (r['results'] as List? ?? const [])) ChangeResult.fromJson((j as Map).cast())];
    });
  }

  Future<PullResult> syncPull(int since) =>
      _call(() async => PullResult.fromJson(_map(await dio.get('/v1/sync/pull', queryParameters: {'since': since}))));

  // ---------- v0.2: 프로그램 ----------

  Future<List<ProgramSummary>> getPrograms({ProgramListSource? source}) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/programs', queryParameters: {'source': ?source?.name})))
        ProgramSummary.fromJson(j),
    ],
  );
  Future<Program> getProgram(String id) => _call(() async => Program.fromJson(_map(await dio.get('/v1/programs/$id'))));
  Future<Program> postProgram(String id, Map<String, Object?> definition) => _call(
    () async => Program.fromJson(_map(await dio.post('/v1/programs', data: {'id': id, 'definition': definition}))),
  );

  /// 저장 없이 검증. 실패면 ApiException(VALIDATION_FAILED, details).
  Future<Program> validateProgram(Map<String, Object?> definition) =>
      _call(() async => Program.fromJson(_map(await dio.post('/v1/programs/validate', data: definition))));

  /// v1.2: 내 프로그램 고치기. 응답에 activeInstanceIds가 있다.
  Future<Program> putProgram(String id, {String? name, required Map<String, Object?> definition}) => _call(
    () async => Program.fromJson(
      _map(await dio.put('/v1/programs/$id', data: {'name': ?name, 'definition': definition})),
    ),
  );

  /// v1.2: 진행 중 인스턴스의 정의 교체(다음 회차부터). 빠진 시작 값이 있으면 400 details `/tm/<key>`·`/working/<key>`.
  Future<Instance> putInstanceDefinition(
    String instanceId,
    Map<String, Object?> definition, {
    Map<String, double> tm = const {},
    Map<String, double> working = const {},
  }) => _call(
    () async => Instance.fromJson(
      _map(
        await dio.put(
          '/v1/program-instances/$instanceId/definition',
          data: {'definition': definition, if (tm.isNotEmpty) 'tm': tm, if (working.isNotEmpty) 'working': working},
        ),
      ),
    ),
  );
  Future<void> deleteProgram(String id) => _call(() async => dio.delete('/v1/programs/$id'));

  // ---------- v1.2 이력: 프로그램 revision·인스턴스 변경 ----------

  /// 최신 먼저(최대 100). 옛 서버는 404.
  Future<List<ProgramRevisionEntry>> getProgramRevisions(String programId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/programs/$programId/revisions'))) ?ProgramRevisionEntry.tryParse(j),
    ],
  );

  /// 한 버전(definition 포함).
  Future<ProgramRevisionEntry> getProgramRevision(String programId, int revision) => _call(() async {
    final e = ProgramRevisionEntry.tryParse(_map(await dio.get('/v1/programs/$programId/revisions/$revision')));
    if (e == null) throw const FormatException('revision');
    return e;
  });

  /// 그 버전 정의로 새 revision을 만든다. 현재 revision이 다르면 409 CONFLICT.
  Future<void> restoreProgramRevision(
    String programId,
    int revision, {
    bool applyToInstances = false,
    int? expectedRevision,
  }) => _call(
    () async => dio.post(
      '/v1/programs/$programId/revisions/$revision/restore',
      data: {'applyToInstances': applyToInstances, 'expectedRevision': ?expectedRevision},
    ),
  );

  /// 최신 먼저(최대 100).
  Future<List<InstanceChange>> getInstanceChanges(String instanceId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/program-instances/$instanceId/changes'))) ?InstanceChange.tryParse(j),
    ],
  );

  /// 변경 하나를 되돌린다. 서버 안내 문구(message)가 있으면 돌려준다.
  Future<String?> revertInstanceChange(String instanceId, String changeId) => _call(() async {
    final r = await dio.post('/v1/program-instances/$instanceId/changes/$changeId/revert');
    final d = r.data;
    return d is Map && d['message'] is String ? d['message'] as String : null;
  });
  Future<List<SuggestItem>> suggest(String programId) => _call(
    () async => [for (final j in _list(await dio.get('/v1/programs/$programId/suggest'))) ?SuggestItem.tryParse(j)],
  );

  /// v1.2: 다른 종목에서 유추할 기준 후보.
  Future<List<InferenceCandidate>> inferenceCandidates(String exerciseId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/exercises/$exerciseId/inference-candidates'))) InferenceCandidate.fromJson(j),
    ],
  );

  /// v1.1: 시작 전 미리 계산(저장 안 함).
  Future<StartPreview> previewStart(String programId, StartPreviewRequest r) => _call(
    () async => StartPreview.fromJson(_map(await dio.post('/v1/programs/$programId/preview', data: r.toJson()))),
  );

  // ---------- v0.2: 인스턴스 ----------

  Future<List<Instance>> getInstances({InstanceStatus? status}) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/program-instances', queryParameters: {'status': ?status?.name})))
        Instance.fromJson(j),
    ],
  );
  Future<Instance> getInstance(String id) =>
      _call(() async => Instance.fromJson(_map(await dio.get('/v1/program-instances/$id'))));
  Future<Instance> startInstance(StartInstance s) =>
      _call(() async => Instance.fromJson(_map(await dio.post('/v1/program-instances', data: s.toJson()))));
  Future<Instance> patchInstance(String id, InstancePatch p) =>
      _call(() async => Instance.fromJson(_map(await dio.patch('/v1/program-instances/$id', data: p.toJson()))));
  Future<void> deleteInstance(String id) => _call(() async => dio.delete('/v1/program-instances/$id'));
  Future<List<PlannedWorkout>> getPlan(String instanceId, {int count = 3}) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/program-instances/$instanceId/plan', queryParameters: {'count': count})))
        PlannedWorkout.fromJson(j),
    ],
  );
  /// v1.5 plan-move.md: 프로그램 회차 하나의 예정 날짜를 [date]로 옮긴다(웹 전용 사용).
  Future<PlannedWorkout> movePlanDate(String instanceId, int planSeq, DateTime date) => _call(
    () async => PlannedWorkout.fromJson(
      _map(await dio.put('/v1/program-instances/$instanceId/plan/$planSeq/date', data: {'date': formatDate(date)})),
    ),
  );

  /// v1.5: 옮긴 날짜를 되돌린다(옮기지 않았어도 성공).
  Future<void> clearPlanDate(String instanceId, int planSeq) =>
      _call(() async => dio.delete('/v1/program-instances/$instanceId/plan/$planSeq/date'));

  Future<Instance> skip(String instanceId, int planSeq) => _call(
    () async =>
        Instance.fromJson(_map(await dio.post('/v1/program-instances/$instanceId/skip', data: {'planSeq': planSeq}))),
  );
  Future<Instance> swapLift(String instanceId, String liftKey, String exerciseId, {double? working}) => _call(
    () async => Instance.fromJson(
      _map(
        await dio.post(
          '/v1/program-instances/$instanceId/swap',
          data: {'liftKey': liftKey, 'exerciseId': exerciseId, 'working': ?working},
        ),
      ),
    ),
  );

  /// v1.2 3차: 슬롯 후보(장소 필터·최근 한 것 먼저는 서버가 한다).
  Future<List<SlotCandidate>> getSlotCandidates(String instanceId, String liftKey, {String? locationId}) => _call(
    () async {
      final r = _map(
        await dio.get(
          '/v1/program-instances/$instanceId/slot-candidates',
          queryParameters: {'liftKey': liftKey, 'locationId': ?locationId},
        ),
      );
      return [for (final j in (r['items'] as List? ?? const [])) SlotCandidate.fromJson((j as Map).cast())];
    },
  );
  Future<Map<String, List<int>>> putDayOrder(String instanceId, String dayKey, List<int> order) => _call(() async {
    final r = _map(
      await dio.put('/v1/program-instances/$instanceId/day-order', data: {'dayKey': dayKey, 'order': order}),
    );
    return {
      for (final e in ((r['dayOrder'] as Map?) ?? const {}).entries)
        e.key as String: [for (final i in (e.value as List)) (i as num).toInt()],
    };
  });
  Future<List<Accessory>> getAccessories(String instanceId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/program-instances/$instanceId/accessories'))) Accessory.fromJson(j),
    ],
  );
  Future<List<Accessory>> putAccessories(String instanceId, List<Accessory> list) => _call(
    () async => [
      for (final j in _list(
        await dio.put('/v1/program-instances/$instanceId/accessories', data: [for (final a in list) a.toJson()]),
      ))
        Accessory.fromJson(j),
    ],
  );

  // ---------- v0.2: 기록 ----------

  Future<ExerciseRecords> getRecords(String exerciseId, {String? machineId}) => _call(
    () async => ExerciseRecords.fromJson(
      _map(await dio.get('/v1/exercises/$exerciseId/records', queryParameters: {'machineId': ?machineId})),
    ),
  );
  Future<List<OneRmMeasurement>> getOneRms(String exerciseId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/exercises/$exerciseId/one-rm'))) OneRmMeasurement.fromJson(j),
    ],
  );
  Future<OneRmMeasurement> postOneRm(String exerciseId, OneRmMeasurement m) => _call(
    () async => OneRmMeasurement.fromJson(_map(await dio.post('/v1/exercises/$exerciseId/one-rm', data: m.toJson()))),
  );
  Future<void> deleteOneRm(String id) => _call(() async => dio.delete('/v1/one-rm/$id'));

  /// v1.0: 이 종목 1RM으로 TM을 바꿀 만한 진행 중 인스턴스(body-strength.md §4). oneRmKg 없으면 서버의 현재 1RM.
  Future<TmSuggestions> getTmSuggestions(String exerciseId, {double? oneRmKg}) => _call(
    () async => TmSuggestions.fromJson(
      _map(
        await dio.get(
          '/v1/program-instances/tm-suggestions',
          queryParameters: {'exerciseId': exerciseId, 'oneRmKg': ?oneRmKg},
        ),
      ),
    ),
  );

  // ---------- v0.3: 가져오기 ----------

  /// 공개 스키마 주소(프롬프트 복사용, 인증 없음).
  String get importSchemaUrl => '${dio.options.baseUrl}/v1/public/schema/import.json';
  String get programSchemaUrl => '${dio.options.baseUrl}/v1/public/schema/program.json';

  /// 저장 없이 검증·충돌 탐지. 스키마 위반이면 ApiException(VALIDATION_FAILED, details).
  Future<ImportPreview> previewImport(ImportRequest r) =>
      _call(() async => ImportPreview.fromJson(_map(await dio.post('/v1/imports/preview', data: r.toJson()))));

  /// 저장 시도. 201/200이면 saved, 409(CONFLICT_UNRESOLVED)면 needsResolution.
  Future<ImportOutcome> submitImport(ImportRequest r) => _call(() async {
    try {
      return ImportOutcome.saved(ImportBatch.fromJson(_map(await dio.post('/v1/imports', data: r.toJson()))));
    } on DioException catch (e) {
      final res = e.response;
      if (res?.statusCode == 409 && res!.data is Map && (res.data as Map).containsKey('conflicts')) {
        return ImportOutcome.needsResolution(ImportPreview.fromJson((res.data as Map).cast()));
      }
      rethrow;
    }
  });
  Future<List<ImportBatch>> getImports({DateTime? before, int limit = 20}) => _call(
    () async => [
      for (final j in _list(
        await dio.get('/v1/imports', queryParameters: {'before': ?before?.toUtc().toIso8601String(), 'limit': limit}),
      ))
        ImportBatch.fromJson(j),
    ],
  );
  Future<ImportBatchDetail> getImport(String id) =>
      _call(() async => ImportBatchDetail.fromJson(_map(await dio.get('/v1/imports/$id'))));
  Future<ImportBatch> revertImport(String id) =>
      _call(() async => ImportBatch.fromJson(_map(await dio.post('/v1/imports/$id/revert'))));

  // ---------- v0.3: 삭제 요청 ----------

  Future<List<DeletionRequest>> getDeletionRequests({DeletionStatus? status}) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/deletion-requests', queryParameters: {'status': ?status?.name})))
        DeletionRequest.fromJson(j),
    ],
  );
  Future<int> getPendingDeletionCount() =>
      _call(() async => (_map(await dio.get('/v1/deletion-requests/count'))['pending'] as num).toInt());

  /// 409 이미 결정됨, 410 GONE(만료)은 ApiException.
  Future<DeletionRequest> approveDeletion(String id) =>
      _call(() async => DeletionRequest.fromJson(_map(await dio.post('/v1/deletion-requests/$id/approve'))));
  Future<DeletionRequest> rejectDeletion(String id) =>
      _call(() async => DeletionRequest.fromJson(_map(await dio.post('/v1/deletion-requests/$id/reject'))));

  // ---------- v1.2: 종목 합치기(stage5-merge.md 4절). 400 TYPE_MISMATCH · 409 SESSION_IN_PROGRESS · 410 되돌리기 만료 ----------

  Map<String, Object?> _mergeBody(String intoId, MergeMachine? machine) => {
    'intoExerciseId': intoId,
    if (machine != null) 'machine': machine.toJson(),
  };

  Future<MergePreview> previewExerciseMerge(String fromId, String intoId, {MergeMachine? machine}) => _call(
    () async => MergePreview.fromJson(
      _map(await dio.post('/v1/exercises/$fromId/merge/preview', data: _mergeBody(intoId, machine))),
    ),
  );
  Future<ExerciseMerge> mergeExercise(String fromId, String intoId, {MergeMachine? machine}) => _call(
    () async =>
        ExerciseMerge.fromJson(_map(await dio.post('/v1/exercises/$fromId/merge', data: _mergeBody(intoId, machine)))),
  );
  Future<MergeUndoResult> undoExerciseMerge(String id) =>
      _call(() async => MergeUndoResult.fromJson(_map(await dio.post('/v1/exercise-merges/$id/undo'))));
  Future<List<ExerciseMerge>> getExerciseMerges({MergeStatus? status}) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/exercise-merges', queryParameters: {'status': ?status?.name})))
        ExerciseMerge.fromJson(j),
    ],
  );
  Future<ExerciseMerge> approveExerciseMerge(String id) =>
      _call(() async => ExerciseMerge.fromJson(_map(await dio.post('/v1/exercise-merges/$id/approve'))));
  Future<ExerciseMerge> rejectExerciseMerge(String id) =>
      _call(() async => ExerciseMerge.fromJson(_map(await dio.post('/v1/exercise-merges/$id/reject'))));

  // ---------- v0.3: AI 연결 ----------

  Future<List<AiConnection>> getAiConnections() =>
      _call(() async => [for (final j in _list(await dio.get('/v1/me/ai-connections'))) AiConnection.fromJson(j)]);
  Future<void> deleteAiConnection(String id) => _call(() async => dio.delete('/v1/me/ai-connections/$id'));
  Future<McpInfo> getMcpInfo() => _call(() async => McpInfo.fromJson(_map(await dio.get('/v1/mcp-info'))));

  // ---------- v0.3: 내보내기 ----------

  /// 가져오기 묶음 형식 JSON 원문.
  Future<String> exportJson() => _call(() async {
    final r = await dio.get<String>('/v1/export.json', options: Options(responseType: ResponseType.plain));
    return r.data ?? '';
  });

  /// CSV 원문. 디코딩 과정에서 BOM이 빠지므로 다시 붙인다(엑셀 한글 깨짐 방지).
  Future<String> exportCsv(CsvKind kind) => _call(() async {
    final r = await dio.get<String>(
      '/v1/export.csv',
      queryParameters: {'kind': kind.name},
      options: Options(responseType: ResponseType.plain),
    );
    final text = r.data ?? '';
    return text.startsWith('\uFEFF') ? text : '\uFEFF$text';
  });

  // ---------- v1.0: 그래프(STA-4) ----------

  Future<ExerciseProgress> getProgress(String exerciseId, {DateTime? from, DateTime? to, int? limit, String? machineId}) => _call(
    () async => ExerciseProgress.fromJson(
      _map(
        await dio.get(
          '/v1/exercises/$exerciseId/progress',
          queryParameters: {
            'from': ?from?.toUtc().toIso8601String(),
            'to': ?to?.toUtc().toIso8601String(),
            'limit': ?limit,
            'machineId': ?machineId,
          },
        ),
      ),
    ),
  );
  Future<SessionComparison> getComparison(String sessionId) =>
      _call(() async => SessionComparison.fromJson(_map(await dio.get('/v1/sessions/$sessionId/comparison'))));

  // ---------- v1.1: 집계·장소·보조운동 추천 (contracts/v1.1/analysis.md) ----------

  Future<WeeklyVolume> getWeeklyVolume({int weeks = 8, String? tz}) => _call(
    () async => WeeklyVolume.fromJson(
      _map(await dio.get('/v1/stats/weekly-volume', queryParameters: {'weeks': weeks, 'tz': ?tz})),
    ),
  );
  /// v1.5 부위별 피로도(웹 이번 주 화면의 "겹침" 경고용). 기존 서버 엔드포인트를 읽기만 한다.
  Future<MuscleFatigueResult> getMuscleFatigue({String? tz}) => _call(
    () async => MuscleFatigueResult.fromJson(_map(await dio.get('/v1/analysis/muscle-fatigue', queryParameters: {'tz': ?tz}))),
  );
  Future<PeriodSummary> getSummary(SummaryPeriod period, DateTime date, {String? tz}) => _call(
    () async => PeriodSummary.fromJson(
      _map(
        await dio.get(
          '/v1/stats/summary',
          queryParameters: {'period': period.name, 'date': formatDate(date), 'tz': ?tz},
        ),
      ),
    ),
  );

  Future<List<GymLocation>> getLocations() =>
      _call(() async => [for (final j in _list(await dio.get('/v1/locations'))) GymLocation.fromJson(j)]);
  /// 새 장소: 기구·장소 정보는 있을 때만 보낸다.
  Future<GymLocation> postLocation(GymLocation l) => _call(
    () async => GymLocation.fromJson(
      _map(
        await dio.post(
          '/v1/locations',
          data: l.toRequestJson(sendMachines: l.machines.isNotEmpty, sendPlace: l.hasPlace),
        ),
      ),
    ),
  );

  /// 장소 수정: 기구는 보내지 않는다(기구 단위 API가 맡는다). [place]는 사용자가 고친 경우에만 보낸다.
  /// [place]가 빈 맵이면 장소 정보를 지운다.
  Future<GymLocation> putLocation(GymLocation l, {Map<String, Object?>? place, DumbbellRange? dumbbellRange}) => _call(
    () async => GymLocation.fromJson(
      _map(await dio.put('/v1/locations/${l.id}', data: l.toRequestJson(place: place, dumbbellRange: dumbbellRange))),
    ),
  );

  /// 계약 gym-registration-fixes 3-3: 기구 확인 처리. [machineIds]가 null 이면 `{all: true}`.
  Future<void> verifyMachines(String locationId, {List<String>? machineIds}) => _call(
    () async => dio.post(
      '/v1/locations/$locationId/machines/verify',
      data: machineIds == null ? {'all': true} : {'machineIds': machineIds},
    ),
  );

  /// 기구 단위 API(계약 gym-machine-stage1.md 3절).
  Future<GymMachine> postMachine(String locationId, GymMachine m) => _call(
    () async => GymMachine.fromJson(_map(await dio.post('/v1/locations/$locationId/machines', data: m.toJson()))),
  );

  /// [patch]에는 바뀐 필드만 담는다.
  Future<GymMachine> patchMachine(String locationId, String machineId, Map<String, Object?> patch) => _call(
    () async => GymMachine.fromJson(_map(await dio.patch('/v1/locations/$locationId/machines/$machineId', data: patch))),
  );

  Future<void> deleteMachine(String locationId, String machineId) =>
      _call(() async => dio.delete('/v1/locations/$locationId/machines/$machineId'));

  Future<void> deleteLocation(String id) => _call(() async => dio.delete('/v1/locations/$id'));

  /// v1.2 묶음 3: 장소 복제. 본문 {name}.
  Future<GymLocation> copyLocation(String id, String name) => _call(
    () async => GymLocation.fromJson(_map(await dio.post('/v1/locations/$id/copy', data: {'name': name}))),
  );

  /// v1.2 지도: 서버에 카카오 키가 있는지.
  Future<PlacesConfig> getPlacesConfig() =>
      _call(() async => PlacesConfig.fromJson(_map(await dio.get('/v1/places/config'))));

  /// v1.2 지도: 장소 검색 프록시. [query]가 비면 [lat]·[lng] 주변 "헬스장".
  Future<PlaceSearchPage> searchPlaces({String? query, double? lat, double? lng, int? radius, int? page}) => _call(
    () async => PlaceSearchPage.fromJson(
      _map(
        await dio.get(
          '/v1/places/search',
          queryParameters: {
            if (query != null && query.isNotEmpty) 'query': query,
            'lat': ?lat,
            'lng': ?lng,
            'radius': ?radius,
            'page': ?page,
          },
        ),
      ),
    ),
  );

  /// v1.1 FTG-1. 컨디션은 선택. 온라인 전용.
  Future<FatigueResult> getFatigue(String instanceId, {int? sleep, int? energy, int? soreness}) => _call(
    () async => FatigueResult.fromJson(
      _map(
        await dio.get(
          '/v1/program-instances/$instanceId/fatigue',
          queryParameters: {'sleep': ?sleep, 'energy': ?energy, 'soreness': ?soreness},
        ),
      ),
    ),
  );

  /// v1.1 FTG-3. 수락이면 무게를 낮춘 그 회차 계획, 거절이면(204) null.
  Future<PlannedWorkout?> postDeloadToday(String instanceId, int planSeq, bool accept) => _call(() async {
    final r = await dio.post('/v1/program-instances/$instanceId/deload-today', data: {'planSeq': planSeq, 'accept': accept});
    final d = r.data;
    if (r.statusCode == 204 || d is! Map) return null;
    final w = d['workout'];
    return w is Map ? PlannedWorkout.fromJson(w.cast()) : null;
  });

  Future<List<AccessoryRecommendation>> getAccessoryRecommendations({
    required String instanceId,
    String? locationId,
    int limit = 5,
  }) => _call(() async {
    final r = _map(
      await dio.get(
        '/v1/recommendations/accessories',
        queryParameters: {'instanceId': instanceId, 'locationId': ?locationId, 'limit': limit},
      ),
    );
    return [for (final j in (r['items'] as List? ?? const [])) AccessoryRecommendation.fromJson((j as Map).cast())];
  });

  // ---------- v1.2: CSV 가져오기(B3) ----------

  /// CSV를 변환해 미리보기와 확정용 묶음 조각을 받는다. 413(너무 큼)·400(머리글·형식 오류)은 ApiException.
  Future<CsvPreview> previewCsvImport({
    required CsvFormat format,
    required String csv,
    String? weightUnit,
    required String tz,
  }) => _call(
    () async => CsvPreview.fromJson(
      _map(
        await dio.post(
          '/v1/imports/csv/preview',
          data: {'format': format.name, 'csv': csv, 'weightUnit': ?weightUnit, 'tz': tz},
        ),
      ),
    ),
  );

  // ---------- v2.0: 트레이너 모드 (contracts/v2.0/trainer.md 3절) ----------

  Future<TrainerModeResult> putTrainerMode(bool enabled) => _call(
    () async => TrainerModeResult.fromJson(_map(await dio.put('/v1/me/trainer', data: {'enabled': enabled}))),
  );

  // 트레이너: 초대
  Future<Invite> createInvite({String? note, int maxUses = 1, int expiresInDays = 7}) => _call(
    () async => Invite.fromJson(
      _map(
        await dio.post(
          '/v1/trainer/invites',
          data: {
            if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
            'maxUses': maxUses,
            'expiresInDays': expiresInDays,
          },
        ),
      ),
    ),
  );
  Future<List<Invite>> getInvites() => _call(() async => Invite.listFrom((await dio.get('/v1/trainer/invites')).data));
  Future<void> revokeInvite(String id) => _call(() async => dio.delete('/v1/trainer/invites/$id'));

  // 회원: 코드 입력 → 미리보기 → 수락
  Future<InvitePreview> previewInvite(String code) =>
      _call(() async => InvitePreview.fromJson(_map(await dio.get('/v1/trainer-invites/$code'))));
  Future<MyTrainer> acceptInvite(String code, {bool shareBody = true}) => _call(
    () async => MyTrainer.fromJson(_map(await dio.post('/v1/trainer-invites/$code/accept', data: {'shareBody': shareBody}))),
  );

  // 연결 관리
  Future<List<MyTrainer>> getMyTrainers() => _call(() async => MyTrainer.listFrom((await dio.get('/v1/me/trainers')).data));
  Future<MyTrainer> patchMyTrainer(String linkId, {required bool shareBody}) => _call(
    () async => MyTrainer.fromJson(_map(await dio.patch('/v1/me/trainers/$linkId', data: {'shareBody': shareBody}))),
  );
  Future<void> deleteMyTrainer(String linkId) => _call(() async => dio.delete('/v1/me/trainers/$linkId'));
  Future<List<MemberSummary>> getTrainerMembers() =>
      _call(() async => MemberSummary.listFrom((await dio.get('/v1/trainer/members')).data));
  Future<MemberSummary> patchTrainerMember(String memberId, {String? label}) => _call(
    () async => MemberSummary.fromJson(_map(await dio.patch('/v1/trainer/members/$memberId', data: {'label': label}))),
  );
  Future<void> deleteTrainerMember(String memberId) => _call(() async => dio.delete('/v1/trainer/members/$memberId'));

  // 트레이너: 기록 열람(세션 상세·목록은 기존 DTO 재사용)
  Future<MemberOverview> getMemberOverview(String memberId) =>
      _call(() async => MemberOverview.fromJson(_map(await dio.get('/v1/trainer/members/$memberId/overview'))));
  Future<List<MemberSessionRow>> getMemberSessions(String memberId, {DateTime? from, DateTime? to, DateTime? before, int limit = 30}) =>
      _call(
        () async => [
          for (final j in _list(
            await dio.get(
              '/v1/trainer/members/$memberId/sessions',
              queryParameters: {
                'from': ?from?.toUtc().toIso8601String(),
                'to': ?to?.toUtc().toIso8601String(),
                'before': ?before?.toUtc().toIso8601String(),
                'limit': limit,
              },
            ),
          ))
            MemberSessionRow.fromJson(j),
        ],
      );
  Future<List<MemberProgramRow>> getMemberPrograms(String memberId) => _call(
    () async => [for (final j in _list(await dio.get('/v1/trainer/members/$memberId/programs'))) MemberProgramRow.fromJson(j)],
  );
  Future<List<MemberInstanceRow>> getMemberInstances(String memberId) => _call(
    () async => [
      for (final j in _list(await dio.get('/v1/trainer/members/$memberId/program-instances'))) MemberInstanceRow.fromJson(j),
    ],
  );

  /// 프로그램 배정: [sourceProgramId](내 프로그램·템플릿 복사) 또는 [definition] 중 하나. 만든 회원 프로그램 id.
  Future<String> assignProgram(String memberId, {String? sourceProgramId, Map<String, Object?>? definition}) => _call(() async {
    final r = _map(
      await dio.post(
        '/v1/trainer/members/$memberId/programs',
        data: {'sourceProgramId': ?sourceProgramId, 'definition': ?definition},
      ),
    );
    return r['programId'] as String;
  });

  // 피드백
  Future<TrainerFeedback> postMemberFeedback(
    String memberId, {
    required String targetType,
    required String targetId,
    String? parentId,
    required String body,
  }) => _call(
    () async => TrainerFeedback.fromJson(
      _map(
        await dio.post(
          '/v1/trainer/members/$memberId/feedback',
          data: {'targetType': targetType, 'targetId': targetId, 'parentId': ?parentId, 'body': body},
        ),
      ),
    ),
  );
  Future<List<TrainerFeedback>> getMemberFeedback(String memberId, {String? sessionId, int limit = 100}) => _call(
    () async => TrainerFeedback.listFrom(
      (await dio.get('/v1/trainer/members/$memberId/feedback', queryParameters: {'sessionId': ?sessionId, 'limit': limit})).data,
    ),
  );
  Future<List<TrainerFeedback>> getFeedback({String? sessionId, bool unreadOnly = false, int limit = 100}) => _call(
    () async => TrainerFeedback.listFrom(
      (await dio.get(
        '/v1/feedback',
        queryParameters: {'sessionId': ?sessionId, if (unreadOnly) 'unreadOnly': true, 'limit': limit},
      )).data,
    ),
  );
  Future<int> getFeedbackUnreadCount() =>
      _call(() async => ((_map(await dio.get('/v1/feedback/unread-count'))['count'] as num?) ?? 0).toInt());
  Future<TrainerFeedback> replyFeedback(String parentId, String body) => _call(
    () async => TrainerFeedback.fromJson(_map(await dio.post('/v1/feedback', data: {'parentId': parentId, 'body': body}))),
  );
  Future<TrainerFeedback> patchFeedback(String id, String body) =>
      _call(() async => TrainerFeedback.fromJson(_map(await dio.patch('/v1/feedback/$id', data: {'body': body}))));
  Future<void> deleteFeedback(String id) => _call(() async => dio.delete('/v1/feedback/$id'));
  Future<void> markFeedbackRead(List<String> ids) =>
      _call(() async => dio.post('/v1/feedback/read', data: {'ids': ids}));

  // v1.2 AI 프로그램 요청 문구
  Future<ProgramPromptResult> postProgramPrompt(ProgramPromptRequest req) => _call(
    () async => ProgramPromptResult.fromJson(_map(await dio.post('/v1/ai/program-prompt', data: req.toJson()))),
  );
  Future<ImportPromptResult> getImportPrompt({String? tz, String? today}) => _call(
    () async => ImportPromptResult.fromJson(
      _map(await dio.get('/v1/ai/import-prompt', queryParameters: {'tz': ?tz, 'today': ?today})),
    ),
  );
}
