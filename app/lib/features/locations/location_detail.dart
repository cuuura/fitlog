// 운동 장소 상세: 장소 정보(주소·봉·원판·덤벨)와 '보유 기구' 목록(추가·누르면 수정·밀어서 삭제와 되돌리기).
// 좁은 화면은 [LocationDetailPage]로 따로 열고, 넓은 화면(>= 900)은 목록 오른쪽에 [LocationDetailPane]을 둔다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../settings/privacy_link.dart';
import '../../core/units.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../core/weight_steps.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_controller.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/machine_picker.dart' show isOnlineProvider;
import '../session/machine_ratio.dart' show machineRatioLine;
import 'machine_ratio_sheet.dart';
import 'location_review_card.dart';
import 'location_sheet.dart';
import 'map_picker.dart';
import 'map_picker_logic.dart';
import 'locations_labels.dart';
import 'locations_logic.dart';
import 'machine_sheet.dart';

/// 기구 한 줄 요약 데이터(화면과 테스트가 같이 쓴다).
String machineStepText(GymMachine m) {
  final p = m.weightSteps;
  if (p == null) return '';
  final preview = weightStepCompactPreview(p);
  return preview.isEmpty ? '' : '$preview ${Units.unitName(p.unit)}';
}

class LocationDetailPage extends ConsumerWidget {
  const LocationDetailPage({super.key, required this.locationId});
  final String locationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = (ref.watch(locationsProvider).value ?? const <GymLocation>[]).where((e) => e.id == locationId).firstOrNull;
    final l = AppLocalizations.of(context);
    final online = ref.watch(isOnlineProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc?.name ?? ''),
        actions: [
          if (loc != null)
            RowMenu<String>(
              key: const Key('location-menu'),
              items: [
                RowMenuItem(
                  value: 'copy',
                  label: online ? l.locCopyAction : l.locCopyOffline,
                  key: const Key('location-copy'),
                  enabled: online,
                ),
              ],
              onSelected: (_) => _copy(context, ref, loc),
            ),
        ],
      ),
      body: LocationDetailPane(locationId: locationId),
    );
  }

  /// v1.2 묶음 3 2-1: 이름을 받아 장소를 복제하고(온라인만) 새 장소 상세로 이동한다.
  Future<void> _copy(BuildContext context, WidgetRef ref, GymLocation loc) async {
    final l = AppLocalizations.of(context);
    final all = ref.read(locationsProvider).value ?? const <GymLocation>[];
    if (all.length >= maxLocations) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.locLimit(maxLocations))));
      return;
    }
    final made = await showFormSheet<GymLocation>(
      context,
      builder: (_) => _CopyLocationSheet(source: loc),
    );
    if (made == null || !context.mounted) return;
    ref.invalidate(locationsProvider);
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => LocationDetailPage(locationId: made.id)),
    );
  }
}

class _CopyLocationSheet extends ConsumerStatefulWidget {
  const _CopyLocationSheet({required this.source});
  final GymLocation source;

  @override
  ConsumerState<_CopyLocationSheet> createState() => _CopyLocationSheetState();
}

class _CopyLocationSheetState extends ConsumerState<_CopyLocationSheet> {
  TextEditingController? _name;
  bool _showError = false;

  bool get _ok => _name!.text.trim().isNotEmpty && _name!.text.trim().length <= 40;

