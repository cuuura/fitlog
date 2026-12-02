// 웹 기록 표 보기·CSV: 순수 로직(PR·거르기·정렬·CSV)과 위젯(보기 전환·정렬·거르기·CSV 저장·행 누르기), 프로그램 회고 CSV.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/export/csv_build.dart';
import 'package:fitlog/features/export/export_saver.dart';
import 'package:fitlog/features/web/table/web_history_table.dart';
import 'package:fitlog/features/web/table/web_table_logic.dart';
import 'package:fitlog/features/web/web_history_page.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../v15_analysis/fake_analysis.dart';

class _Saver implements ExportSaver {
  final saved = <({String fileName, String content, String mimeType})>[];
  @override
  Future<void> save({required String fileName, required String content, required String mimeType}) async =>
      saved.add((fileName: fileName, content: content, mimeType: mimeType));
}

Exercise _ex(String id, String name, {ExerciseType type = ExerciseType.BARBELL}) =>
    Exercise(id: id, nameKo: name, type: type, primaryMuscle: Muscle.CHEST, builtIn: true, updatedAt: DateTime.utc(2026));

WorkoutSet _set(String id, double kg, int reps, {double? rpe, String? note, bool warmup = false}) => WorkoutSet(
  id: id,
  position: 0,
  weightKg: kg,
  reps: reps,
  rpe: rpe,
  note: note,
  isWarmup: warmup,
  completedAt: DateTime.utc(2026, 1, 1),
);

Session _session(String id, DateTime startedAt, String exId, List<WorkoutSet> sets, {String? instance, String? dayKey}) => Session(
  id: id,
  startedAt: startedAt,
  endedAt: startedAt.add(const Duration(hours: 1)),
  tz: 'Asia/Seoul',
  programInstanceId: instance,
  planDayKey: dayKey,
  exercises: [SessionExercise(id: 'se-$id', exerciseId: exId, position: 0, sets: sets)],
);

