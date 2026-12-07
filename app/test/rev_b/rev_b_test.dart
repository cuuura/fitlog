// 리뷰 B: 세션 화면 기록 링크(루트), 한쪽 무게, 횟수 범위, 스와이프 삭제 제거, 모두 완료 후 종료 버튼·추천.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/records/exercise_records_page.dart';
import 'package:fitlog/features/session/accessory_suggest.dart';
import 'package:fitlog/features/session/active_session_page.dart';
import 'package:fitlog/features/session/per_side.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart' show squat, ex;
import '../support/app_env.dart' as env;

PlannedWorkout planOf(List<PlannedSet> sets) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: 1,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 1,
  cycle: 1,
  confirmed: true,
  exercises: [PlannedExercise(key: 'squat', exerciseId: squat.id, accessory: false, sets: sets)],
);

PlannedSet ps(int i, {int reps = 8, int? max, double w = 60}) =>
    PlannedSet(plannedSetKey: 'A.0.$i', targetReps: reps, targetRepsMax: max, targetWeightKg: w, isAmrap: false, isWarmup: false);

Future<Session> start(env.AppEnv e, List<PlannedSet> sets) async {
  await e.sessions.startSession(tz: 'Asia/Seoul', plan: planOf(sets));
  return e.sessions.watchActiveSession().first.then((s) => s!);
}

Future<Session> active(env.AppEnv e) => e.sessions.watchActiveSession().first.then((s) => s!);

String repsText(WidgetTester t, String id) => t.widget<TextField>(find.byKey(Key('reps-$id'))).controller!.text;

