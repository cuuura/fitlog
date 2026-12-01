// 넓은 웹(PC)의 세트 줄 안 입력: 예정 운동 수정 · 기록 수정. 모바일(좁은 폭·웹 아님)은 시트 그대로.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/scheduled/scheduled_edit_page.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';
import '../v02_b3/harness.dart' as b3;

class _WebHarness extends Harness {
  _WebHarness(this.web);
  final bool web;
  @override
  List<Override> get overrides => [...super.overrides, isWebProvider.overrideWithValue(web)];
}

class _WebB3 extends b3.B3Harness {
  @override
  List<Override> get overrides => [...super.overrides, isWebProvider.overrideWithValue(true)];
}

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

ScheduledWorkout sw() => ScheduledWorkout(
  id: 'sw1',
  plannedDate: '2026-11-26',
  title: '하체',
  items: [
    ScheduledItem(
      exerciseId: squat.id,
      sets: const [
        ScheduledSet(targetWeightKg: 80, targetReps: 8, targetRepsMax: 10, targetRir: 2),
        ScheduledSet(targetWeightKg: 80, targetReps: 8, targetRepsMax: 10, targetRir: 2),
      ],
    ),
  ],
);

Future<Harness> openSched(WidgetTester t, {required bool web, double width = 1280}) async {
  final h = _WebHarness(web);
  await h.scheduled.upsert(sw());
  await h.pump(
    t,
    initial: '/scheduled/sw1/edit',
    extraRoutes: [GoRoute(path: '/scheduled/:id/edit', builder: (_, s) => ScheduledEditPage(scheduledId: s.pathParameters['id']!))],
  );
  t.view.physicalSize = Size(width, 1800);
  await settle(t);
  return h;
}

Finder cell(String code, String id) => find.byKey(Key('sched-cell-$code-$id'));
bool hasFocus(WidgetTester t, Finder f) => t.widget<TextField>(f).focusNode!.hasFocus;
String text(WidgetTester t, Finder f) => t.widget<TextField>(f).controller!.text;

Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool alt = false, bool shift = false}) async {
  if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await settle(t, 2);
}

