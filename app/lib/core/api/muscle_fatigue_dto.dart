// contracts/v1.5/analysis.md 9절 GET /v1/analysis/muscle-fatigue 응답 중 "이번 주" 화면이 쓰는 부분.
// 모르는 키는 무시하고 없는 키는 기본값으로 읽는다.

/// 앞으로 7일 안의 예정 세션 중, 아직 덜 회복된 부위를 쓰는 것.
class UpcomingConflict {
  /// SCHEDULED | PROGRAM.
  final String source;
  final String refId;
  final String title;

  /// yyyy-MM-dd.
  final String date;
  final bool dateEstimated;

  /// 부위 코드 → 예측 점수(점수 내림차순).
  final List<({String muscle, int predictedScore})> muscles;
  const UpcomingConflict({
    required this.source,
    required this.refId,
    required this.title,
    required this.date,
    this.dateEstimated = false,
    this.muscles = const [],
  });

  factory UpcomingConflict.fromJson(Map<String, Object?> j) => UpcomingConflict(
    source: j['source'] as String? ?? '',
    refId: j['refId'] as String? ?? '',
    title: j['title'] as String? ?? '',
    date: j['date'] as String? ?? '',
    dateEstimated: j['dateEstimated'] as bool? ?? false,
    muscles: [
      for (final m in (j['muscles'] as List? ?? const []))
        if (m is Map) (muscle: m['muscle'] as String? ?? '', predictedScore: (m['predictedScore'] as num?)?.toInt() ?? 0),
    ],
  );
}

class MuscleFatigueResult {
  final List<UpcomingConflict> upcomingConflicts;
  const MuscleFatigueResult({this.upcomingConflicts = const []});

  factory MuscleFatigueResult.fromJson(Map<String, Object?> j) => MuscleFatigueResult(
    upcomingConflicts: [
      for (final c in (j['upcomingConflicts'] as List? ?? const []))
        if (c is Map) UpcomingConflict.fromJson(c.cast()),
    ],
  );
}
