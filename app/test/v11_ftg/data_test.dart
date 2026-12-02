// v1.1 FTG-2: 컨디션 DTO·설정·drift 열·동기화 payload·v7 -> v8 마이그레이션, FTG-1·3 API 호출.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

const _v7 = [
  '''CREATE TABLE sessions (
    id TEXT NOT NULL PRIMARY KEY, started_at TEXT NOT NULL, ended_at TEXT, tz TEXT NOT NULL, note TEXT, source TEXT,
    updated_at TEXT NOT NULL, deleted_at TEXT, program_instance_id TEXT, plan_seq INTEGER, plan_day_key TEXT,
    import_batch_id TEXT, scheduled_workout_id TEXT)''',
  "INSERT INTO sessions (id, started_at, tz, updated_at, program_instance_id, plan_seq) "
      "VALUES ('s1', '2026-11-20T01:00:00.000Z', 'Asia/Seoul', '2026-11-20T01:00:00.000Z', 'inst-1', 3)",
  // v9 마이그레이션(workout_sets.target_rpe)이 붙을 표. 이 시험은 열 하나도 안 본다.
  'CREATE TABLE workout_sets (id TEXT NOT NULL PRIMARY KEY)',
  // v11 마이그레이션(체성분 열 추가)이 붙을 표. 이 시험은 열 하나도 안 본다.
  'CREATE TABLE body_measurements (id TEXT NOT NULL PRIMARY KEY)',
  // v12(종목–기구 연동 2단계) 마이그레이션이 이 두 표에 열을 더한다.
  'CREATE TABLE IF NOT EXISTS sessions (id TEXT NOT NULL PRIMARY KEY)',
  'CREATE TABLE IF NOT EXISTS session_exercises (id TEXT NOT NULL PRIMARY KEY)',
  // v13(무게 의미) 마이그레이션이 exercises에 열을 더한다.
  'CREATE TABLE IF NOT EXISTS exercises (id TEXT NOT NULL PRIMARY KEY)',
  'PRAGMA user_version = 7',
];

final _t = DateTime.utc(2026, 11, 30);

/// 요청을 기록하고 정해 둔 응답을 돌려주는 어댑터.
class _Adapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  final bodies = <Object?>[];
  final Map<String, (int, Object?)> replies = {};
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    calls.add(o);
    bodies.add(o.data);
    final (status, body) = replies['${o.method} ${o.path}'] ?? (500, {'error': {'code': 'X', 'message': 'x'}});
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('Session JSON: readiness는 있으면 보내고 없으면 생략, 읽을 때 빠진 키는 null', () {
    final s = Session(id: 'a', startedAt: _t, tz: 'UTC', readiness: const Readiness(sleep: 4, soreness: 2));
    expect(s.toJson()['readiness'], {'sleep': 4, 'soreness': 2});
    expect(Session(id: 'a', startedAt: _t, tz: 'UTC').toJson().containsKey('readiness'), isFalse);
    expect(
      Session(id: 'a', startedAt: _t, tz: 'UTC', readiness: const Readiness()).toJson().containsKey('readiness'),
      isFalse,
    );
    final back = Session.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>);
    expect(back.readiness, const Readiness(sleep: 4, soreness: 2));
    expect(back.readiness!.energy, isNull);
    expect(Session.fromJson({'id': 'a', 'startedAt': _t.toIso8601String(), 'tz': 'UTC'}).readiness, isNull);
  });

  test('Settings.readinessCheckEnabled: 기본 false, 키가 없으면 false, 보낼 때 포함', () {
    expect(const Settings().readinessCheckEnabled, isFalse);
    expect(Settings.fromJson(const {}).readinessCheckEnabled, isFalse);
    final on = Settings.fromJson(const {'readinessCheckEnabled': true});
    expect(on.readinessCheckEnabled, isTrue);
    expect(on.toPutJson()['readinessCheckEnabled'], true);
    expect(on.copyWith(readinessCheckEnabled: false).readinessCheckEnabled, isFalse);
  });

  test('FatigueResult: 빠진 키는 기본값, suppressed면 배너 없음', () {
    final r = FatigueResult.fromJson({
      'score': 55,
      'level': 'HIGH',
      'recommendDeload': true,
      'deloadPercent': 0.1,
      'reasons': [
        {'code': 'VOLUME_SPIKE', 'text': '최근 7일 볼륨이 평소보다 42% 많아요'},
      ],
    });
    expect(r.showBanner, isTrue);
    expect(r.reasons.single.text, contains('42%'));
    expect(FatigueResult.fromJson({'recommendDeload': true, 'suppressed': true}).showBanner, isFalse);
    expect(FatigueResult.fromJson(const {}).showBanner, isFalse);
  });

  test('v7 DB가 v8로 올라가도 데이터가 남고 컨디션 열이 생긴다', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          for (final sql in _v7) {
            raw.execute(sql);
          }
        },
      ),
    );
    addTearDown(db.close);
    final s = await db.select(db.sessions).getSingle();
    expect((s.id, s.programInstanceId, s.planSeq), ('s1', 'inst-1', 3));
    expect((s.readinessSleep, s.readinessEnergy, s.readinessSoreness), (null, null, null));
    expect(db.schemaVersion, 14);
  });

  test('drift: 컨디션이 세션 행·읽기·동기화 payload에 실리고, 없으면 payload에서 빠진다', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftSessionRepository(db, SpySync(), clock: () => _t);
    final s = await repo.startSession(tz: 'Asia/Seoul', readiness: const Readiness(sleep: 4, energy: 3, soreness: 2));
    expect(s.readiness, const Readiness(sleep: 4, energy: 3, soreness: 2));
    final row = await db.select(db.sessions).getSingle();
    expect((row.readinessSleep, row.readinessEnergy, row.readinessSoreness), (4, 3, 2));
    final payload = jsonDecode((await db.select(db.outbox).get()).single.payload!) as Map;
    expect(payload['readiness'], {'sleep': 4, 'energy': 3, 'soreness': 2});

    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = DriftSessionRepository(db2, SpySync(), clock: () => _t);
    await repo2.startSession(tz: 'Asia/Seoul');
    final payload2 = jsonDecode((await db2.select(db2.outbox).get()).single.payload!) as Map;
    expect(payload2.containsKey('readiness'), isFalse);
  });

  test('ApiClient: fatigue 쿼리는 값 있는 것만, deload-today는 본문 전송·204는 null·200은 계획', () async {
    final ad = _Adapter();
    final api = ApiClient(Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = ad);
    ad.replies['GET /v1/program-instances/i1/fatigue'] = (
      200,
      {'score': 10, 'level': 'LOW', 'recommendDeload': false},
    );
    final r = await api.getFatigue('i1', sleep: 4, soreness: 2);
    expect(r.recommendDeload, isFalse);
    expect(ad.calls.single.queryParameters, {'sleep': 4, 'soreness': 2});

    ad.replies['POST /v1/program-instances/i1/deload-today'] = (204, null);
    expect(await api.postDeloadToday('i1', 3, false), isNull);
    expect(ad.bodies.last, {'planSeq': 3, 'accept': false});

    ad.replies['POST /v1/program-instances/i1/deload-today'] = (
      200,
      {
        'workout': {
          'instanceId': 'i1',
          'planSeq': 3,
          'dayIndex': 0,
          'dayKey': 'A',
          'dayName': 'A',
          'week': 1,
          'cycle': 1,
          'exercises': <Object?>[],
        },
      },
    );
    expect((await api.postDeloadToday('i1', 3, true))!.planSeq, 3);
  });
}
