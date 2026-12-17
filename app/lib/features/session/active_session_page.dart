// ignore_for_file: curly_braces_in_flow_control_structures
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../history/session_edit_page.dart' show DateTimePicker, pickDateTimeDefault;
import '../web/picker_route.dart' show pickerRecommendExtra;
import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import 'ref_a_logic.dart' show doneVolumeKg;
import '../../core/ui/confirm.dart';
import '../../core/ui/exercise_unit_toggle.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../core/ui/weight_meaning.dart';
import '../../core/ui/weight_step_sheet.dart';
import '../../core/widgets/reorder.dart';
import '../../core/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../rest_timer/session_wakelock.dart';
import 'current_set.dart';
import 'fatigue_banner.dart';
import 'machine_chips.dart';
import 'machine_logic.dart' show hasMachine;
import 'plan_logic.dart';
import 'previous_match.dart';
import 'ref_a_header.dart';
import 'session_controller.dart';
import 'session_dock.dart';
import 'session_end_bar.dart';
import 'session_format.dart';
import 'one_exercise_view.dart';
import 'session_settings_sheet.dart';
import 'session_view_mode.dart';
import 'set_row.dart';
import 'set_table.dart';
import 'step_note.dart';
import 'superset.dart';
import 'swap_exercise_flow.dart';

class ActiveSessionPage extends ConsumerStatefulWidget {
  const ActiveSessionPage({super.key, this.pickDateTime = pickDateTimeDefault});

  /// 운동 설정 시트의 시작 시각 선택기. 테스트에서 바꿔 끼운다.
  final DateTimePicker pickDateTime;

  @override
  ConsumerState<ActiveSessionPage> createState() => _ActiveSessionPageState();
}

class _ActiveSessionPageState extends ConsumerState<ActiveSessionPage> {
  bool _leaving = false;
  /// 사용자가 직접 펼치거나 접은 종목(없으면 현재 세트가 있는 종목과 세트가 없는 종목만 펼침).
  final _open = <String, bool>{};
  String? _lastNowId;
  String? _stickyId; // 마지막으로 현재였던 종목: 세트를 모두 끝내도 접히지 않는다
  bool _firstBuild = true;
  bool _bonusDismissed = false;
  final _anchors = <String, GlobalKey>{};

  final _scroll = ScrollController();
  String? _lastCurrentSetId;
  Timer? _focusTimer;
  String? _lastFocusSeId;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // 다른 앱에 갔다가(또는 휴식 알림을 눌러) 돌아오면 지금 할 세트가 다 보이게 맞춘다.
    _lifecycle = AppLifecycleListener(onResume: _focusCurrentSet);
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 지금 할 세트의 행이 화면에 다 들어오게 스크롤한다(이미 다 보이면 움직이지 않는다).
  void _focusCurrentSet() {
    if (!mounted) return;
    final session = ref.read(activeSessionProvider).value;
    final cur = session == null ? null : currentSetOf(session);
    if (session == null || cur == null) return;
    final seId = cur.se.id;
    final setId = cur.set.id;

    Element? findRow() {
      final root = _anchors[seId]?.currentContext;
      if (root == null || !root.mounted) return null;
      Element? found;
      void visit(Element e) {
        if (found != null) return;
        if (e.widget is SetRow && e.widget.key == ValueKey(setId)) {
          found = e;
          return;
        }
        e.visitChildren(visit);
      }

      (root as Element).visitChildren(visit);
      return found;
    }

    Future<void> go([int tries = 0]) async {
      if (!mounted) return;
      final row = findRow();
      if (row == null) {
        // 느린 기기에서 펼친 종목의 세트 줄이 아직 안 그려졌을 수 있다: 잠깐 뒤 다시 찾는다.
        if (tries < 4) {
          _focusTimer?.cancel();
          _focusTimer = Timer(const Duration(milliseconds: 150), () => go(tries + 1));
        }
        return;
      }
      await Scrollable.ensureVisible(
        row,
        duration: const Duration(milliseconds: 150),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      if (!mounted || !row.mounted) return;
      await Scrollable.ensureVisible(
        row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }

    final moved = seId != _lastFocusSeId || _anchors[seId]?.currentContext == null;
    _lastFocusSeId = seId;
    if (_anchors[seId]?.currentContext == null) {
      // 멀리 있어 아직 그려지지 않은 종목: 먼저 종목 카드로 간 뒤 세트를 맞춘다.
      _scrollTo(seId, [for (final e in session.exercises) e.id]);
    }
    _focusTimer?.cancel();
    if (!moved) {
      go();
      return;
    }
    // 종목이 바뀌었으면 종목 카드로 가는 스크롤(250ms)이 끝난 뒤에 맞춘다.
    _focusTimer = Timer(const Duration(milliseconds: 280), go);
  }

  void _scrollTo(String seId, List<String> order) {
    void go() {
      final ctx = _anchors[seId]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
        alignment: 0.05,
      );
    }

    if (_anchors[seId]?.currentContext != null) return go();
    // 아직 그려지지 않은(멀리 있는) 카드: 대략 위치로 먼저 이동한 뒤 정확히 맞춘다.
    if (!_scroll.hasClients || order.length < 2) return;
    final i = order.indexOf(seId);
    if (i < 0) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent * i / (order.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) => go());
  }

