import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart' show PlannedWorkout;
import '../../core/muscle_sets.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/muscle_map.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../locations/place_chip.dart';
import '../programs/slot_ui.dart' show plannedTitle;
import 'fatigue_banner.dart';

/// 세트 하나가 걸리는 시간 가정(초). 휴식은 따로 더한다.
const kPreviewSetSeconds = 40;

/// 부위별 막대에 올리는 최대 개수.
const kPreviewMuscleBars = 5;

class PreviewSet {
  const PreviewSet({
    this.isWarmup = false,
    this.restSec,
    this.weightKg,
    this.tooHeavy = false,
    this.maxKgForReps,
    this.reps,
  });
  final bool isWarmup;

  /// 이 세트 뒤 휴식(초). 없으면 설정의 기본 휴식을 쓴다.
  final int? restSec;
  final double? weightKg;

  /// 1RM 기준으로 이 횟수에 너무 무거운 세트와 그 한계(kg)·목표 횟수.
  final bool tooHeavy;
  final double? maxKgForReps;
  final int? reps;
}

class PreviewExercise {
  const PreviewExercise({
    required this.name,
    this.exercise,
    this.exerciseId,
    this.sets = const [],
  });
  final String name;
  final Exercise? exercise;
  final String? exerciseId;
  final List<PreviewSet> sets;

  int get workSets => sets.where((s) => !s.isWarmup).length;

  double? get topWeightKg {
    double? best;
    for (final s in sets) {
      if (s.isWarmup || s.weightKg == null) continue;
      if (best == null || s.weightKg! > best) best = s.weightKg;
    }
    return best;
  }

  /// 너무 무거운 본세트 중 한계가 가장 낮은 것(없으면 null).
  PreviewSet? get heaviestWarning {
    PreviewSet? w;
    for (final s in sets) {
      if (!s.tooHeavy || s.isWarmup) continue;
      final m = s.maxKgForReps;
      if (w == null || (m != null && (w.maxKgForReps == null || m < w.maxKgForReps!))) w = s;
    }
    return w;
  }
}

/// 시작 전 미리보기에 보여 줄 내용(프로그램 회차·예정 운동 공통).
class StartPreviewData {
  const StartPreviewData({
    required this.title,
    this.subtitle,
    this.items = const [],
  });
  final String title;
  final String? subtitle;
  final List<PreviewExercise> items;

  int get totalSets => items.fold(0, (a, e) => a + e.sets.length);

  /// 예상 시간(분): 세트 수 × (40초 + 휴식). 세트가 있으면 최소 1분.
  int minutes(int defaultRestSec) {
    var sec = 0;
    for (final e in items) {
      for (final s in e.sets) {
        sec += kPreviewSetSeconds + (s.restSec ?? defaultRestSec);
      }
    }
    if (sec == 0) return 0;
    return (sec / 60).round().clamp(1, 1 << 20);
  }

  Map<Muscle, double> _muscleSets() => muscleSets([
    for (final e in items)
      if (e.exercise != null) muscleSetItem(e.exercise!, e.workSets),
  ]);

  /// 부위별 세트(워밍업 제외, 주동근 1·보조근 0.5) 상위 [limit]개.
  List<MapEntry<Muscle, double>> topMuscles({int limit = kPreviewMuscleBars}) =>
      topMuscleSets(_muscleSets(), limit: limit);

  /// 근육 지도용: 모든 부위의 세트 수(키는 Muscle 이름).
  Map<String, double> muscleSetsByName() => {
    for (final e in _muscleSets().entries) e.key.name: e.value,
  };
}

/// 프로그램 회차 계획으로 미리보기 내용을 만든다.
StartPreviewData previewFromPlan(
  BuildContext context,
  PlannedWorkout plan,
  Map<String, Exercise> exercises, {
  required String programName,
}) {
  final l = AppLocalizations.of(context);
  return StartPreviewData(
    title: programName,
    subtitle: l.homePlanSubToday(plan.week, plan.dayName),
    items: [
      for (final e in plan.exercises)
        PreviewExercise(
          name: plannedTitle(
            l,
            e,
            exercises[e.exerciseId] == null
                ? null
                : exerciseDisplayName(context, exercises[e.exerciseId]!),
          ),
          exercise: e.exerciseId == null ? null : exercises[e.exerciseId],
          exerciseId: e.exerciseId,
          sets: [
            for (final s in e.sets)
              PreviewSet(
                isWarmup: s.isWarmup,
                restSec: s.restSec,
                weightKg: s.targetWeightKg,
                tooHeavy: s.tooHeavy,
                maxKgForReps: s.maxKgForReps,
                reps: s.targetReps,
              ),
          ],
        ),
    ],
  );
}

