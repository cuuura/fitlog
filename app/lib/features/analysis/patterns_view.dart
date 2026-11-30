// 성공 패턴 상세(목업 a6): 요일×종목 성공률 표, 쉰 날 수·운동 전 컨디션별 성공률(표본 수 포함).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

Tone rateTone(double r) => r >= 0.88 ? Tone.good : (r >= 0.8 ? Tone.caution : Tone.bad);

class PatternsView extends ConsumerWidget {
  const PatternsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisPatternsProvider);
    final d = async.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(title: l.analysisPatternsTitle, sub: d == null ? null : l.analysisPatternsSub(d.weeks, d.overall.sets)),
        const SizedBox(height: 16),
        AnAsync<SuccessPatterns>(
          value: async,
          onRetry: () => ref.invalidate(analysisPatternsProvider),
          isEmpty: (d) => d.overall.sets == 0,
          emptyText: l.analysisPatternsEmpty,
          builder: (context, d) => AnColumns(
            flex: const [7, 5],
            children: [
              _HeatCard(d: d),
              AnStack(
                children: [
                  AnCard(
                    key: const Key('patterns-rest'),
                    title: l.analysisPatternsRest,
                    child: d.restDays.isEmpty
                        ? muted(context, l.analysisPatternsNoSample)
                        : Column(
                            children: [
                              for (final b in d.restDays) _BucketBar(label: restBucketText(l, b.bucket), b: b),
                            ],
                          ),
                  ),
                  AnCard(
                    key: const Key('patterns-readiness'),
                    title: l.analysisPatternsReadiness,
                    child: d.readiness.isEmpty
                        ? muted(context, l.analysisPatternsReadinessOff)
                        : Column(
                            children: [
                              for (final b in d.readiness) _BucketBar(label: readinessBucketText(l, b.bucket), b: b),
                            ],
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BucketBar extends StatelessWidget {
  const _BucketBar({required this.label, required this.b});
  final String label;
  final PatternBucket b;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final r = b.rate ?? 0;
    return MiniBar(
      label: label,
      labelWidth: 56,
      fraction: r,
      color: toneColor(c, rateTone(r)),
      value: '${fmtPct(r)} · ${l.analysisSetsN(b.sets)}',
    );
  }
}

class _HeatCard extends StatelessWidget {
  const _HeatCard({required this.d});
  final SuccessPatterns d;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    // 가장 약한 칸을 한 줄로 알려 준다.
    final weakest = d.weekdayExercise.where((x) => x.rate != null).fold<PatternCell?>(
      null,
      (a, x) => (a == null || x.rate! < a.rate!) ? x : a,
    );
    final weakestName = weakest == null ? null : d.exercises.where((e) => e.exerciseId == weakest.exerciseId).firstOrNull?.nameKo;
    return AnCard(
      title: l.analysisHeatTitle,
      child: d.exercises.isEmpty
          ? muted(context, l.analysisPatternsNoSample)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Table(
                    key: const Key('patterns-heat'),
                    defaultColumnWidth: const FixedColumnWidth(58),
                    columnWidths: const {0: FixedColumnWidth(110)},
                    children: [
                      TableRow(
                        children: [
                          const SizedBox.shrink(),
                          for (var wd = 1; wd <= 7; wd++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Center(child: Text(weekdayShort(l, wd), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.fg2))),
                            ),
                        ],
                      ),
                      for (final e in d.exercises)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                              child: Text(e.nameKo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            for (var wd = 1; wd <= 7; wd++) _cell(context, d.cell(e.exerciseId, wd)),
                          ],
                        ),
                    ],
                  ),
                ),
                if (weakest != null && weakestName != null) ...[
                  const SizedBox(height: 12),
                  muted(
                    context,
                    l.analysisReasonWeakestCell(weekdayShort(l, weakest.weekday), weakestName, fmtNum(weakest.rate! * 100)),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _cell(BuildContext context, PatternCell? cell) {
    final c = AppColors.of(context);
    final r = cell?.rate;
    if (r == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Center(child: Text('–', style: TextStyle(color: c.fg2))),
      );
    }
    final color = toneColor(c, rateTone(r));
    return Container(
      color: color.withValues(alpha: r >= 0.88 ? 0.28 : 0.22),
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Center(child: Text(fmtPct(r), style: AppNum.style(context, 15))),
    );
  }
}
