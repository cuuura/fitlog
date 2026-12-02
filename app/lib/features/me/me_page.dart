import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/big3.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/one_rm_calc.dart';
import '../../core/theme.dart';
import '../profile/body_sheet.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../deletion_requests/deletion_providers.dart';
import '../records/one_rm_sheet.dart';
import '../stats/summary_card.dart';
import '../session/session_format.dart';
import '../sync_status/sync_status_indicator.dart';
import '../web/web_mode.dart';
import 'big3_level_badge.dart';
import 'big3_logic.dart';
import 'big3_page.dart';
import 'body_mini_chart.dart';

/// 항목마다 가장 최근 값(체중·체지방률·골격근량은 따로 잰 날이 다를 수 있다).
typedef LatestBody = ({BodyMeasurement? weight, BodyMeasurement? fat, BodyMeasurement? muscle});

final _measurementsProvider = StreamProvider.autoDispose<List<BodyMeasurement>>(
  (ref) => ref.watch(bodyRepositoryProvider).watchMeasurements(),
);

final _latestBodyProvider = Provider.autoDispose<AsyncValue<LatestBody>>(
  (ref) => ref.watch(_measurementsProvider).whenData(
    (l) => (
      weight: l.where((m) => m.weightKg != null).firstOrNull,
      fat: l.where((m) => m.bodyFatPct != null).firstOrNull,
      muscle: l.where((m) => m.skeletalMuscleKg != null).firstOrNull,
    ),
  ),
);

/// 하단 내비 'MY' 탭: 프로필 요약과 신체·프로필·AI·내보내기·설정 진입.
String _trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final s = ref.watch(settingsProvider);
    ref.watch(authControllerProvider);
    final me = ref.read(authControllerProvider.notifier).me;
    final pending = ref.watch(pendingDeletionCountProvider).value ?? 0;

    final name = me == null ? l.meGuestName : (me.displayName ?? me.username ?? me.email);
    final sub = me == null ? null : (me.isPasswordAccount ? me.username : me.email);

    final profileParts = [
      if (s.heightCm != null) l.meHeight(_trim(s.heightCm!)),
      if (s.birthYear != null) l.meBirthYear(s.birthYear!),
    ];

    Widget tile({
      required Key key,
      required IconData icon,
      required String title,
      String? subtitle,
      Widget? badge,
      required String route,
    }) =>
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => context.push(route),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(icon, color: c.accentStrong),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          if (subtitle != null)
                            Text(subtitle, style: TextStyle(fontSize: 13, color: c.fg2)),
                        ],
                      ),
                    ),
                    if (badge != null) ...[badge, const SizedBox(width: 8)],
                    Icon(Icons.chevron_right, color: c.fg2),
                  ],
                ),
              ),
            ),
          ),
        );

    // 웹 넓은 화면에서는 목록이 화면 끝까지 늘어나지 않게 가운데 720px 로 둔다.
    final wideWeb = useWideWeb(context, ref);
    Widget framed(Widget list) => wideWeb
        ? Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              key: const Key('me-web-frame'),
              constraints: const BoxConstraints(maxWidth: 720),
              child: list,
            ),
          )
        : list;

    return Scaffold(
      appBar: AppBar(title: Text(l.meTitle), actions: const [SyncStatusIndicator()]),
      body: framed(ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            key: const Key('me-header'),
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: c.accentSoft,
                child: Icon(Icons.person, color: c.accentStrong, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, key: const Key('me-name'), style: Theme.of(context).textTheme.titleLarge),
                    if (sub != null) Text(sub, key: const Key('me-sub'), style: TextStyle(color: c.fg2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _BodyCard(),
          const _Big3Card(),
          const SummaryCard(),
          tile(
            key: const Key('me-locations'),
            icon: Icons.place_outlined,
            title: l.locTitle,
            subtitle: l.locSubtitle,
            route: Routes.locations,
          ),
          tile(
            key: const Key('me-profile'),
            icon: Icons.badge_outlined,
            title: l.meSectionProfile,
            subtitle: profileParts.isEmpty ? l.meProfileEmpty : profileParts.join(' · '),
            route: Routes.profile,
          ),
          tile(
            key: const Key('me-ai'),
            icon: Icons.auto_awesome_outlined,
            title: l.meSectionAi,
            subtitle: l.meAiSubtitle,
            badge: pending > 0
                ? Container(
                    key: const Key('me-ai-badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: c.aiSoft, borderRadius: BorderRadius.circular(12)),
                    child: Text(l.meAiPending(pending),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ai)),
                  )
                : null,
            route: Routes.ai,
          ),
          tile(
            key: const Key('me-export'),
            icon: Icons.ios_share,
            title: l.meSectionExport,
            subtitle: l.meExportSubtitle,
            route: Routes.export,
          ),
          tile(
            key: const Key('me-settings'),
            icon: Icons.settings_outlined,
            title: l.meSectionSettings,
            subtitle: l.meSettingsSubtitle,
            route: Routes.settings,
          ),
        ],
      )),
    );
  }
}

