// STA-5·STA-7 집계 화면의 순수 로직과 Provider. 점수·집계는 서버가 계산하고 앱은 비교 표시만 한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/program_dto.dart' show formatDate;
import '../../core/clock.dart';
import '../../data/providers.dart';
import '../session/session_controller.dart' show deviceTimezoneProvider;

/// 지난 기간과 비교한 방향.
enum Trend { up, down, same }

class Delta {
  const Delta(this.trend, this.diff, this.percent);
  final Trend trend;

  /// 절댓값 차이.
  final double diff;

  /// 지난 값이 0보다 크면 변화율(절댓값, 반올림 정수 %), 아니면 null.
  final int? percent;

  String get arrow => switch (trend) {
    Trend.up => '▲',
    Trend.down => '▼',
    Trend.same => '–',
  };
}

/// [current]를 [previous]와 비교한다. 지난 값이 없으면 null(표시 안 함).
Delta? compareToPrevious(num current, num? previous) {
  if (previous == null) return null;
  final d = current - previous;
  final pct = previous > 0 ? (d.abs() / previous * 100).round() : null;
  if (d.abs() < 1e-9) return Delta(Trend.same, 0, pct == null ? null : 0);
  return Delta(d > 0 ? Trend.up : Trend.down, d.abs().toDouble(), pct);
}

/// 주간 목표 세트(기본값, analysis.md §4). 목표가 없는 근육은 목록에 없다.
const weeklySetTargets = <String, int>{
  'CHEST': 10,
  'BACK': 10,
  'LATS': 10,
  'SHOULDERS': 10,
  'QUADS': 10,
  'HAMSTRINGS': 10,
  'GLUTES': 10,
  'BICEPS': 6,
  'TRICEPS': 6,
  'REAR_DELTS': 6,
  'CALVES': 6,
  'ABS': 6,
};

/// 이번 주 근육별 세트 vs 목표. 목표 근육은 0세트여도 모두 나오고, 그 밖에 이번 주 세트가 있는 근육은 뒤에 붙는다.
/// 목표 대비 비율이 낮은 순(부족한 근육이 위).
List<({String muscle, double sets, int? target})> muscleVsTarget(WeekVolume? week) {
  final rows = <({String muscle, double sets, int? target})>[
    for (final e in weeklySetTargets.entries) (muscle: e.key, sets: week?.setsOf(e.key) ?? 0, target: e.value),
  ];
  rows.sort((a, b) => (a.sets / a.target!).compareTo(b.sets / b.target!));
  final extra = [
    for (final m in week?.muscles ?? const <MuscleVolume>[])
      if (!weeklySetTargets.containsKey(m.muscle) && m.sets > 0) (muscle: m.muscle, sets: m.sets, target: null as int?),
  ]..sort((a, b) => b.sets.compareTo(a.sets));
  return [...rows, ...extra];
}

/// 'yyyy-MM-dd'(주 시작) → 'M/d'.
String weekLabel(String weekStart) {
  final d = DateTime.tryParse(weekStart);
  return d == null ? weekStart : '${d.month}/${d.day}';
}

typedef SummaryKey = ({SummaryPeriod period, String date});

/// 오늘 기준 날짜 문자열(기기 로컬).
final todayKeyProvider = Provider<String>((ref) => formatDate(ref.watch(clockProvider)().toLocal()));

final periodSummaryProvider = FutureProvider.autoDispose.family<PeriodSummary, SummaryKey>(
  (ref, key) async => ref
      .watch(statsRepositoryProvider)
      .summary(key.period, DateTime.parse(key.date), tz: await ref.read(deviceTimezoneProvider)()),
  retry: (_, _) => null,
);

final weeklyVolumeProvider = FutureProvider.autoDispose<WeeklyVolume>(
  (ref) async =>
      ref.watch(statsRepositoryProvider).weeklyVolume(weeks: 8, tz: await ref.read(deviceTimezoneProvider)()),
  retry: (_, _) => null,
);
