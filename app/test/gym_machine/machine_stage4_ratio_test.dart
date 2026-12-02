// 종목–기구 연동 4단계 앱(contracts/v1.2/gym-machine-stage4-ratio.md 4절·5절):
// 계획·기구·설정 DTO 파싱(모두 선택), 기구 변경 비율 계산(기준 무게 × 비율 → 단계 내림, UNKNOWN 일 때만 지난 기록),
// 운동 카드 비율 글·FIRST_USE, 기구 고르기 행 비율, 장소 상세 비율 줄과 비율 시트, 세션 저장에 machineRatio 를 보내지 않음.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/drift_repositories.dart';
import 'package:fitlog/features/session/machine_logic.dart';
import 'package:fitlog/features/session/machine_picker.dart';
import 'package:fitlog/features/session/machine_ratio.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';
import '../b3/fake_server.dart' show SpySync;
import '../support/app_env.dart';
import '../support/fixed_providers.dart';

const _step2_5 = WeightStepProfile(mode: WeightStepMode.STEP, step: 2.5);
const _step5 = WeightStepProfile(mode: WeightStepMode.STEP, step: 5);

MachineRatio _r(double v, String source, {int? n, ({String id, String name})? base}) =>
    MachineRatio(value: v, source: source, basisSessions: n, baseMachine: base);

WorkoutSet _set(String id, double kg, {String? key, bool done = false, bool warmup = false}) => WorkoutSet(
  id: id,
  position: 0,
  weightKg: kg,
  reps: 10,
  targetWeightKg: kg,
  plannedSetKey: key,
  isWarmup: warmup,
  completedAt: done ? DateTime.utc(2026, 12, 2) : null,
);

