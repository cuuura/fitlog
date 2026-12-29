// 분석 첫 화면의 모든 문장: 서버 코드와 숫자를 ARB 문구로 조합한다. 화면 없이 시험할 수 있게 순수 함수만 둔다.
// 모르는 코드·빠진 숫자는 중립 문구나 빈 문자열로(코드 원문을 보여 주지 않는다).
import '../../../core/api/analysis_web_dto.dart';
import '../../../core/api/dto.dart';
import '../../../core/units.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../exercise_picker/exercise_labels.dart';
import '../analysis_widgets.dart' show fmtKg, fmtNum, fmtPct, fmtSigned;
import 'josa.dart';

/// 종목의 표시 단위. null 은 기본 단위(합계·체중).
typedef UnitOf = WeightUnit Function(String? exerciseId);

/// kg → 정수 표시(1RM·합계).
String kgInt(double kg, WeightUnit u) => fmtNum(Units.toDisplay(kg, u), digits: 0);

/// 근육 코드 → 이름. 모르는 코드는 빈 문자열.
String ovMuscle(AppLocalizations l, String code) {
  final m = Muscle.values.asNameMap()[code];
  return m == null ? '' : muscleLabel(l, m);
}

/// "yyyy-MM-dd" → "M월 d일". 못 읽으면 빈 문자열.
String ovDate(AppLocalizations l, String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null ? '' : l.analysisDateMd(d.month, d.day);
}

String programLine(AppLocalizations l, OverviewProgram? p) {
  if (p == null) return l.ovNoProgram;
  if (p.weekNo <= 0) return l.ovProgramNotStarted(p.name);
  final total = p.totalWeeks;
  return total == null ? l.ovProgramWeekOpen(p.name, p.weekNo) : l.ovProgramWeek(p.name, total, p.weekNo);
}

// ---------- 판단 ----------

String headlineText(AppLocalizations l, Decision d) => switch (d.headline) {
  DecisionHeadline.noRecord => l.ovHeadNoRecord,
  DecisionHeadline.noProgram => l.ovHeadNoProgram,
  DecisionHeadline.finishing => d.changes > 0 ? l.ovHeadFinishing(d.changes) : l.ovHeadFinishingKeep,
  DecisionHeadline.finishingKeep => l.ovHeadFinishingKeep,
  DecisionHeadline.justStarted => d.changes > 0 ? l.ovHeadJustStartedChanges(d.changes) : l.ovHeadJustStarted,
  DecisionHeadline.adjust => d.changes > 0 ? l.ovHeadAdjust(d.changes) : l.ovHeadUnknown,
  DecisionHeadline.keepGoing => l.ovHeadKeepGoing,
  DecisionHeadline.unknown => l.ovHeadUnknown,
};

/// 제목 아래 설명(근거 숫자 몇 개와, 더 해야 판단되는 횟수).
String decisionSummary(AppLocalizations l, Decision d) {
  if (d.headline == DecisionHeadline.noRecord) return l.ovSumNoRecord;
  final s = d.stats;
  return [
    if (d.headline == DecisionHeadline.noProgram) l.ovSumNoProgram,
    if (s.tracked > 0) l.ovSumImproving(s.tracked, s.improving),
    if (s.setSuccessRate != null) l.ovSumSuccess(fmtPct(s.setSuccessRate!)),
    if (s.attendanceRate != null) l.ovSumAttendance(fmtPct(s.attendanceRate!)),
    if (d.sessionsToJudge > 0) l.ovSumToJudge(d.sessionsToJudge),
  ].join(' ');
}

String decisionKeyText(AppLocalizations l, DecisionKey k) => switch (k) {
  DecisionKey.volume => l.ovKeyVolume,
  DecisionKey.intensity => l.ovKeyIntensity,
  DecisionKey.days => l.ovKeyDays,
  DecisionKey.exercise => l.ovKeyExercise,
  DecisionKey.deload => l.ovKeyDeload,
  DecisionKey.unknown => l.ovKeyOther,
};

