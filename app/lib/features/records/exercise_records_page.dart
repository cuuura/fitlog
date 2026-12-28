// B3 소유. STA-2·3·6 종목별 기록(최고 무게·추정 1RM·횟수별 최고) + 1RM 측정 기록. 온라인 전용(REST).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;
import '../../core/api/program_dto.dart' show ExerciseRecords, OneRmMeasurement, OneRmSource, RecordMachine, RecordPoint;
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/exercise_unit_toggle.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/one_rm_notice.dart';
import '../../core/ui/weight_meaning.dart';
import '../../core/ui/weight_step_sheet.dart';
import '../../core/ui/undo.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../me/big3_logic.dart' show big3Current;
import '../session/session_controller.dart' show exerciseMapProvider;
import '../session/session_format.dart';
import '../exercise_merge/exercise_merge_page.dart';
import '../progress/exercise_progress_page.dart';
import 'machine_filter.dart';
import 'one_rm_sheet.dart';

final exerciseRecordsProvider = FutureProvider.autoDispose.family<ExerciseRecords, String>(
  (ref, id) => ref.watch(recordsRepositoryProvider).records(id),
  retry: (_, _) => null, // 오류는 바로 보여주고 사용자가 다시 시도한다
);

typedef RecordsMachineKey = ({String exerciseId, String machineId});

/// 기구 칩을 골랐을 때의 기록(최고 무게·추정 1RM·횟수별이 그 묶음 기준). machineId 는 기구 id 또는 'none'.
final exerciseRecordsByMachineProvider = FutureProvider.autoDispose.family<ExerciseRecords, RecordsMachineKey>(
  (ref, key) => ref.watch(recordsRepositoryProvider).records(key.exerciseId, machineId: key.machineId),
  retry: (_, _) => null,
);

final oneRmListProvider = FutureProvider.autoDispose.family<List<OneRmMeasurement>, String>(
  (ref, id) => ref.watch(recordsRepositoryProvider).oneRms(id),
  retry: (_, _) => null,
);

String formulaLabel(AppLocalizations l, String formula) => switch (formula) {
  'BRZYCKI' => l.settingsE1rmBrzycki,
  'LOMBARDI' => l.settingsE1rmLombardi,
  _ => l.settingsE1rmEpley,
};

class ExerciseRecordsPage extends ConsumerWidget {
  const ExerciseRecordsPage({super.key, required this.exerciseId, this.onRootNavigator = false});

  /// 루트 내비게이터 위에 직접 올린 경우(세션 화면에서 연 기록). 이때 안쪽 링크도 루트에 쌓는다.
  final bool onRootNavigator;
  final String exerciseId;

  void _refresh(WidgetRef ref) {
    ref.invalidate(exerciseRecordsProvider(exerciseId));
    ref.invalidate(exerciseRecordsByMachineProvider);
    ref.invalidate(oneRmListProvider(exerciseId));
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final saved = await showAddOneRmSheet(context, exerciseId: exerciseId);
    if (saved == true) _refresh(ref);
  }