void main() {
  group('perSideKgOf', () {
    test('바벨: (총-봉)/2, 장소 봉 무게를 따른다', () {
      expect(perSideKgOf(type: ExerciseType.BARBELL, weightKg: 60, unit: WeightUnit.KG), 20);
      expect(perSideKgOf(type: ExerciseType.BARBELL, weightKg: 60, unit: WeightUnit.KG, location: const GymLocation(id: 'g', name: 'g', barKg: 15)), 22.5);
      expect(perSideKgOf(type: ExerciseType.BARBELL, weightKg: 20, unit: WeightUnit.KG), isNull);
      expect(perSideKgOf(type: ExerciseType.BARBELL, weightKg: null, unit: WeightUnit.KG), isNull);
    });
    test('lb 종목은 기본 봉 45lb', () {
      final kg = perSideKgOf(type: ExerciseType.BARBELL, weightKg: kLb135InKg, unit: WeightUnit.LB)!;
      expect(kg, closeTo(20.41, 0.02)); // 45lb
      expect(perSideValueText(kg, WeightUnit.LB), '45');
    });
    test('기구 loadBasis: TOTAL·PER_SIDE만, PER_ARM·STACK·덤벨은 없음', () {
      GymMachine m(LoadBasis b, {double? empty}) => GymMachine(id: 'm', name: 'm', loadBasis: b, emptyWeightKg: empty);
      expect(perSideKgOf(type: ExerciseType.MACHINE, weightKg: 60, unit: WeightUnit.KG, machine: m(LoadBasis.TOTAL, empty: 20)), 20);
      expect(perSideKgOf(type: ExerciseType.MACHINE, weightKg: 60, unit: WeightUnit.KG, machine: m(LoadBasis.PER_SIDE)), 30);
      expect(perSideKgOf(type: ExerciseType.MACHINE, weightKg: 60, unit: WeightUnit.KG, machine: m(LoadBasis.PER_ARM)), isNull);
      expect(perSideKgOf(type: ExerciseType.MACHINE, weightKg: 60, unit: WeightUnit.KG, machine: m(LoadBasis.STACK)), isNull);
      expect(perSideKgOf(type: ExerciseType.MACHINE, weightKg: 60, unit: WeightUnit.KG), isNull);
      expect(perSideKgOf(type: ExerciseType.DUMBBELL, weightKg: 20, unit: WeightUnit.KG), isNull);
    });
  });

  group('localAccessoryIds', () {
    final bench = ex('ex-bench', '벤치', ExerciseType.BARBELL, Muscle.CHEST);
    final fly = ex('ex-fly', '플라이', ExerciseType.MACHINE, Muscle.CHEST);
    final curl = ex('ex-curl', '컬', ExerciseType.DUMBBELL, Muscle.BICEPS);
    final map = {for (final e in [bench, fly, curl]) e.id: e};
    WorkoutSet done() => WorkoutSet(id: 'w', position: 0, weightKg: 10, reps: 5, completedAt: DateTime.utc(2026));
    SessionExercise se(String id, String exId, {bool acc = false, bool done0 = true}) => SessionExercise(
      id: id,
      exerciseId: exId,
      position: 0,
      accessory: acc,
      sets: [if (done0) done() else const WorkoutSet(id: 'x', position: 0)],
    );
    Session s(String id, List<SessionExercise> es, int day) =>
        Session(id: id, startedAt: DateTime.utc(2026, 11, day), tz: 'Asia/Seoul', exercises: es);
    test('오늘 쓴 근육의 최근 보조 종목만, 이미 있는 건 뺀다', () {
      final cur = s('c', [se('a', bench.id)], 20);
      final past = [
        s('p1', [se('b', fly.id, acc: true), se('c2', curl.id, acc: true)], 10),
        s('p2', [se('d', fly.id, acc: true)], 12),
      ];
      expect(localAccessoryIds(current: cur, finished: past, exercises: map), [fly.id]);
      final cur2 = s('c', [se('a', bench.id), se('b', fly.id)], 20);
      expect(localAccessoryIds(current: cur2, finished: past, exercises: map), isEmpty);
    });
  });

  group('세션 화면', () {
    testWidgets('이전 기록 링크: 실제 라우터에서 세션 위에 기록 화면이 보이고, 뒤로 가면 세션 상태 그대로', (t) async {
      final e = env.AppEnv();
      final s = await start(e, [ps(0), ps(1)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      final id = s.exercises.single.sets.first.id;
      await t.enterText(find.byKey(Key('weight-$id')), '65');
      await env.settle(t);
      await t.tap(find.byKey(Key('records-link-$id')));
      await env.settle(t);
      expect(find.byType(ExerciseRecordsPage), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await env.settle(t);
      expect(find.byType(ExerciseRecordsPage), findsNothing);
      expect(find.byType(ActiveSessionPage), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(Key('weight-$id'))).controller!.text, '65');
    });

    testWidgets('기록 화면의 진행 링크도 루트 위에 열린다', (t) async {
      final e = env.AppEnv();
      final s = await start(e, [ps(0)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      await t.tap(find.byKey(Key('records-link-${s.exercises.single.sets.first.id}')));
      await env.settle(t);
      await t.tap(find.byKey(const Key('records-progress')));
      await env.settle(t);
      expect(find.byType(ExerciseRecordsPage), findsNothing); // 위에 진행 화면이 덮음(offstage)
      expect(find.byKey(const Key('records-progress')), findsNothing);
      await t.tap(find.byType(BackButton));
      await env.settle(t);
      expect(find.byType(ExerciseRecordsPage), findsOneWidget);
    });

    testWidgets('범위 목표: 8~10 표기, 안 건드리고 완료하면 8, 스텝은 아래 끝에서 시작', (t) async {
      final e = env.AppEnv();
      await start(e, [ps(0, max: 10), ps(1, max: 10), ps(2, max: 10)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      var cur = await active(e);
      final ids = [for (final w in cur.exercises.single.sets) w.id];
      expect(find.text('목표 8~10회 × 60 kg (한쪽 20)'), findsOneWidget);
      expect(find.textContaining('8~10'), findsWidgets);
      // 횟수 칸이 비어 있어도 +1은 9, -1은 7
      for (final id in ids) {
        await e.sessions.updateSet(cur.exercises.single.sets.firstWhere((w) => w.id == id).copyWith(reps: () => null));
      }
      await env.settle(t);
      await t.tap(find.byKey(Key('reps-p1-${ids[0]}')));
      await env.settle(t);
      expect(repsText(t, ids[0]), '9');
      await t.tap(find.byKey(Key('reps-m1-${ids[0]}')));
      await t.tap(find.byKey(Key('reps-m1-${ids[0]}')));
      await env.settle(t);
      expect(repsText(t, ids[0]), '7');
      // 안 건드리고 완료 -> 아래 끝 8
      await e.sessions.updateSet((await active(e)).exercises.single.sets[0].copyWith(reps: () => null));
      await env.settle(t);
      await t.tap(find.byKey(const Key('complete-current')));
      await env.settle(t);
      cur = await active(e);
      expect(cur.exercises.single.sets[0].reps, 8);
      expect(cur.exercises.single.sets[0].completedAt, isNotNull);
      expect(t.takeException(), isNull);
    });

    testWidgets('스와이프로는 지워지지 않고 ⋮ 메뉴 삭제 뒤 되돌리기가 뜬다', (t) async {
      final e = env.AppEnv();
      final s = await start(e, [ps(0), ps(1)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      final id = s.exercises.single.sets[0].id;
      expect(find.byType(Dismissible), findsNothing);
      await t.tap(find.byKey(Key('set-menu-$id')));
      await env.settle(t);
      await t.tap(find.byKey(Key('set-menu-delete-$id')));
      await env.settle(t, 10);
      expect((await active(e)).exercises.single.sets.length, 1);
      expect(find.text('세트를 지웠어요'), findsOneWidget);
      await t.tap(find.text('되돌리기'));
      await env.settle(t, 10);
      expect((await active(e)).exercises.single.sets.length, 2);
    });

    testWidgets('모든 세트 완료 -> 세션 종료 버튼 + 추천 카드, 추천을 누르면 세트 하나와 함께 추가되어 다시 완료 버튼', (t) async {
      final e = env.AppEnv();
      e.programs.recommendations['i1'] = [
        const AccessoryRecommendation(exerciseId: 'ex-pullup', nameKo: '풀업', muscle: 'LATS', reason: '등 부족'),
      ];
      final s = await start(e, [ps(0)]);
      await e.pump(t, initial: Routes.session, size: const Size(360, 780), textScale: 1.3);
      // 휴식 타이머 막대 없이(다른 화면 소관) 하단 레이아웃만 본다.
      await e.sessions.updateSet(s.exercises.single.sets.single.copyWith(completedAt: () => e.now));
      await env.settle(t, 12);
      expect(find.byKey(const Key('end-session-bottom')), findsOneWidget);
      expect(find.byKey(const Key('bonus-card')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('bonus-ex-pullup')));
      await env.settle(t, 12);
      final cur = await active(e);
      expect(cur.exercises.length, 2);
      expect(cur.exercises.last.exerciseId, 'ex-pullup');
      expect(cur.exercises.last.sets.length, 1);
      expect(find.byKey(const Key('end-session-bottom')), findsNothing);
      expect(find.byKey(const Key('complete-current')), findsOneWidget);
    });

    testWidgets('추천 카드: 닫을 수 있고, 오프라인이면 안 보이며, 종료 버튼은 종료 확인을 연다', (t) async {
      final e = env.AppEnv();
      e.programs.recommendations['i1'] = [
        const AccessoryRecommendation(exerciseId: 'ex-pullup', nameKo: '풀업', muscle: 'LATS', reason: ''),
      ];
      await start(e, [ps(0)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      await t.tap(find.byKey(const Key('complete-current')));
      await env.settle(t, 12);
      await t.tap(find.byKey(const Key('bonus-dismiss')));
      await env.settle(t);
      expect(find.byKey(const Key('bonus-card')), findsNothing);
      await t.tap(find.byKey(const Key('end-session-bottom')));
      await env.settle(t);
      expect(find.byKey(const Key('end-confirm')), findsOneWidget);
    });

    testWidgets('추천 호출이 실패하면 카드는 조용히 숨는다', (t) async {
      final e = env.AppEnv();
      e.programs.recommendFailure = Exception('offline');
      await start(e, [ps(0)]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      await t.tap(find.byKey(const Key('complete-current')));
      await env.settle(t, 12);
      expect(find.byKey(const Key('end-session-bottom')), findsOneWidget);
      expect(find.byKey(const Key('bonus-card')), findsNothing);
    });
  });
}

const kLb135InKg = 61.235;

