// 종목–기구 연동 2단계(contracts/v1.2/gym-machine-stage2.md 2-2): 기구 고르기 시트(화면 2)와 운동 중 변경 시트(화면 2-1).
// 흐름: 칩 → 고르기 시트 → (다른 헬스장 기구면 장소 바꾸기 확인) → (끝낸 세트가 있으면 변경 시트) → 적용 + 실행 취소.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart' show exerciseUnitProvider;
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/undo.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../locations/location_switch.dart';
import '../locations/locations_logic.dart';
import '../locations/machine_sheet.dart';
import '../sync_status/sync_status_provider.dart';
import 'machine_chips.dart' show lastOnMachineProvider;
import 'machine_logic.dart';
import 'machine_ratio.dart';
import 'session_controller.dart';

/// 지금 온라인인가(기구 추가처럼 서버에 바로 쓰는 일의 가능 여부). 동기화 상태가 오프라인이면 false. 테스트는 override 한다.
final isOnlineProvider = Provider<bool>((ref) => ref.watch(syncStatusProvider).value?.phase != SyncPhase.offline);

/// 기구 고르기 결과. [machineId]·[machineName]이 모두 null이면 '기구 지정 안 함'.
/// [switchToLocationId]가 있으면 다른 헬스장 기구를 골라 장소도 바꾸기로 한 것.
class MachineChoice {
  const MachineChoice({this.machineId, this.machineName, this.switchToLocationId});
  final String? machineId;
  final String? machineName;
  final String? switchToLocationId;

  MachineRef? get ref => machineId == null ? null : MachineRef(machineId!, machineName ?? '');
}

/// 기구 칩을 눌렀을 때의 전체 흐름.
Future<void> changeMachineFlow(
  BuildContext context,
  WidgetRef ref, {
  required Session session,
  required SessionExercise se,
}) async {
  final choice = await showFormSheet<MachineChoice>(
    context,
    builder: (_) => MachinePickerSheet(session: session, se: se),
  );
  if (choice == null || !context.mounted) return;
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = ref.read(sessionControllerProvider);

  var current = session;
  var currentSe = se;
  final switchTo = choice.switchToLocationId;
  if (switchTo != null) {
    try {
      await switchLocationForSession(ref, switchTo);
    } catch (_) {
      // 설정 저장이 실패해도(오프라인) 세션의 장소는 이미 바뀌었다.
    }
    final fresh = ref.read(activeSessionProvider).value;
    final freshSe = fresh?.exercises.where((e) => e.id == se.id).firstOrNull;
    if (fresh != null && freshSe != null) {
      current = fresh;
      currentSe = freshSe;
    }
  }
  if (choice.machineId == currentSe.machineId && choice.machineId != null) return;
  if (choice.machineId == null && !hasMachine(currentSe)) {
    // 이미 기구가 없던 카드에서 '기구 지정 안 함'을 직접 골랐다: 장소를 바꿔도 자동 선택으로 되살리지 않는다.
    ref.read(explicitNoMachineProvider).add(currentSe.id);
    return;
  }

  final to = choice.ref;
  var split = false;
  final done = currentSe.sets.where((w) => w.completedAt != null).length;
  final remaining = currentSe.sets.length - done;
  if (done > 0 && remaining > 0) {
    final plan = await ctrl.previewMachineChange(current, currentSe, to);
    if (!context.mounted) return;
    final picked = await showFormSheet<bool>(
      context,
      builder: (_) => MachineChangeSheet(to: to, from: currentSe.machineName, doneCount: done, plan: plan, se: currentSe),
    );
    if (picked == null) return;
    split = picked;
  }
  final undo = await ctrl.applyMachineChange(current, currentSe, to, splitRemaining: split);
  showUndoSnack(messenger, l, message: l.machChangedSnack, onUndo: undo);
}

/// 중량 단계 한 줄 요약("5kg 단계" · "구간 단계" · "목록 단계"). 단계가 없으면 null.
String? machineStepSummary(AppLocalizations l, WeightStepProfile? p) {
  if (p == null) return null;
  String num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  return switch (p.mode) {
    WeightStepMode.STEP when p.step != null => l.machPickStepStep('${num(p.step!)}${Units.unitName(p.unit)}'),
    WeightStepMode.STEP => null,
    WeightStepMode.SEGMENTS => l.machPickStepSegments,
    WeightStepMode.LIST => l.machPickStepList,
  };
}

/// 기구 고르기 시트: 이 장소 기구들 / 기구 지정 안 함 / 기구 추가(온라인만) / 접힌 다른 헬스장 기구.
class MachinePickerSheet extends ConsumerStatefulWidget {
  const MachinePickerSheet({super.key, required this.session, required this.se, this.strictLocation = false});
  final Session session;
  final SessionExercise se;

