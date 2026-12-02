// 목표 예측 상세(목업 a5): 목표 하나의 주별 추이 + 목표선 + 예측 부채꼴(낙관~보수), 목표 편집 카드, 다른 목표 목록.
// 목표 저장은 PUT·삭제는 DELETE(서버, kg). 입력·표시는 종목별 단위(kg/lb)를 따르고 전송은 항상 kg.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/api/dto.dart' show WeightUnit;
import '../../core/big3.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/session_controller.dart' show exerciseMapProvider;
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

String goalName(AppLocalizations l, GoalForecast g) => switch (g.type) {
  GoalType.exercise => g.nameKo,
  GoalType.big3Total => l.analysisGoalBig3Total,
  GoalType.bodyWeight => l.analysisGoalBodyWeight,
};

void _invalidateGoals(WidgetRef ref) {
  ref.invalidate(analysisGoalForecastProvider);
  ref.invalidate(analysisGoalsProvider);
  ref.invalidate(analysisDashboardProvider);
}

class GoalView extends ConsumerStatefulWidget {
  const GoalView({super.key});

  @override
  ConsumerState<GoalView> createState() => _GoalViewState();
}

class _GoalViewState extends ConsumerState<GoalView> {
  String? _selectedKey;

  Future<void> _edit({GoalForecast? initial}) async {
    final savedKey = await showFormSheet<String>(context, builder: (_) => _GoalSheet(initial: initial));
    if (savedKey == null) return;
    // 방금 저장한 목표를 골라 보여 준다.
    if (mounted) setState(() => _selectedKey = savedKey);
    _invalidateGoals(ref);
  }

