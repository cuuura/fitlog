// 다음 회차 한 개를 종목마다 세트 표로 보여 주는 화면(보기 전용). 바로 다음 회차일 때만 아래에 '이 회차 건너뛰기'.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'instance_detail_page.dart';
import 'planned_session_view.dart';
import 'program_common.dart';
import 'planned_session_lookup.dart';
import 'programs_providers.dart';

class PlannedSessionPage extends ConsumerWidget {
  const PlannedSessionPage({super.key, required this.instanceId, required this.planSeq});
  final String instanceId;
  final int planSeq;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(plannedSessionViewProvider((id: instanceId, seq: planSeq)));
    final view = async.value;
    final plan = view?.plan.where((w) => w.planSeq == planSeq).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(plan?.dayName ?? view?.instance.name ?? l.instanceTitle)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(instanceViewProvider(instanceId))),
        data: (v) => plan == null
            ? Center(child: Text(l.instanceNoNext))
            : _Body(view: v, plan: plan),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.view, required this.plan});
  final InstanceView view;
  final PlannedWorkout plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final defaultRest = ref.watch(settingsProvider.select((s) => s.defaultRestSec));
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              Text(
                planMetaText(l, plan, defaultRest),
                key: const Key('plan-page-meta'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.fg2),
              ),
              PlannedSessionView(
                plan: plan,
                nameOf: (id) => id == null ? null : view.exerciseNames[id]?.name(context),
                unchosenBuilder: (ctx, e) => planUnchosenRow(ctx, ref, view, plan, e),
              ),
            ],
          ),
        ),
        if (isSkippablePlan(view, plan))
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: OutlinedButton(
                key: const Key('plan-skip'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () async {
                  if (await skipPlannedWorkout(context, ref, view, plan) && context.mounted) {
                    context.canPop() ? context.pop() : context.go(Routes.instanceDetail(view.instance.id));
                  }
                },
                child: Text(l.planSkipThis),
              ),
            ),
          ),
      ],
    );
  }
}
