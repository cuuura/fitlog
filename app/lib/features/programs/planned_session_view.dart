// 프로그램 회차 계획을 종목마다 세트 표로 보여 주는 읽기 전용 위젯(현재 회차 카드·다음 회차 화면·웹 펼침이 같이 쓴다).
// 세션이 진행 중이면 완료한 세트는 실제 기록과 ✓, 남은 세트는 목표값을 보여 준다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/clock.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/set_table.dart' show setOrdinals;
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/current_set.dart' show formatRestSec;
import '../session/session_controller.dart' show exerciseMapProvider;
import '../session/start_preview_sheet.dart' show kPreviewSetSeconds;
import 'program_common.dart' show plannedSetTarget;
import 'slot_ui.dart' show plannedTitle;

/// 세트 표 한 줄의 표시 값(이미 문자열).
class PlanRow {
  const PlanRow({
    required this.label,
    required this.weight,
    required this.reps,
    this.rpe,
    this.rir,
    this.tooHeavy = false,
    this.warmup = false,
    this.amrap = false,
    this.done = false,
  });
  final String label, weight, reps;
  final String? rpe;

  /// 목표 여유 횟수(RIR). 없으면 null.
  final String? rir;

  /// 1RM 기준으로 이 횟수에 너무 무거운 세트(경고 아이콘).
  final bool tooHeavy;
  final bool warmup, amrap, done;
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

String _rangeText(int reps, int? max) => max != null && max > reps ? '$reps~$max' : '$reps';

/// 계획 세트의 횟수 칸: '6–8', AMRAP '8+', 시간 세트 '45초', 총 반복 '총 50회'.
String planRepsCell(AppLocalizations l, PlannedSet s) {
  if (s.isTimed || s.totalReps != null) return plannedSetTarget(s, l);
  return '${_rangeText(s.targetReps, s.targetRepsMax)}${s.isAmrap ? '+' : ''}';
}

/// 종목의 세트 표 줄. [actual]이 있으면(진행 중) 줄을 합치지 않고, 완료한 세트는 실제 기록과 ✓.
/// 없으면 같은 세트가 이어질 때 '1–5'로 합친다.
List<PlanRow> planRows(
  AppLocalizations l,
  PlannedExercise e,
  WeightUnit unit, {
  bool bodyweight = false,
  Map<String, WorkoutSet>? actual,
}) {
  final ord = setOrdinals([for (final s in e.sets) s.isWarmup]);
  String weightOf(double? kg) =>
      kg == null ? (bodyweight ? l.planBodyweight : '–') : Units.format(kg, unit, withUnit: false);
  final rows = <PlanRow>[];
  // 합치기 위한 직전 줄의 내용 키와 시작 번호.
  String? prevKey;
  int startNo = 0, endNo = 0;
  void flushMerged() {
    if (prevKey == null) return;
    final last = rows.removeLast();
    rows.add(
      PlanRow(
        label: startNo == endNo ? '$startNo' : '$startNo–$endNo',
        weight: last.weight,
        reps: last.reps,
        rpe: last.rpe,
        rir: last.rir,
        tooHeavy: last.tooHeavy,
        amrap: last.amrap,
      ),
    );
    prevKey = null;
  }

  for (var i = 0; i < e.sets.length; i++) {
    final s = e.sets[i];
    final n = ord[i];
    final rpe = s.targetRpe == null ? null : _num(s.targetRpe!);
    final rir = s.targetRir == null ? null : '${s.targetRir}';
    final heavy = s.tooHeavy && !s.isWarmup;
    if (actual != null) {
      final a = actual[s.plannedSetKey];
      final done = a?.completedAt != null;
      var weight = weightOf(s.targetWeightKg);
      var reps = planRepsCell(l, s);
      if (done) {
        weight = weightOf(a!.weightKg ?? s.targetWeightKg);
        if (a.reps != null) {
          reps = '${a.reps}';
        } else if (a.durationSec != null) {
          reps = l.setTimedTarget(a.durationSec!);
        }
      }
      rows.add(
        PlanRow(
          label: s.isWarmup ? 'W$n' : '$n',
          weight: weight,
          reps: reps,
          rpe: rpe,
          rir: rir,
          tooHeavy: heavy && !done,
          warmup: s.isWarmup,
          amrap: s.isAmrap && !done,
          done: done,
        ),
      );
      continue;
    }
    final row = PlanRow(
      label: s.isWarmup ? 'W$n' : '$n',
      weight: weightOf(s.targetWeightKg),
      reps: planRepsCell(l, s),
      rpe: rpe,
      rir: rir,
      tooHeavy: heavy,
      warmup: s.isWarmup,
      amrap: s.isAmrap,
    );
    final key = s.isWarmup ? null : '${row.weight}|${row.reps}|${row.rpe}|${row.rir}|${row.tooHeavy}|${row.amrap}';
    if (key != null && key == prevKey) {
      endNo = n;
      continue; // 직전 줄과 같다: 줄을 늘리지 않고 번호 범위만 넓힌다.
    }
    flushMerged();
    rows.add(row);
    if (key != null) {
      prevKey = key;
      startNo = endNo = n;
    }
  }
  flushMerged();
  return rows;
}

/// 회차 시간 어림(분): 서버 값이 있으면 그것, 없으면 세트 수 × (40초 + 휴식).
int planMinutes(PlannedWorkout w, int defaultRestSec) {
  if (w.estimatedMinutes != null) return w.estimatedMinutes!;
  var sec = 0;
  for (final e in w.exercises) {
    if (e.exerciseId == null) continue;
    for (final s in e.sets) {
      sec += kPreviewSetSeconds + (s.restSec ?? defaultRestSec);
    }
  }
  return sec == 0 ? 0 : (sec / 60).round().clamp(1, 1 << 20);
}

int planExerciseCount(PlannedWorkout w) => w.exercises.where((e) => e.exerciseId != null).length;

int planSetCount(PlannedWorkout w) => w.exercises.fold(0, (a, e) => a + (e.exerciseId == null ? 0 : e.sets.length));

const _weekdayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// '12월 4일 (목)'
String planDateText(AppLocalizations l, DateTime d) =>
    l.planDate(d.month, d.day, l.planWeekdayShort(_weekdayKeys[d.weekday - 1]));

/// 'N종목 · N세트 · 약 N분'
String planCountsText(AppLocalizations l, PlannedWorkout w, int defaultRestSec) {
  final min = planMinutes(w, defaultRestSec);
  return [
    l.planCounts(planExerciseCount(w), planSetCount(w)),
    if (min > 0) l.planMinutes(min),
  ].join(' · ');
}

/// 'N주차 · 12월 4일 (목) · N종목 · N세트 · 약 N분'
String planMetaText(AppLocalizations l, PlannedWorkout w, int defaultRestSec) => [
  l.planWeekN(w.week),
  if (w.scheduledDate != null) planDateText(l, w.scheduledDate!),
  planCountsText(l, w, defaultRestSec),
].join(' · ');

bool planIsToday(PlannedWorkout w, DateTime nowLocal) {
  final d = w.scheduledDate;
  return d != null && d.year == nowLocal.year && d.month == nowLocal.month && d.day == nowLocal.day;
}

/// 진행 중 세션에서 이 회차 세트의 (완료 수, 전체 수). 전체는 계획 세트 수.
({int done, int total}) planProgress(PlannedWorkout w, Session? s) {
  var total = 0;
  for (final e in w.exercises) {
    if (e.exerciseId != null) total += e.sets.length;
  }
  if (s == null) return (done: 0, total: total);
  final keys = {
    for (final e in w.exercises)
      for (final ps in e.sets) ps.plannedSetKey,
  };
  var done = 0;
  for (final se in s.exercises) {
    for (final ws in se.sets) {
      if (ws.completedAt != null && keys.contains(ws.plannedSetKey)) done++;
    }
  }
  return (done: done, total: total);
}

/// 종목 한 줄 요약: '3세트 · 60kg · 8~10회'(워밍업 제외, 무게는 가장 무거운 작업 세트).
String planExerciseSummary(AppLocalizations l, PlannedExercise e, WeightUnit unit, {bool bodyweight = false}) {
  final work = e.sets.where((s) => !s.isWarmup).toList();
  if (work.isEmpty) return '';
  final weights = work.map((s) => s.targetWeightKg).whereType<double>().toList();
  final top = weights.isEmpty ? null : weights.reduce((a, b) => a > b ? a : b);
  final first = work.first;
  final reps = planRepsCell(l, first);
  final repsText = first.isTimed || first.totalReps != null ? reps : l.revCRepsSuffix(reps);
  return [
    l.revCSetsCount(work.length),
    if (top != null) Units.format(top, unit) else if (bodyweight) l.planBodyweight,
    repsText,
  ].join(' · ');
}

/// 회차의 종목 블록들. [session]이 있으면 진행 중 표시. [unchosenBuilder]는 아직 안 고른 슬롯 줄.
///
/// [collapsible]이면 종목마다 한 줄(이름·요약·휴식)로 접어 두고, 눌러서 세트 표를 펼친다
/// (홈 카드용; 다른 화면은 기본값 false라 예전처럼 모두 펼쳐 보인다). [title]은 구역 제목(오른쪽에 모두 펼치기/접기),
/// [header]는 제목 바로 아래·종목 목록 위에 놓을 위젯(회차 메모 등).
class PlannedSessionView extends ConsumerStatefulWidget {
  const PlannedSessionView({
    super.key,
    required this.plan,
    required this.nameOf,
    this.session,
    this.unchosenBuilder,
    this.collapsible = false,
    this.title,
    this.header,
  });
  final PlannedWorkout plan;
  final String? Function(String? exerciseId) nameOf;
  final Session? session;
  final Widget Function(BuildContext context, PlannedExercise e)? unchosenBuilder;
  final bool collapsible;
  final String? title;
  final Widget? header;

