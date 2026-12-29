// 웹 넓은 화면 3대 1RM 화면: 3칸 카드·측정 기록 표(정렬·필터·삭제+되돌리기)·웹 셸 사용자 줄→MY·근력 추이 카드 링크.
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/big3.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/analysis/analysis_repository.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../big3/big3_pages_test.dart' show Big3Env, est;
import '../v15_analysis/fake_analysis.dart';

final _sq = big3Lifts[0].id, _bn = big3Lifts[1].id, _dl = big3Lifts[2].id;

OneRmMeasurement _m(String id, double kg, DateTime at, {String? note}) =>
    OneRmMeasurement(id: id, weightKg: kg, measuredAt: at, note: note);

void _seed(Big3Env e) {
  final sq1 = _m('s1', 140, DateTime.utc(2026, 11, 20), note: '컨디션 좋음');
  final sq0 = _m('s0', 130, DateTime.utc(2026, 9, 1));
  final dl1 = _m('d1', 182.5, DateTime.utc(2026, 11, 1));
  e.recs.measured[_sq] = [sq0, sq1];
  e.recs.measured[_dl] = [dl1];
  e.recs.recordsByExercise[_sq] = ExerciseRecords(exerciseId: _sq, formula: 'EPLEY', latestMeasured: sq1);
  e.recs.recordsByExercise[_bn] = ExerciseRecords(exerciseId: _bn, formula: 'EPLEY', bestE1rm: est(100, 1, 100));
  e.recs.recordsByExercise[_dl] = ExerciseRecords(exerciseId: _dl, formula: 'EPLEY', latestMeasured: dl1);
}

Future<Big3Env> _open(
  WidgetTester t, {
  String initial = Routes.big3,
  Size size = const Size(1280, 800),
  bool web = true,
  void Function(Big3Env)? seed,
  Map<String, Object?>? overview,
}) async {
  final env = Big3Env();
  (seed ?? _seed)(env);
  await env.pump(
    t,
    initial: initial,
    size: size,
    extraOverrides: [
      isWebProvider.overrideWithValue(web),
      analysisRepositoryProvider.overrideWithValue(FakeAnalysisRepo(overviewData: overview)),
      analysisActiveInstanceIdProvider.overrideWith((ref) async => 'inst1'),
    ],
  );
  return env;
}