  Future<void> _delete(GoalForecast g) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(analysisRepositoryProvider);
    await repo.deleteGoal(type: g.type, exerciseId: g.exerciseId);
    if (_selectedKey == g.key) setState(() => _selectedKey = null);
    _invalidateGoals(ref);
    showUndoSnack(
      messenger,
      l,
      message: l.analysisGoalDeleted(goalName(l, g)),
      onUndo: () async {
        await repo.putGoal(type: g.type, exerciseId: g.exerciseId, targetKg: g.targetKg);
        _invalidateGoals(ref);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisGoalForecastProvider);
    final readOnly = ref.watch(analysisMemberIdProvider) != null; // 트레이너가 보는 회원 분석은 목표를 고치지 않는다
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(
          title: l.analysisGoalTitle,
          sub: l.analysisGoalSub,
          actions: [
            if (!readOnly)
              FilledButton.icon(
                key: const Key('goal-add'),
                onPressed: () => _edit(),
                icon: const Icon(Icons.add, size: 18),
                label: Text(l.analysisGoalAdd),
              ),
          ],
        ),
        const SizedBox(height: 16),
        AnAsync<List<GoalForecast>>(
          value: async,
          onRetry: () => ref.invalidate(analysisGoalForecastProvider),
          builder: (context, goals) {
            if (goals.isEmpty) {
              return AnCard(
                child: Column(
                  children: [
                    Text(l.analysisGoalEmpty, key: const Key('analysis-empty'), textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    if (!readOnly) OutlinedButton(onPressed: () => _edit(), child: Text(l.analysisGoalAdd)),
                  ],
                ),
              );
            }
            final sel = goals.where((g) => g.key == _selectedKey).firstOrNull ?? goals.first;
            final others = goals.where((g) => g.key != sel.key).toList();
            return AnColumns(
              flex: const [16, 10],
              children: [
                _ChartCard(g: sel),
                AnStack(
                  children: [
                    _EditorCard(g: sel, onEdit: readOnly ? null : () => _edit(initial: sel), onDelete: readOnly ? null : () => _delete(sel)),
                    if (others.isNotEmpty)
                      AnCard(
                        key: const Key('goal-others'),
                        title: l.analysisGoalOthers,
                        child: Column(
                          children: [
                            for (final o in others)
                              _OtherRow(
                                g: o,
                                onSelect: () => setState(() => _selectedKey = o.key),
                                onEdit: readOnly ? null : () => _edit(initial: o),
                                onDelete: readOnly ? null : () => _delete(o),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

WeightUnit _goalUnit(WidgetRef ref, GoalForecast g) =>
    analysisUnit(ref, g.type == GoalType.exercise ? g.exerciseId : null);

/// 예측 문구: 상태 코드(와 reason)를 한국어 한 줄로.
String forecastText(BuildContext context, GoalForecast g) {
  final l = AppLocalizations.of(context);
  return switch (g.status) {
    GoalStatus.reached => l.analysisGoalReached,
    GoalStatus.onTrack => g.predictedDate == null ? l.analysisGoalNoTrend : dateMd(context, g.predictedDate),
    GoalStatus.noTrend => switch (g.reason) {
      'INSUFFICIENT_DATA' => l.analysisGoalNoData,
      'HORIZON_EXCEEDED' => l.analysisGoalTooFar,
      _ => l.analysisGoalNoTrend,
    },
    GoalStatus.unknown => '–',
  };
}

class _OtherRow extends ConsumerWidget {
  const _OtherRow({required this.g, required this.onSelect, required this.onEdit, required this.onDelete});
  final GoalForecast g;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final unit = _goalUnit(ref, g);
    return InkWell(
      key: Key('goal-other-${g.key}'),
      onTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Row(
          children: [
            Expanded(child: Text('${goalName(l, g)} ${fmtKg(g.targetKg, unit, withUnit: false)}')),
            Text(forecastText(context, g), style: numStyle(context, 15, forecastText(context, g), weight: FontWeight.w600)),
            if (onEdit != null)
              RowMenu<String>(
              items: [
                RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('goal-edit-${g.key}')),
                RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: Key('goal-delete-${g.key}')),
              ],
              onSelected: (v) => v == 'edit' ? onEdit!() : onDelete!(),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorCard extends ConsumerWidget {
  const _EditorCard({required this.g, required this.onEdit, required this.onDelete});
  final GoalForecast g;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = _goalUnit(ref, g);
    final slope = g.slopeKgPerWeek;
    return AnCard(
      key: const Key('goal-editor'),
      title: l.analysisGoalCardTitle,
      trailing: onEdit == null ? null : RowMenu<String>(
        items: [
          RowMenuItem(value: 'edit', label: l.commonEdit, key: const Key('goal-main-edit')),
          RowMenuItem(value: 'delete', label: l.commonDelete, destructive: true, key: const Key('goal-main-delete')),
        ],
        onSelected: (v) => v == 'edit' ? onEdit!() : onDelete!(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${goalName(l, g)} · ${fmtKg(g.targetKg, unit)}',
            key: const Key('goal-selected'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          if (g.status == GoalStatus.onTrack && g.predictedDate != null)
            Text.rich(
              key: const Key('goal-forecast-text'),
              TextSpan(
                style: TextStyle(fontSize: 15, color: c.fg),
                children: [
                  TextSpan(text: l.analysisGoalExpected(dateMd(context, g.predictedDate)), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (g.optimisticDate != null || g.pessimisticDate != null)
                    TextSpan(
                      text: ' ${l.analysisGoalRange(g.optimisticDate == null ? '–' : dateMd(context, g.optimisticDate), g.pessimisticDate == null ? l.analysisGoalOpenEnd : dateMd(context, g.pessimisticDate))}',
                      style: TextStyle(color: c.fg2),
                    ),
                ],
              ),
            )
          else
            Text(forecastText(context, g), key: const Key('goal-status-text'), style: const TextStyle(fontSize: 15)),
          if (slope != null) ...[
            const SizedBox(height: 6),
            muted(context, l.analysisGoalTrend(fmtSigned(Units.toDisplay(slope, unit), digits: 2), Units.unitName(unit))),
          ],
        ],
      ),
    );
  }
}

class _ChartCard extends ConsumerWidget {
  const _ChartCard({required this.g});
  final GoalForecast g;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = _goalUnit(ref, g);
    double d(double kg) => Units.toDisplay(kg, unit);
    final pts = [
      for (final (i, p) in g.series.indexed)
        if (p.valueKg != null) (i.toDouble(), d(p.valueKg!), p.excluded),
    ];
    final cur = g.currentKg;
    final b = g.slopeKgPerWeek;
    final se = g.slopeStdErrKgPerWeek ?? 0;
    final xNow = (g.series.length - 1).clamp(0, 100).toDouble();
    final target = d(g.targetKg);
    final up = cur == null ? true : g.targetKg >= cur;
    final dir = up ? 1.0 : -1.0;

    // 예측 부채꼴: 현재 값에서 기울기 b, b±SE 로 뻗는 세 직선. 목표에 닿는 지점(또는 오른쪽 끝)에서 끊는다.
    final forecast = g.status == GoalStatus.onTrack && cur != null && b != null && b * dir > 0;
    final reachWeeks = forecast ? ((g.targetKg - cur) / b).abs() : 0.0;
    final maxX = forecast ? xNow + (reachWeeks * 1.8).clamp(6, 52).toDouble() : (xNow + 2);
    LineChartBarData? ray(double slope, {Color? color, double width = 1.5, List<int>? dash}) {
      if (cur == null || slope * dir <= 0) {
        // 방향이 반대거나 평평하면 수평선(끝 열림)
        if (cur == null) return null;
        return LineChartBarData(
          spots: [FlSpot(xNow, d(cur)), FlSpot(maxX, d(cur))],
          color: color,
          barWidth: width,
          dashArray: dash,
          dotData: const FlDotData(show: false),
        );
      }
      final xEnd = (xNow + ((g.targetKg - cur) / slope).abs()).clamp(xNow, maxX).toDouble();
      final yEnd = cur + slope * (xEnd - xNow);
      return LineChartBarData(
        spots: [FlSpot(xNow, d(cur)), FlSpot(xEnd, d(yEnd))],
        color: color,
        barWidth: width,
        dashArray: dash,
        dotData: const FlDotData(show: false),
      );
    }

    final bars = <LineChartBarData>[
      LineChartBarData(
        spots: [for (final p in pts.where((p) => !p.$3)) FlSpot(p.$1, p.$2)],
        color: c.accent,
        barWidth: 3.5,
        dotData: const FlDotData(show: true),
      ),
    ];
    final betweens = <BetweenBarsData>[];
    if (forecast) {
      final opt = ray(b + se * dir, color: c.accent.withValues(alpha: 0.5), dash: [4, 4])!;
      final mid = ray(b, color: c.accent, width: 2, dash: [6, 4])!;
      final pes = ray(b - se * dir, color: c.accent.withValues(alpha: 0.5), dash: [4, 4])!;
      bars.addAll([opt, mid, pes]);
      betweens.add(BetweenBarsData(fromIndex: 1, toIndex: 3, color: c.accent.withValues(alpha: 0.12)));
    }
    final allY = [target, ...pts.map((p) => p.$2), if (cur != null) d(cur)];
    final minY = allY.reduce((a, b) => a < b ? a : b);
    final maxY = allY.reduce((a, b) => a > b ? a : b);
    final pad = (maxY - minY).abs() < 1 ? 2.0 : (maxY - minY) * 0.12;
    final first = DateTime.tryParse(g.series.firstOrNull?.weekStart ?? '');

    return AnCard(
      title: l.analysisGoalChartTitle(goalName(l, g)),
      small: l.analysisGoalChartSmall(fmtKg(g.targetKg, unit)),
      child: pts.isEmpty
          ? SizedBox(height: 160, child: Center(child: Text(l.analysisGoalNoData, key: const Key('goal-chart-empty'))))
          : SizedBox(
              height: 300,
              child: LineChart(
                key: const Key('goal-chart'),
                LineChartData(
                  minX: 0,
                  maxX: maxX,
                  minY: minY - pad,
                  maxY: maxY + pad,
                  lineBarsData: bars,
                  betweenBarsData: betweens,
                  lineTouchData: const LineTouchData(enabled: false),
                  gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: c.line, strokeWidth: 1)),
                  borderData: FlBorderData(show: false),
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [HorizontalLine(y: target, color: c.pr, strokeWidth: 1.5, dashArray: [6, 4])],
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 40,
                        getTitlesWidget: (v, meta) => (v == meta.min || v == meta.max)
                            ? const SizedBox.shrink()
                            : SideTitleWidget(meta: meta, child: Text(meta.formattedValue, style: TextStyle(fontSize: 11, color: c.fg2))),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: (maxX / 5).ceilToDouble().clamp(1, 20).toDouble(),
                        getTitlesWidget: (v, meta) {
                          if (first == null) return const SizedBox.shrink();
                          final dt = first.add(Duration(days: (v * 7).round()));
                          return SideTitleWidget(meta: meta, child: Text('${dt.month}/${dt.day}', style: TextStyle(fontSize: 11, color: c.fg2)));
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// 목표 추가·수정 시트. 종류(종목·3대 합계·체중) + 종목 + 목표 무게(표시 단위). 저장은 PUT.
class _GoalSheet extends ConsumerStatefulWidget {
  const _GoalSheet({this.initial});
  final GoalForecast? initial;

  @override
  ConsumerState<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends ConsumerState<_GoalSheet> {
  late GoalType _type = widget.initial?.type ?? GoalType.exercise;
  late String? _exerciseId = widget.initial?.exerciseId ?? big3Lifts[1].id;
  late final TextEditingController _target;
  String? _error;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i == null) {
      _target = TextEditingController();
    } else {
      final unit = i.type == GoalType.exercise ? ref.read(exerciseUnitProvider(i.exerciseId)) : ref.read(settingsProvider).weightUnit;
      _target = TextEditingController(text: fmtKg(i.targetKg, unit, withUnit: false));
    }
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  WeightUnit get _unit =>
      _type == GoalType.exercise ? ref.watch(exerciseUnitProvider(_exerciseId)) : ref.watch(settingsProvider).weightUnit;

  Future<String?> _save() async {
    final l = AppLocalizations.of(context);
    final v = double.tryParse(_target.text.trim().replaceAll(',', '.'));
    final kg = v == null ? null : Units.fromDisplay(v, _unit);
    final (min, max) = _type == GoalType.bodyWeight ? (20.0, 400.0) : (1.0, 1500.0);
    if (kg == null || kg < min || kg > max) {
      setState(() => _error = l.analysisGoalInvalid(min.round(), max.round()));
      return null;
    }
    final saved = await ref
        .read(analysisRepositoryProvider)
        .putGoal(type: _type, exerciseId: _type == GoalType.exercise ? _exerciseId : null, targetKg: kg);
    return saved.key;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final editing = widget.initial != null;
    final exercises = [...?ref.watch(exerciseMapProvider).value?.values];
    exercises.sort((a, b) => a.nameKo.compareTo(b.nameKo));
    // 종목 목록을 아직 못 읽었으면 3대 종목만 고를 수 있게 한다.
    final items = exercises.isEmpty
        ? [for (final b in big3Lifts) DropdownMenuItem(value: b.id, child: Text(b.fullName(l)))]
        : [for (final e in exercises) DropdownMenuItem(value: e.id, child: Text(exerciseDisplayName(context, e)))];
    if (_exerciseId != null && !items.any((i) => i.value == _exerciseId)) _exerciseId = items.first.value;
    return FormSheet<String>(
      title: editing ? l.analysisGoalEditTitle : l.analysisGoalAddTitle,
      submitLabel: editing ? l.commonSave : l.commonAdd,
      submitKey: const Key('goal-save'),
      onSubmit: _save,
      children: [
        if (!editing)
          DropdownButtonFormField<GoalType>(
            key: const Key('goal-type'),
            initialValue: _type,
            decoration: InputDecoration(labelText: l.analysisGoalKind),
            items: [
              DropdownMenuItem(value: GoalType.exercise, child: Text(l.analysisGoalKindExercise)),
              DropdownMenuItem(value: GoalType.big3Total, child: Text(l.analysisGoalBig3Total)),
              DropdownMenuItem(value: GoalType.bodyWeight, child: Text(l.analysisGoalBodyWeight)),
            ],
            onChanged: (t) => setState(() {
              _type = t ?? _type;
              _error = null;
            }),
          ),
        if (_type == GoalType.exercise)
          DropdownButtonFormField<String>(
            key: const Key('goal-exercise'),
            initialValue: _exerciseId,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.analysisGoalExercise),
            items: items,
            onChanged: editing ? null : (v) => setState(() => _exerciseId = v),
          ),
        TextField(
          key: const Key('goal-target'),
          controller: _target,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: l.analysisGoalTarget(Units.unitName(_unit)), errorText: _error),
          onChanged: (_) => setState(() => _error = null),
        ),
      ],
    );
  }
}
