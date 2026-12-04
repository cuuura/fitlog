// 프로그램 편집기 본 화면(PRG-2). 기본 정보·날 목록·증량 규칙을 고치고 서버 검증 뒤 저장한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;
import '../../core/api/program_dto.dart' show InstancePatch;

import '../../core/api/api_client.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/undo.dart';
import '../../core/ui/unsaved_guard.dart';
import '../../core/ui/weight_step.dart';
import '../../core/widgets/reorder.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart';
import '../programs/programs_providers.dart';
import 'day_editor_page.dart';
import 'editor_common.dart';
import 'editor_fields.dart';
import 'editor_sheets.dart';
import 'editor_labels.dart';
import 'period_editor.dart';
import 'program_definition.dart';
import 'wide_editor.dart';
import '../web/web_mode.dart';
import '../trainer/trainer_providers.dart' show memberProgramRepositoryProvider;
import '../../domain/repositories.dart' show ProgramRepository;

enum EditorMode { create, edit, copy, instance }

const _basicPaths = ['/name', '/description', '/barKg', '/tmPercent', '/cycleWeeks', '/durationWeeks', '/onEnd', '/phases'];

class ProgramEditorPage extends ConsumerStatefulWidget {
  const ProgramEditorPage({super.key, this.programId, this.copyFromProgramId, this.instanceId, this.memberId});

  /// 내 프로그램 고치기.
  final String? programId;

  /// 템플릿·다른 프로그램을 복사해서 새로 만들기.
  final String? copyFromProgramId;

  /// 이 진행 중 프로그램만 고치기.
  final String? instanceId;

  /// v2.0: 트레이너가 이 회원에게 배정한 진행 중 프로그램([instanceId])을 고칠 때. 읽기·저장이 회원 경로로 간다.
  final String? memberId;

  @override
  ConsumerState<ProgramEditorPage> createState() => _ProgramEditorPageState();
}

class _ProgramEditorPageState extends ConsumerState<ProgramEditorPage> {
  ProgramDef? _def;
  Object? _loadError;
  String _initial = '';
  Json _baselineJson = {};
  Map<String, double> _tm = const {}, _working = const {};
  Set<String> _keepUnused = {};
  EditorErrors _errors = EditorErrors.none;
  String? _saveError;
  bool _saving = false;

  /// instance-weekdays.md 7절: 요일을 바꿨을 때 원본 프로그램에도 저장할지(기본 켬, 내 진행일 때만).
  bool _saveWeekdaysToProgram = true;

  /// 이 진행의 원본이 내 프로그램인가(기본 템플릿이면 원본에 저장할 수 없어 체크박스를 숨긴다).
  bool _programIsMine = false;
  bool _saved = false;
  late final LiftNames _names = LiftNames(ref.read(exerciseRepositoryProvider));

  ProgramRepository get _repo => widget.memberId == null
      ? ref.read(programRepositoryProvider)
      : ref.read(memberProgramRepositoryProvider(widget.memberId!));

  EditorMode get _mode => widget.instanceId != null
      ? EditorMode.instance
      : widget.copyFromProgramId != null
      ? EditorMode.copy
      : widget.programId != null
      ? EditorMode.edit
      : EditorMode.create;