String _muscles(AppLocalizations l, List<String> codes) =>
    codes.map((c) => ovMuscle(l, c)).where((s) => s.isNotEmpty).join('·');

/// 무엇을 할지 한눈에 읽히는 짧은 말.
String actionText(AppLocalizations l, DecisionItem i) {
  final muscles = _muscles(l, i.muscles);
  final name = i.nameKo ?? '';
  final days = i.days;
  switch (i.action) {
    case DecisionAction.keep:
      if (i.key == DecisionKey.days && days != null) {
        return i.reason == DecisionReason.noProgram ? l.ovActDaysNow(days) : l.ovActDaysKeep(days);
      }
      if (i.key == DecisionKey.deload) {
        if (i.reason == DecisionReason.plannedWeek && i.week != null) return l.ovActPlannedWeek(i.week!);
        return l.ovActNotNeeded;
      }
      return l.ovActKeep;
    case DecisionAction.wait:
      return l.ovActWait;
    case DecisionAction.add:
      return muscles.isEmpty || i.sets == null ? l.ovActAddPlain : l.ovActAdd(muscles, i.sets!);
    case DecisionAction.reduce:
      if (i.key == DecisionKey.days) return days == null ? l.ovActDaysReducePlain : l.ovActDaysReduce(days);
      return muscles.isEmpty ? l.ovActReduceVolumePlain : l.ovActReduceVolume(muscles);
    case DecisionAction.lower:
      return name.isEmpty ? l.ovActLower : l.ovActLowerLift(name);
    case DecisionAction.changeReps:
      return name.isEmpty ? l.ovActChangeRepsPlain : l.ovActChangeReps(name);
    case DecisionAction.replace:
      return name.isEmpty ? l.ovActReplacePlain : l.ovActReplace(name);
    case DecisionAction.deload:
      return l.ovActDeload;
    case DecisionAction.unknown:
      return l.ovActCheck;
  }
}

/// 왜 그렇게 말하는지 한 문장. [basis] 가 계획이면 "계획을 다 해도".
String reasonText(AppLocalizations l, DecisionItem i, {MusclesBasis basis = MusclesBasis.unknown}) {
  final name = i.nameKo ?? '';
  final rate = i.value == null ? null : fmtPct(i.value!);
  final muscle = i.muscles.isEmpty ? '' : ovMuscle(l, i.muscles.first);
  final value = i.value == null ? null : fmtNum(i.value!);
  switch (i.reason) {
    case DecisionReason.needWeeks:
      return switch (i.key) {
        DecisionKey.deload => l.ovWhyDeloadWait,
        DecisionKey.days => l.ovWhyDaysWait,
        _ => l.ovWhyVolumeWait,
      };
    case DecisionReason.belowTarget:
      if (muscle.isEmpty || value == null || i.target == null) return l.ovWhyBelowPlain;
      final first = basis == MusclesBasis.plan
          ? l.ovWhyBelowPlan(muscle, value, fmtNum(i.target!))
          : l.ovWhyBelowRecent(muscle, value, fmtNum(i.target!));
      final rest = _muscles(l, i.muscles.skip(1).toList());
      return rest.isEmpty ? first : '$first. ${l.ovWhyAlsoShort(rest)}';
    case DecisionReason.aboveRange:
      return muscle.isEmpty || value == null ? l.ovWhyAbovePlain : l.ovWhyAbove(muscle, value);
    case DecisionReason.inRange:
      return l.ovWhyInRange;
    case DecisionReason.holdForRecovery:
      final m = _muscles(l, i.muscles);
      return m.isEmpty ? l.ovWhyHoldPlain : l.ovWhyHold(m);
    case DecisionReason.needSets:
      return i.count == null ? l.ovWhyNeedSetsPlain : l.ovWhyNeedSets(i.count!);
    case DecisionReason.successLow:
      if (rate == null) return l.ovWhyLowPlain;
      return name.isEmpty ? l.ovWhySuccessLow(rate) : l.ovWhyLiftLow(name, rate);
    case DecisionReason.liftSuccessLow:
      return rate == null || name.isEmpty ? l.ovWhyLowPlain : l.ovWhyLiftLow(name, rate);
    case DecisionReason.stalled:
      return name.isEmpty || i.weeks == null ? l.ovWhyStalledPlain : l.ovWhyStalled(name, josaSubject(name), i.weeks!);
    case DecisionReason.successHigh:
      if (rate == null) return l.ovWhySuccessFine;
      return i.value! >= 0.9995 ? l.ovWhyAllDone : l.ovWhySuccessHigh(rate);
    case DecisionReason.successOk:
      return rate == null ? l.ovWhySuccessFine : l.ovWhySuccessOk(rate);
    case DecisionReason.needSessions:
      return l.ovWhyNeedSessions;
    case DecisionReason.noneStuck:
      return l.ovWhyNoneStuck;
    case DecisionReason.noProgram:
      return l.ovWhyDaysRecent;
    case DecisionReason.attendance:
      return i.count == null || i.target == null
          ? l.ovWhyAttendancePlain
          : l.ovWhyAttendanceCount(i.target!.round(), i.count!);
    case DecisionReason.attendanceLow:
      return rate == null ? l.ovWhyAttendanceLowPlain : l.ovWhyAttendanceLow(rate);
    case DecisionReason.attendanceOk:
      return rate == null ? l.ovWhyAttendanceOkPlain : l.ovWhyAttendanceOk(rate);
    case DecisionReason.fatigueSignals:
      return l.ovWhyFatigue;
    case DecisionReason.weeksWithoutLight:
      return i.count == null ? l.ovWhyNoLightPlain : l.ovWhyNoLight(i.count!);
    case DecisionReason.plannedWeek:
      return l.ovWhyPlanned;
    case DecisionReason.notNeeded:
      return l.ovWhyNotNeeded;
    case DecisionReason.unknown:
      return '';
  }
}

