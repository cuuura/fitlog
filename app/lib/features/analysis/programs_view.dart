// 프로그램 회고 상세(목업 a4): 해 본 프로그램을 같은 잣대로 비교하는 표 + 하이라이트 3칸.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/api/dto.dart' show WeightUnit;
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../export/csv_build.dart';
import '../export/export_saver.dart';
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
          actions: [
            if (async.value != null && async.value!.programs.isNotEmpty) _CsvButton(d: async.value!),
          ],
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

/// 회고 표 그대로 CSV(UTF-8 BOM). 화면과 같은 글자·단위.
String programReviewCsv(AppLocalizations l, ProgramReview d, WeightUnit wu) => buildCsv([
  [
    l.analysisColProgram,
    l.analysisColPeriod,
    l.analysisColAttendance,
    l.analysisColSetSuccess,
    l.analysisColBig3,
    l.analysisColGain,
    l.analysisColEndFatigue,
  ],
  for (final p in d.programs)
    [
      p.name,
      _period(l, p),
      _pct(p.attendance.rate),
      _pct(p.setSuccess.rate),
      _big3(p, wu),
      _gain(p, wu),
      _fatigue(l, p),
    ],
]);

String _pct(double? r) => r == null ? '–' : fmtPct(r);

String _period(AppLocalizations l, ProgramReviewItem p) {
  final s = p.startDate == null ? '' : weekShort(p.startDate!);
  final e = p.endDate == null ? '' : weekShort(p.endDate!);
  return p.status == ProgramStatus.active || p.endDate == null ? '$s –' : '$s – $e · ${l.analysisWeeksN(p.weeks)}';
}

String _big3(ProgramReviewItem p, WeightUnit wu) => (p.big3.startKg == null || p.big3.endKg == null)
    ? '–'
    : '${fmtKg(p.big3.startKg!, wu, withUnit: false)} → ${fmtKg(p.big3.endKg!, wu, withUnit: false)}';

String _gain(ProgramReviewItem p, WeightUnit wu) =>
    p.big3.gainPerWeekKg == null ? '–' : '${fmtSigned(Units.toDisplay(p.big3.gainPerWeekKg!, wu))} ${Units.unitName(wu)}';

String _fatigue(AppLocalizations l, ProgramReviewItem p) =>
    p.endFatigue == null ? '–' : '${p.endFatigue!.score} ${levelText(l, p.endFatigue!.level)}';

class _CsvButton extends ConsumerStatefulWidget {
  const _CsvButton({required this.d});
  final ProgramReview d;

  @override
  ConsumerState<_CsvButton> createState() => _CsvButtonState();
}

class _CsvButtonState extends ConsumerState<_CsvButton> {
  bool _failed = false;

  Future<void> _run() async {
    final l = AppLocalizations.of(context);
    final wu = analysisUnit(ref, null);
    final d = ref.read(clockProvider)().toLocal();
    final ymd = '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    try {
      await ref
          .read(exportSaverProvider)
          .save(fileName: 'fitlog-programs-$ymd.csv', content: programReviewCsv(l, widget.d, wu), mimeType: 'text/csv;charset=utf-8');
      if (mounted) setState(() => _failed = false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_failed) Padding(padding: const EdgeInsets.only(right: 8), child: Text(l.exportFailed, style: TextStyle(color: AppColors.of(context).fail))),
        OutlinedButton.icon(
          key: const Key('programs-csv'),
          onPressed: _run,
          icon: const Icon(Icons.download, size: 18),
          label: Text(l.webTableCsv),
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

    String pct(double? r) => _pct(r);
    String period(ProgramReviewItem p) => _period(l, p);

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
                      _big3(p, wu),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    right: true,
                  ),
                  cell(
                    5,
                    Text(
                      _gain(p, wu),
                      style: AppNum.style(context, 15),
                    ),
                    right: true,
                  ),
                  cell(
                    6,
                    Text(
                      _fatigue(l, p),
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
              : [
                  l.analysisHighlightBestText(best.name, '${fmtSigned(Units.toDisplay(h.bestGainPerWeekKg!, wu))} ${Units.unitName(wu)}'),
                  // 낮은 무게에서 시작한 프로그램은 초보 효과일 수 있다.
                  if (h.bestGainLowStart) l.ovLowStart,
                ].join('\n'),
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
