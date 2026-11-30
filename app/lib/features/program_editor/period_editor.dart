// 편집기 '기간' 항목(v1.2 2차): 계속 | N주 + 끝 동작. 단계(phases)는 읽기 전용으로만 보이고 저장 때 그대로 유지된다
// (ProgramDef가 정의 Map을 통째로 들고 있어서 이 화면이 모르는 phases는 손대지 않는다).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart' show OnEnd, OnEndType, ProgramSummary;
import '../../core/theme.dart';
import '../programs/program_phase.dart';
import '../programs/programs_providers.dart' show programListProvider;
import '../programs/start_period_card.dart' show showNextProgramPicker;
import 'editor_fields.dart';
import '../../l10n/gen/app_localizations.dart';
import 'program_definition.dart';

class EditorPeriod extends ConsumerStatefulWidget {
  const EditorPeriod({super.key, required this.def, required this.onChanged, this.durationError, this.onEndError, this.programId});
  final ProgramDef def;
  final VoidCallback onChanged;
  final String? durationError;
  final String? onEndError;

  /// 지금 고치는 프로그램(이어갈 대상에서 뺀다). 새로 만들면 null.
  final String? programId;

  @override
  ConsumerState<EditorPeriod> createState() => _EditorPeriodState();
}

class _EditorPeriodState extends ConsumerState<EditorPeriod> {
  Json get json => widget.def.json;
  bool get _hasPhases => programPhases(json.cast<String, Object?>()).isNotEmpty;
  bool get _hasDuration => json['durationWeeks'] is num;

  OnEnd get _onEnd => programDefaultOnEnd(json.cast<String, Object?>());

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  void _setMode(bool weeks) {
    if (weeks) {
      json['durationWeeks'] = 12;
    } else {
      // 끝이 없으면 끝 동작도 뜻이 없다.
      json.remove('durationWeeks');
      json.remove('onEnd');
    }
    _changed();
  }

  void _setOnEnd(OnEnd e) {
    json['onEnd'] = e.toJson();
    _changed();
  }

  Future<void> _pick(OnEnd cur) async {
    final id = await showNextProgramPicker(context, excludeId: widget.programId ?? '', selectedId: cur.programId);
    if (id == null) return;
    _setOnEnd(OnEnd(OnEndType.NEXT_PROGRAM, programId: id, carryTm: cur.carryTm));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final phases = programPhases(json.cast<String, Object?>());
    final hasEnd = _hasPhases || _hasDuration;
    final end = _onEnd;
    String? targetName;
    for (final p in ref.watch(programListProvider).value ?? const <ProgramSummary>[]) {
      if (p.id == end.programId) targetName = p.name;
    }
    return Column(
      key: const Key('editor-period'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.edPeriod, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_hasPhases) ...[
          Text(l.edPhasesTitle, style: theme.textTheme.titleSmall),
          Text(l.edPhasesReadOnly, key: const Key('editor-phases-note'), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
          const SizedBox(height: 4),
          for (var i = 0; i < phases.length; i++)
            Text(l.edPhaseLine(i + 1, phases[i].name, phases[i].weeks), key: Key('editor-phase-${phases[i].key}')),
          const SizedBox(height: 12),
        ] else ...[
          SegmentedButton<bool>(
            key: const Key('editor-period-mode'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(l.edPeriodContinue)),
              ButtonSegment(value: true, label: Text(l.edPeriodWeeks)),
            ],
            selected: {_hasDuration},
            onSelectionChanged: (s) => _setMode(s.first),
          ),
          if (_hasDuration) ...[
            const SizedBox(height: 12),
            MapNumField(
              key: const Key('editor-durationWeeks'),
              map: json,
              field: 'durationWeeks',
              label: l.edDurationWeeks,
              helper: l.edDurationWeeksHelp,
              integer: true,
              errorText: widget.durationError,
              onChanged: widget.onChanged,
            ),
          ],
        ],
        if (hasEnd) ...[
          const SizedBox(height: 12),
          Text(l.edOnEndTitle, style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<OnEndType>(
            key: const Key('editor-onend'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: OnEndType.REPEAT, label: Text(l.edOnEndRepeat, textAlign: TextAlign.center, maxLines: 2)),
              ButtonSegment(value: OnEndType.FINISH, label: Text(l.edOnEndFinish, textAlign: TextAlign.center, maxLines: 2)),
              ButtonSegment(value: OnEndType.NEXT_PROGRAM, label: Text(l.edOnEndNext, textAlign: TextAlign.center, maxLines: 2)),
            ],
            selected: {end.type},
            onSelectionChanged: (s) {
              final t = s.first;
              if (t == OnEndType.NEXT_PROGRAM) {
                _setOnEnd(OnEnd(t, programId: end.programId, carryTm: end.carryTm));
                if (end.programId == null) _pick(end);
              } else {
                _setOnEnd(OnEnd(t));
              }
            },
          ),
          if (end.type == OnEndType.NEXT_PROGRAM) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    targetName ?? l.edOnEndNextUnset,
                    key: const Key('editor-onend-target'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  key: const Key('editor-onend-pick'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => _pick(end),
                  child: Text(l.edOnEndPick),
                ),
              ],
            ),
            SwitchListTile(
              key: const Key('editor-onend-carry'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.edOnEndCarry),
              value: end.carryTm,
              onChanged: (v) => _setOnEnd(OnEnd(OnEndType.NEXT_PROGRAM, programId: end.programId, carryTm: v)),
            ),
          ],
          if (widget.onEndError != null) Text(widget.onEndError!, style: TextStyle(color: c.fail)),
        ],
      ],
    );
  }
}