// ---------- 3대 근력 ----------

String liftName(AppLocalizations l, StrengthLift x) => x.nameKo.isNotEmpty
    ? x.nameKo
    : switch (x.key) {
        'SQUAT' => l.ovLiftSquat,
        'BENCH' => l.ovLiftBench,
        'DEADLIFT' => l.ovLiftDeadlift,
        _ => '',
      };

/// 값이 없을 때 무엇을 하면 채워지는지.
String liftEmptyText(AppLocalizations l, String key) => switch (key) {
  'SQUAT' => l.ovLiftEmptySquat,
  'BENCH' => l.ovLiftEmptyBench,
  'DEADLIFT' => l.ovLiftEmptyDeadlift,
  _ => l.ovLiftEmptyOther,
};

/// 그 값이 어디서 왔는지. 좁은 칸에서는 조각마다 줄을 바꿀 수 있게 나눠 준다.
List<String> basisParts(AppLocalizations l, StrengthLift x, UnitOf unitOf) {
  final b = x.basis;
  if (b == null) return const [];
  final kg = b.weightKg;
  // 근거 무게는 근거 종목의 단위로.
  final w = kg == null ? '' : fmtKg(kg, unitOf(b.exerciseId ?? x.exerciseId));
  final reps = b.reps;
  final name = b.nameKo ?? '';
  final set = kg != null && reps != null;
  switch (x.source) {
    case StrengthSource.inferred:
      return set && name.isNotEmpty ? [l.ovBasisInferredName(name), l.ovBasisInferredSet(w, reps)] : const [];
    case StrengthSource.estimated:
      return set ? [l.ovBasisEstimated(w, reps)] : const [];
    case StrengthSource.calculated:
      return set ? [l.ovBasisCalculated(w, reps)] : const [];
    case StrengthSource.measured:
      final d = ovDate(l, b.date);
      return d.isEmpty ? const [] : [l.ovBasisMeasured(d)];
    case StrengthSource.plan:
      return set && name.isNotEmpty ? [l.ovBasisPlanName(name), l.ovBasisPlanSet(w, reps)] : const [];
    case StrengthSource.none:
    case StrengthSource.unknown:
      return const [];
  }
}

/// [basisParts] 를 한 줄로.
String basisText(AppLocalizations l, StrengthLift x, UnitOf unitOf) => basisParts(l, x, unitOf).join(' ');