  /// 확인 없이 지우고 되돌리기를 보여 준다. 되돌리기는 새 id로 다시 넣는다.
  Future<void> _delete(BuildContext context, WidgetRef ref, OneRmMeasurement m) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(recordsRepositoryProvider);
    try {
      await repo.deleteOneRm(m.id);
      _refresh(ref);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.recordsActionFailed)));
      return;
    }
    showUndoSnack(
      messenger,
      l,
      message: l.recordsOneRmDeleted,
      onUndo: () async {
        await repo.addOneRm(
          exerciseId,
          OneRmMeasurement(
            id: newId(),
            weightKg: m.weightKg,
            measuredAt: m.measuredAt,
            note: m.note,
            method: m.method,
            reps: m.reps,
            sourceWeightKg: m.sourceWeightKg,
            machineId: m.machineId,
            machineName: m.machineName,
          ),
        );
        _refresh(ref);
      },
    );
  }

  /// '현재 1RM' 줄: 값과 출처 라벨(실측·환산·기록 추정·다른 종목에서 유추). 실측 외에는 회색(body-strength.md §3·§6).
  Widget _currentOneRm(BuildContext context, WidgetRef ref, AppLocalizations l, ExerciseRecords r, WeightUnit unit) {
    final c = AppColors.of(context);
    final cur = big3Current(r);
    double? kg;
    String? label;
    String? sub;
    var muted = true;
    if (cur != null) {
      kg = cur.kg;
      label = cur.calculated
          ? l.recordsSrcCalculated
          : cur.measured
          ? l.recordsSrcMeasured
          : l.recordsSrcEstimated;
      muted = !cur.measured || cur.calculated;
      sub = formatDate(cur.date.toLocal());
    } else if (r.oneRmSource == OneRmSource.INFERRED && r.oneRmKg != null) {
      kg = r.oneRmKg;
      label = l.recordsSrcInferred;
      final base = ref.watch(exerciseMapProvider).value?[r.inferredFrom];
      if (base != null && r.inferenceRatio != null) {
        sub = l.recordsInferredBasis(exerciseDisplayName(context, base), (r.inferenceRatio! * 100).round());
      }
    }
    return ListTile(
      key: const Key('records-current-onerm'),
      minTileHeight: 64,
      leading: const SizedBox(width: 28),
      title: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l.recordsCurrentOneRm),
          if (label != null) ...[
            OneRmLowTag(freshness: r.freshness),
            Container(
              key: const Key('records-current-source'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: muted ? c.surface3 : c.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted ? c.fg2 : c.accentStrong),
              ),
            ),
          ],
        ],
      ),
      subtitle: (sub == null && r.freshness.staleWarning == null)
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sub != null) Text(sub, style: TextStyle(color: c.fg2)),
                OneRmNotice(freshness: r.freshness, unit: unit),
              ],
            ),
      trailing: Text(
        kg == null ? l.recordsNone : Units.format(kg, unit),
        style: kg == null ? Theme.of(context).textTheme.titleMedium : AppNum.medium(context, color: muted ? c.fg2 : null),
      ),
    );
  }

  /// PR 영역: 기구별 카드(기구 이름 · 최고 무게 × 횟수 · 장소 이름). 누르면 그 기구 칩을 고른다.
  Widget _machineCards(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l,
    List<RecordMachine> machines,
    WeightUnit unit,
    String? sel,
  ) {
    final c = AppColors.of(context);
    final shown = [...machines.where((m) => m.machineId != null), ...machines.where((m) => m.machineId == null)];
    return Column(
      key: const Key('records-machine-cards'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(l.machPrSection, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: c.accentStrong)),
        ),
        for (final m in shown)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Card(
              key: Key('machine-card-${m.key}'),
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: sel == m.key ? c.accentStrong : c.line),
              ),
              child: ListTile(
                minTileHeight: 56,
                onTap: () => ref.read(machineFilterProvider(exerciseId).notifier).select(sel == m.key ? null : m.key),
                title: Text(
                  m.machineId == null ? l.machFilterNone : (m.machineName.isEmpty ? l.machOneRmLabel : m.machineName),
                ),
                subtitle: m.locationName == null ? null : Text(l.machPrPlace(m.locationName!), style: TextStyle(color: c.fg2)),
                trailing: m.bestWeightKg == null
                    ? Text(l.recordsNone)
                    : Text(
                        m.bestWeightReps == null
                            ? l.machPrBestNoReps(Units.format(m.bestWeightKg!, unit))
                            : l.machPrBest(Units.format(m.bestWeightKg!, unit), m.bestWeightReps!),
                        style: AppNum.medium(context, color: c.pr),
                      ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final unit = ref.watch(exerciseUnitProvider(exerciseId));
    final ex = ref.watch(exerciseMapProvider).value?[exerciseId];
    final records = ref.watch(exerciseRecordsProvider(exerciseId));
    final sel = ref.watch(machineFilterProvider(exerciseId));
    final byMachine = sel == null
        ? null
        : ref.watch(exerciseRecordsByMachineProvider((exerciseId: exerciseId, machineId: sel)));
    final oneRms = ref.watch(oneRmListProvider(exerciseId));
    final theme = Theme.of(context);

    String point(RecordPoint p) =>
        l.recordsPoint(Units.format(p.weightKg, unit), p.reps, formatDate(p.achievedAt.toLocal()));

    final c = AppColors.of(context);
    // PR(최고 무게·추정 1RM)은 호박색 별과 함께, 숫자는 AppNum.
    Widget stat(String key, String title, String? value, {String? sub, bool pr = false}) => ListTile(
      key: Key(key),
      minTileHeight: 64,
      leading: pr ? Icon(Icons.star_rounded, color: c.pr, size: 28) : const SizedBox(width: 28),
      title: Row(
        children: [
          Flexible(child: Text(title)),
          if (key == 'records-best-weight') ...[const SizedBox(width: 6), WeightMeaningTag(exerciseId: exerciseId)],
        ],
      ),
      subtitle: sub == null ? null : Text(sub, style: TextStyle(color: c.fg2)),
      trailing: Text(
        value ?? l.recordsNone,
        style: value == null ? theme.textTheme.titleMedium : AppNum.medium(context, color: pr ? c.pr : null),
      ),
    );

    Widget error() => Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(l.recordsLoadFailed, key: const Key('records-error'), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(key: const Key('records-retry'), onPressed: () => _refresh(ref), child: Text(l.commonRetry)),
        ],
      ),
    );

    final children = <Widget>[];
    if (records.hasError) {
      children.add(error());
    } else if (records.value == null) {
      children.add(
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    } else {
      final r = records.value!;
      final groups = groupsFromRecords(r.machines);
      // 칩을 고르면 그 기구 묶음 기준 기록(최고 무게·추정 1RM·횟수별). 현재 1RM·최근 측정은 칩과 무관.
      final s = byMachine == null ? r : byMachine.value;
      final byReps = {for (final e in (s ?? r).byReps) e.reps: e.point};
      if (big3Current(r) != null || r.oneRmSource == OneRmSource.INFERRED) children.add(_currentOneRm(context, ref, l, r, unit));
      if (hasMachineChips(groups)) {
        children.add(MachineChips(exerciseId: exerciseId, groups: groups));
        if (sel == null && groups.length >= 2) {
          children.add(const Padding(padding: EdgeInsets.fromLTRB(16, 6, 16, 0), child: MachineCaution()));
        }
        children.add(_machineCards(context, ref, l, r.machines, unit, sel));
      }
      if (s == null) {
        children.add(
          byMachine!.hasError
              ? error()
              : const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
        );
      } else {
      children.addAll([
        stat(
          'records-best-weight',
          r.lowerIsBetter ? l.recordsBestAssisted : l.recordsBestWeight,
          s.bestWeight == null ? null : Units.format(s.bestWeight!.weightKg, unit),
          sub: s.bestWeight == null
              ? null
              : '${l.recordsRepsValue(s.bestWeight!.reps)} · ${formatDate(s.bestWeight!.achievedAt.toLocal())}',
          pr: s.bestWeight != null,
        ),
        if (!r.lowerIsBetter)
        stat(
          'records-best-e1rm',
          l.recordsBestE1rm,
          s.bestE1rm?.e1rmKg == null ? null : Units.format(s.bestE1rm!.e1rmKg!, unit),
          sub: s.bestE1rm == null
              ? l.recordsFormulaUsed(formulaLabel(l, s.formula))
              : '${point(s.bestE1rm!)} · ${l.recordsFormulaUsed(formulaLabel(l, s.formula))}',
          pr: s.bestE1rm?.e1rmKg != null,
        ),
        stat(
          'records-latest-measured',
          l.recordsLatestMeasured,
          r.latestMeasured == null ? null : Units.format(r.latestMeasured!.weightKg, unit),
          sub: r.latestMeasured == null ? null : formatDate(r.latestMeasured!.measuredAt.toLocal()),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(l.recordsByReps, style: theme.textTheme.titleSmall?.copyWith(color: c.accentStrong)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            key: const Key('records-by-reps'),
            children: [
              for (var reps = 1; reps <= 10; reps++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    key: Key('reps-row-$reps'),
                    children: [
                      SizedBox(width: 72, child: Text(l.recordsRepsValue(reps))),
                      Expanded(
                        child: byReps[reps] == null
                            ? Text('-', style: TextStyle(color: c.fg2))
                            : Row(
                                children: [
                                  Icon(Icons.star_rounded, size: 16, color: c.pr),
                                  const SizedBox(width: 4),
                                  Text(Units.format(byReps[reps]!.weightKg, unit), style: AppNum.style(context, 20)),
                                  Text(
                                    ' · ${formatDate(byReps[reps]!.achievedAt.toLocal())}',
                                    style: TextStyle(color: c.fg2, fontSize: 13),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ]);
      }
    }

    children.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: Text(l.recordsOneRmSection, style: theme.textTheme.titleSmall?.copyWith(color: c.accentStrong)),
      ),
    );
    if (oneRms.value != null) {
      if (oneRms.value!.isEmpty) {
        children.add(Padding(padding: const EdgeInsets.all(16), child: Text(l.recordsOneRmEmpty)));
      }
      for (final m in oneRms.value!) {
        children.add(
          ListTile(
            key: Key('onerm-${m.id}'),
            title: Text(Units.format(m.weightKg, unit), style: AppNum.medium(context)),
            subtitle: Text(
              [
                formatDate(m.measuredAt.toLocal()),
                m.calculated
                    ? (m.reps != null && m.sourceWeightKg != null
                          ? l.onermRowCalc(Units.format(m.sourceWeightKg!, unit), m.reps!)
                          : l.onermModeCalc)
                    : l.onermRowTested,
                if (m.machineName != null && m.machineName!.isNotEmpty) m.machineName!,
                if (m.note != null) m.note!,
              ].join(' · '),
            ),
            // 새 ScaffoldMessenger 아래의 context로 스낵바를 띄우려고 Builder를 쓴다.
            trailing: Builder(
              builder: (ctx) => RowMenu<String>(
                key: Key('onerm-menu-${m.id}'),
                items: [
                  RowMenuItem(
                    value: 'delete',
                    label: l.commonDelete,
                    destructive: true,
                    key: Key('onerm-delete-${m.id}'),
                  ),
                ],
                onSelected: (_) => _delete(ctx, ref, m),
              ),
            ),
          ),
        );
      }
    } else if (oneRms.hasError && !records.hasError) {
      children.add(error());
    }

    // 셸(하단 탭) Scaffold가 스낵바를 대신 띄우면 FAB를 가린다. 전용 ScaffoldMessenger로 감싸 FAB가 스낵바 위로 오게 한다.
    return ScaffoldMessenger(
      child: Scaffold(
        appBar: AppBar(
          title: Text(ex == null ? l.recordsTitle : exerciseDisplayName(context, ex)),
          actions: [
            ExerciseUnitToggle(exerciseId: exerciseId),
            IconButton(
              key: const Key('records-weight-step'),
              // 중량 단계가 정해져 있으면 강조색으로 알린다.
              tooltip: l.weightStepTitle,
              icon: Icon(
                Icons.stairs_outlined,
                color: ref.watch(exerciseWeightStepProvider(exerciseId)) == null
                    ? null
                    : Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => showWeightStepSheet(
                context,
                exerciseId: exerciseId,
                exerciseName: ex == null ? l.recordsTitle : exerciseDisplayName(context, ex),
              ),
            ),
            IconButton(
              key: const Key('records-weight-meaning'),
              tooltip: l.weightMeaningTitle,
              icon: Icon(
                Icons.fitness_center,
                color: ref.watch(exerciseWeightMeaningProvider(exerciseId)) == null
                    ? null
                    : Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => showWeightMeaningSheet(
                context,
                exerciseId: exerciseId,
                exerciseName: ex == null ? l.recordsTitle : exerciseDisplayName(context, ex),
              ),
            ),
            IconButton(
              key: const Key('records-progress'),
              tooltip: l.progressButton,
              icon: const Icon(Icons.show_chart),
              onPressed: () => onRootNavigator
                  ? Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(builder: (_) => ExerciseProgressPage(exerciseId: exerciseId)),
                    )
                  : context.push(Routes.exerciseProgress(exerciseId)),
            ),
            // 내 종목이면 ⋮ 에서 다른 종목에 합칠 수 있다(기본 제공 종목은 원본이 될 수 없다).
            if (ex != null && !ex.builtIn && ex.mergedIntoId == null)
              RowMenu<String>(
                key: const Key('records-menu'),
                items: [RowMenuItem(value: 'merge', label: l.mergeAction, key: const Key('records-merge'))],
                onSelected: (_) => onRootNavigator
                    ? Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(builder: (_) => ExerciseMergePage(fromId: exerciseId)),
                      )
                    : context.push(Routes.exerciseMerge(fromId: exerciseId)),
              ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('records-add-onerm'),
          icon: const Icon(Icons.add),
          label: Text(l.recordsOneRmAdd),
          onPressed: () => _add(context, ref),
        ),
        body: ListView(children: [...children, const SizedBox(height: 88)]),
      ),
    );
  }
}
