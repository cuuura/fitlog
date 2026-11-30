// STA-5 요약 화면: 주/월 전환, 지난 기간 대비, 1RM 변화 목록, 체중 변화, 부위별 볼륨으로 이동.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../me/big3_page.dart' show isOfflineError;
import 'stats_logic.dart';
import 'summary_widgets.dart';

class SummaryPage extends ConsumerStatefulWidget {
  const SummaryPage({super.key});

  @override
  ConsumerState<SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends ConsumerState<SummaryPage> {
  SummaryPeriod _period = SummaryPeriod.WEEK;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = ref.watch(exerciseUnitProvider(null));
    final key = (period: _period, date: ref.watch(todayKeyProvider));
    final async = ref.watch(periodSummaryProvider(key));

    Widget content() {
      if (async.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isOfflineError(async.error) ? l.statsOffline : l.statsError,
                  key: const Key('summary-error'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('summary-retry'),
                  onPressed: () => ref.invalidate(periodSummaryProvider(key)),
                  child: Text(l.commonRetry),
                ),
              ],
            ),
          ),
        );
      }
      final s = async.value;
      if (s == null) return const Center(child: CircularProgressIndicator());
      final prevName = _period == SummaryPeriod.WEEK ? l.statsPrevWeek : l.statsPrevMonth;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.statsRange(s.from, s.to), key: const Key('summary-range'), style: TextStyle(color: c.fg2)),
          const SizedBox(height: 12),
          SummaryMetrics(summary: s, unit: unit),
          if (s.previous != null) ...[
            const SizedBox(height: 8),
            Text(l.statsVsPrevious(prevName), style: TextStyle(fontSize: 12, color: c.fg2)),
          ],
          const SizedBox(height: 24),
          Text(l.statsOneRmChanges, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (s.oneRmChanges.isEmpty)
            Text(l.statsNoOneRm, key: const Key('summary-no-1rm'), style: TextStyle(color: c.fg2))
          else
            for (final ch in s.oneRmChanges)
              ListTile(
                key: Key('summary-1rm-${ch.exerciseId}'),
                contentPadding: EdgeInsets.zero,
                title: Text(ch.nameKo),
                subtitle: Text(
                  '${Units.format(ch.fromKg, ref.watch(exerciseUnitProvider(ch.exerciseId)), withUnit: false)} → ${Units.format(ch.toKg, ref.watch(exerciseUnitProvider(ch.exerciseId)))}',
                ),
                trailing: Text(
                  '${ch.deltaKg >= 0 ? '▲' : '▼'} ${Units.format(ch.deltaKg.abs(), ref.watch(exerciseUnitProvider(ch.exerciseId)))}',
                  style: TextStyle(color: ch.deltaKg >= 0 ? c.accentStrong : c.warn),
                ),
                onTap: () => context.push(Routes.exerciseProgress(ch.exerciseId)),
              ),
          const SizedBox(height: 24),
          Text(l.statsBodyweightChange, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (s.bodyweight == null)
            Text(l.statsNoBodyweight, key: const Key('summary-no-bw'), style: TextStyle(color: c.fg2))
          else
            _bodyweight(l, c, s.bodyweight!, unit),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            key: const Key('summary-to-volume'),
            icon: const Icon(Icons.bar_chart),
            label: Text(l.statsMuscleVolume),
            onPressed: () => context.push(Routes.muscleVolume),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l.statsCardTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedButton<SummaryPeriod>(
              key: const Key('summary-period'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: SummaryPeriod.WEEK, label: Text(l.statsWeek)),
                ButtonSegment(value: SummaryPeriod.MONTH, label: Text(l.statsMonth)),
              ],
              selected: {_period},
              onSelectionChanged: (v) => setState(() => _period = v.first),
            ),
          ),
          Expanded(child: content()),
        ],
      ),
    );
  }

  Widget _bodyweight(AppLocalizations l, AppColors c, BodyweightChange b, WeightUnit unit) {
    final d = b.toKg - b.fromKg;
    return Row(
      key: const Key('summary-bw'),
      children: [
        Text(
          '${Units.format(b.fromKg, unit, withUnit: false)} → ${Units.format(b.toKg, unit)}',
          style: AppNum.style(context, 18),
        ),
        const SizedBox(width: 12),
        if (d.abs() >= 0.05)
          Text(
            '${d > 0 ? '▲' : '▼'} ${Units.format(d.abs(), unit)}',
            style: TextStyle(color: c.fg2),
          ),
      ],
    );
  }
}
