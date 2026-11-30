// B1 소유. PRG-6·8: 진행 중 프로그램 관리(상태·무게·다음 회차·건너뛰기·보조운동·삭제).
import '../../core/api/analysis_dto.dart' show AccessoryRecommendation;
import 'recommended_accessories.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/weight_step.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../core/units.dart';
import '../../core/widgets/reorder.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/current_set.dart' show repsRangeText;
import '../session/start_program_flow.dart';
import '../program_editor/program_editor.dart';
import 'finished_section.dart' show finishedPeriodText, finishedResultText;
import 'program_common.dart';
import 'slot_ui.dart';
import 'program_phase.dart';
import 'programs_providers.dart';

class InstanceDetailPage extends ConsumerWidget {
  const InstanceDetailPage({super.key, required this.instanceId});
  final String instanceId;

  /// 계획 캐시·화면을 갱신한다.
  Future<void> _refresh(WidgetRef ref) async {
    await ref.read(planCacheProvider).refresh(instanceId: instanceId);
    ref.invalidate(instanceViewProvider(instanceId));
    ref.invalidate(instanceListProvider);
    ref.invalidate(finishedInstanceListProvider);
  }

  /// 변경을 실행하고 계획 캐시·화면을 갱신한다. 실패하면 스낵바.
  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
  ) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      await _refresh(ref);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(errorMessage(l, e, fallback: l.instanceActionFailed)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(instanceViewProvider(instanceId));
    return Scaffold(
      appBar: AppBar(
        title: Text(async.value?.instance.name ?? l.instanceTitle),
        actions: [
          if (async.value != null)
            _InstanceMenu(
              view: async.value!,
              run: (a) => _run(context, ref, a),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(
          error: e,
          onRetry: () => ref.invalidate(instanceViewProvider(instanceId)),
        ),
        data: (v) => _Body(
          view: v,
          run: (a) => _run(context, ref, a),
          refresh: () => _refresh(ref),
        ),
      ),
    );
  }
}

enum _InstanceAction { pause, resume, finish, delete, editDef }

/// 진행 중 프로그램 상세 AppBar의 ⋮ 메뉴: 일시정지/다시 시작, 끝내기, 삭제.
class _InstanceMenu extends ConsumerWidget {
  const _InstanceMenu({required this.view, required this.run});
  final InstanceView view;
  final Future<void> Function(Future<void> Function()) run;

  Instance get inst => view.instance;

  Future<void> _setStatus(WidgetRef ref, InstanceStatus s) => run(() async {
    await ref
        .read(programRepositoryProvider)
        .patchInstance(inst.id, InstancePatch(status: s));
  });

  Future<void> _finish(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.instanceFinishConfirmTitle,
      body: l.instanceFinishConfirmBody,
      action: l.instanceFinish,
    );
    if (!ok) return;
    await _setStatus(ref, InstanceStatus.FINISHED);
  }

  Future<void> _editDef(BuildContext context, WidgetRef ref) async {
    await openProgramEditor(context, instanceId: inst.id);
    ref.invalidate(instanceViewProvider(inst.id));
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.instanceDeleteConfirmTitle(inst.name),
      body: l.instanceDeleteConfirmBody,
      action: l.commonDelete,
      destructive: true,
    );
    if (!ok) return;
    var done = false;
    await run(() async {
      await ref.read(programRepositoryProvider).deleteInstance(inst.id);
      done = true;
    });
    if (done && context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return RowMenu<_InstanceAction>(
      key: const Key('instance-menu'),
      items: [
        if (inst.status == InstanceStatus.ACTIVE)
          RowMenuItem(
            value: _InstanceAction.pause,
            label: l.instancePause,
            key: const Key('instance-pause'),
          ),
        if (inst.status == InstanceStatus.PAUSED)
          RowMenuItem(
            value: _InstanceAction.resume,
            label: l.instanceResume,
            key: const Key('instance-resume'),
          ),
        if (inst.status != InstanceStatus.FINISHED)
          RowMenuItem(
            value: _InstanceAction.finish,
            label: l.instanceFinish,
            key: const Key('instance-finish'),
          ),
        if (inst.status != InstanceStatus.FINISHED)
          const RowMenuItem(
            value: _InstanceAction.editDef,
            label: '이 진행만 고치기',
            key: Key('instance-edit-def'),
          ),
        RowMenuItem(
          value: _InstanceAction.delete,
          label: l.instanceDelete,
          destructive: true,
          key: const Key('instance-delete'),
        ),
      ],
      onSelected: (a) => switch (a) {
        _InstanceAction.pause => _setStatus(ref, InstanceStatus.PAUSED),
        _InstanceAction.resume => _setStatus(ref, InstanceStatus.ACTIVE),
        _InstanceAction.finish => _finish(context, ref),
        _InstanceAction.delete => _delete(context, ref),
        _InstanceAction.editDef => _editDef(context, ref),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.view, required this.run, required this.refresh});
  final InstanceView view;
  final Future<void> Function(Future<void> Function()) run;

  /// 시트 안에서 저장한 뒤 계획 캐시·화면을 갱신한다(저장 실패는 시트가 받는다).
  final Future<void> Function() refresh;

  Instance get inst => view.instance;

  String _liftName(BuildContext context, String key) =>
      view.lifts[key]?.name(context) ?? key;

  Future<void> _setStatus(WidgetRef ref, InstanceStatus s) => run(() async {
    await ref
        .read(programRepositoryProvider)
        .patchInstance(inst.id, InstancePatch(status: s));
  });

  Future<void> _skipNext(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final next = view.plan.firstOrNull;
    if (next == null) return;
    final fixed = inst.skipPolicy == SkipPolicy.FIXED_DATE;
    final ok = await confirmAction(
      context,
      title: l.instanceSkipConfirmTitle,
      body: fixed
          ? l.instanceSkipConfirmFixed(next.dayName)
          : l.instanceSkipConfirmShift(next.dayName),
      action: l.instanceSkipNext,
    );
    if (!ok) return;
    final planSeq = (inst.state.seq ?? 0) + 1;
    await run(() async {
      await ref.read(programRepositoryProvider).skip(inst.id, planSeq);
    });
  }

  Future<void> _adjust(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(programRepositoryProvider);
    await showFormSheet<bool>(
      context,
      builder: (_) => _AdjustSheet(
        state: inst.state,
        unitOf: (k) => ref.read(exerciseUnitProvider(view.lifts[k]?.exerciseId)),
        nameOf: (k) => _liftName(context, k),
        save: (tm, working, e1rm) async {
          await repo.patchInstance(
            inst.id,
            InstancePatch(
              adjustTm: tm.isEmpty ? null : tm,
              adjustWorking: working.isEmpty ? null : working,
              adjustE1rm: e1rm.isEmpty ? null : e1rm,
            ),
          );
          await refresh();
        },
      ),
    );
  }

  /// 종목 키 행 ⋮ '종목 바꾸기': 종목을 고르면 프로그램의 그 종목을 바꾼다(PRG-7, 온라인).
  Future<void> _swapLift(BuildContext context, WidgetRef ref, String liftKey) async {
    final slot = _slotOf(liftKey);
    if (slot != null) {
      final r = await chooseSlot(context, ref, instanceId: inst.id, liftKey: liftKey, label: slot.label);
      if (r == SlotResult.chosen) await refresh();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final l = AppLocalizations.of(context);
    final exerciseId = await context.push<String>(Routes.pickExercise);
    if (exerciseId == null || !context.mounted) return;
    try {
      await ref.read(programRepositoryProvider).swapLift(inst.id, liftKey, exerciseId);
      await refresh();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(slotErrorMessage(l, e))));
    }
  }

  /// 슬롯 lift면 그 슬롯(라벨). 정의(인스턴스 사본 우선)나 계획에 슬롯이 있으면 슬롯이다.
  SlotDef? _slotOf(String liftKey) {
    for (final s in programSlots(inst.definition ?? view.program.definition)) {
      if (s.key == liftKey) return s;
    }
    for (final w in view.plan) {
      for (final e in w.exercises) {
        if (e.key == liftKey && e.slot != null) return SlotDef(key: liftKey, label: e.slot!.label, dayName: '');
      }
    }
    return null;
  }

  List<Map<String, Object?>> get _days => programDays(view.program.definition);

  Future<void> _addAccessory(
    BuildContext context,
    WidgetRef ref,
    String dayKey,
  ) async {
    // v1.1 추천이 있으면 먼저 추천 목록(이유 한 줄)과 '직접 고르기'를 보여 준다.
    final recs = ref.read(accessoryRecsProvider(inst.id)).value ?? const <AccessoryRecommendation>[];
    String? exerciseId;
    if (recs.isEmpty) {
      exerciseId = await context.push<String>(Routes.pickExercise);
    } else {
      final choice = await showFormSheet<String>(
        context,
        builder: (_) => _AccessoryChoiceSheet(recs: recs),
      );
      if (choice == null || !context.mounted) return;
      exerciseId = choice == _kPickMyself ? await context.push<String>(Routes.pickExercise) : choice;
    }
    if (exerciseId == null || !context.mounted) return;
    await _addAccessoryWith(context, ref, dayKey, exerciseId);
  }

  /// 인스턴스 상세의 추천 항목을 눌렀을 때: 요일이 하나면 바로, 여럿이면 요일을 먼저 고른다.
  Future<void> _addRecommended(BuildContext context, WidgetRef ref, AccessoryRecommendation rec) async {
    final days = _days;
    if (days.isEmpty) return;
    var dayKey = days.first['key'] as String;
    if (days.length > 1) {
      final picked = await showFormSheet<String>(
        context,
        builder: (_) => _DayChoiceSheet(days: days),
      );
      if (picked == null || !context.mounted) return;
      dayKey = picked;
    }
    await _addAccessoryWith(context, ref, dayKey, rec.exerciseId);
  }

  Future<void> _addAccessoryWith(
    BuildContext context,
    WidgetRef ref,
    String dayKey,
    String exerciseId,
  ) async {
    final repo = ref.read(programRepositoryProvider);
    await showFormSheet<bool>(
      context,
      builder: (_) => AccessorySheet(
        unit: ref.read(exerciseUnitProvider(exerciseId)),
        save: (res) async {
          final same = view.accessories.where((a) => a.dayKey == dayKey).length;
          final list = [
            ...view.accessories,
            Accessory(
              id: newId(),
              dayKey: dayKey,
              exerciseId: exerciseId,
              position: same,
              sets: res.sets,
              reps: res.reps,
              weightKg: res.weightKg,
            ),
          ];
          await repo.putAccessories(inst.id, list);
          await refresh();
        },
      ),
    );
  }

  Future<void> _removeAccessory(
    BuildContext context,
    WidgetRef ref,
    Accessory a,
  ) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(programRepositoryProvider);
    final rest = [
      for (final x in view.accessories)
        if (x.id != a.id) x,
    ];
    // 같은 날 안에서 position을 0부터 다시 매긴다.
    final counters = <String, int>{};
    final list = [
      for (final x in rest)
        Accessory(
          id: x.id,
          dayKey: x.dayKey,
          exerciseId: x.exerciseId,
          position:
              counters.update(x.dayKey, (n) => n + 1, ifAbsent: () => 1) - 1,
          sets: x.sets,
          reps: x.reps,
          weightKg: x.weightKg,
        ),
    ];
    var done = false;
    await run(() async {
      await repo.putAccessories(inst.id, list);
      done = true;
    });
    if (!done) return;
    // 되돌리기: 지우기 전 목록을 다시 넣는다. 지운 줄은 새 id로 넣어 동기화 삭제 표시와 부딪히지 않게 한다.
    final before = [
      for (final x in view.accessories)
        if (x.id == a.id)
          Accessory(
            id: newId(),
            dayKey: x.dayKey,
            exerciseId: x.exerciseId,
            position: x.position,
            sets: x.sets,
            reps: x.reps,
            weightKg: x.weightKg,
          )
        else
          x,
    ];
    showUndoSnack(
      messenger,
      l,
      message: l.instanceAccessoryRemoved,
      onUndo: () async {
        await repo.putAccessories(inst.id, before);
        await refresh();
      },
    );
  }

  /// 같은 요일 안에서 보조운동을 끌어 순서를 바꾼다. 다른 요일은 그대로, 그 요일만 position 0부터 다시 매긴다.
  Future<void> _reorderAccessory(
    WidgetRef ref,
    String dayKey,
    int from,
    int to,
  ) async {
    final dayList = _dayAccessories(dayKey);
    if (from == to ||
        from < 0 ||
        from >= dayList.length ||
        to < 0 ||
        to >= dayList.length) {
      return;
    }
    final moved = movedItem(dayList, from, to);
    final list = [
      for (final x in view.accessories)
        if (x.dayKey != dayKey) x,
      for (var i = 0; i < moved.length; i++)
        Accessory(
          id: moved[i].id,
          dayKey: moved[i].dayKey,
          exerciseId: moved[i].exerciseId,
          position: i,
          sets: moved[i].sets,
          reps: moved[i].reps,
          weightKg: moved[i].weightKg,
        ),
    ];
    await run(() async {
      await ref.read(programRepositoryProvider).putAccessories(inst.id, list);
    });
  }

  List<Accessory> _dayAccessories(String dayKey) {
    final l = [
      for (final a in view.accessories)
        if (a.dayKey == dayKey) a,
    ];
    // 정렬은 안정적이라 position이 같으면 받은 순서를 지킨다.
    return [...l]..sort((a, b) => a.position.compareTo(b.position));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    WeightUnit unitOf(String? id) => id == null ? WeightUnit.KG : (units[id] ?? WeightUnit.KG);
    final st = inst.state;
    final fixedOk = programHasWeekdays(view.program.definition);
    final next = view.plan.firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(label: Text(statusLabel(l, inst.status))),
            if (st.week != null)
              Text(l.instanceProgress(st.week!, st.cycle ?? 1)),
            if (instanceProgressText(l, inst) case final t?) Text(t, key: const Key('instance-phase-progress')),
          ],
        ),
        if (inst.status == InstanceStatus.FINISHED) ...[
          const SizedBox(height: 8),
          Text(finishedPeriodText(l, inst), key: const Key('instance-finished-period')),
          if (finishedResultText(l, inst) case final r?) Text(r, key: const Key('instance-finished-result')),
          if (inst.nextInstanceId != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('instance-finished-next'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => context.push(Routes.instanceDetail(inst.nextInstanceId!)),
                child: Text(l.progFinishedNextLink),
              ),
            )
          else if (inst.nextError != null)
            Text(l.progFinishedNextError(inst.nextError!), key: const Key('instance-finished-error')),
        ],
        const SizedBox(height: 8),
        if (inst.status == InstanceStatus.PAUSED) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('instance-resume-button'),
              onPressed: () => _setStatus(ref, InstanceStatus.ACTIVE),
              child: Text(l.instanceResume),
            ),
          ),
        ],
        if (next != null && inst.status == InstanceStatus.ACTIVE) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('instance-start'),
              onPressed: () => startProgramFlow(
                context,
                ref,
                instanceId: inst.id,
                programName: inst.name,
              ),
              child: Text(
                '${l.instanceStartToday} · ${next.dayName} · ${l.instanceProgress(next.week, next.cycle)}',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Text(l.instanceNextSection, style: theme.textTheme.titleMedium),
        if (view.plan.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l.instanceNoNext),
          ),
        for (final w in view.plan)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      w.dayName,
                      l.instanceProgress(w.week, w.cycle),
                      if (w.scheduledDate != null) formatDate(w.scheduledDate!),
                    ].join(' · '),
                    style: theme.textTheme.titleSmall,
                  ),
                  for (final e in w.exercises)
                    if (e.exerciseId == null)
                      Row(
                        key: Key('plan-unchosen-${w.planSeq}-${e.key}'),
                        children: [
                          Expanded(child: Text(l.slotUnchosenHint(plannedTitle(l, e, null)), style: theme.textTheme.bodySmall)),
                          if (inst.status == InstanceStatus.ACTIVE)
                            TextButton(
                              key: Key('plan-choose-${w.planSeq}-${e.key}'),
                              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                              onPressed: () => _swapLift(context, ref, e.key),
                              child: Text(l.slotChoose),
                            ),
                        ],
                      )
                    else
                      Text(
                        '${plannedTitle(l, e, view.exerciseNames[e.exerciseId]?.name(context))}'
                        '${e.accessory ? ' (${l.instanceAccessories})' : ''}  ${_planSummary(l, e, unitOf(e.exerciseId))}',
                        style: theme.textTheme.bodySmall,
                      ),
                ],
              ),
            ),
          ),
        if (next != null && inst.status == InstanceStatus.ACTIVE)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _skipNext(context, ref),
              icon: const Icon(Icons.skip_next),
              label: Text(l.instanceSkipNext),
            ),
          ),
        const SizedBox(height: 16),
        Text(l.instanceSkipPolicy, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<SkipPolicy>(
            key: const Key('instance-skip-policy'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: SkipPolicy.SHIFT,
                label: Text(
                  l.progSkipShiftSeg,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ButtonSegment(
                value: SkipPolicy.FIXED_DATE,
                enabled: fixedOk,
                label: Text(
                  l.progSkipFixedSeg,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            selected: {inst.skipPolicy},
            onSelectionChanged: (s) {
              final p = s.first;
              if (p == inst.skipPolicy) return;
              run(() async {
                await ref
                    .read(programRepositoryProvider)
                    .patchInstance(inst.id, InstancePatch(skipPolicy: p));
              });
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          inst.skipPolicy == SkipPolicy.SHIFT
              ? l.programSkipShiftDesc
              : (fixedOk
                    ? l.programSkipFixedDesc
                    : l.programSkipFixedUnavailable),
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.of(context).fg2,
          ),
        ),
        if (!fixedOk)
          Text(
            l.programSkipFixedUnavailable,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).fg2,
            ),
          ),
        const SizedBox(height: 16),
        Text(l.instanceWeights, style: theme.textTheme.titleMedium),
        for (final k in {...st.tm.keys, ...st.working.keys, ...st.e1rm.keys})
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(_liftName(context, k)),
            trailing: k.startsWith('acc:')
                ? null
                : RowMenu<String>(
                    key: ValueKey('lift-menu-$k'),
                    items: [
                      RowMenuItem(
                        value: 'swap',
                        label: _slotOf(k) == null
                            ? l.instanceSwapLift
                            : (view.lifts[k]?.exerciseId == null ? l.slotChoose : l.slotChange),
                        key: ValueKey('swap-lift-$k'),
                      ),
                    ],
                    onSelected: (_) => _swapLift(context, ref, k),
                  ),
            subtitle: Text(
              [
                if (st.tm[k] != null)
                  l.instanceTmLabel(Units.format(st.tm[k]!, unitOf(view.lifts[k]?.exerciseId))),
                if (st.working[k] != null)
                  l.instanceWorkingLabel(Units.format(st.working[k]!, unitOf(view.lifts[k]?.exerciseId))),
                if (st.e1rm[k] != null)
                  l.instanceE1rmLabel(Units.format(st.e1rm[k]!, unitOf(view.lifts[k]?.exerciseId))),
              ].join(' · '),
              style: AppNum.table(context),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _adjust(context, ref),
            icon: const Icon(Icons.tune),
            label: Text(l.instanceAdjust),
          ),
        ),
        const SizedBox(height: 16),
        Text(l.instanceAccessories, style: theme.textTheme.titleMedium),
        RecommendedAccessories(instanceId: inst.id, onPick: (r) => _addRecommended(context, ref, r)),
        for (final day in _days) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    day['name'] as String,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: ValueKey('add-accessory-${day['key']}'),
                  tooltip: l.instanceAccessoryAdd,
                  icon: const Icon(Icons.add),
                  onPressed: () =>
                      _addAccessory(context, ref, day['key'] as String),
                ),
              ],
            ),
          ),
          if (!view.accessories.any((a) => a.dayKey == day['key']))
            Text(l.instanceAccessoryEmpty, style: theme.textTheme.bodySmall),
          if (view.accessories.any((a) => a.dayKey == day['key']))
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              proxyDecorator: reorderProxy(),
              onReorderStart: (_) => reorderHaptic(),
              onReorderItem: (o, n) =>
                  _reorderAccessory(ref, day['key'] as String, o, n),
              children: [
                for (final (i, a) in _dayAccessories(
                  day['key'] as String,
                ).indexed)
                  ListTile(
                    key: ValueKey('accessory-${a.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      view.exerciseNames[a.exerciseId]?.name(context) ??
                          a.exerciseId,
                    ),
                    subtitle: Text(
                      [
                        l.instanceAccessorySummary(a.sets, a.reps),
                        if (a.weightKg != null) Units.format(a.weightKg!, unitOf(a.exerciseId)),
                      ].join(' · '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: l.instanceAccessoryRemove,
                          icon: const Icon(Icons.close),
                          onPressed: () => _removeAccessory(context, ref, a),
                        ),
                        ReorderableDragStartListener(
                          key: ValueKey('accessory-handle-${a.id}'),
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(Icons.drag_handle),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  /// "100 kg 5×5" / "60 kg ×8, ×6". 무게가 같고 횟수가 같으면 묶는다.
  String _planSummary(AppLocalizations l, PlannedExercise e, WeightUnit unit) {
    final sets = [
      for (final s in e.sets)
        if (!s.isWarmup) s,
    ];
    if (sets.isEmpty) return '';
    // 시간 세트·총 반복은 횟수 표기 대신 목표 문구로.
    if (sets.any((s) => s.isTimed || s.totalReps != null)) return summarizePlannedSets(sets, unit, l);
    final w0 = sets.first.targetWeightKg;
    final r0 = sets.first.targetReps;
    final m0 = sets.first.targetRepsMax;
    final uniform = sets.every(
      (s) =>
          s.targetWeightKg == w0 &&
          s.targetReps == r0 &&
          s.targetRepsMax == m0 &&
          !s.isAmrap,
    );
    final weight = w0 == null ? '' : '${Units.format(w0, unit)} ';
    if (uniform) return '$weight${sets.length}×${repsRangeText(r0, m0)}';
    return sets
        .map(
          (s) =>
              '${s.targetWeightKg == null ? '' : '${Units.format(s.targetWeightKg!, unit, withUnit: false)}×'}${s.isAmrap ? '${s.targetReps}+' : repsRangeText(s.targetReps, s.targetRepsMax)}',
        )
        .join(', ');
  }
}

class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({
    required this.state,
    required this.unitOf,
    required this.nameOf,
    required this.save,
  });
  final InstanceState state;

  /// 종목 키 → 그 종목의 표시 단위.
  final WeightUnit Function(String key) unitOf;
  final String Function(String key) nameOf;

  /// 바뀐 값(kg)을 저장한다. 실패하면 예외를 던져 시트가 입력을 유지하게 한다.
  final Future<void> Function(
    Map<String, double> tm,
    Map<String, double> working,
    Map<String, double> e1rm,
  )
  save;

  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends State<_AdjustSheet> {
  final Map<String, TextEditingController> _tm = {};
  final Map<String, TextEditingController> _working = {};
  final Map<String, TextEditingController> _e1rm = {};

  @override
  void initState() {
    super.initState();
    for (final e in widget.state.e1rm.entries) {
      _e1rm[e.key] = TextEditingController(text: Units.format(e.value, widget.unitOf(e.key), withUnit: false));
    }
    for (final e in widget.state.tm.entries) {
      _tm[e.key] = TextEditingController(
        text: Units.format(e.value, widget.unitOf(e.key), withUnit: false),
      );
    }
    for (final e in widget.state.working.entries) {
      _working[e.key] = TextEditingController(
        text: Units.format(e.value, widget.unitOf(e.key), withUnit: false),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [..._tm.values, ..._working.values, ..._e1rm.values]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 바뀐 값만 kg로.
  Map<String, double> _changed(
    Map<String, TextEditingController> ctrls,
    Map<String, double> old,
  ) {
    final out = <String, double>{};
    for (final e in ctrls.entries) {
      final v = parseNumber(e.value.text);
      if (v == null || v <= 0) continue;
      final kg = Units.fromDisplay(v, widget.unitOf(e.key));
      if ((kg - old[e.key]!).abs() > 0.005) out[e.key] = kg;
    }
    return out;
  }

  /// 모든 칸이 같은 단위면 그 단위, 섞여 있으면 null.
  WeightUnit? get _commonUnit {
    final us = {for (final k in [..._tm.keys, ..._working.keys, ..._e1rm.keys]) widget.unitOf(k)};
    return us.length == 1 ? us.first : (us.isEmpty ? WeightUnit.KG : null);
  }

  Future<bool?> _submit() async {
    final tm = _changed(_tm, widget.state.tm);
    final working = _changed(_working, widget.state.working);
    final e1rm = _changed(_e1rm, widget.state.e1rm);
    if (tm.isNotEmpty || working.isNotEmpty || e1rm.isNotEmpty) await widget.save(tm, working, e1rm);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget field(
      String keyPrefix,
      String key,
      String label,
      TextEditingController c,
    ) => WeightStepField(
      fieldKey: ValueKey('$keyPrefix-$key'),
      minusKey: ValueKey('$keyPrefix-$key-minus'),
      plusKey: ValueKey('$keyPrefix-$key-plus'),
      controller: c,
      unit: widget.unitOf(key),
      showSelector: false,
      textAlign: TextAlign.start,
      decoration: InputDecoration(
        labelText: '$label (${Units.unitName(widget.unitOf(key))})',
        border: const OutlineInputBorder(),
      ),
    );
    return FormSheet<bool>(
      title: l.instanceAdjust,
      submitLabel: l.commonSave,
      failureMessage: (e) =>
          errorMessage(l, e, fallback: l.instanceActionFailed),
      onSubmit: _submit,
      children: [
        Text(l.instanceAdjustHelp),
        WeightStepSelector(unit: _commonUnit),
        for (final e in _tm.entries)
          field('adjust-tm', e.key, '${widget.nameOf(e.key)} · TM', e.value),
        for (final e in _working.entries)
          field(
            'adjust-working',
            e.key,
            '${widget.nameOf(e.key)} · ${l.programStartWorking}',
            e.value,
          ),
        for (final e in _e1rm.entries)
          field('adjust-e1rm', e.key, '${widget.nameOf(e.key)} · ${l.progStartE1rmField}', e.value),
      ],
    );
  }
}

const _kPickMyself = '__pick__';

/// 보조 종목 추가 첫 단계: 추천(이유 한 줄)을 누르면 그 종목으로, '직접 고르기'는 종목 고르기 화면으로.
class _AccessoryChoiceSheet extends StatelessWidget {
  const _AccessoryChoiceSheet({required this.recs});
  final List<AccessoryRecommendation> recs;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.instanceAccessoryAdd, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(l.accRecTitle, style: Theme.of(context).textTheme.titleSmall),
            for (final r in recs)
              ListTile(
                key: ValueKey('sheet-rec-${r.exerciseId}'),
                contentPadding: EdgeInsets.zero,
                title: Text(r.nameKo),
                subtitle: Text(r.reason),
                trailing: const Icon(Icons.add),
                onTap: () => Navigator.of(context).pop(r.exerciseId),
              ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('sheet-pick-myself'),
              onPressed: () => Navigator.of(context).pop(_kPickMyself),
              child: Text(l.accRecPickMyself),
            ),
          ],
        ),
      ),
    );
  }
}

/// 추천을 어느 요일에 넣을지 고른다.
class _DayChoiceSheet extends StatelessWidget {
  const _DayChoiceSheet({required this.days});
  final List<Map<String, Object?>> days;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.accRecWhichDay, style: Theme.of(context).textTheme.titleLarge),
            for (final d in days)
              ListTile(
                key: ValueKey('rec-day-${d['key']}'),
                contentPadding: EdgeInsets.zero,
                title: Text(d['name'] as String),
                onTap: () => Navigator.of(context).pop(d['key'] as String),
              ),
          ],
        ),
      ),
    );
  }
}

