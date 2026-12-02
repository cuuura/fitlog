// EXR-3 운동 화면 앱바에서 현재 장소를 바꾼다. 장소가 하나도 없으면 아무것도 그리지 않는다.
// v1.2 기구 2단계: 운동 중이면 세션의 장소(locationId)도 같이 바꾸고, 기구를 안 고른 카드는 새 장소 기준으로 다시 자동 선택한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/session_controller.dart';
import 'locations_logic.dart';

/// 장소 고르기 시트를 열어 현재 장소를 바꾼다. 운동 화면 앱바의 장소 칩과 운동 설정 시트의 '장소' 행이 쓴다.
Future<bool> pickSessionLocation(BuildContext context, WidgetRef ref) {
  final all = ref.read(locationsProvider).value ?? const <GymLocation>[];
  final session = ref.read(activeSessionProvider).value;
  final sessionLoc = session?.locationId == null ? null : all.where((l) => l.id == session!.locationId).firstOrNull;
  return _pick(context, ref, all, sessionLoc ?? ref.read(currentLocationProvider));
}

/// 운동 장소를 [locationId]로 바꾼다. 세션이 있으면 세션의 locationId 와 기구 자동 선택을 먼저 처리하고(로컬이라 오프라인에서도 된다),
/// 그다음 설정의 현재 장소를 저장한다(서버 저장 실패는 던진다: 호출 쪽이 알린다).
Future<void> switchLocationForSession(WidgetRef ref, String locationId) async {
  final s = ref.read(activeSessionProvider).value;
  if (s != null) await ref.read(sessionControllerProvider).changeSessionLocation(s, locationId);
  await setCurrentLocation(ref, locationId);
}

/// 홈·시작 미리보기 칩용: 세션과 무관하게 설정의 현재 장소만 바꾼다(계획을 다시 읽는다). 바뀌었으면 true.
Future<bool> pickCurrentLocation(BuildContext context, WidgetRef ref) {
  final all = ref.read(locationsProvider).value ?? const <GymLocation>[];
  return _pick(context, ref, all, ref.read(currentLocationProvider), apply: (id) => setCurrentLocation(ref, id));
}

Future<bool> _pick(
  BuildContext context,
  WidgetRef ref,
  List<GymLocation> all,
  GymLocation? current, {
  Future<void> Function(String id)? apply,
}) async {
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
  if (picked == null || picked == current?.id) return false;
  try {
    await (apply ?? (id) => switchLocationForSession(ref, id))(picked);
    return true;
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(l.settingsSaveFailed)));
    return false;
  }
}
