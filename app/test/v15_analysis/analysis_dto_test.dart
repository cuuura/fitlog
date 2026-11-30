// 계약 v1.5 analysis.md 의 JSON 예시를 DTO 로 읽는다. 모르는 코드·없는 선택 필드가 있어도 죽지 않아야 한다.
import 'package:fitlog/core/api/analysis_web_dto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_analysis.dart';

void main() {
  test('대시보드: 계약 예시(§1)', () {
    final d = AnalysisDashboard.fromJson({
      'weeks': 12,
      'generatedAt': '2026-11-30T03:00:00.000Z',
      'tiles': [
        {
          'key': 'STRENGTH_TREND', 'group': 'STRENGTH', 'value': 437.5, 'unit': 'KG', 'delta': 22.5,
          'series': [415.0, 418.0, null, 423.0], 'warn': false, 'status': 'RISING', 'reason': 'STRENGTH_UP',
          'items': [{'key': 'SQUAT', 'nameKo': '스쿼트', 'exerciseId': 'e1', 'value': 160.0, 'secondary': 12.5}],
        },
      ],
    });
    final t = d.tiles.single;
    expect(t.key, TileKey.strengthTrend);
    expect(t.group, TileGroup.strength);
    expect(t.unit, TileUnit.kg);
    expect(t.series, [415.0, 418.0, null, 423.0]);
    expect(t.items.single.secondary, 12.5);
    expect(d.warnCount, 0);
  });

  test('대시보드: 목업 9칸, 주의 3건', () {
    final d = AnalysisDashboard.fromJson(dashboardJson());
    expect(d.tiles, hasLength(9));
    expect(d.warnCount, 3);
    expect(d.tile(TileKey.balance)!.unit, TileUnit.ratio);
    expect(d.tile(TileKey.programReview)!.unit, TileUnit.kgPerWeek);
    expect(d.tile(TileKey.intensity)!.unit, TileUnit.percentFraction);
  });

  test('모르는 코드는 unknown 으로, 없는 필드는 null/빈 값', () {
    final d = AnalysisDashboard.fromJson({
      'tiles': [
        {'key': 'FUTURE_TOOL', 'group': 'SPACE', 'unit': 'PARSEC', 'status': 'WARP'},
        {'key': 'BODY'},
      ],
    });
    expect(d.weeks, 12);
    expect(d.tiles.first.key, TileKey.unknown);
    expect(d.tiles.first.group, TileGroup.unknown);
    expect(d.tiles.first.unit, TileUnit.unknown);
    expect(d.tiles.first.value, isNull);
    expect(d.tiles.first.series, isEmpty);
    expect(d.tiles.last.key, TileKey.body);
    expect(d.tiles.last.warn, isFalse);
    expect(AnalysisDashboard.fromJson({}).tiles, isEmpty);
  });

  test('정체 구간(§2): 원인 코드와 시리즈', () {
    final r = PlateauResult.fromJson(plateauJson());
    expect(r.exercises.first.status, PlateauStatus.falling);
    final bench = r.exercises[1];
    expect(bench.status, PlateauStatus.stalled);
    expect(bench.stalledWeeks, 3);
    expect(bench.series.last.partial, isTrue);
    expect(bench.currentE1rmKg, 104.5);
    expect(bench.causes!.codes, [PlateauCause.setsDown, PlateauCause.rpeUp]);
    expect(bench.causes!.delta.weeklySets, -6.0);
    expect(r.exercises.last.causes!.codes, isEmpty);
    // 모르는 상태·원인
    final u = PlateauExercise.fromJson({
      'exerciseId': 'x', 'nameKo': 'y', 'status': 'ZZZ',
      'causes': {'codes': ['NEW_CODE', 'RPE_UP']},
    });
    expect(u.status, PlateauStatus.unknown);
    expect(u.causes!.codes, [PlateauCause.unknown, PlateauCause.rpeUp]);
    expect(u.series, isEmpty);
  });

  test('균형(§3): IN 은 inRange, 값 없는 NO_DATA', () {
    final r = BalanceResult.fromJson(balanceJson());
    expect(r.ratios.first.status, RatioStatus.low);
    expect(r.ratios.first.lackingMuscles, contains('LATS'));
    expect(r.ratios[2].status, RatioStatus.inRange);
    expect(r.suggestions.first.deficitSets, 6.0);
    expect(r.suggestions.first.relatedLift, isNull);
    final n = BalanceRatio.fromJson({'key': 'PUSH_PULL', 'status': 'NO_DATA', 'rangeMin': 1, 'rangeMax': 1.2});
    expect(n.status, RatioStatus.noData);
    expect(n.value, isNull);
    expect(BalanceRatio.fromJson({'key': 'X', 'status': 'WHAT'}).status, RatioStatus.unknown);
  });

  test('강도(§4): weeks 는 목록, 버킷 5칸 보정', () {
    final r = IntensityResult.fromJson(intensityJson());
    expect(r.weeks, hasLength(12));
    expect(r.current!.partial, isTrue);
    expect(r.latestDeload!.deloadBaselineHeavySets, 12.5);
    expect(IntensityWeek.fromJson({'weekStart': '2026-09-28', 'buckets': [1, 2]}).buckets, [1, 2, 0, 0, 0]);
    expect(r.bucketEdges, [0.6, 0.7, 0.8, 0.9]);
  });

  test('프로그램 회고(§5): 하이라이트와 선택 필드 생략', () {
    final r = ProgramReview.fromJson(programReviewJson());
    expect(r.programs.first.status, ProgramStatus.active);
    expect(r.programs[1].status, ProgramStatus.finished);
    expect(r.programs.first.big3.gainPerWeekKg, 2.25);
    expect(r.highlights.bestGainInstanceId, 'i2');
    expect(r.byId(r.highlights.mostConsistentInstanceId)!.name, contains('nSuns'));
    expect(r.highlights.mostFailedExercise!.successRate, 0.74);
    // 분모 0 → rate 생략, endFatigue·big3 생략
    final p = ProgramReviewItem.fromJson({'instanceId': 'a', 'name': 'n', 'status': 'PAUSED', 'attendance': {'completed': 0}});
    expect(p.attendance.rate, isNull);
    expect(p.endFatigue, isNull);
    expect(p.big3.startKg, isNull);
    expect(ProgramReview.fromJson({}).programs, isEmpty);
  });

  test('목표(§6)·예측(§7)', () {
    final g = AnalysisGoal.fromJson({
      'key': 'EXERCISE:e', 'type': 'EXERCISE', 'exerciseId': 'e', 'nameKo': '벤치프레스', 'targetKg': 110,
      'createdAt': '2026-11-01T00:00:00Z', 'updatedAt': '2026-11-01T00:00:00Z',
    });
    expect(g.type, GoalType.exercise);
    expect(g.targetKg, 110.0);
    expect(g.startKg, isNull);
    expect(goalTypeCode(GoalType.big3Total), 'BIG3_TOTAL');
    final f = [for (final j in forecastJson()) GoalForecast.fromJson(j)];
    expect(f.first.status, GoalStatus.onTrack);
    expect(f.first.pessimisticDate, '2027-03-16');
    expect(f.first.series[3].excluded, isTrue);
    expect(f[2].status, GoalStatus.reached);
    expect(f[3].type, GoalType.bodyWeight);
    expect(f[3].reason, 'FLAT_OR_WRONG_DIRECTION');
    expect(f[3].predictedDate, isNull);
    final u = GoalForecast.fromJson({'key': 'k', 'type': 'MYSTERY', 'targetKg': 1, 'status': 'MAYBE'});
    expect(u.status, GoalStatus.unknown);
    expect(u.series, isEmpty);
  });

  test('성공 패턴(§8): 칸 조회, 비어 있는 overall', () {
    final p = SuccessPatterns.fromJson(patternsJson());
    expect(p.cell(benchId, 6)!.rate, closeTo(0.786, 1e-9));
    expect(p.cell(benchId, 2), isNull);
    expect(p.restDays.map((b) => b.bucket), ['0', '1', '2PLUS']);
    final e = SuccessPatterns.fromJson({'overall': {'sets': 0, 'successes': 0}});
    expect(e.overall.rate, isNull);
    expect(e.exercises, isEmpty);
  });

  test('부위별 피로도(§9)', () {
    final f = MuscleFatigueResult.fromJson(fatigueJson());
    expect(f.asOf, isNotNull);
    expect(f.muscles.first.muscle, 'CHEST');
    expect(f.muscles.first.series, hasLength(14));
    expect(f.upcomingConflicts.single.source, ConflictSource.program);
    expect(f.upcomingConflicts.single.planSeq, 5);
    expect(f.upcomingConflicts.single.muscles.first.predictedScore, 62);
    final u = UpcomingConflict.fromJson({'source': 'TELEPATHY', 'title': 't'});
    expect(u.source, ConflictSource.unknown);
    expect(u.muscles, isEmpty);
    expect(MuscleFatigueResult.fromJson({}).muscles, isEmpty);
  });
}
