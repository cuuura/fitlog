// v1.2 묶음 2 1-3: 후보 행의 '이 헬스장'(기구 연결) / '장비 있음'(장비 충족) 작은 배지. 모르면(null) 아무것도 그리지 않는다.
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';

class AtLocationBadge extends StatelessWidget {
  const AtLocationBadge({super.key, required this.atLocation, this.idKey});
  final AtLocation? atLocation;

  /// 행마다 구분하는 키 꼬리(예: 종목 id). 테스트용.
  final String? idKey;

  @override
  Widget build(BuildContext context) {
    final at = atLocation;
    if (at == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final machine = at == AtLocation.MACHINE;
    return Container(
      key: Key('at-location-${machine ? 'machine' : 'equipment'}${idKey == null ? '' : '-$idKey'}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: machine ? c.accentSoft : c.surface3,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        machine ? l.atLocationMachine : l.atLocationEquipment,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: machine ? c.accentStrong : c.fg2),
      ),
    );
  }
}
