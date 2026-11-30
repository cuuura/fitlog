// EXR-3 MY 탭 아래 '운동 장소': 목록(기본 표시, ⋮ 수정·삭제), 추가는 전체 시트.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/ids.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'location_sheet.dart';
import 'locations_labels.dart';
import 'locations_logic.dart';

class LocationsPage extends StatelessWidget {
  const LocationsPage({super.key});

  // 탭 전용 ScaffoldMessenger: 되돌리기 스낵바가 셸 Scaffold에 가려지지 않게 한다.
  @override
  Widget build(BuildContext context) => ScaffoldMessenger(child: const _LocationsView());
}

class _LocationsView extends ConsumerWidget {
  const _LocationsView();

  Future<void> _setCurrent(BuildContext context, WidgetRef ref, String? id) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final s = ref.read(settingsProvider);
      await ref.read(settingsProvider.notifier).update(s.copyWith(currentLocationId: () => id));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, GymLocation loc, bool wasCurrent) async {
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
    if (wasCurrent && context.mounted) await _setCurrent(context, ref, null);
    showUndoSnack(
      messenger,
      l,
      message: l.locDeleted(loc.name),
      onUndo: () async {
        // 서버에서는 지워졌으므로 같은 내용으로 새로 만든다(id는 새로).
        final restored = await repo.create(GymLocation(
          id: newId(),
          name: loc.name,
          isDefault: loc.isDefault,
          barKg: loc.barKg,
          plates: loc.plates,
          dumbbells: loc.dumbbells,
          equipment: loc.equipment,
        ));
        ref.invalidate(locationsProvider);
        if (wasCurrent) {
          final s = ref.read(settingsProvider);
          await ref.read(settingsProvider.notifier).update(s.copyWith(currentLocationId: () => restored.id));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(locationsProvider);
    final all = async.value ?? const <GymLocation>[];
    final current = ref.watch(currentLocationProvider);

    Future<void> add() async {
      if (all.length >= maxLocations) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.locLimit(maxLocations))));
        return;
      }
      await showLocationSheet(context);
    }

    return Scaffold(
        appBar: AppBar(
          title: Text(l.locTitle),
          actions: [
            IconButton(key: const Key('locations-add'), tooltip: l.locAdd, icon: const Icon(Icons.add), onPressed: add),
          ],
        ),
        body: async.isLoading && all.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : all.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l.locEmpty, key: const Key('locations-empty'), textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(key: const Key('locations-empty-add'), onPressed: add, child: Text(l.locAdd)),
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  for (final loc in all)
                    Card(
                      key: Key('location-row-${loc.id}'),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () => _setCurrent(context, ref, loc.id),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                          child: Row(
                            children: [
                              Icon(
                                loc.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                                color: loc.id == current?.id ? c.accentStrong : c.fg2,
                              ),
                              const SizedBox(width: 12),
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
                                            decoration: BoxDecoration(
                                              color: c.accentSoft,
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              l.locDefaultBadge,
                                              style: TextStyle(fontSize: 12, color: c.accentStrong),
                                            ),
                                          ),
                                      ],
                                    ),
                                    Text(
                                      loc.equipment.isEmpty
                                          ? l.locNoEquipment
                                          : loc.equipment.map((e) => equipmentLabel(l, e)).join(' · '),
                                      style: TextStyle(fontSize: 13, color: c.fg2),
                                    ),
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
                                onSelected: (v) => v == 'edit'
                                    ? showLocationSheet(context, editing: loc)
                                    : _delete(context, ref, loc, loc.id == current?.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
    );
  }
}
