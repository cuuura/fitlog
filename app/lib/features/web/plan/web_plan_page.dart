// 웹 "계획" 화면(목업 plan): 월 달력 + 고른 날 상세 + 프로그램 진행.
// 기존 기능만 쓴다: 예정 운동 수정·건너뛰기·날짜 옮기기(예정 저장소), 프로그램 회차 건너뛰기(skip API), 요일 바꾸기는 프로그램 편집기.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/dto.dart';
import '../../../core/api/program_dto.dart';
import '../../../core/routes.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../core/ui/confirm.dart';
import '../../../core/ui/undo.dart';
import '../../../data/providers.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../calendar/calendar_logic.dart';
import '../../calendar/calendar_providers.dart';
import '../../scheduled/scheduled_actions.dart';
import '../../scheduled/scheduled_providers.dart';
import '../../session/session_controller.dart' show exerciseMapProvider;
import 'web_plan_data.dart';
import 'web_plan_widgets.dart';

class WebPlanPage extends ConsumerStatefulWidget {
  const WebPlanPage({super.key});

  @override
  ConsumerState<WebPlanPage> createState() => _WebPlanPageState();
}

class _WebPlanPageState extends ConsumerState<WebPlanPage> {
  DateTime? _month; // 그 달 1일
  DateTime? _selected;

  /// 새 기간을 받아 오는 동안 칸이 비지 않도록 마지막으로 받은 계획을 들고 있는다.
  List<WebInstancePlan> _lastPlans = const [];

  /// 달력이 다음 달로 갈 수 있는가: 그 달 1일이 계획이 닿는 12주(오늘+84일) 안이어야 한다.
  bool _canGoNext(DateTime today, DateTime month) =>
      !DateTime(month.year, month.month + 1, 1).isAfter(today.add(const Duration(days: kWebPlanMaxDays)));

  /// 달력 칸 끝 날짜까지 덮는 기간(일). 4주 단위로 올려 달을 옮길 때마다 다시 받지 않게 한다(28·56·84).
  int _horizonDays(DateTime today, DateTime gridLast) {
    final days = gridLast.difference(today).inDays;
    final steps = (days / 28).ceil().clamp(1, kWebPlanMaxDays ~/ 28);
    return steps * 28;
  }

  DateTime _defaultSelection(DateTime month, DateTime today) =>
      today.year == month.year && today.month == month.month ? today : DateTime(month.year, month.month, 1);

  void _goMonth(DateTime today, int delta) {
    final m = _month ?? DateTime(today.year, today.month, 1);
    if (delta > 0 && !_canGoNext(today, m)) return;
    final next = DateTime(m.year, m.month + delta, 1);
    setState(() {
      _month = next;
      _selected = _defaultSelection(next, today);
    });
  }

  void _goThisMonth(DateTime today) => setState(() {
    _month = DateTime(today.year, today.month, 1);
    _selected = today;
  });

