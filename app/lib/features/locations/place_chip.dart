// v1.2 묶음 2 1-1: 홈·시작 미리보기의 📍 장소 칩. 현재 장소 이름(없으면 '장소'), 누르면 장소 고르기 → 현재 장소 변경(계획 다시 읽음).
// 장소가 하나도 없으면 아무것도 그리지 않는다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'location_switch.dart';
import 'locations_logic.dart';

class PlaceChip extends ConsumerWidget {
  const PlaceChip({super.key, this.onChanged});

  /// 장소가 바뀌고 계획을 다시 읽은 뒤(미리보기 시트가 처방을 다시 그리는 데 쓴다).
  final Future<void> Function()? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final loc = ref.watch(currentLocationProvider);
    final colors = AppColors.of(context);
    return Tooltip(
      message: l.homeLocationChipTip,
      child: ActionChip(
        key: const Key('place-chip'),
        visualDensity: VisualDensity.compact,
        avatar: Icon(Icons.place_outlined, size: 16, color: loc == null ? null : colors.accent),
        label: Text(loc?.name ?? l.sessionLocationChipNone, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: loc == null ? null : colors.accentSoft,
        onPressed: () async {
          final changed = await pickCurrentLocation(context, ref);
          if (changed) await onChanged?.call();
        },
      ),
    );
  }
}
