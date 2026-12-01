// 웹 "이번 주" 화면(목업 week): 이번 주 요일별 계획(여러 프로그램 합침) + 피로도 + 부위별 볼륨.
// 운동 기록은 웹에서 하지 않는다. 여기서는 계획과 끝난 날의 결과만 본다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_dto.dart';
import '../../../core/api/dto.dart';
import '../../../core/api/muscle_fatigue_dto.dart';
import '../../../core/routes.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../calendar/calendar_logic.dart';
import '../../calendar/calendar_providers.dart';
import '../../exercise_picker/exercise_labels.dart';
import '../../scheduled/scheduled_providers.dart';
import '../../session/session_controller.dart' show exerciseMapProvider;
import '../../stats/stats_logic.dart';
import '../plan/web_plan_data.dart';
import '../plan/web_plan_widgets.dart';
import 'web_week_logic.dart';
import 'web_week_providers.dart';

/// 계획 달력 경로(라우터는 다른 작업에서 연결한다).
const kWebPlanPath = '/plan';

class WebWeekPage extends ConsumerWidget {
  const WebWeekPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final today = ref.watch(webTodayProvider);
    final days = weekDays(today);
    final range = (from: dayKey(days.first), to: dayKey(days.last));
    final plansAsync = ref.watch(webInstancePlansProvider(kWebWeekHorizonDays));
    final views = ref.watch(scheduledViewsProvider(range));
    final sessions =
        ref.watch(calendarRangeProvider((first: days.first, last: days.last))).value ?? const <DateTime, List<SessionSummary>>{};
    final names = WebNames(ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{});

    final plans = plansAsync.value ?? const <WebInstancePlan>[];
    final entries = [...programEntries(plans, today), ...scheduledEntries(views)];
    final week = buildWeekDays(days: days, today: today, entries: entries, sessions: sessions);
    final counts = weekCounts(week);
    final instanceNames = {for (final p in plans) p.instance.id: p.instance.name};
    final nothing = plansAsync.hasValue && plans.isEmpty && counts.planned == 0;

    final last = days.last;
    final first = days.first;
    final header = WebPageHeader(
      title: l.webWeekTitle,
      subtitle: l.webWeekSubtitle(l.webWeekRange(first.month, first.day, last.month, last.day), plans.length),
      actions: [
        OutlinedButton(
          key: const Key('web-week-go-plan'),
          onPressed: () => context.go(kWebPlanPath),
          child: Text(l.webWeekGoPlan),
        ),
        FilledButton(
          key: const Key('web-week-go-programs'),
          onPressed: () => context.go(Routes.programs),
          child: Text(l.webWeekGoPrograms),
        ),
      ],
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plansAsync.hasError) ...[
          WebErrorLine(
            text: l.webWeekLoadError,
            retryLabel: l.commonRetry,
            onRetry: () => ref.invalidate(webInstancePlansProvider),
          ),
          const SizedBox(height: 12),
        ],
        if (nothing)
          WebEmptyState(
            title: l.webWeekEmptyTitle,
            body: l.webWeekEmptyBody,
            button: l.webWeekEmptyButton,
            onPressed: () => context.go(Routes.programs),
          )
        else
          WebCard(
            title: l.webWeekTableTitle,
            subtitle: l.webWeekTableCount(counts.planned, counts.done),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _WeekTable(week: week, names: names, instanceNames: instanceNames, today: today),
                const SizedBox(height: 14),
                Text(l.webWeekNote, key: const Key('web-week-note'), style: TextStyle(color: AppColors.of(context).fg2)),
              ],
            ),
          ),
      ],
    );

    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FatigueCard(week: week),
        const SizedBox(height: 16),
        _VolumeCard(weekStart: dayKey(days.first)),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, const SizedBox(height: 16), WebTwoColumn(left: left, right: right)],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 요일별 표

