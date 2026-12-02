// AI에게 프로그램을 만들어 달라고 할 때 붙여 줄 문구를 고르고 복사·공유하는 화면.
// 문구는 서버가 만들고(POST /v1/ai/program-prompt) 앱은 고르기·미리보기·복사·공유만 한다.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/ai_prompt_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';

const _goals = ['STRENGTH', 'HYPERTROPHY', 'BOTH', 'GENERAL'];
const _levels = ['BEGINNER', 'NOVICE', 'INTERMEDIATE', 'ADVANCED'];
const _avoidParts = ['LOWER_BACK', 'SHOULDER', 'KNEE', 'WRIST', 'ELBOW', 'HIP', 'NECK', 'ANKLE'];
const _weekChoices = [4, 8, 12, 0]; // 0 = 반복
const _minuteChoices = [45, 60, 75, 90];
const _debounce = Duration(milliseconds: 400);

class ProgramPromptPage extends ConsumerStatefulWidget {
  const ProgramPromptPage({super.key});

  @override
  ConsumerState<ProgramPromptPage> createState() => _ProgramPromptPageState();
}

class _ProgramPromptPageState extends ConsumerState<ProgramPromptPage> {
  String _mode = 'JSON';
  String _goal = 'STRENGTH';
  int _days = 3;
  int _weeks = 12;
  int _minutes = 60;
  String? _level;
  final _avoid = <String>{};
  bool _oneRm = true, _gym = true, _programs = false;
  final _avoidNote = TextEditingController();
  final _note = TextEditingController();

  Timer? _timer;
  int _seq = 0;
  bool _modeReady = false;
  bool _loading = true;
  bool _failed = false;
  ProgramPromptResult? _result;

  @override
  void initState() {
    super.initState();
    _pickDefaultMode();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _avoidNote.dispose();
    _note.dispose();
    super.dispose();
  }

  /// AI 연결이 1개 이상이면 MCP, 없거나 못 읽으면 JSON.
  Future<void> _pickDefaultMode() async {
    var mode = 'JSON';
    try {
      final conns = await ref.read(aiConnectionRepositoryProvider).connections();
      if (conns.isNotEmpty) mode = 'MCP';
    } catch (_) {}
    if (!mounted) return;
    _modeReady = true;
    setState(() => _mode = mode);
    _fetch();
  }

  ProgramPromptRequest _request() => ProgramPromptRequest(
    mode: _mode,
    goal: _goal,
    daysPerWeek: _days,
    weeks: _weeks,
    minutesPerSession: _minutes,
    level: _level,
    avoid: [for (final p in _avoidParts) if (_avoid.contains(p)) p],
    avoidNote: _avoid.isEmpty && _avoidNote.text.trim().isEmpty ? '' : _avoidNote.text,
    note: _note.text,
    includeOneRm: _oneRm,
    includeGym: _gym,
    includePrograms: _programs,
  );

  /// 값이 바뀌면 0.4초 뒤 한 번만 요청한다.
  void _changed(VoidCallback f) {
    setState(f);
    if (!_modeReady) return;
    _timer?.cancel();
    _timer = Timer(_debounce, _fetch);
  }

  Future<void> _fetch() async {
    _timer?.cancel();
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await ref.read(aiPromptRepositoryProvider).programPrompt(_request());
      if (!mounted || seq != _seq) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _copy() async {
    final r = _result;
    if (r == null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: r.text));
    messenger.showSnackBar(SnackBar(content: Text(l.aiPromptCopied)));
  }

  Future<void> _share() async {
    final r = _result;
    if (r == null) return;
    try {
      await SharePlus.instance.share(ShareParams(text: r.text));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final json = _mode == 'JSON';

    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(t, style: theme.textTheme.titleSmall),
    );
    Widget choice(Key key, String text, bool selected, VoidCallback onTap) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: ChoiceChip(key: key, label: Text(text), selected: selected, onSelected: (_) => onTap()),
    );
    Widget wrap(List<Widget> kids) => Wrap(spacing: 8, runSpacing: 0, children: kids);
    Widget hint(String t) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(t, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
    );

    final mcpModeHint = hint(l.aiPromptHintMcp);

