// 웹 "이번 주" 화면 위젯 테스트(메모리 저장소 + 가짜 데이터).
import 'package:fitlog/core/api/muscle_fatigue_dto.dart';
import 'package:fitlog/features/web/week/web_week_logic.dart';
import 'package:fitlog/features/web/week/web_week_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'web_e_support.dart';

void main() {
  testWidgets('요일별 표: 프로그램 합침·탑 세트·상태 칩·쉬는 날', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage());

    expect(find.text('이번 주 계획'), findsOneWidget);
    expect(find.textContaining('2개 프로그램 진행 중'), findsOneWidget);
    expect(find.textContaining('11월 30일 – 12월 6일'), findsOneWidget);

    // 월(오늘): nSuns 벤치 3주 2일, 탑 세트 95 × 1+
    final mon = find.byKey(const Key('web-week-row-2026-11-30-0'));
    expect(mon, findsOneWidget);
    expect(find.descendant(of: mon, matching: find.text('nSuns 5/3/1 LP · 3주 2일')), findsOneWidget);
    expect(find.descendant(of: mon, matching: find.text('95 × 1+')), findsOneWidget);
    expect(find.descendant(of: mon, matching: find.text('오늘')), findsOneWidget);

    // 같은 날 SHIFT 프로그램(오늘부터 추정): 예상 칩
    final mon2 = find.byKey(const Key('web-week-row-2026-11-30-1'));
    expect(find.descendant(of: mon2, matching: find.textContaining('5/3/1 BBB')), findsOneWidget);
    expect(find.descendant(of: mon2, matching: find.text('예상')), findsOneWidget);

    // 화 12/1: 쉬는 날, 수 12/2: 예정 운동, 목 12/3: nSuns 스쿼트
    expect(find.descendant(of: find.byKey(const Key('web-week-row-2026-12-01')), matching: find.text('쉬는 날')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('web-week-row-2026-12-02-0')), matching: find.text('하체 A')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('web-week-row-2026-12-03-0')), matching: find.text('170 × 1+')), findsOneWidget);
    expect(find.text('기록은 휴대폰 앱에서 합니다. 끝난 날은 여기서 결과와 판정(성공·실패)을 봅니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('끝난 날: 완료 칩과 성공/실패 판정', (tester) async {
    final env = await seedWeek(programs: false, scheduled: false);
    // 어제(일)가 아니라 이번 주 안: 11/30 오전 세션은 목표 미달, 12/1 세션은 목표 달성은 아직 미래라 쓰지 않는다.
    await doneSession(env, DateTime.utc(2026, 11, 30, 1), reps: 4);
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage());

    final row = find.byKey(const Key('web-week-row-2026-11-30-0'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('완료')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('실패')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('100 × 4')), findsOneWidget);
    expect(find.textContaining('1회 예정 · 1회 완료'), findsOneWidget);
  });

  testWidgets('피로도·부위별 볼륨·겹침 경고', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(
      tester,
      const WebWeekPage(),
      conflicts: const MuscleFatigueResult(
        upcomingConflicts: [
          UpcomingConflict(
            source: 'SCHEDULED',
            refId: 'sw-1',
            title: '하체 A',
            date: '2026-12-02',
            muscles: [(muscle: 'QUADS', predictedScore: 62)],
          ),
        ],
      ),
    );
    expect(find.byKey(const Key('web-fatigue-score')), findsOneWidget);
    expect(find.text('38'), findsOneWidget);
    expect(find.text('보통'), findsOneWidget);
    expect(find.text('RPE 평균 8.1'), findsOneWidget);
    expect(find.byKey(const Key('web-volume-CHEST')), findsOneWidget);
    expect(find.text('8/10'), findsOneWidget);
    expect(find.byKey(const Key('web-conflict')), findsOneWidget);
    expect(find.textContaining('12/2 하체 A'), findsOneWidget);
  });

  testWidgets('진행 중 프로그램이 없으면 빈 상태 + 프로그램 보기', (tester) async {
    final env = await seedWeek(programs: false, scheduled: false);
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage());
    expect(find.byKey(const Key('web-empty')), findsOneWidget);
    expect(find.text('진행 중인 프로그램이 없어요'), findsWidgets);
    await tester.tap(find.byKey(const Key('web-empty-button')));
    await tester.pumpAndSettle();
    expect(h.location, '/programs');
  });

  testWidgets('버튼: 계획 달력·프로그램 편집으로 이동', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage());
    await tester.tap(find.byKey(const Key('web-week-go-plan')));
    await tester.pumpAndSettle();
    expect(h.location, '/plan');
    h.router.go('/page');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('web-week-go-programs')));
    await tester.pumpAndSettle();
    expect(h.location, '/programs');
  });

  testWidgets('좁은 화면(390px): 한 열로 쌓이고 넘침 없음', (tester) async {
    final env = await seedWeek();
    final h = WebHarness(env);
    await h.pump(tester, const WebWeekPage(), size: const Size(390, 844));
    expect(find.byKey(const Key('web-week-row-2026-11-30-0')), findsOneWidget);
    expect(find.text('95 × 1+'), findsWidgets);
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -1200));
    await tester.pump();
    expect(find.byKey(const Key('web-fatigue-score')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('buildWeekDays: 입력이 없으면 7일이 모두 쉬는 날', () {
    final days = [for (var i = 0; i < 7; i++) DateTime(2026, 11, 30 + i)];
    final out = buildWeekDays(days: days, today: DateTime(2026, 11, 30), entries: const [], sessions: const {});
    expect(out.length, 7);
    expect(out.every((d) => d.isRest), isTrue);
    expect(weekCounts(out), (planned: 0, done: 0));
  });
}