  bool get _dirty => _def != null && !_saved && _snapshot() != _initial;
  String _snapshot() => _def == null ? '' : deepCopy(_def!.json).toString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final repo = _repo;
      ProgramDef def;
      switch (_mode) {
        case EditorMode.create:
          def = ProgramDef.blank();
        case EditorMode.edit:
          def = ProgramDef((await repo.getProgram(widget.programId!)).definition.cast<String, dynamic>());
        case EditorMode.copy:
          final p = await repo.getProgram(widget.copyFromProgramId!);
          def = ProgramDef(p.definition.cast<String, dynamic>());
          def.json.remove('family');
          def.json.remove('variantLabel');
          if (!mounted) return;
          final l = AppLocalizations.of(context);
          final base = '${def.json['name'] ?? p.name}';
          final room = 80 - l.edCopySuffix.length;
          def.json['name'] = '${base.length > room ? base.substring(0, room) : base}${l.edCopySuffix}';
        case EditorMode.instance:
          final inst = await repo.getInstance(widget.instanceId!);
          final raw = inst.definition ?? (await repo.getProgram(inst.programId)).definition;
          def = ProgramDef(raw.cast<String, dynamic>());
          _tm = inst.state.tm;
          _working = inst.state.working;
          if (widget.memberId == null) {
            try {
              _programIsMine = !(await repo.getProgram(inst.programId)).builtIn;
            } catch (_) {
              _programIsMine = false;
            }
          }
      }
      await _names.loadFor(def);
      if (!mounted) return;
      setState(() {
        _def = def;
        _keepUnused = def.unusedLiftKeys();
        // 복사·새로 만들기는 처음 상태가 "저장 전"이라 그대로 나가도 묻지 않는다.
        _initial = _snapshot();
        _baselineJson = deepCopy(def.json);
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  void _changed() => setState(() {});

  // ---------------------------------------------------------------- 저장

  Map<String, String?> _weekdaysOf(Map json) => {
    for (final d in (json['days'] as List? ?? const []))
      if (d is Map) '${d['key']}': d['weekday'] as String?,
  };

  /// 이 진행을 고치는 중이고(트레이너 경로 제외) 날 요일이 처음과 달라졌는가.
  bool get _weekdaysChanged {
    final def = _def;
    if (_mode != EditorMode.instance || widget.memberId != null || !_programIsMine || def == null) return false;
    final now = _weekdaysOf(def.json);
    final before = _weekdaysOf(_baselineJson);
    return now.entries.any((e) => e.value != null && before[e.key] != e.value);
  }

  Widget _instanceNote(AppLocalizations l, AppColors c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.edInstanceNote, key: const Key('editor-instance-note'), style: TextStyle(color: c.fg2)),
        if (_weekdaysChanged)
          CheckboxListTile(
            key: const Key('editor-save-weekdays-to-program'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _saveWeekdaysToProgram,
            onChanged: (v) => setState(() => _saveWeekdaysToProgram = v ?? false),
            title: Text(l.edSaveWeekdaysToProgram),
          ),
      ],
    ),
  );