void main() {
  final exNames = {'bench': '벤치프레스', 'squat': '스쿼트'};
  List<TableSetRow> rowsOf(List<Session> s, {E1rmFormula f = E1rmFormula.EPLEY}) => buildTableRows(
    s,
    formula: f,
    exerciseName: (id) => exNames[id] ?? id,
    exerciseType: (_) => ExerciseType.BARBELL,
  );

  group('로직', () {
    test('PR: 이전 최고 무게·e1RM 을 넘는 세션의 대표 세트에만 표시', () {
      final s1 = _session('s1', DateTime.utc(2026, 10, 1), 'bench', [_set('a', 60, 5), _set('b', 50, 8)]);
      final s2 = _session('s2', DateTime.utc(2026, 10, 8), 'bench', [_set('c', 60, 5)]); // 같으면 PR 아님
      final s3 = _session('s3', DateTime.utc(2026, 10, 15), 'bench', [_set('d', 62.5, 5), _set('w', 20, 10, warmup: true)]);
      final rows = rowsOf([s3, s1, s2]);
      final prs = [
        for (final r in rows)
          if (r.isPr) '${r.sessionId}:${r.weightKg}',
      ];
      expect(prs, ['s1:60.0', 's3:62.5']);
      final w = rows.firstWhere((r) => r.isWarmup);
      expect(w.setNo, 0);
      expect(w.e1rmKg, isNull);
      expect(rows.where((r) => r.sessionId == 's1').map((r) => r.setNo), [1, 2]);
    });

    test('e1RM 은 1~10회만, 설정 추정식으로', () {
      final rows = rowsOf([
        _session('s', DateTime.utc(2026, 10, 1), 'bench', [_set('a', 100, 5), _set('b', 40, 15)]),
      ]);
      expect(rows[0].e1rmKg, closeTo(116.67, 0.01));
      expect(rows[1].e1rmKg, isNull);
      final b = rowsOf([
        _session('s', DateTime.utc(2026, 10, 1), 'bench', [_set('a', 100, 5)]),
      ], f: E1rmFormula.BRZYCKI);
      expect(b.single.e1rmKg, closeTo(112.5, 0.01));
    });

    test('기간·종목·프로그램 거르기', () {
      final today = DateTime(2026, 12, 1);
      final all = rowsOf([
        _session('old', DateTime(2025, 9, 1, 10), 'bench', [_set('a', 60, 5)]),
        _session('m5', DateTime(2026, 7, 10, 10), 'squat', [_set('b', 100, 5)], instance: 'i1', dayKey: 'A'),
        _session('m2', DateTime(2026, 10, 10, 10), 'bench', [_set('c', 62.5, 5)], instance: 'i1'),
        _session('w1', DateTime(2026, 11, 28, 10), 'bench', [_set('d', 65, 5)]),
      ]);
      List<String> ids(TableFilter f) => [for (final r in filterRows(all, f, today)) r.sessionId];
      expect(ids(const TableFilter(period: TablePeriod.m1)), ['w1']);
      expect(ids(const TableFilter(period: TablePeriod.m3)), ['m2', 'w1']);
      expect(ids(const TableFilter(period: TablePeriod.m6)), ['m5', 'm2', 'w1']);
      expect(ids(const TableFilter(period: TablePeriod.y1)), ['m5', 'm2', 'w1']);
      expect(ids(const TableFilter(period: TablePeriod.all)), ['old', 'm5', 'm2', 'w1']);
      expect(ids(const TableFilter(period: TablePeriod.all, exerciseId: 'squat')), ['m5']);
      expect(ids(const TableFilter(period: TablePeriod.all, programKey: 'i1')), ['m5', 'm2']);
      expect(ids(const TableFilter(period: TablePeriod.all, programKey: freeProgramKey)), ['old', 'w1']);
    });

    test('정렬: 값 없는 칸은 방향과 상관없이 뒤, 같으면 원래 순서', () {
      final rows = rowsOf([
        _session('s', DateTime.utc(2026, 10, 1), 'bench', [_set('a', 60, 5), _set('w', 20, 10, warmup: true), _set('b', 80, 3)]),
      ]);
      String label(TableSetRow r) => r.exerciseName;
      final asc = sortRows(rows, TableColumn.e1rm, ascending: true, sessionLabel: label);
      expect(asc.map((r) => r.isWarmup), [false, false, true]);
      final desc = sortRows(rows, TableColumn.e1rm, ascending: false, sessionLabel: label);
      expect(desc.first.weightKg, 80);
      expect(desc.last.isWarmup, isTrue);
      final w = sortRows(rows, TableColumn.weight, ascending: false, sessionLabel: label);
      expect(w.map((r) => r.weightKg), [80, 60, 20]);
    });

    test('CSV: BOM·쉼표·따옴표·단위 칸', () {
      final rows = rowsOf([
        _session('s', DateTime(2026, 10, 1, 9), 'bench', [_set('a', 100, 5, rpe: 8.5, note: '좋음, "굿"')]),
      ]);
      final csv = buildTableCsv(
        rows,
        headers: ['날짜', '세션'],
        sessionLabel: (_) => '자유 운동',
        unitOf: (_) => WeightUnit.KG,
        prLabel: 'PR',
        warmupLabel: 'W',
      );
      expect(csv.startsWith('﻿날짜,세션\n'), isTrue);
      expect(csv, contains('2026-10-01,자유 운동,,벤치프레스,,1,100,kg,5,8.5,,116.67,PR,"좋음, ""굿"""\n'));
      expect(csvCell('a\nb'), '"a\nb"');
    });

    test('lb 단위 종목은 lb 로', () {
      final rows = rowsOf([
        _session('s', DateTime(2026, 10, 1, 9), 'bench', [_set('a', 100, 5)]),
      ]);
      expect(weightText(rows.single, WeightUnit.LB), '220.5');
      expect(e1rmText(rows.single, WeightUnit.LB), '257.2');
    });
  });

  group('화면', () {
    late MemorySessionRepository repo;
    late _Saver saver;
    var nowUtc = DateTime.utc(2026, 12, 1, 3);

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

    Future<void> pumpTable(WidgetTester t, {bool page = false}) async {
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      nowUtc = DateTime.utc(2026, 10, 1);
      repo = MemorySessionRepository(now: () => nowUtc);
      saver = _Saver();
      await seed(DateTime.utc(2026, 11, 20, 1), 'bench', [(60, 5), (60, 5)]);
      await seed(DateTime.utc(2026, 11, 25, 1), 'bench', [(65, 5)]);
      await seed(DateTime.utc(2026, 11, 26, 1), 'squat', [(100, 5)]);
      await seed(DateTime.utc(2026, 5, 1, 1), 'squat', [(90, 5)]); // 3개월 밖
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => Scaffold(body: page ? const WebHistoryPage() : const WebHistoryTable())),
          GoRoute(path: '/sessions/:id', builder: (_, s) => Scaffold(body: Text('detail ${s.pathParameters['id']}'))),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            isWebProvider.overrideWithValue(true),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 1, 3)),
            settingsProvider.overrideWith(() => FixedSettings(const Settings(exerciseUnits: {'squat': WeightUnit.LB}))),
            sessionRepositoryProvider.overrideWithValue(repo),
            exerciseRepositoryProvider.overrideWithValue(
              MemoryExerciseRepository(seed: [_ex('bench', '벤치프레스'), _ex('squat', '스쿼트')]),
            ),
            exportSaverProvider.overrideWithValue(saver),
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

    testWidgets('보기 전환 → 표: 기본 3개월, 세트 단위 줄, 종목별 단위, PR 표시', (t) async {
      await pumpTable(t, page: true);
      expect(find.byKey(const Key('web-history-wide')), findsOneWidget);
      await t.tap(find.byKey(const Key('web-history-view-table')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('web-table')), findsOneWidget);
      expect(find.text('세트 4개'), findsOneWidget);
      expect(find.text('2026-11-26'), findsOneWidget);
      expect(find.text('220.5'), findsOneWidget);
      expect(find.text('PR'), findsWidgets);
      await t.tap(find.byKey(const Key('web-history-view-now')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('web-table')), findsNothing);
    });

    testWidgets('기간·종목 거르기와 정렬', (t) async {
      await pumpTable(t);
      await t.tap(find.text('전체').first);
      await t.pumpAndSettle();
      expect(find.text('세트 5개'), findsOneWidget);
      await t.tap(find.text('1개월'));
      await t.pumpAndSettle();
      expect(find.text('세트 4개'), findsOneWidget);
      await t.tap(find.byKey(const Key('web-table-exercise')));
      await t.pumpAndSettle();
      await t.tap(find.text('스쿼트').last);
      await t.pumpAndSettle();
      expect(find.text('세트 1개'), findsOneWidget);
      await t.tap(find.byKey(const Key('web-table-sort-date')));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    });

    testWidgets('CSV 내려받기는 걸러진 행만, BOM 포함', (t) async {
      await pumpTable(t);
      await t.tap(find.byKey(const Key('web-table-csv')));
      await t.pumpAndSettle();
      final f = saver.saved.single;
      expect(f.fileName, 'fitlog-history-20261201.csv');
      expect(f.content.startsWith('﻿날짜,'), isTrue);
      expect(f.content.trim().split('\n').length, 1 + 4);
      expect(f.content, isNot(contains('2026-05-01')));
      expect(f.content, contains('스쿼트,,1,220.5,lb,5'));
    });

    testWidgets('날짜 칸의 열기 아이콘을 누르면 세션 상세로', (t) async {
      await pumpTable(t);
      await t.tap(find.byKey(const Key('web-table-open-0')));
      await t.pumpAndSettle();
      expect(find.textContaining('detail '), findsOneWidget);
    });

    testWidgets('수천 행도 보이는 줄만 만든다', (t) async {
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final big = [
        for (var i = 0; i < 3000; i++)
          _session('s$i', DateTime.utc(2026, 11, 1).add(Duration(minutes: i)), 'bench', [_set('a$i', 60 + (i % 20), 5), _set('b$i', 50, 8)]),
      ];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 1)),
            settingsProvider.overrideWith(() => FixedSettings(const Settings())),
            sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
            exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository(seed: [_ex('bench', '벤치프레스')])),
            webTableSessionsProvider.overrideWith((ref) => Stream.value(big)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const Scaffold(body: WebHistoryTable()),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('세트 6000개'), findsOneWidget);
      expect(find.byType(InkWell).evaluate().length, lessThan(80));
    });
  });

  group('프로그램 회고 CSV', () {
    testWidgets('버튼을 누르면 표 그대로 CSV 저장', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final saver = _Saver();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...analysisOverrides(FakeAnalysisRepo(reviewData: programReviewJson())),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 1, 3)),
            exportSaverProvider.overrideWithValue(saver),
          ],
          child: analysisApp(initial: '/analysis/programs'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('programs-csv')));
      await t.pumpAndSettle();
      final f = saver.saved.single;
      expect(f.fileName, 'fitlog-programs-20261201.csv');
      expect(f.content.startsWith('﻿프로그램,'), isTrue);
      expect(f.content, contains('nSuns 5/3/1 LP 4일'));
      expect(f.content, contains('415 → 437.5'));
      expect(f.content.trim().split('\n').length, 3);
    });
  });
}