  /// 사용자가 직접 펼친 세트(현재 세트가 바뀌면 무효가 되어 다시 현재 세트를 따라간다).
  String? _pinId;
  String? _pinForCurrentId;

  Future<void> _addExercise(Session session) async {
    final id = await context.push<String>(Routes.pickExercise, extra: pickerRecommendExtra);
    if (id == null || !mounted) return;
    await ref
        .read(sessionControllerProvider)
        .addExercise(
          session.id,
          id,
          accessory: session.isProgram,
          firstSet: !session.isProgram,
        );
  }

  /// 추천 카드에서 고른 종목: 빈 세트 하나와 함께 추가한다(그러면 하단이 다시 세트 완료 버튼이 된다).
  Future<void> _addSuggested(Session session, String exerciseId) => ref
      .read(sessionControllerProvider)
      .addExercise(session.id, exerciseId, accessory: session.isProgram, firstSet: true);

  Future<void> _end(Session session) async {
    final l = AppLocalizations.of(context);
    final unfinished = [
      for (final e in session.exercises)
        for (final w in e.sets)
          if (isJudged(session, e, w) && !w.isCompleted) w,
    ].length;
    final ok = await confirmAction(
      context,
      title: l.sessionEndConfirmTitle,
      body: unfinished == 0
          ? l.sessionEndConfirmBody
          : '${l.sessionEndConfirmBody}\n${l.sessionEndUnfinishedWarning(unfinished)}',
      action: l.sessionEnd,
      confirmKey: const Key('end-confirm'),
    );
    if (!ok || !mounted) return;
    _leaving = true;
    final ctrl = ref.read(sessionControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    await ctrl.end(session.id);
    if (mounted) context.go(Routes.sessionSummary(session.id));
    if (session.isProgram) {
      // 순서 기억: 화면 이동을 막지 않고 뒤에서 저장한다. 실패하면 조용히 넘어간다.
      final saved = await ctrl.saveDayOrderOnFinish(session);
      if (saved != null) {
        showUndoSnack(
          messenger,
          l,
          message: l.sessionDayOrderSaved,
          onUndo: () => ctrl.undoDayOrder(saved),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(activeSessionProvider);
    final session = async.value;
    final exercises =
        ref.watch(exerciseMapProvider).value ?? const <String, Exercise>{};

    if (async.hasValue && session == null) {
      if (!_leaving) {
        _leaving = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go(Routes.home);
        });
      }
      return const Scaffold(body: SizedBox.shrink());
    }
    if (session == null && async.hasError) {
      return Scaffold(
        appBar: AppBar(title: Text(l.sessionTitle)),
        body: Center(
          key: const Key('session-error'),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.sessionErrLoadFailed, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('session-retry'),
                  onPressed: () => ref.invalidate(activeSessionProvider),
                  child: Text(l.sessionErrRetry),
                ),
                TextButton(
                  key: const Key('session-error-home'),
                  onPressed: () => context.go(Routes.home),
                  child: Text(l.sessionErrHome),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (session == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final largeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final currentId = currentSetOf(session)?.set.id;
    final pinned =
        _pinId != null &&
            _pinForCurrentId == currentId &&
            session.exercises.any((e) => e.sets.any((w) => w.id == _pinId))
        ? _pinId
        : null;
    final expandedId = pinned ?? currentId;
    final nowSeId = currentSetOf(session)?.se.id;
    bool isOpen(SessionExercise e) =>
        _open[e.id] ??
        (e.id == nowSeId ||
            e.sets.isEmpty ||
            (nowSeId == null && e.id == _stickyId));
    // 현재 세트가 다른 종목으로 넘어가면 그 종목이 펼쳐지므로 그쪽으로 스크롤한다(처음 열 때도 같다).
    if (nowSeId != _lastNowId) {
      final first = _firstBuild;
      _lastNowId = nowSeId;
      if (nowSeId != null) _stickyId = nowSeId;
      if (nowSeId != null &&
          !(first && session.exercises.first.id == nowSeId)) {
        final order = [for (final e in session.exercises) e.id];
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollTo(nowSeId, order);
        });
      }
    }
    _firstBuild = false;
    // 지금 할 세트가 바뀌면(세트 완료·처음 열기) 그 세트가 다 보이게 맞춘다.
    if (currentId != _lastCurrentSetId) {
      _lastCurrentSetId = currentId;
      if (currentId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusCurrentSet());
      }
    }
    // 모든 세트를 끝냈으면 하단이 "세션 종료"로 바뀐다.
    final allDone = currentId == null && session.exercises.any((e) => e.sets.isNotEmpty);
    if (!allDone && _bonusDismissed) _bonusDismissed = false;
    return SessionWakelock(
      child: Scaffold(
        appBar: AppBar(
          // 큰 글씨에서는 제목 자리에 경과 시간만 두고, 종료 버튼은 줄여서 앱바 폭을 넘지 않게 한다.
          // 큰 글씨에서는 앱바에 자리가 없어 장소 칩을 목록 맨 위로 옮긴다.
          title: largeText
              ? _Elapsed(startedAt: session.startedAt)
              : Row(
                  children: [
                    Flexible(child: Text(l.sessionTitle)),
                    const SizedBox(width: 8),
                    Flexible(child: SessionLocationChip(session: session)),
                  ],
                ),
          actions: [
            if (!largeText) ...[
              Center(child: _Elapsed(startedAt: session.startedAt)),
              const SizedBox(width: 8),
            ],
            TextButton(
              key: const Key('end-session'),
              onPressed: () => _end(session),
              child: largeText
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(l.sessionEnd),
                      ),
                    )
                  : Text(l.sessionEnd),
            ),
            IconButton(
              key: const Key('session-more'),
              tooltip: l.commonMore,
              icon: const Icon(Icons.more_vert),
              onPressed: () => showSessionSettingsSheet(
                context,
                pickDateTime: widget.pickDateTime,
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(28),
            child: SessionSummaryLine(session: session),
          ),
        ),
        bottomNavigationBar: allDone
            ? SessionEndBar(
                session: session,
                exercises: exercises,
                onEnd: () => _end(session),
                onAddExercise: () => _addExercise(session),
                onPick: (id) => _addSuggested(session, id),
                bonusDismissed: _bonusDismissed,
                onDismissBonus: () => setState(() => _bonusDismissed = true),
              )
            : SessionDock(
                session: session,
                exercises: exercises,
              ),
        body: ref.watch(sessionViewModeProvider) == SessionViewMode.single
            ? OneExerciseView(
                session: session,
                exercises: exercises,
                onAdd: () => _addExercise(session),
                cardBuilder: (context, se, i) => _ExerciseCard(
                  key: ValueKey(se.id),
                  session: session,
                  se: se,
                  index: i,
                  exercise: exercises[se.exerciseId],
                  expandedSetId: expandedId,
                  currentSetId: currentId,
                  reorderable: false,
                  onSelect: (id) => setState(() {
                    _pinId = id;
                    _pinForCurrentId = currentId;
                  }),
                ),
              )
            : ReorderableListView.builder(
          scrollController: _scroll,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => reorderHaptic(),
          proxyDecorator: reorderProxy(
            compact: (i) => _CollapsedExerciseProxy(
              se: session.exercises[i],
              exercise: exercises[session.exercises[i].exerciseId],
            ),
          ),
          header: Column(
            children: [
              if (largeText)
                Align(alignment: Alignment.centerLeft, child: SessionLocationChip(session: session)),
              if (session.isProgram) DeloadBanner(session: session),
              if (session.isProgram) _PlanHeader(session: session),
              NoteField(
                key: ValueKey('session-note-${session.id}'),
                fieldKey: const Key('session-note'),
                label: l.sessionNoteHint,
                value: session.note,
                onSave: (v) => ref
                    .read(sessionControllerProvider)
                    .setSessionNote(session.id, v),
              ),
              if (session.exercises.isNotEmpty)
                _TodayHeader(
                  session: session,
                  onExpandAll: () => setState(() {
                    for (final e in session.exercises) _open[e.id] = true;
                  }),
                  onCollapseAll: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() {
                      for (final e in session.exercises) _open[e.id] = false;
                    });
                  },
                ),
              const SizedBox(height: 8),
              if (session.exercises.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(l.sessionEmptyExercises)),
                ),
            ],
          ),
          footer: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              key: const Key('add-exercise'),
              icon: const Icon(Icons.add),
              label: Text(l.sessionAddExercise),
              onPressed: () => _addExercise(session),
            ),
          ),
          itemCount: session.exercises.length,
          onReorderItem: (o, n) {
            final ids = [for (final e in session.exercises) e.id];
            ids.insert(n, ids.removeAt(o));
            ref
                .read(sessionControllerProvider)
                .reorderExercises(session.id, ids);
          },
          itemBuilder: (context, i) {
            final se = session.exercises[i];
            return _ExerciseCard(
              key: ValueKey(se.id),
              session: session,
              se: se,
              index: i,
              exercise: exercises[se.exerciseId],
              anchorKey: _anchors.putIfAbsent(se.id, GlobalKey.new),
              accordion: true,
              open: isOpen(se),
              onToggle: () {
                final now = isOpen(se);
                if (now) FocusManager.instance.primaryFocus?.unfocus(); // 입력 중인 값은 포커스를 잃을 때 저장된다
                setState(() => _open[se.id] = !now);
              },
              expandedSetId: expandedId,
              currentSetId: currentId,
              onSelect: (id) => setState(() {
                _pinId = id;
                _pinForCurrentId = currentId;
              }),
            );
          },
        ),
      ),
    );
  }
}