void main() {
  testWidgets('3종목 카드 가로 3칸: 측정 우선·없으면 추정, 합계에 추정 포함', (t) async {
    await _open(t);
    expect(find.text('3대 1RM'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('web-big3-total'))).data, '합계 422.5 kg (추정 포함)');
    final keys = ['squat', 'bench', 'dead'];
    final xs = [for (final k in keys) t.getTopLeft(find.byKey(Key('web-big3-card-$k'))).dx];
    expect(xs[0] < xs[1] && xs[1] < xs[2], isTrue);
    final ys = [for (final k in keys) t.getTopLeft(find.byKey(Key('web-big3-card-$k'))).dy];
    expect(ys.toSet().length, 1);
    expect(t.widget<Text>(find.byKey(const Key('web-big3-value-squat'))).data, '140');
    expect(t.widget<Text>(find.byKey(const Key('web-big3-value-bench'))).data, '100');
    expect(t.widget<Text>(find.byKey(const Key('web-big3-value-dead'))).data, '182.5');
    expect(t.widget<Text>(find.byKey(const Key('web-big3-src-squat'))).data, '측정 · 2026-11-20');
    expect(t.widget<Text>(find.byKey(const Key('web-big3-src-bench'))).data, startsWith('추정 · '));
    expect(find.byKey(const Key('web-big3-add')), findsOneWidget);
    expect(find.byKey(const Key('web-big3-add-bench')), findsOneWidget);
    expect(find.byKey(const Key('web-big3-chart')), findsOneWidget);
  });

  testWidgets('종목 + 버튼은 1RM 입력 시트를 연다', (t) async {
    await _open(t);
    await t.tap(find.byKey(const Key('web-big3-add-bench')));
    await t.pumpAndSettle();
    expect(find.text('1RM 측정 추가'), findsWidgets);
  });

  testWidgets('측정 기록 표: 날짜 내림차순 한 표, 종목 필터 칩', (t) async {
    await _open(t);
    final tops = [for (final id in ['s1', 'd1', 's0']) t.getTopLeft(find.byKey(Key('web-big3-row-$id'))).dy];
    expect(tops[0] < tops[1] && tops[1] < tops[2], isTrue);
    expect(find.text('컨디션 좋음'), findsOneWidget);
    expect(find.text('140 kg'), findsOneWidget);

    await t.tap(find.byKey(const Key('web-big3-filter-dead')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-big3-row-d1')), findsOneWidget);
    expect(find.byKey(const Key('web-big3-row-s1')), findsNothing);

    await t.tap(find.byKey(const Key('web-big3-filter-bench')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-big3-log-empty')), findsOneWidget);

    await t.tap(find.byKey(const Key('web-big3-filter-all')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-big3-row-s0')), findsOneWidget);
  });

  testWidgets('기간 선택을 눌러도 그래프가 유지된다', (t) async {
    await _open(t);
    for (final p in ['m3', 'y1', 'all', 'm6']) {
      await t.tap(find.byKey(Key('web-big3-period-$p')));
      await t.pumpAndSettle();
    }
    expect(find.byKey(const Key('web-big3-chart')), findsOneWidget);
  });

  testWidgets('⋮ → 삭제는 바로 지우고 되돌리기는 같은 값을 다시 추가', (t) async {
    final env = await _open(t);
    await t.tap(find.byKey(const Key('web-big3-menu-s1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('web-big3-delete-s1')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-big3-row-s1')), findsNothing);
    expect(env.recs.measured[_sq]!.map((m) => m.id), ['s0']);
    expect(find.text('1RM 기록을 지웠어요'), findsOneWidget);

    await t.tap(find.text('되돌리기'));
    await t.pumpAndSettle();
    final back = env.recs.measured[_sq]!.where((m) => m.weightKg == 140).single;
    expect(back.note, '컨디션 좋음');
    expect(back.measuredAt, DateTime.utc(2026, 11, 20));
    expect(find.text('컨디션 좋음'), findsOneWidget);
  });

  testWidgets('오류는 다시 시도, 기록이 없으면 빈 상태', (t) async {
    final env = await _open(t, seed: (e) => e.recs.failure = Exception('x'));
    expect(find.byKey(const Key('web-big3-error')), findsWidgets);
    env.recs.failure = null;
    await t.tap(find.byKey(const Key('web-big3-retry')).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('web-big3-error')), findsNothing);
    expect(find.byKey(const Key('web-big3-log-empty')), findsOneWidget);
    expect(find.text('기록 없음'), findsNWidgets(3));
  });

  testWidgets('앱(웹 아님)에서는 기존 Big3Page', (t) async {
    await _open(t, web: false, size: const Size(800, 1400));
    expect(find.byKey(const Key('big3-row-squat')), findsOneWidget);
    expect(find.byKey(const Key('web-big3-card-squat')), findsNothing);
  });

  testWidgets('좁은 웹 화면도 기존 Big3Page', (t) async {
    await _open(t, size: const Size(800, 1000));
    expect(find.byKey(const Key('big3-row-squat')), findsOneWidget);
  });

  testWidgets('웹 셸 사용자 줄은 MY, 톱니는 설정', (t) async {
    final env = await _open(t, initial: Routes.week);
    await t.tap(find.byKey(const Key('web-nav-account')));
    await t.pumpAndSettle();
    expect(env.router.state.uri.path, Routes.me);
    expect(t.getSize(find.byKey(const Key('me-web-frame'))).width, 720);
    await t.tap(find.byKey(const Key('web-nav-settings')));
    await t.pumpAndSettle();
    expect(env.router.state.uri.path, Routes.settings);
  });

  testWidgets('좁은 웹 위쪽 띠에 MY 버튼', (t) async {
    final env = await _open(t, initial: Routes.week, size: const Size(600, 900));
    await t.tap(find.byKey(const Key('web-banner-me')));
    await t.pumpAndSettle();
    expect(env.router.state.uri.path, Routes.me);
  });

  testWidgets('분석 > 근력 추이 상세의 3대 1RM 카드 → 전체 보기', (t) async {
    // 카드 값은 분석 overview 의 strength(근거 포함)에서 온다.
    Map<String, Object?> lift(String key, double kg) => {
      'key': key,
      'currentKg': kg,
      'source': 'MEASURED',
      'estimated': false,
      'basis': {'weightKg': kg, 'reps': 1, 'date': '2026-11-20'},
    };
    final env = await _open(
      t,
      initial: '/analysis/strength',
      overview: {'strength': {'lifts': [lift('SQUAT', 140), lift('DEADLIFT', 182.5)]}},
    );
    expect(find.byKey(const Key('strength-big3-card')), findsOneWidget);
    expect(find.text('3대 1RM 측정 기록'), findsOneWidget);
    Finder inCard(String text) => find.descendant(of: find.byKey(const Key('strength-big3-card')), matching: find.text(text));
    expect(inCard('140 kg'), findsOneWidget);
    expect(inCard('182.5 kg'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('strength-big3-viewall')));
    await t.tap(find.byKey(const Key('strength-big3-viewall')));
    await t.pumpAndSettle();
    expect(env.router.state.uri.path, Routes.big3);
    expect(find.byKey(const Key('web-big3-card-squat')), findsOneWidget);
  });
}
