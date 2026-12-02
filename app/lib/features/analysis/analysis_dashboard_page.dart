// 분석 대시보드(웹 목업 `me`). 네 갈래로 나눈 9개 칸: 핵심 숫자 하나 + 작은 그림 + 한 줄 판단.
// 주의가 필요한 칸(warn)은 경고색 테두리. 칸을 누르면 그 도구의 상세 화면(/analysis/:tool)이 열린다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

/// 갈래별 칸 순서(목업 그대로).
const _groups = <(TileGroup, List<TileKey>)>[
  (TileGroup.strength, [TileKey.strengthTrend, TileKey.plateau, TileKey.goalForecast]),
  (TileGroup.recovery, [TileKey.muscleFatigue, TileKey.intensity]),
  (TileGroup.balance, [TileKey.balance, TileKey.body]),
  (TileGroup.habit, [TileKey.successPatterns, TileKey.programReview]),
];

class AnalysisDashboardPage extends ConsumerStatefulWidget {
  const AnalysisDashboardPage({super.key});

  @override
  ConsumerState<AnalysisDashboardPage> createState() => _AnalysisDashboardPageState();
}

class _AnalysisDashboardPageState extends ConsumerState<AnalysisDashboardPage> {
  int _weeks = 12;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisDashboardProvider(_weeks));
    final today = ref.watch(clockProvider)().toLocal();
    final data = async.value;
    final date = data?.generatedAt?.toLocal() ?? today;
    final sub = data == null ? null : l.analysisHeaderSub(l.analysisDateMd(date.month, date.day), _weeks, data.warnCount);

    return AnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnHead(
            title: l.analysisTitle,
            sub: sub,
            actions: [
              AnPeriodMenu(weeks: _weeks, onChanged: (w) => setState(() => _weeks = w)),
            ],
          ),
          const SizedBox(height: 16),
          AnAsync<AnalysisDashboard>(
            value: async,
            onRetry: () => ref.invalidate(analysisDashboardProvider(_weeks)),
            isEmpty: (d) => d.tiles.isEmpty || d.tiles.every((t) => t.value == null && t.items.isEmpty),
            builder: (context, d) => _Groups(dashboard: d),
          ),
        ],
      ),
    );
  }
}

class _Groups extends StatelessWidget {
  const _Groups({required this.dashboard});
  final AnalysisDashboard dashboard;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget column((TileGroup, List<TileKey>) g) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            groupLabel(l, g.$1),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.of(context).fg2),
          ),
        ),
        for (final k in g.$2)
          if (dashboard.tile(k) case final t?)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: _TileCard(tile: t)),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        // 열 수: 넓으면 4, 보통 2, 좁으면 1.
        final cols = box.maxWidth >= 940 ? 4 : (box.maxWidth >= 560 ? 2 : 1);
        final rows = <Widget>[];
        for (var i = 0; i < _groups.length; i += cols) {
          final chunk = _groups.skip(i).take(cols).toList();
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < cols; j++) ...[
                  if (j > 0) const SizedBox(width: 14),
                  Expanded(child: j < chunk.length ? column(chunk[j]) : const SizedBox.shrink()),
                ],
              ],
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      },
    );
  }
}

class _TileCard extends ConsumerWidget {
  const _TileCard({required this.tile});
  final AnalysisTile tile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final v = _TileView.of(context, ref, tile);
    final tool = toolOfTile(tile.key);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('tile-${tile.key.name}'),
        borderRadius: BorderRadius.circular(12),
        onTap: tool == null ? null : () => context.go(tool.pathFor(ref.read(analysisMemberIdProvider))),
        child: AnCard(
          warn: tile.warn,
          padding: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            tileTitle(l, tile.key),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (v.chip != null) ...[const SizedBox(width: 6), AnChip(v.chip!.$1, tone: v.chip!.$2)],
                      ],
                    ),
                  ),
                  Text(l.analysisSeeDetail, style: TextStyle(fontSize: 12, color: c.fg2)),
                  Icon(Icons.chevron_right, size: 16, color: c.fg2),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(v.big, key: Key('tile-big-${tile.key.name}'), style: numStyle(context, 30, v.big)),
                  const SizedBox(width: 6),
                  Flexible(child: Text(v.unit, style: TextStyle(fontSize: 13, color: c.fg2), overflow: TextOverflow.ellipsis)),
                ],
              ),
              const SizedBox(height: 6),
              if (v.visual != null) v.visual!,
              const SizedBox(height: 6),
              if (v.note.isNotEmpty) muted(context, v.note),
            ],
          ),
        ),
      ),
    );
  }
}

/// 칸 하나를 그리는 데 필요한 문자열·그림. API 값 → 화면 문구 변환은 여기 한 곳.
class _TileView {
  _TileView(this.big, this.unit, this.visual, this.note, this.chip);
  final String big;
  final String unit;
  final Widget? visual;
  final String note;
  final (String, Tone)? chip;

  static _TileView of(BuildContext context, WidgetRef ref, AnalysisTile t) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final wu = analysisUnit(ref, null);
    final unitName = Units.unitName(wu);
    String kg(double v) => fmtKg(v, wu, withUnit: false);
    final note = tileReasonText(l, t, kg: kg);
    const dash = '–';

    Widget spark(Color color) => Sparkline(values: t.series, color: color);
    Widget bars(List<MiniBar> rows) => Column(children: rows);
    Color rateColor(double r) => r >= 0.88 ? c.accent : (r >= 0.8 ? c.pr : c.fail);