  /// true면 세션에 저장된 장소만 쓴다(지금 운동 장소로 대신하지 않는다). 끝난 세션 수정이 쓴다.
  final bool strictLocation;

  @override
  ConsumerState<MachinePickerSheet> createState() => _MachinePickerSheetState();
}

class _MachinePickerSheetState extends ConsumerState<MachinePickerSheet> {
  late String? _sel = widget.se.machineId;

  GymLocation? _location(List<GymLocation> all) =>
      locationById(all, widget.session.locationId) ?? (widget.strictLocation ? null : ref.read(currentLocationProvider));

  Future<MachineChoice?> _submit() async {
    final l = AppLocalizations.of(context);
    final all = ref.read(locationsProvider).value ?? const <GymLocation>[];
    final loc = _location(all);
    final sel = _sel;
    if (sel == null) return const MachineChoice();
    final here = loc?.machines.where((m) => m.id == sel).firstOrNull;
    if (here != null) return MachineChoice(machineId: here.id, machineName: here.name);
    final found = locateMachine(all, sel);
    if (found == null) {
      // 장소 목록에 없는(지워졌거나 캐시에 없는) 현재 기구를 그대로 유지.
      return MachineChoice(machineId: sel, machineName: widget.se.machineName);
    }
    final ok = await confirmAction(
      context,
      title: l.machSwitchTitle(found.location.name),
      body: l.machSwitchBody(found.machine.name, found.location.name),
      action: l.machSwitchAction,
      confirmKey: const Key('machine-switch-confirm'),
    );
    if (!ok) return null;
    return MachineChoice(
      machineId: found.machine.id,
      machineName: found.machine.name,
      switchToLocationId: found.location.id,
    );
  }

  Future<void> _add(GymLocation loc) async {
    final created = await showMachineSheet(
      context,
      others: loc.machines,
      initialExerciseIds: [widget.se.exerciseId],
      onSave: (m) async {
        await ref.read(locationRepositoryProvider).createMachine(loc.id, m);
      },
    );
    if (created == null || !mounted) return;
    ref.invalidate(locationsProvider);
    Navigator.of(context).pop(MachineChoice(machineId: created.id, machineName: created.name));
  }

  Widget _radio({
    required Key key,
    required bool selected,
    required String title,
    Widget? subtitle,
    required VoidCallback onTap,
  }) => ListTile(
    key: key,
    selected: selected,
    contentPadding: EdgeInsets.zero,
    leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
    title: Text(title),
    subtitle: subtitle,
    onTap: onTap,
  );

  Widget _machineRow(AppLocalizations l, GymMachine m, {String? placeName}) => _radio(
    key: Key('machine-pick-${m.id}'),
    selected: _sel == m.id,
    title: m.name,
    subtitle: _MachineSubtitle(
      machine: m,
      session: widget.session,
      exerciseId: widget.se.exerciseId,
      liftKey: widget.se.liftKey,
      placeName: placeName,
    ),
    onTap: () => setState(() => _sel = m.id),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    final loc = _location(all);
    final online = ref.watch(isOnlineProvider);
    final exercise = ref.watch(exerciseMapProvider).value?[widget.se.exerciseId];
    final exName = exercise == null ? '' : exerciseDisplayName(context, exercise);
    final linked = machinesFor(loc, widget.se.exerciseId);
    final others = [
      for (final o in all)
        if (o.id != loc?.id) (location: o, machines: machinesFor(o, widget.se.exerciseId)),
    ].where((e) => e.machines.isNotEmpty).toList();
    // 지금 붙어 있는 기구가 어느 목록에도 없으면(지워짐·캐시 없음) 맨 위에 그대로 보여 준다.
    final currentKnown = widget.se.machineId == null ||
        linked.any((m) => m.id == widget.se.machineId) ||
        others.any((e) => e.machines.any((m) => m.id == widget.se.machineId));
    final text = Theme.of(context).textTheme;
    return FormSheet<MachineChoice>(
      title: l.machPickTitle(exName, loc?.name ?? ''),
      submitLabel: l.machPickSubmit,
      submitKey: const Key('machine-pick-submit'),
      onSubmit: _submit,
      children: [
        if (!currentKnown)
          _radio(
            key: Key('machine-pick-${widget.se.machineId}'),
            selected: _sel == widget.se.machineId,
            title: widget.se.machineName ?? '…',
            onTap: () => setState(() => _sel = widget.se.machineId),
          ),
        if (linked.isEmpty) Text(l.machPickEmpty, key: const Key('machine-pick-empty'), style: text.bodySmall),
        for (final m in linked) _machineRow(l, m),
        _radio(
          key: const Key('machine-pick-none'),
          selected: _sel == null,
          title: l.machPickNone,
          subtitle: Text(l.machPickNoneDesc),
          onTap: () => setState(() => _sel = null),
        ),
        if (loc != null)
          online
              ? ListTile(
                  key: const Key('machine-pick-add'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add),
                  title: Text(l.machPickAdd),
                  onTap: () => _add(loc),
                )
              : ListTile(
                  key: const Key('machine-pick-add-offline'),
                  enabled: false,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add),
                  title: Text(l.machPickAdd),
                  subtitle: Text(l.machPickAddOffline),
                ),
        if (others.isNotEmpty)
          ExpansionTile(
            key: const Key('machine-pick-others'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(l.machPickOthers),
            children: [
              for (final o in others)
                for (final m in o.machines) _machineRow(l, m, placeName: o.location.name),
            ],
          ),
      ],
    );
  }
}

