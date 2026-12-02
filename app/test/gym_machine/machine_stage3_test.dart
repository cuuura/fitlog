// 종목–기구 연동 3단계 앱(contracts/v1.2/gym-machine-stage3.md 3절·4절):
// 기구별 PR 규칙(pr_calc, 서버 countPrs 와 같은 표), DTO 관대한 파싱, 로컬 DB v13 마이그레이션·1RM 동기화 키(null 명시),
// 기록·추이 화면 칩(점·PR 바뀜), 점 색 범례·주의 문구, 기구별 PR 카드, 비교 '기구 다름', 정체·TM 제안 문구,
// 1RM 입력 기구 칩·목록 기구 이름, 웹 기록 표 PR.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/api/stats_dto.dart';
import 'package:fitlog/core/pr_calc.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:fitlog/data/memory/memory_repositories.dart' show MemoryRecordsRepository;
import 'package:fitlog/features/records/machine_filter.dart';
import 'package:fitlog/features/web/table/web_table_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b3/fake_server.dart' show SpySync;
import '../support/app_env.dart';

PrSet _s(String sid, int day, String ex, double w, int reps, {String? machine}) => PrSet(
  sessionId: sid,
  startedAt: DateTime.utc(2026, 11, day),
  exerciseId: ex,
  weightKg: w,
  reps: reps,
  machineId: machine,
);

RecordPoint _rp(double w, int reps, {String? mid, String? mname, int day = 10}) => RecordPoint(
  weightKg: w,
  reps: reps,
  e1rmKg: w * (1 + reps / 30),
  sessionId: 's$day',
  setId: 'w$w$reps',
  achievedAt: DateTime.utc(2026, 11, day, 12),
  machineId: mid,
  machineName: mname,
);

ProgressPoint _pp(int day, double w, {String? mid, String? mname, bool pr = false}) => ProgressPoint(
  sessionId: 's$day-${mid ?? 'none'}',
  startedAt: DateTime.utc(2026, 11, day, 12),
  topWeightKg: w,
  topReps: 8,
  bestE1rmKg: w * 1.27,
  volumeKg: w * 24,
  workSetCount: 3,
  isWeightPr: pr,
  isE1rmPr: pr,
  machineId: mid,
  machineName: mname,
);

RecordMachine _rm(String? id, String name, double? best, int? reps, {String? place, int day = 10, int n = 2}) =>
    RecordMachine(
      machineId: id,
      machineName: name,
      locationName: place,
      bestWeightKg: best,
      bestWeightReps: reps,
      bestE1rmKg: best == null ? null : best * 1.27,
      lastAt: DateTime.utc(2026, 11, day),
      sessionCount: n,
    );

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

bool _chipSelected(WidgetTester t, String key) => t.widget<ChoiceChip>(find.byKey(Key(key))).selected;

