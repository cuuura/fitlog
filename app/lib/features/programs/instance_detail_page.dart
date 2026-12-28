// B1 소유. PRG-6·8: 진행 중 프로그램 관리(상태·무게·다음 회차·건너뛰기·보조운동·삭제).
import '../../core/ui/weight_meaning.dart';
import '../../core/api/analysis_dto.dart' show AccessoryRecommendation;
import 'recommended_accessories.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/history_dto.dart' show InstanceChange;
import '../../core/api/program_dto.dart';
import '../../core/config.dart';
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
import '../session/session_controller.dart' show activeSessionProvider;
import '../session/start_program_flow.dart';
import '../web/plan/web_plan_widgets.dart' show kWebWideBreakpoint;
import '../../core/clock.dart';
import 'planned_session_view.dart';
import '../program_editor/program_editor.dart';
import 'finished_section.dart' show finishedPeriodText, finishedResultText;
import 'history/instance_history_page.dart';
import 'instance_diagnostics.dart';
import 'instance_weekdays_sheet.dart';
import 'program_common.dart';
import 'slot_ui.dart';
import 'program_phase.dart';
import 'programs_providers.dart';

/// 계획 캐시·화면을 갱신한다.
Future<void> refreshInstance(WidgetRef ref, String instanceId) async {
  await ref.read(planCacheProvider).refresh(instanceId: instanceId);
  ref.invalidate(instanceViewProvider(instanceId));
  ref.invalidate(instanceListProvider);
  ref.invalidate(finishedInstanceListProvider);
}

/// 변경을 실행하고 계획 캐시·화면을 갱신한다. 실패하면 스낵바.
Future<void> runInstanceAction(
  BuildContext context,
  WidgetRef ref,
  String instanceId,
  Future<void> Function() action,
) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    await refreshInstance(ref, instanceId);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorMessage(l, e, fallback: l.instanceActionFailed))));
  }
}

/// 슬롯 lift면 그 슬롯(라벨). 정의(인스턴스 사본 우선)나 계획에 슬롯이 있으면 슬롯이다.
SlotDef? slotOfLift(InstanceView view, String liftKey) {
  for (final s in programSlots(view.instance.definition ?? view.program.definition)) {
    if (s.key == liftKey) return s;
  }
  for (final w in view.plan) {
    for (final e in w.exercises) {
      if (e.key == liftKey && e.slot != null) return SlotDef(key: liftKey, label: e.slot!.label, dayName: '');
    }
  }
  return null;
}

/// 종목 키 '종목 바꾸기'/'고르기': 종목을 고르면 프로그램의 그 종목을 바꾼다(PRG-7, 온라인).
Future<void> swapLiftFlow(BuildContext context, WidgetRef ref, InstanceView view, String liftKey) async {
  final inst = view.instance;
  final slot = slotOfLift(view, liftKey);
  if (slot != null) {
    final r = await chooseSlot(context, ref, instanceId: inst.id, liftKey: liftKey, label: slot.label);
    if (r == SlotResult.chosen) await refreshInstance(ref, inst.id);
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final l = AppLocalizations.of(context);
  final exerciseId = await context.push<String>(Routes.pickExercise);
  if (exerciseId == null || !context.mounted) return;
  try {
    await ref.read(programRepositoryProvider).swapLift(inst.id, liftKey, exerciseId);
    await refreshInstance(ref, inst.id);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(slotErrorMessage(l, e))));
  }
}

/// 이 회차 건너뛰기(확인 후). 서버는 다음 회차(seq+1)만 건너뛸 수 있다. 건너뛰었으면 true.
Future<bool> skipPlannedWorkout(BuildContext context, WidgetRef ref, InstanceView view, PlannedWorkout w) async {
  final l = AppLocalizations.of(context);
  final inst = view.instance;
  final fixed = inst.skipPolicy == SkipPolicy.FIXED_DATE;
  final ok = await confirmAction(
    context,
    title: l.instanceSkipConfirmTitle,
    body: fixed ? l.instanceSkipConfirmFixed(w.dayName) : l.instanceSkipConfirmShift(w.dayName),
    action: l.instanceSkipNext,
  );
  if (!ok || !context.mounted) return false;
  var done = false;
  await runInstanceAction(context, ref, inst.id, () async {
    await ref.read(programRepositoryProvider).skip(inst.id, (inst.state.seq ?? 0) + 1);
    done = true;
  });
  return done;
}

