// B3 소유. STA-1 히스토리: 끝난 세션을 월별로 묶어 보여주고, 아래로 스크롤하면 더 불러온다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show GymLocation;
import '../../core/api/dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/row_menu.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart' show noLocationFilter;
import '../locations/locations_logic.dart' show locationsProvider;
import 'session_location_label.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/session_controller.dart'
    show exerciseMapProvider, sessionByIdProvider;
import '../session/session_detail_page.dart' show confirmDeleteSession;
import '../session/session_format.dart';
import '../exercise_picker/exercise_labels.dart';
import '../records/pr_tag.dart';
import '../source_badge/source_badge.dart';
import '../sync_status/sync_status_indicator.dart';
import '../calendar/calendar_providers.dart';
import '../../core/clock.dart';
import '../calendar/calendar_cells.dart';
import '../calendar/calendar_logic.dart';
import '../calendar/calendar_plan_providers.dart';
import '../calendar/history_calendar_header.dart';
import '../scheduled/scheduled_providers.dart';
import 'history_summary_card.dart';

const historyPageSize = 20;

/// 지금 불러올 최대 개수. 끝까지 스크롤하면 [historyPageSize]씩 늘린다.
class HistoryLimit extends Notifier<int> {
  @override
  int build() => historyPageSize;
  void more() => state += historyPageSize;
}

final historyLimitProvider = NotifierProvider.autoDispose<HistoryLimit, int>(
  HistoryLimit.new,
);

/// 장소 필터: null = 전체, [noLocationFilter] = 장소 없음, 그 밖 = 그 장소 id. 기기 로컬 DB로 거르므로 오프라인에서도 된다.
class HistoryLocationFilter extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? v) => state = v;
}

final historyLocationFilterProvider = NotifierProvider.autoDispose<HistoryLocationFilter, String?>(
  HistoryLocationFilter.new,
);

final historySessionsProvider =
    StreamProvider.autoDispose<List<SessionSummary>>((ref) {
      final limit = ref.watch(historyLimitProvider);
      final filter = ref.watch(historyLocationFilterProvider);
      return ref
          .watch(sessionRepositoryProvider)
          .watchRecentSessions(limit: limit, locationFilter: filter);
    });

/// 기록 목록 위 장소 필터 칩(전체 / 장소들 / 장소 없음). 장소가 하나도 없으면 그리지 않는다.
class HistoryLocationFilterBar extends ConsumerWidget {
  const HistoryLocationFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final sel = ref.watch(historyLocationFilterProvider);
    void pick(String? v) => ref.read(historyLocationFilterProvider.notifier).set(v);
    Widget chip(Key key, String label, String? value) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: key,
        label: Text(label),
        selected: sel == value,
        onSelected: (_) => pick(value),
      ),
    );
    return SingleChildScrollView(
      key: const Key('history-location-filter'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          chip(const Key('hist-loc-all'), l.histLocFilterAll, null),
          for (final loc in all) chip(Key('hist-loc-${loc.id}'), loc.name, loc.id),
          chip(const Key('hist-loc-none'), l.histLocFilterNone, noLocationFilter),
        ],
      ),
    );
  }
}

/// 월 머리글과 세션을 한 줄로 늘어놓은 목록 항목.
sealed class HistoryItem {}

class HistoryMonthHeader extends HistoryItem {
  HistoryMonthHeader(
    this.year,
    this.month, {
    this.count = 0,
    this.volumeKg = 0,
  });
  final int year;
  final int month;

  /// 불러온 범위 안에서 이 달의 끝난 세션 수와 볼륨 합.
  int count;
  double volumeKg;
}

class HistorySessionItem extends HistoryItem {
  HistorySessionItem(this.summary);
  final SessionSummary summary;
}