class _WeekTable extends ConsumerWidget {
  const _WeekTable({required this.week, required this.names, required this.instanceNames, required this.today});
  final List<WebWeekDay> week;
  final WebNames names;
  final Map<String, String> instanceNames;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 560;
        final rows = <Widget>[];
        for (final d in week) {
          if (d.isRest) {
            rows.add(_RowFrame(
              key: Key('web-week-row-${dayKey(d.date)}'),
              highlight: d.date == today,
              child: wide
                  ? Row(
                      children: [
                        SizedBox(width: _kDayW, child: _DayLabel(d.date, today: today, bold: false)),
                        Expanded(child: Text(l.webWeekStatusRest, style: TextStyle(color: c.fg2))),
                      ],
                    )
                  : Row(
                      children: [
                        _DayLabel(d.date, today: today, bold: false),
                        const SizedBox(width: 12),
                        Text(l.webWeekStatusRest, style: TextStyle(color: c.fg2)),
                      ],
                    ),
            ));
            continue;
          }
          for (var i = 0; i < d.items.length; i++) {
            rows.add(_ItemRow(
              key: Key('web-week-row-${dayKey(d.date)}-$i'),
              day: d,
              item: d.items[i],
              showDay: i == 0,
              wide: wide,
              names: names,
              instanceNames: instanceNames,
              today: today,
            ));
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2),
                  child: Row(
                    children: [
                      SizedBox(width: _kDayW, child: Text(l.webWeekColDay)),
                      Expanded(flex: 22, child: Text(l.webWeekColProgram)),
                      Expanded(flex: 22, child: Text(l.webWeekColMain)),
                      SizedBox(width: _kTopW, child: Text(l.webWeekColTop, textAlign: TextAlign.end)),
                      SizedBox(width: _kStatusW, child: Text(l.webWeekColStatus, textAlign: TextAlign.end)),
                    ],
                  ),
                ),
              ),
            ...rows,
          ],
        );
      },
    );
  }
}

const _kDayW = 84.0;
const _kTopW = 96.0;
const _kStatusW = 120.0;

class _RowFrame extends StatelessWidget {
  const _RowFrame({super.key, required this.child, this.highlight = false, this.onTap});
  final Widget child;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: highlight ? c.accentSoft.withValues(alpha: 0.5) : null,
        border: Border(top: BorderSide(color: c.line.withValues(alpha: 0.6))),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), child: child),
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.date, {required this.today, required this.bold});
  final DateTime date;
  final DateTime today;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final weight = bold || date == today ? FontWeight.w700 : FontWeight.w400;
    return Text('${weekdayName(l, date)} ${date.month}/${date.day}', style: TextStyle(fontWeight: weight));
  }
}

class _ItemRow extends ConsumerWidget {
  const _ItemRow({
    super.key,
    required this.day,
    required this.item,
    required this.showDay,
    required this.wide,
    required this.names,
    required this.instanceNames,
    required this.today,
  });
  final WebWeekDay day;
  final WebWeekItem item;
  final bool showDay;
  final bool wide;
  final WebNames names;
  final Map<String, String> instanceNames;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final entry = item.entry;
    final sid = item.status == WebDayStatus.done ? item.sessionId : null;
    final info = sid == null ? null : ref.watch(webSessionInfoProvider(sid)).value;

    // 프로그램 · 날
    final String program;
    if (entry != null && entry.isProgram) {
      final p = entry.position!;
      program = l.webWeekProgramDay(entry.title, p.week, p.day);
    } else if (entry != null) {
      program = entry.title;
    } else if (info?.instanceId != null && instanceNames[info!.instanceId] != null) {
      program = instanceNames[info.instanceId]!;
    } else if (item.session != null) {
      program = l.webWeekFreeSession;
    } else {
      program = '';
    }