void main() {
  testWidgets('예정 수정(넓은 웹): 칸에 바로 입력하면 저장에 반영, 시트는 열리지 않는다', (t) async {
    final h = await openSched(t, web: true);
    expect(cell('w', '0-0'), findsOneWidget);
    expect(cell('rm', '0-0'), findsOneWidget);
    expect(cell('rir', '0-0'), findsOneWidget);
    expect(find.byKey(const Key('sched-inline-hint')), findsWidgets);

    await t.enterText(cell('w', '0-0'), '90');
    await t.enterText(cell('r', '0-0'), '6');
    await t.enterText(cell('rm', '0-0'), '8');
    await t.enterText(cell('rir', '0-0'), '1');
    await t.tap(find.byKey(const Key('sched-set-row-0-0')), warnIfMissed: false);
    await settle(t);
    expect(find.byKey(const Key('sched-set-done')), findsNothing);

    await t.ensureVisible(find.byKey(const Key('sched-save')));
    await t.tap(find.byKey(const Key('sched-save')));
    await settle(t);
    final s = h.scheduled.all.single.items.single.sets.first;
    expect((s.targetWeightKg, s.targetReps, s.targetRepsMax, s.targetRir), (90, 6, 8, 1));
  });

  testWidgets('키보드: Tab · Enter · 화살표 이동, 마지막 줄 Enter는 세트 추가 후 포커스', (t) async {
    await openSched(t, web: true);
    await t.tap(cell('w', '0-0'));
    await settle(t);
    expect(hasFocus(t, cell('w', '0-0')), isTrue);
    expect(t.widget<TextField>(cell('w', '0-0')).controller!.selection.extentOffset, 2, reason: '포커스 시 전체 선택');

    await key(t, LogicalKeyboardKey.tab);
    expect(hasFocus(t, cell('r', '0-0')), isTrue);
    await key(t, LogicalKeyboardKey.tab);
    await key(t, LogicalKeyboardKey.tab);
    expect(hasFocus(t, cell('rir', '0-0')), isTrue);
    await key(t, LogicalKeyboardKey.tab);
    expect(hasFocus(t, cell('w', '0-1')), isTrue, reason: '다음 줄 처음으로');
    await key(t, LogicalKeyboardKey.tab, shift: true);
    expect(hasFocus(t, cell('rir', '0-0')), isTrue);

    await key(t, LogicalKeyboardKey.arrowDown);
    expect(hasFocus(t, cell('rir', '0-1')), isTrue);
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(hasFocus(t, cell('rir', '0-0')), isTrue);
    await key(t, LogicalKeyboardKey.enter);
    expect(hasFocus(t, cell('rir', '0-1')), isTrue, reason: '같은 칸의 다음 줄');

    await key(t, LogicalKeyboardKey.enter); // 마지막 줄 -> 추가
    await settle(t);
    expect(find.byKey(const Key('sched-set-row-0-2')), findsOneWidget);
    expect(text(t, cell('w', '0-2')), '80', reason: '마지막 세트 값 복사');
    expect(hasFocus(t, cell('rir', '0-2')), isTrue);
  });

  testWidgets('Alt+↑↓로 값 조절: 무게 2.5, Shift면 0.5, 횟수 ±1', (t) async {
    await openSched(t, web: true);
    await t.tap(cell('w', '0-0'));
    await settle(t);
    await key(t, LogicalKeyboardKey.arrowUp, alt: true);
    expect(text(t, cell('w', '0-0')), '82.5');
    await key(t, LogicalKeyboardKey.arrowDown, alt: true, shift: true);
    expect(text(t, cell('w', '0-0')), '82');
    await key(t, LogicalKeyboardKey.tab);
    await key(t, LogicalKeyboardKey.arrowUp, alt: true);
    expect(text(t, cell('r', '0-0')), '9');
    expect(hasFocus(t, cell('r', '0-0')), isTrue);
  });

  testWidgets('세트 라벨로 워밍업 전환, 줄 메뉴: 복제 · 삭제(되돌리기) · 자세히(시트)', (t) async {
    await openSched(t, web: true);
    expect(find.text('W1'), findsNothing);
    await t.tap(find.byKey(const Key('sched-label-0-0')));
    await settle(t);
    expect(find.text('W1'), findsOneWidget);

    await t.tap(find.byKey(const Key('sched-row-menu-0-1')));
    await settle(t);
    await t.tap(find.byKey(const Key('sched-row-dup-0-1')));
    await settle(t);
    expect(find.byKey(const Key('sched-set-row-0-2')), findsOneWidget);
    expect(text(t, cell('w', '0-2')), '80');

    await t.tap(find.byKey(const Key('sched-row-menu-0-2')));
    await settle(t);
    await t.tap(find.byKey(const Key('sched-row-delete-0-2')));
    await settle(t);
    expect(find.byKey(const Key('sched-set-row-0-2')), findsNothing);
    expect(find.text('되돌리기'), findsOneWidget);
    await t.tap(find.text('되돌리기'));
    await settle(t);
    expect(find.byKey(const Key('sched-set-row-0-2')), findsOneWidget);

    await t.tap(find.byKey(const Key('sched-row-menu-0-0')));
    await settle(t);
    await t.tap(find.byKey(const Key('sched-row-details-0-0')));
    await settle(t);
    expect(find.byKey(const Key('sched-set-done')), findsOneWidget);
  });

  testWidgets('모바일: 웹이 아니면 넓어도, 웹이어도 좁으면 줄을 눌러 시트를 연다', (t) async {
    for (final (web, width) in [(false, 1280.0), (true, 800.0)]) {
      await openSched(t, web: web, width: width);
      expect(cell('w', '0-0'), findsNothing);
      expect(find.byKey(const Key('sched-inline-hint')), findsNothing);
      await t.tap(find.byKey(const Key('sched-set-row-0-0')));
      await settle(t);
      expect(find.byKey(const Key('sched-set-done')), findsOneWidget);
      await t.tap(find.byKey(const Key('sched-set-done')));
      await settle(t);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('기록 수정(넓은 웹): 칸 입력이 바로 저장되고 Enter로 세트가 추가된다', (t) async {
    final h = _WebB3();
    final start = DateTime.utc(2026, 11, 15, 12);
    final s = await h.finished(start, lifts: [
      ('ex-squat', [(100.0, 5)]),
    ]);
    final w = s.exercises.single.sets.single;
    await h.pump(t, Routes.sessionEdit(s.id));
    t.view.physicalSize = const Size(1280, 1600);
    await settle(t);
    Future<Session> reload() async => (await h.sessions.watchSession(s.id).first)!;

    final wf = find.byKey(Key('edit-cell-w-${w.id}'));
    expect(wf, findsOneWidget);
    expect(find.byKey(Key('edit-cell-rir-${w.id}')), findsNothing);
    await t.ensureVisible(wf);
    await t.enterText(wf, '112.5');
    await t.enterText(find.byKey(Key('edit-cell-r-${w.id}')), '3');
    await settle(t);
    var cur = (await reload()).exercises.single.sets.single;
    expect((cur.weightKg, cur.reps), (112.5, 3));

    await t.tap(wf);
    await key(t, LogicalKeyboardKey.arrowUp, alt: true);
    cur = (await reload()).exercises.single.sets.single;
    expect(cur.weightKg, 115);

    await key(t, LogicalKeyboardKey.enter);
    await settle(t);
    expect((await reload()).exercises.single.sets.length, 2);

    await t.tap(find.byKey(Key('edit-label-${w.id}')));
    await settle(t);
    expect((await reload()).exercises.single.sets.first.isWarmup, isTrue);

    await t.tap(find.byKey(Key('edit-row-menu-${w.id}')));
    await settle(t);
    await t.tap(find.byKey(Key('edit-row-details-${w.id}')));
    await settle(t);
    expect(find.byKey(const Key('edit-set-done')), findsOneWidget);
  });
}
