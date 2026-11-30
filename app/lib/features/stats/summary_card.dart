// STA-5 MY 탭 '주간·월간 요약' 카드: 이번 주 요약과 지난주 대비 ▲▼. 누르면 요약 화면.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../me/big3_page.dart' show isOfflineError;
import 'stats_logic.dart';
import 'summary_widgets.dart';

class SummaryCard extends ConsumerWidget {
  const SummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = ref.watch(settingsProvider.select((s) => s.weightUnit));
    final key = (period: SummaryPeriod.WEEK, date: ref.watch(todayKeyProvider));
    final async = ref.watch(periodSummaryProvider(key));

    Widget body() {
      if (async.hasError) {
        return Text(
          isOfflineError(async.error) ? l.statsOffline : l.statsError,
          key: const Key('me-summary-error'),
          style: TextStyle(color: c.fg2),
        );
      }
      final s = async.value;
      if (s == null) return const SizedBox(height: 40, child: Center(child: CircularProgressIndicator()));
      if (s.sessions == 0) {
        return Text(l.statsEmptyWeek, key: const Key('me-summary-empty'), style: TextStyle(color: c.fg2));
      }
      return SummaryMetrics(summary: s, unit: unit, keyPrefix: 'me-summary');
    }

    return Card(
      key: const Key('me-summary'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => context.push(Routes.summary),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.insights_outlined, color: c.accentStrong),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(l.statsCardTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  Text(l.statsThisWeek, style: TextStyle(fontSize: 13, color: c.fg2)),
                  Icon(Icons.chevron_right, color: c.fg2),
                ],
              ),
              const SizedBox(height: 12),
              body(),
            ],
          ),
        ),
      ),
    );
  }
}