/// 이 회차가 서버 기준 '다음 회차'(건너뛸 수 있는 회차)인가.
bool isSkippablePlan(InstanceView view, PlannedWorkout w) =>
    view.instance.status == InstanceStatus.ACTIVE && w.planSeq == (view.instance.state.seq ?? 0) + 1;

class InstanceDetailPage extends ConsumerWidget {
  const InstanceDetailPage({super.key, required this.instanceId});
  final String instanceId;

  Future<void> _refresh(WidgetRef ref) => refreshInstance(ref, instanceId);

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action) =>
      runInstanceAction(context, ref, instanceId, action);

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

enum _InstanceAction { pause, resume, finish, delete, editDef, history, diagnostics }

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

  /// 문제 신고용 진단 정보를 JSON으로 클립보드에 복사한다. 새 요청 없이 이미 읽은 값과 변경 이력(읽을 수 있을 때)만 쓴다.
  Future<void> _copyDiagnostics(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var history = const <InstanceChange>[];
    try {
      history = await ref.read(instanceChangesProvider(inst.id).future);
    } catch (_) {} // 이력을 못 읽어도 나머지는 복사한다
    final json = instanceDiagnosticsJson(
      buildInstanceDiagnostics(
        instance: inst,
        plan: view.plan,
        history: history,
        now: ref.read(clockProvider)(),
        apiBaseUrl: AppConfig.apiBaseUrl,
      ),
    );
    await Clipboard.setData(ClipboardData(text: json));
    messenger.showSnackBar(SnackBar(content: Text(l.diagCopied)));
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
        const RowMenuItem(
          value: _InstanceAction.history,
          label: '변경 이력',
          key: Key('instance-history'),
        ),
        RowMenuItem(
          value: _InstanceAction.diagnostics,
          label: l.diagCopy,
          key: const Key('instance-diagnostics'),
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
        _InstanceAction.history => openInstanceHistory(context, inst.id),
        _InstanceAction.diagnostics => _copyDiagnostics(context, ref),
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

  /// 요일 시트. [fixed]면 모든 날에 요일을 골라야 하고, 저장할 때 skipPolicy FIXED_DATE를 함께 보낸다.
  Future<void> _editWeekdays(BuildContext context, WidgetRef ref, Map<String, Object?> def, {bool fixed = false}) async {
    final repo = ref.read(programRepositoryProvider);
    await showInstanceWeekdaysSheet(
      context,
      definition: def,
      requireAll: fixed,
      save: (changed, toProgram) async {
        await repo.patchInstance(
          inst.id,
          InstancePatch(
            weekdays: changed,
            skipPolicy: fixed ? SkipPolicy.FIXED_DATE : null,
            saveWeekdaysToProgram: toProgram,
          ),
        );
        await refresh();
      },
    );
  }

  Future<void> _adjust(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(programRepositoryProvider);
    await showFormSheet<bool>(
      context,
      builder: (_) => _AdjustSheet(
        programId: inst.programId,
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

  Future<void> _swapLift(BuildContext context, WidgetRef ref, String liftKey) =>
      swapLiftFlow(context, ref, view, liftKey);

  SlotDef? _slotOf(String liftKey) => slotOfLift(view, liftKey);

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
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, box) => _buildBody(context, ref, box.maxWidth >= kWebWideBreakpoint - 48),
  );

  Widget _buildBody(BuildContext context, WidgetRef ref, bool wide) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    WeightUnit unitOf(String? id) => id == null ? WeightUnit.KG : (units[id] ?? WeightUnit.KG);
    final st = inst.state;
    final def = inst.definition ?? view.program.definition;
    final fixedOk = programHasWeekdays(def);
    final plans = view.plan;
    final active = ref.watch(activeSessionProvider).value;
    final runningHere = active != null && active.isActive && active.programInstanceId == inst.id;
    final nowLocal = ref.watch(clockProvider)().toLocal();
    // 현재 회차: 진행 중인 회차 > 오늘 예정 > 가장 가까운 다음 회차.
    PlannedWorkout? current;
    if (runningHere) current = plans.where((w) => w.planSeq == active.planSeq).firstOrNull;
    current ??= plans.where((w) => planIsToday(w, nowLocal)).firstOrNull ?? plans.firstOrNull;
    final upcoming = [
      for (final w in plans)
        if (w.planSeq != current?.planSeq) w,
    ];
    final running = runningHere && current != null && current.planSeq == active.planSeq;
    final currentSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.planCurrentSection, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (current == null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(l.instanceNoNext))
        else
          _CurrentCard(
            view: view,
            plan: current,
            session: running ? active : null,
            today: planIsToday(current, nowLocal),
            nameOf: (id) => id == null ? null : view.exerciseNames[id]?.name(context),
          ),
      ],
    );
    final nextSection = _NextSessions(view: view, upcoming: upcoming, wide: wide, session: running ? active : null);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        // 원본 프로그램이 바뀌었으면 최신 정의를 적용할 수 있게 알린다.
        if (inst.stale && inst.status != InstanceStatus.FINISHED)
          StaleDefinitionBanner(instanceId: inst.id, programId: inst.programId, refresh: refresh),
        // 같은 프로그램이 따로 더 진행 중이면(실수로 두 번 시작한 경우 등) 알리고 그쪽으로 이동할 수 있게 한다.
        if (inst.sameProgramActive.isNotEmpty)
          _SameProgramBanner(count: inst.sameProgramActive.length, otherId: inst.sameProgramActive.first),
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
        const SizedBox(height: 16),
        if (wide)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: currentSection),
                  const SizedBox(width: 16),
                  Expanded(child: nextSection),
                ],
              ),
            ),
          )
        else ...[
          currentSection,
          const SizedBox(height: 16),
          nextSection,
        ],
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
              if (p == SkipPolicy.FIXED_DATE && !fixedOk) {
                // 요일이 비어 있으면 요일 시트를 먼저 띄우고, 요일과 정책을 한 번에 보낸다.
                _editWeekdays(context, ref, def, fixed: true);
                return;
              }
              run(() async {
                await ref
                    .read(programRepositoryProvider)
                    .patchInstance(inst.id, InstancePatch(skipPolicy: p));
              });
            },
          ),
        ),
        InstanceWeekdaysRow(definition: def, onEdit: () => _editWeekdays(context, ref, def)),
        const SizedBox(height: 6),
        Text(
          inst.skipPolicy == SkipPolicy.SHIFT
              ? l.programSkipShiftDesc
              : (fixedOk
                    ? l.programSkipFixedDesc
                    : l.instanceSkipFixedNeedsWeekdays),
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.of(context).fg2,
          ),
        ),
        if (!fixedOk)
          Text(
            l.instanceSkipFixedNeedsWeekdays,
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
}

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({
    required this.programId,
    required this.state,
    required this.unitOf,
    required this.nameOf,
    required this.save,
  });
  final String programId;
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
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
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

  /// 제안이 있는 줄(키·종류가 맞는 TM/작업 무게/E1RM)을 제안값으로 한 번에 채운다.
  void _recalc(List<SuggestItem> items) {
    for (final it in items) {
      final kg = it.suggestedKg;
      if (kg == null) continue;
      final ctrl = switch (it.needs) {
        SuggestNeeds.TM => _tm[it.key],
        SuggestNeeds.WORKING => _working[it.key],
        SuggestNeeds.E1RM => _e1rm[it.key],
      };
      ctrl?.text = Units.format(kg, widget.unitOf(it.key), withUnit: false);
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
    final items = ref.watch(programSuggestProvider(widget.programId)).value ?? const <SuggestItem>[];
    SuggestItem? sugOf(String key, SuggestNeeds needs) {
      for (final it in items) {
        if (it.key == key && it.needs == needs) return it;
      }
      return null;
    }

    Widget field(
      String keyPrefix,
      String key,
      String label,
      TextEditingController c,
    ) => LabeledStepField(
      label: '$label (${Units.unitName(widget.unitOf(key))})',
      child: WeightStepField(
        centered: true,
        fieldKey: ValueKey('$keyPrefix-$key'),
        stepKey: (c) => ValueKey('$keyPrefix-$key-$c'),
        controller: c,
        unit: widget.unitOf(key),
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
    );
    // TM·작업 무게 줄: 값 칸 + 1RM 계산 도우미 + 1RM에 가까우면 경고.
    Widget rmField(String keyPrefix, String key, String label, TextEditingController c, SuggestNeeds needs) =>
        _AdjustRmHelper(
          key: ValueKey('adjust-helper-$key-${needs.name}'),
          rmKey: key,
          controller: c,
          unit: widget.unitOf(key),
          item: sugOf(key, needs),
          field: field(keyPrefix, key, label, c),
        );
    return FormSheet<bool>(
      title: l.instanceAdjust,
      submitLabel: l.commonSave,
      failureMessage: (e) =>
          errorMessage(l, e, fallback: l.instanceActionFailed),
      onSubmit: _submit,
      children: [
        Text(l.instanceAdjustHelp),
        if (items.any((it) => it.suggestedKg != null))
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('adjust-recalc'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _recalc(items)),
              icon: const Icon(Icons.calculate_outlined),
              label: Text(l.adjustRecalc),
            ),
          ),
        for (final e in _tm.entries)
          rmField('adjust-tm', e.key, '${widget.nameOf(e.key)} · TM', e.value, SuggestNeeds.TM),
        for (final e in _working.entries)
          rmField(
            'adjust-working',
            e.key,
            '${widget.nameOf(e.key)} · ${l.programStartWorking}',
            e.value,
            SuggestNeeds.WORKING,
          ),
        for (final e in _e1rm.entries)
          field('adjust-e1rm', e.key, '${widget.nameOf(e.key)} · ${l.progStartE1rmField}', e.value),
      ],
    );
  }
}