  @override
  ConsumerState<PlannedSessionView> createState() => _PlannedSessionViewState();
}

class _PlannedSessionViewState extends ConsumerState<PlannedSessionView> {
  final Set<String> _open = {};

  Iterable<PlannedExercise> get _chosen => widget.plan.exercises.where((e) => e.exerciseId != null);

  bool get _allOpen => _chosen.isNotEmpty && _chosen.every((e) => _open.contains(e.key));

  void _toggleAll() => setState(() {
    if (_allOpen) {
      _open.clear();
    } else {
      _open.addAll(_chosen.map((e) => e.key));
    }
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final plan = widget.plan;
    final collapsible = widget.collapsible;
    final defaultRest = ref.watch(settingsProvider.select((s) => s.defaultRestSec));
    final types = ref.watch(exerciseMapProvider).value;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.title != null || collapsible)
          Row(
            children: [
              if (widget.title != null)
                Expanded(child: Text(widget.title!, style: theme.textTheme.titleSmall))
              else
                const Spacer(),
              if (collapsible && _chosen.length > 1)
                TextButton(
                  key: Key('plan-expand-all-${plan.planSeq}'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _toggleAll,
                  child: Text(_allOpen ? l.revCCollapseAll : l.revCExpandAll),
                ),
            ],
          ),
        ?widget.header,
        for (final e in plan.exercises)
          if (e.exerciseId == null)
            widget.unchosenBuilder?.call(context, e) ?? const SizedBox.shrink()
          else
            _ExerciseBlock(
              key: Key('plan-ex-${plan.planSeq}-${e.key}'),
              plan: plan,
              e: e,
              name: plannedTitle(l, e, widget.nameOf(e.exerciseId)),
              unit: ref.watch(exerciseUnitProvider(e.exerciseId)),
              bodyweight: types?[e.exerciseId]?.type == ExerciseType.BODYWEIGHT,
              defaultRestSec: defaultRest,
              session: widget.session,
              collapsible: collapsible,
              expanded: !collapsible || _open.contains(e.key),
              onToggle: () => setState(() {
                if (!_open.remove(e.key)) _open.add(e.key);
              }),
            ),
      ],
    );
  }
}