/// 앱바 아래 얇은 줄: 지금까지 총 볼륨 · 완료 세트/전체 세트. 칼로리는 없다.
/// 볼륨은 종목 단위가 모두 같으면 그 단위, 섞여 있으면 kg로 보인다.
class SessionSummaryLine extends ConsumerWidget {
  const SessionSummaryLine({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final units = {
      for (final e in session.exercises) ref.watch(exerciseUnitProvider(e.exerciseId)),
    };
    final unit = units.length == 1 ? units.first : WeightUnit.KG;
    final all = [for (final e in session.exercises) ...e.sets];
    final volume = doneVolumeKg(all);
    final done = all.where((w) => w.isCompleted).length;
    return Container(
      key: const Key('session-summary-line'),
      height: 28,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        '${l.sessionVolume(formatVolume(volume, unit))} · ${l.sessionLineSets(done, all.length)}',
        key: const Key('session-summary-text'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.fg2),
      ),
    );
  }
}

/// 프로그램 이름·회차(dayName, 주차).
class _PlanHeader extends ConsumerWidget {
  const _PlanHeader({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final label = ref.watch(planLabelsProvider)[session.id];
    final inst = ref
        .watch(planItemsProvider)
        .value
        ?.where((p) => p.instance.id == session.programInstanceId)
        .firstOrNull
        ?.instance;
    final name = (label?.programName.isNotEmpty ?? false)
        ? label!.programName
        : inst?.name;
    final day = label?.dayName ?? session.planDayKey ?? '';
    final week = label?.week ?? inst?.state.week ?? 1;
    final text = name == null
        ? l.sessionPlanHeaderNoName(day, week)
        : l.sessionPlanHeader(name, day, week);
    return Card(
      key: const Key('plan-header'),
      color: Theme.of(context).colorScheme.primaryContainer,
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.event_note_outlined),
        title: Text(text),
      ),
    );
  }
}

