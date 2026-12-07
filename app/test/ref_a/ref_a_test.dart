// 참고 앱 방식 P1 A·B: 세트 채우기 칩, 남은 세트도, 이전 기록 링크, 종목 머리 볼륨 비교.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/features/records/exercise_records_page.dart';
import 'package:fitlog/features/session/active_session_page.dart';
import 'package:fitlog/features/session/ref_a_header.dart';
import 'package:fitlog/features/session/ref_a_logic.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart' show squat, pullUp;
import '../support/app_env.dart' as env;

WorkoutSet ws(String id, double? w, int? reps, {bool done = true, bool warm = false}) => WorkoutSet(
  id: id,
  position: 0,
  weightKg: w,
  reps: reps,
  isWarmup: warm,
  completedAt: done ? DateTime.utc(2026) : null,
);

PlannedWorkout plan(List<double> weights) => PlannedWorkout(
  instanceId: 'i1',
  planSeq: 1,
  dayIndex: 0,
  dayKey: 'A',
  dayName: '데이 A',
  week: 1,
  cycle: 1,
  confirmed: true,
  exercises: [
    PlannedExercise(
      key: 'squat',
      exerciseId: squat.id,
      accessory: false,
      sets: [
        for (var i = 0; i < weights.length; i++)
          PlannedSet(
            plannedSetKey: 'A.0.$i',
            targetReps: 5,
            targetWeightKg: weights[i],
            isAmrap: false,
            isWarmup: false,
          ),
      ],
    ),
  ],
);

/// 지난 세션(스쿼트 90x5)을 끝내 두고 오늘 세션을 연다.
Future<Session> startWithPast(env.AppEnv e, {List<double>? weights}) async {
  final old = await e.sessions.startSession(tz: 'Asia/Seoul');
  final se = await e.sessions.addExercise(old.id, squat.id);
  await e.sessions.addSet(
    se.id,
    WorkoutSet(id: 'o1', position: 0, weightKg: 90, reps: 5, completedAt: e.now),
  );
  await e.sessions.endSession(old.id);
  e.now = e.now.add(const Duration(days: 2));
  await e.sessions.startSession(tz: 'Asia/Seoul', plan: weights == null ? null : plan(weights));
  return e.sessions.watchActiveSession().first.then((s) => s!);
}

String fieldText(WidgetTester t, Key k) => t.widget<TextField>(find.byKey(k)).controller!.text;

