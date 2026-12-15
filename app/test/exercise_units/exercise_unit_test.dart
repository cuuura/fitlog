// 운동별 무게 단위: 설정 모델·merge-patch PUT·토글 UI·세션 화면의 kg/lb 혼합 표시.
import 'dart:async';
import 'dart:convert';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/exercise_unit_toggle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';
import '../b2/harness.dart';
import '../support/open_session.dart';

Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 200));

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Settings.exerciseUnits', () {
    test('서버 JSON을 읽고(없으면 빈 맵, null 값은 KG), 캐시용 toJson에 담는다', () {
      expect(Settings.fromJson(const {}).exerciseUnits, isEmpty);
      final s = Settings.fromJson({
        'exerciseUnits': {'a': 'LB', 'b': 'KG', 'c': null},
      });
      expect(s.exerciseUnits, {'a': WeightUnit.LB, 'b': WeightUnit.KG});
      expect(s.toJson()['exerciseUnits'], {'a': 'LB', 'b': 'KG'});
    });

    test('일반 PUT 본문(toPutJson)에는 exerciseUnits·전역 weightUnit이 없다', () {
      final j = const Settings(exerciseUnits: {'a': WeightUnit.LB}).toPutJson();
      expect(j.containsKey('exerciseUnits'), isFalse);
      expect(j.containsKey('weightUnit'), isFalse);
      expect(j['defaultRestSec'], 120);
    });
  });

  group('SettingsController.setExerciseUnit', () {
    late FakeAdapter a;
    late Completer<void> gate;

    ProviderContainer make() => authContainer(
      adapter: a,
      extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))],
    );

    setUp(() {
      gate = Completer<void>();
      a = FakeAdapter((o) async {
        if (o.method == 'PUT') {
          await gate.future;
          return json(o.data);
        }
        return json(const Settings().toJson());
      });
    });

    test('낙관적으로 반영하고 merge-patch(해당 키만)를 PUT, 캐시에 저장한다', () async {
      final c = make();
      final n = c.read(settingsProvider.notifier);
      final f = n.setExerciseUnit('ex-1', WeightUnit.LB);
      expect(c.read(exerciseUnitProvider('ex-1')), WeightUnit.LB); // 서버 응답 전
      expect(c.read(exerciseUnitProvider('ex-2')), WeightUnit.KG); // 다른 운동은 그대로
      expect(c.read(exerciseUnitProvider(null)), WeightUnit.KG);
      gate.complete();
      await f;
      expect(a.log.single.data, {
        'exerciseUnits': {'ex-1': 'LB'},
      });
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(settingsCacheKey)!)['exerciseUnits'], {'ex-1': 'LB'});
    });

    test('KG로 되돌리면 null 값으로 키를 지운다', () async {
      final c = make();
      gate.complete();
      final n = c.read(settingsProvider.notifier);
      await n.setExerciseUnit('ex-1', WeightUnit.LB);
      await n.setExerciseUnit('ex-1', WeightUnit.KG);
      expect(a.log.last.data, {
        'exerciseUnits': {'ex-1': null},
      });
      expect(c.read(settingsProvider).exerciseUnits, isEmpty);
    });

    test('같은 값이면 요청하지 않는다', () async {
      final c = make();
      await c.read(settingsProvider.notifier).setExerciseUnit('ex-1', WeightUnit.KG);
      expect(a.log, isEmpty);
    });

    test('서버가 거부하면 그 키만 되돌리고 예외를 던진다(캐시 포함)', () async {
      a.handler = (o) => errorBody(500, 'X');
      final c = make();
      final n = c.read(settingsProvider.notifier);
      await expectLater(n.setExerciseUnit('ex-1', WeightUnit.LB), throwsA(anything));
      expect(c.read(exerciseUnitProvider('ex-1')), WeightUnit.KG);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(settingsCacheKey)!)['exerciseUnits'], isEmpty);
    });

    test('캐시에서 운동별 단위를 즉시 읽는다', () async {
      SharedPreferences.setMockInitialValues({
        settingsCacheKey: jsonEncode(const Settings(exerciseUnits: {'ex-1': WeightUnit.LB}).toJson()),
      });
      final c = make();
      expect(c.read(exerciseUnitProvider('ex-1')), WeightUnit.KG);
      await pump();
      expect(c.read(exerciseUnitProvider('ex-1')), WeightUnit.LB);
    });
  });

  testWidgets('토글을 누르면 그 운동만 lb로 바뀌고 merge-patch가 나간다', (tester) async {
    final a = FakeAdapter((o) async => o.method == 'PUT' ? json(o.data) : json(const Settings().toJson()));
    final c = authContainer(
      adapter: a,
      extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))],
    );
    await tester.pumpWidget(containerApp(c, const Scaffold(body: ExerciseUnitToggle(exerciseId: 'ex-9'))));
    await settle(tester);
    await tester.tap(find.byKey(const Key('unit-lb')));
    await settle(tester);
    expect(c.read(exerciseUnitProvider('ex-9')), WeightUnit.LB);
    expect(a.log.single.data, {
      'exerciseUnits': {'ex-9': 'LB'},
    });
    await tester.tap(find.byKey(const Key('unit-kg')));
    await settle(tester);
    expect(a.log.last.data, {
      'exerciseUnits': {'ex-9': null},
    });
  });

  group('진행 중 세션', () {
    Future<void> openWithTwo(WidgetTester t, Harness h) async {
      await h.pump(t);
      final s0 = await h.sessions.startSession(tz: 'Asia/Seoul');
      final a = await h.sessions.addExercise(s0.id, squat.id);
      final b = await h.sessions.addExercise(s0.id, dbPress.id);
      await h.sessions.addSet(a.id, const WorkoutSet(id: 'w-sq', position: 0));
      await h.sessions.addSet(b.id, const WorkoutSet(id: 'w-db', position: 0));
      await settle(t);
      await openActiveSession(t);
      await settle(t);
    }

    testWidgets('lb 운동은 세트 표 머리글이 lb, 같은 세션의 다른 운동은 kg', (t) async {
      final h = Harness(settings: Settings(exerciseUnits: {squat.id: WeightUnit.LB}));
      await openWithTwo(t, h);
      final s = await h.sessions.watchActiveSession().first.then((s) => s!);
      final squatSe = s.exercises.firstWhere((e) => e.exerciseId == squat.id);
      final dbSe = s.exercises.firstWhere((e) => e.exerciseId == dbPress.id);
      await expandExercise(t, dbSe.id);
      Finder headerOf(String seId) => find.descendant(
        of: find.byKey(Key('exercise-$seId')),
        matching: find.byKey(const Key('set-table-header')),
      );
      expect(find.descendant(of: headerOf(squatSe.id), matching: find.text('lb')), findsOneWidget);
      expect(find.descendant(of: headerOf(squatSe.id), matching: find.text('kg')), findsNothing);
      expect(find.descendant(of: headerOf(dbSe.id), matching: find.text('kg')), findsOneWidget);
      expect(find.descendant(of: headerOf(dbSe.id), matching: find.text('lb')), findsNothing);
    });

    testWidgets('운동 카드의 토글로 단위를 바꾸면 그 카드의 입력·표시만 바뀐다', (t) async {
      final h = Harness();
      await openWithTwo(t, h);
      final s = await h.sessions.watchActiveSession().first.then((s) => s!);
      final squatSe = s.exercises.firstWhere((e) => e.exerciseId == squat.id);
      final dbSe = s.exercises.firstWhere((e) => e.exerciseId == dbPress.id);
      await expandExercise(t, dbSe.id);
      final set = squatSe.sets.single;
      await t.enterText(find.byKey(Key('weight-${set.id}')), '100');
      await settle(t);
      await t.tap(find.descendant(of: find.byKey(Key('unit-toggle-${squatSe.id}')), matching: find.byKey(const Key('unit-lb'))));
      await settle(t);
      expect(h.container.read(exerciseUnitProvider(squat.id)), WeightUnit.LB);
      expect(h.container.read(exerciseUnitProvider(dbPress.id)), WeightUnit.KG);
      // 저장된 kg는 그대로, 입력칸은 lb로 다시 보인다.
      final saved = (await h.sessions.watchActiveSession().first)!.exercises.firstWhere((e) => e.id == squatSe.id);
      expect(saved.sets.single.weightKg, 100);
      expect(t.widget<TextField>(find.byKey(Key('weight-${set.id}'))).controller!.text, '220.5');
      Finder header(String seId) => find.descendant(
        of: find.byKey(Key('exercise-$seId')),
        matching: find.byKey(const Key('set-table-header')),
      );
      expect(find.descendant(of: header(squatSe.id), matching: find.text('lb')), findsOneWidget);
      expect(find.descendant(of: header(dbSe.id), matching: find.text('kg')), findsOneWidget);
    });
  });

  testWidgets('세션 상세: 합계 볼륨은 kg, 운동별 세트는 그 운동의 단위', (t) async {
    final h = Harness(settings: Settings(exerciseUnits: {squat.id: WeightUnit.LB}));
    final s = await h.sessions.startSession(tz: 'Asia/Seoul');
    final sq = await h.sessions.addExercise(s.id, squat.id);
    final db = await h.sessions.addExercise(s.id, dbPress.id);
    await h.sessions.addSet(sq.id, const WorkoutSet(id: 'w1', position: 0, weightKg: 100, reps: 5));
    await h.sessions.addSet(db.id, const WorkoutSet(id: 'w2', position: 0, weightKg: 20, reps: 10));
    await h.sessions.endSession(s.id);
    await h.pump(t);
    await t.tap(find.byKey(Key('home-session-${s.id}')));
    await settle(t);
    // 100×5 + 20×10 = 700 kg: lb 운동이 섞여 있어도 합계는 kg
    expect(find.textContaining('볼륨 700 kg'), findsOneWidget);
    expect(find.text('220.5 lb×5'), findsOneWidget); // 스쿼트(lb)
    expect(find.text('20 kg×10'), findsOneWidget); // 덤벨(kg)
  });
}
