// v1.2 이력: 내 프로그램의 변경 이력(revision 목록) → 한 버전 요약 → '이 버전으로 되돌리기'.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/api/history_dto.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../core/ui/confirm.dart';
import '../../../core/ui/wide_sheet.dart';
import '../../../data/providers.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../program_common.dart';
import '../program_day_view.dart';
import '../programs_providers.dart';
import 'history_common.dart';

final programRevisionsProvider = FutureProvider.autoDispose.family<List<ProgramRevisionEntry>, String>(
  (ref, programId) => ref.watch(programRepositoryProvider).programRevisions(programId),
);

/// 프로그램 상세의 메뉴 '변경 이력'이 연다.
Future<void> openProgramHistory(BuildContext context, String programId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProgramHistoryPage(programId: programId)));

class ProgramHistoryPage extends ConsumerWidget {
  const ProgramHistoryPage({super.key, required this.programId});
  final String programId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(programRevisionsProvider(programId));
    return Scaffold(
      appBar: AppBar(title: const Text('변경 이력')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => isHistoryUnsupported(e)
            ? const HistoryMessage(kHistoryUnsupported, key: Key('history-unsupported'))
            : ErrorRetry(error: e, onRetry: () => ref.invalidate(programRevisionsProvider(programId))),
        data: (list) {
          if (list.isEmpty) return const HistoryMessage('아직 변경 이력이 없어요', key: Key('history-empty'));
          // 현재 revision: 프로그램이 알려 주면 그 값, 아니면 목록에서 가장 큰 값.
          final current =
              ref.watch(programViewProvider(programId)).value?.program.revision ??
              list.map((e) => e.revision).reduce((a, b) => a > b ? a : b);
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: list.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: AppColors.of(context).line),
            itemBuilder: (context, i) => _RevisionRow(
              entry: list[i],
              isCurrent: list[i].revision == current,
              onTap: () => _open(context, ref, list[i], current, l),
            ),
          );
        },
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, ProgramRevisionEntry e, int current, AppLocalizations l) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await showWideSheet<bool>(
      context,
      maxWidth: 640,
      barrierDismissible: true,
      builder: (_) => RevisionSheet(programId: programId, entry: e, currentRevision: current),
    );
    if (done == true) messenger.showSnackBar(SnackBar(content: Text('r${e.revision} 버전으로 되돌렸어요')));
  }
}

class _RevisionRow extends StatelessWidget {
  const _RevisionRow({required this.entry, required this.isCurrent, required this.onTap});
  final ProgramRevisionEntry entry;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final meta = [historyTime(entry.createdAt), entry.actorText].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      key: Key('revision-row-${entry.revision}'),
      minVerticalPadding: 10,
      title: Row(
        children: [
          Flexible(child: Text('r${entry.revision} · ${entry.name}', overflow: TextOverflow.ellipsis)),
          if (isCurrent) ...[
            const SizedBox(width: 8),
            Chip(label: const Text('현재'), visualDensity: VisualDensity.compact, side: BorderSide(color: c.line)),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(meta, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
          if (entry.reason != null) Text(entry.reason!, style: theme.textTheme.bodySmall),
          if (entry.restoredFrom != null) Text('되돌림: r${entry.restoredFrom}', style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// 한 버전의 요약(이름·날 수·날마다 종목)과 '이 버전으로 되돌리기'. 되돌리면 true로 닫힌다.
class RevisionSheet extends ConsumerStatefulWidget {
  const RevisionSheet({super.key, required this.programId, required this.entry, required this.currentRevision});
  final String programId;
  final ProgramRevisionEntry entry;
  final int currentRevision;

  @override
  ConsumerState<RevisionSheet> createState() => _RevisionSheetState();
}

class _RevisionSheetState extends ConsumerState<RevisionSheet> {
  late final Future<({Map<String, Object?> def, Map<String, LiftRef> lifts})> _load = _loadDef();
  bool _busy = false;
  String? _error;

  Future<({Map<String, Object?> def, Map<String, LiftRef> lifts})> _loadDef() async {
    final repo = ref.read(programRepositoryProvider);
    final def = widget.entry.definition ?? (await repo.programRevision(widget.programId, widget.entry.revision)).definition ?? const {};
    final lifts = await loadLiftRefs(ref.read(exerciseRepositoryProvider), def);
    return (def: def, lifts: lifts);
  }

  Future<void> _restore() async {
    final apply = ValueNotifier<bool>(true);
    final ok = await confirmAction(
      context,
      title: 'r${widget.entry.revision} 버전으로 되돌릴까요?',
      action: '되돌리기',
      confirmKey: const Key('restore-confirm-ok'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('이 버전의 정의로 새 버전이 만들어져요. 완료한 운동 기록은 바뀌지 않아요.'),
          ValueListenableBuilder<bool>(
            valueListenable: apply,
            builder: (_, v, _) => CheckboxListTile(
              key: const Key('restore-apply-instances'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: v,
              onChanged: (n) => apply.value = n ?? true,
              title: const Text('진행 중인 프로그램에도 적용'),
            ),
          ),
        ],
      ),
    );
    final applyToInstances = apply.value;
    apply.dispose();
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(programRepositoryProvider)
          .restoreProgramRevision(
            widget.programId,
            widget.entry.revision,
            applyToInstances: applyToInstances,
            expectedRevision: widget.currentRevision,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = historyErrorText(AppLocalizations.of(context), e);
      });
      return;
    }
    ref.invalidate(programViewProvider(widget.programId));
    ref.invalidate(programRevisionsProvider(widget.programId));
    ref.invalidate(instanceViewProvider);
    ref.invalidate(instanceListProvider);
    ref.invalidate(finishedInstanceListProvider);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final c = AppColors.of(context);
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    final canRestore = e.revision != widget.currentRevision;
    return WideSheetFrame(
      title: 'r${e.revision} 버전',
      body: FutureBuilder(
        future: _load,
        builder: (context, snap) {
          if (snap.hasError) {
            return HistoryMessage(historyErrorText(AppLocalizations.of(context), snap.error!));
          }
          final data = snap.data;
          if (data == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
          final def = data.def;
          final days = programDays(def);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.name, key: const Key('revision-name'), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '${days.length}일 구성 · ${[historyTime(e.createdAt), e.actorText].where((s) => s.isNotEmpty).join(' · ')}',
                key: const Key('revision-summary'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.fg2),
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(AppRadius.md)),
                child: Column(
                  children: [
                    for (final (i, day) in days.indexed) ...[
                      if (i > 0) Divider(height: 1, color: c.line),
                      ProgramDayView(
                        day: day,
                        index: i,
                        liftName: (k) => data.lifts[k]?.name(context) ?? k,
                        unitOfLift: (k) => units[liftExerciseId(def, k)] ?? WeightUnit.KG,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
      footer: Row(
        children: [
          if (_error != null)
            Expanded(child: Text(_error!, key: const Key('restore-error'), style: TextStyle(color: c.fail)))
          else
            const Spacer(),
          const SizedBox(width: 12),
          FilledButton(
            key: const Key('revision-restore'),
            onPressed: canRestore && !_busy ? _restore : null,
            child: const Text('이 버전으로 되돌리기'),
          ),
        ],
      ),
    );
  }
}
