// 운동 설정 시트: 세션 앱바 ⋮ 에서 연다. 시작 시각 / 장소 / 이 운동 취소.
// (종목 순서는 운동 화면 카드를 길게 눌러 끄는 기존 방식뿐이라 여기엔 행을 두지 않는다.)
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../history/session_edit_page.dart' show DateTimePicker;
import '../locations/location_switch.dart';
import '../scheduled/save_as_scheduled.dart';
import '../locations/locations_logic.dart';
import 'session_controller.dart';
import 'session_format.dart';
import 'session_view_mode.dart';

Future<void> showSessionSettingsSheet(
  BuildContext context, {
  required DateTimePicker pickDateTime,
}) => showFormSheet<void>(
  context,
  builder: (_) => SessionSettingsSheet(pickDateTime: pickDateTime),
);

class SessionSettingsSheet extends ConsumerWidget {
  const SessionSettingsSheet({super.key, required this.pickDateTime});
  final DateTimePicker pickDateTime;

  Future<void> _editStart(BuildContext context, WidgetRef ref, Session s) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final now = ref.read(clockProvider)();
    final picked = await pickDateTime(context, sessionLocalTime(s.startedAt, s.tz));
    if (picked == null) return;
    final utc = picked.toUtc();
    if (utc.isAfter(now.toUtc())) {
      messenger.showSnackBar(SnackBar(content: Text(l.refDStartTimeFuture)));
      return;
    }
    try {
      await ref.read(sessionRepositoryProvider).updateSessionTimes(s.id, startedAt: utc);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.historyEditSaveFailed)));
    }
  }

  Future<void> _saveAsScheduled(BuildContext context, WidgetRef ref, Session s) async {
    final label = ref.read(planLabelsProvider)[s.id];
    final saved = await saveSessionAsScheduled(context, ref, s, defaultTitle: label?.dayName ?? s.planDayKey);
    if (saved && context.mounted) Navigator.of(context).pop();
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, Session s) async {
    final l = AppLocalizations.of(context);
    final done = [
      for (final e in s.exercises)
        for (final w in e.sets)
          if (w.isCompleted) w,
    ].length;
    final ok = await confirmAction(
      context,
      title: l.refDCancelTitle,
      body: done == 0 ? l.refDCancelBodyEmpty : l.refDCancelBody(done),
      action: l.refDCancelAction,
      destructive: true,
      confirmKey: const Key('session-cancel-confirm'),
    );
    if (!ok || !context.mounted) return;
    final ctrl = ref.read(sessionControllerProvider);
    Navigator.of(context).pop();
    // 세션이 사라지면 운동 화면이 스스로 홈으로 이동한다.
    await ctrl.deleteSession(s.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(activeSessionProvider).value;
    final locations = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    final current = ref.watch(currentLocationProvider);
    final fail = AppColors.of(context).fail;
    final start = s == null ? null : sessionLocalTime(s.startedAt, s.tz);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(l.refDSheetTitle, style: Theme.of(context).textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.sessionViewLabel, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<SessionViewMode>(
                      key: const Key('session-view-mode'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: SessionViewMode.list,
                          label: Text(l.sessionViewList, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        ButtonSegment(
                          value: SessionViewMode.single,
                          label: Text(l.sessionViewSingle, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      selected: {ref.watch(sessionViewModeProvider)},
                      onSelectionChanged: (v) => ref.read(sessionViewModeProvider.notifier).set(v.first),
                    ),
                  ),
                ],
              ),
            ),
            if (s != null && start != null)
              ListTile(
                key: const Key('session-set-start'),
                minTileHeight: 48,
                leading: const Icon(Icons.schedule),
                title: Text(l.refDStartTime),
                subtitle: Text(
                  '${formatDate(start)} ${formatClock(start)}',
                  style: AppNum.table(context),
                ),
                onTap: () => _editStart(context, ref, s),
              ),
            if (locations.isNotEmpty)
              ListTile(
                key: const Key('session-set-location'),
                minTileHeight: 48,
                leading: const Icon(Icons.place_outlined),
                title: Text(l.refDLocation),
                subtitle: Text(current?.name ?? l.refDLocationNone),
                onTap: () => pickSessionLocation(context, ref),
              ),
            if (s != null)
              ListTile(
                key: const Key('session-set-save-sched'),
                minTileHeight: 48,
                leading: const Icon(Icons.event_available_outlined),
                title: Text(l.schedSaveAs),
                onTap: () => _saveAsScheduled(context, ref, s),
              ),
            if (s != null)
              ListTile(
                key: const Key('session-set-cancel'),
                minTileHeight: 48,
                leading: Icon(Icons.delete_outline, color: fail),
                title: Text(l.refDCancel, style: TextStyle(color: fail)),
                onTap: () => _cancel(context, ref, s),
              ),
          ],
        ),
      ),
    );
  }
}
