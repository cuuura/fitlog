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
  group('첫 화면', () {
    final states = <String, Map<String, Object?> Function()>{
      '기록이 적을 때': overviewJson,
      '기록이 쌓였을 때': richOverviewJson,
      '빈 상태': emptyOverviewJson,
    };
    for (final state in states.entries) {
      for (final width in [1360.0, 700.0, 360.0]) {
        for (final dark in [false, true]) {
          testWidgets('${state.key} 폭 ${width.round()} ${dark ? '다크' : '라이트'}: 넘침 없음', (t) async {
            t.view.physicalSize = Size(width, 900);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.resetPhysicalSize);
            await t.pumpWidget(
              ProviderScope(
                overrides: analysisOverrides(FakeAnalysisRepo(overviewData: state.value())),
                child: analysisApp(theme: dark ? AppTheme.dark() : AppTheme.light()),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            for (final k in ['decision-card', 'overview-strength', 'overview-exercises', 'overview-body', 'overview-muscles', 'overview-flow']) {
              expect(find.byKey(Key(k)), findsOneWidget, reason: k);
            }
            for (final tool in ['strength', 'plateau', 'goal', 'muscle-fatigue', 'intensity', 'balance', 'patterns', 'programs']) {
              expect(find.byKey(Key('overview-tool-$tool')), findsOneWidget);
            }
          });
        }
      }
      testWidgets('${state.key}: 360 폭 글자 1.3배, 영어에서도 넘침 없음', (t) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        for (final locale in const [Locale('ko'), Locale('en')]) {
          await t.pumpWidget(
            ProviderScope(
              key: ValueKey(locale),
              overrides: analysisOverrides(FakeAnalysisRepo(overviewData: state.value())),
              child: analysisApp(textScale: 1.3, locale: locale),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        }
      });
    }

    testWidgets('두 열(1360)과 한 열(700)', (t) async {
      Offset at(String k) => t.getTopLeft(find.byKey(Key(k)));
      await pump(t, FakeAnalysisRepo(), size: const Size(1360, 900));
      expect(at('overview-exercises').dx, greaterThan(at('overview-strength').dx));
      expect(at('overview-exercises').dy, at('overview-strength').dy);
      expect(at('overview-flow').dx, greaterThan(at('overview-muscles').dx));
      await pump(t, FakeAnalysisRepo(), size: const Size(700, 900));
      expect(at('overview-exercises').dx, at('overview-strength').dx);
      expect(at('overview-body').dy, greaterThan(at('overview-exercises').dy));
      expect(at('overview-flow').dy, greaterThan(at('overview-muscles').dy));
    });

    testWidgets('기록이 적을 때: 예상치는 "약", 근거와 판단 문장', (t) async {
      await pump(t, FakeAnalysisRepo(), size: const Size(1360, 900));
      expect(find.text('Balanced Strength Powerbuilding V2 · 12주 중 3주차'), findsOneWidget);
      expect(find.byKey(const Key('overview-legend')), findsOneWidget);
      expect(find.text('큰 틀은 두고 1가지만 챙기세요'), findsOneWidget);
      expect(find.textContaining('6번 더 운동하면'), findsOneWidget);
      expect(find.text('햄스트링·이두 +4세트'), findsOneWidget);
      expect(find.byKey(const Key('decision-change-volume')), findsOneWidget);
      expect(find.byKey(const Key('decision-change-days')), findsNothing, reason: '유지는 강조하지 않는다');
      expect(find.textContaining('약 319', findRichText: true), findsOneWidget);
      expect(find.textContaining('약 89', findRichText: true), findsWidgets);
      final basis = find.byKey(const Key('lift-basis-BENCH'));
      expect(find.descendant(of: basis, matching: find.text('체스트 프레스 머신')), findsOneWidget);
      expect(find.descendant(of: basis, matching: find.text('60 kg × 10에서 유추')), findsOneWidget);
      expect(find.byKey(const Key('lift-chart-BENCH')), findsOneWidget);
      expect(find.text('첫 기록'), findsOneWidget);
    });

    testWidgets('기록이 쌓였을 때: 실제 값은 "약" 없이, 정체 표시와 더 보기', (t) async {
      await pump(t, FakeAnalysisRepo(overviewData: richOverviewJson()), size: const Size(1360, 900));
      expect(find.textContaining('411', findRichText: true), findsWidgets);
      expect(find.textContaining('약 411', findRichText: true), findsNothing);
      expect(find.text('정체'), findsOneWidget);
      expect(find.text('벤치프레스가 멈췄어요. ', findRichText: true), findsNothing);
      expect(find.textContaining('벤치프레스가 멈췄어요.', findRichText: true), findsOneWidget);
      expect(find.text('플랭크'), findsNothing);
      // 접었을 때는 경고 다음에 느는 종목이 보인다.
      expect(find.byKey(const Key('exercise-row-$deadId')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('exercises-more')));
      await t.tap(find.byKey(const Key('exercises-more')));
      await t.pumpAndSettle();
      expect(find.text('플랭크'), findsOneWidget);
    });

    testWidgets('넓은 화면: 3대 그래프와 흐름 막대가 옆 칸 높이만큼 커지고, 글자를 키워도 넘침 없음', (t) async {
      await pump(t, FakeAnalysisRepo(overviewData: richOverviewJson()), size: const Size(700, 900));
      final narrowBar = t.getSize(find.byKey(const Key('flow-week-0'))).height;
      await t.pumpWidget(const SizedBox());
      await pump(t, FakeAnalysisRepo(overviewData: richOverviewJson()), size: const Size(1360, 900));
      expect(t.getSize(find.byKey(const Key('flow-week-0'))).height, greaterThan(narrowBar));
      final heights = [for (final k in ['SQUAT', 'BENCH', 'DEADLIFT']) t.getSize(find.byKey(Key('lift-chart-$k'))).height];
      expect(heights.first, greaterThan(116));
      expect(heights.toSet().length, 1, reason: '세 줄이 똑같이 나눠 갖는다');
      for (final scale in [1.1, 1.3]) {
        await t.pumpWidget(
          ProviderScope(
            key: ValueKey(scale),
            overrides: analysisOverrides(FakeAnalysisRepo(overviewData: richOverviewJson())),
            child: analysisApp(textScale: scale),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('기록이 없으면 흐름 칸은 짧은 안내만(높이를 맞추지 않음)', (t) async {
      await pump(t, FakeAnalysisRepo(overviewData: emptyOverviewJson()), size: const Size(1360, 900));
      expect(find.byKey(const Key('flow-empty')), findsOneWidget);
      expect(
        t.getSize(find.byKey(const Key('overview-flow'))).height,
        lessThan(t.getSize(find.byKey(const Key('overview-muscles'))).height / 2),
      );
    });

    testWidgets('주차 번호가 없는 주는 축을 비우고, 반복 프로그램은 12 다음에 1', (t) async {
      final json = overviewJson();
      final weeks = (json['flow']! as Map)['weeks'] as List;
      (weeks[0] as Map).remove('weekNo');
      (weeks[11] as Map)['weekNo'] = 1;
      await pump(t, FakeAnalysisRepo(overviewData: json), size: const Size(1360, 900));
      String? label(int i) => t.widget<Text>(find.byKey(Key('flow-label-$i'))).data;
      expect(label(0), '');
      expect(label(1), '2');
      expect(label(2), '3주');
      expect(label(11), '1');
    });

    testWidgets('빈 상태: 무엇을 하면 채워지는지', (t) async {
      await pump(t, FakeAnalysisRepo(overviewData: emptyOverviewJson()));
      expect(find.text('운동을 한 번 기록하면 판단을 시작해요'), findsOneWidget);
      expect(find.text('스쿼트나 레그 프레스를 하면 채워져요'), findsOneWidget);
      expect(find.byKey(const Key('exercises-empty')), findsOneWidget);
      expect(find.byKey(const Key('body-empty')), findsOneWidget);
      expect(find.byKey(const Key('decision-view-program')), findsNothing);
      expect(find.text('진행 중인 프로그램이 없어요'), findsOneWidget);
    });

    testWidgets('신체 수치를 공유하지 않는 회원', (t) async {
      final json = richOverviewJson()..['body'] = {'status': 'NOT_SHARED', 'series': <Object>[]};
      await pump(t, FakeAnalysisRepo(overviewData: json));
      expect(find.byKey(const Key('body-not-shared')), findsOneWidget);
      expect(find.byKey(const Key('overview-more-body')), findsNothing);
    });

    testWidgets('진행 중 프로그램 보기, 자세히, 도구 칩', (t) async {
      await pump(t, FakeAnalysisRepo(), size: const Size(1360, 900));
      await t.tap(find.byKey(const Key('decision-view-program')));
      await t.pumpAndSettle();
      expect(find.text('instance inst1'), findsOneWidget);

      await pump(t, FakeAnalysisRepo(plateauData: plateauJson()), size: const Size(1360, 900));
      await t.pumpWidget(const SizedBox());
      await pump(t, FakeAnalysisRepo(plateauData: plateauJson()), size: const Size(1360, 900));
      await t.tap(find.byKey(const Key('overview-more-exercises')));
      await t.pumpAndSettle();
      expect(find.text('정체 구간 찾기'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('analysis-back')), matching: find.text('분석')), findsOneWidget);
      await t.tap(find.byKey(const Key('analysis-back')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('overview-tool-strength')));
      await t.tap(find.byKey(const Key('overview-tool-strength')));
      await t.pumpAndSettle();
      expect(find.text('진행 상황'), findsOneWidget);
    });

    testWidgets('세트 막대를 누르면 값이 보인다', (t) async {
      await pump(t, FakeAnalysisRepo(), size: const Size(700, 900));
      await t.ensureVisible(find.byKey(const Key('muscle-row-CHEST')));
      await t.tap(find.byKey(const Key('muscle-row-CHEST')));
      await t.pumpAndSettle();
      expect(find.text('가슴: 완료 6, 남은 계획 4, 목표 10세트'), findsOneWidget);
    });

    testWidgets('기간을 바꾸면 weeks 로 다시 읽는다', (t) async {
      final repo = FakeAnalysisRepo();
      await pump(t, repo);
      await t.tap(find.byKey(const Key('analysis-period')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('analysis-period-26')));
      await t.pumpAndSettle();
      expect(repo.lastWeeks, 26);
      expect(find.text('기간 26주'), findsOneWidget);
    });

    testWidgets('로딩 → 오류 → 다시 시도', (t) async {
      final repo = FakeAnalysisRepo(failWith: networkError());
      await pump(t, repo);
      expect(find.byKey(const Key('analysis-error')), findsOneWidget);
      repo.failWith = null;
      await t.tap(find.byKey(const Key('analysis-retry')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('analysis-error')), findsNothing);
      expect(find.byKey(const Key('decision-card')), findsOneWidget);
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

    testWidgets('정체 구간의 고반복 안내와 회고의 낮은 시작 무게 안내', (t) async {
      final plateau = plateauJson();
      ((plateau['exercises'] as List).first as Map)['wideReps'] = true;
      await pump(t, FakeAnalysisRepo(plateauData: plateau), initial: '/analysis/plateau');
      expect(find.byKey(const Key('plateau-wide-$ohpId')), findsOneWidget);
      final review = programReviewJson();
      ((review['highlights'] as Map)['bestGain'] as Map)['lowStart'] = true;
      await t.pumpWidget(const SizedBox());
      await pump(t, FakeAnalysisRepo(reviewData: review), initial: '/analysis/programs');
      expect(find.textContaining('시작 무게가 낮을 때라'), findsOneWidget);
      expect(find.text('마지막 주 쌓인 피로'), findsOneWidget);
    });

    testWidgets('근력 추이 상세: 자기 기록이 없는 종목은 유추 추이·예상 그래프와 설명', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/strength');
      expect(find.byKey(const Key('analysis-empty')), findsNothing);
      for (final k in ['SQUAT', 'BENCH', 'DEADLIFT']) {
        expect(find.byKey(Key('lift-chart-$k')), findsOneWidget);
      }
      expect(find.text('직접 한 기록이 없어 다른 종목에서 유추한 값이에요.'), findsNWidgets(3));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('근력 추이 상세: 3대 카드는 "약"과 근거, 몸의 변화 카드(BMI 없음)', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/strength');
      final bench = find.byKey(const Key('strength-big3-BENCH'));
      expect(find.descendant(of: bench, matching: find.text('약 89 kg')), findsOneWidget);
      expect(find.descendant(of: bench, matching: find.text('체스트 프레스 머신 60 kg × 10에서 유추')), findsOneWidget);
      expect(find.byKey(const Key('overview-body')), findsOneWidget);
      expect(find.text('BMI'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('알 수 없는 도구 경로는 안내', (t) async {
      await pump(t, FakeAnalysisRepo(), initial: '/analysis/nope');
      expect(find.byKey(const Key('analysis-unknown-tool')), findsOneWidget);
    });
  });
}
