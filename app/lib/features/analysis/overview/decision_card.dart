// 판단 카드: 왼쪽에 결론과 진행 중 프로그램 버튼, 오른쪽에 다섯 항목(서버 순서: 바꿀 것이 앞).
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import 'overview_text.dart';

class DecisionCard extends StatelessWidget {
  const DecisionCard({super.key, required this.data, required this.memberMode});
  final AnalysisOverview data;

  /// 트레이너가 회원 분석을 보는 중: 회원의 프로그램 화면으로 가는 버튼이 없다.
  final bool memberMode;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final d = data.decision;
    final program = data.program;
    final narrowScreen = MediaQuery.sizeOf(context).width < 600;

    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          memberMode ? l.ovDecisionTitleMember : l.ovDecisionTitle,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.accentStrong),
        ),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: Text(
            headlineText(l, d),
            key: const Key('decision-headline'),
            style: TextStyle(fontSize: narrowScreen ? 22 : 25, fontWeight: FontWeight.w700, height: 1.35),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          decisionSummary(l, d),
          key: const Key('decision-summary'),
          style: const TextStyle(fontSize: 14.5, height: 1.55),
        ),
        if (!memberMode && program != null && program.instanceId.isNotEmpty) ...[
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('decision-view-program'),
            onPressed: () => context.push(Routes.instanceDetail(program.instanceId)),
            child: Text(l.ovViewProgram),
          ),
        ],
      ],
    );

    final rows = d.items.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, item) in d.items.indexed) _ItemRow(item: item, basis: data.musclesBasis, first: i == 0),
            ],
          );

    return Container(
      key: const Key('decision-card'),
      padding: EdgeInsets.all(narrowScreen ? 14 : 20),
      decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: LayoutBuilder(
        builder: (context, box) {
          if (rows == null) return head;
          if (box.maxWidth >= 820) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: head),
                const SizedBox(width: 32),
                Expanded(flex: 8, child: rows),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [head, const SizedBox(height: 16), rows],
          );
        },
      ),
    );
  }
}

IconData _actionIcon(DecisionAction a) => switch (a) {
  DecisionAction.add => Icons.add,
  DecisionAction.reduce => Icons.remove,
  DecisionAction.lower => Icons.arrow_downward,
  DecisionAction.changeReps => Icons.swap_vert,
  DecisionAction.replace => Icons.swap_horiz,
  DecisionAction.deload => Icons.hotel_outlined,
  _ => Icons.arrow_forward,
};

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.basis, required this.first});
  final DecisionItem item;
  final MusclesBasis basis;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final label = Text(decisionKeyText(l, item.key), style: TextStyle(fontSize: 14, color: c.fg2));
    final text = actionText(l, item);
    // 바꿀 것은 채운 알약 + 아이콘으로 눈에 띄게, 유지·판단 전은 보통 글씨.
    final Widget action = item.isChange
        ? Align(
            alignment: Alignment.centerLeft,
            child: Container(
              key: Key('decision-change-${item.key.name}'),
              padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_actionIcon(item.action), size: 16, color: c.accentStrong),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      text,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.accentStrong),
                    ),
                  ),
                ],
              ),
            ),
          )
        : Text(
            text,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: item.action == DecisionAction.wait ? c.fg2 : c.fg,
            ),
          );
    final why = Text(reasonText(l, item, basis: basis), style: const TextStyle(fontSize: 14, height: 1.5));
    return Container(
      key: Key('decision-item-${item.key.name}'),
      padding: EdgeInsets.fromLTRB(0, first ? 0 : 10, 0, 10),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: c.accent.withValues(alpha: 0.3))),
            ),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= 520 * scale) {
            final actionWidth = (box.maxWidth >= 600 * scale ? 240.0 : 180.0) * scale;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: 78 * scale, child: label),
                const SizedBox(width: 14),
                SizedBox(width: actionWidth, child: action),
                const SizedBox(width: 14),
                Expanded(child: why),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(width: 78 * scale, child: label),
                  const SizedBox(width: 10),
                  Expanded(child: action),
                ],
              ),
              const SizedBox(height: 4),
              why,
            ],
          );
        },
      ),
    );
  }
}
