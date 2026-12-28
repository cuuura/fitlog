// B1·P2 소유. PRG-13·14: 맞추기 화면. 첫 운동·겹침·시작 무게·일정을 한 장에서 정하고 인스턴스를 만든다.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/dto.dart' show WeightUnit;
import '../../core/api/program_dto.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/undo.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../session/session_controller.dart' show deviceTimezoneProvider;
import 'duplicate_start_dialog.dart';
import 'instance_detail_page.dart' show AccessorySheet;
import 'location_check_card.dart';
import 'program_common.dart';
import 'program_phase.dart';
import '../trainer/trainer_providers.dart' show memberProgramRepositoryProvider;
import 'programs_providers.dart';
import 'slot_ui.dart';
import 'start_cards.dart';
import 'start_period_card.dart';
import '../web/web_form_frame.dart';
import '../web/web_mode.dart';

class ProgramStartPage extends ConsumerWidget {
  const ProgramStartPage({super.key, required this.programId, this.memberId});
  final String programId;

  /// v2.0: 트레이너가 이 회원에게 배정·시작할 때. 읽기는 원본 프로그램, 시작은 회원 경로(배정 후 시작).
  final String? memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final provider = memberId == null ? startViewProvider(programId) : memberStartViewProvider((memberId: memberId!, programId: programId));
    final async = ref.watch(provider);
    final wide = useWideWeb(context, ref);
    void retry() => ref.invalidate(provider);
    return Scaffold(
      // PC 웹 넓은 화면은 폼 틀(WebFormFrame)이 제목 줄을 그린다.
      appBar: wide && async.hasValue ? null : AppBar(title: Text(l.programStartTitle)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => e is ApiException && e.isNetwork
            ? StartOffline(onRetry: retry)
            : ErrorRetry(error: e, onRetry: retry),
        data: (v) => _StartForm(view: v, memberId: memberId),
      ),
    );
  }
}

class _StartForm extends ConsumerStatefulWidget {
  const _StartForm({required this.view, this.memberId});
  final StartView view;
  final String? memberId;

  @override
  ConsumerState<_StartForm> createState() => _StartFormState();
}

class _StartFormState extends ConsumerState<_StartForm> {
  // 값은 전부 칸별 컨트롤러·notifier에 둔다. 입력 중 이 State의 setState는 부르지 않는다.
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, FocusNode> _focus = {};
  final Map<String, GlobalKey> _rowKeys = {};
  late final ValueNotifier<DateTime> _startDate;
  late final DateTime _today;
  final _policy = ValueNotifier(SkipPolicy.SHIFT);
  final _pauseOthers = ValueNotifier(false);
  final _busy = ValueNotifier(false);
  final _submitted = ValueNotifier(false);
  final _error = ValueNotifier<String?>(null);
  final _details = ValueNotifier<List<StartDetail>>(const []);
  final _weightsOpen = ValueNotifier(true);
  final _optionalOpen = ValueNotifier(false);
  // 시작일을 바로 고를 수 있게 일정 카드는 펼친 채로 연다(2026-12-02 사용자: "시작일 고르는 게 안 보인다").
  final _scheduleOpen = ValueNotifier(true);
  final _derivedOpen = ValueNotifier(false);
  final _accOpen = ValueNotifier(false);
  final _accessories = ValueNotifier<List<StartAccessory>>(const []);
  final _periodOpen = ValueNotifier(false);
  final _rpeOpen = ValueNotifier(true);

  /// v1.2 3차: 슬롯 lift 키 → 고른 종목(안 고르면 없음 = 나중에).
  final _slotChoices = ValueNotifier<Map<String, LiftRef>>({});

  /// 기간·단계 카드: 지금 고른 값. 처음엔 정의 값이고, 원래 값과 같으면 요청에 싣지 않는다(기본값 통과).
  late final ValueNotifier<int?> _weeks;
  late final ValueNotifier<OnEnd> _onEnd;
  late final int? _origWeeks;
  late final OnEnd _origOnEnd;

  /// 날 키 → 현재 요일(정의 값에서 시작, 칩으로 바꾼다).
  late final ValueNotifier<Map<String, String>> _weekdays;
  late final Map<String, String> _origWeekdays;
  late final ValueNotifier<List<StartOverlap>> _overlaps;

