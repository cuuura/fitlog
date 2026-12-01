// 기록 탭 맨 위 요약 카드: 기간(1주·1개월·6개월·1년)별 총 볼륨·운동 횟수·하루 평균 볼륨.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../stats/stats_logic.dart';

class HistorySummaryCard extends ConsumerStatefulWidget {
  const HistorySummaryCard({super.key});

  @override
  ConsumerState<HistorySummaryCard> createState() => _HistorySummaryCardState();
}

class _HistorySummaryCardState extends ConsumerState<HistorySummaryCard> {
  VolumePeriod _period = VolumePeriod.month;

  String _label(AppLocalizations l, VolumePeriod p) => switch (p) {
    VolumePeriod.week => l.histSumWeek,
    VolumePeriod.month => l.histSumMonth,
    VolumePeriod.halfYear => l.histSumHalfYear,
    VolumePeriod.year => l.histSumYear,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(periodVolumeProvider(_period));
    // 서버를 못 읽으면(오프라인 등) 카드를 숨겨 기록 목록을 방해하지 않는다.
    if (async.hasError && !async.hasValue) return const SizedBox.shrink();
    final today = ref.watch(clockProvider)().toLocal();
    final totals = async.value == null ? null : periodTotals(async.value!, _period, today);
    final nf = NumberFormat('#,###');
    String kg(double v) => '${nf.format(v.round())}kg';

    Widget stat(String key, String label, String? value) => Expanded(
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.fg2)),
          const SizedBox(height: 4),
          Text(
            value ?? '-',
            key: Key(key),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppNum.style(context, 20, color: value == null ? c.fg2 : null),
          ),
        ],
      ),
    );

    return Card(
      key: const Key('history-summary'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final p in VolumePeriod.values)
                  ChoiceChip(
                    key: Key('history-summary-${p.name}'),
                    label: Text(_label(l, p)),
                    selected: _period == p,
                    onSelected: (_) => setState(() => _period = p),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat('history-summary-volume', l.histSumVolume, totals == null ? null : kg(totals.volumeKg)),
                stat('history-summary-count', l.histSumCount, totals == null ? null : l.histSumCountValue(totals.sessions)),
                stat('history-summary-avg', l.histSumAvg, totals == null ? null : kg(totals.dailyAvgKg)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