/// 진행 중 세션은 빼고, 세션 시간대 기준 시작 날짜의 월로 묶는다. 입력은 최신순이라고 본다.
List<HistoryItem> groupByMonth(List<SessionSummary> sessions) {
  final out = <HistoryItem>[];
  int? lastKey;
  HistoryMonthHeader? head;
  for (final s in sessions) {
    if (s.endedAt == null) continue;
    final local = sessionLocalTime(s.startedAt, s.tz);
    final key = local.year * 100 + local.month;
    if (key != lastKey) {
      head = HistoryMonthHeader(local.year, local.month);
      out.add(head);
      lastKey = key;
    }
    head!
      ..count += 1
      ..volumeKg += s.totalVolumeKg;
    out.add(HistorySessionItem(s));
  }
  return out;
}

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _scroll = ScrollController();
  bool _expanded = false;
  DateTime? _anchor; // 주: 보는 주의 아무 날 / 월: 그 달 1일. null이면 오늘 기준.
  DateTime? _selected; // 고른 날(목록을 이 날로 거른다)

  DateTime get _today => dateOnly(ref.read(clockProvider)().toLocal());

  void _toggleCalendar() => setState(() {
    final a = _anchor ?? _today;
    if (_expanded) {
      // 접을 때: 고른 날이 그 달이면 그 주, 아니면 오늘(그 달이면)/1일 주.
      final sel = _selected;
      final t = _today;
      _anchor = (sel != null && sel.year == a.year && sel.month == a.month)
          ? sel
          : (t.year == a.year && t.month == a.month
                ? t
                : DateTime(a.year, a.month));
    } else {
      _anchor = DateTime(a.year, a.month);
    }
    _expanded = !_expanded;
  });

  void _shift(int delta) => setState(() {
    final a = _anchor ?? _today;
    _anchor = _expanded
        ? DateTime(a.year, a.month + delta)
        : DateTime(a.year, a.month, a.day + 7 * delta);
  });

  void _select(DateTime d) => setState(() {
    _selected = _selected == d ? null : d;
    if (_expanded && d.month != (_anchor ?? _today).month) {
      _anchor = DateTime(d.year, d.month);
    }
  });

  /// 홈의 주간 띠를 눌러 들어오면 달력으로 연다.
  void _consumeCalendarRequest() {
    if (!ref.read(historyCalendarRequestProvider)) return;
    _expanded = true;
    // 날짜를 눌러 들어왔으면 그 날짜를 고른 상태로(다른 날 일정과 헷갈리지 않게).
    final day = ref.read(historyCalendarRequestProvider.notifier).day;
    if (day != null) {
      _selected = dateOnly(day);
      _anchor = DateTime(day.year, day.month);
    }
    Future.microtask(() {
      if (mounted) ref.read(historyCalendarRequestProvider.notifier).clear();
    });
  }

  @override
  void initState() {
    super.initState();
    _consumeCalendarRequest();
    _scroll.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) _loadMore();
  }

  /// 지난번 요청한 개수만큼 다 채워 받았을 때만 더 요청한다(더 없으면 멈춤).
  void _loadMore() {
    final list = ref.read(historySessionsProvider).value;
    final limit = ref.read(historyLimitProvider);
    if (list != null && list.length >= limit) {
      ref.read(historyLimitProvider.notifier).more();
    }
  }

  Future<void> _openRecords() async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id != null && mounted) context.push(Routes.exerciseRecords(id));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.listen<bool>(historyCalendarRequestProvider, (_, v) {
      if (v) setState(_consumeCalendarRequest);
    });
    final async = ref.watch(historySessionsProvider);
    const unit = WeightUnit.KG; // 기록 요약은 여러 운동의 합이라 kg
    final list = async.value;

    final l10n = l;
    final sel = _selected;
    final header = HistoryCalendarHeader(
      expanded: _expanded,
      anchor:
          _anchor ?? (_expanded ? DateTime(_today.year, _today.month) : _today),
      selected: sel,
      onToggle: _toggleCalendar,
      onShift: _shift,
      onSelect: _select,
    );

    Widget monthHeader(HistoryMonthHeader h) => Padding(
      key: Key('month-${h.year}-${h.month}'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(
            child: Text(
              l10n.historyMonth(h.year, h.month),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              l10n.histMonthStats(h.count, _volumeText(h.volumeKg, unit)),
              key: Key('month-stats-${h.year}-${h.month}'),
              style: TextStyle(fontSize: 13, color: AppColors.of(context).fg2),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    final slivers = <Widget>[
      const SliverToBoxAdapter(child: HistorySummaryCard()),
      SliverToBoxAdapter(child: header),
      const SliverToBoxAdapter(child: HistoryLocationFilterBar()),
    ];
    if (sel != null) {
      // 고른 날: 그날의 예정 운동 + 그날의 세션(불러온 범위와 무관하게 날짜로 조회).
      final byDay =
          ref.watch(calendarRangeProvider((first: sel, last: sel))).value ??
          const <DateTime, List<SessionSummary>>{};
      final daySessions = byDay[sel] ?? const <SessionSummary>[];
      final daySched = ref
          .watch(scheduledViewsProvider((from: dayKey(sel), to: dayKey(sel))))
          .where((v) => v.workout.plannedDate == dayKey(sel))
          .toList();
      final c = AppColors.of(context);
      final dayPlans =
          ref.watch(plannedProgramSessionsProvider((first: sel, last: sel)))[sel] ??
          const <DatedPlan>[];
      if (daySched.isNotEmpty || dayPlans.isNotEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                l10n.calendarScheduledHeading,
                key: const Key('cal-sched-heading'),
                style: TextStyle(fontSize: 12, color: c.fg2),
              ),
            ),
          ),
        );
        slivers.add(
          SliverList.list(
            children: [
              for (final d in dayPlans)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: DayPlanTile(item: d),
                ),
              for (final v in daySched)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: DayScheduledTile(view: v, todayKey: dayKey(_today)),
                ),
            ],
          ),
        );
      }
      if (daySessions.isEmpty && daySched.isEmpty && dayPlans.isEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  l10n.calendarEmptyDay,
                  key: const Key('cal-empty'),
                  style: TextStyle(color: c.fg2),
                ),
              ),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverList.builder(
            itemCount: daySessions.length,
            itemBuilder: (context, i) =>
                _SessionTile(summary: daySessions[i], unit: unit),
          ),
        );
      }
    } else if (list == null) {
      slivers.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: async.hasError
              ? Center(child: Text(l10n.historyLoadFailed))
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    } else {
      final items = groupByMonth(list);
      if (items.isEmpty && list.length < ref.watch(historyLimitProvider)) {
        slivers.add(
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(l10n.historyEmpty, key: const Key('history-empty')),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, i) => switch (items[i]) {
              HistoryMonthHeader h => monthHeader(h),
              HistorySessionItem s => _SessionTile(
                summary: s.summary,
                unit: unit,
              ),
            },
          ),
        );
        // 첫 화면이 짧아 스크롤이 안 생기는 경우에도 더 불러온다.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _scroll.hasClients &&
              _scroll.position.maxScrollExtent <= 0) {
            _loadMore();
          }
        });
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l.historyTitle),
        actions: const [SyncStatusIndicator(), SizedBox(width: 8)],
      ),
      body: Column(
        children: [
          ListTile(
            key: const Key('history-records'),
            minTileHeight: 56,
            leading: Icon(
              Icons.emoji_events_outlined,
              color: AppColors.of(context).pr,
            ),
            title: Text(l.historyExerciseRecords),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openRecords,
          ),
          Divider(height: 1, color: AppColors.of(context).line),
          Expanded(
            child: CustomScrollView(
              key: const Key('history-list'),
              controller: _scroll,
              slivers: slivers,
            ),
          ),
        ],
      ),
    );
  }
}

