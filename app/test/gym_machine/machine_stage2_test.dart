// 종목–기구 연동 2단계 앱(contracts/v1.2/gym-machine-stage2.md 2절):
// 로컬 DB v12 마이그레이션, 동기화 payload 키(null 명시), 자동 선택 순서, 중량 단계 내림, 기구 변경(남은 세트만·전체),
// 기구 고르기 시트(오프라인이면 추가 불가), 앱바 장소 칩이 세션 locationId 를 바꾼다, step_note, 요약·기록 표시.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/ids.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/weight_steps.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:fitlog/features/session/machine_logic.dart';
import 'package:fitlog/features/session/machine_picker.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:fitlog/features/session/step_note.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b3/fake_server.dart' show SpySync;
import '../support/app_env.dart';

const _step5 = WeightStepProfile(mode: WeightStepMode.STEP, step: 5);
const _step10 = WeightStepProfile(mode: WeightStepMode.STEP, step: 10);

GymMachine _m(String id, String name, {List<String> ex = const [], WeightStepProfile? steps, int? pos}) =>
    GymMachine(id: id, name: name, exerciseIds: ex, weightSteps: steps, position: pos);

/// 짐박스(gA): MAG 5kg 단계 · 해머 10kg 단계. 회사(gB): 케이블 하나.
List<GymLocation> _gyms() => [
  GymLocation(
    id: 'gA',
    name: '짐박스 강남',
    isDefault: true,
    machines: [
      _m('mA1', 'MAG 그립 머신', ex: [squat.id], steps: _step5, pos: 0),
      _m('mA2', '해머스트렝스 머신', ex: [squat.id], steps: _step10, pos: 1),
    ],
  ),
  GymLocation(id: 'gB', name: '회사 피트니스', machines: [_m('mB1', '케이블 스테이션', ex: [squat.id], pos: 0)]),
];

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

Future<Session> _active(AppEnv env) async => (await env.sessions.watchActiveSession().first)!;

