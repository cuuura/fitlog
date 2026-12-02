// 체성분 확장 저장(v2.0): drift 마이그레이션 v10→v11, 저장→동기화 push payload, pull 반영, 묘비.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/body_fields.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../b3/fake_server.dart';

/// v10 시점의 body_measurements(v6 열까지, 체성분 확장 열 없음).
const _v10 = [
  '''CREATE TABLE body_measurements (
    id TEXT NOT NULL PRIMARY KEY, measured_at TEXT NOT NULL, weight_kg REAL,
    source TEXT NOT NULL DEFAULT 'MANUAL', updated_at TEXT NOT NULL, deleted_at TEXT, import_batch_id TEXT,
    body_fat_pct REAL, skeletal_muscle_kg REAL)''',
  "INSERT INTO body_measurements (id, measured_at, weight_kg, body_fat_pct, source, updated_at) "
      "VALUES ('b1', '2026-11-20T01:00:00.000Z', 78.5, 19.0, 'MANUAL', '2026-11-20T01:00:00.000Z')",
  "INSERT INTO body_measurements (id, measured_at, weight_kg, source, updated_at, deleted_at) "
      "VALUES ('b0', '2026-11-19T01:00:00.000Z', 79, 'MANUAL', '2026-11-19T01:00:00.000Z', '2026-11-19T02:00:00.000Z')",
  // v12(종목–기구 연동 2단계) 마이그레이션이 이 두 표에 열을 더한다.
  'CREATE TABLE IF NOT EXISTS sessions (id TEXT NOT NULL PRIMARY KEY)',
  'CREATE TABLE IF NOT EXISTS session_exercises (id TEXT NOT NULL PRIMARY KEY)',
  // v13(무게 의미) 마이그레이션이 exercises에 열을 더한다.
  'CREATE TABLE IF NOT EXISTS exercises (id TEXT NOT NULL PRIMARY KEY)',
  'PRAGMA user_version = 10',
];