/// 값 앞의 "약".
String estimateText(AppLocalizations l, String value, bool estimated) => estimated ? l.ovAbout(value) : value;

/// 예상 시점 이름: 계획 끝 또는 4주 뒤.
String forecastLabel(AppLocalizations l, ForecastKind k) =>
    k == ForecastKind.trend ? l.ovChartWeeksLater : l.ovChartPlanEnd;

// ---------- 종목별 진척 ----------

/// "115 × 10", "보조 20 × 8", "12회", "45초". 값이 없으면 "없음".
String bestSetText(AppLocalizations l, ExerciseProgressRow e, BestSet? s, WeightUnit u) {
  if (s == null) return l.ovNone;
  if (e.meaning == ExerciseMeaning.duration && s.durationSec != null) return l.ovSeconds(s.durationSec!);
  final kg = s.weightKg;
  final reps = s.reps;
  if (kg == null || e.meaning == ExerciseMeaning.bodyweight) return reps == null ? l.ovNone : l.ovRepsOnly(reps);
  final set = reps == null ? fmtKg(kg, u, withUnit: false) : '${fmtKg(kg, u, withUnit: false)} × $reps';
  return e.meaning == ExerciseMeaning.assisted ? l.ovAssisted(set) : set;
}

enum ChipKind { good, caution, bad, neutral }

/// 변화 칩의 문구와 뜻. 색만으로 뜻을 전하지 않게 문구에 방향이 들어 있다.
(String, ChipKind) changeChip(AppLocalizations l, ExerciseProgressRow e, WeightUnit u) {
  switch (e.status) {
    case ProgressStatus.first:
      return (l.ovChipFirst, ChipKind.neutral);
    case ProgressStatus.stalled:
      final w = e.stalledWeeks;
      return (w == null || w < 1 ? l.ovChipStalled : l.ovChipStalledWeeks(w), ChipKind.caution);
    case ProgressStatus.down:
      // 4번 미만은 경고가 아니라 차이만 보여 준다.
      if (e.sessions >= 4) return (l.ovChipDown, ChipKind.bad);
      return (_delta(l, e, u) ?? l.ovChipDown, ChipKind.neutral);
    case ProgressStatus.up:
      return (_delta(l, e, u) ?? l.ovChipUp, ChipKind.good);
    case ProgressStatus.same:
    case ProgressStatus.unknown:
      return (_delta(l, e, u) ?? l.ovChipSame, ChipKind.neutral);
  }
}

/// 무게 차이 → 횟수 차이 → 시간 차이 순. 차이가 없으면 null.
String? _delta(AppLocalizations l, ExerciseProgressRow e, WeightUnit u) {
  final kg = e.deltaKg;
  final reps = e.deltaReps;
  // 무게 방향이 판정과 반대면(무게를 낮추고 횟수를 늘려 '느는 중') 판정과 같은 쪽인 횟수를 보여 준다.
  final dir = e.status == ProgressStatus.up ? 1 : (e.status == ProgressStatus.down ? -1 : 0);
  final kgDir = (kg ?? 0).sign * (e.meaning == ExerciseMeaning.assisted ? -1 : 1);
  final repsTellIt = dir != 0 && kgDir == -dir && (reps ?? 0).sign == dir;
  if (kg != null && kg.abs() >= 0.005 && !repsTellIt) {
    final abs = fmtKg(kg.abs(), u);
    if (e.meaning == ExerciseMeaning.assisted) return kg < 0 ? l.ovChipAssistLess(abs) : l.ovChipAssistMore(abs);
    return '${kg > 0 ? '+' : '−'}$abs';
  }
  if (reps != null && reps != 0) return reps > 0 ? l.ovChipRepsUp(reps) : l.ovChipRepsDown(-reps);
  final sec = e.deltaSec;
  if (sec != null && sec != 0) return sec > 0 ? l.ovChipSecUp(sec) : l.ovChipSecDown(-sec);
  return null;
}

