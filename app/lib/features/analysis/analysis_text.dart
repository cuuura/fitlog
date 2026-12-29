// 서버가 내린 기계 코드(reason·status·cause·ratio key)를 한국어(ARB) 문장으로 바꾸는 곳.
// 모르는 코드는 빈 문자열/원문으로 두어 화면이 죽지 않게 한다.
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/api/dto.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';

/// 상세 화면의 네 갈래.
enum ToolGroup { strength, recovery, balance, habit }

/// 상세 화면 8종. [slug] 는 /analysis/:tool 경로 조각.
enum AnalysisTool {
  strength('strength', ToolGroup.strength),
  plateau('plateau', ToolGroup.strength),
  goal('goal', ToolGroup.strength),
  muscleFatigue('muscle-fatigue', ToolGroup.recovery),
  intensity('intensity', ToolGroup.recovery),
  balance('balance', ToolGroup.balance),
  patterns('patterns', ToolGroup.habit),
  programs('programs', ToolGroup.habit);

  const AnalysisTool(this.slug, this.group);
  final String slug;
  final ToolGroup group;

  String get path => '/analysis/$slug';

  /// 회원 분석(트레이너)이면 `/members/{m}/analysis/{slug}`.
  String pathFor(String? memberId) => memberId == null ? path : '/members/$memberId/analysis/$slug';

  /// 분석 대시보드 경로. 회원 분석이면 회원 전용 경로.
  static String homePath(String? memberId) => memberId == null ? '/analysis' : '/members/$memberId/analysis';

  static AnalysisTool? fromSlug(String s) => AnalysisTool.values.where((t) => t.slug == s).firstOrNull;

  /// 같은 갈래의 도구(목업의 chips 순서). 균형과 몸의 신체 수치는 근력 추이 상세에 들어 있어 따로 없다.
  List<AnalysisTool> get siblings => AnalysisTool.values.where((t) => t.group == group).toList();

  String label(AppLocalizations l) => switch (this) {
    strength => l.analysisToolStrength,
    plateau => l.analysisToolPlateau,
    goal => l.analysisToolGoal,
    muscleFatigue => l.analysisToolFatigue,
    intensity => l.analysisToolIntensity,
    balance => l.analysisToolBalance,
    patterns => l.analysisToolPatterns,
    programs => l.analysisToolPrograms,
  };
}

String groupLabel(AppLocalizations l, ToolGroup g) => switch (g) {
  ToolGroup.strength => l.analysisGroupStrength,
  ToolGroup.recovery => l.analysisGroupRecovery,
  ToolGroup.balance => l.analysisGroupBalance,
  ToolGroup.habit => l.analysisGroupHabit,
};

/// 근육 코드 → 이름. 모르는 코드는 그대로.
String muscleName(AppLocalizations l, String code) {
  final m = Muscle.values.asNameMap()[code];
  return m == null ? code : muscleLabel(l, m);
}

/// 1=월 ~ 7=일.
String weekdayShort(AppLocalizations l, int d) => switch (d) {
  1 => l.analysisWeekdayMon,
  2 => l.analysisWeekdayTue,
  3 => l.analysisWeekdayWed,
  4 => l.analysisWeekdayThu,
  5 => l.analysisWeekdayFri,
  6 => l.analysisWeekdaySat,
  7 => l.analysisWeekdaySun,
  _ => '',
};

String ratioName(AppLocalizations l, String key) => switch (key) {
  'PUSH_PULL' => l.analysisRatioPushPull,
  'CHEST_BACK' => l.analysisRatioChestBack,
  'QUADS_HAMSTRINGS' => l.analysisRatioQuadsHams,
  'FRONT_REAR_DELT' => l.analysisRatioDelts,
  'SQUAT_DEADLIFT' => l.analysisRatioSquatDead,
  'BENCH_SQUAT' => l.analysisRatioBenchSquat,
  _ => key,
};

String causeText(AppLocalizations l, PlateauCause c) => switch (c) {
  PlateauCause.setsDown => l.analysisCauseSetsDown,
  PlateauCause.rpeUp => l.analysisCauseRpeUp,
  PlateauCause.frequencyDown => l.analysisCauseFrequencyDown,
  PlateauCause.noClearCause => l.analysisCauseNone,
  PlateauCause.unknown => '',
};

String plateauStatusText(AppLocalizations l, PlateauExercise e) => switch (e.status) {
  PlateauStatus.rising => l.analysisStatusRising,
  PlateauStatus.stalled => e.stalledWeeks > 0 ? l.analysisStatusStalledWeeks(e.stalledWeeks) : l.analysisStatusStalled,
  PlateauStatus.falling => l.analysisStatusFalling,
  PlateauStatus.unknown => '–',
};

String levelText(AppLocalizations l, String level) => switch (level) {
  'LOW' => l.analysisLevelLow,
  'MODERATE' => l.analysisLevelModerate,
  'HIGH' => l.analysisLevelHigh,
  _ => '',
};

String restBucketText(AppLocalizations l, String b) => switch (b) {
  '0' => l.analysisRest0,
  '1' => l.analysisRest1,
  '2PLUS' => l.analysisRest2Plus,
  _ => b,
};

String readinessBucketText(AppLocalizations l, String b) => switch (b) {
  'LOW' => l.analysisReadyLow,
  'MID' => l.analysisReadyMid,
  'HIGH' => l.analysisReadyHigh,
  _ => b,
};

/// yyyy-MM-dd → "M월 d일"(로케일별). 파싱 못 하면 원문.
String dateMd(BuildContext context, String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return iso ?? '';
  return AppLocalizations.of(context).analysisDateMd(d.month, d.day);
}
