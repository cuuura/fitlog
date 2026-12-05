// B1 소유. 프로그램 화면 공통: 정의 읽기, 세트 요약, 오류 문구.
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/units.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';

/// 프로그램 category(서버 문자열) → 표시 이름. 모르는 값/null이면 null.
String? programCategoryLabel(AppLocalizations l, String? category) => switch (category) {
  'BODYBUILDING' => l.progTypeBodybuilding,
  'POWERBUILDING' => l.progTypePowerbuilding,
  'POWERLIFTING' => l.progTypePowerlifting,
  'GENERAL_STRENGTH' => l.progTypeGeneralStrength,
  'BODYWEIGHT' => l.progTypeBodyweight,
  _ => null,
};

/// 프로그램 level(서버 문자열) → 표시 이름. 모르는 값/null이면 null(숨김).
String? programLevelLabel(AppLocalizations l, String? level) => switch (level) {
  'BEGINNER' => l.progLevelBeginner,
  'INTERMEDIATE' => l.progLevelIntermediate,
  'ADVANCED' => l.progLevelAdvanced,
  _ => null,
};

List<Map<String, Object?>> programDays(Map<String, Object?> def) => [
  for (final d in (def['days'] as List? ?? const [])) (d as Map).cast<String, Object?>(),
];

/// 모든 날에 weekday가 있어야 FIXED_DATE를 쓸 수 있다.
bool programHasWeekdays(Map<String, Object?> def) {
  final days = programDays(def);
  return days.isNotEmpty && days.every((d) => d['weekday'] != null);
}

/// 요일 코드(월~일 순서). DateTime.weekday - 1 이 인덱스.
const programWeekdayCodes = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// 정의에 적힌 운동 요일(중복 없이 월~일 순). 하나도 없으면 빈 목록.
List<String> programWeekdays(Map<String, Object?> def) {
  final set = <String>{for (final d in programDays(def)) if (d['weekday'] is String) d['weekday'] as String};
  return [
    for (final c in programWeekdayCodes)
      if (set.contains(c)) c,
  ];
}

/// 날 키 → 정의에 적힌 요일(요일 없는 날은 빠진다).
Map<String, String> programDayWeekdays(Map<String, Object?> def) => {
  for (final d in programDays(def))
    if (d['key'] is String && d['weekday'] is String) d['key'] as String: d['weekday'] as String,
};

/// 날 요일을 [weekdays](날 키 → 요일)로 바꾼 정의 사본. 원본은 건드리지 않는다.
Map<String, Object?> definitionWithWeekdays(Map<String, Object?> def, Map<String, String> weekdays) => {
  ...def,
  'days': [
    for (final d in programDays(def))
      {
        ...d,
        if (weekdays[d['key']] != null) 'weekday': weekdays[d['key']],
      },
  ],
};

/// "회당 약 45~70분", min==max면 "회당 약 N분". 값이 없으면 null(숨김).
String? sessionMinutesText(AppLocalizations l, SessionMinutes? m) {
  if (m == null) return null;
  return m.min == m.max ? l.progSessionMinutesOne(m.min) : l.progSessionMinutesRange(m.min, m.max);
}

/// 계획 세트의 목표 문구: 횟수('8-12', 'AMRAP 5+'), 시간 세트('45초', DOUBLE '30~45초'), 총 반복('총 50~100회').
String plannedSetTarget(PlannedSet s, [AppLocalizations? l]) {
  final d = s.targetDurationSec;
  if (d != null) {
    final m = s.targetDurationMaxSec;
    if (l == null) return m != null && m > d ? '$d-${m}s' : '${d}s';
    return m != null && m > d ? l.setTimedTargetRange(d, m) : l.setTimedTarget(d);
  }
  final t = s.totalReps;
  if (t != null) {
    final text = t.max != null && t.max! > t.min ? '${t.min}~${t.max}' : '${t.min}';
    return l == null ? text : l.planTotalReps(text);
  }
  return '${s.targetReps}${s.targetRepsMax != null ? '-${s.targetRepsMax}' : ''}${s.isAmrap ? '+' : ''}';
}

/// 계획 세트 요약: 같은 횟수·무게 연속 세트는 묶어 "3×5 @ 100 kg". 워밍업은 뺀다.
String summarizePlannedSets(List<PlannedSet> sets, WeightUnit unit, [AppLocalizations? l]) {
  final parts = <String>[];
  String? lastKey;
  var count = 0;
  String? lastText;
  void flush() {
    if (lastText != null) parts.add('$count×$lastText');
  }

  for (final s in sets) {
    if (s.isWarmup) continue;
    final reps = plannedSetTarget(s, l);
    final w = s.targetWeightKg;
    final text = w == null ? reps : '$reps @ ${Units.format(w, unit)}';
    if (text == lastKey) {
      count++;
    } else {
      flush();
      lastKey = text;
      lastText = text;
      count = 1;
    }
  }
  flush();
  return parts.join(' + ');
}