bool exerciseWarns(ExerciseProgressRow e) =>
    e.status == ProgressStatus.stalled || (e.status == ProgressStatus.down && e.sessions >= 4);

/// 접었을 때 보일 줄: 경고 최대 4개와 느는 종목 최대 2개를 먼저, 모자라면 서버 순서의 나머지로 [limit] 까지.
List<ExerciseProgressRow> collapsedExercises(List<ExerciseProgressRow> rows, {int limit = 6}) {
  final first = [...rows.where(exerciseWarns).take(4), ...rows.where((e) => e.status == ProgressStatus.up).take(2)];
  return [...first, ...rows.where((e) => !first.contains(e))].take(limit).toList();
}

/// 카드 끝 한 줄(굵은 앞말, 뒷말).
(String, String)? exerciseSay(AppLocalizations l, List<ExerciseProgressRow> rows) {
  if (rows.isEmpty) return null;
  final warn = rows.where(exerciseWarns).firstOrNull;
  if (warn != null) return (l.ovExSayWarnLead, l.ovExSayWarn(warn.nameKo, josaTopic(warn.nameKo)));
  final same = rows
      .where((e) => e.status == ProgressStatus.same && e.meaning == ExerciseMeaning.normal && e.last?.reps != null)
      .firstOrNull;
  if (same != null) {
    return (l.ovExSayNextLead, l.ovExSayNext(same.nameKo, josaTopic(same.nameKo)));
  }
  if (rows.every((e) => e.status == ProgressStatus.first)) return (l.ovExSayFirstLead, l.ovExSayFirst);
  final up = rows.where((e) => e.status == ProgressStatus.up).length;
  if (up > 0) return (l.ovExSayUpLead(up), l.ovExSayUp);
  return null;
}

// ---------- 몸의 변화 ----------

(String, String)? bodySay(AppLocalizations l, OverviewBody b, WeightUnit u) {
  String abs(double kg) => '${fmtNum(Units.toDisplay(kg.abs(), u))} ${Units.unitName(u)}';
  final from = b.compositionFrom, to = b.compositionTo;
  switch (b.status) {
    case BodyStatus.noData:
      return (l.ovBodySayNoDataLead, l.ovBodySayNoData);
    case BodyStatus.single:
      return (l.ovBodySaySingleLead, l.ovBodySaySingle);
    case BodyStatus.fastLoss:
      final p = b.pctPerWeek;
      return (l.ovBodySayFastLead, p == null ? l.ovBodySayFast : l.ovBodySayFastRate('${fmtNum(p.abs())}%'));
    case BodyStatus.losingMostlyFat:
      if (from == null || to == null) return null;
      return (l.ovBodySayLoseFatLead(abs(from.weightKg - to.weightKg), abs(from.fatKg - to.fatKg)), l.ovBodySayLoseFat);
    case BodyStatus.losingLean:
      return (l.ovBodySayLoseLeanLead, l.ovBodySayLoseLean);
    case BodyStatus.gainingMostlyLean:
      if (from == null || to == null) return null;
      return (
        l.ovBodySayGainLeanLead(abs(to.weightKg - from.weightKg), abs(to.leanKg - from.leanKg)),
        l.ovBodySayGainLean,
      );
    case BodyStatus.gainingFat:
      return (l.ovBodySayGainFatLead, l.ovBodySayGainFat);
    case BodyStatus.weightDown:
      if (b.deltaKg == null) return null;
      return (l.ovBodySayDownLead(abs(b.deltaKg!)), l.ovBodySayComposition);
    case BodyStatus.weightUp:
      if (b.deltaKg == null) return null;
      return (l.ovBodySayUpLead(abs(b.deltaKg!)), l.ovBodySayComposition);
    case BodyStatus.stable:
      return (l.ovBodySayStableLead, l.ovBodySayStable);
    case BodyStatus.notShared:
    case BodyStatus.unknown:
      return null;
  }
}

/// 체중·지방 차이 "+1.9 kg".
String signedMass(double kg, WeightUnit u) => '${fmtSigned(Units.toDisplay(kg, u))} ${Units.unitName(u)}';

// ---------- 부위별 세트 ----------

