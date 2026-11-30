// EXR-3 운동 화면 앱바에서 현재 장소를 바꾼다. 장소가 하나도 없으면 아무것도 그리지 않는다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'locations_logic.dart';

class LocationSwitchButton extends ConsumerWidget {
  const LocationSwitchButton({super.key});

  Future<void> _pick(BuildContext context, WidgetRef ref, List<GymLocation> all, GymLocation? current) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showFormSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(l.locSwitchTitle, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final loc in all)
                    ListTile(
                      key: Key('switch-location-${loc.id}'),
                      leading: Icon(loc.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                      title: Text(loc.name),
                      onTap: () => Navigator.of(ctx).pop(loc.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || picked == current?.id) return;
    try {
      final s = ref.read(settingsProvider);
      await ref.read(settingsProvider.notifier).update(s.copyWith(currentLocationId: () => picked));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final current = ref.watch(currentLocationProvider);
    final l = AppLocalizations.of(context);
    return IconButton(
      key: const Key('session-location'),
      tooltip: current == null ? l.locSwitchTitle : l.locSwitchCurrent(current.name),
      icon: const Icon(Icons.place_outlined),
      onPressed: () => _pick(context, ref, all, current),
    );
  }
}
