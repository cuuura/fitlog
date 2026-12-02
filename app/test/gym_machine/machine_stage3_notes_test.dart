// 종목–기구 연동 3단계 3-3: 정체 보기·TM 제안 시트의 "여러 기구 기록이 섞여 있어요" 한 줄.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/big3.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';
import '../v15_analysis/fake_analysis.dart';

RecordMachine _rm(String? id, String name) =>
    RecordMachine(machineId: id, machineName: name, bestWeightKg: 60, lastAt: DateTime.utc(2026, 11, 1), sessionCount: 2);

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

void main() {
  group('정체 보기', () {
    Future<void> pumpPlateau(WidgetTester t, MemoryRecordsRepository records) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...analysisOverrides(FakeAnalysisRepo(plateauData: plateauJson())),
            recordsRepositoryProvider.overrideWithValue(records),
          ],
          child: analysisApp(initial: '/analysis/plateau'),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('기구가 둘 이상 섞인 종목 줄에만 한 줄', (t) async {
      final records = MemoryRecordsRepository();
      records.recordsByExercise[benchId] = ExerciseRecords(
        exerciseId: benchId,
        formula: 'EPLEY',
        machines: [_rm('a', 'MAG'), _rm('b', '해머')],
      );
      records.recordsByExercise[ohpId] = ExerciseRecords(exerciseId: ohpId, formula: 'EPLEY', machines: [_rm('a', 'MAG')]);
      await pumpPlateau(t, records);
      expect(find.byKey(Key('plateau-mixed-$benchId')), findsOneWidget);
      expect(find.text('여러 기구 기록이 섞여 있어요'), findsOneWidget);
      expect(find.byKey(Key('plateau-mixed-$ohpId')), findsNothing);
    });
  });

  group('TM 제안 시트', () {
    final sq = big3Lifts[0].id;
    AppEnv mk(List<RecordMachine> machines) {
      final e = AppEnv(
        seed: [
          exercise(sq, '스쿼트', ExerciseType.BARBELL, Muscle.QUADS),
          exercise(big3Lifts[1].id, '벤치프레스', ExerciseType.BARBELL, Muscle.CHEST),
        ],
        start: DateTime.utc(2026, 11, 28, 3),
      );
      e.programs.instances['i1'] = Instance(
        id: 'i1',
        programId: 'p',
        name: '5x5',
        status: InstanceStatus.ACTIVE,
        skipPolicy: SkipPolicy.SHIFT,
        startDate: DateTime(2026, 11, 1),
        state: const InstanceState(tm: {'squat': 125}),
      );
      e.programs.tmSuggestionsByExercise[sq] = const TmSuggestions(
        oneRmKg: 150,
        suggestions: [
          TmSuggestion(instanceId: 'i1', programName: '5x5', liftKey: 'squat', currentTmKg: 125, suggestedTmKg: 135, tmPercent: 0.9),
        ],
      );
      e.records.recordsByExercise[sq] = ExerciseRecords(exerciseId: sq, formula: 'EPLEY', machines: machines);
      return e;
    }

    Future<void> save(WidgetTester t, AppEnv e) async {
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-big3-add');
      await t.enterText(find.byKey(const Key('onerm-weight')), '150');
      await t.pump();
      await _tap(t, 'onerm-save');
    }

    testWidgets('근거 기록에 기구가 둘 이상이면 한 줄', (t) async {
      final e = mk([_rm('a', 'MAG'), _rm(null, '기구 미지정')]);
      await save(t, e);
      expect(find.byKey(const Key('tm-apply')), findsOneWidget);
      expect(find.byKey(const Key('tm-machine-mixed')), findsOneWidget);
      expect(find.text('여러 기구 기록이 섞여 있어요'), findsOneWidget);
    });

    testWidgets('기구가 하나뿐이면 없음', (t) async {
      final e = mk([_rm('a', 'MAG')]);
      await save(t, e);
      expect(find.byKey(const Key('tm-apply')), findsOneWidget);
      expect(find.byKey(const Key('tm-machine-mixed')), findsNothing);
    });
  });
}
