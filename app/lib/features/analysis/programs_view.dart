// 프로그램 회고 상세(목업 a4): 해 본 프로그램을 같은 잣대로 비교하는 표 + 하이라이트 3칸.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

class ProgramsView extends ConsumerWidget {
  const ProgramsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisProgramReviewProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(
          title: l.analysisProgramsTitle,
          sub: async.value == null ? null : l.analysisProgramsSub(async.value!.programs.length),
        ),
        const SizedBox(height: 16),
        AnAsync<ProgramReview>(
          value: async,
          onRetry: () => ref.invalidate(analysisProgramReviewProvider),
          isEmpty: (d) => d.programs.isEmpty,
          emptyText: l.analysisProgramsEmpty,
          builder: (context, d) => AnCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Table(d: d),
                const SizedBox(height: 16),
                _Highlights(d: d),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

const _w = [240.0, 150.0, 90.0, 110.0, 160.0, 130.0, 150.0];

class _Table extends ConsumerWidget {
  const _Table({required this.d});
  final ProgramReview d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final wu = analysisUnit(ref, null);
    final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2);
    Widget cell(int i, Widget child, {bool right = false}) =>
        SizedBox(
          width: _w[i],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
          ),
        );
    Widget h(int i, String t, {bool right = false}) => cell(i, Text(t, style: head), right: right);

    String pct(double? r) => r == null ? '–' : fmtPct(r);
    String period(ProgramReviewItem p) {
      final s = p.startDate == null ? '' : weekShort(p.startDate!);
      final e = p.endDate == null ? '' : weekShort(p.endDate!);
      return p.status == ProgramStatus.active || p.endDate == null ? '$s –' : '$s – $e · ${l.analysisWeeksN(p.weeks)}';
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        children: [
          Row(
            children: [
              h(0, l.analysisColProgram),
              h(1, l.analysisColPeriod),
              h(2, l.analysisColAttendance, right: true),
              h(3, l.analysisColSetSuccess, right: true),
              h(4, l.analysisColBig3, right: true),
              h(5, l.analysisColGain, right: true),
              h(6, l.analysisColEndFatigue),
            ],
          ),
          for (final p in d.programs)
            Container(
              key: Key('program-row-${p.instanceId}'),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
              child: Row(
                children: [
                  cell(
                    0,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
                        if (p.status == ProgramStatus.active) ...[const SizedBox(width: 6), AnChip(l.analysisProgramActive, tone: Tone.good)],
                      ],
                    ),
                  ),
                  cell(1, Text(period(p), style: const TextStyle(fontSize: 13))),
                  cell(2, Text(pct(p.attendance.rate), style: AppNum.style(context, 15)), right: true),
                  cell(3, Text(pct(p.setSuccess.rate), style: AppNum.style(context, 15)), right: true),
                  cell(
                    4,
                    Text(
                      (p.big3.startKg == null || p.big3.endKg == null)
                          ? '–'
                          : '${fmtKg(p.big3.startKg!, wu, withUnit: false)} → ${fmtKg(p.big3.endKg!, wu, withUnit: false)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    right: true,
                  ),
                  cell(
                    5,
                    Text(
                      p.big3.gainPerWeekKg == null
                          ? '–'
                          : '${fmtSigned(Units.toDisplay(p.big3.gainPerWeekKg!, wu))} ${Units.unitName(wu)}',
                      style: AppNum.style(context, 15),
                    ),
                    right: true,
                  ),
                  cell(
                    6,
                    Text(
                      p.endFatigue == null ? '–' : '${p.endFatigue!.score} ${levelText(l, p.endFatigue!.level)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Highlights extends ConsumerWidget {
  const _Highlights({required this.d});
  final ProgramReview d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final wu = analysisUnit(ref, null);
    final h = d.highlights;
    final best = d.byId(h.bestGainInstanceId);
    final steady = d.byId(h.mostConsistentInstanceId);
    final fail = h.mostFailedExercise;
    Widget block(String title, String? text, Key key) => Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        muted(context, text ?? l.analysisHighlightNone),
      ],
    );
    return AnColumns(
      wideAt: 700,
      children: [
        block(
          l.analysisHighlightBest,
          best == null || h.bestGainPerWeekKg == null
              ? null
              : l.analysisHighlightBestText(best.name, '${fmtSigned(Units.toDisplay(h.bestGainPerWeekKg!, wu))} ${Units.unitName(wu)}'),
          const Key('highlight-best'),
        ),
        block(
          l.analysisHighlightSteady,
          steady == null || h.mostConsistentRate == null ? null : l.analysisHighlightSteadyText(steady.name, fmtPct(h.mostConsistentRate!)),
          const Key('highlight-steady'),
        ),
        block(
          l.analysisHighlightFail,
          fail == null || fail.successRate == null ? null : l.analysisHighlightFailText(fail.nameKo, fmtPct(fail.successRate!)),
          const Key('highlight-fail'),
        ),
      ],
    );
  }
}
