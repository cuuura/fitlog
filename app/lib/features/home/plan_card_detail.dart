// 홈 프로그램 카드(_PlanCard)를 눌러 다음 회차의 운동·세트를 펼쳐 보는 부분.
// 펼침 상태는 인스턴스 id별로 메모리에만 두어, 계획이 새로 불러와져도 유지된다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../programs/planned_session_view.dart';

/// 펼쳐 둔 프로그램 인스턴스 id들.
class PlanCardExpanded extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void toggle(String id) => state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
}

final planCardExpandedProvider = NotifierProvider<PlanCardExpanded, Set<String>>(PlanCardExpanded.new);

/// 카드 본문 전체를 누르는 영역. 물결은 카드 모서리에 맞춰 잘린다.
class PlanCardTap extends ConsumerWidget {
  const PlanCardTap({super.key, required this.instanceId, required this.enabled, required this.child});
  final String instanceId;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: enabled ? () => ref.read(planCardExpandedProvider.notifier).toggle(instanceId) : null,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

/// 카드 오른쪽 위 펼침 화살표.
class PlanExpandButton extends ConsumerWidget {
  const PlanExpandButton({super.key, required this.instanceId});
  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final open = ref.watch(planCardExpandedProvider.select((s) => s.contains(instanceId)));
    final label = open ? l.homePlanCollapse : l.homePlanExpand;
    return IconButton(
      key: Key('plan-expand-$instanceId'),
      tooltip: label,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(open ? Icons.expand_less : Icons.expand_more),
      onPressed: () => ref.read(planCardExpandedProvider.notifier).toggle(instanceId),
    );
  }
}

/// 펼쳤을 때 보이는 다음 회차의 운동·세트와 '프로그램 자세히'.
class PlanCardDetail extends ConsumerWidget {
  const PlanCardDetail({super.key, required this.instanceId, required this.next, required this.exerciseNames});
  final String instanceId;
  final PlannedWorkout next;
  final Map<String, Exercise> exerciseNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(planCardExpandedProvider.select((s) => s.contains(instanceId)))) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context);
    return Column(
      key: Key('plan-detail-body-$instanceId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlannedSessionView(
          plan: next,
          collapsible: true,
          title: l.revCTodayExercises,
          nameOf: (id) {
            final ex = id == null ? null : exerciseNames[id];
            return ex == null ? null : exerciseDisplayName(context, ex);
          },
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            key: Key('plan-detail-$instanceId'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => context.push(Routes.instanceDetail(instanceId)),
            child: Text(l.homePlanDetail),
          ),
        ),
      ],
    );
  }
}
