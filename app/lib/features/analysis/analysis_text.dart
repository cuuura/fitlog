// 서버가 내린 기계 코드(reason·status·cause·ratio key)를 한국어(ARB) 문장으로 바꾸는 곳.
// 모르는 코드는 빈 문자열/원문으로 두어 화면이 죽지 않게 한다.
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/api/dto.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';

/// 상세 화면 8종. [slug] 는 /analysis/:tool 경로 조각.
enum AnalysisTool {
  strength('strength', TileGroup.strength),
  plateau('plateau', TileGroup.strength),
  goal('goal', TileGroup.strength),
  muscleFatigue('muscle-fatigue', TileGroup.recovery),
  intensity('intensity', TileGroup.recovery),
  balance('balance', TileGroup.balance),
  patterns('patterns', TileGroup.habit),
  programs('programs', TileGroup.habit);

  const AnalysisTool(this.slug, this.group);
  final String slug;
  final TileGroup group;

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

/// 칸이 열어 줄 상세. BODY 는 근력 추이 상세로 보낸다.
AnalysisTool? toolOfTile(TileKey k) => switch (k) {
  TileKey.strengthTrend || TileKey.body => AnalysisTool.strength,
  TileKey.plateau => AnalysisTool.plateau,
  TileKey.goalForecast => AnalysisTool.goal,
  TileKey.muscleFatigue => AnalysisTool.muscleFatigue,
  TileKey.intensity => AnalysisTool.intensity,
  TileKey.balance => AnalysisTool.balance,
  TileKey.successPatterns => AnalysisTool.patterns,
  TileKey.programReview => AnalysisTool.programs,
  TileKey.unknown => null,
};

String groupLabel(AppLocalizations l, TileGroup g) => switch (g) {
  TileGroup.strength => l.analysisGroupStrength,
  TileGroup.recovery => l.analysisGroupRecovery,
  TileGroup.balance => l.analysisGroupBalance,
  TileGroup.habit => l.analysisGroupHabit,
  TileGroup.unknown => '',
};

String tileTitle(AppLocalizations l, TileKey k) => switch (k) {
  TileKey.strengthTrend => l.analysisToolStrength,
  TileKey.plateau => l.analysisToolPlateau,
  TileKey.goalForecast => l.analysisToolGoal,
  TileKey.muscleFatigue => l.analysisToolFatigue,
  TileKey.intensity => l.analysisToolIntensity,
  TileKey.balance => l.analysisToolBalance,
  TileKey.body => l.analysisToolBody,
  TileKey.successPatterns => l.analysisToolPatterns,
  TileKey.programReview => l.analysisToolPrograms,
  TileKey.unknown => '',
};

/// 근육 코드 → 이름. 모르는 코드는 그대로.
String muscleName(AppLocalizations l, String code) {
  final m = Muscle.values.asNameMap()[code];
  return m == null ? code : muscleLabel(l, m);
}

/// 대시보드 칸 한 줄 판단(reason 코드 → 문장).
String tileReasonText(AppLocalizations l, AnalysisTile t, {String Function(double kg)? kg}) {
  String n(double? v) => v == null ? '' : '${v.round()}';
  switch (t.reason) {
    case 'STRENGTH_UP':
      return l.analysisReasonStrengthUp(t.delta == null ? '' : _signedKg(t.delta!, kg));
    case 'STRENGTH_FLAT':
      return l.analysisReasonStrengthFlat;
    case 'STRENGTH_DOWN':
      return l.analysisReasonStrengthDown(t.delta == null ? '' : _signedKg(t.delta!, kg));
    case 'PLATEAU_FOUND':
      return l.analysisReasonPlateauFound(t.count ?? 0);
    case 'PLATEAU_NONE':
      return l.analysisReasonPlateauNone;
    case 'GOALS_ON_TRACK':
      return l.analysisReasonGoalsOnTrack;
    case 'GOAL_NO_TREND':
      return l.analysisReasonGoalNoTrend;
    case 'ALL_REACHED':
      return l.analysisReasonAllReached;
    case 'NO_GOALS':
      return l.analysisReasonNoGoals;
    case 'UPCOMING_CONFLICT':
      return l.analysisReasonUpcomingConflict(t.count ?? 0);
    case 'HIGH_FATIGUE':
      return l.analysisReasonHighFatigue;
    case 'HEAVY_HIGH':
      return l.analysisReasonHeavyHigh;
    case 'HEAVY_RISING':
      return l.analysisReasonHeavyRising;
    case 'HEAVY_FALLING':
      return l.analysisReasonHeavyFalling;
    case 'STABLE':
      return l.analysisReasonStable;
    case 'OUT_OF_RANGE':
      return l.analysisReasonOutOfRange(t.count ?? 0);
    case 'BALANCED':
      return l.analysisReasonBalanced;
    case 'WEIGHT_DOWN':
      return l.analysisReasonWeightDown(t.delta == null ? '' : _signedKg(t.delta!, kg));
    case 'WEIGHT_UP':
      return l.analysisReasonWeightUp(t.delta == null ? '' : _signedKg(t.delta!, kg));
    case 'WEIGHT_FLAT':
      return l.analysisReasonWeightFlat;
    case 'WEAKEST_CELL':
      final w = t.items.where((i) => i.key == 'WEAKEST_CELL').firstOrNull;
      if (w == null) return l.analysisReasonPatternsOk;
      final day = w.secondary == null ? '' : weekdayShort(l, w.secondary!.round());
      return l.analysisReasonWeakestCell(day, w.nameKo ?? '', n(w.value == null ? null : w.value! * 100));
    case 'LOW_ATTENDANCE':
      return l.analysisReasonLowAttendance;
    case 'NONE':
      return l.analysisReasonProgramNone;
    case 'NO_DATA':
      return l.analysisReasonNoData;
    case 'OK':
      return switch (t.key) {
        TileKey.successPatterns => l.analysisReasonPatternsOk,
        TileKey.programReview => l.analysisReasonProgramOk,
        _ => l.analysisReasonFatigueOk,
      };
  }
  return '';
}

String _signedKg(double v, String Function(double)? kg) {
  final s = kg != null ? kg(v.abs()) : v.abs().toStringAsFixed(1);
  return '${v >= 0 ? '+' : '−'}$s';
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

/// 대시보드 칸의 짧은 비율 이름(막대 라벨).
String ratioShortName(AppLocalizations l, String key) => switch (key) {
  'PUSH_PULL' => l.analysisRatioShortPushPull,
  'CHEST_BACK' => l.analysisRatioShortChestBack,
  'QUADS_HAMSTRINGS' => l.analysisRatioShortQuadsHams,
  'FRONT_REAR_DELT' => l.analysisRatioShortDelts,
  'SQUAT_DEADLIFT' => l.analysisRatioShortSquatDead,
  'BENCH_SQUAT' => l.analysisRatioShortBenchSquat,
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
