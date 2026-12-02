// 종목 합치기 화면(stage5-merge.md 6절, 검토안 화면 4): 원본 → 대상 → 기구·장소(선택) → 미리보기 → 합치기.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show GymLocation;
import '../../core/api/api_client.dart';
import '../../core/api/dto.dart';
import '../../core/api/merge_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/undo.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart' show ExerciseMergeRepository;
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_controller.dart';
import '../exercise_picker/exercise_labels.dart';
import '../locations/locations_logic.dart';
import '../session/machine_picker.dart' show isOnlineProvider;
import '../session/session_controller.dart' show activeSessionProvider;
import 'merge_logic.dart';

/// 합치기 뒤 스낵바("합쳤어요 · 되돌리기")를 띄운다. 되돌리기는 undo API 를 부르고, 건너뛴 행이 있으면 알린다.
void showMergedSnack(ScaffoldMessengerState messenger, AppLocalizations l, ExerciseMergeRepository repo, ExerciseMerge merge) {
  showUndoSnack(
    messenger,
    l,
    message: '${l.mergeDone} · ${l.commonUndo}',
    onUndo: () async {
      final r = await repo.undo(merge.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(r.skipped > 0 ? l.mergeUndoSkipped(r.skipped) : l.mergeUndone)));
    },
  );
}

class ExerciseMergePage extends ConsumerStatefulWidget {
  const ExerciseMergePage({super.key, this.fromId, this.intoId, this.locationId, this.machineId});

  final String? fromId;
  final String? intoId;

  /// 장소 상세의 기구 카드에서 열면 그 기구를 미리 채운다.
  final String? locationId;
  final String? machineId;

  @override
  ConsumerState<ExerciseMergePage> createState() => _ExerciseMergePageState();
}

const _kNewMachine = '__new__';

class _ExerciseMergePageState extends ConsumerState<ExerciseMergePage> {
  String? _fromId;
  String? _intoId;
  String? _locationId;

  /// 기구 id, [_kNewMachine], 또는 null(기구 없이).
  String? _machineChoice;
  final _newName = TextEditingController();
  bool _nameTouched = false;