/// "71,300kg" 꼴(천 단위 쉼표, 단위 붙여 쓰기).
String _volumeText(double kg, WeightUnit unit) =>
    '${NumberFormat('#,###').format(Units.toDisplay(kg, unit).round())}${unit == WeightUnit.KG ? 'kg' : 'lb'}';

/// 활성 프로그램 인스턴스 id → 이름. 계획 캐시가 없거나 실패해도 빈 맵.
final _instanceNamesProvider = StreamProvider.autoDispose<Map<String, String>>((
  ref,
) {
  try {
    return ref
        .watch(planCacheProvider)
        .watchActive()
        .map((l) => {for (final p in l) p.instance.id: p.instance.name})
        .handleError((_) {});
  } catch (_) {
    return const Stream.empty();
  }
});

class _SessionTile extends ConsumerWidget {
  const _SessionTile({required this.summary, required this.unit});
  final SessionSummary summary;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final s = summary;
    final local = sessionLocalTime(s.startedAt, s.tz);
    // 요약에는 프로그램 정보가 없어 세션 상세를 읽어 회차·종목을 확인한다.
    final full = ref.watch(sessionByIdProvider(s.id)).value;
    final exMap =
        ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final names =
        ref.watch(_instanceNamesProvider).value ?? const <String, String>{};
    final prCount = ref.watch(sessionPrCountsProvider).value?[s.id] ?? 0;

