// 설정 화면의 v2.0 트레이너 구역: "트레이너 모드" 스위치와 "내 트레이너" 줄.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import 'trainer_providers.dart';

/// 설정 ListView 에 펼쳐 넣는 줄들(계정 구역 안, 동기화 줄 다음).
List<Widget> trainerSettingsSection(BuildContext context, WidgetRef ref) {
  final l = AppLocalizations.of(context);
  final mode = ref.watch(trainerModeProvider);
  return [
    if (mode.showToggle)
      SwitchListTile(
        key: const Key('trainerMode'),
        title: Text(l.trainerModeTitle),
        subtitle: Text(l.trainerModeDesc),
        value: mode.enabled,
        onChanged: (v) => _toggle(context, ref, v),
      ),
    ListTile(
      key: const Key('myTrainersTile'),
      title: Text(l.myTrainersTitle),
      subtitle: Text(l.myTrainersTileDesc),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(Routes.myTrainers),
    ),
  ];
}

Future<void> _toggle(BuildContext context, WidgetRef ref, bool enabled) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(trainerModeProvider.notifier).setEnabled(enabled);
  } catch (e) {
    // 끄기가 막히면(활성 회원 있음 409) 서버 문구를 그대로 보여 준다.
    final msg = e is ApiException && e.code == 'HAS_ACTIVE_MEMBERS' && e.message.isNotEmpty
        ? e.message
        : (e is ApiException && e.code == 'HAS_ACTIVE_MEMBERS' ? l.trainerModeHasMembers : l.settingsActionFailed);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
}