class _Elapsed extends ConsumerStatefulWidget {
  const _Elapsed({required this.startedAt});
  final DateTime startedAt;
  @override
  ConsumerState<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends ConsumerState<_Elapsed> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.read(clockProvider)().difference(widget.startedAt);
    return Text(
      key: const Key('elapsed'),
      formatElapsed(d.isNegative ? Duration.zero : d),
    );
  }
}

/// 포커스를 잃거나 제출하면 저장하는 메모 입력.
class NoteField extends StatefulWidget {
  const NoteField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.onSave,
  });
  final Key fieldKey;
  final String label;
  final String? value;
  final void Function(String?) onSave;

  @override
  State<NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<NoteField> {
  late final _c = TextEditingController(text: widget.value ?? '');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  void _save() {
    final t = _c.text.trim();
    if (t != (widget.value ?? '')) widget.onSave(t.isEmpty ? null : t);
  }

  @override
  void dispose() {
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _c,
    focusNode: _focus,
    onSubmitted: (_) => _save(),
    onTapOutside: (_) => _focus.unfocus(),
    decoration: InputDecoration(
      isDense: true,
      labelText: widget.label,
      border: const OutlineInputBorder(),
    ),
  );
}

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({
    super.key,
    required this.session,
    required this.se,
    required this.index,
    required this.exercise,
    required this.expandedSetId,
    required this.currentSetId,
    required this.onSelect,
    this.anchorKey,
    this.reorderable = true,
    this.accordion = false,
    this.open = true,
    this.onToggle,
  });
  /// true: 오늘 종목 행(번호·상태·다음 세트·진행·손잡이)이 머리가 되고, 눌러 카드 내용을 펼치고 접는다.
  final bool accordion;
  final bool open;
  final VoidCallback? onToggle;
  final GlobalKey? anchorKey;
  final bool reorderable; // false: 순서 끄는 손잡이 없음(한 종목씩 보기)
  final String? expandedSetId;
  final String? currentSetId;
  final void Function(String setId) onSelect;
  final Session session;
  final int index;
  final SessionExercise se;
  final Exercise? exercise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final ctrl = ref.read(sessionControllerProvider);
    final type = exercise?.type ?? ExerciseType.BARBELL;
    final name = exercise == null
        ? '…'
        : exerciseDisplayName(context, exercise!);
    final unit = ref.watch(exerciseUnitProvider(se.exerciseId));
    final group = groupOf(session, se);
    final bandColor = group == null
        ? null
        : _groupColor(context, groupColorIndex(session, se));
    final letter = group == null ? null : groupLetter(session, group);
    final row = accordion
        ? _ExerciseRow(
            se: se,
            index: index,
            name: name,
            type: type,
            unit: unit,
            now: se.sets.any((w) => w.id == currentSetId),
            open: open,
            letter: letter,
            bandColor: bandColor,
            onTap: onToggle,
          )
        : null;
    final dragRow = row == null || !reorderable
        ? row
        : ReorderableDelayedDragStartListener(index: index, child: row);
    // 접힌 종목은 세트 표·이전 기록 조회를 만들지 않는다.
    if (row != null && !open) {
      return KeyedSubtree(
        key: anchorKey,
        child: Card(
          key: Key('exercise-${se.id}'),
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: DecoratedBox(
            key: group == null ? null : Key('superset-band-${se.id}'),
            decoration: BoxDecoration(
              border: bandColor == null
                  ? null
                  : Border(left: BorderSide(color: bandColor, width: 6)),
            ),
            child: dragRow,
          ),
        ),
      );
    }
    final last = ref
        .watch(
          lastSetsProvider((
            exerciseId: se.exerciseId,
            sessionId: session.id,
            machineId: se.machineId,
            locationId: session.locationId,
          )),
        )
        .whenOrNull(data: (v) => v); // 오류는 "이전 기록 없음"으로 본다(로그는 provider에서).
    final pastDay = session.isProgram && session.planDayKey != null
        ? ref
              .watch(
                lastDaySessionProvider((
                  instanceId: session.programInstanceId!,
                  dayKey: session.planDayKey!,
                  sessionId: session.id,
                )),
              )
              .whenOrNull(data: (v) => v)
        : null;
    final pastSe = pastDay?.exercises
        .where(
          (e) => se.liftKey != null
              ? e.liftKey == se.liftKey
              : e.exerciseId == se.exerciseId,
        )
        .firstOrNull;
    final progress = exerciseProgress(se);
    final ladder = se.liftKey == null
        ? null
        : ref.watch(sessionLaddersProvider(session.id)).value?[se.liftKey];
    final totalReps = totalRepsProgress(se);
    final pastText = pastSe == null
        ? ''
        : formatPastSets(pastSe.sets, type, unit);

    final stepNote = stepNoteFor(se, ref.watch(planStepNotesProvider)[session.id]);

    final menuItems = _menuItems(l);

    return KeyedSubtree(
      key: anchorKey,
      child: Card(
        key: Key('exercise-${se.id}'),
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: DecoratedBox(
          key: group == null ? null : Key('superset-band-${se.id}'),
          decoration: BoxDecoration(
            border: bandColor == null
                ? null
                : Border(left: BorderSide(color: bandColor, width: 6)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (dragRow != null) ...[dragRow, const Divider(height: 8)],
                _maybeDrag(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      ladder == null
                                          ? name
                                          : l.ladderName(
                                              name,
                                              l.ladderStage(
                                                ladder.index + 1,
                                                ladder.count,
                                              ),
                                            ),
                                      key: Key('exercise-title-${se.id}'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                  ),
                                  if (letter != null) ...[
                                    const SizedBox(width: 8),
                                    Semantics(
                                      label: l.sessionSupersetLabel(letter),
                                      child: Container(
                                        key: Key('superset-${se.id}'),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: bandColor,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          letter,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .surface,
                                                fontWeight: FontWeight.bold,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (se.accessory) ...[
                                    const SizedBox(width: 8),
                                    Chip(
                                      key: Key('accessory-${se.id}'),
                                      label: Text(l.sessionAccessoryBadge),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ],
                              ),
                              MachineChipRow(session: session, se: se, type: type, unit: unit),
                              ExerciseCompareLine(
                                seId: se.id,
                                sets: se.sets,
                                lastSets: last?.sets,
                                unit: unit,
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  Text(
                                    typeLabel(l, type),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                  ExerciseUnitToggle(
                                    key: Key('unit-toggle-${se.id}'),
                                    exerciseId: se.exerciseId,
                                  ),
                                  if (progress.total > 0)
                                    Text(
                                      l.sessionTableProgress(
                                        progress.done,
                                        progress.total,
                                      ),
                                      key: Key('progress-${se.id}'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color:
                                                progress.done == progress.total
                                                ? Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                : null,
                                          ),
                                    ),
                                ],
                              ),
                              if (stepNote != null)
                                Text(
                                  stepNoteLine(l, stepNote, unit, machineChosen: hasMachine(se)),
                                  key: Key('step-note-${se.id}'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              if (pastText.isNotEmpty)
                                Text(
                                  l.sessionLastDay(pastText),
                                  key: Key('past-day-${se.id}'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (se.sets.length > 1)
                          IconButton(
                            key: Key('reorder-sets-${se.id}'),
                            tooltip: l.sessionReorderSets,
                            icon: const Icon(Icons.swap_vert),
                            onPressed: () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) =>
                                  _SetOrderSheet(seId: se.id, type: type),
                            ),
                          ),
                        RowMenu<_ExAction>(
                          key: Key('exercise-menu-${se.id}'),
                          items: menuItems,
                          onSelected: (a) => switch (a) {
                            _ExAction.bind => ctrl.bindSupersetWithNext(
                              session,
                              se,
                            ),
                            _ExAction.unbind => ctrl.unbindSuperset(
                              session,
                              se,
                            ),
                            _ExAction.swap => swapSessionExercise(
                              context,
                              ref,
                              session: session,
                              se: se,
                            ),
                            _ExAction.weightStep => showWeightStepSheet(
                              context,
                              exerciseId: se.exerciseId,
                              exerciseName: name,
                            ),
                            _ExAction.weightMeaning => showWeightMeaningSheet(
                              context,
                              exerciseId: se.exerciseId,
                              exerciseName: name,
                            ),
                          },
                        ),
                        if (reorderable && !accordion)
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(
                              Icons.drag_handle,
                              key: Key('drag-exercise-${se.id}'),
                            ),
                          ),
                        ),
                        IconButton(
                          key: Key('remove-exercise-${se.id}'),
                          tooltip: l.sessionRemoveExercise,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: l.sessionRemoveExercise,
                              body: l.sessionRemoveExerciseConfirm(name),
                              action: l.commonDelete,
                              destructive: true,
                              confirmKey: const Key('remove-exercise-confirm'),
                            );
                            if (ok) await ctrl.removeExercise(se.id);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: NoteField(
                    key: ValueKey('note-${se.id}'),
                    fieldKey: Key('exercise-note-${se.id}'),
                    label: l.sessionExerciseNoteHint,
                    value: se.note,
                    onSave: (v) => ctrl.setExerciseNote(se.id, v),
                  ),
                ),
                if (se.sets.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                    child: Text(
                      l.sessionTableEmptyHint,
                      key: Key('empty-sets-${se.id}'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                else ...[
                  if (totalReps != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      child: Text(
                        totalReps.remaining > 0
                            ? l.sessionTotalRemaining(
                                totalReps.remaining,
                                totalReps.targetText,
                              )
                            : l.sessionTotalReached(
                                totalReps.sum,
                                totalReps.targetText,
                              ),
                        key: Key('total-remaining-${se.id}'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  SetTableHeader(type: type, exerciseId: se.exerciseId),
                ],
                ReorderableListView.builder(
                  key: Key('sets-${se.id}'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderStart: (_) => reorderHaptic(),
                  itemCount: se.sets.length,
                  onReorderItem: (o, n) {
                    final ids = [for (final w in se.sets) w.id];
                    ids.insert(n, ids.removeAt(o));
                    ctrl.reorderSets(se.id, ids);
                  },
                  itemBuilder: (context, i) => SetRow(
                    key: ValueKey(se.sets[i].id),
                    session: session,
                    sessionExercise: se,
                    exerciseName: name,
                    type: type,
                    set: se.sets[i],
                    index: i,
                    label: setShortLabel(l, se, se.sets[i]),
                    expanded: se.sets[i].id == expandedSetId,
                    isCurrent: se.sets[i].id == currentSetId,
                    onSelect: () => onSelect(se.sets[i].id),
                    previous: last == null || last.sets.isEmpty
                        ? null
                        : matchPreviousSet(se.sets, i, last.sets),
                    previousOtherLocation: lastFromOtherLocation(last, session.locationId),
                  ),
                ),
                if (se.sets.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                    child: Text(
                      l.sessionReorderHint,
                      key: Key('reorder-hint-${se.id}'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: se.sets.isEmpty
                      ? FilledButton.tonalIcon(
                          key: Key('add-set-${se.id}'),
                          icon: const Icon(Icons.add),
                          label: Text(l.sessionAddSet),
                          onPressed: () => ctrl.addSet(session, se),
                        )
                      : TextButton.icon(
                          key: Key('add-set-${se.id}'),
                          icon: const Icon(Icons.add),
                          label: Text(l.sessionAddSet),
                          onPressed: () => ctrl.addSet(session, se),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _maybeDrag({required Widget child}) =>
      reorderable ? ReorderableDelayedDragStartListener(index: index, child: child) : child;

  List<RowMenuItem<_ExAction>> _menuItems(AppLocalizations l) {
    final i = session.exercises.indexWhere((e) => e.id == se.id);
    final next = i >= 0 && i + 1 < session.exercises.length
        ? session.exercises[i + 1]
        : null;
    final grouped = groupOf(session, se) != null;
    final alreadyWithNext =
        next != null &&
        se.supersetGroup != null &&
        se.supersetGroup == next.supersetGroup;
    return [
      if (next != null && !alreadyWithNext)
        RowMenuItem(
          value: _ExAction.bind,
          label: l.sessionSupersetBind,
          key: Key('superset-bind-${se.id}'),
        ),
      if (grouped)
        RowMenuItem(
          value: _ExAction.unbind,
          label: l.sessionSupersetUnbind,
          key: Key('superset-unbind-${se.id}'),
        ),
      RowMenuItem(
        value: _ExAction.swap,
        label: l.sessionSwapExercise,
        key: Key('swap-exercise-${se.id}'),
      ),
      RowMenuItem(
        value: _ExAction.weightStep,
        label: l.weightStepTitle,
        key: Key('weight-step-${se.id}'),
      ),
      RowMenuItem(
        value: _ExAction.weightMeaning,
        label: l.weightMeaningTitle,
        key: Key('weight-meaning-${se.id}'),
      ),
    ];
  }
}

enum _ExAction { bind, unbind, swap, weightStep, weightMeaning }

/// 슈퍼세트 묶음 색(묶음 번호별).
Color _groupColor(BuildContext context, int i) {
  final s = Theme.of(context).colorScheme;
  final list = [s.primary, s.tertiary, s.secondary, s.error];
  return list[(i < 0 ? 0 : i) % list.length];
}

/// "오늘 종목" 머리글: 완료/전체 종목 수와 모두 펼치기·접기.
class _TodayHeader extends StatelessWidget {
  const _TodayHeader({
    required this.session,
    required this.onExpandAll,
    required this.onCollapseAll,
  });
  final Session session;
  final VoidCallback onExpandAll;
  final VoidCallback onCollapseAll;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final doneCount = session.exercises.where((se) {
      final p = exerciseProgress(se);
      return p.total > 0 && p.done == p.total;
    }).length;
    return Padding(
      key: const Key('playlist'),
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
      child: Row(
        key: const Key('playlist-header'),
        children: [
          Expanded(
            child: Text(
              l.sessionCurPlaylistTitle(doneCount, session.exercises.length),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          IconButton(
            key: const Key('playlist-expand-all'),
            tooltip: l.revDExpandAll,
            icon: const Icon(Icons.unfold_more),
            onPressed: onExpandAll,
          ),
          IconButton(
            key: const Key('playlist-collapse-all'),
            tooltip: l.revDCollapseAll,
            icon: const Icon(Icons.unfold_less),
            onPressed: onCollapseAll,
          ),
        ],
      ),
    );
  }
}

/// 오늘 종목 한 줄: 번호, 상태, 이름, 다음 세트, 진행, 펼침 표시, 순서 손잡이. 누르면 펼치고 접는다.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({
    required this.se,
    required this.index,
    required this.name,
    required this.type,
    required this.unit,
    required this.now,
    required this.open,
    required this.letter,
    required this.bandColor,
    required this.onTap,
  });
  final SessionExercise se;
  final int index;
  final String name;
  final ExerciseType type;
  final WeightUnit unit;
  final bool now;
  final bool open;
  final String? letter;
  final Color? bandColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final p = exerciseProgress(se);
    final done = p.total > 0 && p.done == p.total;
    final nextSet =
        se.sets.where((w) => !w.isCompleted && !w.isWarmup).firstOrNull ??
        se.sets.where((w) => !w.isCompleted).firstOrNull;
    final fg = now ? scheme.onPrimaryContainer : null;
    return Material(
      key: ValueKey('playlist-item-${se.id}'),
      color: now ? scheme.primaryContainer : Colors.transparent,
      child: InkWell(
        key: Key('playlist-row-${se.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(color: fg),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                done
                    ? Icons.check_circle
                    : (now
                          ? Icons.play_arrow_rounded
                          : Icons.radio_button_unchecked),
                key: Key(
                  'playlist-status-${se.id}-${done ? 'done' : (now ? 'now' : 'todo')}',
                ),
                size: 20,
                color: done || now ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: fg,
                                fontWeight: now ? FontWeight.bold : null,
                              ),
                            ),
                          ),
                          if (letter != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              key: Key('playlist-superset-${se.id}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: bandColor,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                letter!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.surface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (nextSet != null && !done)
                        Text(
                          formatSetBrief(nextSet, type, unit),
                          key: Key('playlist-next-${se.id}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: fg ?? scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Text(
                '${p.done}/${p.total}',
                key: Key('playlist-progress-${se.id}'),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                key: Key('playlist-chevron-${se.id}'),
                color: fg,
              ),
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: l.sessionReorderHandle,
                  child: SizedBox(
                    key: Key('playlist-drag-${se.id}'),
                    width: 40,
                    height: 40,
                    child: Icon(Icons.drag_handle, color: fg),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 운동 카드를 끄는 동안 보이는 접힌 카드(이름 + 완료/전체 세트). 세트 목록은 숨긴다.
class _CollapsedExerciseProxy extends StatelessWidget {
  const _CollapsedExerciseProxy({required this.se, required this.exercise});
  final SessionExercise se;
  final Exercise? exercise;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = exerciseProgress(se);
    final name = exercise == null
        ? '…'
        : exerciseDisplayName(context, exercise!);
    return Card(
      key: Key('reorder-proxy-${se.id}'),
      margin: EdgeInsets.zero,
      child: ListTile(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: p.total > 0
            ? Text(l.sessionTableProgress(p.done, p.total))
            : null,
      ),
    );
  }
}

/// "세트 순서 바꾸기" 시트: 그 종목의 세트만 따로 끌어 옮긴다. 세트가 많아 카드가 화면보다 길 때
/// (카드 안 목록은 바깥 목록이 따라 스크롤되지 않는다) 쓴다. 끌 때마다 바로 저장한다.
class _SetOrderSheet extends ConsumerWidget {
  const _SetOrderSheet({required this.seId, required this.type});
  final String seId;
  final ExerciseType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final session = ref.watch(activeSessionProvider).value;
    final se = session?.exercises.where((e) => e.id == seId).firstOrNull;
    final unit = ref.watch(exerciseUnitProvider(se?.exerciseId));
    if (se == null) return const SizedBox.shrink();
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              l.sessionReorderSets,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          Flexible(
            child: ReorderableListView.builder(
              key: Key('set-order-list-$seId'),
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              onReorderStart: (_) => reorderHaptic(),
              proxyDecorator: reorderProxy(),
              itemCount: se.sets.length,
              onReorderItem: (o, n) {
                final ids = [for (final w in se.sets) w.id];
                ids.insert(n, ids.removeAt(o));
                ref.read(sessionControllerProvider).reorderSets(se.id, ids);
              },
              itemBuilder: (context, i) {
                final w = se.sets[i];
                return ListTile(
                  key: ValueKey('set-order-${w.id}'),
                  leading: SizedBox(
                    width: kSetColWidth,
                    child: Text(
                      setShortLabel(l, se, w),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  title: Text(formatSetBrief(w, type, unit)),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        Icons.drag_handle,
                        key: Key('set-order-drag-${w.id}'),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