  Future<void> _save() async {
    final def = _def!;
    final l = AppLocalizations.of(context);
    final repo = _repo;
    final out = def.toJson(keepUnused: _keepUnused).cast<String, Object?>();
    setState(() {
      _saving = true;
      _saveError = null;
      _errors = EditorErrors.none;
    });
    try {
      try {
        await repo.validateProgram(out);
      } on ApiException catch (e) {
        if (e.code == 'VALIDATION_FAILED') {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _errors = EditorErrors(e.details.isEmpty ? [(path: '', message: e.message)] : e.details);
            _saveError = l.edFixErrors;
          });
          return;
        }
        rethrow;
      }
      switch (_mode) {
        case EditorMode.instance:
          final r = await _replaceWithPrompt(widget.instanceId!, out);
          if (!mounted) return;
          if (r != null) {
            setState(() {
              _saving = false;
              _saveError = r;
            });
            return;
          }
          if (_weekdaysChanged && _saveWeekdaysToProgram) {
            // 요일을 원본에도(실패해도 이 진행 저장은 끝났으니 알리기만 한다)
            try {
              await repo.patchInstance(widget.instanceId!, const InstancePatch(saveWeekdaysToProgram: true));
              ref.invalidate(programListProvider);
              ref.invalidate(programViewProvider);
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.edSaveWeekdaysToProgramFailed)));
            }
          }
          ref.invalidate(instanceViewProvider);
          ref.invalidate(instanceListProvider);
        case EditorMode.create:
        case EditorMode.copy:
          await repo.createProgram(newId(), out);
          ref.invalidate(programListProvider);
        case EditorMode.edit:
          final p = await repo.updateProgram(widget.programId!, name: out['name'] as String?, definition: out);
          ref.invalidate(programListProvider);
          ref.invalidate(programViewProvider);
          if (p.activeInstanceIds.isNotEmpty && mounted) {
            await _applyToInstances(p.activeInstanceIds, out);
          }
      }
      if (!mounted) return;
      _saved = true;
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go(Routes.programs);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = errorMessage(l, e, fallback: l.edSaveFailed);
      });
    }
  }

  /// 진행 중인 인스턴스에도 적용할지 묻고 적용한다. 실패한 것은 메시지로 알린다.
  Future<void> _applyToInstances(List<String> ids, Map<String, Object?> def) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmAction(
      context,
      title: l.edApplyConfirmTitle(ids.length),
      body: l.edApplyConfirmBody,
      action: l.edApplyConfirm,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failures = <String>[];
    for (final id in ids) {
      final r = await _replaceWithPrompt(id, def);
      if (r != null) failures.add(r);
      if (!mounted) return;
    }
    ref.invalidate(instanceViewProvider);
    ref.invalidate(instanceListProvider);
    messenger.showSnackBar(SnackBar(content: Text(failures.isEmpty ? l.edApplyDone : '${l.edApplyPartial}\n${failures.toSet().join('\n')}')));
  }

  /// 인스턴스 정의 교체. 빠진 시작 무게가 있으면 값을 물어 다시 보낸다. 성공이면 null, 실패면 보여 줄 문구.
  Future<String?> _replaceWithPrompt(String instanceId, Map<String, Object?> def) async {
    final l = AppLocalizations.of(context);
    final repo = _repo;
    try {
      await repo.replaceInstanceDefinition(instanceId, def);
      return null;
    } on ApiException catch (e) {
      final missing = [
        for (final d in e.details)
          if (d.path.startsWith('/tm/') || d.path.startsWith('/working/')) d.path,
      ];
      if (e.code == 'VALIDATION_FAILED' && missing.isNotEmpty && mounted) {
        final done = await showFormSheet<bool>(
          context,
          builder: (_) => _MissingInputsSheet(
            paths: missing,
            labelOf: (key) => _names.labelFor(_def!, key),
            unitOf: (key) => liftUnitOf(context, _def!, key),
            send: (tm, working) => repo.replaceInstanceDefinition(instanceId, def, tm: tm, working: working),
          ),
        );
        return done == true ? null : l.edMissingTitle;
      }
      return e.message.isEmpty ? l.edSaveFailed : e.message;
    }
  }

  // ---------------------------------------------------------------- 화면

  String? _err(String path) => _errors.textAt(path);

  Future<void> _addDay() async {
    final def = _def!;
    def.addDay('${def.days.length + 1}일차');
    _changed();
  }

  void _removeDay(int i) {
    final l = AppLocalizations.of(context);
    final def = _def!;
    final removed = def.days.removeAt(i);
    _changed();
    showUndoSnack(
      ScaffoldMessenger.of(context),
      l,
      message: l.edDayDeleted,
      onUndo: () async {
        def.days.insert(i.clamp(0, def.days.length), removed);
        if (mounted) _changed();
      },
    );
  }

  Future<void> _openDay(int i) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DayEditorPage(
          def: _def!,
          dayIndex: i,
          names: _names,
          errors: _errors,
          onChanged: _changed,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// 시트에서 붙여넣기 → 새 프로그램: 검증하고 만든다. 만든 id 또는 보여 줄 오류 문구.
  Future<({String? id, String? error})> _createFromPaste(Json definition) async {
    final l = AppLocalizations.of(context);
    final repo = _repo;
    final out = definition.cast<String, Object?>();
    try {
      await repo.validateProgram(out);
      final id = newId();
      await repo.createProgram(id, out);
      ref.invalidate(programListProvider);
      return (id: id, error: null);
    } on ApiException catch (e) {
      final detail = e.details.isEmpty ? e.message : e.details.map((d) => d.message).take(3).join('\n');
      return (id: null, error: detail.isEmpty ? l.edSaveFailed : detail);
    } catch (e) {
      return (id: null, error: errorMessage(l, e, fallback: l.edSaveFailed));
    }
  }

  Future<void> _editRule(String key) async {
    final def = _def!;
    final r = await showRuleSheet(
      context,
      title: _names.labelFor(def, key),
      rule: def.progression[key] as Json?,
      unit: liftUnitOf(context, def, key),
    );
    if (r == null) return;
    if (r['type'] == 'NONE') {
      def.progression.remove(key);
    } else {
      def.progression[key] = r;
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final title = switch (_mode) {
      EditorMode.create => l.edTitleNew,
      EditorMode.edit => l.edTitleEdit,
      EditorMode.copy => l.edTitleCopy,
      EditorMode.instance => l.edTitleInstance,
    };
    final def = _def;
    return UnsavedGuard(
      dirty: _dirty,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: def == null
            ? (_loadError == null
                  ? const Center(child: CircularProgressIndicator())
                  : ErrorRetry(error: _loadError!, onRetry: _load))
            : (useWideWeb(context, ref) ? _wideBody(context, def) : _body(context, def)),
        bottomNavigationBar: def == null || (useWideWeb(context, ref) && _saveError == null)
            ? null
            : BottomActionBar(
                error: _saveError,
                child: FilledButton(
                  key: const Key('editor-save'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(l.commonSave),
                ),
              ),
      ),
    );
  }

  Widget _body(BuildContext context, ProgramDef def) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final liftKeys = [
      for (final k in def.lifts.keys)
        if (def.usageCount(k) > 0) k,
    ];
    final unclaimed = _errors.unclaimed(_basicPaths, [
      '/days',
      for (final k in def.lifts.keys) '/progression/$k',
    ]);
    // /days 아래 에러는 날 카드·날 화면이 보여 준다. 날 카드 밖(예: /days 자체)은 맨 위에도 모은다.
    final topErrors = [
      for (final e in unclaimed) e.message,
      ..._errors.at('/days'),
    ];
    const unit = WeightUnit.KG; // 프로그램 전체 값(바 무게 등)은 kg
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_mode == EditorMode.instance) _instanceNote(l, c),
        if (topErrors.isNotEmpty)
          Card(
            key: const Key('editor-errors'),
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final m in topErrors) Text(m, style: TextStyle(color: theme.colorScheme.onErrorContainer))],
              ),
            ),
          ),
        Text(l.edBasicInfo, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        MapTextField(
          key: const Key('editor-name'),
          map: def.json,
          field: 'name',
          label: l.edName,
          maxLength: 80,
          errorText: _err('/name'),
          onChanged: _changed,
        ),
        MapTextField(
          key: const Key('editor-description'),
          map: def.json,
          field: 'description',
          label: l.edDescription,
          maxLength: 2000,
          maxLines: null,
          errorText: _err('/description'),
          onChanged: _changed,
        ),
        const SizedBox(height: 8),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: MapNumField(
                key: const Key('editor-barKg'),
                map: def.json,
                field: 'barKg',
                label: l.edBarKg,
                programKg: true,
                suffix: Units.unitName(unit),
                errorText: _err('/barKg'),
                onChanged: _changed,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MapNumField(
                key: const Key('editor-tmPercent'),
                map: def.json,
                field: 'tmPercent',
                label: l.edTmPercent,
                scale: 100,
                suffix: '%',
                errorText: _err('/tmPercent'),
                onChanged: _changed,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        MapNumField(
          key: const Key('editor-cycleWeeks'),
          map: def.json,
          field: 'cycleWeeks',
          label: l.edCycleWeeks,
          helper: l.edCycleWeeksHelp,
          integer: true,
          errorText: _err('/cycleWeeks'),
          onChanged: _changed,
        ),
        const SizedBox(height: 24),
        EditorPeriod(
          def: def,
          programId: widget.programId,
          onChanged: _changed,
          durationError: _err('/durationWeeks'),
          onEndError: _errors.under('/onEnd').isEmpty ? _err('/phases') : _errors.under('/onEnd').join('\n'),
        ),
        const SizedBox(height: 24),
        Text(l.edDays, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        ReorderableListView(
          key: const Key('editor-days'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => reorderHaptic(),
          onReorderItem: (from, to) {
            def.moveDay(from, to);
            _changed();
          },
          proxyDecorator: reorderProxy(),
          children: [
            for (var i = 0; i < def.days.length; i++) _dayCard(context, def, i),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('editor-add-day'),
            onPressed: def.days.length >= 14 ? null : _addDay,
            icon: const Icon(Icons.add),
            label: Text(l.edAddDay),
          ),
        ),
        const SizedBox(height: 16),
        Text(l.edRules, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(l.edRulesHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
        const SizedBox(height: 8),
        if (liftKeys.isEmpty) Text(l.edNoLifts, style: TextStyle(color: c.fg2)),
        for (final k in liftKeys) _ruleTile(context, def, k),
        const SizedBox(height: 24),
      ],
    );
  }

  /// 넓은 웹: 날 목록 | 종목 표 | 규칙 패널 세 칸. 정의·저장·검증은 위 모바일 화면과 같다.
  Widget _wideBody(BuildContext context, ProgramDef def) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final liftKeys = [
      for (final k in def.lifts.keys)
        if (def.usageCount(k) > 0) k,
    ];
    final unclaimed = _errors.unclaimed(_basicPaths, [
      '/days',
      for (final k in def.lifts.keys) '/progression/$k',
    ]);
    final topErrors = [for (final e in unclaimed) e.message, ..._errors.at('/days')];
    const unit = WeightUnit.KG;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: WideProgramEditor(
        def: def,
        names: _names,
        errors: _errors,
        onChanged: _changed,
        onSave: () {
          if (!_saving) _save();
        },
        baseline: _baselineJson,
        tm: _tm,
        working: _working,
        onEditRule: _editRule,
        onCreateProgram: _createFromPaste,
        onOpenProgram: (id) => context.push(Routes.programEditorFor(programId: id)),
        top: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_mode == EditorMode.instance) _instanceNote(l, c),
            if (topErrors.isNotEmpty)
              Card(
                key: const Key('editor-errors'),
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final m in topErrors) Text(m, style: TextStyle(color: theme.colorScheme.onErrorContainer))],
                  ),
                ),
              ),
          ],
        ),
        leftTop: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MapTextField(
              key: const Key('editor-name'),
              map: def.json,
              field: 'name',
              label: l.edName,
              maxLength: 80,
              errorText: _err('/name'),
              onChanged: _changed,
            ),
            MapTextField(
              key: const Key('editor-description'),
              map: def.json,
              field: 'description',
              label: l.edDescription,
              maxLength: 2000,
              maxLines: null,
              errorText: _err('/description'),
              onChanged: _changed,
            ),
          ],
        ),
        rightPanel: ListView(
          children: [
            Text(l.edBasicInfo, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: MapNumField(
                    key: const Key('editor-barKg'),
                    map: def.json,
                    field: 'barKg',
                    label: l.edBarKg,
                    programKg: true,
                    suffix: Units.unitName(unit),
                    errorText: _err('/barKg'),
                    onChanged: _changed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MapNumField(
                    key: const Key('editor-tmPercent'),
                    map: def.json,
                    field: 'tmPercent',
                    label: l.edTmPercent,
                    scale: 100,
                    suffix: '%',
                    errorText: _err('/tmPercent'),
                    onChanged: _changed,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            MapNumField(
              key: const Key('editor-cycleWeeks'),
              map: def.json,
              field: 'cycleWeeks',
              label: l.edCycleWeeks,
              helper: l.edCycleWeeksHelp,
              integer: true,
              errorText: _err('/cycleWeeks'),
              onChanged: _changed,
            ),
            const SizedBox(height: 20),
            EditorPeriod(
              def: def,
              programId: widget.programId,
              onChanged: _changed,
              durationError: _err('/durationWeeks'),
              onEndError: _errors.under('/onEnd').isEmpty ? _err('/phases') : _errors.under('/onEnd').join('\n'),
            ),
            const SizedBox(height: 20),
            Text(l.webEdRules, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(l.edRulesHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            const SizedBox(height: 8),
            if (liftKeys.isEmpty) Text(l.edNoLifts, style: TextStyle(color: c.fg2)),
            for (final k in liftKeys) _ruleTile(context, def, k),
          ],
        ),
      ),
    );
  }

  Widget _dayCard(BuildContext context, ProgramDef def, int i) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final day = def.day(i);
    final errs = _errors.under('/days/$i');
    final wd = day['weekday'] as String?;
    return Card(
      key: ObjectKey(day),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        key: Key('day-card-$i'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => _openDay(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                child: Padding(
                  key: Key('day-handle-$i'),
                  padding: const EdgeInsets.only(right: 8, top: 12, bottom: 12),
                  child: const Icon(Icons.drag_handle),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${day['name'] ?? ''}', style: theme.textTheme.titleSmall),
                      Text(
                        [if (wd != null) editorWeekdayName(l, wd), l.edDayLine(def.exercises(i).length)].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                      ),
                      if (errs.isNotEmpty) Text(errs.join('\n'), style: theme.textTheme.bodySmall?.copyWith(color: c.fail)),
                    ],
                  ),
                ),
              ),
              RowMenu<String>(
                key: Key('day-menu-$i'),
                items: [
                  RowMenuItem(
                    value: 'delete',
                    label: l.edDayDelete,
                    destructive: true,
                    enabled: def.days.length > 1,
                    key: Key('day-delete-$i'),
                  ),
                ],
                onSelected: (_) => _removeDay(i),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ruleTile(BuildContext context, ProgramDef def, String key) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final rule = def.progression[key];
    final errs = _errors.under('/progression/$key');
    return ListTile(
      key: Key('rule-$key'),
      contentPadding: EdgeInsets.zero,
      title: Text(_names.labelFor(def, key)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rule is Map ? ruleSummary(l, rule.cast<String, dynamic>(), liftUnitOf(context, def, key)) : ruleTypeNames(l)['NONE']!),
          if (errs.isNotEmpty) Text(errs.join('\n'), style: TextStyle(color: c.fail)),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _editRule(key),
    );
  }
}

/// 진행 중 프로그램에 적용할 때 빠진 시작 무게를 받는 시트. 보내기까지 이 안에서 한다.
class _MissingInputsSheet extends ConsumerStatefulWidget {
  const _MissingInputsSheet({required this.paths, required this.labelOf, required this.unitOf, required this.send});
  final List<String> paths;
  final String Function(String key) labelOf;
  final WeightUnit Function(String key) unitOf;
  final Future<void> Function(Map<String, double> tm, Map<String, double> working) send;

  @override
  ConsumerState<_MissingInputsSheet> createState() => _MissingInputsSheetState();
}

class _MissingInputsSheetState extends ConsumerState<_MissingInputsSheet> {
  late final Map<String, TextEditingController> _c = {for (final p in widget.paths) p: TextEditingController()};
  bool _invalid = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<bool>(
      title: l.edMissingTitle,
      submitLabel: l.commonSave,
      failureMessage: (e) => e is ApiException && e.message.isNotEmpty ? e.message : l.commonError,
      onSubmit: () async {
        final tm = <String, double>{};
        final working = <String, double>{};
        var bad = false;
        for (final e in _c.entries) {
          final v = double.tryParse(e.value.text.trim().replaceAll(',', '.'));
          if (v == null || v < 0) {
            bad = true;
            continue;
          }
          if (e.key.startsWith('/tm/')) {
            tm[e.key.substring(4)] = Units.fromDisplay(v, widget.unitOf(e.key.substring(4)));
          } else {
            working[e.key.substring(9)] = Units.fromDisplay(v, widget.unitOf(e.key.substring(9)));
          }
        }
        if (bad) {
          setState(() => _invalid = true);
          return null;
        }
        await widget.send(tm, working);
        return true;
      },
      children: [
        Text(l.edMissingBody),
        for (final p in widget.paths)
          LabeledStepField(
            label:
                '${widget.labelOf(p.startsWith('/tm/') ? p.substring(4) : p.substring(9))} · '
                '${p.startsWith('/tm/') ? l.edMissingTm : l.edMissingWorking}',
            error: _invalid && double.tryParse(_c[p]!.text.trim().replaceAll(',', '.')) == null ? l.edMissingInvalid : null,
            child: WeightStepField(
              centered: true,
              fieldKey: Key('missing-$p'),
              stepKey: (c) => Key('missing-$c-$p'),
              controller: _c[p]!,
              unit: widget.unitOf(p.startsWith('/tm/') ? p.substring(4) : p.substring(9)),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ),
      ],
    );
  }
}