/// 기구 줄 보조 글: "5kg 단계 · 최근 55 × 10"(다른 헬스장 기구면 장소 이름이 앞에 붙는다).
class _MachineSubtitle extends ConsumerWidget {
  const _MachineSubtitle({
    required this.machine,
    required this.session,
    required this.exerciseId,
    this.liftKey,
    this.placeName,
  });
  final GymMachine machine;
  final Session session;
  final String exerciseId;
  final String? liftKey;
  final String? placeName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final unit = ref.watch(exerciseUnitProvider(exerciseId));
    final last = ref
        .watch(lastOnMachineProvider((exerciseId: exerciseId, machineId: machine.id, sessionId: session.id)))
        .whenOrNull(data: (v) => v);
    final work = last?.sets.where((w) => !w.isWarmup && w.reps != null && w.weightKg != null).toList();
    final top = work == null || work.isEmpty ? null : work.last;
    final plan = ref.watch(sessionRatioInfoProvider(session.id)).value;
    final ratio = machine.ratioFor(exerciseId) ?? plan?.ratioOf(liftKey, machine.id);
    final parts = [
      ?placeName,
      ?machineStepSummary(l, machine.weightSteps),
      ?machineRatioShort(l, ratio),
      if (top != null) l.machPickRecent('${Units.format(top.weightKg!, unit)} × ${top.reps}'),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text(parts.join(' · '), key: Key('machine-pick-sub-${machine.id}'));
  }
}

/// 운동 중 기구 변경 시트(화면 2-1): 끝낸 세트가 있을 때 남은 세트만 나눌지, 전체를 바꿀지.
class MachineChangeSheet extends ConsumerStatefulWidget {
  const MachineChangeSheet({
    super.key,
    required this.to,
    required this.from,
    required this.doneCount,
    required this.plan,
    required this.se,
  });
  final MachineRef? to;
  final String? from;
  final int doneCount;
  final MachineChangePlan plan;
  final SessionExercise se;

  @override
  ConsumerState<MachineChangeSheet> createState() => _MachineChangeSheetState();
}

class _MachineChangeSheetState extends ConsumerState<MachineChangeSheet> {
  bool _split = true; // 기본: 남은 세트만 새 기구로

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final unit = ref.watch(exerciseUnitProvider(widget.se.exerciseId));
    final plan = widget.plan;
    final hint = plan.previewFromKg == null || plan.previewToKg == null
        ? null
        : plan.ratioPercent != null
        ? l.machChangeHintRatio(
            Units.format(plan.previewFromKg!, unit, withUnit: false),
            Units.format(plan.previewToKg!, unit),
            plan.ratioPercent!,
          )
        : (plan.fromHistory ? l.machChangeHintHistory : l.machChangeHintStep)(
            Units.format(plan.previewFromKg!, unit, withUnit: false),
            Units.format(plan.previewToKg!, unit),
          );
    Widget option(Key key, String title, String desc, bool selected, VoidCallback onTap) => ListTile(
      key: key,
      selected: selected,
      contentPadding: EdgeInsets.zero,
      leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
      title: Text(title),
      subtitle: Text(desc),
      onTap: onTap,
    );
    return FormSheet<bool>(
      title: widget.to == null ? l.machChangeTitleNone : l.machChangeTitle(widget.to!.name),
      submitLabel: l.machChangeSubmit,
      submitKey: const Key('machine-change-submit'),
      onSubmit: () async => _split,
      children: [
        Text(l.machChangeDone(widget.doneCount), key: const Key('machine-change-done')),
        option(
          const Key('machine-change-split'),
          l.machChangeSplit,
          l.machChangeSplitDesc(widget.from ?? l.machChangeOldNone),
          _split,
          () => setState(() => _split = true),
        ),
        option(
          const Key('machine-change-whole'),
          l.machChangeWhole,
          l.machChangeWholeDesc,
          !_split,
          () => setState(() => _split = false),
        ),
        if (hint != null)
          Container(
            key: const Key('machine-change-hint'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(hint),
          ),
      ],
    );
  }
}