String textOf(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data ?? '';

void main() {
  group('SettingsController.setBaseMachine', () {
    late FakeAdapter a;
    ProviderContainer make() =>
        authContainer(adapter: a, extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))]);
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      a = FakeAdapter((o) async => json(const Settings().toJson()));
    });

    test('merge-patch 로 그 종목만 보내고 성공하면 로컬 상태·캐시를 갱신, null 이면 키를 null 로 보내 지운다', () async {
      final c = make();
      final n = c.read(settingsProvider.notifier);
      await n.setBaseMachine('ex-1', 'm1');
      expect(a.log.single.data, {
        'baseMachine': {'ex-1': 'm1'},
      });
      expect(c.read(settingsProvider).baseMachine, {'ex-1': 'm1'});
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(settingsCacheKey)!)['baseMachine'], {'ex-1': 'm1'});
      await n.setBaseMachine('ex-1', null);
      expect(a.log.last.data, {
        'baseMachine': {'ex-1': null},
      });
      expect(c.read(settingsProvider).baseMachine, isEmpty);
    });
  });

  group('DTO 파싱(모두 선택, 옛 응답 그대로)', () {
    test('PlannedSet baseWeightKg, 없으면 null, 모르는 키(TM 퍼센트 등)는 무시하고 되돌려 쓸 때도 안전', () {
      final s = PlannedSet.fromJson({
        'plannedSetKey': 'A.0.0',
        'targetReps': 5,
        'targetWeightKg': 42.5,
        'baseWeightKg': 50,
        'tmPercent': 85,
      });
      expect(s.baseWeightKg, 50);
      expect(s.toJson()['baseWeightKg'], 50);
      final old = PlannedSet.fromJson({'plannedSetKey': 'A.0.1', 'targetReps': 5});
      expect(old.baseWeightKg, isNull);
      expect(old.toJson().containsKey('baseWeightKg'), isFalse);
    });

    test('PlannedExercise machine.ratio · machineOptions[].ratio · machineNote', () {
      final e = PlannedExercise.fromJson({
        'key': 'A.0',
        'exerciseId': 'ex1',
        'accessory': false,
        'sets': [],
        'machine': {
          'id': 'm2',
          'name': '해머',
          'source': 'LAST_USED',
          'ratio': {
            'value': 1.2,
            'source': 'AUTO',
            'basisSessions': 3,
            'baseMachine': {'id': 'm1', 'name': 'MAG'},
          },
        },
        'machineOptions': [
          {'id': 'm1', 'name': 'MAG', 'ratio': {'value': 1, 'source': 'BASE'}},
          {'id': 'm2', 'name': '해머', 'ratio': {'value': '0.9', 'source': 'MANUAL'}},
          {'id': 'm3', 'name': '케이블'},
        ],
        'machineNote': 'FIRST_USE',
      });
      expect(e.machine!.ratio, _r(1.2, 'AUTO', n: 3, base: (id: 'm1', name: 'MAG')));
      expect(e.machineOptions[0].ratio!.isBase, isTrue);
      expect(e.machineOptions[1].ratio!.value, 0.9);
      expect(e.machineOptions[1].ratio!.isManual, isTrue);
      expect(e.machineOptions[2].ratio, isNull);
      expect(e.firstUseMachine, isTrue);
      // 캐시로 저장했다 다시 읽어도 같다.
      final back = PlannedExercise.fromJson(e.toJson());
      expect(back.machine!.ratio, e.machine!.ratio);
      expect(back.machineOptions[1].ratio, e.machineOptions[1].ratio);
      expect(back.machineNote, 'FIRST_USE');
      // 옛 응답.
      final old = PlannedExercise.fromJson({
        'key': 'A.0',
        'accessory': false,
        'sets': [],
        'machine': {'id': 'm1', 'name': 'MAG'},
      });
      expect(old.machine!.ratio, isNull);
      expect(old.machineNote, isNull);
      expect(old.firstUseMachine, isFalse);
    });

    test('MachineRatio: 모르는 source 는 그대로 두고, 값이 이상하면 null', () {
      expect(MachineRatio.tryFromJson({'value': 1.1, 'source': 'FUTURE'})!.source, 'FUTURE');
      expect(MachineRatio.tryFromJson({'value': 1.1})!.isUnknown, isTrue);
      expect(MachineRatio.tryFromJson({'value': 'x', 'source': 'AUTO'}), isNull);
      expect(MachineRatio.tryFromJson({'value': 0, 'source': 'AUTO'}), isNull);
      expect(MachineRatio.tryFromJson('x'), isNull);
      expect(_r(1, 'BASE').showsOnCard, isFalse);
      expect(_r(1, 'NONE').showsOnCard, isFalse);
      expect(_r(0.85, 'AUTO').showsOnCard, isTrue);
      expect(_r(0.85, 'AUTO').percent, 85);
    });

    test('GymMachine ratioOverride·ratios 파싱, PATCH 는 바뀔 때만(null 은 지움), POST 본문엔 ratios 가 없고 캐시엔 있다', () {
      final m = GymMachine.fromJson({
        'id': 'm2',
        'name': '해머',
        'exerciseIds': ['ex1'],
        'ratioOverride': 0.9,
        'ratios': [
          {'exerciseId': 'ex1', 'value': 0.9, 'source': 'MANUAL'},
          {'exerciseId': 'ex2', 'value': 1.2, 'source': 'AUTO', 'basisSessions': 4},
        ],
      });
      expect(m.ratioOverride, 0.9);
      expect(m.ratioFor('ex1')!.isManual, isTrue);
      expect(m.ratioFor('ex2')!.basisSessions, 4);
      expect(m.ratioFor('nope'), isNull);
      expect(m.toJson()['ratioOverride'], 0.9);
      expect(m.toJson().containsKey('ratios'), isFalse);
      final cached = GymMachine.fromJson(m.toCacheJson());
      expect(cached.ratios, m.ratios);
      expect(cached.ratioOverride, 0.9);

      expect(GymMachine.patchBody(m, m), isEmpty);
      expect(GymMachine.patchBody(m, m.copyWith(ratioOverride: () => 1.1)), {'ratioOverride': 1.1});
      final cleared = GymMachine.patchBody(m, m.copyWith(ratioOverride: () => null));
      expect(cleared, {'ratioOverride': null});
      expect(cleared.containsKey('ratioOverride'), isTrue);
      // 옛 응답.
      final old = GymMachine.fromJson({'id': 'm1', 'name': 'MAG'});
      expect(old.ratioOverride, isNull);
      expect(old.ratios, isEmpty);
      expect(old.toJson().containsKey('ratioOverride'), isFalse);
    });

    test('GymLocation 캐시 왕복에 ratios 가 남는다', () {
      final loc = GymLocation(
        id: 'g',
        name: 'g',
        machines: [
          GymMachine(id: 'm', name: 'm', exerciseIds: const ['e'], ratios: {'e': _r(0.85, 'AUTO', n: 2)}),
        ],
      );
      final back = GymLocation.fromJson(loc.toJson());
      expect(back.machines.single.ratioFor('e'), _r(0.85, 'AUTO', n: 2));
    });

    test('설정 baseMachine: 파싱·캐시 왕복, PUT 본문에서는 빠진다', () {
      final s = Settings.fromJson({
        'baseMachine': {'ex1': 'm1', 'ex2': null},
      });
      expect(s.baseMachine, {'ex1': 'm1'});
      expect(Settings.fromJson(s.toJson()).baseMachine, {'ex1': 'm1'});
      expect(s.toPutJson().containsKey('baseMachine'), isFalse);
      expect(const Settings().baseMachine, isEmpty);
    });
  });

  group('기구 변경 비율 계산', () {
    // 5절: 엔진 무게 50, 해머 비율 0.85 → 42.5 → 단계 내림.
    test('기준 50kg × 0.85 = 42.5 → 2.5kg 단계 내림 42.5, 5kg 단계면 40', () {
      final sets = [_set('a', 55, key: 'A.0.0'), _set('b', 55, key: 'A.0.1')];
      final p = planMachineChange(
        sets: sets,
        profile: _step2_5,
        newRatio: _r(0.85, 'AUTO', n: 4),
        baseWeights: {'A.0.0': 50, 'A.0.1': 50},
      );
      expect(p.newWeights, [42.5, 42.5]);
      expect(p.newTargets, [42.5, 42.5]);
      expect(p.previewFromKg, 55);
      expect(p.previewToKg, 42.5);
      expect(p.ratioPercent, 85);
      expect(p.fromRatio, isTrue);
      expect(p.fromHistory, isFalse);
      final p5 = planMachineChange(
        sets: sets,
        profile: _step5,
        newRatio: _r(0.85, 'AUTO'),
        baseWeights: {'A.0.0': 50, 'A.0.1': 50},
      );
      expect(p5.newWeights, [40, 40]);
    });

    test('미리보기 예: 55 → 47.5 kg (비율 85%)', () {
      final p = planMachineChange(
        sets: [_set('a', 55, key: 'k')],
        profile: _step2_5,
        newRatio: _r(0.85, 'MANUAL'),
        baseWeights: {'k': 56},
      );
      expect(p.previewFromKg, 55);
      expect(p.previewToKg, 47.5);
      expect(p.ratioPercent, 85);
    });

    test('비율이 있으면 새 기구 지난 기록보다 비율이 먼저(지난 기록 우선 제거)', () {
      final p = planMachineChange(
        sets: [_set('a', 55, key: 'k')],
        profile: _step2_5,
        lastOnNewMachine: [_set('h', 100)],
        newRatio: _r(0.85, 'AUTO'),
        baseWeights: {'k': 50},
      );
      expect(p.newWeights, [42.5]);
      expect(p.fromHistory, isFalse);
    });

    test('비율이 UNKNOWN 이면 지난 기록, 기록도 없으면 단계 내림(지금까지와 같다)', () {
      final sets = [_set('a', 57, key: 'k')];
      final h = planMachineChange(
        sets: sets,
        profile: _step5,
        lastOnNewMachine: [_set('h', 70)],
        newRatio: _r(1, 'UNKNOWN'),
        baseWeights: {'k': 57},
      );
      expect(h.newWeights, [70]);
      expect(h.fromHistory, isTrue);
      expect(h.ratioPercent, isNull);
      final s = planMachineChange(
        sets: sets,
        profile: _step5,
        newRatio: _r(1, 'UNKNOWN'),
        baseWeights: {'k': 57},
      );
      expect(s.newWeights, [55]);
    });

    test('기준 무게(baseWeightKg)가 없으면 옛 동작: 지난 기록 → 단계 내림', () {
      final sets = [_set('a', 57, key: 'k')];
      final h = planMachineChange(
        sets: sets,
        profile: _step5,
        lastOnNewMachine: [_set('h', 70)],
        newRatio: _r(0.85, 'AUTO'),
      );
      expect(h.newWeights, [70]);
      expect(h.fromHistory, isTrue);
      final s = planMachineChange(sets: sets, profile: _step5, newRatio: _r(0.85, 'AUTO'));
      expect(s.newWeights, [55]);
      // 계획 세트가 아닌(키 없는) 세트도 옛 동작.
      final free = planMachineChange(
        sets: [_set('f', 57)],
        profile: _step5,
        newRatio: _r(0.85, 'AUTO'),
        baseWeights: {'k': 50},
      );
      expect(free.newWeights, [55]);
    });

    test('비율 정보가 아예 없으면(옛 서버·기구 없음) 옛 동작', () {
      final p = planMachineChange(sets: [_set('a', 57, key: 'k')], profile: _step5, baseWeights: {'k': 50});
      expect(p.newWeights, [55]);
      expect(p.ratioPercent, isNull);
    });

    test('끝낸 세트는 건드리지 않고, 비율 NONE(기준 기구 없음)은 1.00 으로 기준 무게를 그대로 쓴다', () {
      final p = planMachineChange(
        sets: [_set('a', 60, key: 'k0', done: true), _set('b', 60, key: 'k1')],
        profile: _step5,
        newRatio: _r(1, 'NONE'),
        baseWeights: {'k0': 50, 'k1': 50},
      );
      expect(p.unfinished.map((w) => w.id), ['b']);
      expect(p.newWeights, [50]);
    });

    test('ratioWeightKg: 단계가 없으면 0.5kg 단위로 내림, 부동소수 오차에도 42.5', () {
      expect(ratioWeightKg(50, 0.85, null), 42.5);
      expect(ratioWeightKg(48, 0.85, null), 40.5);
      expect(ratioWeightKg(50, 0.85, _step2_5), 42.5);
      expect(clampRatio(0.299), 0.3);
      expect(clampRatio(3.2), 3.0);
      expect(clampRatio(0.8500001), 0.85);
    });

    test('resolveMachineRatio: 장소 캐시 → 계획 시점 값, 기구 없으면 null', () {
      final loc = GymLocation(
        id: 'g',
        name: 'g',
        machines: [
          GymMachine(id: 'm1', name: 'MAG', exerciseIds: const ['e'], ratios: {'e': _r(1, 'BASE')}),
          const GymMachine(id: 'm2', name: '해머', exerciseIds: ['e']),
        ],
      );
      final plan = PlanRatioInfo(
        optionRatios: {
          'A.0': {'m2': _r(1.2, 'AUTO')},
        },
      );
      MachineRatio? at(String? id) =>
          resolveMachineRatio(machineId: id, exerciseId: 'e', locations: [loc], plan: plan, liftKey: 'A.0');
      expect(at('m1')!.isBase, isTrue);
      expect(at('m2'), _r(1.2, 'AUTO'));
      expect(at(null), isNull);
      expect(at('zzz'), isNull);
    });

    test('PlanRatioInfo: 계획에서 모으고 JSON 왕복', () {
      const plan = PlannedWorkout(
        instanceId: 'i',
        planSeq: 1,
        dayIndex: 0,
        dayKey: 'A',
        dayName: 'A',
        week: 1,
        cycle: 1,
        exercises: [
          PlannedExercise(
            key: 'A.0',
            exerciseId: 'e',
            accessory: false,
            sets: [PlannedSet(plannedSetKey: 'A.0.0', targetReps: 8, isAmrap: false, isWarmup: false, baseWeightKg: 50, targetWeightKg: 42.5)],
            machine: PlannedMachine(id: 'm2', name: '해머', ratio: MachineRatio(value: 0.85, source: 'UNKNOWN')),
            machineOptions: [PlannedMachineOption(id: 'm1', name: 'MAG', ratio: MachineRatio(value: 1, source: 'BASE'))],
            machineNote: 'FIRST_USE',
          ),
        ],
      );
      final info = PlanRatioInfo.fromPlan(plan);
      expect(info.baseWeights, {'A.0.0': 50});
      expect(info.notes, {'A.0': 'FIRST_USE'});
      expect(info.ratioOf('A.0', 'm1')!.isBase, isTrue);
      expect(info.ratioOf('A.0', 'm2')!.isUnknown, isTrue);
      final back = PlanRatioInfo.fromJson((jsonDecode(jsonEncode(info.toJson())) as Map).cast());
      expect(back.baseWeights, info.baseWeights);
      expect(back.notes, info.notes);
      expect(back.ratioOf('A.0', 'm1'), info.ratioOf('A.0', 'm1'));
      expect(back.ratioOf('A.0', 'm2'), info.ratioOf('A.0', 'm2'));
      expect(const PlanRatioInfo().isEmpty, isTrue);
    });

    test('PlanRatioStore: 저장하고 다시 읽는다(앱을 껐다 켜도 오프라인 기구 변경 가능)', () async {
      SharedPreferences.setMockInitialValues({});
      const info = PlanRatioInfo(baseWeights: {'A.0.0': 50}, notes: {'A.0': 'FIRST_USE'});
      await PlanRatioStore.save('s1', info);
      final got = await PlanRatioStore.load('s1');
      expect(got!.baseWeights, {'A.0.0': 50});
      expect(got.notes, {'A.0': 'FIRST_USE'});
      expect(await PlanRatioStore.load('nope'), isNull);
    });
  });

  group('세션 저장에 machineRatio 를 보내지 않는다', () {
    test('세션·종목 payload 에 machineRatio 키가 없다(서버가 채운다)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = DriftSessionRepository(db, SpySync(), clock: () => DateTime.utc(2026, 12, 2, 1));
      final s = await repo.startSession(tz: 'Asia/Seoul');
      final se = await repo.addExercise(s.id, 'ex1', machineId: 'm2', machineName: '해머');
      final rows = await (db.select(db.outbox)..where((t) => t.entity.equals('session_exercise') & t.entityId.equals(se.id))).get();
      for (final r in rows) {
        final p = (jsonDecode(r.payload!) as Map).cast<String, Object?>();
        expect(p.containsKey('machineRatio'), isFalse);
        expect(p['machineId'], 'm2');
      }
      expect(rows, isNotEmpty);
      expect(jsonEncode(se.toJson()).contains('machineRatio'), isFalse);
    });
  });

  group('화면', () {
    late AppEnv env;
    late Session session;

    GymMachine mach(String id, String name, {WeightStepProfile? steps, MachineRatio? ratio, double? override, int pos = 0}) =>
        GymMachine(
          id: id,
          name: name,
          exerciseIds: [squat.id],
          weightSteps: steps,
          position: pos,
          ratioOverride: override,
          ratios: ratio == null ? const {} : {squat.id: ratio},
        );

    List<GymLocation> gyms({MachineRatio? hammer, double? hammerOverride, MachineRatio? mag}) => [
      GymLocation(
        id: 'gA',
        name: '짐박스 강남',
        isDefault: true,
        machines: [
          mach('mA1', 'MAG 그립 머신', steps: _step5, ratio: mag ?? _r(1, 'BASE', base: (id: 'mA1', name: 'MAG 그립 머신')), pos: 0),
          mach('mA2', '해머스트렝스 머신', steps: _step2_5, ratio: hammer, override: hammerOverride, pos: 1),
        ],
      ),
    ];

    PlannedWorkout planOf({String? note, MachineRatio? ratio, int sets = 3, double target = 55, double base = 56}) => PlannedWorkout(
      instanceId: 'inst',
      planSeq: 1,
      dayIndex: 0,
      dayKey: 'A',
      dayName: 'A',
      week: 1,
      cycle: 1,
      exercises: [
        PlannedExercise(
          key: 'A.0',
          exerciseId: squat.id,
          accessory: false,
          sets: [
            for (var i = 0; i < sets; i++)
              PlannedSet(
                plannedSetKey: 'A.0.$i',
                targetReps: 10,
                isAmrap: false,
                isWarmup: false,
                targetWeightKg: target,
                baseWeightKg: base,
              ),
          ],
          machine: PlannedMachine(id: 'mA1', name: 'MAG 그립 머신', source: 'LAST_USED', ratio: ratio),
          machineNote: note,
        ),
      ],
    );

    /// 계획으로 세션을 만들고, 앞 [done]개 세트를 끝낸 것으로 한다. 계획 비율 정보는 시작 때처럼 메모리에 둔다.
    Future<List<Override>> seed(PlannedWorkout plan, {int done = 0, List<GymLocation>? g}) async {
      env.locations.items.addAll(g ?? gyms());
      session = await env.sessions.startSession(tz: 'Asia/Seoul', plan: plan, locationId: 'gA');
      final se = session.exercises.single;
      for (var i = 0; i < done; i++) {
        await env.sessions.updateSet(se.sets[i].copyWith(completedAt: () => env.now));
      }
      final info = PlanRatioInfo.fromPlan(plan);
      return [
        planRatioInfoProvider.overrideWith((ref) => {session.id: info}),
        isOnlineProvider.overrideWithValue(false), // 오프라인: 캐시된 계획·장소만으로 계산
      ];
    }

    Future<void> tap(WidgetTester t, String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await settle(t);
    }

    setUp(() {
      env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
    });

    testWidgets('운동 카드: 기준 기구는 비율 글이 없다(BASE)', (t) async {
      final o = await seed(planOf());
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      expect(find.byKey(Key('machine-chip-${se.id}')), findsOneWidget);
      expect(find.byKey(Key('machine-ratio-${se.id}')), findsNothing);
      expect(find.byKey(Key('machine-first-use-${se.id}')), findsNothing);
    });

    testWidgets('운동 카드: AUTO 면 "기준 대비 85%", MANUAL 이면 "직접 85%"', (t) async {
      final o = await seed(planOf(), g: gyms());
      // 카드의 기구를 해머로.
      await env.sessions.setExerciseMachine(session.exercises.single.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      env.locations.items
        ..clear()
        ..addAll(gyms(hammer: _r(0.85, 'AUTO', n: 4)));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      expect(textOf(t, 'machine-ratio-${se.id}'), '기준 대비 85%');
    });

    testWidgets('운동 카드: MANUAL 은 "직접 85%"', (t) async {
      final o = await seed(planOf());
      await env.sessions.setExerciseMachine(session.exercises.single.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      env.locations.items
        ..clear()
        ..addAll(gyms(hammer: _r(0.85, 'MANUAL'), hammerOverride: 0.85));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      expect(find.text('직접 85%'), findsOneWidget);
      expect(find.byKey(Key('machine-ratio-${se.id}')), findsOneWidget);
    });

    testWidgets('운동 카드: 장소 캐시에 비율이 없으면 계획이 준 비율을 쓴다', (t) async {
      final o = await seed(planOf(ratio: _r(0.9, 'AUTO', n: 2)), g: [
        GymLocation(
          id: 'gA',
          name: '짐박스 강남',
          isDefault: true,
          machines: [GymMachine(id: 'mA1', name: 'MAG 그립 머신', exerciseIds: [squat.id], position: 0)],
        ),
      ]);
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      expect(find.text('기준 대비 90%'), findsOneWidget);
    });

    testWidgets('운동 카드: FIRST_USE 한 줄은 끝낸 세트가 없을 때만', (t) async {
      final o = await seed(planOf(note: 'FIRST_USE', ratio: _r(1, 'UNKNOWN')));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      expect(find.text('처음 쓰는 기구예요 · 첫 세트로 무게를 확인하세요'), findsOneWidget);
      expect(find.byKey(Key('machine-first-use-${se.id}')), findsOneWidget);
    });

    testWidgets('운동 카드: 첫 세트를 끝내면 FIRST_USE 한 줄이 사라진다', (t) async {
      final o = await seed(planOf(note: 'FIRST_USE', ratio: _r(1, 'UNKNOWN')), done: 1);
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      expect(find.text('처음 쓰는 기구예요 · 첫 세트로 무게를 확인하세요'), findsNothing);
    });

    testWidgets('기구 고르기 행에 비율: 기준 기구 · 기준 대비 85% · 비율 모름 · 직접', (t) async {
      final o = await seed(planOf(), g: gyms(hammer: _r(0.85, 'AUTO', n: 3)));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      expect(textOf(t, 'machine-pick-sub-mA1'), contains('기준 기구'));
      expect(textOf(t, 'machine-pick-sub-mA2'), contains('기준 대비 85%'));
    });

    testWidgets('기구 고르기 행: 비율 모름(UNKNOWN)과 직접(MANUAL)', (t) async {
      final o = await seed(planOf(), g: gyms(hammer: _r(1, 'UNKNOWN')));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      expect(textOf(t, 'machine-pick-sub-mA2'), contains('비율 모름'));
    });

    testWidgets('기구 변경(오프라인): 55 → 47.5 kg (비율 85%) 미리보기, 적용하면 남은 세트가 기준 × 비율을 단계 내림한 무게', (t) async {
      // 끝낸 세트 1개(MAG 55), 남은 2세트는 기준 56kg → 해머 0.85 → 47.6 → 2.5kg 단계 내림 47.5.
      final o = await seed(planOf(), done: 1, g: gyms(hammer: _r(0.85, 'AUTO', n: 4)));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      await tap(t, 'machine-pick-mA2');
      await tap(t, 'machine-pick-submit');
      expect(
        find.descendant(of: find.byKey(const Key('machine-change-hint')), matching: find.textContaining('55 → 47.5 kg (비율 85%)')),
        findsOneWidget,
      );
      await tap(t, 'machine-change-whole');
      await tap(t, 'machine-change-submit');
      final s = (await env.sessions.watchActiveSession().first)!;
      expect(s.exercises.single.machineId, 'mA2');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [55, 47.5, 47.5]);
      expect(s.exercises.single.sets.skip(1).map((w) => w.targetWeightKg), [47.5, 47.5]);
    });

    testWidgets('기구 변경: 비율이 UNKNOWN 이면 새 기구로 한 지난 기록을 쓴다', (t) async {
      env.now = DateTime.utc(2026, 11, 20);
      env.locations.items.addAll(gyms());
      final past = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final pse = await env.sessions.addExercise(past.id, squat.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      await env.sessions.addSet(pse.id, WorkoutSet(id: 'p1', position: 0, weightKg: 70, reps: 8, completedAt: env.now));
      await env.sessions.endSession(past.id);
      env.now = DateTime.utc(2026, 11, 26, 9);
      env.locations.items.clear();
      final o = await seed(planOf(), done: 1, g: gyms(hammer: _r(1, 'UNKNOWN')));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      await tap(t, 'machine-pick-mA2');
      await tap(t, 'machine-pick-submit');
      expect(find.descendant(of: find.byKey(const Key('machine-change-hint')), matching: find.textContaining('이 기구 지난 기록 기준')), findsOneWidget);
      await tap(t, 'machine-change-whole');
      await tap(t, 'machine-change-submit');
      final s = (await env.sessions.watchActiveSession().first)!;
      expect(s.exercises.single.sets.map((w) => w.weightKg), [55, 70, 70]);
    });

    testWidgets('기구 변경: 비율이 있어도 새 기구 지난 기록(70)이 아니라 비율 계산을 쓴다', (t) async {
      env.now = DateTime.utc(2026, 11, 20);
      env.locations.items.addAll(gyms());
      final past = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final pse = await env.sessions.addExercise(past.id, squat.id, machineId: 'mA2', machineName: '해머스트렝스 머신');
      await env.sessions.addSet(pse.id, WorkoutSet(id: 'p1', position: 0, weightKg: 70, reps: 8, completedAt: env.now));
      await env.sessions.endSession(past.id);
      env.now = DateTime.utc(2026, 11, 26, 9);
      env.locations.items.clear();
      final o = await seed(planOf(), done: 1, g: gyms(hammer: _r(0.85, 'MANUAL'), hammerOverride: 0.85));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      await tap(t, 'machine-pick-mA2');
      await tap(t, 'machine-pick-submit');
      await tap(t, 'machine-change-whole');
      await tap(t, 'machine-change-submit');
      final s = (await env.sessions.watchActiveSession().first)!;
      expect(s.exercises.single.sets.map((w) => w.weightKg), [55, 47.5, 47.5]);
    });

    testWidgets('기구 변경(끝낸 세트 없음): 시트 없이 바로 비율로 조정하고 실행 취소하면 원래 무게', (t) async {
      final o = await seed(planOf(sets: 2), g: gyms(hammer: _r(0.85, 'AUTO', n: 4)));
      await env.pump(t, initial: Routes.session, extraOverrides: o);
      final se = session.exercises.single;
      await tap(t, 'machine-chip-${se.id}');
      await tap(t, 'machine-pick-mA2');
      await tap(t, 'machine-pick-submit');
      expect(find.byKey(const Key('machine-change-submit')), findsNothing);
      var s = (await env.sessions.watchActiveSession().first)!;
      expect(s.exercises.single.sets.map((w) => w.weightKg), [47.5, 47.5]);
      await t.tap(find.text('되돌리기'));
      await settle(t);
      s = (await env.sessions.watchActiveSession().first)!;
      expect(s.exercises.single.machineId, 'mA1');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [55, 55]);
    });
  });

  group('장소 상세: 비율 줄과 비율 시트', () {
    late AppEnv env;
    FixedSettings fixedOf() => env.container.read(settingsProvider.notifier) as FixedSettings;

    GymMachine mach(String id, String name, {MachineRatio? ratio, double? override, bool two = false}) => GymMachine(
      id: id,
      name: name,
      exerciseIds: [squat.id, if (two) pullUp.id],
      ratioOverride: override,
      ratios: {
        squat.id: ?ratio,
        if (two) pullUp.id: _r(1, 'UNKNOWN'),
      },
    );

    Future<void> open(WidgetTester t, List<GymMachine> machines, {Settings settings = const Settings()}) async {
      env = AppEnv(settings: settings);
      env.locations.items.add(GymLocation(id: 'g1', name: '짐박스', isDefault: true, machines: machines));
      await env.pump(
        t,
        initial: Routes.locations,
        extraOverrides: [
          isOnlineProvider.overrideWithValue(true),
        ],
      );
      await t.tap(find.byKey(const Key('location-row-g1')));
      await settle(t);
    }

    Future<void> tap(WidgetTester t, String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await settle(t);
    }

    testWidgets('연결 종목마다 줄: 자동(기록 n회) · 직접 · 기준 기구 · 비율 모름, NONE 은 줄 없음', (t) async {
      await open(t, [
        mach('m1', 'MAG', ratio: _r(1, 'BASE')),
        mach('m2', '해머', ratio: _r(0.85, 'AUTO', n: 4)),
        mach('m3', '케이블', ratio: _r(0.9, 'MANUAL'), override: 0.9),
        mach('m4', '스미스', ratio: _r(1, 'UNKNOWN')),
        mach('m5', '레그프레스', ratio: _r(1, 'NONE')),
      ]);
      expect(find.text('스쿼트 · 기준 기구'), findsOneWidget);
      expect(find.text('스쿼트 · 기준 대비 85% (자동, 기록 4회)'), findsOneWidget);
      expect(find.text('스쿼트 · 기준 대비 90% (직접)'), findsOneWidget);
      expect(find.text('스쿼트 · 비율 모름'), findsOneWidget);
      expect(find.byKey(const Key('machine-ratio-m5-ex-squat')), findsNothing);
    });

    testWidgets('종목이 여럿이면 종목마다 따로 줄', (t) async {
      await open(t, [mach('m2', '해머', ratio: _r(0.85, 'AUTO', n: 4), two: true)]);
      expect(find.byKey(const Key('machine-ratio-m2-ex-squat')), findsOneWidget);
      expect(find.byKey(Key('machine-ratio-m2-${pullUp.id}')), findsOneWidget);
    });

    testWidgets('줄을 누르면 비율 시트: 지금 비율을 퍼센트로, ±5·±1 로 고치고 저장하면 ratioOverride 만 PATCH', (t) async {
      await open(t, [mach('m1', 'MAG', ratio: _r(1, 'BASE')), mach('m2', '해머', ratio: _r(0.85, 'AUTO', n: 4))]);
      await tap(t, 'machine-ratio-m2-ex-squat');
      expect(textOf(t, 'ratio-value'), '기준 대비 85%');
      await tap(t, 'ratio-step-p5');
      await tap(t, 'ratio-step-p1');
      await tap(t, 'ratio-step-m1');
      await tap(t, 'ratio-step-m1');
      expect(find.text('기준 대비 89%'), findsOneWidget);
      await tap(t, 'ratio-submit');
      expect(env.locations.patchBodies, [
        {'ratioOverride': 0.89},
      ]);
      expect(env.locations.items.single.machines.last.ratioOverride, 0.89);
      expect(find.text('비율을 저장했어요.'), findsOneWidget);
      // 되돌리기: 자동(null)로 돌아간다.
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(env.locations.patchBodies.last, {'ratioOverride': null});
    });

    testWidgets('비율은 0.30 ~ 3.00 안에서만 움직인다', (t) async {
      await open(t, [mach('m2', '해머', ratio: _r(0.32, 'AUTO', n: 2))]);
      await tap(t, 'machine-ratio-m2-ex-squat');
      await tap(t, 'ratio-step-m5');
      expect(find.text('기준 대비 30%'), findsOneWidget);
    });

    testWidgets("'자동으로 되돌리기'는 직접 정한 비율이 있을 때만 보이고 ratioOverride null 을 보낸다", (t) async {
      await open(t, [mach('m2', '해머', ratio: _r(0.9, 'MANUAL'), override: 0.9), mach('m3', '케이블', ratio: _r(1.1, 'AUTO', n: 3))]);
      await tap(t, 'machine-ratio-m3-ex-squat');
      expect(find.byKey(const Key('ratio-reset')), findsNothing);
      await t.tapAt(const Offset(10, 10)); // 시트 밖을 눌러 닫기
      await settle(t);
      await tap(t, 'machine-ratio-m2-ex-squat');
      expect(find.byKey(const Key('ratio-reset')), findsOneWidget);
      await tap(t, 'ratio-reset');
      expect(env.locations.patchBodies, [
        {'ratioOverride': null},
      ]);
      expect(env.locations.items.single.machines.first.ratioOverride, isNull);
    });

    testWidgets("'이 기구를 기준 기구로'는 설정 baseMachine 을 그 종목에 대해 지정하고, 되돌리기는 이전 값으로", (t) async {
      await open(
        t,
        [mach('m1', 'MAG', ratio: _r(1, 'BASE')), mach('m2', '해머', ratio: _r(1.2, 'AUTO', n: 4))],
        settings: const Settings(baseMachine: {'ex-squat': 'm1'}),
      );
      await tap(t, 'machine-ratio-m2-ex-squat');
      await tap(t, 'ratio-make-base');
      expect(fixedOf().baseMachineCalls, [('ex-squat', 'm2')]);
      expect(env.container.read(settingsProvider).baseMachine, {'ex-squat': 'm2'});
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(fixedOf().baseMachineCalls.last, ('ex-squat', 'm1'));
    });

    testWidgets('기준 기구의 시트에는 "지금 기준 기구예요" 만 있고 기준 지정 버튼이 없다', (t) async {
      await open(t, [mach('m1', 'MAG', ratio: _r(1, 'BASE'))]);
      await tap(t, 'machine-ratio-m1-ex-squat');
      expect(find.byKey(const Key('ratio-make-base')), findsNothing);
      expect(find.byKey(const Key('ratio-is-base')), findsOneWidget);
    });

    testWidgets('저장 실패(오프라인 등)면 시트가 열린 채 오류를 보여 준다', (t) async {
      await open(t, [mach('m2', '해머', ratio: _r(0.85, 'AUTO', n: 4))]);
      await tap(t, 'machine-ratio-m2-ex-squat');
      await tap(t, 'ratio-step-p1');
      env.locations.failure = Exception('offline');
      await tap(t, 'ratio-submit');
      expect(find.byKey(const Key('ratio-submit')), findsOneWidget);
      expect(find.text(AppLocalizationsKo().commonError), findsOneWidget);
    });
  });
}
