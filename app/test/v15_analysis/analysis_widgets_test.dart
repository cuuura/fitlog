// 분석 대시보드·상세 화면 위젯 테스트(가짜 저장소).
import 'package:fitlog/core/api/analysis_web_dto.dart' show GoalType;
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/features/analysis/body_map.dart';
import 'package:fitlog/features/analysis/analysis_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_analysis.dart';

Future<void> pump(
  WidgetTester t,
  FakeAnalysisRepo repo, {
  String initial = '/analysis',
  Size size = const Size(1280, 900),
  Settings settings = const Settings(),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(ProviderScope(overrides: analysisOverrides(repo, settings: settings), child: analysisApp(initial: initial)));
  await t.pumpAndSettle();
}

void main() {
  group('대시보드', () {
    testWidgets('주의 건수·네 갈래·타일 문구', (t) async {
      await pump(t, FakeAnalysisRepo());
      expect(find.textContaining('주의 3건'), findsOneWidget);
      expect(find.textContaining('최근 12주'), findsOneWidget);
      for (final g in ['근력', '회복과 피로', '균형과 몸', '습관과 프로그램']) {
        expect(find.text(g), findsOneWidget);
      }
      // 한 줄 판단은 코드가 아니라 한국어 문장.
      expect(find.text('3대 합계가 올랐어요 (+22.5).'), findsOneWidget);
      expect(find.textContaining('정체·하락 종목이 2개'), findsOneWidget);
      expect(find.text('437.5'), findsOneWidget);
      expect(find.text('3주'), findsOneWidget);
      expect(find.text('78'), findsOneWidget);
      expect(find.text('1 : 0.75'), findsOneWidget);
      expect(find.text('89%'), findsOneWidget);
      expect(find.text('2월 10일'), findsOneWidget);
      // 칩
      expect(find.text('2종목'), findsOneWidget);
      expect(find.text('겹침 1'), findsOneWidget);
      expect(find.text('4개 벗어남'), findsOneWidget);
      expect(find.text('상승'), findsOneWidget);
    });

    testWidgets('주의 칸에만 경고 테두리', (t) async {
      await pump(t, FakeAnalysisRepo());
      Color? border(String key) {
        final box = t.widget<Container>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Container)).first);
        return ((box.decoration as BoxDecoration).border as Border?)?.top.color;
      }

      expect(border('tile-plateau'), const Color(0xFFC2410C));
      expect(border('tile-strengthTrend'), isNot(const Color(0xFFC2410C)));
    });

    testWidgets('칸을 누르면 상세로 이동, 신체 수치 칸은 근력 상세', (t) async {
      await pump(t, FakeAnalysisRepo(plateauData: plateauJson()));
      await t.tap(find.byKey(const Key('tile-plateau')));
      await t.pumpAndSettle();
      expect(find.text('정체 구간 찾기'), findsOneWidget);
      // 같은 갈래 칩과 대시보드로 돌아가기
      expect(find.text('대시보드'), findsOneWidget);
      expect(find.text('목표 예측'), findsOneWidget);
      await t.tap(find.text('대시보드'));
      await t.pumpAndSettle();
      expect(find.textContaining('주의 3건'), findsOneWidget);
      await t.tap(find.byKey(const Key('tile-body')));
      await t.pumpAndSettle();
      expect(find.text('진행 상황'), findsOneWidget);
    });

    testWidgets('기간을 바꾸면 weeks 로 다시 읽는다', (t) async {
      final repo = FakeAnalysisRepo();
      await pump(t, repo);
      await t.tap(find.byKey(const Key('analysis-period')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('analysis-period-26')));
      await t.pumpAndSettle();
      expect(repo.lastWeeks, 26);
      expect(find.textContaining('최근 26주'), findsOneWidget);
    });

    testWidgets('열 수: 넓으면 4열, 중간 2열, 좁으면 1열', (t) async {
      await pump(t, FakeAnalysisRepo());
      double x(String k) => t.getTopLeft(find.byKey(Key(k))).dx;
      expect(x('tile-muscleFatigue'), greaterThan(x('tile-strengthTrend')));
      expect(x('tile-balance'), greaterThan(x('tile-muscleFatigue')));
      expect(x('tile-successPatterns'), greaterThan(x('tile-balance')));
      await pump(t, FakeAnalysisRepo(), size: const Size(800, 900));
      expect(x('tile-muscleFatigue'), greaterThan(x('tile-strengthTrend')));
      expect(x('tile-balance'), x('tile-strengthTrend'));
      await pump(t, FakeAnalysisRepo(), size: const Size(400, 900));
      expect(x('tile-muscleFatigue'), x('tile-strengthTrend'));
    });

    testWidgets('로딩 → 오류 → 다시 시도', (t) async {
      final repo = FakeAnalysisRepo(failWith: networkError());
      await pump(t, repo);
      expect(find.byKey(const Key('analysis-error')), findsOneWidget);
      repo.failWith = null;
      await t.tap(find.byKey(const Key('analysis-retry')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('analysis-error')), findsNothing);
      expect(find.byKey(const Key('tile-plateau')), findsOneWidget);
    });

    testWidgets('새 사용자: 칸이 모두 비어 있으면 빈 상태', (t) async {
      await pump(
        t,
        FakeAnalysisRepo(dash: {'weeks': 12, 'tiles': <Object>[]}),
      );
      expect(find.byKey(const Key('analysis-empty')), findsOneWidget);
    });
  });

  group('정체 구간', () {
    testWidgets('표·판정 칩·원인 후보·바로 적용', (t) async {
      await pump(t, FakeAnalysisRepo(plateauData: plateauJson()), initial: '/analysis/plateau');
      expect(find.byKey(Key('plateau-row-$benchId')), findsOneWidget);
      expect(find.text('3주째 정체'), findsOneWidget);
      expect(find.text('하락'), findsOneWidget);
      expect(find.text('상승'), findsOneWidget);
      // 가장 급한 종목(서버 정렬 첫 비-상승 = OHP)의 원인 카드. OHP 는 causes 가 없어서 안내 문구.
      expect(find.text('오버헤드 프레스: 멈춘 이유 후보'), findsOneWidget);
      expect(find.text('비교할 이전 기록이 부족해요.'), findsOneWidget);
      // 기존 화면으로만 가는 버튼
      expect(find.byKey(const Key('plateau-apply-editor')), findsOneWidget);
      await t.tap(find.byKey(const Key('plateau-apply-instance')));
      await t.pumpAndSettle();
      expect(find.text('instance inst1'), findsOneWidget);
    });

    testWidgets('원인 코드는 한국어 문장, 진행 중 프로그램이 없으면 바로 적용을 숨김', (t) async {
      final json = plateauJson();
      // 벤치(정체)를 첫 줄로
      (json['exercises'] as List).removeAt(0);
      final repo = FakeAnalysisRepo(plateauData: json);
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(overrides: analysisOverrides(repo, activeInstance: null), child: analysisApp(initial: '/analysis/plateau')),
      );
      await t.pumpAndSettle();
      expect(find.text('벤치프레스: 멈춘 이유 후보'), findsOneWidget);
      expect(find.textContaining('주당 세트가 줄었어요'), findsOneWidget);
      expect(find.textContaining('RPE 상승'), findsOneWidget);
      expect(find.byKey(const Key('plateau-apply-editor')), findsNothing);
    });

    testWidgets('빈 상태', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/plateau');
      expect(find.byKey(const Key('analysis-empty')), findsOneWidget);
    });
  });

  group('목표 예측', () {
    testWidgets('예측 날짜·다른 목표 목록·단위 변환', (t) async {
      await pump(t, FakeAnalysisRepo(forecasts: forecastJson()), initial: '/analysis/goal');
      expect(find.byKey(const Key('goal-chart')), findsOneWidget);
      expect(find.textContaining('2월 10일 예상'), findsOneWidget);
      expect(find.textContaining('빠르면 1월 27일, 늦으면 3월 16일'), findsOneWidget);
      expect(find.byKey(Key('goal-other-EXERCISE:$squatId')), findsOneWidget);
      expect(find.text('달성'), findsOneWidget);
      expect(find.text('추세 없음'), findsOneWidget);
      expect(find.text('벤치프레스 · 110 kg'), findsOneWidget);
    });

    testWidgets('lb 종목은 lb 로 보여 주고 입력도 lb', (t) async {
      final repo = FakeAnalysisRepo(forecasts: forecastJson());
      await pump(t, repo, initial: '/analysis/goal', settings: Settings(exerciseUnits: {benchId: WeightUnit.LB}));
      expect(find.text('벤치프레스 · 242.5 lb'), findsOneWidget);
    });

    testWidgets('목표 저장은 PUT(kg) 하고 목록이 갱신된다', (t) async {
      final repo = FakeAnalysisRepo(forecasts: forecastJson());
      await pump(t, repo, initial: '/analysis/goal');
      await t.tap(find.byKey(const Key('goal-add')));
      await t.pumpAndSettle();
      // 기본 선택은 벤치프레스. 값이 범위 밖이면 저장되지 않고 오류 문구.
      await t.enterText(find.byKey(const Key('goal-target')), '0');
      await t.tap(find.byKey(const Key('goal-save')));
      await t.pumpAndSettle();
      expect(repo.putCalls, isEmpty);
      expect(find.textContaining('사이 숫자를 넣어 주세요'), findsOneWidget);
      await t.enterText(find.byKey(const Key('goal-target')), '115');
      await t.tap(find.byKey(const Key('goal-save')));
      await t.pumpAndSettle();
      expect(repo.putCalls.single, (type: GoalType.exercise, exerciseId: benchId, targetKg: 115.0));
      expect(find.byKey(const Key('goal-save')), findsNothing, reason: '저장하면 시트가 닫힌다');
      expect(find.text('벤치프레스 · 115 kg'), findsOneWidget);
    });

    testWidgets('lb 로 입력하면 kg 로 바꿔 저장', (t) async {
      final repo = FakeAnalysisRepo(forecasts: forecastJson());
      await pump(t, repo, initial: '/analysis/goal', settings: Settings(exerciseUnits: {benchId: WeightUnit.LB}));
      await t.tap(find.byKey(const Key('goal-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('goal-target')), '255');
      await t.tap(find.byKey(const Key('goal-save')));
      await t.pumpAndSettle();
      expect(repo.putCalls.single.targetKg, closeTo(115.67, 0.01));
    });

    testWidgets('삭제는 DELETE 후 되돌리기로 다시 PUT', (t) async {
      final repo = FakeAnalysisRepo(forecasts: forecastJson());
      await pump(t, repo, initial: '/analysis/goal');
      await t.tap(find.descendant(of: find.byKey(const Key('goal-editor')), matching: find.byIcon(Icons.more_vert)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('goal-main-delete')));
      await t.pumpAndSettle();
      expect(repo.deleteCalls.single.exerciseId, benchId);
      expect(find.text('벤치프레스 목표를 지웠어요'), findsOneWidget);
      await t.tap(find.text('되돌리기'));
      await t.pumpAndSettle();
      expect(repo.putCalls.single.targetKg, 110.0);
    });

    testWidgets('목표가 없으면 안내와 추가 버튼', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/goal');
      expect(find.byKey(const Key('analysis-empty')), findsOneWidget);
      expect(find.byKey(const Key('goal-add')), findsOneWidget);
    });
  });

  group('부위별 피로도', () {
    testWidgets('점수 표(내림차순)·겹침·지금 하기 좋은 부위·14일·몸 지도', (t) async {
      await pump(t, FakeAnalysisRepo(fatigueData: fatigueJson()), initial: '/analysis/muscle-fatigue');
      expect(find.byKey(const Key('fatigue-body-map')), findsOneWidget);
      final rows = ['CHEST', 'QUADS', 'SHOULDERS', 'BICEPS', 'LATS', 'REAR_DELTS'];
      final ys = [for (final m in rows) t.getTopLeft(find.byKey(Key('fatigue-row-$m'))).dy];
      expect(ys, orderedEquals([...ys]..sort()), reason: '점수 내림차순');
      expect(find.text('78'), findsWidgets);
      expect(find.text('약 2일'), findsOneWidget); // 48시간
      expect(find.text('약 2.5일'), findsOneWidget); // 60시간
      expect(find.text('회복됨'), findsWidgets);
      // 겹침
      expect(find.textContaining('12월 2일 · BBB 스쿼트'), findsOneWidget);
      expect(find.textContaining('대퇴사두 62 · 둔근 55'), findsOneWidget);
      // 좋은 부위 칩: 점수가 낮은 것(후면 어깨 15, 광배 30, 이두 35)
      final good = find.descendant(of: find.byKey(const Key('fatigue-good-now')), matching: find.byType(AnChip));
      expect(good, findsNWidgets(3));
      expect(find.descendant(of: find.byKey(const Key('fatigue-good-now')), matching: find.text('후면 어깨')), findsOneWidget);
      expect(find.text('최근 14일 가슴'), findsOneWidget);
    });

    testWidgets('점수 색 규칙', (t) async {
      const c = AppColors.light;
      expect(fatigueColor(c, 65), c.fail);
      expect(fatigueColor(c, 64), c.pr);
      expect(fatigueColor(c, 45), c.pr);
      expect(fatigueColor(c, 44), c.accent);
      expect(fatigueColor(c, 25), c.accent);
      expect(fatigueColor(c, 24), c.surface3);
      expect(fatigueColor(c, null), c.surface3);
    });

    testWidgets('기록이 없으면 빈 상태', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/muscle-fatigue');
      expect(find.byKey(const Key('analysis-empty')), findsOneWidget);
      expect(find.text('최근 기록이 없어서 피로도를 계산할 수 없어요.'), findsOneWidget);
    });

    testWidgets('모르는 근육 코드가 있어도 그대로 그린다', (t) async {
      final json = fatigueJson();
      (json['muscles'] as List).add({'muscle': 'NEW_MUSCLE', 'score': 40, 'hoursToRecovered': 5});
      await pump(t, FakeAnalysisRepo(fatigueData: json), initial: '/analysis/muscle-fatigue');
      expect(find.text('NEW_MUSCLE'), findsWidgets);
      expect(find.text('약 5시간'), findsOneWidget);
    });
  });

  group('나머지 상세', () {
    testWidgets('균형: 띠·점·부족 부위·추천', (t) async {
      await pump(t, FakeAnalysisRepo(balanceData: balanceJson()), initial: '/analysis/balance');
      expect(find.byKey(const Key('balance-band-PUSH_PULL')), findsOneWidget);
      expect(find.byKey(const Key('balance-dot-PUSH_PULL')), findsOneWidget);
      expect(find.textContaining('1 : 0.7'), findsOneWidget);
      expect(find.text('0.84'), findsOneWidget);
      expect(find.text('벗어난 4개'), findsOneWidget);
      expect(find.textContaining('등 · 광배'), findsOneWidget);
      expect(find.text('체스트 서포티드 로우'), findsOneWidget);
      await t.tap(find.byKey(const Key('balance-add-program')));
      await t.pumpAndSettle();
      expect(find.text('instance inst1'), findsOneWidget);
    });

    testWidgets('강도: 차트·이번 주·디로드 점검', (t) async {
      await pump(t, FakeAnalysisRepo(intensityData: intensityJson()), initial: '/analysis/intensity');
      expect(find.byKey(const Key('intensity-chart')), findsOneWidget);
      expect(find.byKey(const Key('intensity-week-card')), findsOneWidget);
      expect(find.textContaining('평균 12.5개'), findsOneWidget);
    });

    testWidgets('프로그램 회고: 표와 하이라이트', (t) async {
      await pump(t, FakeAnalysisRepo(reviewData: programReviewJson()), initial: '/analysis/programs');
      expect(find.byKey(const Key('program-row-i1')), findsOneWidget);
      expect(find.text('90%'), findsWidgets);
      expect(find.text('415 → 437.5'), findsOneWidget);
      expect(find.text('38 보통'), findsOneWidget);
      expect(find.textContaining('GZCLP (+2.5 kg/주)'), findsOneWidget);
      expect(find.textContaining('성공률 74%'), findsOneWidget);
    });

    testWidgets('성공 패턴: 히트 표(없는 칸은 –)와 표본 수', (t) async {
      await pump(t, FakeAnalysisRepo(patternsData: patternsJson()), initial: '/analysis/patterns');
      expect(find.byKey(const Key('patterns-heat')), findsOneWidget);
      expect(find.text('95%'), findsOneWidget);
      expect(find.text('–'), findsWidgets);
      expect(find.textContaining('210세트'), findsOneWidget);
      expect(find.textContaining('토요일'.substring(0, 1)), findsWidgets);
    });

    testWidgets('알 수 없는 도구 경로는 안내', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/nope');
      expect(find.byKey(const Key('analysis-unknown-tool')), findsOneWidget);
    });
  });
}