/// "합계 422.5 kg · 체중의 5.3배". 체중 배수는 합계가 있고 체중이 있을 때만.
String _totalLine(AppLocalizations l, List<Big3Current?> cur, WeightUnit unit, double? weightKg) {
  final t = big3Total(cur);
  final base = big3TotalLabel(l, t, unit);
  final mult = bodyweightMultiple(t.kg, weightKg);
  return mult == null ? base : '$base · ${l.meBig3Multiple(mult.toStringAsFixed(2))}';
}

/// MY 탭의 '3대 운동 1RM' 카드: 현재 값과 합계, 입력 버튼. 탭하면 추이 화면.
class _Big3Card extends ConsumerWidget {
  const _Big3Card();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    const totalUnit = WeightUnit.KG; // 합계는 kg
    final async = ref.watch(big3CurrentsProvider);
    final cur = async.value;

    Widget cell(int i) {
      final lift = big3Lifts[i];
      final unit = ref.watch(exerciseUnitProvider(lift.id));
      final v = cur?[i];
      final muted = v == null || !v.measured;
      return Expanded(
        child: Column(
          key: Key('me-big3-${lift.key}'),
          children: [
            Text(lift.shortName(l), style: TextStyle(fontSize: 13, color: c.fg2)),
            const SizedBox(height: 4),
            Text(
              v == null ? '-' : Units.format(v.kg, unit, withUnit: unit == WeightUnit.LB),
              style: AppNum.style(context, 26, color: muted ? c.fg2 : null),
            ),
            const SizedBox(height: 2),
            Text(
              v == null
                  ? (async.isLoading ? '' : l.big3NoRecord)
                  : (v.calculated ? l.big3SrcCalculated : v.measured ? l.big3SrcMeasured : l.big3SrcEstimated)(
                      shortDate(v.date.toLocal()),
                    ),
              style: TextStyle(fontSize: 12, color: v != null && v.measured ? c.accentStrong : c.fg2),
            ),
          ],
        ),
      );
    }