void main() {
  group('PR 규칙(pr_calc): 같은 종목 + 같은 기구 묶음 안에서만', () {
    test('해머 75 다음 MAG 62 는 PR(같은 기구 기준), MAG 60 은 아님', () {
      final r = prCountsBySession([
        _s('a', 1, 'lat', 75, 8, machine: 'hammer'),
        _s('b', 8, 'lat', 62, 8, machine: 'mag'), // MAG 첫 기록
        _s('c', 15, 'lat', 60, 8, machine: 'mag'), // MAG 안에서 낮음
        _s('d', 22, 'lat', 80, 8, machine: 'hammer'), // 해머 안에서 PR
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 1, 'b': 1, 'd': 1});
    });

    test('기구 없음(null)끼리 한 묶음이고 기구 묶음과 섞이지 않는다', () {
      final r = prCountsBySession([
        _s('a', 1, 'lat', 70, 8), // 기구 없음 첫 기록
        _s('b', 8, 'lat', 60, 8, machine: 'mag'), // MAG 첫 기록(70 보다 낮아도 PR)
        _s('c', 15, 'lat', 65, 8), // 기구 없음 안에서 낮음
        _s('d', 22, 'lat', 72, 8), // 기구 없음 안에서 PR
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 1, 'b': 1, 'd': 1});
    });

    test('한 세션에서 두 기구가 모두 PR 이면 2(서버 countPrs 는 묶음마다 센다)', () {
      final r = prCountsBySession([
        _s('a', 1, 'lat', 50, 8, machine: 'mag'),
        _s('a', 1, 'lat', 60, 8, machine: 'hammer'),
        _s('b', 8, 'lat', 55, 8, machine: 'mag'),
        _s('b', 8, 'lat', 55, 8, machine: 'hammer'), // 해머는 낮음
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 2, 'b': 1});
    });

    test('기구 없는 종목(3대 바벨)은 전과 같은 결과', () {
      final withNull = prCountsBySession([
        _s('a', 1, 'sq', 100, 5),
        _s('b', 8, 'sq', 100, 5),
        _s('c', 15, 'sq', 100, 6),
        _s('d', 22, 'sq', 90, 5),
        _s('e', 29, 'sq', 110, 1),
      ], E1rmFormula.EPLEY);
      expect(withNull, {'a': 1, 'c': 1, 'e': 1});
    });

    test('다른 종목은 같은 기구 id 여도 섞이지 않는다', () {
      final r = prCountsBySession([
        _s('a', 1, 'lat', 70, 8, machine: 'm1'),
        _s('b', 8, 'row', 50, 8, machine: 'm1'),
      ], E1rmFormula.EPLEY);
      expect(r, {'a': 1, 'b': 1});
    });

    test('PrSet.from 이 기구 id 를 싣는다', () {
      final p = PrSet.from(
        sessionId: 's',
        startedAt: DateTime.utc(2026),
        exerciseId: 'e',
        isWarmup: false,
        completedAt: DateTime.utc(2026),
        weightKg: 50,
        reps: 5,
        machineId: 'm1',
      );
      expect(p!.machineId, 'm1');
    });
  });

  group('웹 기록 표 PR 도 기구별', () {
    Session sess(String id, int day, double kg, String? machine) => Session(
      id: id,
      startedAt: DateTime.utc(2026, 11, day),
      endedAt: DateTime.utc(2026, 11, day, 1),
      tz: 'Asia/Seoul',
      exercises: [
        SessionExercise(
          id: 'se-$id',
          exerciseId: 'lat',
          position: 0,
          machineId: machine,
          sets: [WorkoutSet(id: 'w$id', position: 0, weightKg: kg, reps: 8, completedAt: DateTime.utc(2026, 11, day))],
        ),
      ],
    );

    test('해머 75 다음 MAG 62 에 PR 이 붙는다', () {
      final rows = buildTableRows(
        [sess('a', 1, 75, 'hammer'), sess('b', 8, 62, 'mag'), sess('c', 15, 60, 'mag')],
        formula: E1rmFormula.EPLEY,
        exerciseName: (_) => '랫풀다운',
        exerciseType: (_) => ExerciseType.MACHINE,
      );
      expect(rows.map((r) => r.isPr), [true, true, false]);
    });
  });

  group('DTO: 새 서버 필드를 관대하게 읽는다', () {
    test('records.machines · RecordPoint 기구', () {
      final r = ExerciseRecords.fromJson({
        'exerciseId': 'lat',
        'formula': 'EPLEY',
        'bestWeight': {
          'weightKg': 75,
          'reps': 8,
          'sessionId': 's',
          'setId': 'w',
          'achievedAt': '2026-11-10T00:00:00Z',
          'machineId': 'mh',
          'machineName': '해머',
        },
        'machines': [
          {'machineId': 'mh', 'machineName': '해머', 'locationName': '짐박스', 'bestWeight': 75, 'bestE1rm': 95.0, 'lastAt': '2026-11-10T00:00:00Z', 'sessionCount': 3},
          {'machineName': '기구 미지정', 'bestWeight': {'weightKg': 40, 'reps': 10}, 'lastAt': '2026-10-01T00:00:00Z', 'sessionCount': 1},
          {'machineId': 7, 'machineName': null, 'unknown': true}, // 이상한 값은 무시
          'garbage',
        ],
      });
      expect(r.bestWeight!.machineId, 'mh');
      expect(r.bestWeight!.machineName, '해머');
      expect(r.machines.length, 3);
      expect(r.machines[0].key, 'mh');
      expect(r.machines[0].bestWeightKg, 75);
      expect(r.machines[0].bestWeightReps, isNull);
      expect(r.machines[0].locationName, '짐박스');
      expect(r.machines[1].machineId, isNull);
      expect(r.machines[1].key, 'none');
      expect(r.machines[1].bestWeightKg, 40);
      expect(r.machines[1].bestWeightReps, 10);
      expect(r.machines[2].machineName, '');
    });

    test('옛 서버(필드 없음)면 machines 는 빈 목록, 점은 기구 없음', () {
      final r = ExerciseRecords.fromJson({'exerciseId': 'e', 'formula': 'EPLEY'});
      expect(r.machines, isEmpty);
      final p = ProgressPoint.fromJson({
        'sessionId': 's',
        'startedAt': '2026-11-10T00:00:00Z',
        'topWeightKg': 60,
        'topReps': 5,
        'volumeKg': 300,
      });
      expect(p.machineId, isNull);
      expect(p.machineName, isNull);
    });

    test('progress 점·비교 항목·1RM 측정의 기구 필드', () {
      final p = ProgressPoint.fromJson({
        'sessionId': 's',
        'startedAt': '2026-11-10T00:00:00Z',
        'topWeightKg': 60,
        'topReps': 5,
        'volumeKg': 300,
        'machineId': 'm',
        'machineName': 'MAG',
        'newField': 1,
      });
      expect((p.machineId, p.machineName), ('m', 'MAG'));
      final c = ExerciseComparison.fromJson({
        'exerciseId': 'e',
        'current': {'sessionId': 's', 'startedAt': '2026-11-10T00:00:00Z', 'volumeKg': 0},
        'machineDiffers': true,
        'previousMachineName': '해머',
      });
      expect(c.machineDiffers, isTrue);
      expect(c.previousMachineName, '해머');
      final c0 = ExerciseComparison.fromJson({
        'exerciseId': 'e',
        'current': {'sessionId': 's', 'startedAt': '2026-11-10T00:00:00Z', 'volumeKg': 0},
      });
      expect(c0.machineDiffers, isFalse);
      final m = OneRmMeasurement.fromJson({
        'id': 'o',
        'weightKg': 100,
        'measuredAt': '2026-11-10T00:00:00Z',
        'machineId': 'm',
        'machineName': 'MAG',
      });
      expect((m.machineId, m.machineName), ('m', 'MAG'));
      expect(OneRmMeasurement.fromJson({'id': 'o', 'weightKg': 1, 'measuredAt': '2026-11-10T00:00:00Z'}).machineId, isNull);
    });

    test('1RM 동기화 payload 는 기구가 없어도 키를 항상(null 명시) 보낸다', () {
      final a = OneRmMeasurement(id: 'o', weightKg: 100, measuredAt: DateTime.utc(2026, 11, 10));
      final pa = a.toSyncPayload(exerciseId: 'e');
      expect(pa.containsKey('machineId'), isTrue);
      expect(pa.containsKey('machineName'), isTrue);
      expect(pa['machineId'], isNull);
      final b = OneRmMeasurement(id: 'o', weightKg: 100, measuredAt: DateTime.utc(2026, 11, 10), machineId: 'm', machineName: 'MAG');
      final pb = b.toSyncPayload(exerciseId: 'e');
      expect((pb['machineId'], pb['machineName']), ('m', 'MAG'));
    });
  });

  group('로컬 DB v13: 1RM 측정 기구', () {
    test('v12 1RM 행은 새 열이 null 이고 새 열에 쓸 수 있다(마이그레이션)', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''CREATE TABLE one_rm_measurements (
              id TEXT NOT NULL PRIMARY KEY, exercise_id TEXT NOT NULL, weight_kg REAL NOT NULL, measured_at TEXT NOT NULL,
              method TEXT NOT NULL DEFAULT 'TESTED', reps INTEGER, source_weight_kg REAL, note TEXT, import_batch_id TEXT,
              updated_at TEXT NOT NULL, deleted_at TEXT)''');
            raw.execute(
              "INSERT INTO one_rm_measurements (id, exercise_id, weight_kg, measured_at, updated_at) "
              "VALUES ('o1', 'ex1', 150, '2026-11-20T01:00:00.000Z', '2026-11-20T01:00:00.000Z')",
            );
            raw.execute('PRAGMA user_version = 12');
          },
        ),
      );
      addTearDown(db.close);
      final row = await db.select(db.oneRmMeasurements).getSingle();
      expect(row.weightKg, 150);
      expect(row.machineId, isNull);
      expect(row.machineName, isNull);
      await db.customStatement("UPDATE one_rm_measurements SET machine_id = 'm1', machine_name = 'MAG'");
      final after = oneRmOf(await db.select(db.oneRmMeasurements).getSingle());
      expect((after.machineId, after.machineName), ('m1', 'MAG'));
    });

    late AppDatabase db;
    late LocalFirstRecordsRepository repo;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = LocalFirstRecordsRepository(db, SpySync(), _NoRemote());
    });
    tearDown(() => db.close());

    Future<Map<String, Object?>> payloadOf(String id) async {
      final row = await (db.select(db.outbox)..where((t) => t.entity.equals('one_rm_measurement') & t.entityId.equals(id))).getSingle();
      return (jsonDecode(row.payload!) as Map).cast<String, Object?>();
    }

    test('저장하면 로컬 DB·목록에 기구가 남고, 동기화 payload 에 키가 항상 있다', () async {
      await repo.addOneRm('ex1', OneRmMeasurement(id: 'a', weightKg: 100, measuredAt: DateTime.utc(2026, 11, 1)));
      await repo.addOneRm(
        'ex1',
        OneRmMeasurement(id: 'b', weightKg: 110, measuredAt: DateTime.utc(2026, 11, 2), machineId: 'm1', machineName: 'MAG'),
      );
      final pa = await payloadOf('a');
      expect(pa.containsKey('machineId'), isTrue);
      expect(pa['machineId'], isNull);
      final pb = await payloadOf('b');
      expect((pb['machineId'], pb['machineName']), ('m1', 'MAG'));
      final list = await repo.oneRms('ex1');
      expect(list.firstWhere((e) => e.id == 'b').machineName, 'MAG');
      expect(list.firstWhere((e) => e.id == 'a').machineId, isNull);
    });

    test('서버 pull 로 받은 1RM 의 기구가 저장되고, 키가 없으면 null', () async {
      await db.applyServerChange(
        Change(
          entity: SyncEntity.one_rm_measurement,
          id: 'p1',
          op: ChangeOp.UPSERT,
          payload: {'exerciseId': 'ex1', 'weightKg': 120, 'measuredAt': '2026-11-03T00:00:00Z', 'machineId': 'm9', 'machineName': '해머'},
          clientUpdatedAt: DateTime.utc(2026, 11, 3),
        ),
      );
      await db.applyServerChange(
        Change(
          entity: SyncEntity.one_rm_measurement,
          id: 'p2',
          op: ChangeOp.UPSERT,
          payload: {'exerciseId': 'ex1', 'weightKg': 90, 'measuredAt': '2026-11-04T00:00:00Z'},
          clientUpdatedAt: DateTime.utc(2026, 11, 4),
        ),
      );
      final list = await repo.oneRms('ex1');
      expect(list.firstWhere((e) => e.id == 'p1').machineName, '해머');
      expect(list.firstWhere((e) => e.id == 'p2').machineId, isNull);
    });

    test('records() 가 서버의 machines 를 그대로 넘기고 machineId 쿼리를 전달한다', () async {
      final remote = _FakeRemote();
      final r = LocalFirstRecordsRepository(db, SpySync(), remote);
      final got = await r.records('ex1', machineId: 'none');
      expect(remote.calls, ['ex1|none']);
      expect(got.machines.single.machineName, '해머');
    });
  });

  group('machine_filter 로직', () {
    test('records.machines → 칩: 기구들(최근 순) 다음 기구 미지정, 기구 없으면 칩 줄 없음', () {
      final g = groupsFromRecords([_rm(null, '기구 미지정', 40, 10), _rm('a', 'MAG', 60, 8), _rm('b', '해머', 75, 8)]);
      expect(g.map((e) => e.key), ['a', 'b', 'none']);
      expect(hasMachineChips(g), isTrue);
      expect(hasMachineChips(groupsFromRecords([_rm(null, '', 50, 5)])), isFalse);
      expect(hasMachineChips(groupsFromRecords(const [])), isFalse);
    });

    test('추이 점 → 칩은 묶음별 최근 점 순, 색은 처음 나온 순서로 고정', () {
      final pts = [_pp(1, 70, mid: 'h', mname: '해머'), _pp(2, 50, mid: 'm', mname: 'MAG'), _pp(3, 52, mid: 'm', mname: 'MAG')];
      expect(groupsFromPoints(pts).map((e) => e.key), ['m', 'h']);
      final colors = machineColors(['h', 'm', 'none']);
      expect(colors['h'], machinePalette[0]);
      expect(colors['m'], machinePalette[1]);
      expect(colors['none'], machinePalette[2]);
    });
  });

  group('종목 기록 화면: 칩과 기구별 PR 카드', () {
    late AppEnv env;
    ExerciseRecords all() => ExerciseRecords(
      exerciseId: 'ex-squat',
      formula: 'EPLEY',
      bestWeight: _rp(75, 8, mid: 'mh', mname: '해머'),
      bestE1rm: _rp(75, 8, mid: 'mh', mname: '해머'),
      machines: [
        _rm('mh', '해머', 75, 8, place: '짐박스 강남', day: 10),
        _rm('mm', 'MAG', 60, 8, place: '짐박스 강남', day: 5),
        _rm(null, '기구 미지정', 50, 10, day: 1),
      ],
    );
    ExerciseRecords only(double w, int reps, {String? mid}) => ExerciseRecords(
      exerciseId: 'ex-squat',
      formula: 'EPLEY',
      bestWeight: _rp(w, reps, mid: mid),
      bestE1rm: _rp(w, reps, mid: mid),
      byReps: [(reps: reps, point: _rp(w, reps, mid: mid))],
      machines: all().machines,
    );

    setUp(() {
      env = AppEnv();
      env.records.recordsByExercise['ex-squat'] = all();
      env.records.recordsByMachine['ex-squat|mm'] = only(60, 8, mid: 'mm');
      env.records.recordsByMachine['ex-squat|none'] = only(50, 10);
    });

    testWidgets('칩 줄(전체·기구들·기구 미지정)과 주의 문구, 기구별 카드', (t) async {
      await env.pump(t, initial: Routes.exerciseRecords('ex-squat'));
      expect(find.byKey(const Key('machine-chip-all')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-mh')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-mm')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-none')), findsOneWidget);
      expect(_chipSelected(t, 'machine-chip-all'), isTrue);
      expect(find.text('기구가 다르면 무게를 바로 비교할 수 없어요'), findsOneWidget);
      // 카드: 기구 이름 · 최고 무게 × 횟수 · 장소 이름
      final card = find.byKey(const Key('machine-card-mh'));
      expect(find.descendant(of: card, matching: find.text('해머')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('75 kg × 8회')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('짐박스 강남')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('machine-card-none')), matching: find.text('기구 미지정')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('records-best-weight')), matching: find.text('75 kg')), findsOneWidget);
    });

    testWidgets('칩마다 최고 무게·횟수별 기록이 바뀌고 서버에 machineId 를 보낸다', (t) async {
      await env.pump(t, initial: Routes.exerciseRecords('ex-squat'));
      await _tap(t, 'machine-chip-mm');
      expect(_chipSelected(t, 'machine-chip-mm'), isTrue);
      expect(env.records.recordsCalls.last, (exerciseId: 'ex-squat', machineId: 'mm'));
      expect(find.descendant(of: find.byKey(const Key('records-best-weight')), matching: find.text('60 kg')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('reps-row-8')), matching: find.text('60 kg')), findsOneWidget);
      expect(find.byKey(const Key('machine-caution')), findsNothing);
      await _tap(t, 'machine-chip-none');
      expect(env.records.recordsCalls.last, (exerciseId: 'ex-squat', machineId: 'none'));
      expect(find.descendant(of: find.byKey(const Key('records-best-weight')), matching: find.text('50 kg')), findsOneWidget);
      await _tap(t, 'machine-chip-all');
      expect(find.descendant(of: find.byKey(const Key('records-best-weight')), matching: find.text('75 kg')), findsOneWidget);
    });

    testWidgets('카드를 누르면 그 기구 칩이 골라진다', (t) async {
      await env.pump(t, initial: Routes.exerciseRecords('ex-squat'));
      await _tap(t, 'machine-card-mm');
      expect(_chipSelected(t, 'machine-chip-mm'), isTrue);
    });

    testWidgets('기구가 하나도 없는 종목은 칩 줄·카드가 없다(지금과 같음)', (t) async {
      env.records.recordsByExercise['ex-squat'] = ExerciseRecords(
        exerciseId: 'ex-squat',
        formula: 'EPLEY',
        bestWeight: _rp(100, 5),
        machines: [_rm(null, '기구 미지정', 100, 5)],
      );
      await env.pump(t, initial: Routes.exerciseRecords('ex-squat'));
      expect(find.byKey(const Key('machine-chips')), findsNothing);
      expect(find.byKey(const Key('records-machine-cards')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('records-best-weight')), matching: find.text('100 kg')), findsOneWidget);
    });
  });

  group('추이 화면: 점 색 범례·주의 문구·칩', () {
    late AppEnv env;
    setUp(() {
      env = AppEnv();
      env.stats.progressByExercise['ex-squat'] = ExerciseProgress(
        exerciseId: 'ex-squat',
        formula: 'EPLEY',
        points: [
          _pp(1, 75, mid: 'mh', mname: '해머', pr: true),
          _pp(5, 60, mid: 'mm', mname: 'MAG', pr: true),
          _pp(9, 62, mid: 'mm', mname: 'MAG', pr: true),
          _pp(12, 78, mid: 'mm', mname: 'MAG', pr: true),
          _pp(14, 50),
        ],
        bestWeight: _rp(78, 8),
      );
    });

    testWidgets('전체: 기구별 범례 "● MAG 78"과 주의 한 줄, 칩', (t) async {
      await env.pump(t, initial: Routes.exerciseProgress('ex-squat'));
      expect(find.byKey(const Key('machine-chip-all')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-mm')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-mh')), findsOneWidget);
      expect(find.byKey(const Key('machine-chip-none')), findsOneWidget);
      expect(find.text('MAG 78 kg'), findsOneWidget);
      expect(find.text('해머 75 kg'), findsOneWidget);
      expect(find.text('기구 미지정 50 kg'), findsOneWidget);
      expect(find.byKey(const Key('machine-caution')), findsOneWidget);
      expect(env.stats.progressCalls.last.machineId, isNull);
    });

    testWidgets('기구 칩: 그 기구 점만 그리고 서버에 machineId 를 보낸다(범례·주의 없음)', (t) async {
      await env.pump(t, initial: Routes.exerciseProgress('ex-squat'));
      await _tap(t, 'machine-chip-mm');
      expect(env.stats.progressCalls.last.machineId, 'mm');
      expect(find.byKey(const Key('machine-legend')), findsNothing);
      expect(find.byKey(const Key('machine-caution')), findsNothing);
      // 가장 최근 점(MAG 78)이 선택돼 기구 이름이 보인다.
      expect(find.descendant(of: find.byKey(const Key('progress-selected')), matching: find.text('MAG')), findsOneWidget);
      await _tap(t, 'machine-chip-none');
      expect(env.stats.progressCalls.last.machineId, 'none');
      expect(find.descendant(of: find.byKey(const Key('progress-selected')), matching: find.textContaining('50 kg')), findsOneWidget);
    });

    testWidgets('기록 화면에서 고른 칩이 추이 화면에도 이어진다(같은 선택)', (t) async {
      await env.pump(t, initial: Routes.exerciseProgress('ex-squat'));
      await _tap(t, 'machine-chip-mh');
      expect(_chipSelected(t, 'machine-chip-mh'), isTrue);
      expect(env.container.read(machineFilterProvider('ex-squat')), 'mh');
    });

    testWidgets('기구 정보가 없는 점뿐이면 칩·범례 없음(옛 기록은 지금과 같음)', (t) async {
      env.stats.progressByExercise['ex-squat'] = ExerciseProgress(
        exerciseId: 'ex-squat',
        formula: 'EPLEY',
        points: [_pp(1, 100), _pp(8, 105, pr: true)],
        bestWeight: _rp(105, 5),
      );
      await env.pump(t, initial: Routes.exerciseProgress('ex-squat'));
      expect(find.byKey(const Key('machine-chips')), findsNothing);
      expect(find.byKey(const Key('machine-legend')), findsNothing);
      expect(find.byKey(const Key('machine-caution')), findsNothing);
      expect(find.byKey(const Key('progress-chart')), findsOneWidget);
    });
  });

  group('세션 비교: 기구 다름', () {
    Snap snap(String id) => Snap(
      sessionId: id,
      startedAt: DateTime.utc(2026, 11, 1),
      sets: const [SnapSet(60, 8), SnapSet(60, 8)],
      setCount: 2,
      topWeightKg: 60,
      bestE1rmKg: 76,
      volumeKg: 960,
    );

    testWidgets('machineDiffers 면 회색 "기구 다름(지난번 ○○)", 아니면 없음', (t) async {
      final env = AppEnv();
      env.stats.comparisonBySession['s1'] = SessionComparison(
        sessionId: 's1',
        formula: 'EPLEY',
        exercises: [
          ExerciseComparison(
            exerciseId: 'ex-squat',
            current: snap('s1'),
            previous: snap('s0'),
            machineDiffers: true,
            previousMachineName: '해머',
          ),
          ExerciseComparison(exerciseId: 'ex-bench', current: snap('s1'), previous: snap('s0')),
        ],
      );
      await env.pump(t, initial: Routes.sessionComparison('s1'));
      expect(find.byKey(const Key('machine-differs-ex-squat')), findsOneWidget);
      expect(find.text('기구 다름(지난번 해머)'), findsOneWidget);
      await _tap(t, 'compare-chip-ex-bench');
      expect(find.byKey(const Key('machine-differs-ex-bench')), findsNothing);
    });

    testWidgets('지난번 기구 이름을 모르면 "기구 다름"만', (t) async {
      final env = AppEnv();
      env.stats.comparisonBySession['s1'] = SessionComparison(
        sessionId: 's1',
        formula: 'EPLEY',
        exercises: [ExerciseComparison(exerciseId: 'ex-squat', current: snap('s1'), previous: snap('s0'), machineDiffers: true)],
      );
      await env.pump(t, initial: Routes.sessionComparison('s1'));
      expect(find.text('기구 다름'), findsOneWidget);
    });
  });

  group('1RM: 입력 기구 칩·목록 기구 이름·정체·TM 제안', () {
    const lat = 'ex-squat';
    final gyms = [
      GymLocation(
        id: 'gA',
        name: '짐박스 강남',
        isDefault: true,
        machines: [
          const GymMachine(id: 'mA1', name: 'MAG 머신', exerciseIds: [lat], position: 0),
          const GymMachine(id: 'mA2', name: '다른 종목 머신', exerciseIds: ['ex-bench'], position: 1),
        ],
      ),
    ];

    AppEnv mk() {
      final e = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      e.locations.items.addAll(gyms);
      return e;
    }

    testWidgets('현재 장소에서 그 종목에 연결된 기구만 칩으로, 기본은 지정 안 함', (t) async {
      final e = mk();
      await e.pump(t, initial: Routes.exerciseRecords(lat));
      await _tap(t, 'records-add-onerm');
      expect(find.byKey(const Key('onerm-machine-none')), findsOneWidget);
      expect(t.widget<ChoiceChip>(find.byKey(const Key('onerm-machine-none'))).selected, isTrue);
      expect(find.byKey(const Key('onerm-machine-mA1')), findsOneWidget);
      expect(find.byKey(const Key('onerm-machine-mA2')), findsNothing);
      await t.enterText(find.byKey(const Key('onerm-weight')), '100');
      await t.tap(find.byKey(const Key('onerm-machine-mA1')));
      await t.pump();
      await _tap(t, 'onerm-save');
      final saved = e.records.measured[lat]!.single;
      expect((saved.machineId, saved.machineName), ('mA1', 'MAG 머신'));
      // 목록 행에 기구 이름
      expect(find.textContaining('MAG 머신'), findsWidgets);
    });

    testWidgets('기구를 안 고르면 null 로 저장', (t) async {
      final e = mk();
      await e.pump(t, initial: Routes.exerciseRecords(lat));
      await _tap(t, 'records-add-onerm');
      await t.enterText(find.byKey(const Key('onerm-weight')), '100');
      await _tap(t, 'onerm-save');
      final saved = e.records.measured[lat]!.single;
      expect(saved.machineId, isNull);
      expect(saved.machineName, isNull);
    });

    testWidgets('연결된 기구가 없거나 장소가 없으면 기구 칩 없음', (t) async {
      final e = AppEnv();
      await e.pump(t, initial: Routes.exerciseRecords(lat));
      await _tap(t, 'records-add-onerm');
      expect(find.byKey(const Key('onerm-machines')), findsNothing);
    });

    testWidgets('1RM 목록 행에 기구 이름이 보이고, 지웠다 되돌려도 기구가 남는다', (t) async {
      final e = mk();
      e.records.measured[lat] = [
        OneRmMeasurement(id: 'o1', weightKg: 150, measuredAt: DateTime.utc(2026, 11, 1), machineId: 'mA1', machineName: 'MAG 머신'),
        OneRmMeasurement(id: 'o2', weightKg: 140, measuredAt: DateTime.utc(2026, 10, 1)),
      ];
      await e.pump(t, initial: Routes.exerciseRecords(lat));
      expect(find.descendant(of: find.byKey(const Key('onerm-o1')), matching: find.textContaining('MAG 머신')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('onerm-o2')), matching: find.textContaining('MAG')), findsNothing);
      await _tap(t, 'onerm-menu-o1');
      await _tap(t, 'onerm-delete-o1');
      await t.tap(find.text('되돌리기'));
      await settle(t);
      final back = e.records.measured[lat]!.firstWhere((m) => m.weightKg == 150);
      expect((back.machineId, back.machineName), ('mA1', 'MAG 머신'));
    });
  });
}

/// 서버에 닿지 못하는 원격(오프라인).
class _NoRemote extends MemoryRecordsRepository {
  @override
  Future<ExerciseRecords> records(String exerciseId, {String? machineId}) async =>
      throw StateError('not used');
}

class _FakeRemote extends MemoryRecordsRepository {
  final calls = <String>[];
  @override
  Future<ExerciseRecords> records(String exerciseId, {String? machineId}) async {
    calls.add('$exerciseId|$machineId');
    return ExerciseRecords(exerciseId: exerciseId, formula: 'EPLEY', machines: [_rm('m', '해머', 75, 8)]);
  }
}
