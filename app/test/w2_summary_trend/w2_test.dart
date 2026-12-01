// W2: 기록 탭 요약 카드(기간 전환 합계)와 MY 내 수치 칸 미니 그래프.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/stats/stats_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

WeeklyVolume _weekly() {
  // 최신 주가 마지막. 2026-12-01(화)이 든 주 = 11-30.
  const vols = [1000.0, 2000.0, 3000.0, 4000.0, 5000.0, 6000.0];
  const counts = [1, 2, 2, 3, 1, 2];
  return WeeklyVolume([
    for (var i = 0; i < vols.length; i++)
      WeekVolume(
        weekStart: DateTime.utc(2026, 11, 30).subtract(Duration(days: 7 * (vols.length - 1 - i))).toIso8601String().substring(0, 10),
        totalVolumeKg: vols[i],
        sessions: counts[i],
      ),
  ]);
}

String _text(WidgetTester t, String key) => (t.widget(find.byKey(Key(key))) as Text).data!;

void main() {
  test('periodTotals: 기간별 마지막 N주 합과 하루 평균(이번 주는 월요일부터 오늘까지)', () {
    final today = DateTime(2026, 12, 1); // 화요일
    final w = periodTotals(_weekly(), VolumePeriod.week, today);
    expect((w.volumeKg, w.sessions, w.dailyAvgKg), (6000.0, 2, 3000.0));
    final m = periodTotals(_weekly(), VolumePeriod.month, today);
    expect((m.volumeKg, m.sessions), (18000.0, 8));
    expect(m.dailyAvgKg, closeTo(18000 / 23, 1e-9));
    final y = periodTotals(_weekly(), VolumePeriod.year, today); // 데이터가 6주뿐이어도 있는 만큼 합산
    expect((y.volumeKg, y.sessions), (21000.0, 11));
    expect(y.dailyAvgKg, closeTo(21000 / 359, 1e-9));
    // 서버가 sessions 를 안 주면 0
    expect(WeekVolume.fromJson({'weekStart': '2026-11-30', 'totalVolumeKg': 10}).sessions, 0);
  });

  testWidgets('기록 탭 요약 카드: 기간 칩을 바꾸면 합계가 바뀐다(고정 시계)', (t) async {
    final e = AppEnv(start: DateTime.utc(2026, 12, 1, 3));
    e.stats.weekly = _weekly();
    await e.pump(t, initial: Routes.history);
    await settle(t);
    expect(find.byKey(const Key('history-summary')), findsOneWidget);
    // 기본 1개월
    expect(_text(t, 'history-summary-volume'), '18,000kg');
    expect(_text(t, 'history-summary-count'), '8회');
    expect(_text(t, 'history-summary-avg'), '783kg');

    await t.tap(find.byKey(const Key('history-summary-week')));
    await settle(t);
    expect(_text(t, 'history-summary-volume'), '6,000kg');
    expect(_text(t, 'history-summary-count'), '2회');
    expect(_text(t, 'history-summary-avg'), '3,000kg');

    await t.tap(find.byKey(const Key('history-summary-year')));
    await settle(t);
    expect(_text(t, 'history-summary-volume'), '21,000kg');
    expect(_text(t, 'history-summary-count'), '11회');
    expect(_text(t, 'history-summary-avg'), '58kg');
  });

  testWidgets('기록 탭 요약 카드: 서버 오류면 카드를 숨긴다', (t) async {
    final e = AppEnv(start: DateTime.utc(2026, 12, 1, 3));
    e.stats.failure = Exception('offline');
    await e.pump(t, initial: Routes.history);
    await settle(t);
    expect(find.byKey(const Key('history-summary')), findsNothing);
  });

  testWidgets('MY 내 수치: 칸을 누르면 그 지표 그래프가 펼쳐지고 다시 누르면 접힌다', (t) async {
    final e = AppEnv();
    final base = DateTime.utc(2026, 11, 25);
    for (final (i, d) in [0, 14, 30].indexed) {
      await e.body.add(
        BodyMeasurement(
          id: 'b$i',
          measuredAt: base.subtract(Duration(days: d)),
          weightKg: 78.0 + i,
          bodyFatPct: 18.0 + i,
          skeletalMuscleKg: i == 0 ? 35.0 : null, // 골격근은 기록 1개뿐
        ),
      );
    }
    await e.pump(t, initial: Routes.me);
    await settle(t);
    expect(find.byKey(const Key('me-body-trend')), findsNothing);

    await t.tap(find.byKey(const Key('me-body-weight-tap')));
    await settle(t);
    expect(find.byKey(const Key('me-body-trend')), findsOneWidget);
    expect(find.byKey(const Key('me-body-chart')), findsOneWidget);
    expect(find.text('체중 추이'), findsOneWidget);

    await t.tap(find.byKey(const Key('me-body-fat-tap')));
    await settle(t);
    expect(find.text('체지방률 추이'), findsOneWidget);
    expect(find.text('체중 추이'), findsNothing);

    await t.tap(find.byKey(const Key('me-body-muscle-tap')));
    await settle(t);
    expect(find.byKey(const Key('me-body-chart-empty')), findsOneWidget); // 점이 모자라면 안내

    await t.tap(find.byKey(const Key('me-body-muscle-tap')));
    await settle(t);
    expect(find.byKey(const Key('me-body-trend')), findsNothing);
  });

  testWidgets('MY 내 수치: 펼친 그래프의 기록 추가는 기존 입력 시트를 연다', (t) async {
    final e = AppEnv();
    await e.body.add(BodyMeasurement(id: 'b0', measuredAt: DateTime.utc(2026, 11, 25), weightKg: 78));
    await e.pump(t, initial: Routes.me);
    await settle(t);
    await t.tap(find.byKey(const Key('me-body-weight-tap')));
    await settle(t);
    await t.tap(find.byKey(const Key('me-body-chart-add')));
    await settle(t);
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
