// v1.2 이력: 진행 중 프로그램의 변경 이력(종류·주체·요약)과 변경 되돌리기, 원본이 바뀌었을 때의 안내 줄.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/api_client.dart' show ApiException;
import '../../../core/api/dto.dart' show WeightUnit;
import '../../../core/api/history_dto.dart';
import '../../../core/settings/settings_controller.dart';
import '../../../core/theme.dart';
import '../../../core/ui/confirm.dart';
import '../../../data/providers.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../instance_detail_page.dart' show refreshInstance;
import '../program_common.dart';
import '../programs_providers.dart';
import 'history_common.dart';

final instanceChangesProvider = FutureProvider.autoDispose.family<List<InstanceChange>, String>(
  (ref, instanceId) => ref.watch(programRepositoryProvider).listInstanceChanges(instanceId),
);

/// 인스턴스 상세의 메뉴 '변경 이력'이 연다.
Future<void> openInstanceHistory(BuildContext context, String instanceId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => InstanceHistoryPage(instanceId: instanceId)));

class InstanceHistoryPage extends ConsumerWidget {
  const InstanceHistoryPage({super.key, required this.instanceId});
  final String instanceId;

  Future<void> _revert(BuildContext context, WidgetRef ref, InstanceChange c) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(
      context,
      title: '${changeKindLabel(c.kind)}을(를) 되돌릴까요?',
      body: '이 변경 전 상태로 돌려요. 완료한 운동 기록은 바뀌지 않아요.',
      action: '되돌리기',
      confirmKey: const Key('revert-confirm-ok'),
    );
    if (!ok || !context.mounted) return;
    try {
      final msg = await ref.read(programRepositoryProvider).revertInstanceChange(instanceId, c.id);
      ref.invalidate(instanceChangesProvider(instanceId));
      await refreshInstance(ref, instanceId);
      messenger.showSnackBar(SnackBar(content: Text(msg ?? '되돌렸어요')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(historyErrorText(l, e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(instanceChangesProvider(instanceId));
    final view = ref.watch(instanceViewProvider(instanceId)).value;
    String liftName(String k) => view?.lifts[k]?.name(context) ?? k;
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    return Scaffold(
      appBar: AppBar(title: const Text('변경 이력')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => isHistoryUnsupported(e)
            ? const HistoryMessage(kHistoryUnsupported, key: Key('history-unsupported'))
            : ErrorRetry(error: e, onRetry: () => ref.invalidate(instanceChangesProvider(instanceId))),
        data: (list) {
          if (list.isEmpty) return const HistoryMessage('아직 변경 이력이 없어요', key: Key('history-empty'));
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: list.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: AppColors.of(context).line),
            itemBuilder: (context, i) {
              final c = list[i];
              return _ChangeRow(
                change: c,
                summary: describeChange(
                  c,
                  liftName: liftName,
                  unitOf: (k) => units[view?.lifts[k]?.exerciseId] ?? WeightUnit.KG,
                ),
                onRevert: c.revertable ? () => _revert(context, ref, c) : null,
              );
            },
          );
        },
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.change, required this.summary, required this.onRevert});
  final InstanceChange change;
  final String? summary;
  final VoidCallback? onRevert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final meta = [historyTime(change.createdAt), change.actorText].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      key: Key('change-row-${change.id}'),
      minVerticalPadding: 10,
      title: Row(
        children: [
          Flexible(child: Text(changeKindLabel(change.kind))),
          if (change.revertedBy != null) ...[
            const SizedBox(width: 8),
            Chip(
              key: Key('change-reverted-${change.id}'),
              label: const Text('되돌림'),
              visualDensity: VisualDensity.compact,
              side: BorderSide(color: c.line),
            ),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(meta, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
          if (summary != null) Text(summary!, style: theme.textTheme.bodyMedium),
          if (change.reason != null) Text(change.reason!, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
        ],
      ),
      trailing: onRevert == null
          ? null
          : TextButton(
              key: Key('change-revert-${change.id}'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onRevert,
              child: const Text('되돌리기'),
            ),
    );
  }
}

/// 원본 프로그램이 바뀌었을 때 진행 상세 위에 뜨는 줄. '최신 정의 적용'은 원본의 현재 정의로 이 진행의 정의를 바꾼다(다음 회차부터).
class StaleDefinitionBanner extends ConsumerWidget {
  const StaleDefinitionBanner({super.key, required this.instanceId, required this.programId, required this.refresh});
  final String instanceId;
  final String programId;

  /// 적용 뒤 계획 캐시·화면 갱신.
  final Future<void> Function() refresh;

  Future<void> _apply(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(
      context,
      title: '최신 정의를 적용할까요?',
      body: '원본 프로그램의 현재 정의로 바꿔요. 다음 회차부터 적용되고 완료한 운동 기록은 바뀌지 않아요.',
      action: '최신 정의 적용',
      confirmKey: const Key('stale-apply-confirm-ok'),
    );
    if (!ok || !context.mounted) return;
    try {
      final repo = ref.read(programRepositoryProvider);
      final p = await repo.getProgram(programId);
      await repo.replaceInstanceDefinition(instanceId, p.definition);
      await refresh();
      messenger.showSnackBar(const SnackBar(content: Text('최신 정의를 적용했어요')));
    } catch (e) {
      // 새 정의에 필요한 시작 무게가 없으면 서버가 400(details). 이 진행만 고치기에서 값을 넣게 안내한다.
      final msg = e is ApiException && e.details.isNotEmpty
          ? '새 정의에 필요한 시작 무게가 없어요. 메뉴의 \'이 진행만 고치기\'에서 넣어 주세요'
          : historyErrorText(l, e);
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    return Container(
      key: const Key('instance-stale-banner'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(color: c.surface2, border: Border.all(color: c.line), borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: c.fg2),
          const SizedBox(width: 10),
          const Expanded(child: Text('원본 프로그램이 바뀌었어요')),
          TextButton(
            key: const Key('instance-stale-apply'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => _apply(context, ref),
            child: const Text('최신 정의 적용'),
          ),
        ],
      ),
    );
  }
}