  MergePreview? _preview;
  Object? _previewError;
  bool _loading = false;
  bool _busy = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _fromId = widget.fromId;
    _intoId = widget.intoId;
    _locationId = widget.locationId;
    _machineChoice = widget.machineId;
    _refresh();
  }

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  MergeMachine? get _machine {
    final loc = _locationId;
    if (loc == null) return null;
    final c = _machineChoice;
    if (c == null) return null;
    if (c == _kNewMachine) {
      final n = _newName.text.trim();
      return n.isEmpty ? null : MergeMachine(locationId: loc, name: n);
    }
    return MergeMachine(locationId: loc, machineId: c);
  }

  bool get _ready => _fromId != null && _intoId != null && _fromId != _intoId;

  Future<void> _refresh() async {
    final my = ++_seq;
    if (!_ready) {
      setState(() {
        _preview = null;
        _previewError = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _previewError = null;
    });
    try {
      final p = await ref.read(exerciseMergeRepositoryProvider).preview(_fromId!, _intoId!, machine: _machine);
      if (!mounted || my != _seq) return;
      setState(() {
        _preview = p;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || my != _seq) return;
      setState(() {
        _preview = null;
        _previewError = e;
        _loading = false;
      });
    }
  }

  Future<void> _pickFrom() async {
    final all = ref.read(allExercisesProvider).value ?? const <Exercise>[];
    final mine = [for (final e in all) if (isMergeSource(e)) e];
    final l = AppLocalizations.of(context);
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(l.mergePickFromTitle, style: Theme.of(ctx).textTheme.titleMedium)),
          if (mine.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(l.mergeNoCustom, key: const Key('merge-no-custom'))),
          for (final e in mine)
            ListTile(
              key: Key('merge-from-${e.id}'),
              title: Text(exerciseDisplayName(ctx, e)),
              onTap: () => Navigator.of(ctx).pop(e.id),
            ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    _fromId = id;
    _refresh();
  }

  Future<void> _pickInto() async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return;
    _intoId = id;
    _refresh();
  }

  String _errorText(AppLocalizations l, Object e) {
    if (e is ApiException) {
      if (e.statusCode == 409 || e.code == 'SESSION_IN_PROGRESS') return l.mergeDisabledInProgress;
      if (e.code == 'TYPE_MISMATCH') return l.mergeErrTypeMismatch;
    }
    return l.mergeFailed;
  }

  Future<void> _merge(Exercise from, Exercise into) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.mergeConfirmTitle(exerciseDisplayName(context, from), exerciseDisplayName(context, into)),
      body: l.mergeConfirmBody,
      action: l.mergeSubmit,
      confirmKey: const Key('merge-confirm'),
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final repo = ref.read(exerciseMergeRepositoryProvider);
    setState(() => _busy = true);
    try {
      final merged = await repo.merge(from.id, into.id, machine: _machine);
      ref.invalidate(locationsProvider);
      if (!mounted) return;
      if (router.canPop()) router.pop(merged);
      showMergedSnack(messenger, l, repo, merged);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(_errorText(l, e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final all = ref.watch(allExercisesProvider).value ?? const <Exercise>[];
    Exercise? byId(String? id) {
      for (final e in all) {
        if (e.id == id) return e;
      }
      return null;
    }

    final from = byId(_fromId);
    final into = byId(_intoId);
    final online = ref.watch(isOnlineProvider);
    final active = ref.watch(activeSessionProvider).value;
    final inProgress =
        (active != null && _fromId != null && active.exercises.any((e) => e.exerciseId == _fromId)) ||
        (_preview?.sessionInProgress ?? false);
    final same = _fromId != null && _fromId == _intoId;
    final locations = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    GymLocation? loc;
    for (final x in locations) {
      if (x.id == _locationId) loc = x;
    }

    String? reason;
    if (!online) {
      reason = l.mergeDisabledOffline;
    } else if (inProgress) {
      reason = l.mergeDisabledInProgress;
    } else if (same) {
      reason = l.mergeSameExercise;
    } else if (_previewError != null) {
      reason = _errorText(l, _previewError!);
    }
    final canMerge = reason == null && _ready && from != null && into != null && !_loading && !_busy && _preview != null;

    Widget tile(String label, Exercise? e, String keyName, VoidCallback onTap) => Card(
      child: ListTile(
        key: Key(keyName),
        title: Text(label, style: TextStyle(fontSize: 12, color: c.fg2)),
        subtitle: Text(e == null ? l.mergePick : exerciseDisplayName(context, e), style: Theme.of(context).textTheme.titleMedium),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy ? null : onTap,
      ),
    );

    final machineItems = <DropdownMenuItem<String?>>[
      DropdownMenuItem<String?>(value: null, child: Text(l.mergeMachineNone)),
      if (loc != null)
        for (final m in loc.machines) DropdownMenuItem<String?>(value: m.id, child: Text(m.name)),
      DropdownMenuItem<String?>(value: _kNewMachine, child: Text(l.mergeMachineNew)),
    ];
    final machineValue = machineItems.any((i) => i.value == _machineChoice) ? _machineChoice : null;

    return Scaffold(
      appBar: AppBar(title: Text(l.mergeTitle)),
      bottomNavigationBar: BottomActionBar(
        error: reason,
        child: FilledButton(
          key: const Key('merge-submit'),
          onPressed: canMerge ? () => _merge(from, into) : null,
          child: Text(l.mergeSubmit),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.mergeIntro, style: TextStyle(color: c.fg2, height: 1.4)),
          const SizedBox(height: 12),
          tile(l.mergeFrom, from, 'merge-from', _pickFrom),
          tile(l.mergeInto, into, 'merge-into', _pickInto),
          const SizedBox(height: 8),
          Text(l.mergeMachineSection, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            key: const Key('merge-location'),
            initialValue: locations.any((x) => x.id == _locationId) ? _locationId : null,
            decoration: InputDecoration(labelText: l.mergeLocation),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(l.mergeMachineNone)),
              for (final x in locations) DropdownMenuItem<String?>(value: x.id, child: Text(x.name)),
            ],
            onChanged: _busy
                ? null
                : (v) {
                    _locationId = v;
                    _machineChoice = null;
                    _refresh();
                  },
          ),
          if (loc != null) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const Key('merge-machine'),
              initialValue: machineValue,
              decoration: InputDecoration(labelText: l.mergeMachine),
              items: machineItems,
              onChanged: _busy
                  ? null
                  : (v) {
                      _machineChoice = v;
                      if (v == _kNewMachine && !_nameTouched && _newName.text.isEmpty && from != null) {
                        _newName.text = from.nameKo;
                      }
                      _refresh();
                    },
            ),
            if (machineValue == _kNewMachine) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('merge-machine-name'),
                controller: _newName,
                decoration: InputDecoration(labelText: l.mergeMachineName),
                onChanged: (_) => _nameTouched = true,
                onSubmitted: (_) => _refresh(),
                onEditingComplete: _refresh,
              ),
            ],
          ],
          const SizedBox(height: 16),
          Text(l.mergePreviewTitle, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          if (_loading)
            Text(l.mergePreviewLoading, key: const Key('merge-preview-loading'))
          else if (_previewError != null)
            Text(l.mergePreviewFailed, key: const Key('merge-preview-failed'), style: TextStyle(color: c.fail))
          else if (_preview != null) ...[
            Text(mergeCountsText(l, _preview!.counts), key: const Key('merge-counts'), style: const TextStyle(fontSize: 16, height: 1.4)),
            for (final w in _preview!.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(w.message, key: const Key('merge-warning'), style: TextStyle(color: c.fg2, fontSize: 13)),
              ),
          ] else
            Text(l.mergePick, style: TextStyle(color: c.fg2)),
        ],
      ),
    );
  }
}
