// 신체·근력 수치(body-strength.md §6): drift 마이그레이션 v5→v6, 오프라인 저장→동기화 payload, 환산·우선순위 순수 로직.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/one_rm_calc.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

/// v5 시점의 body_measurements(체중 NOT NULL, 새 열 없음).
const _v5 = [
  '''CREATE TABLE sessions (
    id TEXT NOT NULL PRIMARY KEY, started_at TEXT NOT NULL, ended_at TEXT, tz TEXT NOT NULL, note TEXT, source TEXT,
    updated_at TEXT NOT NULL, deleted_at TEXT, program_instance_id TEXT, plan_seq INTEGER, plan_day_key TEXT,
    import_batch_id TEXT, scheduled_workout_id TEXT)''',
  '''CREATE TABLE body_measurements (
    id TEXT NOT NULL PRIMARY KEY, measured_at TEXT NOT NULL, weight_kg REAL NOT NULL,
    source TEXT NOT NULL DEFAULT 'MANUAL', updated_at TEXT NOT NULL, deleted_at TEXT, import_batch_id TEXT)''',
  "INSERT INTO body_measurements (id, measured_at, weight_kg, source, updated_at) "
      "VALUES ('b1', '2026-11-20T01:00:00.000Z', 78.5, 'MANUAL', '2026-11-20T01:00:00.000Z')",
  '''CREATE TABLE exercises (
    id TEXT NOT NULL PRIMARY KEY, name_ko TEXT NOT NULL, name_en TEXT, type TEXT NOT NULL, primary_muscle TEXT NOT NULL,
    secondary_muscles TEXT NOT NULL DEFAULT '', built_in INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL,
    deleted_at TEXT, source TEXT, import_batch_id TEXT)''',
  // v9 마이그레이션(workout_sets.target_rpe)이 붙을 표. 이 시험은 열 하나도 안 본다.
  'CREATE TABLE workout_sets (id TEXT NOT NULL PRIMARY KEY)',
  // v12(종목–기구 연동 2단계) 마이그레이션이 이 두 표에 열을 더한다.
  'CREATE TABLE IF NOT EXISTS sessions (id TEXT NOT NULL PRIMARY KEY)',
  'CREATE TABLE IF NOT EXISTS session_exercises (id TEXT NOT NULL PRIMARY KEY)',
  'PRAGMA user_version = 5',
];

/// 서버에 닿지 못하는 원격 records(오프라인).
class _OfflineRecords extends MemoryRecordsRepository {
  @override
  Future<ExerciseRecords> records(String exerciseId, {String? machineId}) async =>
      throw const ApiException(code: 'NETWORK', message: 'offline');
}

OneRmMeasurement _m(String id, double kg, DateTime at, {OneRmMethod method = OneRmMethod.TESTED, int? reps, double? w}) =>
    OneRmMeasurement(id: id, weightKg: kg, measuredAt: at, method: method, reps: reps, sourceWeightKg: w);