  // 미리 계산: 입력이 멈춘 뒤 400ms에 부르고, 최신 요청만 반영한다.
  final _preview = ValueNotifier(const StartPreviewState());
  Timer? _debounce;
  int _seq = 0;
  bool _applying = false;

  /// 자동 계산 종목 칸에 앱이 마지막으로 넣은 글자. 이것과 다르면 사용자가 고친 값이다.
  final Map<String, String> _auto = {};

  WeightUnit _unitOf(String? exerciseId) => ref.read(exerciseUnitProvider(exerciseId));

  String _id(SuggestItem s) => '${s.needs.name}:${s.key}';

  @override
  void initState() {
    super.initState();
    final now = ref.read(clockProvider)().toLocal();
    _today = DateTime(now.year, now.month, now.day);
    _startDate = ValueNotifier(_today);
    final def = widget.view.program.definition;
    _origWeeks = programDurationWeeks(def);
    _origOnEnd = programDefaultOnEnd(def);
    _weeks = ValueNotifier(_origWeeks);
    _onEnd = ValueNotifier(_origOnEnd);
    _origWeekdays = programDayWeekdays(widget.view.program.definition);
    _weekdays = ValueNotifier({..._origWeekdays});
    _overlaps = ValueNotifier(computeOverlaps(widget.view));
    for (final s in widget.view.suggestions) {
      _ctrls[_id(s)] = TextEditingController(
        text: s.suggestedKg == null ? '' : Units.format(s.suggestedKg!, _unitOf(s.exerciseId), withUnit: false),
      );
      _focus[_id(s)] = FocusNode();
      _rowKeys[_id(s)] = GlobalKey();
    }
    final sug = widget.view.suggestions;
    // 필수 종목이 없으면 비워도 되는 묶음을 처음부터 펼친다.
    _optionalOpen.value = sug.isNotEmpty && sug.every((s) => s.canSkip && !s.isDerived);
    _weekdays.addListener(() {
      _overlaps.value = computeOverlaps(
        widget.view,
        definitionWithWeekdays(widget.view.program.definition, _weekdays.value),
      );
    });
    _inputs = Listenable.merge([..._ctrls.values, _startDate, _policy, _weekdays, _weeks, _onEnd, _slotChoices]);
    _inputs.addListener(_onInput);
    _onInput();
  }

  late final Listenable _inputs;

  bool _edited(SuggestItem s) {
    final t = _ctrls[_id(s)]!.text.trim();
    return t.isNotEmpty && t != (_auto[_id(s)] ?? '');
  }

  /// 요청에 실을 값. 자동 계산 종목은 사용자가 고쳤을 때만(안 고치면 서버가 계산한다).
  double? _sendKg(SuggestItem s) => s.isDerived && !_edited(s) ? null : _valueKg(s);

  Map<String, String> _changedWeekdays() => {
    for (final e in _weekdays.value.entries)
      if (_origWeekdays[e.key] != e.value) e.key: e.value,
  };

  ({Map<String, double> tm, Map<String, double> working, Map<String, double> e1rm}) _inputValues() {
    final tm = <String, double>{};
    final working = <String, double>{};
    final e1rm = <String, double>{};
    for (final s in widget.view.suggestions) {
      final v = _sendKg(s);
      if (v == null) continue; // 빈칸·고치지 않은 자동 계산 칸은 요청에서 뺀다
      switch (s.needs) {
        case SuggestNeeds.TM:
          tm[s.key] = v;
        case SuggestNeeds.WORKING:
          working[s.key] = v;
        case SuggestNeeds.E1RM:
          e1rm[s.key] = v;
      }
    }
    return (tm: tm, working: working, e1rm: e1rm);
  }

  bool get _hasPhases => programPhases(widget.view.program.definition).isNotEmpty;

  /// 기간: 단계가 있는 정의엔 보내지 않고, 정의 값에서 안 바꿨으면 보내지 않는다.
  int? _sendWeeks() => _hasPhases || _weeks.value == _origWeeks ? null : _weeks.value;

  /// 끝 동작: 끝이 없으면(계속 진행) 보내지 않고, 정의 기본에서 안 바꿨으면 보내지 않는다.
  OnEnd? _sendOnEnd() {
    if (!_hasPhases && _weeks.value == null) return null;
    return sameOnEnd(_onEnd.value, _origOnEnd) ? null : _onEnd.value;
  }