/// 조정 시트의 TM·작업 무게 줄 아래 1RM 도우미: '1RM으로 계산'을 누르면 1RM 칸이 열리고,
/// 1RM을 입력하면 값 칸이 1RM × 프로그램 비율(원판 단위)로 채워진다. 값이 1RM 근처면 경고한다.
class _AdjustRmHelper extends ConsumerStatefulWidget {
  const _AdjustRmHelper({
    super.key,
    required this.rmKey,
    required this.controller,
    required this.unit,
    required this.item,
    required this.field,
  });
  final String rmKey;
  final TextEditingController controller;
  final WeightUnit unit;
  final SuggestItem? item;
  final Widget field;

  @override
  ConsumerState<_AdjustRmHelper> createState() => _AdjustRmHelperState();
}

class _AdjustRmHelperState extends ConsumerState<_AdjustRmHelper> {
  final _rm = TextEditingController();
  bool _open = false;
  bool _sync = false;

  double get _pct => widget.item?.percentOrDefault ?? 0.9;

  double? _kgOf(TextEditingController c) {
    final v = parseNumber(c.text);
    return v == null || v <= 0 ? null : Units.fromDisplay(v, widget.unit);
  }

  @override
  void initState() {
    super.initState();
    _rm.addListener(_onRm);
  }