void main() {
  group('순수 함수', () {
    test('lastFillValue·planFillValue: 무게×횟수 세트만', () {
      expect(lastFillValue(ExerciseType.BARBELL, ws('a', 90, 5)), const FillValue(90, 5));
      expect(lastFillValue(ExerciseType.BARBELL, ws('a', null, 5)), isNull);
      expect(lastFillValue(ExerciseType.BARBELL, null), isNull);
      expect(lastFillValue(ExerciseType.BAND, ws('a', null, 5)), isNull);
      expect(lastFillValue(ExerciseType.CARDIO, ws('a', 10, 5)), isNull);
      expect(
        planFillValue(ExerciseType.BARBELL, const WorkoutSet(id: 'p', position: 0, targetWeightKg: 100, targetReps: 8, targetRepsMax: 12)),
        const FillValue(100, 8),
      );
      expect(planFillValue(ExerciseType.BARBELL, const WorkoutSet(id: 'p', position: 0, targetReps: 8)), isNull);
      expect(planFillValue(ExerciseType.BARBELL, const WorkoutSet(id: 'p', position: 0, targetWeightKg: 100)), isNull);
      expect(
        planFillValue(ExerciseType.BARBELL, const WorkoutSet(id: 'p', position: 0, targetWeightKg: 100, targetReps: 5, targetDurationSec: 30)),
        isNull,
      );
    });

    test('restSetsToChange: 뒤의 미완료 본 세트만, 계획 무게가 갈리면 없음', () {
      final sets = [
        ws('s0', 100, 5, done: false),
        ws('s1', 100, 5, done: false),
        ws('w', 40, 5, done: false, warm: true),
        ws('s2', 100, 5, done: true),
        ws('s3', 100, 5, done: false),
      ];
      const v = FillValue(105, 6);
      expect([for (final w in restSetsToChange(ExerciseType.BARBELL, sets, sets[0], v)) w.id], ['s1', 's3']);
      // 앞 세트는 바꾸지 않는다
      expect([for (final w in restSetsToChange(ExerciseType.BARBELL, sets, sets[1], v)) w.id], ['s3']);
      // 이미 같은 값이면 바뀌는 세트가 없다
      expect(restSetsToChange(ExerciseType.BARBELL, sets, sets[0], const FillValue(100, 5)), isEmpty);
      // 계획 무게가 서로 다르면 숨김
      final mixed = [
        const WorkoutSet(id: 'm0', position: 0, targetWeightKg: 100, targetReps: 5),
        const WorkoutSet(id: 'm1', position: 1, targetWeightKg: 110, targetReps: 5),
      ];
      expect(restSetsToChange(ExerciseType.BARBELL, mixed, mixed[0], v), isEmpty);
    });

    test('volumeCompare: 완료 본 세트 합, 워밍업·미완료 제외, 기록 없으면 null', () {
      final today = [ws('a', 100, 5), ws('w', 40, 10, warm: true), ws('b', 100, 5, done: false)];
      final c = volumeCompare(today, [ws('p', 90, 5), ws('q', 90, 5, warm: true)])!;
      expect(c.todayKg, 500);
      expect(c.lastKg, 450);
      expect(c.allDone, isFalse);
      expect(c.ratio, 1.0); // 최대 100%
      expect(c.deltaKg, 50);
      expect(volumeCompare([ws('a', 100, 5, done: false)], null), isNull);
      final first = volumeCompare([ws('a', 100, 5)], null)!;
      expect(first.lastKg, isNull);
      expect(first.ratio, isNull);
      expect(volumeCompare([ws('a', 100, 5, done: false)], [ws('p', 100, 4)])!.ratio, 0);
      expect(volumeCompare([ws('a', 100, 2)], [ws('p', 100, 4)])!.ratio, 0.5);
    });

    test('exerciseRestSec: 본 세트의 목표 휴식, 없으면 null', () {
      expect(exerciseRestSec([ws('a', 1, 1)]), isNull);
      expect(
        exerciseRestSec([const WorkoutSet(id: 'w', position: 0, isWarmup: true, targetRestSec: 30), const WorkoutSet(id: 'a', position: 1, targetRestSec: 120)]),
        120,
      );
    });
  });

  group('종목 머리 비교 줄', () {
    Future<void> pumpLine(
      WidgetTester t,
      List<WorkoutSet> sets,
      List<WorkoutSet>? last, {
      double scale = 1.0,
    }) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ko'),
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: ExerciseCompareLine(seId: 'se', sets: sets, lastSets: last, unit: WeightUnit.KG),
          ),
        ),
      );
    }

    String vol(WidgetTester t) => t.widget<Text>(find.byKey(const Key('compare-vol-se'))).data!;

    testWidgets('진행 중: 오늘 / 지난번 + 막대, 휴식 시간', (t) async {
      await pumpLine(t, [
        const WorkoutSet(id: 'a', position: 0, weightKg: 100, reps: 2, completedAt: null, targetRestSec: 90),
        ws('b', 100, 2),
      ], [ws('p', 100, 4)]);
      expect(vol(t), '오늘 200 kg / 지난번 400 kg');
      expect(find.text('휴식 1:30'), findsOneWidget);
      expect(t.widget<LinearProgressIndicator>(find.byKey(const Key('compare-bar-se'))).value, 0.5);
    });

    testWidgets('지난 기록이 없으면 오늘만, 막대 없음', (t) async {
      await pumpLine(t, [ws('a', 100, 5), ws('b', 100, 5, done: false)], null);
      expect(vol(t), '오늘 500 kg');
      expect(find.byKey(const Key('compare-bar-se')), findsNothing);
      expect(find.textContaining('휴식'), findsNothing);
    });

    testWidgets('모두 끝나면 막대 대신 차이: 늘면 accent, 줄면 fg2, 같으면 문구', (t) async {
      await pumpLine(t, [ws('a', 100, 5), ws('b', 100, 5)], [ws('p', 100, 8)]);
      expect(vol(t), '지난번보다 +200 kg');
      expect(find.byKey(const Key('compare-bar-se')), findsNothing);
      final colors = AppColors.of(t.element(find.byKey(const Key('compare-vol-se'))));
      expect(t.widget<Text>(find.byKey(const Key('compare-vol-se'))).style?.color, colors.accent);

      await pumpLine(t, [ws('a', 100, 3)], [ws('p', 100, 5)]);
      expect(vol(t), '지난번보다 -200 kg');
      expect(t.widget<Text>(find.byKey(const Key('compare-vol-se'))).style?.color, colors.fg2);

      await pumpLine(t, [ws('a', 100, 5)], [ws('p', 100, 5)]);
      expect(vol(t), '지난번과 같음');
    });

    testWidgets('볼륨 없는 종목(맨몸)은 줄 자체가 없다', (t) async {
      await pumpLine(t, [ws('a', null, 10)], null);
      expect(find.byKey(const Key('compare-se')), findsNothing);
    });

    testWidgets('큰 글씨 2.0·320px에서 넘치지 않는다', (t) async {
      await pumpLine(
        t,
        [const WorkoutSet(id: 'a', position: 0, weightKg: 100, reps: 5, targetRestSec: 90, completedAt: null)],
        [ws('p', 100, 8)],
        scale: 2.0,
      );
      expect(t.takeException(), isNull);
    });
  });

  group('세션 화면 칩', () {
    testWidgets('지난번·계획 칩이 무게·횟수 칸을 채운다, 예전 "지난번:" 글자는 사라진다', (t) async {
      final e = env.AppEnv();
      final s = await startWithPast(e, weights: [100, 100, 100]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      final id = s.exercises.single.sets.first.id;
      expect(find.text('지난번 90 kg (한쪽 35) × 5'), findsOneWidget);
      expect(find.text('계획 100 kg (한쪽 40) × 5'), findsOneWidget);
      expect(find.textContaining('지난번:'), findsNothing);

      await t.tap(find.byKey(Key('fill-last-$id')));
      await env.settle(t);
      expect(fieldText(t, Key('weight-$id')), '90');
      expect(fieldText(t, Key('reps-$id')), '5');
      var cur = (await e.sessions.watchActiveSession().first)!.exercises.single.sets.first;
      expect(cur.weightKg, 90);
      expect(cur.reps, 5);

      await t.tap(find.byKey(Key('fill-plan-$id')));
      await env.settle(t);
      expect(fieldText(t, Key('weight-$id')), '100');
      cur = (await e.sessions.watchActiveSession().first)!.exercises.single.sets.first;
      expect(cur.weightKg, 100);
    });

    testWidgets('계획이 없는 자유 운동은 계획 칩이 없고, 지난 기록도 없으면 칩 줄이 없다', (t) async {
      final e = env.AppEnv();
      final s0 = await e.sessions.startSession(tz: 'Asia/Seoul');
      final se = await e.sessions.addExercise(s0.id, squat.id);
      await e.sessions.addSet(se.id, const WorkoutSet(id: 'f1', position: 0, weightKg: 60, reps: 8));
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      expect(find.byKey(const Key('fill-last-f1')), findsNothing);
      expect(find.byKey(const Key('fill-plan-f1')), findsNothing);
      expect(find.byKey(const Key('fill-rest-f1')), findsNothing);
      expect(find.byKey(const Key('records-link-f1')), findsOneWidget);
    });

    testWidgets('남은 세트도: 입력값으로 바꾸고 되돌리기로 복원, 계획 무게가 갈리면 숨김', (t) async {
      final e = env.AppEnv();
      final s = await startWithPast(e, weights: [100, 100, 100]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      final sets = s.exercises.single.sets;
      // 값이 같으면(바뀔 세트 없음) 숨김
      expect(find.byKey(Key('fill-rest-${sets[0].id}')), findsNothing);
      await t.enterText(find.byKey(Key('weight-${sets[0].id}')), '105');
      await env.settle(t);
      await t.tap(find.byKey(Key('fill-rest-${sets[0].id}')));
      await env.settle(t);
      var now = (await e.sessions.watchActiveSession().first)!.exercises.single.sets;
      expect([for (final w in now) w.weightKg], [105, 105, 105]);
      expect(find.text('2개 세트를 바꿨어요'), findsOneWidget);
      await t.tap(find.text('되돌리기'));
      await env.settle(t);
      now = (await e.sessions.watchActiveSession().first)!.exercises.single.sets;
      expect([for (final w in now) w.weightKg], [105, 100, 100]);
    });

    testWidgets('남은 세트의 계획 무게가 서로 다르면 버튼이 없다', (t) async {
      final e = env.AppEnv();
      final s = await startWithPast(e, weights: [100, 100, 110]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      final id = s.exercises.single.sets.first.id;
      await t.enterText(find.byKey(Key('weight-$id')), '105');
      await env.settle(t);
      expect(find.byKey(Key('fill-rest-$id')), findsNothing);
    });

    testWidgets('이전 기록 링크는 종목 기록 화면으로 간다', (t) async {
      final e = env.AppEnv();
      final s = await startWithPast(e, weights: [100]);
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      await t.tap(find.byKey(Key('records-link-${s.exercises.single.sets.first.id}')));
      await env.settle(t);
      // 기록 화면은 세션 위(루트 내비게이터)에 보이고, 뒤로 가면 세션으로 돌아온다.
      expect(find.byType(ExerciseRecordsPage), findsOneWidget);
      expect(e.router.routerDelegate.currentConfiguration.last.matchedLocation, Routes.session);
      await t.tap(find.byType(BackButton));
      await env.settle(t);
      expect(find.byType(ExerciseRecordsPage), findsNothing);
      expect(find.byType(ActiveSessionPage), findsOneWidget);
    });

    testWidgets('큰 글씨 2.0·320px에서 칩·버튼·머리 줄이 넘치지 않는다', (t) async {
      final e = env.AppEnv();
      await startWithPast(e, weights: [100, 100, 100]);
      await e.pump(t, initial: Routes.session, size: const Size(320, 640), textScale: 2.0);
      await env.settle(t);
      expect(t.takeException(), isNull);
    });

    testWidgets('맨몸 종목은 칩을 보이지 않는다(밴드·시간 세트와 같은 규칙)', (t) async {
      final e = env.AppEnv();
      final s0 = await e.sessions.startSession(tz: 'Asia/Seoul');
      final se = await e.sessions.addExercise(s0.id, pullUp.id);
      await e.sessions.addSet(
        se.id,
        const WorkoutSet(id: 'b1', position: 0, durationSec: 30),
      );
      await e.pump(t, initial: Routes.session, size: const Size(800, 1800));
      expect(find.byKey(const Key('fill-last-b1')), findsNothing);
      expect(find.byKey(const Key('fill-rest-b1')), findsNothing);
    });
  });
}