  /// 프로그램 회차 하나를 [to] 날로 옮긴다(서버 plan-move). 되돌리기는 이전 상태(옮긴 적 있으면 그 날짜, 없으면 원래대로).
  Future<void> _moveProgram(WebPlanEntry e, DateTime to, DateTime today) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final inst = e.instance;
    final planned = e.planned;
    if (inst == null || planned == null || dayKey(to) == dayKey(e.date)) return;
    if (to.isBefore(today)) {
      messenger.showSnackBar(SnackBar(content: Text(l.webPlanMovePast)));
      return;
    }
    final repo = ref.read(programRepositoryProvider);
    final wasMoved = e.moved;
    final before = e.date;
    try {
      await repo.movePlanDate(inst.id, planned.planSeq, to);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.schedActionError)));
      return;
    }
    ref.invalidate(webInstancePlansProvider);
    if (!mounted) return;
    setState(() => _selected = to);
    showUndoSnack(
      messenger,
      l,
      message: l.webPlanMoved('${to.month}/${to.day}'),
      onUndo: () async {
        if (wasMoved) {
          await repo.movePlanDate(inst.id, planned.planSeq, before);
        } else {
          await repo.clearPlanDate(inst.id, planned.planSeq);
        }
        ref.invalidate(webInstancePlansProvider);
      },
    );
  }

  /// 옮긴 회차를 원래 날짜로 되돌린다.
  Future<void> _restoreProgram(WebPlanEntry e) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final inst = e.instance;
    final planned = e.planned;
    if (inst == null || planned == null || !e.moved) return;
    final repo = ref.read(programRepositoryProvider);
    final moved = e.date;
    try {
      await repo.clearPlanDate(inst.id, planned.planSeq);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.schedActionError)));
      return;
    }
    ref.invalidate(webInstancePlansProvider);
    if (!mounted) return;
    showUndoSnack(
      messenger,
      l,
      message: l.webPlanMoveRestored,
      onUndo: () async {
        await repo.movePlanDate(inst.id, planned.planSeq, moved);
        ref.invalidate(webInstancePlansProvider);
      },
    );
  }

  Future<void> _move(WebPlanEntry e, DateTime to) async {
    if (e.isProgram) return _moveProgram(e, to, ref.read(webTodayProvider));
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final w = e.scheduled?.workout;
    if (w == null) return;
    final repo = ref.read(scheduledWorkoutRepositoryProvider);
    final old = w.plannedDate;
    final key = dayKey(to);
    if (key == old) return;
    try {
      await repo.upsert(w.copyWith(plannedDate: key));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.schedActionError)));
      return;
    }
    if (!mounted) return;
    setState(() => _selected = to);
    showUndoSnack(
      messenger,
      l,
      message: l.webPlanMoved('${to.month}/${to.day}'),
      onUndo: () => repo.upsert(w.copyWith(plannedDate: old)),
    );
  }

  Future<void> _pickDate(WebPlanEntry e, DateTime today) async {
    final cur = e.date;
    final program = e.isProgram; // 프로그램 회차는 오늘부터 1년 안(서버 범위)
    final first = program ? today : DateTime(today.year - 1, 1, 1);
    final last = program ? today.add(const Duration(days: 365)) : DateTime(today.year + 2, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: cur.isBefore(first) ? first : (cur.isAfter(last) ? last : cur),
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) await _move(e, dateOnly(picked));
  }

  Future<void> _skipProgram(WebPlanEntry e) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final inst = e.instance!;
    final fixed = inst.skipPolicy == SkipPolicy.FIXED_DATE;
    final ok = await confirmAction(
      context,
      title: l.instanceSkipConfirmTitle,
      body: fixed ? l.instanceSkipConfirmFixed(e.dayName) : l.instanceSkipConfirmShift(e.dayName),
      action: l.webPlanSkip,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(programRepositoryProvider).skip(inst.id, e.planned!.planSeq);
      await ref.read(planCacheProvider).refresh(instanceId: inst.id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.schedActionError)));
      return;
    }
    ref.invalidate(webInstancePlansProvider);
    messenger.showSnackBar(SnackBar(content: Text(l.webPlanSkipped)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final today = ref.watch(webTodayProvider);
    final month = _month ?? DateTime(today.year, today.month, 1);
    final selected = _selected ?? _defaultSelection(month, today);
    final grid = monthGrid(month.year, month.month);
    final range = (from: dayKey(grid.first), to: dayKey(grid.last));

    final plansAsync = ref.watch(webInstancePlansProvider(_horizonDays(today, grid.last)));
    final plans = plansAsync.value ?? _lastPlans;
    if (plansAsync.hasValue) _lastPlans = plansAsync.value!;
    final views = ref.watch(scheduledViewsProvider(range));
    final sessions =
        ref.watch(calendarRangeProvider((first: grid.first, last: grid.last))).value ?? const <DateTime, List<SessionSummary>>{};
    final names = WebNames(ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{});

    final entries = [
      for (final e in programEntries(plans, today))
        if (!e.date.isBefore(grid.first) && !e.date.isAfter(grid.last)) e,
      ...scheduledEntries(views),
    ];
    final byDay = entriesByDay(entries);
    final linked = <String>{
      for (final e in entries)
        if (e.scheduled?.sessionId != null) e.scheduled!.sessionId!,
    };
    // 계획에 연결되지 않은 끝난 세션(날짜별).
    final freeSessions = <DateTime, List<SessionSummary>>{
      for (final kv in sessions.entries) kv.key: [for (final s in kv.value) if (!linked.contains(s.id)) s],
    };

    final monthPlanned = entries.where((e) {
      if (e.date.year != month.year || e.date.month != month.month) return false;
      return e.status != ScheduledStatus.SKIPPED;
    }).length;

    final header = WebPageHeader(
      title: l.webPlanTitle,
      subtitle: l.webPlanSubtitle(l.webPlanMonth(month.year, month.month), monthPlanned),
      actions: [
        IconButton.outlined(
          key: const Key('web-plan-prev'),
          tooltip: l.webPlanPrevMonth,
          onPressed: () => _goMonth(today, -1),
          icon: const Icon(Icons.chevron_left),
        ),
        OutlinedButton(key: const Key('web-plan-today'), onPressed: () => _goThisMonth(today), child: Text(l.webPlanThisMonth)),
        IconButton.outlined(
          key: const Key('web-plan-next'),
          tooltip: _canGoNext(today, month) ? l.webPlanNextMonth : l.webPlanMoveRangeHint,
          onPressed: _canGoNext(today, month) ? () => _goMonth(today, 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
        FilledButton(
          key: const Key('web-plan-add'),
          onPressed: () => context.push('${Routes.scheduledNew}?date=${dayKey(selected)}'),
          child: Text(l.webPlanAdd),
        ),
      ],
    );

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plansAsync.hasError) ...[
          WebErrorLine(
            text: l.webPlanError,
            retryLabel: l.commonRetry,
            onRetry: () => ref.invalidate(webInstancePlansProvider),
          ),
          const SizedBox(height: 12),
        ],
        WebCard(
          title: l.webPlanMonth(month.year, month.month),
          subtitle: l.webPlanMoveDragHint,
          child: _MonthGrid(
            grid: grid,
            month: month,
            today: today,
            selected: selected,
            byDay: byDay,
            freeSessions: freeSessions,
            names: names,
            onSelect: (d) => setState(() => _selected = d),
            onDrop: _move,
          ),
        ),
      ],
    );

    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DayPanel(
          date: selected,
          today: today,
          entries: byDay[selected] ?? const [],
          sessions: freeSessions[selected] ?? const [],
          names: names,
          onMove: (e) => _pickDate(e, today),
          onRestore: _restoreProgram,
          onSkipProgram: _skipProgram,
        ),
        const SizedBox(height: 16),
        _ProgressCard(plans: plans, entries: programEntries(plans, today), today: today),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, const SizedBox(height: 16), WebTwoColumn(left: left, right: right, leftFlex: 1.5)],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 월 달력