    return Card(
      key: const Key('me-big3'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => context.push(Routes.big3),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.fitness_center, color: c.accentStrong),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(l.big3Title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  Text(l.big3ViewTrend, style: TextStyle(fontSize: 13, color: c.fg2)),
                  Icon(Icons.chevron_right, color: c.fg2),
                ],
              ),
              const SizedBox(height: 12),
              if (async.hasError)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    isOfflineError(async.error) ? l.progressOffline : l.big3CardError,
                    key: const Key('me-big3-error'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.fg2),
                  ),
                )
              else
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (var i = 0; i < 3; i++) cell(i)]),
              const SizedBox(height: 12),
              if (cur != null) Big3LevelBadge(totalKg: big3Total(cur).kg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cur == null ? '' : _totalLine(l, cur, totalUnit, ref.watch(_latestBodyProvider).value?.weight?.weightKg),
                      key: const Key('me-big3-total'),
                      style: TextStyle(fontSize: 14, color: c.fg2),
                    ),
                  ),
                  FilledButton.tonal(
                    key: const Key('me-big3-add'),
                    onPressed: () => showAddOneRmSheet(context, exerciseId: big3Ids.first, choices: big3Ids),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [const Icon(Icons.add, size: 18), const SizedBox(width: 4), Text(l.big3Add)],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// MY 탭 '내 수치' 카드: 체중·BMI(분류)·체지방률·골격근량. +로 입력 시트, 탭하면 이력·그래프.
class _BodyCard extends ConsumerStatefulWidget {
  const _BodyCard();

  @override
  ConsumerState<_BodyCard> createState() => _BodyCardState();
}

class _BodyCardState extends ConsumerState<_BodyCard> {
  /// 칸 아래로 추이 그래프가 펼쳐진 지표. 같은 칸을 다시 누르면 접는다.
  BodyMetric? _open;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final s = ref.watch(settingsProvider);
    const unit = WeightUnit.KG; // 체중·근육량은 kg 고정
    final latest = ref.watch(_latestBodyProvider).value;
    final w = latest?.weight?.weightKg;
    final h = s.heightCm;
    final bmi = w == null || h == null ? null : bmiOf(w, h);
    final cls = bmi == null
        ? null
        : switch (bmiClass(bmi)) {
            BmiClass.under => l.meBmiUnder,
            BmiClass.normal => l.meBmiNormal,
            BmiClass.preObese => l.meBmiPre,
            BmiClass.obese => l.meBmiObese,
          };

    Widget cell(String key, String label, String? value, {String? sub, BodyMetric? metric}) {
      final col = Column(
        key: Key(key),
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: c.fg2)),
          const SizedBox(height: 4),
          Text(value ?? '-', style: AppNum.style(context, 24, color: value == null ? c.fg2 : null)),
          if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: c.fg2)),
          if (metric != null)
            Icon(_open == metric ? Icons.expand_less : Icons.expand_more, size: 16, color: c.fg2),
        ],
      );
      return Expanded(
        child: metric == null
            ? col
            : InkWell(
                key: Key('$key-tap'),
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => setState(() => _open = _open == metric ? null : metric),
                child: col,
              ),
      );
    }

    final open = _open;
    final openTitle = switch (open) {
      BodyMetric.weight => l.meBodyCellWeight,
      BodyMetric.fat => l.bodyMetricFat,
      BodyMetric.muscle => l.bodyMetricMuscle,
      null => '',
    };

    return Card(
      key: const Key('me-body'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => context.push(Routes.body),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.monitor_weight_outlined, color: c.accentStrong),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(l.meSectionBody, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  IconButton(
                    key: const Key('me-body-add'),
                    tooltip: l.meBodyAddTooltip,
                    style: IconButton.styleFrom(backgroundColor: c.accentSoft, foregroundColor: c.accentStrong),
                    icon: const Icon(Icons.add),
                    onPressed: () => showBodySheet(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    cell('me-body-weight', l.meBodyCellWeight, w == null ? null : Units.format(w, unit, withUnit: false),
                        sub: w == null ? null : (unit == WeightUnit.KG ? 'kg' : 'lb'), metric: BodyMetric.weight),
                    cell('me-body-bmi', l.bodyMetricBmi, bmi?.toStringAsFixed(1), sub: cls),
                    cell('me-body-fat', l.bodyMetricFat, latest?.fat == null ? null : latest!.fat!.bodyFatPct!.toStringAsFixed(1),
                        sub: latest?.fat == null ? null : '%', metric: BodyMetric.fat),
                    cell('me-body-muscle', l.bodyMetricMuscle,
                        latest?.muscle == null ? null : Units.format(latest!.muscle!.skeletalMuscleKg!, unit, withUnit: false),
                        sub: latest?.muscle == null ? null : (unit == WeightUnit.KG ? 'kg' : 'lb'),
                        metric: BodyMetric.muscle),
                  ],
                ),
              ),
              if (open != null)
                BodyMiniChart(
                  metric: open,
                  title: l.meBodyChartTitle(openTitle),
                  list: ref.watch(_measurementsProvider).value ?? const [],
                  onAdd: () => showBodySheet(context),
                ),
              if (bmi != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                  child: Text(l.meBmiNote, key: const Key('me-bmi-note'), style: TextStyle(fontSize: 12, color: c.fg2)),
                ),
              if (latest?.weight == null && latest?.fat == null && latest?.muscle == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                  child: Text(l.meBodyEmpty, style: TextStyle(fontSize: 13, color: c.fg2)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