/// 판단에 쓰는 부위(계약 1-8). 등은 광배근과 합쳐 센 값.
const judgedMuscles = ['CHEST', 'BACK', 'SHOULDERS', 'QUADS', 'HAMSTRINGS', 'BICEPS', 'TRICEPS'];

/// 화면에 그릴 부위 줄. 등은 광배근과 합쳐 센 값이 있으면 한 줄로(판단·문장과 같은 숫자가 보이게).
List<MuscleSets> displayMuscles(List<MuscleSets> rows) {
  final back = rows.where((m) => m.muscle == 'BACK').firstOrNull;
  if (back == null || (back.groupDone == null && back.groupPlanned == null)) return rows;
  return [
    for (final m in rows)
      if (m.muscle == 'BACK')
        MuscleSets(muscle: m.muscle, done: m.groupDone ?? 0, planned: m.groupPlanned ?? 0, target: m.target)
      else if (m.muscle != 'LATS')
        m,
  ];
}

/// 이번 주 계획까지 해도 목표에 못 미치는 판단 부위(부족분 큰 순).
List<(String, double, double)> shortMuscles(List<MuscleSets> rows) {
  final total = {for (final m in rows) m.muscle: m.done + m.planned};
  final out = <(String, double, double)>[];
  for (final code in judgedMuscles) {
    final m = rows.where((r) => r.muscle == code).firstOrNull;
    if (m == null || m.target <= 0) continue;
    var sum = total[code]!;
    // 등은 서버가 광배근과 한 부위로 센 값을 준다. 없으면 둘 중 큰 값.
    if (code == 'BACK') {
      if (m.groupDone != null || m.groupPlanned != null) {
        sum = (m.groupDone ?? 0) + (m.groupPlanned ?? 0);
      } else if ((total['LATS'] ?? 0) > sum) {
        sum = total['LATS']!;
      }
    }
    if (sum < m.target) out.add((code, sum, m.target));
  }
  out.sort((a, b) => (b.$3 - b.$2).compareTo(a.$3 - a.$2));
  return out;
}

(String, String) muscleSay(AppLocalizations l, List<MuscleSets> rows) {
  if (rows.every((m) => m.done + m.planned <= 0)) return (l.ovMuscleEmptyLead, l.ovMuscleEmpty);
  final short = shortMuscles(rows);
  if (short.isEmpty) return (l.ovMuscleOkLead, l.ovMuscleOk);
  final list = [for (final s in short.take(3)) '${ovMuscle(l, s.$1)} ${fmtNum(s.$2)}/${fmtNum(s.$3)}'].join(', ');
  // 판단 카드의 운동량 기준(목표의 70%)을 모두 넘으면 '모자람'이 아니라 '조금 모자람'으로 말한다.
  if (short.every((s) => s.$2 >= s.$3 * 0.7 - 1e-9)) return (l.ovMuscleNearLead, l.ovMuscleNear(list));
  final planned = rows.any((m) => m.planned > 0);
  return (planned ? l.ovMuscleShortLead : l.ovMuscleShortNowLead, l.ovMuscleShort(list));
}

// ---------- 프로그램 흐름 ----------

(String, String) flowSay(AppLocalizations l, OverviewFlow f, {required bool hasProgram}) {
  if (f.weeks.every((w) => w.done + w.planned == 0)) return (l.ovFlowEmptyLead, l.ovFlowEmpty);
  final lead = f.currentPlanned > 0
      ? (f.currentDone > 0 ? l.ovFlowNowLead(f.currentDone, f.currentPlanned) : l.ovFlowNowPlanned(f.currentPlanned))
      : (f.currentDone > 0 ? l.ovFlowNowDone(f.currentDone) : l.ovFlowNowNone);
  if (f.nextLightWeekNo != null) return (lead, l.ovFlowNextLight(f.nextLightWeekNo!));
  if (f.weeksSinceLight >= 6) return (lead, l.ovFlowLongNoLight(f.weeksSinceLight));
  return (lead, hasProgram ? l.ovFlowSteady : l.ovFlowRecent);
}
