// 분석 상세 화면 틀: 위쪽 "‹ 분석" + 갈래 이름 + 같은 갈래 도구 칩, 아래는 도구별 본문.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart' show analysisMemberIdProvider;
import 'analysis_text.dart';
import 'analysis_widgets.dart';
import 'balance_view.dart';
import 'fatigue_view.dart';
import 'goal_view.dart';
import 'intensity_view.dart';
import 'patterns_view.dart';
import 'plateau_view.dart';
import 'programs_view.dart';
import 'strength_view.dart';

class AnalysisDetailPage extends ConsumerWidget {
  const AnalysisDetailPage({super.key, required this.tool});

  /// 경로 조각: strength, plateau, balance, intensity, programs, goal, patterns, muscle-fatigue.
  final String tool;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memberId = ref.watch(analysisMemberIdProvider);
    final home = AnalysisTool.homePath(memberId);
    final l = AppLocalizations.of(context);
    final t = AnalysisTool.fromSlug(tool);
    // 돌아가는 화면의 제목과 같은 이름.
    final back = memberId == null ? l.analysisTitle : l.ovMemberTitle;
    if (t == null) {
      return AnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnChip(back, key: const Key('analysis-back'), leading: Icons.chevron_left, onTap: () => context.go(home)),
            const SizedBox(height: 24),
            Text(l.analysisUnknownTool, key: const Key('analysis-unknown-tool')),
          ],
        ),
      );
    }
    return AnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AnChip(back, key: const Key('analysis-back'), leading: Icons.chevron_left, onTap: () => context.go(home)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: muted(context, groupLabel(l, t.group), size: 13),
              ),
              for (final s in t.siblings)
                AnChip(s.label(l), tone: s == t ? Tone.good : Tone.neutral, selected: s == t, onTap: s == t ? null : () => context.go(s.pathFor(memberId))),
            ],
          ),
          const SizedBox(height: 20),
          KeyedSubtree(key: ValueKey(t), child: _body(t)),
        ],
      ),
    );
  }

  Widget _body(AnalysisTool t) => switch (t) {
    AnalysisTool.strength => const StrengthView(),
    AnalysisTool.plateau => const PlateauView(),
    AnalysisTool.balance => const BalanceView(),
    AnalysisTool.intensity => const IntensityView(),
    AnalysisTool.programs => const ProgramsView(),
    AnalysisTool.goal => const GoalView(),
    AnalysisTool.patterns => const PatternsView(),
    AnalysisTool.muscleFatigue => const FatigueView(),
  };
}