  @override
  void dispose() {
    _rm.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    final rm = widget.item?.oneRmKg;
    if (_open && rm != null && _rm.text.isEmpty) {
      // 알려진 1RM으로 채우되 값 칸은 바꾸지 않는다(입력을 고칠 때부터 계산).
      _sync = true;
      _rm.text = Units.format(rm, widget.unit, withUnit: false);
      _sync = false;
    }
  }

  void _onRm() {
    if (_sync) return;
    final rm = _kgOf(_rm);
    if (rm == null) {
      setState(() {});
      return;
    }
    final minStep = ref.read(settingsProvider).minStepKg;
    widget.controller.text = Units.format(
      Units.roundPlate(rm * _pct, widget.unit, minStepKg: minStep),
      widget.unit,
      withUnit: false,
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final pct = (_pct * 100).round();
    // 보조 무게 종목(적을수록 힘들다)은 1RM × 비율이 뜻이 반대라 도우미 없이 값 칸만 둔다.
    if (ref.watch(exerciseWeightMeaningProvider(widget.item?.exerciseId)) == WeightMeaning.ASSISTED) return widget.field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.field,
        ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final rm = widget.item?.oneRmKg;
            final v = _kgOf(widget.controller);
            if (rm == null || v == null || v < rm * 0.97) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                key: ValueKey('adjust-near1rm-${widget.rmKey}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(Icons.warning_amber_rounded, size: 14, color: c.warn),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      l.adjustNearOneRm(Units.format(rm, widget.unit), pct),
                      style: theme.textTheme.bodySmall?.copyWith(color: c.warn),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: ValueKey('adjust-rm-${widget.rmKey}'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _toggle,
            child: Text(l.adjustRmLink),
          ),
        ),
        if (_open)
          LabeledStepField(
            label: '${l.progStartRmField} (${Units.unitName(widget.unit)})',
            helper: _kgOf(_rm) == null
                ? null
                : l.adjustRmResult(
                    Units.format(
                      Units.roundPlate(_kgOf(_rm)! * _pct, widget.unit, minStepKg: ref.read(settingsProvider).minStepKg),
                      widget.unit,
                    ),
                    pct,
                  ),
            child: WeightStepField(
              centered: true,
              fieldKey: ValueKey('adjust-rm-field-${widget.rmKey}'),
              stepKey: (s) => ValueKey('adjust-rm-field-${widget.rmKey}-$s'),
              controller: _rm,
              unit: widget.unit,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ),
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
        LabeledStepField(
          label: l.instanceAccessoryReps,
          child: RepsStepField(
            centered: true,
            fieldKey: const ValueKey('acc-reps'),
            controller: _reps,
            stepKey: (c) => ValueKey('acc-reps-$c'),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
        LabeledStepField(
          label: l.instanceAccessoryWeight(unitText),
          child: WeightStepField(
            centered: true,
            fieldKey: const ValueKey('acc-weight'),
            stepKey: (c) => ValueKey('acc-weight-$c'),
            controller: _weight,
            unit: widget.unit,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
      ],
    );
  }
}

/// 미리 쓰는 '아직 안 골랐어요' 줄(+고르기 버튼). 현재 회차 카드·다음 회차 표시가 같이 쓴다.
Widget planUnchosenRow(BuildContext context, WidgetRef ref, InstanceView view, PlannedWorkout w, PlannedExercise e) {
  final l = AppLocalizations.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      key: Key('plan-unchosen-${w.planSeq}-${e.key}'),
      children: [
        Expanded(
          child: Text(l.slotUnchosenHint(plannedTitle(l, e, null)), style: Theme.of(context).textTheme.bodySmall),
        ),
        if (view.instance.status == InstanceStatus.ACTIVE)
          TextButton(
            key: Key('plan-choose-${w.planSeq}-${e.key}'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => swapLiftFlow(context, ref, view, e.key),
            child: Text(l.slotChoose),
          ),
      ],
    ),
  );
}

/// 현재 회차 카드: 제목·오늘 칩·메타·(진행 막대)·종목별 세트 표·아래 버튼(시작/이어서 운동).
class _CurrentCard extends ConsumerWidget {
  const _CurrentCard({
    required this.view,
    required this.plan,
    required this.session,
    required this.today,
    required this.nameOf,
  });
  final InstanceView view;
  final PlannedWorkout plan;

  /// 이 회차가 운동 중이면 그 세션.
  final Session? session;
  final bool today;
  final String? Function(String? exerciseId) nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final inst = view.instance;
    final defaultRest = ref.watch(settingsProvider.select((s) => s.defaultRestSec));
    final running = session != null;
    final prog = planProgress(plan, session);
    return Container(
      key: Key('plan-current-${plan.planSeq}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: running ? c.accentSoft : c.surface2,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(child: Text(plan.dayName, style: theme.textTheme.titleMedium)),
              if (today) ...[const SizedBox(width: 8), const TodayChip(key: Key('plan-today-chip'))],
            ],
          ),
          Text(
            planMetaText(l, plan, defaultRest),
            key: const Key('plan-current-meta'),
            style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
          ),
          if (running) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                key: const Key('plan-progress-bar'),
                value: prog.total == 0 ? 0 : prog.done / prog.total,
                minHeight: 6,
                backgroundColor: c.surface3,
                color: c.accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l.planProgress(prog.done, prog.total),
              key: const Key('plan-progress-text'),
              style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
            ),
          ],
          PlannedSessionView(
            plan: plan,
            nameOf: nameOf,
            session: session,
            unchosenBuilder: (ctx, e) => planUnchosenRow(ctx, ref, view, plan, e),
          ),
          if (inst.status == InstanceStatus.ACTIVE) ...[
            const SizedBox(height: 12),
            FilledButton(
              key: Key(running ? 'instance-continue' : 'instance-start'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: running
                  ? () => context.push(Routes.session)
                  : () => startProgramFlow(context, ref, instanceId: inst.id, programName: inst.name),
              child: Text(running ? l.planContinue : l.planStart),
            ),
            if (!running && isSkippablePlan(view, plan))
              TextButton.icon(
                key: const Key('instance-skip'),
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => skipPlannedWorkout(context, ref, view, plan),
                icon: const Icon(Icons.skip_next),
                label: Text(l.planSkipThis),
              ),
          ],
        ],
      ),
    );
  }
}

