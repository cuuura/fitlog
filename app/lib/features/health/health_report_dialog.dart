// "지금 가져오기" 뒤에 보여 주는 결과 설명: 읽은 값 수·쓴 앱·가장 최근 측정·새로/이미/건너뜀·권한 없는 항목,
// 0건이면 이유 안내. "진단 정보 복사"로 같은 내용을 글로 복사한다.
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import 'health_import.dart';
import 'health_source.dart';

String healthMetricLabel(AppLocalizations l, HealthMetric m) => switch (m) {
  HealthMetric.weight => l.revCHealthMetricWeight,
  HealthMetric.bodyFat => l.revCHealthMetricBodyFat,
  HealthMetric.leanBodyMass => l.revCHealthMetricMuscle,
  HealthMetric.boneMass => l.revCHealthMetricBone,
  HealthMetric.bodyWater => l.revCHealthMetricWater,
  HealthMetric.bmr => l.revCHealthMetricBmr,
};

String healthOriginLabel(AppLocalizations l, String pkg) => switch (healthOriginOf(pkg)) {
  HealthOrigin.samsungHealth => l.revCHealthOriginSamsung,
  HealthOrigin.inbody => l.revCHealthOriginInbody,
  HealthOrigin.googleFit => l.revCHealthOriginGoogleFit,
  HealthOrigin.ownApp => l.revCHealthOriginOwn,
  HealthOrigin.unknown => l.revCHealthOriginUnknown,
  HealthOrigin.other => pkg,
};

/// 결과 본문(테스트에서도 그대로 그려 볼 수 있게 위젯으로 분리).
class HealthReportBody extends StatelessWidget {
  const HealthReportBody({super.key, required this.report});
  final HealthImportReport report;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final fmt = DateFormat.yMd(Localizations.localeOf(context).toString()).add_Hm();
    final r = report;
    final skipped = r.skippedOutOfRange + r.skippedOwn + r.skippedDeleted;
    final src = r.sources;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.revCHealthSummary(r.created + r.filled, r.alreadyImported, skipped),
          key: const Key('health-report-summary'),
          style: text.titleSmall,
        ),
        if (skipped > 0)
          Text(
            l.revCHealthSkippedDetail(r.skippedOutOfRange, r.skippedOwn, r.skippedDeleted),
            key: const Key('health-report-skipped'),
            style: text.bodySmall,
          ),
        const SizedBox(height: 12),
        Text(l.revCHealthRawTitle, style: text.labelLarge),
        for (final t in r.types)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${healthMetricLabel(l, t.metric)} · ${!t.granted
                  ? l.revCHealthTypeNoPermission
                  : t.error != null
                  ? l.revCHealthTypeError
                  : l.revCHealthTypeCount(t.raw)}',
              key: Key('health-report-type-${t.metric.name}'),
            ),
          ),
        const SizedBox(height: 12),
        Text(l.revCHealthSourcesTitle, style: text.labelLarge),
        Text(
          src.isEmpty ? '-' : src.entries.map((e) => '${healthOriginLabel(l, e.key)} ${e.value}').join(' · '),
          key: const Key('health-report-sources'),
        ),
        const SizedBox(height: 8),
        Text(
          l.revCHealthNewest(r.newest == null ? '-' : fmt.format(r.newest!.toLocal())),
          key: const Key('health-report-newest'),
        ),
        if (r.missingPermission.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            l.revCHealthMissingPermission(r.missingPermission.map((m) => healthMetricLabel(l, m)).join(', ')),
            key: const Key('health-report-missing'),
          ),
        ],
        if (r.failed.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(l.revCHealthFailedTypes(r.failed.map((m) => healthMetricLabel(l, m)).join(', ')), key: const Key('health-report-failed')),
        ],
        if (r.anyGranted && r.rawTotal == 0 && r.failed.isEmpty) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('health-report-zero-guide'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(l.revCHealthZeroGuide),
          ),
        ],
      ],
    );
  }
}

Future<void> showHealthReport(BuildContext context, HealthImportReport report) {
  final l = AppLocalizations.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('health-report-dialog'),
      title: Text(l.revCHealthReportTitle),
      content: SingleChildScrollView(child: HealthReportBody(report: report)),
      actions: [
        TextButton(
          key: const Key('health-report-copy'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: report.toDiagnosticText()));
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(l.diagCopied)));
            }
          },
          child: Text(l.diagCopy),
        ),
        TextButton(
          key: const Key('health-report-close'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.pop(ctx),
          child: Text(l.revCClose),
        ),
      ],
    ),
  );
}