/// 예정 운동으로 미리보기 내용을 만든다.
StartPreviewData previewFromScheduled(
  BuildContext context,
  ScheduledWorkout w,
  Map<String, Exercise> exercises,
) {
  return StartPreviewData(
    title: w.title,
    items: [
      for (final i in w.items)
        PreviewExercise(
          name: exercises[i.exerciseId] == null
              ? i.exerciseId
              : exerciseDisplayName(context, exercises[i.exerciseId]!),
          exercise: exercises[i.exerciseId],
          exerciseId: i.exerciseId,
          sets: [
            for (final s in i.sets)
              PreviewSet(
                isWarmup: s.isWarmup,
                restSec: i.restSec,
                weightKg: s.targetWeightKg,
              ),
          ],
        ),
    ],
  );
}

/// 미리보기 시트의 결과. [edit]이면 시작하지 않고 수정 화면으로, 아니면 [readiness]로 시작한다.
class StartPreviewResult {
  const StartPreviewResult({this.edit = false, this.readiness});
  final bool edit;

  /// 컨디션을 하나도 안 골랐으면 null.
  final Readiness? readiness;
}

/// 시작 전 미리보기 시트. 그냥 닫으면 null(시작 취소).
/// [askReadiness]가 켜져 있으면(설정) 컨디션 입력 칸이 시트 아래에 붙는다(선택, 비워도 시작).
///
/// [reload]를 주면 위쪽 장소 칩으로 장소를 바꾼 뒤 그 장소 기준 처방으로 다시 받아 즉시 갱신한다(v1.2 묶음 2).
Future<StartPreviewResult?> showStartPreview(
  BuildContext context, {
  required StartPreviewData? data,
  required bool askReadiness,
  Future<StartPreviewData?> Function()? reload,
}) => showFormSheet<StartPreviewResult>(
  context,
  builder: (_) => _StartPreviewSheet(data: data, askReadiness: askReadiness, reload: reload),
);

class _StartPreviewSheet extends ConsumerStatefulWidget {
  const _StartPreviewSheet({required this.data, required this.askReadiness, this.reload});
  final StartPreviewData? data;
  final bool askReadiness;
  final Future<StartPreviewData?> Function()? reload;

  @override
  ConsumerState<_StartPreviewSheet> createState() => _StartPreviewSheetState();
}

class _StartPreviewSheetState extends ConsumerState<_StartPreviewSheet> {
  Readiness _readiness = const Readiness();
  late StartPreviewData? _data = widget.data;

  Future<void> _reloadData() async {
    final next = await widget.reload?.call();
    if (mounted && next != null) setState(() => _data = next);
  }