    String? badge;
    if (full != null && full.isProgram) {
      final name = names[full.programInstanceId];
      badge = full.planDayKey == null
          ? (name ?? l.historyProgram)
          : (full.planSeq == null
                ? (name == null
                      ? full.planDayKey!
                      : '$name · ${full.planDayKey}')
                : (name == null
                      ? l.historyPlanBadge(full.planDayKey!, full.planSeq!)
                      : l.histPlanLine(name, full.planDayKey!, full.planSeq!)));
    }
    final exNames = <String>[
      if (full != null)
        for (final se in full.exercises)
          if (exMap[se.exerciseId] != null)
            exerciseDisplayName(context, exMap[se.exerciseId]!),
    ];
    final exLine = exNames.isEmpty
        ? l.historySummary(
            s.exerciseCount,
            s.setCount,
            formatVolume(s.totalVolumeKg, unit),
          )
        : exNames.length <= 2
        ? exNames.join(' · ')
        : '${exNames.take(2).join(' · ')} ${l.histMore(exNames.length - 2)}';
    final days = l.histWeekdays.split(',');
    final weekday = days[(local.weekday - 1) % days.length];
    final vol = NumberFormat('#,###')
        .format(Units.toDisplay(s.totalVolumeKg, unit).round());
    final unitText = unit == WeightUnit.KG ? 'kg' : 'lb';
    void edit() => context.push(Routes.sessionEdit(s.id));

    return InkWell(
      key: Key('history-${s.id}'),
      onTap: () => context.push(Routes.sessionDetail(s.id)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44),
                child: Column(
                  children: [
                    Text(
                      '${local.day}',
                      key: Key('history-day-${s.id}'),
                      style: AppNum.style(context, 28, weight: FontWeight.w700),
                    ),
                    Text(weekday, style: TextStyle(fontSize: 12, color: c.fg2)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (badge != null)
                      Text(
                        badge,
                        key: Key('badge-${s.id}'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        l.histFreeWorkout,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      exLine,
                      style: TextStyle(fontSize: 13, color: c.fg2),
                      overflow: TextOverflow.ellipsis,
                    ),
                    SessionLocationLine(
                      locationId: s.locationId ?? full?.locationId,
                      serverName: s.locationName ?? full?.locationName,
                      serverDeleted: s.locationDeleted || (full?.locationDeleted ?? false),
                    ),
                    if (full != null && full.isFromAi)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: SourceBadge(
                            key: Key('source-${s.id}'),
                            source: full.source,
                            importBatchId: full.importBatchId,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // 큰 글씨에서도 한 줄이 넘치지 않게 볼륨 칸은 줄어든다.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        vol,
                        key: Key('history-volume-${s.id}'),
                        style: AppNum.medium(context),
                      ),
                      Text(
                        unitText,
                        style: TextStyle(fontSize: 12, color: c.fg2),
                      ),
                      if (prCount > 0)
                        KeyedSubtree(
                          key: Key('history-pr-${s.id}'),
                          child: PrTag(count: prCount),
                        ),
                    ],
                  ),
                ),
              ),
              RowMenu<String>(
                key: Key('menu-${s.id}'),
                tooltip: l.historyMenu,
                items: [
                  RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('menu-edit-${s.id}')),
                  RowMenuItem(
                    value: 'delete',
                    label: l.commonDelete,
                    destructive: true,
                    key: Key('menu-delete-${s.id}'),
                  ),
                ],
                onSelected: (v) {
                  if (v == 'edit') {
                    edit();
                  } else {
                    confirmDeleteSession(context, ref, sessionId: s.id, startedAt: s.startedAt, tz: s.tz);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
