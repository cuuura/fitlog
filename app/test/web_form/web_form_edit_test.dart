// 넓은 웹(PC) 입력 화면 틀: 예정 운동 수정 · 기록 수정.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/ui/bottom_action_bar.dart';
import 'package:fitlog/features/scheduled/scheduled_edit_page.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';
import '../v02_b3/harness.dart' as b3;

class _Sched extends Harness {
  @override
  List<Override> get overrides => [...super.overrides, isWebProvider.overrideWithValue(true)];
}

class _Sess extends b3.B3Harness {
  @override
  List<Override> get overrides => [...super.overrides, isWebProvider.overrideWithValue(true)];
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openSched(WidgetTester t, double width) async {
  final h = _Sched();
  await h.scheduled.upsert(
    ScheduledWorkout(
      id: 'sw1',
      plannedDate: '2026-11-26',
      title: '하체',
      items: [
        ScheduledItem(
          exerciseId: squat.id,
          sets: const [ScheduledSet(targetWeightKg: 80, targetReps: 8)],
        ),
      ],
    ),
  );
  await h.pump(
    t,
    initial: '/scheduled/sw1/edit',
    extraRoutes: [GoRoute(path: '/scheduled/:id/edit', builder: (_, s) => ScheduledEditPage(scheduledId: s.pathParameters['id']!))],
  );
  t.view.physicalSize = Size(width, 900);
  await settle(t);
}

void main() {
  testWidgets('예정 수정: 넓은 웹은 WebFormFrame + 헤더 저장 버튼', (t) async {
    await openSched(t, 1440);
    expect(find.byKey(const Key('web-form-frame')), findsOneWidget);
    expect(find.byKey(const Key('sched-save')), findsOneWidget);
    expect(find.byKey(const Key('sched-date')), findsOneWidget);
    expect(find.byKey(const Key('sched-title')), findsOneWidget);
    expect(find.byKey(const Key('sched-note')), findsOneWidget);
    expect(find.byKey(const Key('sched-summary')), findsOneWidget);
    expect(find.byType(BottomActionBar), findsNothing);
  });

  testWidgets('예정 수정: 좁은 폭은 하단 저장 바 그대로', (t) async {
    await openSched(t, 400);
    expect(find.byKey(const Key('web-form-frame')), findsNothing);
    expect(find.byType(BottomActionBar), findsOneWidget);
    expect(find.byKey(const Key('sched-save')), findsOneWidget);
  });

  testWidgets('기록 수정: 넓은 웹은 WebFormFrame, 좁은 폭은 기존 Scaffold', (t) async {
    final h = _Sess();
    final s = await h.finished(DateTime.utc(2026, 11, 15, 12), lifts: [('ex-squat', [(100.0, 5)])]);
    await h.pump(t, '/sessions/${s.id}/edit');
    t.view.physicalSize = const Size(1440, 900);
    await settle(t);
    expect(find.byKey(const Key('web-form-frame')), findsOneWidget);
    expect(find.byKey(const Key('edit-start')), findsOneWidget);
    expect(find.byKey(const Key('edit-note')), findsOneWidget);
    expect(find.byKey(const Key('edit-summary')), findsOneWidget);
    expect(find.byType(BottomActionBar), findsNothing);

    t.view.physicalSize = const Size(400, 900);
    await settle(t);
    expect(find.byKey(const Key('web-form-frame')), findsNothing);
    expect(find.byKey(const Key('edit-start')), findsOneWidget);
  });
}