/// 다음 회차 목록(한 줄씩). 폰은 누르면 회차 화면, 넓은 웹은 목록 아래에 펼친다.
class _NextSessions extends ConsumerStatefulWidget {
  const _NextSessions({required this.view, required this.upcoming, required this.wide, required this.session});
  final InstanceView view;
  final List<PlannedWorkout> upcoming;
  final bool wide;
  final Session? session;

  @override
  ConsumerState<_NextSessions> createState() => _NextSessionsState();
}

class _NextSessionsState extends ConsumerState<_NextSessions> {
  int? _selectedSeq;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final view = widget.view;
    final upcoming = widget.upcoming;
    final selected = widget.wide && upcoming.isNotEmpty
        ? (upcoming.where((w) => w.planSeq == _selectedSeq).firstOrNull ?? upcoming.first)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.instanceNextSection, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (view.plan.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(l.instanceNoNext))
        else if (upcoming.isNotEmpty)
          Container(
            decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, w) in upcoming.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.line),
                  PlannedSessionRow(
                    key: Key('plan-next-${w.planSeq}'),
                    plan: w,
                    selected: selected?.planSeq == w.planSeq,
                    onTap: () {
                      if (widget.wide) {
                        setState(() => _selectedSeq = w.planSeq);
                      } else {
                        context.push(Routes.instancePlan(view.instance.id, w.planSeq));
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        if (selected != null) _SelectedPlan(view: view, plan: selected, session: widget.session),
      ],
    );
  }
}

