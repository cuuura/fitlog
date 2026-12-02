// 설정 > 데이터 > '합친 종목': 합친 기록을 30일 안에 되돌린다(stage5-merge.md 6절).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/merge_dto.dart';
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../ai_history/ai_labels.dart' show aiDateTime;
import '../programs/program_common.dart' show ErrorRetry;
import 'merge_logic.dart';

class MergedExercisesPage extends ConsumerStatefulWidget {
  const MergedExercisesPage({super.key});

  @override
  ConsumerState<MergedExercisesPage> createState() => _MergedExercisesPageState();
}

class _MergedExercisesPageState extends ConsumerState<MergedExercisesPage> {
  List<ExerciseMerge>? _items;
  Object? _error;
  bool _loading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref.read(exerciseMergeRepositoryProvider).list();
      if (!mounted) return;
      setState(() {
        _items = [
          for (final m in list)
            if (m.status == MergeStatus.DONE || m.status == MergeStatus.UNDONE) m,
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _undo(ExerciseMerge m) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(
      context,
      title: l.mergedListUndoConfirmTitle(m.from.name),
      body: l.mergedListUndoConfirmBody,
      action: l.commonUndo,
      confirmKey: const Key('merged-undo-confirm'),
    );
    if (!ok || !mounted) return;
    setState(() => _busyId = m.id);
    String message;
    try {
      final r = await ref.read(exerciseMergeRepositoryProvider).undo(m.id);
      message = r.skipped > 0 ? l.mergeUndoSkipped(r.skipped) : l.mergeUndone;
    } on ApiException catch (e) {
      message = e.statusCode == 410 ? l.mergeErrExpired : l.mergeFailed;
    } catch (_) {
      message = l.mergeFailed;
    }
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(message)));
    setState(() => _busyId = null);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final now = ref.watch(clockProvider)();
    Widget body;
    if (_loading && _items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _items == null) {
      body = ErrorRetry(error: _error!, onRetry: _reload);
    } else if (_items!.isEmpty) {
      body = Center(child: Text(l.mergedListEmpty, key: const Key('merged-empty')));
    } else {
      body = ListView(
        key: const Key('merged-list'),
        children: [
          for (final m in _items!) _row(l, c, m, now),
        ],
      );
    }
    return Scaffold(appBar: AppBar(title: Text(l.mergedListTitle)), body: body);
  }

  Widget _row(AppLocalizations l, AppColors c, ExerciseMerge m, DateTime now) {
    final undone = m.status == MergeStatus.UNDONE;
    final until = m.undoUntil;
    final canUndo = !undone && until != null && until.isAfter(now);
    final String sub;
    if (undone) {
      sub = l.mergedListUndoneTag;
    } else if (canUndo) {
      sub = l.mergedListUndoUntil(aiDateTime(until));
    } else {
      sub = l.mergedListUndoExpired;
    }
    return ListTile(
      key: Key('merged-${m.id}'),
      title: Text('${m.from.name} → ${m.into.name}'),
      subtitle: Text('${mergeCountsText(l, m.counts)}\n$sub', style: TextStyle(color: c.fg2)),
      isThreeLine: true,
      trailing: canUndo
          ? OutlinedButton(
              key: Key('merged-undo-${m.id}'),
              onPressed: _busyId != null ? null : () => _undo(m),
              child: Text(l.commonUndo),
            )
          : null,
    );
  }
}