/// 첫 운동 날짜. 서버와 같은 규칙: 첫째 날에 요일이 있으면 그 요일이 처음 오는 날(시작일 포함), 없으면 시작일(SHIFT·FIXED_DATE 같음).
/// 세트·무게는 계산하지 않는다.
DateTime firstWorkoutDate(Map<String, Object?> def, DateTime start, SkipPolicy policy) {
  final day = DateTime(start.year, start.month, start.day);
  // 밀기(SHIFT)도 첫 날에 요일이 있으면 그 요일에 맞춘다(서버 planRows 와 같은 규칙, 2026-12-05). policy 는 호환용
  final days = programDays(def);
  final wd = days.isEmpty ? null : programWeekdayCodes.indexOf('${days.first['weekday']}');
  if (wd == null || wd < 0) return day;
  final diff = (wd + 1 - day.weekday) % 7;
  return DateTime(day.year, day.month, day.day + diff);
}

/// 첫째 날의 이름과 그날 종목 lift 키(중복 없이, 정의 순서).
({String name, List<String> lifts})? programFirstDay(Map<String, Object?> def) {
  final days = programDays(def);
  if (days.isEmpty) return null;
  final first = days.first;
  final lifts = <String>[];
  for (final e in (first['exercises'] as List? ?? const [])) {
    final lift = (e as Map)['lift'];
    if (lift is String && !lifts.contains(lift)) lifts.add(lift);
  }
  return (name: '${first['name'] ?? first['key'] ?? ''}', lifts: lifts);
}

/// Epley 추정 1RM. 횟수가 1~12가 아니거나 무게가 0 이하면 null.
double? epleyOneRm(double weightKg, int reps) {
  if (weightKg <= 0 || reps < 1 || reps > 12) return null;
  return reps == 1 ? weightKg : weightKg * (1 + reps / 30);
}

/// lifts[key].exercise → {id} 이면 id, {name} 이면 null.
String? liftExerciseId(Map<String, Object?> def, String key) {
  final lift = ((def['lifts'] as Map?)?[key] as Map?)?.cast<String, Object?>();
  final ex = (lift?['exercise'] as Map?)?.cast<String, Object?>();
  return ex?['id'] as String?;
}

String? liftExerciseName(Map<String, Object?> def, String key) {
  final lift = ((def['lifts'] as Map?)?[key] as Map?)?.cast<String, Object?>();
  final ex = (lift?['exercise'] as Map?)?.cast<String, Object?>();
  return ex?['name'] as String?;
}

/// 세트 요약. 같은 횟수 반복이면 "5×5", 아니면 "8,6,4,4+". 웜업 세트는 뺀다.
String summarizeSets(List<Object?> sets) {
  final reps = <String>[];
  var allSame = true;
  int? first;
  var anyAmrap = false;
  for (final raw in sets) {
    final s = (raw as Map).cast<String, Object?>();
    if (s['warmup'] == true) continue;
    final count = (s['count'] as num?)?.toInt() ?? 1;
    final r = (s['reps'] as num).toInt();
    final amrap = s['amrap'] == true;
    anyAmrap |= amrap;
    first ??= r;
    if (r != first) allSame = false;
    for (var i = 0; i < count; i++) {
      reps.add(amrap ? '$r+' : '$r');
    }
  }
  if (reps.isEmpty) return '';
  if (allSame && !anyAmrap && reps.length > 1) return '${reps.length}×$first';
  return reps.join(',');
}

/// lift 하나의 종목 정보. 종목을 못 찾으면 정의의 name, 그것도 없으면 키를 보인다.
class LiftRef {
  const LiftRef(this.exercise, this.fallback);
  final Exercise? exercise;
  final String fallback;
  String? get exerciseId => exercise?.id;
  String name(BuildContext context) => exercise == null ? fallback : exerciseDisplayName(context, exercise!);
}

Future<Map<String, LiftRef>> loadLiftRefs(ExerciseRepository repo, Map<String, Object?> def) async {
  final out = <String, LiftRef>{};
  final lifts = (def['lifts'] as Map?)?.keys.cast<String>() ?? const <String>[];
  for (final key in lifts) {
    final id = liftExerciseId(def, key);
    final e = id == null ? null : await repo.byId(id);
    final slotLabel = (((def['lifts'] as Map?)?[key] as Map?)?['slot'] as Map?)?['label'] as String?;
    out[key] = LiftRef(e, liftExerciseName(def, key) ?? slotLabel ?? key);
  }
  return out;
}

String weekdayLabel(AppLocalizations l, String w) => switch (w) {
  'MON' => l.programWeekdayMon,
  'TUE' => l.programWeekdayTue,
  'WED' => l.programWeekdayWed,
  'THU' => l.programWeekdayThu,
  'FRI' => l.programWeekdayFri,
  'SAT' => l.programWeekdaySat,
  _ => l.programWeekdaySun,
};

String statusLabel(AppLocalizations l, InstanceStatus s) => switch (s) {
  InstanceStatus.ACTIVE => l.instanceStatusActive,
  InstanceStatus.PAUSED => l.instanceStatusPaused,
  InstanceStatus.FINISHED => l.instanceStatusFinished,
};