void main() {
  group('drift 마이그레이션 v10 -> v11', () {
    test('기존 행은 그대로, 새 열 10개가 NULL 로 생기고 쓸 수 있다', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            for (final sql in _v10) {
              raw.execute(sql);
            }
          },
        ),
      );
      addTearDown(db.close);

      final old = await (db.select(db.bodyMeasurements)..where((t) => t.id.equals('b1'))).getSingle();
      expect((old.weightKg, old.bodyFatPct), (78.5, 19.0));
      expect(old.bodyFatMassKg, isNull);
      expect(old.leanBodyMassKg, isNull);
      expect(old.totalBodyWaterKg, isNull);
      expect(old.proteinKg, isNull);
      expect(old.mineralKg, isNull);
      expect(old.boneMassKg, isNull);
      expect(old.visceralFatLevel, isNull);
      expect(old.bmrKcal, isNull);
      expect(old.inbodyScore, isNull);
      expect(old.externalKey, isNull);
      expect(measurementOf(old).toJson().containsKey('bmrKcal'), isFalse);

      await (db.update(db.bodyMeasurements)..where((t) => t.id.equals('b1'))).write(
        const BodyMeasurementsCompanion(
          bodyFatMassKg: Value(15.2),
          visceralFatLevel: Value(8),
          bmrKcal: Value(1650),
          externalKey: Value('HEALTH_CONNECT:2026-11-20T01:00Z'),
        ),
      );
      final upd = await (db.select(db.bodyMeasurements)..where((t) => t.id.equals('b1'))).getSingle();
      expect((upd.bodyFatMassKg, upd.visceralFatLevel, upd.bmrKcal), (15.2, 8, 1650));
      expect(upd.externalKey, 'HEALTH_CONNECT:2026-11-20T01:00Z');
    });

    test('새 설치도 최신 스키마(14)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      expect(db.schemaVersion, 14);
      expect(await db.select(db.bodyMeasurements).get(), isEmpty);
    });

    test('DB 의 모르는 source 문자열은 MANUAL 로 읽는다', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.bodyMeasurements)
          .insert(
            BodyMeasurementsCompanion.insert(
              id: 'x',
              measuredAt: DateTime.utc(2026, 11, 1),
              updatedAt: DateTime.utc(2026, 11, 1),
              source: const Value('FUTURE_SOURCE'),
            ),
          );
      final r = await db.select(db.bodyMeasurements).getSingle();
      expect(measurementOf(r).source, MeasurementSource.MANUAL);
    });
  });

  group('저장 → 동기화', () {
    late Env env;
    late DriftBodyRepository body;
    setUp(() {
      env = makeEnv();
      body = DriftBodyRepository(env.db, env.engine, clock: () => env.now);
    });
    tearDown(() => env.close());

    final m = bodyMeasurementFrom(
      id: 'b-ocr',
      measuredAt: DateTime.utc(2026, 11, 30, 0, 12),
      values: {
        BodyField.weight: 72.3,
        BodyField.skeletalMuscle: 33.1,
        BodyField.bodyFatMass: 13.4,
        BodyField.leanBodyMass: 58.9,
        BodyField.totalBodyWater: 43.2,
        BodyField.protein: 11.6,
        BodyField.mineral: 4.1,
        BodyField.visceralFat: 7,
        BodyField.bmr: 1612,
        BodyField.inbodyScore: 78,
      },
      source: MeasurementSource.OCR,
      externalKey: 'OCR:test',
    );

    test('확장 항목이 로컬에 저장되고 push payload 에 실린다', () async {
      await body.add(m);
      final back = (await body.watchMeasurements().first).single;
      expect(back.toJson(), m.toJson());

      await env.engine.syncNow();
      final sent = env.server.pushes.single.single;
      expect(sent['entity'], 'body_measurement');
      final p = sent['payload'] as Map;
      expect(p['bodyFatMassKg'], 13.4);
      expect(p['leanBodyMassKg'], 58.9);
      expect(p['totalBodyWaterKg'], 43.2);
      expect(p['proteinKg'], 11.6);
      expect(p['mineralKg'], 4.1);
      expect(p['visceralFatLevel'], 7);
      expect(p['bmrKcal'], 1612);
      expect(p['inbodyScore'], 78);
      expect(p['externalKey'], 'OCR:test');
      expect(p['source'], 'OCR');
      expect(p.containsKey('boneMassKg'), isFalse, reason: '값 없는 항목은 키를 뺀다');
    });

    test('지운 기록의 id 가 묘비로 남고, 다시 저장하면 사라진다', () async {
      await body.add(m);
      expect(await body.tombstoneIds(), isEmpty);
      await body.delete('b-ocr');
      expect(await body.tombstoneIds(), {'b-ocr'});
      expect(await body.watchMeasurements().first, isEmpty);
    });

    test('pull 로 받은 확장 항목이 로컬 행에 들어가고 모르는 필드는 무시된다', () async {
      await env.db.applyServerChange(
        Change(
          entity: SyncEntity.body_measurement,
          id: 'srv-1',
          op: ChangeOp.UPSERT,
          payload: {
            'id': 'srv-1',
            'measuredAt': '2026-11-29T00:00:00.000Z',
            'weightKg': 70,
            'bodyFatMassKg': 12.5,
            'bmrKcal': 1590,
            'inbodyScore': 80,
            'source': 'HEALTH_CONNECT',
            'externalKey': 'HEALTH_CONNECT:2026-11-29T00:00Z',
            'newServerField': 'ignored',
          },
          clientUpdatedAt: env.now,
          serverSeq: 1,
        ),
      );
      final r = (await body.watchMeasurements().first).single;
      expect((r.bodyFatMassKg, r.bmrKcal, r.inbodyScore), (12.5, 1590, 80));
      expect(r.source, MeasurementSource.HEALTH_CONNECT);
      expect(r.externalKey, 'HEALTH_CONNECT:2026-11-29T00:00Z');
    });
  });
}
