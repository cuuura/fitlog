// 주간 띠·기록 탭 달력이 함께 쓰는 날짜 칸, 예정 운동 표시/타일.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../scheduled/scheduled_list_page.dart' show scheduledStatusLabel;
import '../scheduled/scheduled_logic.dart';
import '../scheduled/scheduled_providers.dart';
import '../session/session_controller.dart' show planItemsProvider;
import 'calendar_logic.dart';
import 'calendar_plan_providers.dart';

/// [first]~[last] 사이 "예정" 윤곽 점을 찍을 날: 프로그램 다음 회차의 예정일(FIXED_DATE, 또는 SHIFT의 시작 전 시작일·옮긴 날짜) +
/// 하루짜리 예정 운동(건너뜀·완료 제외).
/// [programSessions]가 true면 범위 안 날짜가 있는 프로그램 회차 전부(오늘 이후)도 더한다(기록 탭 달력).
Set<DateTime> plannedDays(WidgetRef ref, DateTime first, DateTime last, {bool programSessions = false}) {
  final planned = <DateTime>{};
  if (programSessions) {
    planned.addAll(ref.watch(plannedProgramSessionsProvider((first: first, last: last))).keys);
  }
  for (final p in ref.watch(planItemsProvider).value ?? const []) {
    final sd = p.next?.scheduledDate;
    if (sd == null) continue;
    planned.add(dateOnly(sd));
  }
  final views = ref.watch(
    scheduledViewsProvider((from: dayKey(first), to: dayKey(last))),
  );
  for (final v in views) {
    if (v.status == ScheduledStatus.PLANNED ||
        v.status == ScheduledStatus.IN_PROGRESS) {
      final d = parsePlannedDate(v.workout.plannedDate);
      if (d != null) planned.add(d);
    }
  }
  return planned;
}

class WeekDayCell extends StatelessWidget {
  const WeekDayCell({
    super.key,
    required this.label,
    required this.day,
    required this.isToday,
    required this.isFuture,
    required this.worked,
    required this.planned,
    this.isSelected = false,
    this.hasPr = false,
    this.onTap,
  });
  final String label;
  final DateTime day;
  final bool isToday, isFuture, worked, planned, isSelected, hasPr;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final key = dayKey(day);
    final muted = isFuture && !isToday;
    final fg = muted
        ? c.fg2.withValues(alpha: 0.6)
        : (isToday ? c.accentStrong : c.fg2);
    final cell = Semantics(
      label:
          '${day.month}/${day.day}${worked ? ' ${l.calendarWorkedDay}' : ''}${hasPr ? ' ${l.gapW2PrDay}' : ''}${planned ? ' ${l.calendarPlanned}' : ''}',
      excludeSemantics: true,
      button: onTap != null,
      selected: isSelected,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: TextStyle(fontSize: 12, color: fg)),
          ),
          const SizedBox(height: 4),
          Container(
            key: Key('week-day-$key'),
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isToday || isSelected ? c.accentSoft : null,
              border: isToday ? Border.all(color: c.accent, width: 2) : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Text(
                  '${day.day}',
                  style: AppNum.style(
                    context,
                    16,
                    color: muted ? fg : (isToday ? c.accentStrong : null),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 8,
            child: worked
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        key: Key('week-dot-$key'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      if (hasPr) PrDayStar(key: Key('week-pr-$key'), size: 9),
                    ],
                  )
                : planned
                ? Container(
                    key: Key('week-planned-$key'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: c.accent, width: 1.5),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
    if (onTap == null) return cell;
    return InkWell(
      key: Key('cal-day-$key'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: cell,
    );
  }
}

/// PR 난 날 표시: 호박색 별(색만이 아니라 모양으로도 구분).
class PrDayStar extends StatelessWidget {
  const PrDayStar({super.key, this.size = 9, this.faded = false});
  final double size;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Icon(Icons.star_rounded, size: size, color: faded ? c.pr.withValues(alpha: 0.4) : c.pr);
  }
}

class MonthDayCell extends StatelessWidget {
  const MonthDayCell({
    super.key,
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.worked,
    this.scheduled = false,
    this.hasPr = false,
    required this.onTap,
  });
  final DateTime day;
  final bool inMonth, isToday, isSelected, worked, scheduled, hasPr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final key = dayKey(day);
    final fade = !inMonth;
    return Semantics(
      label:
          '${day.month}/${day.day}${worked ? ' ${l.calendarWorkedDay}' : ''}${hasPr ? ' ${l.gapW2PrDay}' : ''}${scheduled ? ' ${l.calendarScheduledDay}' : ''}',
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: Key('cal-day-$key'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: SizedBox(
          height: 52,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? c.accentSoft : null,
                    border: isToday
                        ? Border.all(color: c.accent, width: 2)
                        : null,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Text(
                        '${day.day}',
                        style: AppNum.style(
                          context,
                          15,
                          color: fade
                              ? c.fg2.withValues(alpha: 0.4)
                              : (isToday ? c.accentStrong : null),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  height: 7,
                  child: worked
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              key: Key('cal-dot-$key'),
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: fade
                                    ? c.accent.withValues(alpha: 0.4)
                                    : c.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            if (hasPr)
                              PrDayStar(key: Key('cal-pr-$key'), size: 9, faded: fade),
                          ],
                        )
                      : scheduled
                      // 예정 운동만 있는 날: 채운 점(운동한 날)과 구별되는 윤곽 점.
                      ? Container(
                          key: Key('cal-sched-$key'),
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: fade
                                  ? c.accent.withValues(alpha: 0.4)
                                  : c.accent,
                              width: 1.5,
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고른 날의 프로그램 예정 회차 한 줄: 프로그램 이름 · 날 이름 · 종목/세트 수. 누르면 그 회차 미리보기.
class DayPlanTile extends StatelessWidget {
  const DayPlanTile({super.key, required this.item});
  final DatedPlan item;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final w = item.plan;
    final sets = w.exercises.fold<int>(0, (n, e) => n + e.sets.length);
    return InkWell(
      key: Key('day-plan-${item.instance.id}-${w.planSeq}'),
      onTap: () => context.push(Routes.instancePlan(item.instance.id, w.planSeq)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.event_repeat_outlined, color: c.fg2),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.instance.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${item.estimated ? '${l.homePlanEstimated} · ' : ''}${w.dayName} · ${l.schedCounts(w.exercises.length, sets)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.fg2),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.fg2),
            ],
          ),
        ),
      ),
    );
  }
}

class DayScheduledTile extends StatelessWidget {
  const DayScheduledTile({
    super.key,
    required this.view,
    required this.todayKey,
  });
  final ScheduledView view;
  final String todayKey;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final w = view.workout;
    return InkWell(
      key: Key('cal-sched-tile-${w.id}'),
      onTap: () => view.status == ScheduledStatus.DONE && view.sessionId != null
          ? context.push(Routes.sessionDetail(view.sessionId!))
          : context.push(Routes.scheduledEdit(w.id)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.event_note_outlined, color: c.fg2),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${scheduledStatusLabel(l, view, todayKey)} · ${l.schedCounts(w.items.length, w.setCount)}',
                      style: TextStyle(fontSize: 13, color: c.fg2),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.fg2),
            ],
          ),
        ),
      ),
    );
  }
}