String _shortName(String title) => title.length > 10 ? title.split(' ').first : title;

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.grid,
    required this.month,
    required this.today,
    required this.selected,
    required this.byDay,
    required this.freeSessions,
    required this.names,
    required this.onSelect,
    required this.onDrop,
  });
  final List<DateTime> grid;
  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<DateTime, List<WebPlanEntry>> byDay;
  final Map<DateTime, List<SessionSummary>> freeSessions;
  final WebNames names;
  final ValueChanged<DateTime> onSelect;
  final Future<void> Function(WebPlanEntry, DateTime) onDrop;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 520;
        return Column(
          children: [
            Row(
              children: [
                for (final d in grid.take(7))
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        weekdayName(l, d),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2),
                      ),
                    ),
                  ),
              ],
            ),
            for (var r = 0; r < 6; r++)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var k = 0; k < 7; k++)
                    Expanded(
                      child: _DayCell(
                        date: grid[r * 7 + k],
                        inMonth: grid[r * 7 + k].month == month.month,
                        isToday: grid[r * 7 + k] == today,
                        isPast: grid[r * 7 + k].isBefore(today),
                        isSelected: grid[r * 7 + k] == selected,
                        wide: wide,
                        entries: byDay[grid[r * 7 + k]] ?? const [],
                        doneCount: (freeSessions[grid[r * 7 + k]] ?? const []).length,
                        names: names,
                        onSelect: onSelect,
                        onDrop: onDrop,
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.inMonth,
    required this.isToday,
    required this.isPast,
    required this.isSelected,
    required this.wide,
    required this.entries,
    required this.doneCount,
    required this.names,
    required this.onSelect,
    required this.onDrop,
  });
  final DateTime date;
  final bool inMonth;
  final bool isToday;

  /// 오늘 이전 칸(프로그램 회차는 여기로 옮길 수 없다).
  final bool isPast;
  final bool isSelected;
  final bool wide;
  final List<WebPlanEntry> entries;
  final int doneCount;
  final WebNames names;
  final ValueChanged<DateTime> onSelect;
  final Future<void> Function(WebPlanEntry, DateTime) onDrop;

  // 예정 운동은 아직 안 한 것, 프로그램 회차는 계획에 남은 것(끝낸 회차는 계획에서 빠진다)을 끌 수 있다.
  bool _draggable(WebPlanEntry e) => e.isProgram || e.scheduled?.status == ScheduledStatus.PLANNED;

  Widget _chip(BuildContext context, WebPlanEntry e) {
    final String text;
    if (e.isProgram) {
      final first = e.mainLines.isEmpty ? null : names.of(context, e.mainLines.first);
      text = first == null ? _shortName(e.title) : '${_shortName(e.title)} $first';
    } else {
      text = e.title;
    }
    final skipped = e.status == ScheduledStatus.SKIPPED;
    final done = e.status == ScheduledStatus.DONE;
    final l = AppLocalizations.of(context);
    final chip = SizedBox(
      width: double.infinity,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Tooltip(
          message: e.moved ? l.webPlanMoveMovedChip : '',
          child: WebChip(
            e.moved ? '↪ $text' : text,
            tone: done ? WebTone.green : (e.isDeload ? WebTone.amber : (e.isProgram ? WebTone.green : WebTone.ai)),
            dashed: e.estimated || skipped,
          ),
        ),
      ),
    );
    if (!_draggable(e)) return chip;
    return Draggable<WebPlanEntry>(
      key: Key('web-plan-drag-${e.id}'),
      data: e,
      feedback: Material(color: Colors.transparent, child: WebChip(text, tone: WebTone.ai)),
      childWhenDragging: Opacity(opacity: 0.35, child: chip),
      child: chip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final shown = entries.take(2).toList();
    final more = entries.length - shown.length;

    Widget content;
    if (wide) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in shown) Padding(padding: const EdgeInsets.only(top: 2), child: _chip(context, e)),
          if (more > 0) Padding(padding: const EdgeInsets.only(top: 2), child: Text(l.webPlanMore(more), style: TextStyle(fontSize: 11, color: c.fg2))),
          if (doneCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(
                width: double.infinity,
                child: Align(alignment: Alignment.centerLeft, child: WebChip(l.webPlanDoneChip(doneCount), tone: WebTone.green)),
              ),
            ),
        ],
      );
    } else {
      // 좁은 화면: 칩 대신 색 점.
      final dots = <Color>[
        for (final e in entries.take(3))
          e.status == ScheduledStatus.DONE ? c.accent : (e.isProgram ? (e.isDeload ? c.pr : c.accent) : c.ai),
        if (doneCount > 0) c.accentStrong,
      ];
      content = Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Wrap(
          spacing: 3,
          runSpacing: 3,
          children: [for (final col in dots) Container(width: 6, height: 6, decoration: BoxDecoration(color: col, shape: BoxShape.circle))],
        ),
      );
    }

    final cell = DragTarget<WebPlanEntry>(
      onWillAcceptWithDetails: (d) => dayKey(d.data.date) != dayKey(date) && !(d.data.isProgram && isPast),
      onAcceptWithDetails: (d) => onDrop(d.data, date),
      builder: (context, cand, _) {
        final hot = cand.isNotEmpty;
        return Material(
          color: hot ? c.accentSoft : (inMonth ? Colors.transparent : c.surface2.withValues(alpha: 0.5)),
          child: InkWell(
            key: Key('web-plan-cell-${dayKey(date)}'),
            onTap: () => onSelect(date),
            child: Container(
              constraints: BoxConstraints(minHeight: wide ? 96 : 52),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                border: Border.all(color: isSelected ? c.accent : c.line.withValues(alpha: 0.6), width: isSelected ? 2 : 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: isToday ? const EdgeInsets.symmetric(horizontal: 6) : null,
                    decoration: isToday ? BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(8)) : null,
                    child: Text(
                      '${date.day}',
                      style: AppNum.style(
                        context,
                        14,
                        weight: isToday ? FontWeight.w700 : FontWeight.w500,
                        color: isToday ? c.onAccent : (inMonth ? c.fg : c.fg2.withValues(alpha: 0.6)),
                      ),
                    ),
                  ),
                  content,
                ],
              ),
            ),
          ),
        );
      },
    );
    return cell;
  }
}