void main() {
  group('drift 마이그레이션 v5 -> v6', () {
    test('체중이 NULL 허용이 되고 기존 행은 그대로, 새 열·one_rm 테이블이 생긴다', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            for (final sql in _v5) {
              raw.execute(sql);
            }
          },
        ),
      );
      addTearDown(db.close);

      final old = await db.select(db.bodyMeasurements).getSingle();
      expect(old.id, 'b1');
      expect(old.weightKg, 78.5);
      expect(old.bodyFatPct, isNull);
      expect(old.skeletalMuscleKg, isNull);

      // 체중 없이 체지방률·골격근량만 넣을 수 있다.
      await db
          .into(db.bodyMeasurements)
          .insert(
            BodyMeasurementsCompanion.insert(
              id: 'b2',
              measuredAt: DateTime.utc(2026, 11, 21),
              updatedAt: DateTime.utc(2026, 11, 21),
            ).copyWith(bodyFatPct: const Value(18.5), skeletalMuscleKg: const Value(34.2)),
          );
      final b2 = await (db.select(db.bodyMeasurements)..where((t) => t.id.equals('b2'))).getSingle();
      expect((b2.weightKg, b2.bodyFatPct, b2.skeletalMuscleKg), (null, 18.5, 34.2));

      // one_rm 테이블.
      expect(await db.select(db.oneRmMeasurements).get(), isEmpty);
      await db
          .into(db.oneRmMeasurements)
          .insert(
            OneRmMeasurementsCompanion.insert(
              id: 'o1',
              exerciseId: 'ex',
              weightKg: 140,
              measuredAt: DateTime.utc(2026, 11, 20),
              updatedAt: DateTime.utc(2026, 11, 20),
            ),
          );
      final o = await db.select(db.oneRmMeasurements).getSingle();
      expect(o.method, 'TESTED');
      expect(o.reps, isNull);
    });

    test('새 설치도 최신 스키마(14)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      expect(db.schemaVersion, 15);
      expect(await db.select(db.oneRmMeasurements).get(), isEmpty);
    });
  });

  group('오프라인 저장 -> 동기화', () {
    late Env env;
    late LocalFirstRecordsRepository records;
    late DriftBodyRepository body;
    setUp(() {
      env = makeEnv();
      records = LocalFirstRecordsRepository(env.db, env.engine, _OfflineRecords(), clock: () => env.now);
      body = DriftBodyRepository(env.db, env.engine, clock: () => env.now);
    });
    tearDown(() => env.close());

    test('오프라인에서도 1RM이 저장·표시되고(실측>환산), 동기화하면 계약 payload로 올라간다', () async {
      final at = DateTime.utc(2026, 11, 20, 3);
      await records.addOneRm('ex-sq', _m('o1', 140, at));
      await records.addOneRm(
        'ex-sq',
        _m('o2', 150, at.add(const Duration(days: 1)), method: OneRmMethod.CALCULATED, reps: 5, w: 130),
      );

      // 서버(records)에 못 닿아도 로컬 측정값은 나온다. 실측이 더 최근 환산보다 우선.
      final r = await records.records('ex-sq');
      expect(r.latestMeasured?.id, 'o1');
      expect(r.bestE1rm, isNull);
      expect((await records.oneRms('ex-sq')).map((e) => e.id), ['o2', 'o1']);

      await env.engine.syncNow();
      final sent = env.server.pushes.single.where((c) => c['entity'] == 'one_rm_measurement').toList();
      expect(sent.length, 2);
      final calc = sent.firstWhere((c) => c['id'] == 'o2')['payload'] as Map;
      expect(calc['exerciseId'], 'ex-sq');
      expect(calc['weightKg'], 150);
      expect(calc['method'], 'CALCULATED');
      expect(calc['reps'], 5);
      expect(calc['sourceWeightKg'], 130);
      expect(calc['measuredAt'], '2026-11-21T03:00:00.000Z');
      final tested = sent.firstWhere((c) => c['id'] == 'o1')['payload'] as Map;
      expect(tested['method'], 'TESTED');
      expect(tested.containsKey('reps'), isFalse);
      expect(await env.db.outboxCount(), 0);
    });

    test('삭제는 outbox DELETE로 올라가고, pull은 다른 기기의 1RM을 받아 온다', () async {
      await records.addOneRm('ex-sq', _m('o1', 140, DateTime.utc(2026, 11, 20)));
      await env.engine.syncNow();
      await records.deleteOneRm('o1');
      expect(await records.oneRms('ex-sq'), isEmpty);
      env.now = env.now.add(const Duration(seconds: 5));
      env.server.seed('one_rm_measurement', 'o9', {
        'exerciseId': 'ex-dl',
        'weightKg': 200,
        'measuredAt': '2026-11-19T00:00:00.000Z',
        'method': 'CALCULATED',
        'reps': 3,
        'sourceWeightKg': 180,
      }, env.now.add(const Duration(minutes: 5)));
      await env.engine.syncNow();
      expect(env.server.pushes.last.single['op'], 'DELETE');
      final got = (await records.oneRms('ex-dl')).single;
      expect((got.weightKg, got.method, got.reps, got.sourceWeightKg), (200, OneRmMethod.CALCULATED, 3, 180));
    });

    test('신체 측정: 체중 없이 체지방률만 있어도 올라가고, 체중만 있으면 옛 모양 그대로', () async {
      await body.add(BodyMeasurement(id: 'f1', measuredAt: DateTime.utc(2026, 11, 20), bodyFatPct: 19.2, skeletalMuscleKg: 33.1));
      await body.add(BodyMeasurement(id: 'w1', measuredAt: DateTime.utc(2026, 11, 20), weightKg: 78));
      await env.engine.syncNow();
      final sent = {for (final c in env.server.pushes.single) c['id']: c['payload'] as Map};
      expect(sent['f1']!['bodyFatPct'], 19.2);
      expect(sent['f1']!['skeletalMuscleKg'], 33.1);
      expect(sent['f1']!.containsKey('weightKg'), isFalse);
      expect(sent['w1']!['weightKg'], 78);
      expect(sent['w1']!.containsKey('bodyFatPct'), isFalse);
      final list = await body.watchMeasurements().first;
      expect(list.firstWhere((m) => m.id == 'f1').weightKg, isNull);
    });
  });

  group('환산·판정', () {
    test('Epley 기본, 설정 추정식을 따른다, 1회는 그대로', () {
      expect(calcOneRm(100, 5, E1rmFormula.EPLEY), 116.7);
      expect(calcOneRm(100, 5, E1rmFormula.BRZYCKI), 112.5);
      expect(calcOneRm(100, 5, E1rmFormula.LOMBARDI), 117.5);
      expect(calcOneRm(140, 1, E1rmFormula.EPLEY), 140);
    });

    test('현재 1RM: 실측 > 환산, 같은 종류 안에서는 최근', () {
      final a = _m('a', 140, DateTime.utc(2026, 1, 1));
      final b = _m('b', 160, DateTime.utc(2026, 6, 1), method: OneRmMethod.CALCULATED);
      final c = _m('c', 150, DateTime.utc(2026, 3, 1));
      expect(currentMeasured([a, b])!.id, 'a');
      expect(currentMeasured([b, a, c])!.id, 'c');
      expect(currentMeasured([b])!.id, 'b');
      expect(currentMeasured(const []), isNull);
    });

    test('20% 판정·BMI 분류·체중 배수', () {
      expect(bodyJumped(96.1, 80), isTrue);
      expect(bodyJumped(96, 80), isFalse);
      expect(bodyJumped(70, null), isFalse);
      expect([bmiClass(18.4), bmiClass(22.9), bmiClass(24.9), bmiClass(25)], [BmiClass.under, BmiClass.normal, BmiClass.preObese, BmiClass.obese]);
      expect(bodyweightMultiple(422.5, 80), 5.28);
      expect(bodyweightMultiple(null, 80), isNull);
    });

    test('DTO: 모르는 출처는 null, CALCULATED·INFERRED 파싱, 옛 SuggestItem 호환', () {
      final s = SuggestItem.fromJson({
        'key': 'ohp',
        'exerciseId': 'x',
        'needs': 'TM',
        'oneRmKg': 65,
        'oneRmSource': 'INFERRED',
        'inferredFrom': 'bench',
        'inferenceRatio': 0.65,
      });
      expect(s.oneRmSource, OneRmSource.INFERRED);
      expect(s.inferenceRatio, 0.65);
      expect(SuggestItem.fromJson({'key': 'a', 'exerciseId': 'x', 'needs': 'TM', 'oneRmSource': 'NEW'}).oneRmSource, isNull);
      expect(OneRmMeasurement.fromJson({'id': 'i', 'weightKg': 100, 'measuredAt': '2026-11-20T00:00:00Z'}).method, OneRmMethod.TESTED);
      // 옛 서버: weightKg만 있는 신체 측정
      final b = BodyMeasurement.fromJson({'id': 'b', 'measuredAt': '2026-11-20T00:00:00Z', 'weightKg': 80});
      expect(b.toJson().containsKey('bodyFatPct'), isFalse);
    });

    test('Sex: 옛 값 OTHER는 선택 안 함(null)으로 읽는다', () {
      expect(Settings.fromJson({'sex': 'OTHER'}).sex, isNull);
      expect(Settings.fromJson({'sex': 'FEMALE'}).sex, Sex.FEMALE);
      expect(const Settings().toJson()['sex'], isNull);
    });
  });
}