typedef AccessoryInput = ({int sets, int reps, double? weightKg});

class AccessorySheet extends StatefulWidget {
  const AccessorySheet({super.key, required this.unit, required this.save});
  final WeightUnit unit;
  final Future<void> Function(AccessoryInput res) save;

  @override
  State<AccessorySheet> createState() => AccessorySheetState();
}

class AccessorySheetState extends State<AccessorySheet> {
  final _sets = TextEditingController(text: '3');
  final _reps = TextEditingController(text: '10');
  final _weight = TextEditingController();

  @override
  void dispose() {
    _sets.dispose();
    _reps.dispose();
    _weight.dispose();
    super.dispose();
  }

  Future<bool?> _submit() async {
    final sets = int.tryParse(_sets.text.trim());
    final reps = int.tryParse(_reps.text.trim());
    if (sets == null || sets <= 0 || reps == null || reps <= 0) return null;
    final w = parseNumber(_weight.text);
    await widget.save((
      sets: sets,
      reps: reps,
      weightKg: w == null || w <= 0 ? null : Units.fromDisplay(w, widget.unit),
    ));
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final unitText = widget.unit == WeightUnit.KG ? 'kg' : 'lb';
    final sets = int.tryParse(_sets.text.trim());
    final reps = int.tryParse(_reps.text.trim());
    final valid = sets != null && sets > 0 && reps != null && reps > 0;
    return FormSheet<bool>(
      title: l.instanceAccessoryAdd,
      submitLabel: l.commonAdd,
      enabled: valid,
      failureMessage: (e) =>
          errorMessage(l, e, fallback: l.instanceActionFailed),
      onSubmit: _submit,
      children: [
        TextField(
          key: const ValueKey('acc-sets'),
          controller: _sets,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: l.instanceAccessorySets),
        ),
        TextField(
          key: const ValueKey('acc-reps'),
          controller: _reps,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: l.instanceAccessoryReps),
        ),
        WeightStepField(
          fieldKey: const ValueKey('acc-weight'),
          minusKey: const ValueKey('acc-weight-minus'),
          plusKey: const ValueKey('acc-weight-plus'),
          controller: _weight,
          unit: widget.unit,
          textAlign: TextAlign.start,
          decoration: InputDecoration(
            labelText: l.instanceAccessoryWeight(unitText),
          ),
        ),
      ],
    );
  }
}
