// 프로그램 편집기의 목록형 문구(맵·요약). 문구 자체는 ARB(ed* 키)에 있다.
import '../../core/api/dto.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart' show weekdayLabel;
import 'program_definition.dart';

String editorWeekdayName(AppLocalizations l, String? w) => w == null ? l.edWeekdayNone : weekdayLabel(l, w);

Map<String, String> loadTypeNames(AppLocalizations l) => {
  'PERCENT_TM': l.edLoadPercentTm,
  'WORKING': l.edLoadWorking,
  'FIXED': l.edLoadFixed,
  'BODYWEIGHT': l.edLoadBodyweight,
  'RPE': l.edLoadRpe,
  'NONE': l.edLoadNone,
};

Map<String, String> ruleTypeNames(AppLocalizations l) => {
  'NONE': l.edRuleNone,
  'LINEAR': l.edRuleLinear,
  'DOUBLE': l.edRuleDouble,
  'STAGES': l.edRuleStages,
  'AMRAP_TABLE': l.edRuleAmrapTable,
  'CYCLE': l.edRuleCycle,
  'CUSTOM': l.edRuleCustom,
};

Map<String, String> targetNames(AppLocalizations l) => {'WORKING': l.edTargetWorking, 'TM': l.edTargetTm};

Map<String, String> applyAtNames(AppLocalizations l) => {
  'SESSION': l.edApplySession,
  'WEEK_END': l.edApplyWeekEnd,
  'CYCLE_END': l.edApplyCycleEnd,
};

Map<String, String> applyAtTableNames(AppLocalizations l) => {'WEEK_END': l.edApplyWeekEnd, 'SESSION': l.edApplySession};

Map<String, String> successWhenNames(AppLocalizations l) => {
  'ALL_SETS': l.edSuccessAllSets,
  'RANGE_TOP': l.edSuccessRangeTop,
  'AMRAP_REPS': l.edSuccessAmrapReps,
};

Map<String, String> successMethodNames(AppLocalizations l, WeightUnit u) => {
  'ADD_KG': l.edSuccessAddKg(Units.unitName(u)),
  'ADD_PERCENT': l.edSuccessAddPercent,
  'E1RM': l.edSuccessE1rm,
};

Map<String, String> failureWhenNames(AppLocalizations l) => {
  'ANY_SET': l.edFailureAnySet,
  'AMRAP_BELOW': l.edFailureAmrapBelow,
};

Map<String, String> failureMethodNames(AppLocalizations l, WeightUnit u) => {
  'MULTIPLY': l.edFailureMultiply,
  'SUBTRACT_KG': l.edFailureSubtractKg(Units.unitName(u)),
  'NONE': l.edFailureNone,
};

String ruleSummary(AppLocalizations l, Json rule, WeightUnit unit) {
  final t = rule['type'];
  final names = ruleTypeNames(l);
  String n(Object? v) => v is num ? Units.formatProgram(v.toDouble(), unit, withUnit: false) : '?';
  return switch (t) {
    'LINEAR' || 'DOUBLE' || 'CYCLE' => l.edRuleSummaryIncrement(names[t]!, n(rule['incrementKg']), Units.unitName(unit)),
    'STAGES' => l.edRuleSummaryStages(names[t]!, (rule['stages'] as List?)?.length ?? 0),
    'AMRAP_TABLE' => l.edRuleSummaryTable(names[t]!, (rule['table'] as List?)?.length ?? 0),
    'CUSTOM' => names['CUSTOM']!,
    _ => names['NONE']!,
  };
}
