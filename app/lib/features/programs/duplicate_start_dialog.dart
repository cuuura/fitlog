// 같은 프로그램이 이미 진행 중(ACTIVE·PAUSED)인데 또 시작할 때 묻는 창. 확인창은 2지선다라 3지선다는 여기서 만든다.
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart';
import '../../l10n/gen/app_localizations.dart';
import 'programs_providers.dart';

enum DuplicateStartChoice { endOldAndStart, startTogether, cancel }

/// 시작하려는 프로그램과 같은 programId의 진행 중·일시정지 인스턴스(시작일 빠른 순). 없으면 빈 목록.
List<Instance> duplicateRunning(List<RunningProgram> running, String programId) => [
  for (final r in running)
    if (r.instance.programId == programId && r.instance.status != InstanceStatus.FINISHED) r.instance,
]..sort((a, b) => a.startDate.compareTo(b.startDate));

/// 바깥 탭·뒤로가기는 취소로 본다.
Future<DuplicateStartChoice> showDuplicateStartDialog(BuildContext context, {required String programName, required DateTime startDate}) async {
  final r = await showDialog<DuplicateStartChoice>(
    context: context,
    builder: (c) {
      final l = AppLocalizations.of(c);
      void pop(DuplicateStartChoice v) => Navigator.of(c).pop(v);
      return AlertDialog(
        key: const Key('dup-start-dialog'),
        title: Text(l.dupStartTitle),
        content: Text(l.dupStartBody(programName, formatDate(startDate))),
        actions: [
          TextButton(key: const Key('dup-start-cancel'), onPressed: () => pop(DuplicateStartChoice.cancel), child: Text(l.commonCancel)),
          OutlinedButton(
            key: const Key('dup-start-together'),
            onPressed: () => pop(DuplicateStartChoice.startTogether),
            child: Text(l.dupStartTogether),
          ),
          FilledButton(
            key: const Key('dup-start-end-old'),
            onPressed: () => pop(DuplicateStartChoice.endOldAndStart),
            child: Text(l.dupStartEndOld),
          ),
        ],
      );
    },
  );
  return r ?? DuplicateStartChoice.cancel;
}