    // 주요 종목
    final mainNames = <String>[];
    if (entry != null) {
      for (final ln in entry.mainLines) {
        mainNames.add(names.of(context, ln));
      }
    } else if (info != null) {
      for (final id in info.mainExerciseIds) {
        final e = names.map[id];
        mainNames.add(e == null ? id : exerciseDisplayName(context, e));
      }
    } else if (item.session != null) {
      mainNames.add(l.webWeekSessionSummary(item.session!.exerciseCount, item.session!.setCount));
    }

    // 탑 세트: 끝난 날은 실제 기록, 아니면 계획.
    String top = '';
    final topEx = entry?.topSet;
    if (info?.topWeightKg != null && info?.topReps != null) {
      final unit = ref.watch(exerciseUnitProvider(info!.topExerciseId));
      top = webTopSetText(WebSetLine(weightKg: info.topWeightKg, reps: info.topReps), unit);
    } else if (topEx != null) {
      final unit = ref.watch(exerciseUnitProvider(topEx.line.exerciseId));
      top = webTopSetText(topEx.set, unit);
    }

    final (label, tone) = switch (item.status) {
      WebDayStatus.today => (l.webWeekStatusToday, WebTone.green),
      WebDayStatus.planned => (l.webWeekStatusPlanned, WebTone.neutral),
      WebDayStatus.done => (l.webWeekStatusDone, WebTone.green),
      WebDayStatus.skipped => (l.webWeekStatusSkipped, WebTone.neutral),
    };
    final verdict = info?.verdict;
    final chips = Wrap(
      spacing: 4,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [
        WebChip(label, tone: tone),
        if (entry?.estimated ?? false) WebChip(l.webWeekStatusEstimated, dashed: true),
        if (entry?.moved ?? false) WebChip(l.webPlanMoveMovedChip, tone: WebTone.amber),
        if (verdict != null)
          WebChip(verdict ? l.webWeekVerdictSuccess : l.webWeekVerdictFail, tone: verdict ? WebTone.green : WebTone.fail),
      ],
    );
    final mainText = mainNames.join(', ');

    final content = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(width: _kDayW, child: showDay ? _DayLabel(day.date, today: today, bold: false) : null),
              Expanded(flex: 22, child: Text(program, maxLines: 2, overflow: TextOverflow.ellipsis)),
              Expanded(flex: 22, child: Text(mainText, maxLines: 2, overflow: TextOverflow.ellipsis)),
              SizedBox(
                width: _kTopW,
                child: Text(top, textAlign: TextAlign.end, style: AppNum.table(context)),
              ),
              SizedBox(
                width: _kStatusW,
                child: Align(alignment: Alignment.centerRight, child: chips),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: showDay ? Align(alignment: Alignment.centerLeft, child: _DayLabel(day.date, today: today, bold: false)) : const SizedBox()),
                  chips,
                ],
              ),
              if (program.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(program)),
              if (mainText.isNotEmpty || top.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      Expanded(child: Text(mainText, style: TextStyle(color: c.fg2))),
                      if (top.isNotEmpty) Text(top, style: AppNum.table(context)),
                    ],
                  ),
                ),
            ],
          );

    return _RowFrame(
      highlight: day.date == today,
      onTap: sid == null ? null : () => context.push(Routes.sessionDetail(sid)),
      child: content,
    );
  }
}

// ---------------------------------------------------------------- 피로도

class _FatigueCard extends ConsumerWidget {
  const _FatigueCard({required this.week});
  final List<WebWeekDay> week;

