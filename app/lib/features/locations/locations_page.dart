// EXR-3 MY 탭 아래 '운동 장소': 목록(이름·주소·기구 수, ⋮ 수정·삭제), 추가는 전체 시트, 누르면 상세(보유 기구).
// 넓은 화면(>= 900)은 두 단: 왼쪽 장소 목록, 오른쪽 고른 장소의 상세.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/ids.dart';
import '../../core/theme.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'location_detail.dart';
import 'location_sheet.dart';
import 'map_picker.dart';
import 'locations_labels.dart';
import 'locations_logic.dart';

/// 이 폭 이상이면 목록과 상세를 나란히 둔다.
const locationsWideBreakpoint = 900.0;

class LocationsPage extends StatelessWidget {
  const LocationsPage({super.key});

  // 탭 전용 ScaffoldMessenger: 되돌리기 스낵바가 셸 Scaffold에 가려지지 않게 한다.
  @override
  Widget build(BuildContext context) => ScaffoldMessenger(child: const _LocationsView());
}

class _LocationsView extends ConsumerStatefulWidget {
  const _LocationsView();

  @override
  ConsumerState<_LocationsView> createState() => _LocationsViewState();
}

class _LocationsViewState extends ConsumerState<_LocationsView> {
  /// 넓은 화면에서 오른쪽에 보이는 장소. 없으면 현재 장소, 그것도 없으면 첫 장소.
  String? _selectedId;

  Future<void> _setCurrent(String? id) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await setCurrentLocation(ref, id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  Future<void> _delete(GymLocation loc, bool wasCurrent) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(locationRepositoryProvider);
    try {
      await repo.delete(loc.id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.commonError)));
      return;
    }
    ref.invalidate(locationsProvider);
    if (_selectedId == loc.id) setState(() => _selectedId = null);
    if (wasCurrent && mounted) await _setCurrent(null);
    showUndoSnack(
      messenger,
      l,
      message: l.locDeleted(loc.name),
      onUndo: () async {
        // 서버에서는 지워졌으므로 같은 내용(주소·기구 포함)으로 새로 만든다(id는 새로).
        final restored = await repo.create(
          GymLocation(
            id: newId(),
            name: loc.name,
            isDefault: loc.isDefault,
            barKg: loc.barKg,
            plates: loc.plates,
            dumbbells: loc.dumbbells,
            equipment: loc.equipment,
            address: loc.address,
            lat: loc.lat,
            lng: loc.lng,
            placeProvider: loc.placeProvider,
            placeId: loc.placeId,
            machines: loc.machines,
            dumbbellsStatus: loc.dumbbellsStatus,
            platesStatus: loc.platesStatus,
            equipmentStatus: loc.equipmentStatus,
            machinesStatus: loc.machinesStatus,
          ),
        );
        ref.invalidate(locationsProvider);
        if (wasCurrent) await setCurrentLocation(ref, restored.id);
      },
    );
  }

  String _sub(AppLocalizations l, GymLocation loc) {
    final equip = loc.equipment.isEmpty ? l.locNoEquipment : loc.equipment.map((e) => equipmentLabel(l, e)).join(' · ');
    return loc.machines.isEmpty ? equip : '$equip · ${l.locMachineCount(loc.machines.length)}';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(locationsProvider);
    final all = async.value ?? const <GymLocation>[];
    final current = ref.watch(currentLocationProvider);
    final wide = MediaQuery.sizeOf(context).width >= locationsWideBreakpoint;
    final selected = all.where((e) => e.id == _selectedId).firstOrNull ?? current ?? all.firstOrNull;

    Future<void> add() async {
      if (all.length >= maxLocations) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.locLimit(maxLocations))));
        return;
      }
      await showLocationSheet(context);
    }

    final mapOn = ref.watch(placesConfigProvider).value?.map ?? false;

    // 지도에서 고른 곳으로 새 장소 시트를 연다(이름·주소가 채워진 채). 뒤로 가면 아무 일 없다.
    Future<void> findOnMap() async {
      if (all.length >= maxLocations) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.locLimit(maxLocations))));
        return;
      }
      final place = await ref.read(mapPickerLauncherProvider)(context, lat: current?.lat, lng: current?.lng);
      if (place == null || !context.mounted) return;
      await showLocationSheet(context, prefill: place);
    }

    void open(GymLocation loc) {
      if (wide) {
        setState(() => _selectedId = loc.id);
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LocationDetailPage(locationId: loc.id)));
      }
    }

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (mapOn)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              key: const Key('locations-map-find'),
              icon: const Icon(Icons.map_outlined),
              label: Text(l.mapFindGym),
              onPressed: findOnMap,
            ),
          ),
        for (final loc in all)
          Card(
            key: Key('location-row-${loc.id}'),
            margin: const EdgeInsets.only(bottom: 8),
            color: wide && loc.id == selected?.id ? c.accentSoft : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => open(loc),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Row(
                  children: [
                    IconButton(
                      key: Key('location-current-${loc.id}'),
                      tooltip: l.locCurrentUse,
                      onPressed: () => _setCurrent(loc.id),
                      icon: Icon(
                        loc.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: loc.id == current?.id ? c.accentStrong : c.fg2,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(loc.name, style: Theme.of(context).textTheme.titleMedium),
                              if (loc.isDefault)
                                Container(
                                  key: Key('location-default-${loc.id}'),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(999)),
                                  child: Text(l.locDefaultBadge, style: TextStyle(fontSize: 12, color: c.accentStrong)),
                                ),
                            ],
                          ),
                          if (loc.address != null)
                            Text(
                              loc.address!,
                              key: Key('location-address-${loc.id}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: c.fg2),
                            ),
                          Text(_sub(l, loc), key: Key('location-sub-${loc.id}'), style: TextStyle(fontSize: 13, color: c.fg2)),
                        ],
                      ),
                    ),
                    RowMenu<String>(
                      key: Key('location-menu-${loc.id}'),
                      items: [
                        RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('location-edit-${loc.id}')),
                        RowMenuItem(
                          value: 'delete',
                          label: l.commonDelete,
                          destructive: true,
                          key: Key('location-delete-${loc.id}'),
                        ),
                      ],
                      onSelected: (v) =>
                          v == 'edit' ? showLocationSheet(context, editing: loc) : _delete(loc, loc.id == current?.id),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    final Widget body;
    if (async.isLoading && all.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (all.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.locEmpty, key: const Key('locations-empty'), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(key: const Key('locations-empty-add'), onPressed: add, child: Text(l.locAdd)),
              if (mapOn) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('locations-map-find'),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(l.mapFindGym),
                  onPressed: findOnMap,
                ),
              ],
            ],
          ),
        ),
      );
    } else if (wide) {
      body = Row(
        key: const Key('locations-two-pane'),
        children: [
          SizedBox(width: 380, child: list),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const SizedBox.shrink()
                : LocationDetailPane(key: ValueKey('pane-${selected.id}'), locationId: selected.id),
          ),
        ],
      );
    } else {
      body = list;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l.locTitle),
        actions: [
          IconButton(key: const Key('locations-add'), tooltip: l.locAdd, icon: const Icon(Icons.add), onPressed: add),
        ],
      ),
      body: body,
    );
  }
}
