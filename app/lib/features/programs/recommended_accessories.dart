// PRG-9 추천 보조운동(서버 계산). 프로그램 인스턴스 상세와 보조 종목 추가 시트에서 이유 한 줄과 함께 보여 주고, 누르면 추가한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/at_location_badge.dart';
import '../locations/locations_logic.dart';

/// 인스턴스의 추천 목록. 오프라인·오류면 빈 목록(구역을 숨긴다). 현재 장소가 있으면 locationId로 넘긴다.
final accessoryRecsProvider = FutureProvider.autoDispose.family<List<AccessoryRecommendation>, String>((
  ref,
  instanceId,
) async {
  final loc = ref.watch(currentLocationProvider);
  try {
    return await ref.watch(programRepositoryProvider).recommendAccessories(instanceId, locationId: loc?.id);
  } catch (_) {
    return const <AccessoryRecommendation>[];
  }
}, retry: (_, _) => null);

/// 추천 한 줄 목록. 비어 있으면 아무것도 그리지 않는다.
class RecommendedAccessories extends ConsumerWidget {
  const RecommendedAccessories({super.key, required this.instanceId, required this.onPick, this.title = true});
  final String instanceId;
  final void Function(AccessoryRecommendation rec) onPick;

  /// 제목 줄을 그릴지(시트 안에서는 따로 그릴 수 있다).
  final bool title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = ref.watch(accessoryRecsProvider(instanceId)).value ?? const <AccessoryRecommendation>[];
    if (recs.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Column(
      key: const Key('acc-recs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(l.accRecTitle, style: Theme.of(context).textTheme.titleSmall),
          ),
        for (final r in recs)
          ListTile(
            key: Key('acc-rec-${r.exerciseId}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_awesome_outlined, color: c.accentStrong, size: 20),
            title: Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [Text(r.nameKo), AtLocationBadge(atLocation: r.atLocation, idKey: r.exerciseId)],
            ),
            subtitle: Text(r.reason),
            trailing: const Icon(Icons.add),
            onTap: () => onPick(r),
          ),
      ],
    );
  }
}