/// 네트워크 오류면 오프라인 문구, 아니면 서버 메시지.
String errorMessage(AppLocalizations l, Object e, {String? fallback}) {
  if (e is ApiException) return e.isNetwork ? l.programsOffline : (e.message.isEmpty ? (fallback ?? l.commonError) : e.message);
  return fallback ?? l.commonError;
}

/// 오류(오프라인 포함)와 다시 시도 버튼.
class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(errorMessage(l, error, fallback: l.programsLoadError), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: Text(l.commonRetry)),
          ],
        ),
      ),
    );
  }
}

/// 입력한 숫자(소수점 쉼표 허용). 비었거나 잘못되면 null.
double? parseNumber(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

/// 프로그램 정의의 progression 맵. lift 키 → 규칙(JSON 맵).
Map<String, Map<String, Object?>> programProgressions(Map<String, Object?> def) => {
  for (final e in ((def['progression'] as Map?) ?? const {}).entries)
    e.key as String: (e.value as Map).cast<String, Object?>(),
};

/// 규칙 화면 한 줄(아이콘·제목·설명·선택 표).
class RuleEntry {
  const RuleEntry(this.icon, this.title, this.body, {this.table = const []});
  final IconData icon;
  final String title;
  final String body;

  /// 증량 표: (구간 라벨, 증감 라벨).
  final List<(String, String)> table;
}

/// 정의에서 읽을 수 있는 규칙만 만든다. 정의에 없는 규칙(예: 디로드 −%)은 넣지 않는다.
///
/// [unitOfLift]가 있으면 규칙을 가진 종목(progression 키)의 단위로 보인다. 같은 규칙 종류가 여러 종목에 있고 단위가
/// 다르면 kg로 보인다. 없으면 모두 [unit].
List<RuleEntry> programRuleEntries(
  AppLocalizations l,
  Map<String, Object?> def,
  WeightUnit unit, {
  WeightUnit Function(String liftKey)? unitOfLift,
}) {
  final prog = programProgressions(def);
  final typeUnits = <String, Set<WeightUnit>>{};
  for (final e in prog.entries) {
    final t = e.value['type'] as String?;
    if (t != null) (typeUnits[t] ??= {}).add(unitOfLift == null ? unit : unitOfLift(e.key));
  }
  var curUnit = unit;
  String kg(num v) => Units.formatProgram(v.toDouble(), curUnit);
  String signed(num v) => v == 0 ? l.progRuleHold : '+${Units.formatProgram(v.toDouble(), curUnit, withUnit: false)}';
  final out = <RuleEntry>[];
  final seen = <String>{};
  var failStreak = 0;
  num? deloadPct;
  for (final r in prog.values) {
    final type = r['type'] as String?;
    final inc = r['incrementKg'] as num?;
    if (r['failuresBeforeDeload'] is num) failStreak = (r['failuresBeforeDeload'] as num).toInt();
    deloadPct ??= r['deloadPercent'] as num?;
    if (type == null || !seen.add(type)) continue;
    final us = typeUnits[type] ?? {unit};
    curUnit = us.length == 1 ? us.first : WeightUnit.KG;
    switch (type) {
      case 'AMRAP_TABLE':
        final rows = <(String, String)>[];
        for (final row in (r['table'] as List? ?? const [])) {
          final m = (row as Map).cast<String, Object?>();
          final min = (m['minReps'] as num).toInt();
          final max = (m['maxReps'] as num?)?.toInt();
          final range = max == null ? '$min+' : (min == max ? '$min' : '$min–$max');
          rows.add((l.progRuleReps(range), signed(m['incrementKg'] as num)));
        }
        out.add(RuleEntry(Icons.trending_up, l.progRuleProgression, l.progRuleAmrap, table: rows));
      case 'LINEAR':
        out.add(RuleEntry(Icons.trending_up, l.progRuleProgression, l.progRuleLinear(inc == null ? '' : kg(inc))));
      case 'CYCLE':
        out.add(RuleEntry(Icons.trending_up, l.progRuleProgression, l.progRuleCycle(inc == null ? '' : kg(inc))));
      case 'STAGES':
        out.add(RuleEntry(Icons.trending_up, l.progRuleProgression, l.progRuleStages(inc == null ? '' : kg(inc))));
    }
  }
  out.add(
    RuleEntry(
      Icons.error_outline,
      l.progRuleFail,
      failStreak > 0 ? l.progRuleFailStreak(failStreak) : l.progRuleFailDefault,
    ),
  );
  if (deloadPct != null) {
    out.add(RuleEntry(Icons.trending_down, l.progRuleDeload, l.progRuleDeloadPct((deloadPct * 100).round())));
  }
  out.add(
    RuleEntry(Icons.skip_next, l.progRuleSkip, '${l.progSkipShiftSeg} / ${l.progSkipFixedSeg} · ${l.progRuleSkipHint}'),
  );
  return out;
}