class _ExerciseBlock extends StatelessWidget {
  const _ExerciseBlock({
    super.key,
    required this.plan,
    required this.e,
    required this.name,
    required this.unit,
    required this.bodyweight,
    required this.defaultRestSec,
    required this.session,
    this.collapsible = false,
    this.expanded = true,
    this.onToggle,
  });
  final bool collapsible, expanded;
  final VoidCallback? onToggle;
  final PlannedWorkout plan;
  final PlannedExercise e;
  final String name;
  final WeightUnit unit;
  final bool bodyweight;
  final int defaultRestSec;
  final Session? session;

  static const double _labelW = 48, _checkW = 36;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    Map<String, WorkoutSet>? actual;
    if (session != null) {
      actual = {
        for (final se in session!.exercises)
          if (se.liftKey == e.key)
            for (final ws in se.sets)
              if (ws.plannedSetKey != null) ws.plannedSetKey!: ws,
      };
    }
    final rows = planRows(l, e, unit, bodyweight: bodyweight, actual: actual);
    final showRpe = rows.any((r) => r.rpe != null);
    final showRir = rows.any((r) => r.rir != null);
    // 너무 무거운 세트 중 한계가 가장 낮은 것 하나로 종목 아래 한 줄 안내.
    PlannedSet? heavySet;
    for (final s in e.sets) {
      if (!s.tooHeavy || s.isWarmup) continue;
      final m = s.maxKgForReps;
      if (heavySet == null || (m != null && (heavySet.maxKgForReps == null || m < heavySet.maxKgForReps!))) heavySet = s;
    }
    final running = session != null;
    final restSec = e.sets.where((s) => !s.isWarmup).map((s) => s.restSec).whereType<int>().firstOrNull ?? defaultRestSec;
    final head = theme.textTheme.labelMedium?.copyWith(color: c.fg2);
    Widget tag(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(6)),
      child: Text(t, style: theme.textTheme.labelSmall?.copyWith(color: c.fg2)),
    );
    Widget cell(String t, int flex, {Key? key, TextStyle? style, bool accent = false}) => Expanded(
      flex: flex,
      child: Text(
        t,
        key: key,
        textAlign: TextAlign.end,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (style ?? AppNum.table(context)).copyWith(color: accent ? c.accentStrong : null),
      ),
    );
    final k = '${plan.planSeq}-${e.key}';
    Widget tapRow(Widget child, String suffix) => collapsible
        ? InkWell(
            key: Key('plan-toggle$suffix-$k'),
            onTap: onToggle,
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 40), child: Align(alignment: Alignment.centerLeft, child: child)),
          )
        : child;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tapRow(
            Row(
              children: [
                Flexible(
                  child: Text(name, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                if (e.accessory) ...[const SizedBox(width: 6), tag(l.planAccessoryTag)],
                if (e.superset != null) ...[const SizedBox(width: 6), tag(l.planSupersetTag(e.superset!))],
                const Spacer(),
                Icon(Icons.timer_outlined, size: 14, color: c.fg2),
                const SizedBox(width: 3),
                Text(formatRestSec(restSec), key: Key('plan-rest-$k'), style: AppNum.style(context, 13, weight: FontWeight.w500, color: c.fg2)),
                if (collapsible) ...[
                  const SizedBox(width: 4),
                  Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 20, color: c.fg2),
                ],
              ],
            ),
            '',
          ),
          if (collapsible && !expanded)
            tapRow(
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    if (heavySet != null) ...[
                      Icon(Icons.warning_amber_rounded, size: 14, color: c.warn),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        planExerciseSummary(l, e, unit, bodyweight: bodyweight),
                        key: Key('plan-summary-$k'),
                        style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                      ),
                    ),
                  ],
                ),
              ),
              '-summary',
            )
          else ...[
          if (heavySet != null) ...[
            const SizedBox(height: 2),
            Row(
              key: Key('plan-tooheavy-$k'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.warning_amber_rounded, size: 14, color: c.warn),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    heavySet.maxKgForReps == null
                        ? l.planTooHeavyNoMax
                        : l.planTooHeavy(heavySet.targetReps, Units.format(heavySet.maxKgForReps!, unit)),
                    style: theme.textTheme.bodySmall?.copyWith(color: c.warn),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              SizedBox(width: _labelW, child: Text(l.planColSet, style: head)),
              Expanded(
                flex: 3,
                child: Text(
                  Units.unitName(unit),
                  key: Key('plan-unit-$k'),
                  textAlign: TextAlign.end,
                  style: head,
                ),
              ),
              Expanded(flex: 3, child: Text(l.planColReps, textAlign: TextAlign.end, style: head)),
              if (showRpe) Expanded(flex: 2, child: Text(l.planColRpe, textAlign: TextAlign.end, style: head)),
              if (showRir) Expanded(flex: 2, child: Text(l.planColRir, textAlign: TextAlign.end, style: head)),
              if (running) const SizedBox(width: _checkW),
            ],
          ),
          for (final (i, r) in rows.indexed)
            Container(
              key: Key('plan-row-$k-$i'),
              constraints: const BoxConstraints(minHeight: 36),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
              child: Row(
                children: [
                  SizedBox(
                    width: _labelW,
                    child: r.warmup
                        ? Align(alignment: Alignment.centerLeft, child: tag(r.label))
                        : Text(r.label, style: AppNum.style(context, 16)),
                  ),
                  if (r.tooHeavy)
                    Expanded(
                      flex: 3,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 14, color: c.warn, key: Key('plan-heavy-$k-$i')),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              r.weight,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppNum.table(context),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    cell(r.weight, 3, style: r.warmup ? AppNum.table(context, color: c.fg2) : null),
                  cell(r.reps, 3, accent: r.amrap, style: r.warmup ? AppNum.table(context, color: c.fg2) : null),
                  if (showRpe) cell(r.rpe ?? '–', 2, style: AppNum.table(context, color: c.fg2)),
                  if (showRir) cell(r.rir ?? '–', 2, style: AppNum.table(context, color: c.fg2)),
                  if (running)
                    SizedBox(
                      width: _checkW,
                      child: r.done
                          ? Icon(Icons.check, size: 18, color: c.accent, key: Key('plan-check-$k-$i'))
                          : null,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 회차 한 줄(이름 · 날짜 · 종목·세트·시간 · ›). 다음 회차 목록용.
class PlannedSessionRow extends ConsumerWidget {
  const PlannedSessionRow({super.key, required this.plan, required this.onTap, this.selected = false});
  final PlannedWorkout plan;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final defaultRest = ref.watch(settingsProvider.select((s) => s.defaultRestSec));
    final sub = [
      if (plan.scheduledDate != null) planDateText(l, plan.scheduledDate!),
      planCountsText(l, plan, defaultRest),
    ].join(' · ');
    return Material(
      color: selected ? c.accentSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(plan.dayName, style: theme.textTheme.titleSmall),
                      Text(sub, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: c.fg2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 오늘 칩(작은 강조 태그).
class TodayChip extends StatelessWidget {
  const TodayChip({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(6)),
      child: Text(
        AppLocalizations.of(context).planToday,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.onAccent, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 현재 시각(로컬). 테스트에서 시계를 바꿀 수 있게 clockProvider를 쓴다.
DateTime planNow(WidgetRef ref) => ref.read(clockProvider)().toLocal();