    switch (t.key) {
      case TileKey.strengthTrend:
        return _TileView(
          t.value == null ? dash : kg(t.value!),
          l.analysisUnitBig3(unitName),
          t.series.whereType<double>().isEmpty ? null : spark(t.warn ? c.fail : c.accent),
          note,
          null,
        );
      case TileKey.plateau:
        final first = t.items.firstOrNull;
        return _TileView(
          t.value == null ? dash : l.analysisWeeksN(t.value!.round()),
          first?.nameKo == null ? l.analysisUnitPlateauNone : l.analysisUnitPlateau(first!.nameKo!),
          t.series.whereType<double>().isEmpty ? null : spark(t.warn ? c.fail : c.accent),
          note,
          (t.count ?? 0) > 0 ? (l.analysisChipPlateau(t.count!), Tone.bad) : null,
        );
      case TileKey.goalForecast:
        final next = t.items.where((i) => i.date != null && i.date == t.date).firstOrNull;
        return _TileView(
          t.date == null ? dash : dateMd(context, t.date),
          next?.nameKo == null ? l.analysisUnitGoalNone : l.analysisUnitGoal(next!.nameKo!),
          t.items.isEmpty
              ? null
              : bars([
                  for (final i in t.items.take(4))
                    MiniBar(
                      label: i.nameKo ?? i.key,
                      fraction: i.value ?? 0,
                      color: i.status == 'NO_TREND' ? c.pr : c.accent,
                    ),
                ]),
          note,
          null,
        );
      case TileKey.muscleFatigue:
        final top = t.items.firstOrNull;
        return _TileView(
          t.value == null ? dash : '${t.value!.round()}',
          top == null ? l.analysisUnitFatigueNone : l.analysisUnitFatigue(muscleName(l, top.key)),
          t.items.isEmpty
              ? null
              : bars([
                  for (final i in t.items.take(4))
                    MiniBar(
                      label: muscleName(l, i.key),
                      fraction: (i.value ?? 0) / 100,
                      color: toneColor(c, scoreTone(i.value ?? 0)),
                    ),
                ]),
          note,
          (t.count ?? 0) > 0 ? (l.analysisChipConflict(t.count!), Tone.bad) : null,
        );
      case TileKey.intensity:
        return _TileView(
          t.value == null ? dash : fmtPct(t.value!),
          l.analysisUnitHeavy,
          t.series.whereType<double>().isEmpty ? null : spark(c.pr),
          note,
          switch (t.status) {
            'RISING' => (l.analysisStatusUp, Tone.good),
            'FALLING' => (l.analysisStatusDown, Tone.caution),
            _ => null,
          },
        );
      case TileKey.balance:
        return _TileView(
          t.value == null ? dash : '1 : ${fmtNum(t.value!, digits: 2)}',
          l.analysisRatioShortPushPull,
          t.items.isEmpty
              ? null
              : bars([
                  for (final i in t.items.take(4))
                    MiniBar(
                      label: ratioShortName(l, i.key),
                      fraction: (i.value ?? 0) / 1.5,
                      color: (i.status == 'LOW' || i.status == 'HIGH') ? c.fail : c.accent,
                    ),
                ]),
          note,
          (t.count ?? 0) > 0 ? (l.analysisChipBalance(t.count!), Tone.bad) : null,
        );
      case TileKey.body:
        final fat = t.items.where((i) => i.key == 'BODY_FAT_PCT').firstOrNull?.value;
        return _TileView(
          t.value == null ? dash : kg(t.value!),
          fat == null ? unitName : l.analysisUnitBody(unitName, fmtNum(fat)),
          t.series.whereType<double>().isEmpty ? null : spark(c.accent),
          note,
          null,
        );
      case TileKey.successPatterns:
        final rest = t.items.where((i) => i.key.startsWith('REST_')).toList();
        return _TileView(
          t.value == null ? dash : fmtPct(t.value!),
          l.analysisUnitSuccess,
          rest.isEmpty
              ? null
              : bars([
                  for (final i in rest)
                    MiniBar(
                      label: restBucketText(l, switch (i.key) {
                        'REST_0' => '0',
                        'REST_1' => '1',
                        _ => '2PLUS',
                      }),
                      fraction: i.value ?? 0,
                      color: rateColor(i.value ?? 0),
                    ),
                ]),
          note,
          null,
        );
      case TileKey.programReview:
        final first = t.items.firstOrNull;
        return _TileView(
          t.value == null ? dash : fmtSigned(Units.toDisplay(t.value!, wu), digits: 1),
          first?.nameKo == null ? l.analysisUnitPerWeek(unitName) : l.analysisUnitProgram(unitName, first!.nameKo!),
          t.items.isEmpty
              ? null
              : bars([
                  for (final i in t.items.take(4))
                    MiniBar(
                      label: i.nameKo ?? '',
                      fraction: i.secondary ?? 0,
                      color: (i.secondary ?? 1) < 0.7 ? c.fail : c.accent,
                    ),
                ]),
          note,
          null,
        );
      case TileKey.unknown:
        return _TileView(dash, '', null, '', null);
    }
  }
}

/// 부위 점수 색 의미: ≥65 경고, ≥45 주의, ≥25 낮음(초록), 그 밖은 회복됨.
Tone scoreTone(num score) => score >= 65
    ? Tone.bad
    : score >= 45
    ? Tone.caution
    : score >= 25
    ? Tone.good
    : Tone.neutral;
