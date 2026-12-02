// 장소 확장 묶음 1(contracts/v1.2/location-uses-bundle1.md 3-2): 기록 목록·달력 날짜·상세 머리의 "📍 장소 이름".
// 삭제된 장소는 회색 "이름(삭제됨)". 이름은 서버가 준 값(삭제된 장소도), 없으면 내 장소 목록에서 찾는다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/locations_logic.dart';

/// 표시할 장소 문구와 삭제 여부. 표시할 게 없으면 null.
({String text, bool deleted})? sessionLocationLabel(
  AppLocalizations l, {
  required String? locationId,
  String? serverName,
  bool serverDeleted = false,
  required List<GymLocation> locations,
}) {
  if (locationId == null) return null;
  final found = locations.where((e) => e.id == locationId).firstOrNull;
  if (found != null && !serverDeleted) return (text: found.name, deleted: false);
  // 장소 목록이 비어 있으면(오프라인·캐시 없음) 지워졌는지 알 수 없다: 서버가 알려 준 것만 쓴다.
  final deleted = serverDeleted || locations.isNotEmpty;
  final name = serverName;
  if (!deleted) return name == null || name.isEmpty ? null : (text: name, deleted: false);
  return (text: name == null || name.isEmpty ? l.histLocDeletedNoName : l.histLocDeleted(name), deleted: true);
}

class SessionLocationLine extends ConsumerWidget {
  const SessionLocationLine({
    super.key,
    required this.locationId,
    this.serverName,
    this.serverDeleted = false,
    this.fontSize = 12,
  });
  final String? locationId;
  final String? serverName;
  final bool serverDeleted;
  final double fontSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = sessionLocationLabel(
      AppLocalizations.of(context),
      locationId: locationId,
      serverName: serverName,
      serverDeleted: serverDeleted,
      locations: ref.watch(locationsProvider).value ?? const <GymLocation>[],
    );
    if (label == null) return const SizedBox.shrink();
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        '📍 ${label.text}',
        key: const Key('session-location-line'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: fontSize, color: label.deleted ? c.fg2.withValues(alpha: 0.55) : c.fg2),
      ),
    );
  }
}