// ---------------------------------------------------------------- 고른 날 상세

class _DayPanel extends ConsumerWidget {
  const _DayPanel({
    required this.date,
    required this.today,
    required this.entries,
    required this.sessions,
    required this.names,
    required this.onMove,
    required this.onRestore,
    required this.onSkipProgram,
  });
  final DateTime date;
  final DateTime today;
  final List<WebPlanEntry> entries;
  final List<SessionSummary> sessions;
  final WebNames names;
  final void Function(WebPlanEntry) onMove;
  final Future<void> Function(WebPlanEntry) onRestore;
  final Future<void> Function(WebPlanEntry) onSkipProgram;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final empty = entries.isEmpty && sessions.isEmpty;
    return WebCard(
      title: l.webPlanDayTitle(date.month, date.day, weekdayName(l, date)),
      trailing: date == today ? WebChip(l.webWeekStatusToday, tone: WebTone.green) : null,
      child: Column(
        key: Key('web-plan-panel-${dayKey(date)}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (empty) Text(l.webPlanNothing, key: const Key('web-plan-nothing'), style: TextStyle(color: c.fg2)),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const Divider(height: 24),
            _EntryBlock(entry: entries[i], names: names, onMove: onMove, onRestore: onRestore, onSkipProgram: onSkipProgram),
          ],
          for (final s in sessions) ...[
            if (entries.isNotEmpty || s != sessions.first) const Divider(height: 24),
            Row(
              key: Key('web-plan-session-${s.id}'),
              children: [
                WebChip(l.webWeekStatusDone, tone: WebTone.green),
                const SizedBox(width: 8),
                Expanded(child: Text(l.webWeekSessionSummary(s.exerciseCount, s.setCount))),
                TextButton(onPressed: () => context.push(Routes.sessionDetail(s.id)), child: Text(l.webPlanViewRecord)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EntryBlock extends ConsumerWidget {
  const _EntryBlock({
    required this.entry,
    required this.names,
    required this.onMove,
    required this.onRestore,
    required this.onSkipProgram,
  });
  final WebPlanEntry entry;
  final WebNames names;
  final void Function(WebPlanEntry) onMove;
  final Future<void> Function(WebPlanEntry) onRestore;
  final Future<void> Function(WebPlanEntry) onSkipProgram;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final e = entry;
    final status = e.status;
    final (label, tone) = switch (status) {
      ScheduledStatus.DONE => (l.webWeekStatusDone, WebTone.green),
      ScheduledStatus.SKIPPED => (l.webWeekStatusSkipped, WebTone.neutral),
      ScheduledStatus.IN_PROGRESS => (l.webWeekStatusToday, WebTone.green),
      _ => (l.webWeekStatusPlanned, WebTone.neutral),
    };
    final title = e.isProgram ? '${e.title} · ${e.dayName}' : e.title;

    final actions = <Widget>[];
    final sv = e.scheduled;
    if (sv != null) {
      if (status == ScheduledStatus.PLANNED || status == ScheduledStatus.SKIPPED) {
        actions.add(OutlinedButton(
          key: Key('web-plan-edit-${e.id}'),
          onPressed: () => runScheduledAction(context, ref, sv, ScheduledMenuAction.edit),
          child: Text(l.webPlanEdit),
        ));
      }
      if (status == ScheduledStatus.PLANNED) {
        actions.add(OutlinedButton(
          key: Key('web-plan-move-${e.id}'),
          onPressed: () => onMove(e),
          child: Text(l.webPlanMoveDay),
        ));
        actions.add(OutlinedButton(
          key: Key('web-plan-skip-${e.id}'),
          onPressed: () => runScheduledAction(context, ref, sv, ScheduledMenuAction.skip),
          child: Text(l.webPlanSkip),
        ));
      }
      if (status == ScheduledStatus.SKIPPED) {
        actions.add(OutlinedButton(
          key: Key('web-plan-unskip-${e.id}'),
          onPressed: () => runScheduledAction(context, ref, sv, ScheduledMenuAction.unskip),
          child: Text(l.webPlanUnskip),
        ));
      }
      if (status == ScheduledStatus.DONE && sv.sessionId != null) {
        actions.add(OutlinedButton(
          onPressed: () => context.push(Routes.sessionDetail(sv.sessionId!)),
          child: Text(l.webPlanViewRecord),
        ));
      }
    } else if (e.isProgram) {
      // 서버의 skip은 "다음 회차"만 건너뛴다.
      final nextSeq = (e.instance!.state.seq ?? 0) + 1;
      if (e.planned!.planSeq == nextSeq) {
        actions.add(OutlinedButton(
          key: Key('web-plan-skip-${e.id}'),
          onPressed: () => onSkipProgram(e),
          child: Text(l.webPlanSkip),
        ));
      }
      actions.add(OutlinedButton(
        key: Key('web-plan-move-${e.id}'),
        onPressed: () => onMove(e),
        child: Text(l.webPlanMoveDay),
      ));
      if (e.moved) {
        actions.add(OutlinedButton(
          key: Key('web-plan-restore-${e.id}'),
          onPressed: () => onRestore(e),
          child: Text(l.webPlanMoveRestore),
        ));
      }
      actions.add(OutlinedButton(
        key: Key('web-plan-edit-program-${e.instance!.id}'),
        onPressed: () => context.push(Routes.programEditorFor(instanceId: e.instance!.id)),
        child: Text(l.webPlanEditProgram),
      ));
    }

    return Column(
      key: Key('web-plan-entry-${e.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            WebChip(label, tone: tone),
            if (e.estimated) WebChip(l.webWeekStatusEstimated, dashed: true),
            if (e.moved) WebChip(l.webPlanMoveMovedChip, key: Key('web-plan-moved-${e.id}'), tone: WebTone.amber),
          ],
        ),
        if (e.moved && e.planned?.originalDate != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l.webPlanMoveOriginal('${e.planned!.originalDate!.month}/${e.planned!.originalDate!.day}'),
              key: Key('web-plan-original-${e.id}'),
              style: TextStyle(fontSize: 12, color: c.fg2),
            ),
          ),
        if (e.estimated)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l.webPlanEstimatedNote, style: TextStyle(fontSize: 12, color: c.fg2)),
          ),
        const SizedBox(height: 8),
        for (final ln in e.lines) _LineRow(line: ln, names: names),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ],
    );
  }
}

class _LineRow extends ConsumerWidget {
  const _LineRow({required this.line, required this.names});
  final WebExerciseLine line;
  final WebNames names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = ref.watch(exerciseUnitProvider(line.exerciseId));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              names.of(context, line),
              style: TextStyle(fontWeight: line.accessory ? FontWeight.w400 : FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(webLineSummary(l, line, unit), style: AppNum.table(context, color: c.fg2)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 프로그램 진행

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.plans, required this.entries, required this.today});
  final List<WebInstancePlan> plans;
  final List<WebPlanEntry> entries;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final deload = (entries.where((e) => e.isDeload && !e.date.isBefore(today)).toList()..sort((a, b) => a.date.compareTo(b.date)))
        .firstOrNull;

    return WebCard(
      title: l.webPlanProgressTitle,
      child: plans.isEmpty
          ? Column(
              key: const Key('web-plan-progress-empty'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.webPlanProgressEmpty, style: TextStyle(color: c.fg2)),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('web-plan-progress-button'),
                  onPressed: () => context.go(Routes.programs),
                  child: Text(l.webPlanProgressButton),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in plans) _ProgressRow(instance: p.instance),
                if (deload != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      l.webPlanDeloadNext('${deload.date.month}/${deload.date.day}'),
                      key: const Key('web-plan-deload'),
                      style: TextStyle(color: c.fg2),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.instance});
  final Instance instance;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final total = instance.totalWeeks;
    final done = instance.weeksDone;
    final current = total == null ? done + 1 : (done + 1).clamp(1, total);
    final label = total == null ? l.webPlanProgressOpen(current) : l.webPlanProgressWeeks(current, total);
    return Padding(
      key: Key('web-plan-progress-${instance.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text(instance.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: total == null || total == 0 ? 0 : (done / total).clamp(0.0, 1.0),
                minHeight: 8,
                color: c.accent,
                backgroundColor: c.surface3,
              ),
            ),
          ),
          SizedBox(width: 72, child: Text(label, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}