/// 넓은 웹: 고른 다음 회차를 목록 아래에 펼친다(화면 이동 없음).
class _SelectedPlan extends ConsumerWidget {
  const _SelectedPlan({required this.view, required this.plan, required this.session});
  final InstanceView view;
  final PlannedWorkout plan;
  final Session? session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final defaultRest = ref.watch(settingsProvider.select((s) => s.defaultRestSec));
    return Container(
      key: Key('plan-selected-${plan.planSeq}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.accent),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(plan.dayName, style: theme.textTheme.titleMedium),
          Text(planMetaText(l, plan, defaultRest), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
          PlannedSessionView(
            plan: plan,
            nameOf: (id) => id == null ? null : view.exerciseNames[id]?.name(context),
            unchosenBuilder: (ctx, e) => planUnchosenRow(ctx, ref, view, plan, e),
          ),
          if (isSkippablePlan(view, plan))
            TextButton.icon(
              key: const Key('plan-skip'),
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => skipPlannedWorkout(context, ref, view, plan),
              icon: const Icon(Icons.skip_next),
              label: Text(l.planSkipThis),
            ),
        ],
      ),
    );
  }
}

/// '같은 프로그램이 N개 더 진행 중이에요' 줄. 누르면 첫 다른 진행의 상세로 간다.
class _SameProgramBanner extends StatelessWidget {
  const _SameProgramBanner({required this.count, required this.otherId});
  final int count;
  final String otherId;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: c.surface2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md), side: BorderSide(color: c.line)),
        child: InkWell(
          key: const Key('instance-same-program-banner'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => context.push(Routes.instanceDetail(otherId)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(l.sameProgramBanner(count))),
                const Icon(Icons.chevron_right, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