    return Scaffold(
      appBar: AppBar(title: Text(l.aiPromptTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            key: const Key('aiprompt-privacy'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 18, color: c.fg2),
                const SizedBox(width: 8),
                Expanded(child: Text(l.aiPromptPrivacy, style: theme.textTheme.bodySmall)),
              ],
            ),
          ),
          label(l.aiPromptModeLabel),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              key: const Key('aiprompt-mode'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'MCP', label: Text(l.aiPromptModeMcp, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ButtonSegment(value: 'JSON', label: Text(l.aiPromptModeJson, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => _changed(() => _mode = s.first),
            ),
          ),
          label(l.aiPromptGoalLabel),
          wrap([
            for (final g in _goals) choice(Key('aiprompt-goal-$g'), _goalText(l, g), _goal == g, () => _changed(() => _goal = g)),
          ]),
          label(l.aiPromptDaysLabel),
          wrap([
            for (var d = 1; d <= 7; d++) choice(Key('aiprompt-days-$d'), l.aiPromptDaysValue(d), _days == d, () => _changed(() => _days = d)),
          ]),
          label(l.aiPromptWeeksLabel),
          wrap([
            for (final w in _weekChoices)
              choice(Key('aiprompt-weeks-$w'), w == 0 ? l.aiPromptWeeksRepeat : l.aiPromptWeeksValue(w), _weeks == w, () => _changed(() => _weeks = w)),
          ]),
          label(l.aiPromptMinutesLabel),
          wrap([
            for (final m in _minuteChoices)
              choice(Key('aiprompt-minutes-$m'), l.aiPromptMinutesValue(m), _minutes == m, () => _changed(() => _minutes = m)),
          ]),
          label(l.aiPromptLevelLabel),
          wrap([
            for (final v in _levels)
              choice(Key('aiprompt-level-$v'), _levelText(l, v), _level == v, () => _changed(() => _level = _level == v ? null : v)),
          ]),
          label(l.aiPromptAvoidLabel),
          wrap([
            for (final p in _avoidParts)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilterChip(
                  key: Key('aiprompt-avoid-$p'),
                  label: Text(_avoidText(l, p)),
                  selected: _avoid.contains(p),
                  onSelected: (on) => _changed(() => on ? _avoid.add(p) : _avoid.remove(p)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(
            key: const Key('aiprompt-avoid-note'),
            controller: _avoidNote,
            maxLength: 300,
            maxLines: 2,
            minLines: 1,
            onChanged: (_) => _changed(() {}),
            decoration: InputDecoration(labelText: l.aiPromptAvoidNoteLabel, hintText: l.aiPromptAvoidNoteHint),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('aiprompt-note'),
            controller: _note,
            maxLength: 500,
            maxLines: 3,
            minLines: 1,
            onChanged: (_) => _changed(() {}),
            decoration: InputDecoration(labelText: l.aiPromptNoteLabel, hintText: l.aiPromptNoteHint),
          ),
          if (json) ...[
            label(l.aiPromptIncludeLabel),
            wrap([
              _includeChip('oneRm', l.aiPromptIncludeOneRm, _oneRm, (v) => _changed(() => _oneRm = v)),
              _includeChip('gym', l.aiPromptIncludeGym, _gym, (v) => _changed(() => _gym = v)),
              _includeChip('programs', l.aiPromptIncludePrograms, _programs, (v) => _changed(() => _programs = v)),
            ]),
          ],
          const Divider(height: 40),
          Row(
            children: [
              Expanded(child: Text(l.aiPromptPreviewLabel, style: theme.textTheme.titleSmall)),
              if (_result != null && !_failed)
                Text(l.aiPromptChars(_result!.chars), key: const Key('aiprompt-chars'), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            ],
          ),
          const SizedBox(height: 8),
          _preview(l, c, theme),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('aiprompt-copy'),
                  onPressed: _result == null || _failed ? null : _copy,
                  icon: const Icon(Icons.copy),
                  label: Text(l.aiPromptCopy),
                ),
              ),
              if (!kIsWeb) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const Key('aiprompt-share'),
                  onPressed: _result == null || _failed ? null : _share,
                  icon: const Icon(Icons.ios_share),
                  label: Text(l.aiPromptShare),
                ),
              ],
            ],
          ),
          if (json) ...[
            hint(l.aiPromptHintJson),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('aiprompt-import-link'),
                onPressed: () => context.push(Routes.importJson),
                child: Text(l.aiPromptImportLink),
              ),
            ),
          ] else
            mcpModeHint,
        ],
      ),
    );
  }

  Widget _includeChip(String k, String text, bool on, void Function(bool) set) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: FilterChip(key: Key('aiprompt-include-$k'), label: Text(text), selected: on, onSelected: set),
  );

  Widget _preview(AppLocalizations l, AppColors c, ThemeData theme) {
    if (_failed) {
      return Container(
        key: const Key('aiprompt-error'),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Column(
          children: [
            Text(l.aiPromptOffline, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton(key: const Key('aiprompt-retry'), onPressed: _fetch, child: Text(l.aiPromptRetry)),
          ],
        ),
      );
    }
    final r = _result;
    if (r == null) {
      return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
    }
    return Opacity(
      opacity: _loading ? 0.5 : 1,
      child: Container(
        key: const Key('aiprompt-preview'),
        width: double.infinity,
        constraints: const BoxConstraints(maxHeight: 280),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
        child: SingleChildScrollView(child: SelectableText(r.text, style: const TextStyle(fontSize: 12, height: 1.5))),
      ),
    );
  }

  String _goalText(AppLocalizations l, String g) => switch (g) {
    'STRENGTH' => l.aiPromptGoalStrength,
    'HYPERTROPHY' => l.aiPromptGoalHypertrophy,
    'BOTH' => l.aiPromptGoalBoth,
    _ => l.aiPromptGoalGeneral,
  };

  String _levelText(AppLocalizations l, String v) => switch (v) {
    'BEGINNER' => l.aiPromptLevelBeginner,
    'NOVICE' => l.aiPromptLevelNovice,
    'INTERMEDIATE' => l.aiPromptLevelIntermediate,
    _ => l.aiPromptLevelAdvanced,
  };

  String _avoidText(AppLocalizations l, String p) => switch (p) {
    'LOWER_BACK' => l.aiPromptAvoidLowerBack,
    'SHOULDER' => l.aiPromptAvoidShoulder,
    'KNEE' => l.aiPromptAvoidKnee,
    'WRIST' => l.aiPromptAvoidWrist,
    'ELBOW' => l.aiPromptAvoidElbow,
    'HIP' => l.aiPromptAvoidHip,
    'NECK' => l.aiPromptAvoidNeck,
    _ => l.aiPromptAvoidAnkle,
  };
}
