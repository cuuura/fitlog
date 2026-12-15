// 2026-12-15 실사용 피드백: 양쪽 원판 기구 한쪽 무게(이름 짐작), 종목 추가 추천 표시·정렬.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/features/session/per_side.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';
import '../support/open_session.dart';

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('한쪽 무게: 이름으로 양쪽 원판 기구 짐작', () {
    test('레그 프레스·핵 스쿼트는 기구 정보가 없어도 절반', () {
      expect(looksPlateLoaded('레그 프레스'), isTrue);
      expect(looksPlateLoaded('Leg Press'), isTrue);
      expect(looksPlateLoaded('45도 레그프레스'), isTrue);
      expect(looksPlateLoaded('핵 스쿼트'), isTrue);
      expect(looksPlateLoaded('레그 익스텐션'), isFalse);
      expect(looksPlateLoaded('랫 풀다운'), isFalse);
      expect(
        perSideKgOf(type: ExerciseType.MACHINE, weightKg: 120, unit: WeightUnit.KG, plateLoadedByName: true),
        60,
      );
      // 표기 방식을 모르는 기구가 연결돼 있어도 이름으로 짐작한다.
      expect(
        perSideKgOf(
          type: ExerciseType.MACHINE,
          weightKg: 120,
          unit: WeightUnit.KG,
          machine: const GymMachine(id: 'm', name: 'm'),
          plateLoadedByName: true,
        ),
        60,
      );
    });
    test('기구에 표기 방식이 정해져 있으면 그 값이 우선', () {
      GymMachine m(LoadBasis b, {double? empty}) => GymMachine(id: 'm', name: 'm', loadBasis: b, emptyWeightKg: empty);
      expect(
        perSideKgOf(type: ExerciseType.MACHINE, weightKg: 120, unit: WeightUnit.KG, machine: m(LoadBasis.STACK), plateLoadedByName: true),
        isNull,
      );
      expect(
        perSideKgOf(type: ExerciseType.MACHINE, weightKg: 120, unit: WeightUnit.KG, machine: m(LoadBasis.TOTAL, empty: 40), plateLoadedByName: true),
        40,
      );
    });
  });

  testWidgets('운동 화면: 레그 프레스 목표에 한쪽 무게가 붙는다', (t) async {
    final legPress = ex('ex-legpress', '레그 프레스', ExerciseType.MACHINE, Muscle.QUADS);
    final h = Harness(seed: [squat, legPress]);
    await h.pump(t);
    final s = await h.sessions.startSession(tz: 'Asia/Seoul');
    final se = await h.sessions.addExercise(s.id, legPress.id);
    await h.sessions.addSet(se.id, const WorkoutSet(id: 'w-lp', position: 0, targetWeightKg: 120, targetReps: 10));
    await settle(t);
    await openActiveSession(t);
    await settle(t);
    expect(find.textContaining('한쪽 60'), findsWidgets);
  });

  testWidgets('종목 추가: 추천 종목에 표시가 붙고 맨 위에 온다. 끄면 원래 순서', (t) async {
    final ext = ex('ex-zz-ext', '하 레그 익스텐션', ExerciseType.MACHINE, Muscle.QUADS);
    final curl = ex('ex-curl', '가 컬', ExerciseType.DUMBBELL, Muscle.BICEPS);
    final h = Harness(seed: [squat, curl, ext]);
    // 지난 기록: 스쿼트 뒤에 보조로 레그 익스텐션.
    final old = await h.sessions.startSession(tz: 'Asia/Seoul');
    await h.sessions.addExercise(old.id, squat.id);
    await h.sessions.addExercise(old.id, ext.id, accessory: true);
    await h.sessions.endSession(old.id);
    await h.pump(t);
    final s = await h.sessions.startSession(tz: 'Asia/Seoul');
    await h.sessions.addExercise(s.id, squat.id);
    await settle(t);
    await openActiveSession(t);
    await settle(t);
    await t.tap(find.byKey(const Key('add-exercise')));
    await settle(t);
    expect(find.byKey(const Key('filter-recommended')), findsOneWidget);
    expect(find.byKey(Key('rec-badge-${ext.id}')), findsOneWidget);
    expect(find.byKey(Key('rec-badge-${curl.id}')), findsNothing);
    double y(String id) => t.getTopLeft(find.byKey(Key('exercise-$id'))).dy;
    expect(y(ext.id), lessThan(y(curl.id)));
    await t.tap(find.byKey(const Key('filter-recommended')));
    await settle(t);
    expect(y(curl.id), lessThan(y(ext.id)));
    expect(find.byKey(Key('rec-badge-${ext.id}')), findsOneWidget);
  });

  testWidgets('운동 화면에 들어오면 지금 할 세트가 화면 안에 다 보인다', (t) async {
    final h = Harness();
    final s0 = await h.sessions.startSession(tz: 'Asia/Seoul');
    final se = await h.sessions.addExercise(s0.id, squat.id);
    for (var i = 0; i < 14; i++) {
      await h.sessions.addSet(
        se.id,
        WorkoutSet(
          id: 'w-$i',
          position: i,
          weightKg: 100,
          reps: 5,
          completedAt: i < 11 ? DateTime.utc(2026, 12, 15, 9, i) : null,
        ),
      );
    }
    await h.pump(t);
    t.view.physicalSize = const Size(400, 700);
    addTearDown(t.view.resetPhysicalSize);
    await settle(t);
    await openActiveSession(t);
    await settle(t, 12);
    final row = find.byKey(const ValueKey('w-11'));
    expect(row, findsOneWidget);
    final r = t.getRect(row);
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(700));
  });
}
