// v1.2 3차 PRG-20/21: 선택형 보조 슬롯 고르기와 사다리 표시(contracts/v1.2/slots-timed.md §1·§3).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/program_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/at_location_badge.dart';
import 'program_common.dart';
import 'programs_providers.dart';

/// 슬롯 시트가 돌려주는 특수 값(종목 id가 아님).
const kSlotSkip = '\u0000skip';
const kSlotBrowse = '\u0000browse';

/// 계획의 종목 한 줄 이름. 안 고른 슬롯은 슬롯 라벨, 사다리면 '푸시업 · 2/3단계'.
String plannedTitle(AppLocalizations l, PlannedExercise e, String? exerciseName) {
  final base = e.exerciseId == null ? (e.slot?.label ?? e.key) : (exerciseName ?? e.key);
  final lad = e.ladder;
  if (lad == null) return base;
  return l.ladderName(base, l.ladderStage(lad.index + 1, lad.count));
}

enum SlotResult { chosen, skipped, cancelled }

/// 슬롯 후보를 보여 주고 고르면 swap(앞으로 계속)을 호출한다.
/// [allowSkip]이면 시트에 '이번엔 건너뛰고 시작'이 생긴다(운동 시작 흐름).
/// 진행 중 세션이 있으면 서버가 409를 주므로 그때는 안내만 하고 cancelled.
Future<SlotResult> chooseSlot(
  BuildContext context,
  WidgetRef ref, {
  required String instanceId,
  required String liftKey,
  required String label,
  bool allowSkip = false,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final repo = ref.read(programRepositoryProvider);
  var items = const <SlotCandidate>[];
  try {
    items = await repo.slotCandidates(instanceId, liftKey);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorMessage(l, e, fallback: l.slotChooseFailed))));
    return SlotResult.cancelled;
  }
  if (!context.mounted) return SlotResult.cancelled;
  var pick = await showFormSheet<String>(
    context,
    builder: (_) => SlotCandidateSheet(label: label, items: items, allowSkip: allowSkip),
  );
  if (pick == null) return SlotResult.cancelled;
  if (pick == kSlotSkip) return SlotResult.skipped;
  if (pick == kSlotBrowse) {
    pick = await router.push<String>(Routes.pickExercise);
    if (pick == null) return SlotResult.cancelled;
  }
  try {
    await repo.swapLift(instanceId, liftKey, pick);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(slotErrorMessage(l, e))));
    return SlotResult.cancelled;
  }
  try {
    await ref.read(planCacheProvider).refresh(instanceId: instanceId);
  } catch (_) {}
  ref.invalidate(instanceViewProvider(instanceId));
  ref.invalidate(instanceListProvider);
  return SlotResult.chosen;
}

/// swap 실패 문구. 409(그 회차 세션이 진행 중)는 따로 안내한다.
String slotErrorMessage(AppLocalizations l, Object e) {
  if (e is ApiException && e.statusCode == 409) return l.slotConflict;
  return errorMessage(l, e, fallback: l.slotChooseFailed);
}

class SlotCandidateSheet extends StatelessWidget {
  const SlotCandidateSheet({super.key, required this.label, required this.items, this.allowSkip = false});
  final String label;
  final List<SlotCandidate> items;
  final bool allowSkip;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.slotSheetTitle(label), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Flexible(
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(l.slotNoCandidates, key: const Key('slot-empty'), style: TextStyle(color: c.fg2)),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final it in items)
                          ListTile(
                            key: ValueKey('slot-cand-${it.exerciseId}'),
                            contentPadding: EdgeInsets.zero,
                            title: Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [Text(it.nameKo), AtLocationBadge(atLocation: it.atLocation, idKey: it.exerciseId)],
                            ),
                            trailing: it.recent
                                ? Chip(
                                    key: ValueKey('slot-recent-${it.exerciseId}'),
                                    label: Text(l.slotRecent),
                                    visualDensity: VisualDensity.compact,
                                  )
                                : null,
                            onTap: () => Navigator.of(context).pop(it.exerciseId),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('slot-browse'),
              onPressed: () => Navigator.of(context).pop(kSlotBrowse),
              child: Text(l.slotBrowseAll),
            ),
            if (allowSkip)
              TextButton(
                key: const ValueKey('slot-skip'),
                onPressed: () => Navigator.of(context).pop(kSlotSkip),
                child: Text(l.slotSkipStart),
              ),
          ],
        ),
      ),
    );
  }
}

/// 정의의 슬롯 lift 한 개(맞추기 화면용).
class SlotDef {
  const SlotDef({required this.key, required this.label, required this.dayName});
  final String key;
  final String label;
  final String dayName;
}

/// 프로그램 정의에서 슬롯 lift를 모은다(정의 순서). 슬롯이 없으면 빈 목록.
List<SlotDef> programSlots(Map<String, Object?> def) {
  final lifts = (def['lifts'] as Map?) ?? const {};
  final out = <SlotDef>[];
  for (final e in lifts.entries) {
    final lift = e.value;
    if (lift is! Map) continue;
    final slot = lift['slot'];
    if (slot is! Map) continue;
    final key = '${e.key}';
    out.add(SlotDef(key: key, label: '${slot['label'] ?? key}', dayName: _dayNameOf(def, key)));
  }
  return out;
}

String _dayNameOf(Map<String, Object?> def, String liftKey) {
  for (final d in programDays(def)) {
    for (final ex in (d['exercises'] as List? ?? const [])) {
      if (ex is Map && ex['lift'] == liftKey) return '${d['name'] ?? d['key']}';
    }
  }
  return '';
}