  @override
  void dispose() {
    _name?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    _name ??= TextEditingController(text: l.locCopyDefaultName(widget.source.name));
    return FormSheet<GymLocation>(
      title: l.locCopyTitle,
      submitLabel: l.locCopyAction,
      submitKey: const Key('location-copy-submit'),
      onSubmit: () async {
        if (!_ok) {
          setState(() => _showError = true);
          return null;
        }
        return ref.read(locationRepositoryProvider).copy(widget.source.id, _name!.text.trim());
      },
      children: [
        Text(l.locCopyHint, style: Theme.of(context).textTheme.bodySmall),
        TextField(
          key: const Key('location-copy-name'),
          controller: _name,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(labelText: l.locName, errorText: _showError && !_ok ? l.locNameInvalid : null),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

class LocationDetailPane extends ConsumerStatefulWidget {
  const LocationDetailPane({super.key, required this.locationId});
  final String locationId;

  @override
  ConsumerState<LocationDetailPane> createState() => _LocationDetailPaneState();
}

class _LocationDetailPaneState extends ConsumerState<LocationDetailPane> {
  /// 밀어서 지운 직후 서버 응답을 기다리는 기구 id(Dismissible은 곧바로 트리에서 빠져야 한다).
  final Set<String> _hidden = {};

  GymLocation? get _loc =>
      (ref.read(locationsProvider).value ?? const <GymLocation>[]).where((e) => e.id == widget.locationId).firstOrNull;

  LocationRepository get _repo => ref.read(locationRepositoryProvider);

  /// 지도에서 위치만 다시 지정한다: place만 보내고(이름·기구·다른 값은 그대로) 저장한다.
  Future<void> _relocate(GymLocation loc) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final place = await ref.read(mapPickerLauncherProvider)(context, lat: loc.lat, lng: loc.lng);
    if (place == null || !mounted) return;
    try {
      await ref.read(locationRepositoryProvider).update(loc, place: place.toPlaceJson());
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.commonError)));
      return;
    }
    ref.invalidate(locationsProvider);
  }

  Future<void> _openMap(GymLocation loc) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await openExternalUrl(kakaoMapLink(loc.name, loc.lat!, loc.lng!));
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(l.mapOpenFailed)));
  }

  Future<void> _edit(GymLocation loc, {GymMachine? editing}) async {
    final l = AppLocalizations.of(context);
    if (editing == null && loc.machines.length >= maxMachinesPerLocation) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.machLimit(maxMachinesPerLocation))));
      return;
    }
    await showMachineSheet(
      context,
      editing: editing,
      others: [
        for (final m in loc.machines)
          if (m.id != editing?.id) m,
      ],
      onSave: (m) async {
        if (editing == null) {
          await _repo.createMachine(loc.id, m);
        } else {
          await _repo.patchMachine(loc.id, editing, m);
        }
        ref.invalidate(locationsProvider);
      },
    );
  }

  /// 기구 목록이 전부인지 일부인지 저장(PUT machinesStatus).
  Future<void> _setMachinesStatus(GymLocation loc, ListStatus s) async {
    if (loc.effectiveMachinesStatus == s) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _repo.update(loc.copyWith(machinesStatus: s));
      ref.invalidate(locationsProvider);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.commonError)));
    }
  }

  Future<void> _delete(GymLocation loc, GymMachine m) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _hidden.add(m.id));
    try {
      await _repo.deleteMachine(loc.id, m.id);
      ref.invalidate(locationsProvider);
    } catch (_) {
      if (mounted) setState(() => _hidden.remove(m.id));
      messenger.showSnackBar(SnackBar(content: Text(l.commonError)));
      return;
    }
    if (mounted) setState(() => _hidden.remove(m.id));
    showUndoSnack(
      messenger,
      l,
      message: l.machDeleted(m.name),
      onUndo: () async {
        // 되돌리기: 같은 id·필드로 그 기구만 다시 만든다(다른 기구는 건드리지 않는다).
        if ((_loc ?? loc).machines.any((x) => x.id == m.id)) return;
        await _repo.createMachine(loc.id, m);
        ref.invalidate(locationsProvider);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final loc = (ref.watch(locationsProvider).value ?? const <GymLocation>[]).where((e) => e.id == widget.locationId).firstOrNull;
    if (loc == null) return Center(child: Text(l.locDetailPick, key: const Key('location-detail-empty')));
    final current = ref.watch(currentLocationProvider);
    final isCurrent = current?.id == loc.id;
    final mapOn = ref.watch(placesConfigProvider).value?.map ?? false;
    final hasCoords = loc.lat != null && loc.lng != null;
    final exercises = {for (final e in ref.watch(allExercisesProvider).value ?? const <Exercise>[]) e.id: e};
    final machines = [
      for (final m in loc.machines)
        if (!_hidden.contains(m.id)) m,
    ];

    final info = <String>[
      if (loc.equipment.isNotEmpty) loc.equipment.map((e) => equipmentLabel(l, e)).join(' · '),
      '${l.locBarKg} ${_n(loc.barKg)}kg',
      if (loc.plates.isNotEmpty) loc.plates.map((p) => '${_n(p.kg)}×${p.pairs ?? l.locPlateUnknownShort}').join(' · '),
      if (loc.dumbbells.isNotEmpty)
        '${l.equipDumbbell} ${loc.dumbbells.map(_n).join(' · ')}kg${loc.effectiveDumbbellsStatus == ListStatus.COMPLETE ? '' : ' (${l.locDbStatusPartial})'}',
    ];

    return ListView(
      key: Key('location-detail-${loc.id}'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        LocationReviewCard(location: loc, onOpenMachine: (m) => _edit(loc, editing: m)),
        Row(
          children: [
            Expanded(child: Text(loc.name, key: const Key('location-detail-name'), style: text.titleLarge)),
            IconButton(
              key: const Key('location-detail-edit'),
              tooltip: l.locEditAction,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showLocationSheet(context, editing: loc),
            ),
          ],
        ),
        if (loc.address != null || hasCoords)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (loc.address != null)
                  Text(loc.address!, key: const Key('location-detail-address'), style: TextStyle(color: c.fg2)),
                if (hasCoords)
                  TextButton.icon(
                    key: const Key('location-detail-view-map'),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(l.mapViewOnMap),
                    onPressed: () => _openMap(loc),
                  ),
              ],
            ),
          ),
        for (final line in info) Text(line, style: TextStyle(fontSize: 13, color: c.fg2)),
        const SizedBox(height: 8),
        if (mapOn) ...[
          OutlinedButton.icon(
            key: const Key('location-detail-relocate'),
            icon: const Icon(Icons.pin_drop_outlined),
            label: Text(l.mapRelocate),
            onPressed: () => _relocate(loc),
          ),
          const SizedBox(height: 8),
        ],
        if (isCurrent)
          Chip(
            key: const Key('location-detail-current'),
            avatar: Icon(Icons.check_circle, color: c.accentStrong, size: 18),
            label: Text(l.locCurrentNow),
          )
        else
          OutlinedButton(
            key: const Key('location-detail-use'),
            onPressed: () => _setCurrent(loc.id),
            child: Text(l.locCurrentUse),
          ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text(l.machSection, style: text.titleMedium)),
            for (final s in [ListStatus.COMPLETE, ListStatus.PARTIAL])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  key: Key('machines-status-${s.name}'),
                  label: Text(s == ListStatus.COMPLETE ? l.locDbStatusComplete : l.locDbStatusPartial),
                  selected: loc.effectiveMachinesStatus == s,
                  onSelected: (_) => _setMachinesStatus(loc, s),
                ),
              ),
            TextButton.icon(
              key: const Key('machine-add'),
              icon: const Icon(Icons.add),
              label: Text(l.machAdd),
              onPressed: () => _edit(loc),
            ),
          ],
        ),
        if (machines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(l.machEmpty, key: const Key('machines-empty'), style: text.bodySmall),
          ),
        for (final m in machines) _machineCard(context, l, c, loc, m, exercises),
      ],
    );
  }

  Future<void> _setCurrent(String id) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await setCurrentLocation(ref, id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  Widget _machineCard(
    BuildContext context,
    AppLocalizations l,
    AppColors c,
    GymLocation loc,
    GymMachine m,
    Map<String, Exercise> exercises,
  ) {
    final names = [
      for (final id in m.exerciseIds)
        if (exercises[id] != null) exerciseDisplayName(context, exercises[id]!),
    ];
    final steps = machineStepText(m);
    final unit = machineDisplayUnit(ref, m);
    // 기구 4단계: 연결 종목마다 기준 대비 비율 한 줄(누르면 비율 시트).
    final ratioLines = <({String exerciseId, String name, String line})>[
      for (final id in m.exerciseIds)
        if (exercises[id] != null)
          if (machineRatioLine(l, exerciseDisplayName(context, exercises[id]!), m.ratioFor(id)) case final line?)
            (exerciseId: id, name: exerciseDisplayName(context, exercises[id]!), line: line),
    ];
    return Dismissible(
      key: Key('machine-dismiss-${m.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: c.fail, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.surface),
      ),
      onDismissed: (_) => _delete(loc, m),
      child: Card(
        key: Key('machine-row-${m.id}'),
        margin: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => _edit(loc, editing: m),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(m.name, style: Theme.of(context).textTheme.titleMedium),
                          Container(
                            key: Key('machine-kind-tag-${m.id}'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(999)),
                            child: Text(machineKindLabel(l, m.kind), style: TextStyle(fontSize: 12, color: c.accentStrong)),
                          ),
                          if (m.needsReview)
                            Container(
                              key: Key('machine-review-badge-${m.id}'),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: c.fail.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                              child: Text(l.machNeedsReview, style: TextStyle(fontSize: 12, color: c.fail)),
                            ),
                          if (m.isoLateral)
                            Text(l.machIsoLateral, key: Key('machine-iso-mark-${m.id}'), style: TextStyle(fontSize: 11, color: c.fg2)),
                        ],
                      ),
                      if (m.brand != null || m.model != null)
                        Text(
                          [if (m.brand != null) m.brand!, if (m.model != null) m.model!].join(' '),
                          key: Key('machine-brand-model-${m.id}'),
                          style: TextStyle(fontSize: 13, color: c.fg2),
                        ),
                      if (names.isNotEmpty)
                        Text(names.join(' · '), key: Key('machine-exercises-${m.id}'), style: TextStyle(fontSize: 13, color: c.fg2)),
                      for (final r in ratioLines)
                        InkWell(
                          key: Key('machine-ratio-${m.id}-${r.exerciseId}'),
                          onTap: () => showMachineRatioSheet(
                            context,
                            ref,
                            location: loc,
                            machine: m,
                            exerciseId: r.exerciseId,
                            exerciseName: r.name,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(r.line, style: TextStyle(fontSize: 13, color: c.accentStrong)),
                          ),
                        ),
                      Text(
                        steps.isEmpty ? l.machStepsNone : steps,
                        key: Key('machine-steps-${m.id}'),
                        style: TextStyle(fontSize: 13, color: c.fg2),
                      ),
                      if (machineBasisLine(l, m, unit) case final line?)
                        Text(line, key: Key('machine-basis-${m.id}'), style: TextStyle(fontSize: 13, color: c.fg2)),
                      if (m.note != null) Text(m.note!, style: TextStyle(fontSize: 12, color: c.fg2)),
                    ],
                  ),
                ),
                RowMenu<String>(
                  key: Key('machine-menu-${m.id}'),
                  items: [
                    RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('machine-edit-${m.id}')),
                    RowMenuItem(value: 'merge', label: l.mergeMachineAction, key: Key('machine-merge-${m.id}')),
                    RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: Key('machine-delete-${m.id}')),
                  ],
                  onSelected: (v) => switch (v) {
                    'edit' => _edit(loc, editing: m),
                    'merge' => context.push(
                      Routes.exerciseMerge(
                        locationId: loc.id,
                        machineId: m.id,
                        intoId: m.exerciseIds.isEmpty ? null : m.exerciseIds.first,
                      ),
                    ),
                    _ => _delete(loc, m),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