  void _onInput() {
    if (_applying) return;
    _debounce?.cancel();
    _seq++;
    final ready = widget.view.suggestions.every((s) => s.canSkip || _valueKg(s) != null);
    if (!ready) {
      if (_preview.value.data != null || _preview.value.loading) _preview.value = const StartPreviewState();
      return;
    }
    final old = _preview.value.data;
    if (old != null) _preview.value = StartPreviewState(data: old, loading: true);
    _debounce = Timer(const Duration(milliseconds: 400), _runPreview);
  }

  Future<void> _runPreview() async {
    final seq = _seq;
    try {
      final tz = await ref.read(deviceTimezoneProvider)();
      final v = _inputValues();
      final r = await ref
          .read(programRepositoryProvider)
          .previewStart(
            widget.view.program.id,
            StartPreviewRequest(
              startDate: _startDate.value,
              tz: tz,
              skipPolicy: _policy.value,
              tm: v.tm,
              working: v.working,
              weekdays: _changedWeekdays(),
              e1rm: v.e1rm,
              durationWeeks: _sendWeeks(),
              onEnd: _sendOnEnd(),
              slotChoices: _sendSlotChoices(),
            ),
          );
      if (!mounted || seq != _seq) return;
      _preview.value = StartPreviewState(data: r);
      _fillDerived(r);
    } catch (_) {
      // 실패·오프라인이면 기존 표시(날짜·종목)로 돌아간다.
      if (!mounted || seq != _seq) return;
      _preview.value = const StartPreviewState();
    }
  }

  /// 안 고친 자동 계산 칸에 서버가 계산한 값을 보여 준다.
  void _fillDerived(StartPreview r) {
    _applying = true;
    try {
      for (final s in widget.view.suggestions) {
        if (!s.isDerived || _edited(s) || _focus[_id(s)]!.hasFocus) continue;
        final kg = switch (s.needs) {
          SuggestNeeds.TM => r.inputsTm,
          SuggestNeeds.WORKING => r.inputsWorking,
          SuggestNeeds.E1RM => r.inputsE1rm,
        }[s.key];
        if (kg == null) continue;
        final text = Units.format(kg, _unitOf(s.exerciseId), withUnit: false);
        _ctrls[_id(s)]!.text = text;
        _auto[_id(s)] = text;
      }
    } finally {
      _applying = false;
    }
  }

  Map<String, String> _sendSlotChoices() => {
    for (final e in _slotChoices.value.entries)
      if (e.value.exerciseId != null) e.key: e.value.exerciseId!,
  };

