// 웹 기록 화면. 넓으면 왼쪽 월 달력 + 오른쪽 고른 날의 세션 상세 두 칸, 좁으면 기존 목록 화면.
// 고른 날짜는 주소(/history?date=YYYY-MM-DD)에 남겨 새로 고침·링크로 같은 선택을 연다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../calendar/calendar_logic.dart';
import '../calendar/calendar_providers.dart';
import '../calendar/history_calendar_header.dart';
import '../exercise_picker/exercise_labels.dart';
import '../history/history_page.dart';
import '../session/session_controller.dart' show exerciseMapProvider, sessionByIdProvider;
import '../session/session_detail_page.dart' show confirmDeleteSession;
import '../session/session_format.dart';
import '../history/session_location_label.dart';
import '../source_badge/source_badge.dart';
import 'table/web_history_table.dart';
import 'web_mode.dart';

/// 주소의 `date` 값(YYYY-MM-DD)을 날짜로. 형식이 틀리면 null.
DateTime? parseHistoryDate(String? v) {
  if (v == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
  if (m == null) return null;
  final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return dayKey(d) == v ? d : null;
}

class WebHistoryPage extends ConsumerStatefulWidget {
  const WebHistoryPage({super.key, this.date});

  /// 주소의 date 쿼리 값.
  final String? date;

  @override
  ConsumerState<WebHistoryPage> createState() => _WebHistoryPageState();
}

class _WebHistoryPageState extends ConsumerState<WebHistoryPage> {
  DateTime? _anchor; // 보는 달의 1일
  bool _table = false; // 보기 전환: false = 지금 보기(달력+상세), true = 표

  DateTime get _today => dateOnly(ref.read(clockProvider)().toLocal());
  DateTime get _selected => parseHistoryDate(widget.date) ?? _today;

  @override
  void didUpdateWidget(WebHistoryPage old) {
    super.didUpdateWidget(old);
    // 다른 달의 날짜로 주소가 바뀌면(링크·뒤로 가기) 달력도 그 달로 옮긴다.
    if (old.date != widget.date) {
      final s = parseHistoryDate(widget.date);
      if (s != null) _anchor = DateTime(s.year, s.month);
    }
  }

  void _select(DateTime d) {
    context.go('${Routes.history}?date=${dayKey(d)}');
    if (d.month != (_anchor ?? _selected).month || d.year != (_anchor ?? _selected).year) {
      setState(() => _anchor = DateTime(d.year, d.month));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!useWideWeb(context, ref)) return const HistoryPage();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final sel = _selected;
    final anchor = _anchor ?? DateTime(sel.year, sel.month);
    final byDay =
        ref.watch(calendarRangeProvider((first: sel, last: sel))).value ?? const <DateTime, List<SessionSummary>>{};
    final sessions = byDay[sel] ?? const <SessionSummary>[];
    final body = Row(
      key: const Key('web-history-wide'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 420,
          child: ListView(
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: HistoryCalendarHeader(
                    expanded: true,
                    anchor: anchor,
                    selected: sel,
                    onToggle: () {},
                    onShift: (delta) => setState(() => _anchor = DateTime(anchor.year, anchor.month + delta)),
                    onSelect: _select,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const Key('history-records'),
                leading: Icon(Icons.emoji_events_outlined, color: c.pr),
                title: Text(l.webHistoryRecords),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final id = await context.push<String>(Routes.pickExercise);
                  if (id != null && context.mounted) context.push(Routes.exerciseRecords(id));
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: sessions.isEmpty
              ? Center(
                  child: Text(l.webHistoryEmptyDay, key: const Key('web-history-empty'), style: TextStyle(color: c.fg2)),
                )
              : ListView(
                  key: const Key('web-history-detail'),
                  children: [for (final s in sessions) WebSessionDetailPanel(summary: s)],
                ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<bool>(
            key: const Key('web-history-view'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(l.webTableViewNow, key: const Key('web-history-view-now'))),
              ButtonSegment(value: true, label: Text(l.webTableViewTable, key: const Key('web-history-view-table'))),
            ],
            selected: {_table},
            onSelectionChanged: (s) => setState(() => _table = s.first),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _table ? const WebHistoryTable() : body),
      ],
    );
  }
}

/// 세션 하나의 상세 카드(읽기). 수정·비교·삭제 버튼을 둔다.
class WebSessionDetailPanel extends ConsumerWidget {
  const WebSessionDetailPanel({super.key, required this.summary});
  final SessionSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final s = ref.watch(sessionByIdProvider(summary.id)).value;
    if (s == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final exercises = ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};
    final local = sessionLocalTime(s.startedAt, s.tz);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    formatDate(local),
                    style: AppNum.style(context, 24, weight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  key: Key('web-detail-compare-${s.id}'),
                  tooltip: l.progressCompareButton,
                  icon: const Icon(Icons.compare_arrows),
                  onPressed: () => context.push(Routes.sessionComparison(s.id)),
                ),
                IconButton(
                  key: Key('web-detail-edit-${s.id}'),
                  tooltip: l.commonEdit,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push(Routes.sessionEdit(s.id)),
                ),
                IconButton(
                  key: Key('web-detail-delete-${s.id}'),
                  tooltip: l.commonDelete,
                  icon: Icon(Icons.delete_outline, color: c.fail),
                  onPressed: () => confirmDeleteSession(context, ref, sessionId: s.id, startedAt: s.startedAt, tz: s.tz),
                ),
              ],
            ),
            Text(
              '${formatClock(local)}'
              '${s.endedAt == null ? '' : ' - ${formatClock(sessionLocalTime(s.endedAt!, s.tz))}'}'
              ' · ${l.sessionVolume(formatVolume(sessionVolumeKg(s), WeightUnit.KG))}',
              style: TextStyle(color: c.fg2),
            ),
            SessionLocationLine(
              locationId: s.locationId,
              serverName: s.locationName,
              serverDeleted: s.locationDeleted,
              fontSize: 13,
            ),
            if (s.source != null && s.source != SessionSource.APP)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SourceBadge(source: s.source, importBatchId: s.importBatchId),
              ),
            if (s.note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(s.note!)),
            const SizedBox(height: 12),
            for (final se in s.exercises) ...[
              const Divider(height: 24),
              Builder(
                builder: (_) {
                  final ex = exercises[se.exerciseId];
                  return Text(
                    ex == null ? '…' : '${exerciseDisplayName(context, ex)} · ${typeLabel(l, ex.type)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  );
                },
              ),
              if (se.note != null) Text(se.note!, style: Theme.of(context).textTheme.bodySmall),
              if (se.sets.isEmpty) Text(l.sessionNoSets),
              for (var i = 0; i < se.sets.length; i++)
                _SetLine(
                  set: se.sets[i],
                  index: i,
                  type: exercises[se.exerciseId]?.type ?? ExerciseType.BARBELL,
                  unit: ref.watch(exerciseUnitProvider(se.exerciseId)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SetLine extends StatelessWidget {
  const _SetLine({required this.set, required this.index, required this.type, required this.unit});
  final WorkoutSet set;
  final int index;
  final ExerciseType type;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final w = set;
    final extra = [
      if (type == ExerciseType.DUMBBELL) l.sessionPerSide,
      if (w.rpe != null) '${l.sessionRpe} ${w.rpe}',
      if (w.rir != null) '${l.sessionRir} ${w.rir}',
      if (w.note != null) w.note!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          SizedBox(
            width: 28,
            child: Text('${w.isWarmup ? l.sessionWarmupShort : index + 1}', style: AppNum.table(context, color: c.fg2)),
          ),
          Text(formatSetBrief(w, type, unit), style: AppNum.style(context, 20)),
          if (extra.isNotEmpty) Text(extra, style: TextStyle(fontSize: 12, color: c.fg2)),
        ],
      ),
    );
  }
}
