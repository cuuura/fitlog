// 프로그램 추가 시트 "다른 방법으로 추가" 목록에 끼우는 한 줄. 누르면 시트를 닫고 요청 문구 화면으로 간다.
import 'package:material_ui/material_ui.dart';

import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';

class AiPromptEntryTile extends StatelessWidget {
  const AiPromptEntryTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return ListTile(
      key: const Key('programs-ai-prompt'),
      minVerticalPadding: 8,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(Icons.psychology_outlined, color: c.ai),
      title: Text(l.aiPromptTitle),
      subtitle: Text(l.progAiPromptHint),
      trailing: Icon(Icons.chevron_right, color: c.fg2),
      onTap: () => Navigator.of(context).pop(Routes.aiProgramPrompt),
    );
  }
}