  static String? _mapLabel(AppLocalizations l, Map<String, double> sets) {
    final list = muscleSetsSummary(l, sets);
    return list == null ? null : l.muscleMapSemantics(list);
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final data = _data;
    final defaultRest = ref.watch(
      settingsProvider.select((s) => s.defaultRestSec),
    );
    final bars = data?.topMuscles() ?? const <MapEntry<Muscle, double>>[];
    final maxSets = bars.isEmpty ? 1.0 : bars.first.value;
    final mapSets = data?.muscleSetsByName() ?? const <String, double>{};

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        key: const Key('start-preview'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(alignment: AlignmentDirectional.centerStart, child: PlaceChip(onChanged: _reloadData)),
                  if (data != null) ...[
                    Text(
                      data.title,
                      key: const Key('preview-title'),
                      style: text.titleLarge,
                    ),
                    if (data.subtitle != null)
                      Text(
                        data.subtitle!,
                        style: text.bodySmall?.copyWith(color: c.fg2),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      l.startPreviewSummary(
                        data.items.length,
                        data.minutes(defaultRest),
                      ),
                      key: const Key('preview-summary'),
                      style: text.titleSmall,
                    ),
                  ] else
                    Text(
                      l.startPreviewNoPlan,
                      key: const Key('preview-no-plan'),
                      style: text.bodyMedium,
                    ),
                  const SizedBox(height: 12),
                  if (bars.isNotEmpty) ...[
                    Text(l.startPreviewMuscles, style: text.titleSmall),
                    const SizedBox(height: 6),
                    MuscleMap(
                      key: const Key('muscle-map'),
                      height: 140,
                      intensity: normalizeMuscleSets(mapSets),
                      semanticsLabel: _mapLabel(l, mapSets),
                    ),
                    const SizedBox(height: 6),
                    for (final b in bars)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          key: Key('preview-bar-${b.key.name}'),
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(
                                muscleLabel(l, b.key),
                                style: text.bodySmall,
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (b.value / maxSets).clamp(0.0, 1.0),
                                  minHeight: 8,
                                  backgroundColor: c.surface3,
                                  color: c.accent,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 40,
                              child: Text(
                                _fmt(b.value),
                                textAlign: TextAlign.end,
                                style: AppNum.table(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      l.startPreviewMusclesNote,
                      style: text.bodySmall?.copyWith(color: c.fg2),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (data != null && data.items.isNotEmpty) ...[
                    Text(l.startPreviewExercises, style: text.titleSmall),
                    const SizedBox(height: 4),
                    for (var i = 0; i < data.items.length; i++)
                      _ExerciseLine(index: i, item: data.items[i]),
                  ],
                  if (widget.askReadiness) ...[
                    const SizedBox(height: 16),
                    Text(l.startPreviewCondition, style: text.titleSmall),
                    Text(
                      l.startPreviewConditionHint,
                      style: text.bodySmall?.copyWith(color: c.fg2),
                    ),
                    const SizedBox(height: 8),
                    ReadinessFields(
                      value: _readiness,
                      onSleep: (v) => setState(
                        () => _readiness = Readiness(
                          sleep: v,
                          energy: _readiness.energy,
                          soreness: _readiness.soreness,
                        ),
                      ),
                      onEnergy: (v) => setState(
                        () => _readiness = Readiness(
                          sleep: _readiness.sleep,
                          energy: v,
                          soreness: _readiness.soreness,
                        ),
                      ),
                      onSoreness: (v) => setState(
                        () => _readiness = Readiness(
                          sleep: _readiness.sleep,
                          energy: _readiness.energy,
                          soreness: v,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('preview-edit'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.pop(
                    context,
                    const StartPreviewResult(edit: true),
                  ),
                  child: Text(l.startPreviewEdit),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  key: const Key('preview-start'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.pop(
                    context,
                    StartPreviewResult(
                      readiness: _readiness.isEmpty ? null : _readiness,
                    ),
                  ),
                  child: Text(l.startPreviewStart),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExerciseLine extends ConsumerWidget {
  const _ExerciseLine({required this.index, required this.item});
  final int index;
  final PreviewExercise item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final unit = ref.watch(exerciseUnitProvider(item.exerciseId));
    final top = item.topWeightKg;
    final n = item.workSets;
    final heavy = item.heaviestWarning;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: Key('preview-exercise-$index'),
            children: [
              Expanded(flex: 3, child: Text(item.name, style: text.bodyMedium)),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Text(
                  top == null
                      ? l.startPreviewSets(n)
                      : l.startPreviewSetsWeight(n, Units.format(top, unit)),
                  textAlign: TextAlign.end,
                  style: text.bodySmall?.copyWith(color: c.fg2),
                ),
              ),
            ],
          ),
          if (heavy != null)
            Row(
              key: Key('preview-tooheavy-$index'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.warning_amber_rounded, size: 14, color: c.warn),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    heavy.maxKgForReps == null || heavy.reps == null
                        ? l.planTooHeavyNoMax
                        : l.planTooHeavy(heavy.reps!, Units.format(heavy.maxKgForReps!, unit)),
                    style: text.bodySmall?.copyWith(color: c.warn),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
