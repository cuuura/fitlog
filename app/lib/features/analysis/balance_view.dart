// 부위·근력 균형 상세(목업 a2): 비율마다 권장 범위 띠 + 현재 값 점, 부족 부위와 추천 보조 운동.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

class BalanceView extends ConsumerWidget {
  const BalanceView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisBalanceProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(title: l.analysisBalanceTitle, sub: l.analysisBalanceSub(async.value?.weeks ?? 4)),
        const SizedBox(height: 16),
        AnAsync<BalanceResult>(
          value: async,
          onRetry: () => ref.invalidate(analysisBalanceProvider),
          isEmpty: (d) => d.ratios.isEmpty || d.ratios.every((r) => r.status == RatioStatus.noData),
          emptyText: l.analysisBalanceEmpty,
          builder: (context, d) => AnColumns(
            flex: const [7, 5],
            children: [
              AnCard(
                padding: 12,
                child: Column(children: [for (final r in d.ratios) _RatioRow(r: r)]),
              ),
              _SideCards(d: d),
            ],
          ),
        ),
      ],
    );
  }
}

String _valueText(BalanceRatio r) {
  final v = r.value;
  if (v == null) return '–';
  return r.kind == 'E1RM' ? fmtNum(v, digits: 2) : '1 : ${fmtNum(v, digits: 2)}';
}

String _rangeText(BalanceRatio r) {
  final range = '${fmtNum(r.rangeMin, digits: 2)}~${fmtNum(r.rangeMax, digits: 2)}';
  return r.kind == 'E1RM' ? range : '1 : $range';
}

class _RatioRow extends StatelessWidget {
  const _RatioRow({required this.r});
  final BalanceRatio r;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final dot = switch (r.status) {
      RatioStatus.inRange => c.accent,
      RatioStatus.low || RatioStatus.high => c.fail,
      _ => c.fg2,
    };
    // 가로축: 0 ~ (권장 최대의 1.7배 또는 값의 1.1배 중 큰 쪽).
    final axisMax = [r.rangeMax * 1.7, (r.value ?? 0) * 1.1, 0.01].reduce((a, b) => a > b ? a : b);
    double pos(double v) => (v / axisMax).clamp(0.0, 1.0).toDouble();
    return Container(
      key: Key('balance-row-${r.key}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: LayoutBuilder(
        builder: (context, box) {
          final label = SizedBox(
            width: box.maxWidth >= 480 ? 170 : 120,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ratioName(l, r.key), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                muted(context, l.analysisRecommended(_rangeText(r))),
              ],
            ),
          );
          return Row(
            children: [
              label,
              const SizedBox(width: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, tb) {
                    final w = tb.maxWidth;
                    return SizedBox(
                      height: 22,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 3,
                            height: 16,
                            child: Container(decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(8))),
                          ),
                          Positioned(
                            left: w * pos(r.rangeMin),
                            width: w * (pos(r.rangeMax) - pos(r.rangeMin)),
                            top: 3,
                            height: 16,
                            child: Container(
                              key: Key('balance-band-${r.key}'),
                              decoration: BoxDecoration(
                                color: c.accent.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          if (r.value != null)
                            Positioned(
                              left: w * pos(r.value!) - 11,
                              top: 0,
                              child: Container(
                                key: Key('balance-dot-${r.key}'),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: dot,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Theme.of(context).colorScheme.surface, width: 3),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 78,
                child: Text(_valueText(r), textAlign: TextAlign.right, style: AppNum.style(context, 17)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SideCards extends ConsumerWidget {
  const _SideCards({required this.d});
  final BalanceResult d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final out = d.ratios.where((r) => r.outOfRange).toList();
    final lacking = <String>{for (final r in out) ...r.lackingMuscles};
    final instanceId = ref.watch(analysisActiveInstanceIdProvider).value;
    return AnStack(
      children: [
        AnCard(
          key: const Key('balance-out-card'),
          title: l.analysisBalanceOutTitle(out.length),
          trailing: out.isEmpty ? null : AnChip(l.analysisBalanceLacking, tone: Tone.bad),
          child: out.isEmpty
              ? muted(context, l.analysisBalanceAllIn)
              : muted(context, l.analysisBalanceOutText(lacking.map((m) => muscleName(l, m)).join(' · '))),
        ),
        if (d.suggestions.isNotEmpty)
          AnCard(
            key: const Key('balance-suggestions'),
            title: l.analysisSuggestTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final s in d.suggestions)
                  AnRow(s.nameKo, l.analysisSuggestSets(fmtNum(s.deficitSets))),
                // 보조 운동 추가는 진행 중 프로그램 화면의 추천 목록(기존 흐름)에서 한다.
                if (instanceId != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      key: const Key('balance-add-program'),
                      onPressed: () => context.push(Routes.instanceDetail(instanceId)),
                      child: Text(l.analysisSuggestAdd),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
