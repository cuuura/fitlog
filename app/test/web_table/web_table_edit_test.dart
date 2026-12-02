// 웹 기록 표 제자리 편집: 키보드로 무게 고치기(lb→kg), Esc 취소, 잘못된 횟수는 저장 안 함, Delete 삭제와 되돌리기.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/web/table/web_history_table.dart';
import 'package:fitlog/features/web/table/web_table_logic.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../v15_analysis/fake_analysis.dart';

Exercise _ex(String id, String name) =>
    Exercise(id: id, nameKo: name, type: ExerciseType.BARBELL, primaryMuscle: Muscle.CHEST, builtIn: true, updatedAt: DateTime.utc(2026));

void main() {
  late MemorySessionRepository repo;
  var nowUtc = DateTime.utc(2026, 10, 1);

  Future<void> seed(DateTime at, String exId, List<(double, int)> sets) async {
    nowUtc = at;
    final s = await repo.startSession(tz: 'Asia/Seoul');
    final se = await repo.addExercise(s.id, exId);
    for (final (i, (kg, reps)) in sets.indexed) {
      await repo.addSet(se.id, WorkoutSet(id: 'set-${s.id}-$i', position: 0, weightKg: kg, reps: reps, completedAt: at));
    }
    nowUtc = at.add(const Duration(hours: 1));
    await repo.endSession(s.id);
  }

  Future<List<WorkoutSet>> allSets() async {
    final list = await repo.watchFinishedSessions().first;
    return [
      for (final s in list)
        for (final se in s.exercises) ...se.sets,
    ];
  }

  Future<void> pumpTable(WidgetTester t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    nowUtc = DateTime.utc(2026, 10, 1);
    repo = MemorySessionRepository(now: () => nowUtc);
    await seed(DateTime.utc(2026, 11, 20, 1), 'bench', [(60, 5), (60, 5)]);
    await seed(DateTime.utc(2026, 11, 26, 1), 'squat', [(100, 5)]);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: WebHistoryTable()),
        ),
        GoRoute(
          path: '/sessions/:id',
          builder: (_, s) => Scaffold(body: Text('detail ${s.pathParameters['id']}')),
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          isWebProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 1, 3)),
          settingsProvider.overrideWith(() => FixedSettings(const Settings(exerciseUnits: {'squat': WeightUnit.LB}))),
          sessionRepositoryProvider.overrideWithValue(repo),
          exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository(seed: [_ex('bench', '벤치프레스'), _ex('squat', '스쿼트')])),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  Finder cell(int row, String col) => find.byKey(Key('web-table-cell-$row-$col'));

  testWidgets('힌트 줄이 보이고, 무게를 Enter로 고치면 lb 입력이 kg 로 저장된다', (t) async {
    await pumpTable(t);
    expect(find.byKey(const Key('web-table-hint')), findsOneWidget);
    // 0번 줄 = 가장 최근 스쿼트(lb 종목, 100kg = 220.5lb).
    await t.tap(cell(0, 'weight'));
    await t.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing); // 한 번 누르면 포커스만
    await key(t, LogicalKeyboardKey.enter);
    expect(find.byType(EditableText), findsOneWidget);
    await t.enterText(find.byType(EditableText), '225');
    await key(t, LogicalKeyboardKey.enter);
    expect(find.byType(EditableText), findsNothing);
    final sets = await allSets();
    final squat = sets.firstWhere((w) => w.id.endsWith('-0') && w.reps == 5 && (w.weightKg ?? 0) > 100);
    expect(squat.weightKg, closeTo(102.06, 0.01));
    // 표에는 새 값(225.0 lb)이 보인다.
    expect(find.text('225'), findsOneWidget);
  });

  testWidgets('Tab 은 저장하고 오른쪽 칸으로, Esc 는 취소', (t) async {
    await pumpTable(t);
    await t.tap(cell(1, 'weight')); // 벤치 60kg
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byType(EditableText), '70');
    await key(t, LogicalKeyboardKey.tab);
    expect(find.byType(EditableText), findsNothing);
    expect((await allSets()).where((w) => w.weightKg == 70).length, 1);
    // 이제 reps 칸이 포커스: Enter → 편집 → Esc 취소.
    await key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byType(EditableText), '9');
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byType(EditableText), findsNothing);
    expect((await allSets()).where((w) => w.reps == 9), isEmpty);
  });

  testWidgets('잘못된 횟수는 저장되지 않고 편집 칸이 그대로 남는다', (t) async {
    await pumpTable(t);
    await t.tap(cell(1, 'reps'));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byType(EditableText), '5.5');
    await key(t, LogicalKeyboardKey.enter);
    expect(find.byType(EditableText), findsOneWidget);
    expect((await allSets()).where((w) => w.reps == 5).length, 3);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('RPE 는 1~10 0.5 단위만', (t) async {
    await pumpTable(t);
    await t.tap(cell(1, 'effort'));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byType(EditableText), '8.3');
    await key(t, LogicalKeyboardKey.enter);
    expect(find.byType(EditableText), findsOneWidget);
    await t.enterText(find.byType(EditableText), '8.5');
    await key(t, LogicalKeyboardKey.enter);
    expect((await allSets()).where((w) => w.rpe == 8.5).length, 1);
  });

  testWidgets('Delete 로 세트를 지우고 되돌리기로 복구', (t) async {
    await pumpTable(t);
    expect((await allSets()).length, 3);
    await t.tap(cell(0, 'reps'));
    await t.pumpAndSettle();
    await key(t, LogicalKeyboardKey.delete);
    expect((await allSets()).length, 2);
    expect(find.byType(SnackBar), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(SnackBar), matching: find.byType(TextButton)));
    await t.pumpAndSettle();
    expect((await allSets()).length, 3);
  });

  testWidgets('Ctrl+Enter 는 세션 상세를 연다', (t) async {
    await pumpTable(t);
    await t.tap(cell(0, 'reps'));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.textContaining('detail '), findsOneWidget);
  });

  test('applyCellEdit: 맨몸은 추가 무게, RIR 만 있는 세트는 RIR', () {
    const w = WorkoutSet(id: 'a', position: 0, reps: 5, rir: 2, addedWeightKg: 10);
    final r = applyCellEdit(w, TableColumn.effort, '3', unit: WeightUnit.KG, bodyweight: true);
    expect(r.changed!.rir, 3);
    expect(applyCellEdit(w, TableColumn.effort, '11', unit: WeightUnit.KG, bodyweight: true).error, TableEditError.rir);
    final x = applyCellEdit(w, TableColumn.weight, '12,5', unit: WeightUnit.KG, bodyweight: true);
    expect(x.changed!.addedWeightKg, 12.5);
    expect(applyCellEdit(w, TableColumn.weight, '10', unit: WeightUnit.KG, bodyweight: true).changed, isNull);
  });
}
