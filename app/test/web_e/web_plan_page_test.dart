// 웹 "계획" 달력 위젯 테스트(메모리 저장소 + 가짜 데이터).
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/features/web/plan/web_plan_data.dart';
import 'package:fitlog/features/web/plan/web_plan_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'web_e_support.dart';

Finder _cell(String key) => find.byKey(Key('web-plan-cell-$key'));

void main() {
  test('programEntries: SHIFT 시작일이 미래면 뒤 회차는 그 날짜부터 주당 횟수에 맞춰 추정', () {
    final inst = webInstance('s', '5/3/1', policy: SkipPolicy.SHIFT); // 주 3일 -> 간격 2일
    final plan = [
      pw('s', 1, 'A', 'A', dayIndex: 0, date: DateTime(2026, 12, 7)),
      pw('s', 2, 'B', 'B', dayIndex: 1),
      pw('s', 3, 'C', 'C', dayIndex: 2),
    ];
    final e = programEntries([WebInstancePlan(inst, plan)], webToday);
    expect(e.map((x) => x.date), [DateTime(2026, 12, 7), DateTime(2026, 12, 8), DateTime(2026, 12, 10)]);
    expect(e.map((x) => x.estimated), [false, true, true]);
  });

  test('programEntries: 날짜 없는 SHIFT 회차는 오늘부터, 과거 날짜 뒤라도 오늘보다 앞서지 않음', () {
    final inst = webInstance('s', '5/3/1', policy: SkipPolicy.SHIFT);
    final plan = [
      pw('s', 1, 'A', 'A', dayIndex: 0, date: DateTime(2026, 11, 20)),
      pw('s', 2, 'B', 'B', dayIndex: 1),
      pw('s', 3, 'C', 'C', dayIndex: 2),
    ];
    final e = programEntries([WebInstancePlan(inst, plan)], webToday);
    expect(e.map((x) => x.date), [DateTime(2026, 11, 20), DateTime(2026, 11, 30), DateTime(2026, 12, 2)]);
  });

  test('programEntries: 날짜 없는 SHIFT 회차도 날마다 정한 요일(월·화·목·금)을 따른다', () {
    final inst = webInstance('s', 'Balanced', policy: SkipPolicy.SHIFT, weekdays: ['MON', 'TUE', 'THU', 'FRI']);
    final plan = [for (var i = 0; i < 6; i++) pw('s', i + 1, 'D${i % 4}', 'D${i % 4}', dayIndex: i % 4)];
    final e = programEntries([WebInstancePlan(inst, plan)], webToday); // 오늘 2026-11-30(월)
    expect(e.map((x) => x.date), [
      DateTime(2026, 11, 30), DateTime(2026, 12, 1), DateTime(2026, 12, 3),
      DateTime(2026, 12, 4), DateTime(2026, 12, 7), DateTime(2026, 12, 8),
    ]);
    expect(e.every((x) => x.estimated), isTrue);
  });

  testWidgets('월 달력: 프로그램·예정 칩, 오늘 선택, 진행 카드', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    expect(find.text('계획'), findsOneWidget);
    expect(find.byKey(const Key('web-page-subtitle')), findsOneWidget);
    // 12/2 칸에 예정 운동 칩, 12/3 칸에 nSuns 칩.
    expect(find.descendant(of: _cell('2026-12-02'), matching: find.text('하체 A')), findsOneWidget);
    expect(find.descendant(of: _cell('2026-12-03'), matching: find.textContaining('nSuns')), findsOneWidget);
    // 오늘(11/30)이 선택돼 상세에 오늘 계획이 보인다.
    expect(find.byKey(const Key('web-plan-panel-2026-11-30')), findsOneWidget);
    expect(find.text('11월 30일 월요일'), findsOneWidget);
    // 프로그램 진행: 3/12주, 2/4주, 다음 디로드.
    expect(find.descendant(of: find.byKey(const Key('web-plan-progress-inst-a')), matching: find.text('3/12주')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('web-plan-progress-inst-b')), matching: find.text('2/4주')), findsOneWidget);
    expect(find.byKey(const Key('web-plan-deload')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('월 이동: 다음 달·이전 달·이번 달', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    expect(find.text('2026년 11월'), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-next')));
    await tester.pump();
    expect(find.text('2026년 12월'), findsOneWidget);
    expect(find.text('2026년 11월'), findsNothing);
    // 12월은 1일이 선택된다.
    expect(find.byKey(const Key('web-plan-panel-2026-12-01')), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-next')));
    await tester.pump();
    expect(find.text('2027년 1월'), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-today')));
    await tester.pump();
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(find.byKey(const Key('web-plan-panel-2026-11-30')), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-prev')));
    await tester.pump();
    expect(find.text('2026년 10월'), findsOneWidget);
  });

  testWidgets('날짜 선택: 예정 운동 상세와 종목 목록', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    await tester.tap(_cell('2026-12-02'));
    await tester.pump();
    expect(find.text('12월 2일 수요일'), findsOneWidget);
    final entry = find.byKey(const Key('web-plan-entry-sw-1'));
    expect(entry, findsOneWidget);
    expect(find.descendant(of: entry, matching: find.text('스쿼트')), findsOneWidget);
    expect(find.descendant(of: entry, matching: find.text('2×5 · 130')), findsOneWidget);

    await tester.tap(_cell('2026-12-01'));
    await tester.pump();
    expect(find.byKey(const Key('web-plan-nothing')), findsOneWidget);
  });

  testWidgets('예정 운동: 수정은 기존 편집 경로, 건너뛰기·취소', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());
    await tester.tap(_cell('2026-12-02'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('web-plan-skip-sw-1')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(env.scheduled.all.single.skippedAt, isNotNull);
    expect(find.byKey(const Key('web-plan-unskip-sw-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-unskip-sw-1')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(env.scheduled.all.single.skippedAt, isNull);

    await tester.tap(find.byKey(const Key('web-plan-edit-sw-1')));
    await tester.pumpAndSettle();
    expect(h.location, '/scheduled/sw-1/edit');
  });

  testWidgets('예정 운동을 끌어 다른 날로 옮긴다(되돌리기 가능)', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    final chip = find.byKey(const Key('web-plan-drag-sw-1'));
    expect(chip, findsOneWidget);
    final from = tester.getCenter(chip);
    final to = tester.getCenter(_cell('2026-12-04'));
    final g = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(Offset(from.dx + 4, from.dy + 4));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveTo(to);
    await tester.pump(const Duration(milliseconds: 50));
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));

    expect(env.scheduled.all.single.plannedDate, '2026-12-04');
    expect(find.text('12월 4일 금요일'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('되돌리기'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(env.scheduled.all.single.plannedDate, '2026-12-02');
  });

  testWidgets('프로그램 회차: 다음 회차만 건너뛰기, 요일 바꾸기는 프로그램 편집기', (tester) async {
    final env = await seedWeek(scheduled: false);
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());

    // 오늘(11/30)의 nSuns 회차 = planSeq 4 = state.seq(3)+1 → 건너뛰기 가능.
    expect(find.byKey(const Key('web-plan-skip-inst-a:4')), findsOneWidget);
    // 두 번째 회차(12/3)는 다음 회차가 아니므로 건너뛰기 없음.
    await tester.tap(_cell('2026-12-03'));
    await tester.pump();
    expect(find.byKey(const Key('web-plan-skip-inst-a:5')), findsNothing);

    await tester.tap(_cell('2026-11-30'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('web-plan-skip-inst-a:4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-ok')));
    await tester.pumpAndSettle();
    expect(env.programs.plans['inst-a']!.first.planSeq, 5);

    await tester.tap(_cell('2026-12-03'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('web-plan-edit-program-inst-a')));
    await tester.pumpAndSettle();
    expect(h.location, startsWith('/program-editor'));
    expect(h.location, contains('instanceId=inst-a'));
  });

  testWidgets('예정 운동 추가는 선택한 날짜로 기존 만들기 화면을 연다', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());
    await tester.tap(_cell('2026-12-04'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('web-plan-add')));
    await tester.pumpAndSettle();
    expect(h.location, '/scheduled/new?date=2026-12-04');
  });

  testWidgets('진행 중 프로그램이 없으면 진행 카드에 빈 안내와 버튼', (tester) async {
    final env = await seedWeek(programs: false, scheduled: false);
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());
    expect(find.byKey(const Key('web-plan-progress-empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('web-plan-progress-button')));
    await tester.pumpAndSettle();
    expect(h.location, '/programs');
  });

  testWidgets('끝난 세션은 지난 날짜에 완료 칩으로 보인다', (tester) async {
    final env = await seedWeek(programs: false, scheduled: false);
    final id = await doneSession(env, DateTime.utc(2026, 11, 27, 3), reps: 5);
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage());
    expect(find.descendant(of: _cell('2026-11-27'), matching: find.text('완료 1')), findsOneWidget);
    await tester.tap(_cell('2026-11-27'));
    await tester.pump();
    expect(find.byKey(Key('web-plan-session-$id')), findsOneWidget);
  });

  testWidgets('좁은 화면(390px): 점으로 표시하고 넘침 없음', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebPlanPage(), size: const Size(390, 844));
    expect(_cell('2026-12-02'), findsOneWidget);
    expect(find.byKey(const Key('web-plan-drag-sw-1')), findsNothing);
    await tester.tap(_cell('2026-12-02'));
    await tester.pump();
    expect(find.text('12월 2일 수요일'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