  /// 슬롯 줄 '고르기': 아직 인스턴스가 없어 후보 API를 쓸 수 없으므로 종목 고르기 화면을 쓴다(서버가 시작 때 주동근을 검사한다).
  Future<void> _pickSlot(SlotDef slot) async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return;
    final ex = await ref.read(exerciseRepositoryProvider).byId(id);
    if (!mounted) return;
    _slotChoices.value = {..._slotChoices.value, slot.key: LiftRef(ex, id)};
  }

  void _clearSlot(SlotDef slot) {
    _slotChoices.value = {
      for (final e in _slotChoices.value.entries)
        if (e.key != slot.key) e.key: e.value,
    };
  }

  Future<void> _addAccessory(String dayKey) async {
    final id = await context.push<String>(Routes.pickExercise);
    if (id == null || !mounted) return;
    final ex = await ref.read(exerciseRepositoryProvider).byId(id);
    if (!mounted) return;
    await showFormSheet<bool>(
      context,
      builder: (_) => AccessorySheet(
        unit: _unitOf(id),
        save: (res) async {
          _accessories.value = [
            ..._accessories.value,
            StartAccessory(
              id: newId(),
              dayKey: dayKey,
              exercise: LiftRef(ex, id),
              sets: res.sets,
              reps: res.reps,
              weightKg: res.weightKg,
            ),
          ];
        },
      ),
    );
  }

  void _removeAccessory(StartAccessory a) {
    final l = AppLocalizations.of(context);
    final before = _accessories.value;
    _accessories.value = [for (final x in before) if (x.id != a.id) x];
    showUndoSnack(
      ScaffoldMessenger.of(context),
      l,
      message: l.programStartAccRemoved,
      onUndo: () async {
        if (mounted) _accessories.value = before;
      },
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _inputs.removeListener(_onInput);
    for (final c in _ctrls.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    for (final n in [_startDate, _policy, _pauseOthers, _busy, _submitted, _error, _details, _weightsOpen, _optionalOpen, _scheduleOpen, _derivedOpen, _accOpen, _accessories, _weekdays, _overlaps, _preview, _periodOpen, _rpeOpen, _weeks, _onEnd, _slotChoices]) {
      n.dispose();
    }
    super.dispose();
  }

  double? _valueKg(SuggestItem s) {
    final v = parseNumber(_ctrls[_id(s)]!.text);
    if (v == null || v <= 0) return null;
    return Units.fromDisplay(v, _unitOf(s.exerciseId));
  }

  Future<void> _pickDate() async {
    final cur = _startDate.value;
    final d = await showDatePicker(
      context: context,
      initialDate: cur,
      // 앞뒤 1년. DateTime(year + 1)은 다음 해 1월 1일이라 연말에는 며칠 뒤까지만 골라졌다(2026-12-29 신고: 1월 4일 비활성).
      firstDate: DateTime(cur.year - 1, cur.month, cur.day),
      lastDate: DateTime(cur.year + 1, cur.month, cur.day),
    );
    if (d != null) _startDate.value = d;
  }

  /// 빠진 칸이 있는 첫 칸: 카드를 펼치고, 그 칸으로 스크롤하고, 입력창에 초점을 준다.
  void _revealField(SuggestItem s) {
    (s.needs == SuggestNeeds.E1RM ? _rpeOpen : _weightsOpen).value = true;
    if (s.optional) _optionalOpen.value = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _rowKeys[_id(s)]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.1);
      _focus[_id(s)]?.requestFocus();
    });
  }

  Future<void> _submit() async {
    final l = AppLocalizations.of(context);
    _error.value = null;
    _details.value = const [];
    _submitted.value = true;
    final view = widget.view;
    final missing = [for (final s in view.suggestions) if (!s.canSkip && _valueKg(s) == null) s];
    if (missing.isNotEmpty) {
      _error.value = l.programStartWeightsMissing(
        missing.map((s) => view.lifts[s.key]?.name(context) ?? s.key).join(', '),
      );
      _revealField(missing.first);
      return;
    }
    if (_onEnd.value.type == OnEndType.NEXT_PROGRAM &&
        _onEnd.value.programId == null &&
        (_hasPhases || _weeks.value != null)) {
      _error.value = l.periodNextRequired;
      _periodOpen.value = true;
      return;
    }
    // 같은 프로그램이 이미 진행 중이면 먼저 묻는다(모르고 두 번 시작하는 일을 막는다).
    final dups = duplicateRunning(view.running, view.program.id);
    var endOld = false;
    if (dups.isNotEmpty) {
      final choice = await showDuplicateStartDialog(context, programName: view.program.name, startDate: dups.first.startDate);
      if (!mounted || choice == DuplicateStartChoice.cancel) return;
      endOld = choice == DuplicateStartChoice.endOldAndStart;
    }
    final v = _inputValues();
    _busy.value = true;
    final member = widget.memberId;
    final repo = member == null ? ref.read(programRepositoryProvider) : ref.read(memberProgramRepositoryProvider(member));
    try {
      final tz = await ref.read(deviceTimezoneProvider)();
      final id = newId();
      await repo.startInstance(
        StartInstance(
          id: id,
          programId: view.program.id,
          startDate: _startDate.value,
          tz: tz,
          skipPolicy: _policy.value,
          tm: v.tm,
          working: v.working,
          weekdays: _changedWeekdays(),
          e1rm: v.e1rm,
          durationWeeks: _sendWeeks(),
          onEnd: _sendOnEnd(),
          slotChoices: _sendSlotChoices(),
        ),
      );
      // 보조 종목은 시작이 성공한 뒤에 저장한다. 실패해도 시작은 그대로 두고 알린다.
      var accFailed = false;
      if (_accessories.value.isNotEmpty) {
        final counters = <String, int>{};
        try {
          await repo.putAccessories(id, [
            for (final a in _accessories.value)
              Accessory(
                id: a.id,
                dayKey: a.dayKey,
                exerciseId: a.exercise.exercise?.id ?? a.exercise.fallback,
                position: counters.update(a.dayKey, (n) => n + 1, ifAbsent: () => 1) - 1,
                sets: a.sets,
                reps: a.reps,
                weightKg: a.weightKg,
              ),
          ]);
        } catch (_) {
          accFailed = true;
        }
      }
      if (member == null) await ref.read(planCacheProvider).refresh(instanceId: id); // 회원 인스턴스는 내 기기 캐시와 무관
      // '진행 중' 목록이 살아 있는 탭에 남아 있으면 새 프로그램이 안 보인다(내 프로그램 → 상세 → 시작 경로). 여기서 바로 새로 읽게 한다.
      ref.invalidate(instanceListProvider);
      ref.invalidate(finishedInstanceListProvider);
      ref.invalidate(programListProvider);
      // 시작이 성공한 뒤에만 기존 것을 일시정지한다. 실패해도 시작은 그대로 두고 알린다.
      final failed = <String>[];
      if (_pauseOthers.value) {
        for (final o in _overlaps.value.where((o) => !o.paused)) {
          try {
            await repo.patchInstance(o.running.instance.id, const InstancePatch(status: InstanceStatus.PAUSED));
          } catch (_) {
            failed.add(o.running.instance.name);
          }
        }
      }
      // 새 진행이 만들어진 뒤에만 기존 같은 프로그램 진행을 끝낸다(앱이 인스턴스를 끝내는 기존 방식: status FINISHED 패치).
      final endFailed = <String>[];
      if (endOld) {
        for (final o in dups) {
          try {
            await repo.patchInstance(o.id, const InstancePatch(status: InstanceStatus.FINISHED));
          } catch (_) {
            endFailed.add(o.name);
          }
        }
        ref.invalidate(instanceListProvider);
        ref.invalidate(finishedInstanceListProvider);
      }
      if (!mounted) return;
      if (endFailed.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.dupStartEndFailed(endFailed.join(', ')))));
      }
      if (failed.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.programStartPauseFailed(failed.join(', ')))));
      }
      if (accFailed) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.programStartAccFailed)));
      }
      if (member == null) {
        context.pushReplacement(Routes.instanceDetail(id));
      } else {
        context.pop(true); // 트레이너: 회원 상세로 돌아가 목록을 새로 읽는다
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      _busy.value = false;
      _details.value = e.details;
      final unmatched = [
        for (final d in e.details)
          if (!view.suggestions.any((s) => d.path.endsWith('/${s.key}'))) '${d.path}: ${d.message}',
      ];
      _error.value = e.details.isNotEmpty
          ? [l.programStartValidation, ...unmatched].join('\n')
          : errorMessage(l, e, fallback: l.programStartFailed);
      final bad = view.suggestions.where((s) => e.details.any((d) => d.path.endsWith('/${s.key}')));
      if (bad.isNotEmpty) _revealField(bad.first);
    } catch (_) {
      if (!mounted) return;
      _busy.value = false;
      _error.value = l.programStartFailed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    WeightUnit unitOf(String? id) => id == null ? WeightUnit.KG : (units[id] ?? WeightUnit.KG);
    final view = widget.view;
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final dayCount = view.program.dayCount;

    final minStepKg = ref.watch(settingsProvider.select((s) => s.minStepKg));
    final wide = useWideWeb(context, ref);

    Widget weights({required bool rpe}) => WeightsSection(
      minStepKg: minStepKg,
      rpe: rpe,
      wide: wide,
      // 회원 배정 화면에는 회원 기준 후보 조회가 없어 직접 유추를 숨긴다.
      canInfer: widget.memberId == null,
      items: [for (final s in view.suggestions) if ((s.needs == SuggestNeeds.E1RM) == rpe) s],
      nameOf: (s) => view.lifts[s.key]?.name(context) ?? s.key,
      controllers: _ctrls,
      focusNodes: _focus,
      rowKeys: _rowKeys,
      unitOf: (s) => unitOf(s.exerciseId),
      expanded: rpe ? _rpeOpen : _weightsOpen,
      optionalExpanded: _optionalOpen,
      derivedExpanded: _derivedOpen,
      nameOfKey: (k) => view.lifts[k]?.name(context) ?? k,
      submitted: _submitted,
      details: _details,
    );
    final hasWeights = view.suggestions.any((s) => s.needs != SuggestNeeds.E1RM);
    final hasRpe = view.suggestions.any((s) => s.needs == SuggestNeeds.E1RM);
    final banner = FirstWorkoutBanner(
      view: view,
      startDate: _startDate,
      policy: _policy,
      weekdays: _weekdays,
      preview: _preview,
      unitOf: unitOf,
      slotChoices: _slotChoices,
    );
    final period = PeriodSection(
      phases: programPhases(view.program.definition),
      lockedWeeks: _origWeeks != null,
      weeks: _weeks,
      onEnd: _onEnd,
      expanded: _periodOpen,
      programId: view.program.id,
      submitted: _submitted,
    );
    final schedule = ScheduleSection(
      view: view,
      overlaps: _overlaps,
      weekdays: _weekdays,
      today: _today,
      startDate: _startDate,
      policy: _policy,
      pauseOthers: _pauseOthers,
      expanded: _scheduleOpen,
      onPickDate: _pickDate,
    );
    final accessories = AccessoriesSection(
      view: view,
      items: _accessories,
      expanded: _accOpen,
      unitOf: unitOf,
      onAdd: _addAccessory,
      onRemove: _removeAccessory,
      slotChoices: _slotChoices,
      onPickSlot: _pickSlot,
      onClearSlot: _clearSlot,
    );
    final locationCheck = LocationCheckCard(definition: view.program.definition, preview: _preview, slotChoices: _slotChoices);
    final overlapNotice = OverlapNotice(overlaps: _overlaps, pauseOthers: _pauseOthers);
    final minutesText = sessionMinutesText(l, view.program.sessionMinutes);

    Widget submitButton() => ListenableBuilder(
      listenable: _busy,
      builder: (context, _) => FilledButton(
        key: const Key('start-submit'),
        onPressed: _busy.value ? null : _submit,
        child: _busy.value
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(l.progStartCta),
      ),
    );

    if (wide) {
      // PC 웹: 왼쪽 = 시작 무게(종목 카드 2열), 오른쪽 = 첫 운동·겹침·기간·일정 등. 시작 버튼은 제목 줄 오른쪽.
      final main = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasWeights) weights(rpe: false) else if (hasRpe) weights(rpe: true),
        ],
      );
      final side = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (dayCount > 0)
            Text(l.programStartDaysInfo(dayCount), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
          if (minutesText != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(minutesText, key: const Key('program-session-minutes'), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            ),
          const SizedBox(height: 12),
          banner,
          overlapNotice,
          locationCheck,
          if (hasWeights && hasRpe) ...[const SizedBox(height: 12), weights(rpe: true)],
          const SizedBox(height: 12),
          period,
          const SizedBox(height: 12),
          schedule,
          if (dayCount > 0) ...[const SizedBox(height: 12), accessories],
        ],
      );
      return ListenableBuilder(
        listenable: _error,
        builder: (context, _) => WebFormFrame(
          title: l.programStartTitle,
          subtitle: view.program.name,
          error: _error.value,
          sideWidth: 360,
          actions: [submitButton()],
          main: main,
          side: side,
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(view.program.name, style: theme.textTheme.titleLarge),
                if (dayCount > 0)
                  Text(l.programStartDaysInfo(dayCount), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
                const SizedBox(height: 12),
                if (minutesText != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      minutesText,
                      key: const Key('program-session-minutes'),
                      style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                    ),
                  ),
                banner,
                overlapNotice,
                locationCheck,
                if (hasWeights) ...[const SizedBox(height: 12), weights(rpe: false)],
                if (hasRpe) ...[const SizedBox(height: 12), weights(rpe: true)],
                const SizedBox(height: 12),
                period,
                const SizedBox(height: 12),
                schedule,
                if (dayCount > 0) ...[const SizedBox(height: 12), accessories],
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_error, _busy]),
          builder: (context, _) => BottomActionBar(
            error: _error.value,
            child: FilledButton(
              key: const Key('start-submit'),
              onPressed: _busy.value ? null : _submit,
              child: _busy.value
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(l.progStartCta),
            ),
          ),
        ),
      ],
    );
  }
}
