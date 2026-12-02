// 종목–기구 연동 4단계(contracts/v1.2/gym-machine-stage4-ratio.md 4절): 장소 상세 기구 카드에서 연결 종목 한 줄을 누르면 여는 비율 시트.
// 비율은 퍼센트로 보여 주고 ± 5 / ± 1(= 0.05 / 0.01) 즉시 가감(QuickStep 공통 부품)으로 고친다.
// '자동으로 되돌리기'는 ratioOverride 를 지우고, '이 기구를 기준 기구로'는 설정 baseMachine 을 patch 한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/quick_step.dart';
import '../../core/ui/undo.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart' show LocationRepository;
import '../../l10n/gen/app_localizations.dart';
import '../session/machine_ratio.dart';
import 'locations_logic.dart' show locationsProvider;

/// 비율 시트가 한 일. [undo]로 되돌린다.
class MachineRatioChange {
  const MachineRatioChange({required this.message, required this.undo});
  final String message;
  final Future<void> Function() undo;
}

/// 비율 시트를 열고, 뭔가 저장했으면 되돌리기 안내를 보여 준다.
Future<void> showMachineRatioSheet(
  BuildContext context,
  WidgetRef ref, {
  required GymLocation location,
  required GymMachine machine,
  required String exerciseId,
  required String exerciseName,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l = AppLocalizations.of(context);
  final change = await showFormSheet<MachineRatioChange>(
    context,
    builder: (_) => MachineRatioSheet(
      location: location,
      machine: machine,
      exerciseId: exerciseId,
      exerciseName: exerciseName,
    ),
  );
  if (change == null) return;
  showUndoSnack(
    messenger,
    l,
    message: change.message,
    onUndo: () async {
      await change.undo();
      ref.invalidate(locationsProvider);
    },
  );
}

class MachineRatioSheet extends ConsumerStatefulWidget {
  const MachineRatioSheet({
    super.key,
    required this.location,
    required this.machine,
    required this.exerciseId,
    required this.exerciseName,
  });
  final GymLocation location;
  final GymMachine machine;
  final String exerciseId;
  final String exerciseName;

  @override
  ConsumerState<MachineRatioSheet> createState() => _MachineRatioSheetState();
}

class _MachineRatioSheetState extends ConsumerState<MachineRatioSheet> {
  late double _value = clampRatio(widget.machine.ratioOverride ?? widget.machine.ratioFor(widget.exerciseId)?.value ?? 1.0);
  String? _error;
  bool _busy = false;

  MachineRatio? get _ratio => widget.machine.ratioFor(widget.exerciseId);

  Future<void> _patch(double? override) async {
    final repo = ref.read(locationRepositoryProvider);
    await repo.patchMachine(widget.location.id, widget.machine, widget.machine.copyWith(ratioOverride: () => override));
    ref.invalidate(locationsProvider);
  }

  Future<MachineRatioChange?> _save() async {
    final l = AppLocalizations.of(context);
    final repo = ref.read(locationRepositoryProvider);
    final before = widget.machine.ratioOverride;
    if (before != _value) await _patch(_value);
    return MachineRatioChange(message: l.machRatioSaved, undo: () => _undoPatch(repo, before, _value));
  }

  /// 시트가 닫힌 뒤에 불리므로 ref 를 쓰지 않고 미리 잡아 둔 [repo]·값만 쓴다.
  Future<void> _undoPatch(LocationRepository repo, double? original, double? current) => repo.patchMachine(
    widget.location.id,
    widget.machine.copyWith(ratioOverride: () => current),
    widget.machine.copyWith(ratioOverride: () => original),
  );

  Future<void> _run(Future<MachineRatioChange> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final change = await action();
      if (!mounted) return;
      Navigator.of(context).pop(change);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = AppLocalizations.of(context).commonError;
      });
    }
  }

  Future<MachineRatioChange> _reset() async {
    final l = AppLocalizations.of(context);
    final repo = ref.read(locationRepositoryProvider);
    final before = widget.machine.ratioOverride;
    await _patch(null);
    return MachineRatioChange(message: l.machRatioReset, undo: () => _undoPatch(repo, before, null));
  }

  Future<MachineRatioChange> _makeBase() async {
    final l = AppLocalizations.of(context);
    final ctrl = ref.read(settingsProvider.notifier);
    final prev = ref.read(settingsProvider).baseMachine[widget.exerciseId];
    await ctrl.setBaseMachine(widget.exerciseId, widget.machine.id);
    ref.invalidate(locationsProvider);
    return MachineRatioChange(
      message: l.machRatioMakeBase,
      undo: () => ctrl.setBaseMachine(widget.exerciseId, prev),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final isBase = _ratio?.isBase ?? false;
    return FormSheet<MachineRatioChange>(
      title: l.machRatioSheetTitle(widget.machine.name, widget.exerciseName),
      submitLabel: l.commonSave,
      submitKey: const Key('ratio-submit'),
      onSubmit: _save,
      children: [
        Text(l.machRatioSheetDesc, style: text.bodySmall?.copyWith(color: c.fg2)),
        Center(
          child: Text(
            l.machRatioCurrent((_value * 100).round()),
            key: const Key('ratio-value'),
            style: text.headlineMedium,
          ),
        ),
        // 크기는 퍼센트 단위(1 = 0.01, 5 = 0.05).
        QuickStepButtons(
          steps: const [1, 5],
          keyOf: (code) => Key('ratio-step-$code'),
          onStep: (d) => setState(() => _value = clampRatio(_value + d / 100)),
        ),
        if (widget.machine.ratioOverride != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('ratio-reset'),
              onPressed: _busy ? null : () => _run(_reset),
              child: Text(l.machRatioReset),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: isBase
              ? Text(l.machRatioBaseNow, key: const Key('ratio-is-base'), style: text.bodySmall)
              : TextButton(
                  key: const Key('ratio-make-base'),
                  onPressed: _busy ? null : () => _run(_makeBase),
                  child: Text(l.machRatioMakeBase),
                ),
        ),
        if (_error != null) Text(_error!, key: const Key('ratio-error'), style: TextStyle(color: c.fail)),
      ],
    );
  }
}
