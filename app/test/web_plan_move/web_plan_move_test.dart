// 웹 계획 달력: 프로그램 회차 날짜 옮기기(끌기·'다른 날로'·원래대로)와 12주 범위 요청.
// 서버 규칙은 contracts/v1.5/plan-move.md. 메모리 저장소가 같은 규칙(moved·originalDate)을 흉내 낸다.
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/features/web/plan/web_plan_data.dart';
import 'package:fitlog/features/web/plan/web_plan_page.dart';
import 'package:fitlog/features/web/week/web_week_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../web_e/web_e_support.dart';

Finder _cell(String key) => find.byKey(Key('web-plan-cell-$key'));

late MemoryProgramRepository _repo;

PlannedWorkout _plan(String id) => _repo.plans[id]!.firstWhere((w) => w.planSeq == 5);

Future<void> _drag(WidgetTester tester, Finder chip, Finder target) async {
  final from = tester.getCenter(chip);
  final to = tester.getCenter(target);
  final g = await tester.startGesture(from);
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(Offset(from.dx + 4, from.dy + 4));
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await g.up();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('webPlanCountFor: 보이는 기간만큼, 12주(84회차)까지', () {
    final fixed = webInstance('a', 'A');
    final shift = webInstance('b', 'B', policy: SkipPolicy.SHIFT); // 주 3일 -> 2일 간격
    expect(webPlanCountFor(fixed, 0), kWebPlanMinCount);
    expect(webPlanCountFor(fixed, 28), 29);
    expect(webPlanCountFor(fixed, 84), 84);
    expect(webPlanCountFor(fixed, 400), 84); // 12주를 넘는 기간은 84로 잘린다
    expect(webPlanCountFor(shift, 28), 15);
    expect(webPlanCountFor(shift, 84), 43);
    expect(kWebPlanMaxCount, 84);
  });

  testWidgets('프로그램 회차 칩을 끌어 다른 날로 옮기고 옮김 표시·되돌리기', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    // 12/3 nSuns 회차(planSeq 5)를 12/4로.
    final chip = find.byKey(const Key('web-plan-drag-inst-a:5'));
    expect(chip, findsOneWidget);
    await _drag(tester, chip, _cell('2026-12-04'));

    expect(_plan('inst-a').scheduledDate, DateTime(2026, 12, 4));
    expect(_plan('inst-a').moved, isTrue);
    expect(_plan('inst-a').originalDate, DateTime(2026, 12, 3));
    // 12/4 칸에 옮김 칩, 12/3 칸은 비었다. 선택은 12/4로 따라간다.
    expect(find.descendant(of: _cell('2026-12-04'), matching: find.textContaining('nSuns')), findsOneWidget);
    expect(find.descendant(of: _cell('2026-12-03'), matching: find.textContaining('nSuns')), findsNothing);
    expect(find.text('12월 4일 금요일'), findsOneWidget);
    expect(find.byKey(const Key('web-plan-moved-inst-a:5')), findsOneWidget);
    expect(find.byKey(const Key('web-plan-original-inst-a:5')), findsOneWidget);
    expect(find.text('원래 12/3'), findsOneWidget);
    expect(find.byKey(const Key('web-plan-restore-inst-a:5')), findsOneWidget);
    // 다른 회차는 그대로.
    expect(env.programs.plans['inst-a']!.where((w) => w.moved).length, 1);

    // 되돌리기(스낵바).
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('되돌리기'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_plan('inst-a').moved, isFalse);
    expect(_plan('inst-a').scheduledDate, DateTime(2026, 12, 3));
    expect(find.descendant(of: _cell('2026-12-03'), matching: find.textContaining('nSuns')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("상세의 '다른 날로'로 날짜를 골라 옮기고 '원래대로'로 되돌린다", (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    await tester.tap(_cell('2026-12-03'));
    await tester.pump();
    expect(find.byKey(const Key('web-plan-restore-inst-a:5')), findsNothing); // 옮기기 전엔 원래대로 없음
    await tester.tap(find.byKey(const Key('web-plan-move-inst-a:5')));
    await tester.pumpAndSettle();
    // 날짜 선택 창(12월): 4일을 고르고 확인.
    await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text('4')));
    await tester.pump();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    expect(_plan('inst-a').scheduledDate, DateTime(2026, 12, 4));
    expect(_plan('inst-a').moved, isTrue);
    await tester.pump(const Duration(seconds: 6)); // 스낵바 지나감

    await tester.tap(find.byKey(const Key('web-plan-restore-inst-a:5')));
    await tester.pumpAndSettle();
    expect(_plan('inst-a').moved, isFalse);
    expect(_plan('inst-a').scheduledDate, DateTime(2026, 12, 3));
    expect(find.text('원래 날짜로 되돌렸어요'), findsOneWidget);
    expect(find.byKey(const Key('web-plan-restore-inst-a:5')), findsNothing);
  });

  testWidgets('오늘 이전 칸에는 프로그램 회차를 놓을 수 없다', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    await _drag(tester, find.byKey(const Key('web-plan-drag-inst-a:5')), _cell('2026-11-27'));
    expect(_plan('inst-a').moved, isFalse);
    expect(_plan('inst-a').scheduledDate, DateTime(2026, 12, 3));
  });

  testWidgets('옮기기가 실패하면 그대로 두고 알려 준다', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    env.programs.moveFailure = StateError('offline');
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    await _drag(tester, find.byKey(const Key('web-plan-drag-inst-a:5')), _cell('2026-12-04'));
    expect(_plan('inst-a').moved, isFalse);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.descendant(of: _cell('2026-12-03'), matching: find.textContaining('nSuns')), findsOneWidget);
  });

  testWidgets('SHIFT 프로그램의 예상 날짜 회차를 옮기면 예상이 아닌 확정 날짜가 된다', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    env.programs.plans['inst-b'] = [
      pw('inst-b', 2, 'S', '스쿼트', dayIndex: 0, week: 2, exerciseId: 'ex-squat', weight: 130, reps: 3),
      pw('inst-b', 3, 'S2', '디로드 날', dayIndex: 1, week: 2, exerciseId: 'ex-squat', weight: 110),
    ];
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    // inst-b: 요일 없는 밀기 회차. 같은 주(정의 3일 -> 주 3회)로 두면 오늘(11/30)부터 1·2일 간격 예상 -> planSeq 3 은 12/2.
    await tester.tap(_cell('2026-12-02'));
    await tester.pump();
    expect(find.text('예상'), findsWidgets);
    await _drag(tester, find.byKey(const Key('web-plan-drag-inst-b:3')), _cell('2026-12-05'));

    final moved = env.programs.plans['inst-b']!.firstWhere((w) => w.planSeq == 3);
    expect(moved.moved, isTrue);
    expect(moved.scheduledDate, DateTime(2026, 12, 5));
    expect(moved.originalDate, isNull); // SHIFT 는 원래 날짜가 없다
    await tester.tap(_cell('2026-12-05'));
    await tester.pump();
    final entry = find.byKey(const Key('web-plan-entry-inst-b:3'));
    expect(entry, findsOneWidget);
    expect(find.descendant(of: entry, matching: find.text('예상')), findsNothing);
    expect(find.descendant(of: entry, matching: find.text('옮김')), findsOneWidget);
    // 안 옮긴 첫 회차(11/30)는 여전히 예상.
    await tester.tap(_cell('2026-11-30'));
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('web-plan-entry-inst-b:2')), matching: find.text('예상')), findsOneWidget);
  });

  testWidgets('이번 주 화면도 옮긴 날짜와 옮김 칩을 보여 준다', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    await env.programs.movePlanDate('inst-a', 5, DateTime(2026, 12, 4)); // 12/3 -> 12/4
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage());

    expect(find.text('옮김'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('보이는 달 범위만큼 계획을 요청하고, 달 이동은 12주 안에서만', (tester) async {
    final env = await seedWeek(scheduled: false);
    _repo = env.programs;
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());
    List<int> counts() => [for (final c in env.programs.planRequests) c.count];

    // 이번 달(칸 끝 12/6, 오늘+6일) -> 28일 구간: FIXED 29회차, SHIFT(2일 간격) 15회차.
    expect(counts().toSet(), {29, 15});

    // 다음 달 3번: 12월, 1월, 2월(1일이 오늘+84일 안). 칸 끝이 3/7이라 84일로 잘려 84·43회차.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('web-plan-next')));
      await tester.pump();
      await tester.pump();
    }
    expect(find.text('2027년 2월'), findsOneWidget);
    expect(counts().last == 84 || counts().last == 43, isTrue);
    expect(counts().contains(84), isTrue);
    // 3월 1일은 오늘+91일: 더 못 간다.
    final next = tester.widget<IconButton>(find.byKey(const Key('web-plan-next')));
    expect(next.onPressed, isNull);
    await tester.tap(find.byKey(const Key('web-plan-next')), warnIfMissed: false);
    await tester.pump();
    expect(find.text('2027년 2월'), findsOneWidget);
    // 이전 달·이번 달로는 자유롭게.
    await tester.tap(find.byKey(const Key('web-plan-today')));
    await tester.pump();
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('web-plan-next'))).onPressed, isNotNull);
  });
}