void main() {
  group('로컬 DB v12', () {
    test('v11 행은 새 열이 모두 null 이고 새 열에 쓸 수 있다', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''CREATE TABLE sessions (
              id TEXT NOT NULL PRIMARY KEY, started_at TEXT NOT NULL, ended_at TEXT, tz TEXT NOT NULL, note TEXT, source TEXT,
              updated_at TEXT NOT NULL, deleted_at TEXT, program_instance_id TEXT, plan_seq INTEGER, plan_day_key TEXT,
              import_batch_id TEXT, scheduled_workout_id TEXT, readiness_sleep INTEGER, readiness_energy INTEGER,
              readiness_soreness INTEGER)''');
            raw.execute('''CREATE TABLE session_exercises (
              id TEXT NOT NULL PRIMARY KEY, session_id TEXT NOT NULL, exercise_id TEXT NOT NULL, position INTEGER NOT NULL,
              note TEXT, updated_at TEXT NOT NULL, deleted_at TEXT, lift_key TEXT,
              accessory INTEGER NOT NULL DEFAULT 0 CHECK (accessory IN (0, 1)), superset_group TEXT)''');
            raw.execute(
              "INSERT INTO sessions (id, started_at, tz, updated_at) VALUES ('s1', '2026-11-20T01:00:00.000Z', 'Asia/Seoul', '2026-11-20T01:00:00.000Z')",
            );
            raw.execute(
              "INSERT INTO session_exercises (id, session_id, exercise_id, position, updated_at, superset_group) "
              "VALUES ('se1', 's1', 'ex1', 0, '2026-11-20T01:00:00.000Z', '1')",
            );
            raw.execute('PRAGMA user_version = 11');
          },
        ),
      );
      addTearDown(db.close);
      final s = await db.select(db.sessions).getSingle();
      final se = await db.select(db.sessionExercises).getSingle();
      expect(s.locationId, isNull);
      expect(se.machineId, isNull);
      expect(se.machineName, isNull);
      expect(se.supersetGroup, '1'); // 기존 값은 그대로

      await db.customStatement("UPDATE sessions SET location_id = 'gA'");
      await db.customStatement("UPDATE session_exercises SET machine_id = 'mA1', machine_name = 'MAG'");
      final s2 = await db.select(db.sessions).getSingle();
      final se2 = await db.select(db.sessionExercises).getSingle();
      expect(sessionOf(s2, const []).locationId, 'gA');
      expect(sessionExerciseOf(se2, const []).machineId, 'mA1');
      expect(sessionExerciseOf(se2, const []).machineName, 'MAG');
    });
  });

  group('동기화 payload', () {
    late AppDatabase db;
    late DriftSessionRepository repo;
    var now = DateTime.utc(2026, 12, 2, 1);

    setUp(() {
      now = DateTime.utc(2026, 12, 2, 1);
      db = AppDatabase(NativeDatabase.memory());
      repo = DriftSessionRepository(db, SpySync(), clock: () => now);
    });
    tearDown(() => db.close());

    Future<Map<String, Object?>> payloadOf(String entity, String id) async {
      final row = await (db.select(db.outbox)..where((t) => t.entity.equals(entity) & t.entityId.equals(id))).getSingle();
      return (jsonDecode(row.payload!) as Map).cast<String, Object?>();
    }

    test('장소·기구가 없어도 키를 항상 보낸다(null 명시), 값이 생기면 값, 지우면 다시 null', () async {
      final s = await repo.startSession(tz: 'Asia/Seoul');
      final se = await repo.addExercise(s.id, 'ex1');
      var ps = await payloadOf('workout_session', s.id);
      var pe = await payloadOf('session_exercise', se.id);
      expect(ps.containsKey('locationId'), isTrue);
      expect(ps['locationId'], isNull);
      expect(pe.containsKey('machineId'), isTrue);
      expect(pe.containsKey('machineName'), isTrue);
      expect(pe['machineId'], isNull);
      expect(pe['machineName'], isNull);

      now = now.add(const Duration(minutes: 1));
      await repo.setSessionLocation(s.id, 'gA');
      await repo.setExerciseMachine(se.id, machineId: 'mA1', machineName: 'MAG 그립 머신');
      ps = await payloadOf('workout_session', s.id);
      pe = await payloadOf('session_exercise', se.id);
      expect(ps['locationId'], 'gA');
      expect(pe['machineId'], 'mA1');
      expect(pe['machineName'], 'MAG 그립 머신');

      now = now.add(const Duration(minutes: 1));
      await repo.setExerciseMachine(se.id); // 기구 지정 안 함
      pe = await payloadOf('session_exercise', se.id);
      expect(pe.containsKey('machineId'), isTrue);
      expect(pe['machineId'], isNull);
      expect(pe['machineName'], isNull);
    });

    test('세션을 장소와 함께 시작하면 payload 에 그 장소, 계획 machine 은 종목에 실린다', () async {
      const plan = PlannedWorkout(
        instanceId: 'inst',
        planSeq: 1,
        dayIndex: 0,
        dayKey: 'A',
        dayName: 'A',
        week: 1,
        cycle: 1,
        exercises: [
          PlannedExercise(
            key: 'squat',
            exerciseId: 'ex1',
            accessory: false,
            sets: [],
            machine: PlannedMachine(id: 'mA1', name: 'MAG 그립 머신', source: 'LAST_USED'),
          ),
        ],
      );
      final s = await repo.startSession(tz: 'Asia/Seoul', plan: plan, locationId: 'gA');
      expect(s.locationId, 'gA');
      expect(s.exercises.single.machineId, 'mA1');
      expect(s.exercises.single.machineName, 'MAG 그립 머신');
      final ps = await payloadOf('workout_session', s.id);
      final pe = await payloadOf('session_exercise', s.exercises.single.id);
      expect(ps['locationId'], 'gA');
      expect(pe['machineId'], 'mA1');
    });

    test('서버에서 받은 payload 를 저장하고(pull), 키가 없으면 null 로 읽는다', () async {
      await db.applyServerChange(
        Change(
          entity: SyncEntity.workout_session,
          id: 's1',
          op: ChangeOp.UPSERT,
          payload: {'startedAt': '2026-12-02T01:00:00Z', 'tz': 'Asia/Seoul', 'locationId': 'gA'},
          clientUpdatedAt: now,
        ),
      );
      await db.applyServerChange(
        Change(
          entity: SyncEntity.session_exercise,
          id: 'se1',
          op: ChangeOp.UPSERT,
          parentId: 's1',
          payload: {'exerciseId': 'ex1', 'position': 0, 'machineId': 'mA1', 'machineName': 'MAG'},
          clientUpdatedAt: now,
        ),
      );
      final got = (await repo.watchSession('s1').first)!;
      expect(got.locationId, 'gA');
      expect(got.exercises.single.machineId, 'mA1');
      expect(got.exercises.single.machineName, 'MAG');
      expect(Session.fromJson({'id': 'x', 'startedAt': '2026-12-02T01:00:00Z', 'tz': 'Asia/Seoul'}).locationId, isNull);
    });

    test('lastSetsFor(machineId) 는 같은 기구로 한 세션만, lastMachineIdFor 는 그 장소의 마지막 기구', () async {
      Future<void> done(String loc, String? machine, double kg, int hoursAgo) async {
        now = DateTime.utc(2026, 12, 2, 1).subtract(Duration(hours: hoursAgo));
        final s = await repo.startSession(tz: 'Asia/Seoul', locationId: loc);
        final se = await repo.addExercise(s.id, 'ex1', machineId: machine, machineName: machine);
        await repo.addSet(se.id, WorkoutSet(id: newId(), position: 0, weightKg: kg, reps: 10, completedAt: now));
        await repo.endSession(s.id);
      }

      await done('gA', 'mA1', 55, 30);
      await done('gA', 'mA2', 70, 20);
      await done('gB', 'mB1', 40, 10);
      now = DateTime.utc(2026, 12, 2, 1);
      expect((await repo.lastSetsFor('ex1', machineId: 'mA1'))!.sets.single.weightKg, 55);
      expect((await repo.lastSetsFor('ex1', machineId: 'mA2'))!.sets.single.weightKg, 70);
      expect((await repo.lastSetsFor('ex1'))!.sets.single.weightKg, 40);
      expect(await repo.lastSetsFor('ex1', machineId: 'none'), isNull);
      expect(await repo.lastMachineIdFor('gA', 'ex1'), 'mA2');
      expect(await repo.lastMachineIdFor('gB', 'ex1'), 'mB1');
      expect(await repo.lastMachineIdFor('gC', 'ex1'), isNull);
    });

    test('splitExercise: 새 카드는 바로 아래·같은 슈퍼세트·남은 세트 복사, 원래 세트는 삭제 outbox', () async {
      final s = await repo.startSession(tz: 'Asia/Seoul');
      final a = await repo.addExercise(s.id, 'ex1', machineId: 'mA1', machineName: 'MAG');
      final b = await repo.addExercise(s.id, 'ex2');
      await repo.setExerciseSuperset(a.id, '1');
      final sets = <WorkoutSet>[];
      for (var i = 0; i < 3; i++) {
        sets.add(
          await repo.addSet(
            a.id,
            WorkoutSet(id: newId(), position: i, weightKg: 55, reps: 10, completedAt: i < 2 ? now : null),
          ),
        );
      }
      final created = await repo.splitExercise(a.id, moveSetIds: [sets[2].id], machineId: 'mA2', machineName: '해머');
      final got = (await repo.watchSession(s.id).first)!;
      expect(got.exercises.map((e) => e.id), [a.id, created.id, b.id]);
      expect(got.exercises.map((e) => e.position), [0, 1, 2]);
      expect(got.exercises[0].machineId, 'mA1');
      expect(got.exercises[0].sets, hasLength(2));
      expect(got.exercises[1].machineId, 'mA2');
      expect(got.exercises[1].supersetGroup, '1');
      expect(got.exercises[1].sets.single.weightKg, 55);
      expect(got.exercises[1].sets.single.id, isNot(sets[2].id));
      final del = await (db.select(db.outbox)..where((t) => t.entityId.equals(sets[2].id))).getSingle();
      expect(del.op, 'DELETE');
    });
  });

  group('자동 선택 순서', () {
    final loc = _gyms().first;
    const planned = PlannedMachine(id: 'mA2', name: '해머스트렝스 머신', source: 'LAST_USED');

    test('계획의 machine → 기기의 마지막 기구 → 서버 lastMachine → 하나뿐 → 없음', () {
      expect(
        autoSelectMachine(
          exerciseId: squat.id,
          location: loc,
          planned: planned,
          localLastId: 'mA1',
          serverLastId: 'mA1',
        ),
        const MachineRef('mA2', '해머스트렝스 머신'),
      );
      expect(
        autoSelectMachine(exerciseId: squat.id, location: loc, localLastId: 'mA2', serverLastId: 'mA1'),
        const MachineRef('mA2', '해머스트렝스 머신'),
      );
      expect(
        autoSelectMachine(exerciseId: squat.id, location: loc, serverLastId: 'mA1'),
        const MachineRef('mA1', 'MAG 그립 머신'),
      );
      // 지난 기구가 지워졌으면(장소에 없으면) 건너뛰고 다음 규칙으로.
      expect(autoSelectMachine(exerciseId: squat.id, location: loc, localLastId: 'gone'), isNull);
      // 연결 기구가 하나뿐이면 그것.
      expect(
        autoSelectMachine(exerciseId: squat.id, location: _gyms().last),
        const MachineRef('mB1', '케이블 스테이션'),
      );
      // 연결된 기구가 없거나 장소가 없으면 없음.
      expect(autoSelectMachine(exerciseId: bench.id, location: loc), isNull);
      expect(autoSelectMachine(exerciseId: squat.id, location: null), isNull);
    });

    test('machinesFor 는 연결된 기구만 position 순으로', () {
      final l = GymLocation(
        id: 'g',
        name: 'g',
        machines: [
          _m('b', 'B', ex: ['e'], pos: 2),
          _m('x', 'X', ex: ['other'], pos: 0),
          _m('a', 'A', ex: ['e'], pos: 1),
        ],
      );
      expect(machinesFor(l, 'e').map((m) => m.id), ['a', 'b']);
    });
  });

  group('중량 단계 내림(오프라인)', () {
    test('STEP: 배수로 내림, 이미 유효하면 그대로, 최소 아래는 최소', () {
      expect(floorToStepKg(_step5, 57), 55);
      expect(floorToStepKg(_step5, 55), 55);
      expect(floorToStepKg(_step5, 3), 5); // min 이 없으면 0 은 무효 → 한 단계
      expect(floorToStepKg(const WeightStepProfile(mode: WeightStepMode.STEP, step: 5, min: 10, max: 50), 7), 10);
      expect(floorToStepKg(const WeightStepProfile(mode: WeightStepMode.STEP, step: 5, min: 10, max: 50), 99), 50);
    });

    test('SEGMENTS·LIST: 가장 가까운 아래 값', () {
      const seg = WeightStepProfile(
        mode: WeightStepMode.SEGMENTS,
        segments: [WeightStepSegment(from: 15, to: 50, step: 5), WeightStepSegment(from: 60, to: 170, step: 10)],
      );
      expect(floorToStepKg(seg, 57), 50);
      expect(floorToStepKg(seg, 57.5), 50);
      expect(floorToStepKg(seg, 59), 50);
      expect(floorToStepKg(seg, 64), 60);
      expect(floorToStepKg(seg, 10), 15);
      const list = WeightStepProfile(mode: WeightStepMode.LIST, values: [20, 30, 45]);
      expect(floorToStepKg(list, 44), 30);
      expect(floorToStepKg(list, 45), 45);
      expect(floorToStepKg(const WeightStepProfile(mode: WeightStepMode.LIST), 44), isNull);
    });

    test('LB 프로필은 lb 값으로 내려 kg 로 돌려준다', () {
      const lb = WeightStepProfile(unit: WeightUnit.LB, mode: WeightStepMode.STEP, step: 10);
      // 100kg = 220.46lb → 220lb = 99.79kg
      expect(floorToStepKg(lb, 100), closeTo(99.79, 0.01));
    });

    test('planMachineChange: 지난 기록이 있으면 그 무게, 없으면 단계로 내림, 끝낸 세트는 그대로', () {
      final sets = [
        WorkoutSet(id: 'a', position: 0, weightKg: 57, reps: 10, completedAt: DateTime.utc(2026)),
        const WorkoutSet(id: 'b', position: 1, weightKg: 57, reps: 10, targetWeightKg: 57),
        const WorkoutSet(id: 'c', position: 2, weightKg: 57, reps: 10),
      ];
      final floored = planMachineChange(sets: sets, profile: _step5);
      expect(floored.unfinished.map((w) => w.id), ['b', 'c']);
      expect(floored.newWeights, [55, 55]);
      expect(floored.newTargets, [55, null]); // 목표가 있던 세트만 목표도 같이
      expect(floored.previewFromKg, 57);
      expect(floored.previewToKg, 55);
      expect(floored.fromHistory, isFalse);

      final hist = planMachineChange(
        sets: sets,
        profile: _step5,
        lastOnNewMachine: const [
          WorkoutSet(id: 'x', position: 0, weightKg: 65, reps: 8),
          WorkoutSet(id: 'y', position: 1, weightKg: 65, reps: 8),
        ],
      );
      expect(hist.newWeights, [65, 65]);
      expect(hist.fromHistory, isTrue);
      expect(hist.previewToKg, 65);

      final none = planMachineChange(sets: sets);
      expect(none.changesWeights, isFalse);
      expect(none.previewFromKg, isNull);
    });
  });

  group('운동 화면', () {
    late AppEnv env;

    Future<void> seed({
      List<GymLocation>? gyms,
      String? sessionLocation = 'gA',
      bool withMachineA1 = true,
      int done = 2,
      int total = 3,
      String? superset,
      double kg = 57,
    }) async {
      env.locations.items.addAll(gyms ?? _gyms());
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: sessionLocation);
      final se = await env.sessions.addExercise(
        s.id,
        squat.id,
        machineId: withMachineA1 ? 'mA1' : null,
        machineName: withMachineA1 ? 'MAG 그립 머신' : null,
      );
      if (superset != null) await env.sessions.setExerciseSuperset(se.id, superset);
      for (var i = 0; i < total; i++) {
        await env.sessions.addSet(
          se.id,
          WorkoutSet(
            id: 'w$i',
            position: i,
            weightKg: kg,
            reps: 10,
            targetWeightKg: kg,
            completedAt: i < done ? env.now : null,
          ),
        );
      }
    }

    setUp(() {
      env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
    });

    testWidgets('카드에 기구 칩, 앱바에 장소 칩(현재 장소 이름)', (t) async {
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      expect(find.byKey(const Key('session-location-chip')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('session-location-chip')), matching: find.text('짐박스 강남')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('machine-chip-${se.id}')), matching: find.text('기구 MAG 그립 머신')), findsOneWidget);
    });

    testWidgets('기구를 안 고른 카드는 점선 칩 "기구 선택", 장소가 없으면 안내 글', (t) async {
      await seed(withMachineA1: false);
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      expect(find.descendant(of: find.byKey(Key('machine-chip-${se.id}')), matching: find.text('기구 선택')), findsOneWidget);
    });

    testWidgets('장소가 있는데 정하지 못했으면 칩 대신 안내 글', (t) async {
      env = AppEnv(); // 현재 장소 설정 없음, 기본 장소도 없음
      await seed(
        gyms: [GymLocation(id: 'gX', name: '아무데나', machines: const [])],
        sessionLocation: null,
        withMachineA1: false,
      );
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      expect(find.byKey(Key('machine-chip-${se.id}')), findsNothing);
      expect(find.byKey(Key('machine-need-location-${se.id}')), findsOneWidget);
    });

    testWidgets('"지난번 이 기구" 줄은 같은 종목·같은 machineId 의 마지막 끝난 세션(로컬)에서', (t) async {
      // 지난 세션: MAG 로 55×10,10,9 / 해머로 70×8
      Future<void> past(String machine, List<(double, int)> sets, int daysAgo) async {
        env.now = DateTime.utc(2026, 11, 20).subtract(Duration(days: daysAgo));
        final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
        final se = await env.sessions.addExercise(s.id, squat.id, machineId: machine, machineName: machine);
        for (var i = 0; i < sets.length; i++) {
          await env.sessions.addSet(
            se.id,
            WorkoutSet(id: newId(), position: i, weightKg: sets[i].$1, reps: sets[i].$2, completedAt: env.now),
          );
        }
        await env.sessions.endSession(s.id);
      }

      await past('mA1', [(55, 10), (55, 10), (55, 9)], 2);
      await past('mA2', [(70, 8)], 1);
      env.now = DateTime.utc(2026, 11, 26, 9);
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      expect(find.byKey(Key('machine-last-${se.id}')), findsOneWidget);
      expect(find.textContaining('지난번 이 기구: 55 kg×10,10,9'), findsOneWidget);
    });

    testWidgets('앱바 장소 칩으로 장소를 바꾸면 세션 locationId 가 바뀌고, 기구 없는 카드는 새 장소 기준으로 자동 선택', (t) async {
      await seed(withMachineA1: false);
      await env.pump(t, initial: Routes.session);
      expect((await _active(env)).locationId, 'gA');
      await _tap(t, 'session-location-chip');
      await _tap(t, 'switch-location-gB');
      final s = await _active(env);
      expect(s.locationId, 'gB');
      // 회사 피트니스에는 이 종목에 연결된 기구가 하나뿐이다 → 자동 선택
      expect(s.exercises.single.machineId, 'mB1');
      expect(s.exercises.single.machineName, '케이블 스테이션');
      expect(find.descendant(of: find.byKey(const Key('session-location-chip')), matching: find.text('회사 피트니스')), findsOneWidget);
      expect(env.container.read(settingsProvider).currentLocationId, 'gB');
    });

    testWidgets('이미 고른 기구가 있고 세트를 시작한 카드는 장소를 바꿔도 기구가 그대로', (t) async {
      await seed(); // MAG, 2세트 끝
      await env.pump(t, initial: Routes.session);
      await _tap(t, 'session-location-chip');
      await _tap(t, 'switch-location-gB');
      final s = await _active(env);
      expect(s.locationId, 'gB');
      expect(s.exercises.single.machineId, 'mA1');
    });

    testWidgets('기구 고르기 시트: 이 장소 기구·지정 안 함·접힌 다른 헬스장, 온라인이면 추가 가능', (t) async {
      await seed(withMachineA1: false, done: 0, total: 1);
      await env.pump(t, initial: Routes.session, extraOverrides: [isOnlineProvider.overrideWithValue(true)]);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      expect(find.byKey(const Key('machine-pick-mA1')), findsOneWidget);
      expect(find.byKey(const Key('machine-pick-mA2')), findsOneWidget);
      expect(find.byKey(const Key('machine-pick-none')), findsOneWidget);
      expect(find.byKey(const Key('machine-pick-add')), findsOneWidget);
      expect(find.byKey(const Key('machine-pick-add-offline')), findsNothing);
      expect(find.text('5kg 단계'), findsOneWidget);
      expect(find.text('10kg 단계'), findsOneWidget);
      // 다른 헬스장 기구는 접혀 있다.
      expect(find.byKey(const Key('machine-pick-mB1')), findsNothing);
      await _tap(t, 'machine-pick-others');
      expect(find.byKey(const Key('machine-pick-mB1')), findsOneWidget);
    });

    testWidgets('오프라인이면 기구 추가는 비활성(사유 표시)이고 눌러도 시트가 안 열린다', (t) async {
      await seed(withMachineA1: false, done: 0, total: 1);
      await env.pump(t, initial: Routes.session, extraOverrides: [isOnlineProvider.overrideWithValue(false)]);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      expect(find.byKey(const Key('machine-pick-add')), findsNothing);
      expect(find.byKey(const Key('machine-pick-add-offline')), findsOneWidget);
      expect(find.text(AppLocalizationsKo().machPickAddOffline), findsOneWidget);
      await t.tap(find.byKey(const Key('machine-pick-add-offline')), warnIfMissed: false);
      await settle(t);
      expect(find.byKey(const Key('machine-save')), findsNothing);
      // 오프라인에서도 고르기는 된다.
      await _tap(t, 'machine-pick-mA2');
      await _tap(t, 'machine-pick-submit');
      final s = await _active(env);
      expect(s.exercises.single.machineId, 'mA2');
      expect(s.exercises.single.machineName, '해머스트렝스 머신');
    });

    testWidgets('온라인에서 기구 추가: 그 종목이 미리 연결되고 만들면 바로 선택된다', (t) async {
      await seed(withMachineA1: false, done: 0, total: 1);
      await env.pump(t, initial: Routes.session, extraOverrides: [isOnlineProvider.overrideWithValue(true)]);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-add');
      expect(find.byKey(Key('machine-ex-${squat.id}')), findsOneWidget);
      await t.enterText(find.byKey(const Key('machine-name')), '스미스 머신');
      await t.pump();
      await _tap(t, 'machine-save');
      expect(env.locations.machineCalls.where((c) => c.startsWith('POST gA/')), hasLength(1));
      final s = await _active(env);
      expect(s.exercises.single.machineName, '스미스 머신');
    });

    testWidgets('다른 헬스장 기구를 고르면 장소를 바꿀지 묻고, 확인하면 세션 장소와 기구가 같이 바뀐다', (t) async {
      await seed(withMachineA1: false, done: 0, total: 1);
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-others');
      await _tap(t, 'machine-pick-mB1');
      await _tap(t, 'machine-pick-submit');
      expect(find.byKey(const Key('machine-switch-confirm')), findsOneWidget);
      await _tap(t, 'machine-switch-confirm');
      final s = await _active(env);
      expect(s.locationId, 'gB');
      expect(s.exercises.single.machineId, 'mB1');
    });

    testWidgets('다른 헬스장 기구 선택 후 장소 바꾸기를 취소하면 아무것도 안 바뀐다', (t) async {
      await seed(withMachineA1: false, done: 0, total: 1);
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-others');
      await _tap(t, 'machine-pick-mB1');
      await _tap(t, 'machine-pick-submit');
      await t.tap(find.text(AppLocalizationsKo().commonCancel));
      await settle(t);
      final s = await _active(env);
      expect(s.locationId, 'gA');
      expect(s.exercises.single.machineId, isNull);
    });

    testWidgets('끝낸 세트가 있으면 기본 "남은 세트만": 카드가 둘, 앞 카드 기구 그대로, 새 카드는 남은 1세트·단계 내림 무게·같은 슈퍼세트', (t) async {
      await seed(superset: '1'); // 57kg, 3세트 중 2세트 끝
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA2'); // 해머: 10kg 단계
      await _tap(t, 'machine-pick-submit');
      expect(find.byKey(const Key('machine-change-done')), findsOneWidget);
      // 미리보기 "57 → 50 kg"
      expect(find.descendant(of: find.byKey(const Key('machine-change-hint')), matching: find.textContaining('57 → 50 kg')), findsOneWidget);
      await _tap(t, 'machine-change-submit');
      final s = await _active(env);
      expect(s.exercises, hasLength(2));
      final first = s.exercises[0];
      final second = s.exercises[1];
      expect(first.machineId, 'mA1');
      expect(first.sets, hasLength(2));
      expect(first.sets.every((w) => w.completedAt != null && w.weightKg == 57), isTrue);
      expect(second.machineId, 'mA2');
      expect(second.machineName, '해머스트렝스 머신');
      expect(second.sets, hasLength(1));
      expect(second.sets.single.weightKg, 50);
      expect(second.sets.single.targetWeightKg, 50);
      expect(first.supersetGroup, '1');
      expect(second.supersetGroup, '1');
    });

    testWidgets('실행 취소하면 카드가 다시 하나이고 세트·무게가 원래대로', (t) async {
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA2');
      await _tap(t, 'machine-pick-submit');
      await _tap(t, 'machine-change-submit');
      expect((await _active(env)).exercises, hasLength(2));
      await t.tap(find.text('되돌리기'));
      await settle(t);
      final s = await _active(env);
      expect(s.exercises, hasLength(1));
      expect(s.exercises.single.machineId, 'mA1');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [57, 57, 57]);
      expect(s.exercises.single.sets.map((w) => w.completedAt != null), [true, true, false]);
    });

    testWidgets('"전체를 새 기구로": 카드는 하나, 기구가 바뀌고 끝낸 세트 무게는 그대로, 남은 세트만 내림', (t) async {
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA2');
      await _tap(t, 'machine-pick-submit');
      await _tap(t, 'machine-change-whole');
      await _tap(t, 'machine-change-submit');
      final s = await _active(env);
      expect(s.exercises, hasLength(1));
      expect(s.exercises.single.machineId, 'mA2');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [57, 57, 50]);
    });

    testWidgets('끝낸 세트가 없으면 시트 없이 바로 바꾸고 남은 세트 무게만 내린다(오프라인 단계 내림)', (t) async {
      await seed(done: 0, total: 2);
      await env.pump(t, initial: Routes.session, extraOverrides: [isOnlineProvider.overrideWithValue(false)]);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA2');
      await _tap(t, 'machine-pick-submit');
      expect(find.byKey(const Key('machine-change-submit')), findsNothing);
      final s = await _active(env);
      expect(s.exercises, hasLength(1));
      expect(s.exercises.single.machineId, 'mA2');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [50, 50]);
      // 실행 취소: 기구도 무게도 원래대로
      await t.tap(find.text('되돌리기'));
      await settle(t);
      final back = await _active(env);
      expect(back.exercises.single.machineId, 'mA1');
      expect(back.exercises.single.sets.map((w) => w.weightKg), [57, 57]);
    });

    testWidgets('새 기구로 한 지난 기록이 있으면 그 작업 무게를 쓴다', (t) async {
      env.now = DateTime.utc(2026, 11, 20);
      env.locations.items.addAll(_gyms());
      final past = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final pse = await env.sessions.addExercise(past.id, squat.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      await env.sessions.addSet(pse.id, WorkoutSet(id: 'p1', position: 0, weightKg: 70, reps: 8, completedAt: env.now));
      await env.sessions.endSession(past.id);
      env.now = DateTime.utc(2026, 11, 26, 9);
      env.locations.items.clear();
      await seed(done: 0, total: 2);
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA2');
      await _tap(t, 'machine-pick-submit');
      expect((await _active(env)).exercises.single.sets.map((w) => w.weightKg), [70, 70]);
    });

    testWidgets('기구 지정 안 함: 기구가 비워지고 서버로는 null 로 간다', (t) async {
      await seed(done: 0, total: 1);
      await env.pump(t, initial: Routes.session);
      final se = (await _active(env)).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-none');
      await _tap(t, 'machine-pick-submit');
      final s = await _active(env);
      expect(s.exercises.single.machineId, isNull);
      expect(s.exercises.single.machineName, isNull);
      expect(s.exercises.single.toJson().containsKey('machineId'), isTrue);
    });

    testWidgets('종목을 바꾸면(swap) 기구는 새 종목 기준으로 다시 자동 선택', (t) async {
      env.locations.items.addAll(_gyms());
      // 새 종목(벤치)에는 gA 에 연결 기구가 하나뿐
      env.locations.items[0] = env.locations.items[0].copyWith(
        machines: [..._gyms().first.machines, _m('mA3', '벤치 머신', ex: [bench.id], pos: 2)],
      );
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final se = await env.sessions.addExercise(s.id, squat.id, machineId: 'mA1', machineName: 'MAG 그립 머신');
      await env.pump(t, initial: Routes.session);
      await env.container.read(sessionControllerProvider).swapThisTime(se.id, bench.id);
      await settle(t);
      var cur = await _active(env);
      expect(cur.exercises.single.exerciseId, bench.id);
      expect(cur.exercises.single.machineId, 'mA3');
      // 연결 기구가 없는 종목으로 바꾸면 비운다
      await env.container.read(sessionControllerProvider).swapThisTime(se.id, pullUp.id);
      await settle(t);
      cur = await _active(env);
      expect(cur.exercises.single.machineId, isNull);
      expect(cur.exercises.single.machineName, isNull);
    });

    testWidgets('종목을 추가하면 그 장소의 마지막 기구(없으면 하나뿐인 기구, 그것도 아니면 비움)가 자동 선택', (t) async {
      env.locations.items.addAll(_gyms());
      // 지난 세션에서 해머를 썼다
      env.now = DateTime.utc(2026, 11, 20);
      final past = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      await env.sessions.addExercise(past.id, squat.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      await env.sessions.endSession(past.id);
      env.now = DateTime.utc(2026, 11, 26, 9);
      final cur = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      await env.pump(t, initial: Routes.session);
      final ctrl = env.container.read(sessionControllerProvider);
      expect((await ctrl.addExercise(cur.id, squat.id)).machineId, 'mA2');
      expect((await ctrl.addExercise(cur.id, bench.id)).machineId, isNull);
    });

    testWidgets('기기에 기록이 없어도 서버 lastMachine 이 있으면 그 기구', (t) async {
      env = AppEnv(
        settings: const Settings(
          currentLocationId: 'gA',
          lastMachine: {
            'gA': {'ex-squat': 'mA2'},
          },
        ),
      );
      env.locations.items.addAll(_gyms());
      final cur = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      await env.pump(t, initial: Routes.session);
      expect((await env.container.read(sessionControllerProvider).addExercise(cur.id, squat.id)).machineId, 'mA2');
    });

    testWidgets('세션 요약·기록 상세에 기구 이름', (t) async {
      await seed(done: 1, total: 1);
      final s = await _active(env);
      await env.sessions.endSession(s.id);
      await env.pump(t, initial: Routes.sessionSummary(s.id));
      expect(find.byKey(Key('summary-machine-${s.exercises.single.id}')), findsOneWidget);
      expect(find.textContaining('MAG 그립 머신'), findsWidgets);
      env.router.go(Routes.sessionDetail(s.id));
      await settle(t);
      expect(find.byKey(Key('detail-machine-${s.exercises.single.id}')), findsOneWidget);
    });
  });

  test('step_note: 기구가 정해진 카드는 "계산 57 → 50"만 남기고 장소·기구 이름은 뺀다', () {
    final l = AppLocalizationsKo();
    const n = PlanStepNote(rawKg: 57, targetKg: 50, label: '짐박스 강남 · MAG 그립 머신');
    expect(stepNoteLine(l, n, WeightUnit.KG), '계산 57 kg → 50 kg · 짐박스 강남 · MAG 그립 머신');
    expect(stepNoteLine(l, n, WeightUnit.KG, machineChosen: true), '계산 57 kg → 50 kg');
  });

  group('DTO', () {
    test('Settings.lastMachine 을 읽고 캐시엔 싣지만 PUT 본문엔 빼며, 모양이 이상하면 무시', () {
      final s = Settings.fromJson({
        'lastMachine': {
          'gA': {'ex1': 'mA1', 'ex2': 5},
          'gB': 'oops',
        },
      });
      expect(s.lastMachine, {
        'gA': {'ex1': 'mA1'},
      });
      expect(s.toJson()['lastMachine'], isNotNull);
      expect(s.toPutJson().containsKey('lastMachine'), isFalse);
      expect(Settings.fromJson(const {}).lastMachine, isEmpty);
      expect(s.copyWith(currentLocationId: () => 'x').lastMachine, s.lastMachine);
    });

    test('PlannedExercise machine·machineOptions 를 읽고 왕복한다, 없으면 비어 있다', () {
      final e = PlannedExercise.fromJson({
        'key': 'squat',
        'exerciseId': 'ex1',
        'accessory': false,
        'sets': <Object?>[],
        'machine': {'id': 'mA1', 'name': 'MAG', 'source': 'ONLY'},
        'machineOptions': [
          {
            'id': 'mA1',
            'name': 'MAG',
            'weightSteps': {'unit': 'KG', 'mode': 'STEP', 'step': 5},
            'emptyWeightKg': 20,
            'loadBasis': 'PER_SIDE',
          },
          {'id': 'mA2', 'name': '해머'},
          {'name': 'id 없음'},
        ],
      });
      expect(e.machine!.source, 'ONLY');
      expect(e.machineOptions, hasLength(2));
      expect(e.machineOptions.first.weightSteps, _step5);
      expect(e.machineOptions.first.emptyWeightKg, 20.0);
      expect(e.machineOptions.first.loadBasis, LoadBasis.PER_SIDE);
      final back = PlannedExercise.fromJson(e.toJson());
      expect(back.machine!.id, 'mA1');
      expect(back.machineOptions.map((o) => o.id), ['mA1', 'mA2']);
      final old = PlannedExercise.fromJson({'key': 'k', 'accessory': false, 'sets': <Object?>[]});
      expect(old.machine, isNull);
      expect(old.machineOptions, isEmpty);
    });

    test('SessionExercise·Session toJson 은 null 이어도 키를 싣는다', () {
      const se = SessionExercise(id: 'a', exerciseId: 'e', position: 0);
      expect(se.toJson().containsKey('machineId'), isTrue);
      expect(se.toJson().containsKey('machineName'), isTrue);
      final s = Session(id: 's', startedAt: DateTime.utc(2026), tz: 'Asia/Seoul');
      expect(s.toJson().containsKey('locationId'), isTrue);
      expect(s.toJson()['locationId'], isNull);
    });
  });
}