  String _levelLabel(AppLocalizations l, FatigueResult r) {
    final lv = r.level ?? (r.score >= 50 ? 'HIGH' : (r.score >= 30 ? 'MODERATE' : 'LOW'));
    return switch (lv) {
      'HIGH' => l.webWeekFatigueHigh,
      'MODERATE' => l.webWeekFatigueModerate,
      _ => l.webWeekFatigueLow,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(webFatigueProvider);
    final r = async.value;
    final conflicts = ref.watch(webMuscleFatigueProvider).value?.upcomingConflicts ?? const [];

    final Widget body;
    Widget? chip;
    if (r == null) {
      body = Text(async.isLoading ? '' : l.webWeekFatigueNone, key: const Key('web-fatigue-none'), style: TextStyle(color: c.fg2));
    } else {
      final high = (r.level ?? '') == 'HIGH' || r.score >= 50;
      chip = WebChip(_levelLabel(l, r), tone: high ? WebTone.fail : WebTone.green);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${r.score}', key: const Key('web-fatigue-score'), style: AppNum.style(context, 40, weight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text(l.webWeekFatigueOutOf, style: TextStyle(color: c.fg2)),
              if (r.recommendDeload) ...[
                const SizedBox(width: 8),
                Flexible(child: Text(l.webWeekFatigueDeload, style: TextStyle(color: c.fail, fontWeight: FontWeight.w600))),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (r.score / 100).clamp(0.0, 1.0),
              minHeight: 8,
              color: high ? c.fail : c.accent,
              backgroundColor: c.surface3,
            ),
          ),
          if (r.reasons.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              [for (final x in r.reasons.take(3)) x.text].join(' · '),
              key: const Key('web-fatigue-reasons'),
              style: TextStyle(color: c.fg2),
            ),
          ],
        ],
      );
    }

    return WebCard(
      title: l.webWeekFatigueTitle,
      trailing: chip,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          body,
          if (conflicts.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ConflictLine(conflict: conflicts.first),
          ],
        ],
      ),
    );
  }
}

class _ConflictLine extends StatelessWidget {
  const _ConflictLine({required this.conflict});
  final UpcomingConflict conflict;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final d = DateTime.tryParse(conflict.date);
    final dateText = d == null ? conflict.date : '${d.month}/${d.day}';
    final muscles = [
      for (final m in conflict.muscles.take(2))
        () {
          final e = Muscle.values.asNameMap()[m.muscle];
          return e == null ? m.muscle : muscleLabel(l, e);
        }(),
    ].join(', ');
    return Container(
      key: const Key('web-conflict'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.warnSoft, borderRadius: BorderRadius.circular(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: c.warn),
          const SizedBox(width: 8),
          Expanded(child: Text(l.webWeekConflict(dateText, conflict.title, muscles), style: TextStyle(color: c.warn))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 부위별 볼륨

class _VolumeCard extends ConsumerWidget {
  const _VolumeCard({required this.weekStart});
  final String weekStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final data = ref.watch(weeklyVolumeProvider).value;
    final cur = data?.latest;
    final thisWeek = cur != null && cur.weekStart == weekStart ? cur : null;
    final rows = [
      for (final m in thisWeek?.muscles ?? const <MuscleVolume>[])
        if (m.sets > 0) m,
    ]..sort((a, b) => b.sets.compareTo(a.sets));
    final shown = rows.take(8).toList();
    final maxSets = shown.isEmpty ? 1.0 : shown.first.sets;

    String muscleName(String code) {
      final m = Muscle.values.asNameMap()[code];
      return m == null ? code : muscleLabel(l, m);
    }

    return WebCard(
      title: l.webWeekVolumeTitle,
      subtitle: l.webWeekVolumeSub,
      child: shown.isEmpty
          ? Text(l.webWeekVolumeEmpty, key: const Key('web-volume-empty'), style: TextStyle(color: c.fg2))
          : Column(
              children: [
                for (final m in shown)
                  Padding(
                    key: Key('web-volume-${m.muscle}'),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(width: 64, child: Text(muscleName(m.muscle), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (m.sets / (weeklySetTargets[m.muscle] ?? maxSets)).clamp(0.0, 1.0),
                              minHeight: 8,
                              color: c.accent,
                              backgroundColor: c.surface3,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 56,
                          child: Text(
                            weeklySetTargets[m.muscle] == null
                                ? _n1(m.sets)
                                : '${_n1(m.sets)}/${weeklySetTargets[m.muscle]}',
                            textAlign: TextAlign.end,
                            style: AppNum.table(context),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

String _n1(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
