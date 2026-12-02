// 중량 단계 시트: 종목마다 실제로 고를 수 있는 무게를 정한다(단위 / 구간 / 목록).
// showFormSheet 기반. 숫자는 그 종목의 표시 단위(이미 프로필이 있으면 프로필 단위)로 입력하고,
// 저장은 설정 merge-patch exerciseWeightSteps(settingsProvider.setExerciseWeightStep).
// 키: `ws-mode-step|segments|list`, `ws-step`, `ws-min`, `ws-max`, `ws-seg-{from|to|step}-<i>`, `ws-seg-remove-<i>`,
// `ws-seg-add`, `ws-values`, `ws-preview`, `ws-errors`, `ws-clear`, 저장은 `sheet-submit`.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../settings/settings_controller.dart';
import '../theme.dart';
import '../units.dart';
import '../weight_steps.dart';
import 'form_sheet.dart';

/// 종목의 중량 단계 시트를 연다. 저장·지우기가 끝나면 true로 닫힌다.
Future<bool?> showWeightStepSheet(BuildContext context, {required String exerciseId, required String exerciseName}) {
  return showFormSheet<bool>(context, builder: (_) => WeightStepSheet(exerciseId: exerciseId, exerciseName: exerciseName));
}

class _SegCtrl {
  _SegCtrl({String from = '', String to = '', String step = ''})
    : from = TextEditingController(text: from),
      to = TextEditingController(text: to),
      step = TextEditingController(text: step);
  final TextEditingController from;
  final TextEditingController to;
  final TextEditingController step;
  void dispose() {
    from.dispose();
    to.dispose();
    step.dispose();
  }
}

/// 빈 칸은 null, 숫자가 아니면 bad.
({double? value, bool bad}) _parse(String text) {
  final t = text.trim();
  if (t.isEmpty) return (value: null, bad: false);
  final v = double.tryParse(t);
  return (value: v, bad: v == null);
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

class WeightStepSheet extends ConsumerStatefulWidget {
  const WeightStepSheet({super.key, required this.exerciseId, required this.exerciseName});
  final String exerciseId;
  final String exerciseName;

  @override
  ConsumerState<WeightStepSheet> createState() => _WeightStepSheetState();
}

class _WeightStepSheetState extends ConsumerState<WeightStepSheet> {
  late final WeightStepProfile? _existing;
  late WeightStepMode _mode;
  late final WeightUnit _unit;
  final _step = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();
  final _values = TextEditingController();
  final List<_SegCtrl> _segs = [];
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _existing = ref.read(settingsProvider).exerciseWeightSteps[widget.exerciseId];
    final p = _existing;
    _unit = p?.unit ?? ref.read(exerciseUnitProvider(widget.exerciseId));
    _mode = p?.mode ?? WeightStepMode.STEP;
    if (p != null) {
      if (p.step != null) _step.text = _fmt(p.step!);
      if (p.min != null) _min.text = _fmt(p.min!);
      if (p.max != null) _max.text = _fmt(p.max!);
      for (final s in p.segments) {
        _segs.add(_SegCtrl(from: _fmt(s.from), to: _fmt(s.to), step: _fmt(s.step)));
      }
      _values.text = p.values.map(_fmt).join(', ');
    }
    if (_segs.isEmpty) _segs.add(_SegCtrl());
    for (final c in [_step, _min, _max, _values]) {
      c.addListener(_changed);
    }
    for (final s in _segs) {
      _listen(s);
    }
  }

  void _listen(_SegCtrl s) {
    s.from.addListener(_changed);
    s.to.addListener(_changed);
    s.step.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_step, _min, _max, _values]) {
      c.dispose();
    }
    for (final s in _segs) {
      s.dispose();
    }
    super.dispose();
  }

  WeightStepDraft _draft() {
    final step = _parse(_step.text);
    final min = _parse(_min.text);
    final max = _parse(_max.text);
    var bad = false;
    switch (_mode) {
      case WeightStepMode.STEP:
        bad = step.bad || min.bad || max.bad;
      case WeightStepMode.SEGMENTS:
        bad = min.bad || max.bad;
      case WeightStepMode.LIST:
        break;
    }
    final vals = <double>[];
    var valsBad = false;
    for (final tok in _values.text.split(RegExp(r'[,;\s]+'))) {
      if (tok.isEmpty) continue;
      final v = double.tryParse(tok);
      if (v == null) {
        valsBad = true;
      } else {
        vals.add(v);
      }
    }
    final segs = [
      for (final s in _segs)
        () {
          final f = _parse(s.from.text), t = _parse(s.to.text), st = _parse(s.step.text);
          return WeightStepSegmentDraft(from: f.value, to: t.value, step: st.value, bad: f.bad || t.bad || st.bad);
        }(),
    ];
    return WeightStepDraft(
      unit: _unit,
      mode: _mode,
      step: step.value,
      min: min.value,
      max: max.value,
      segments: segs,
      values: vals,
      // 목록 모드의 글자 오류는 값 개수 오류와 따로 알린다.
      bad: bad || (_mode == WeightStepMode.LIST && valsBad),
    );
  }

  String _message(AppLocalizations l, WeightStepIssue i) {
    final base = switch (i.code) {
      WeightStepIssueCode.number => l.weightStepErrNumber,
      WeightStepIssueCode.range => l.weightStepErrRange,
      WeightStepIssueCode.stepPositive => l.weightStepErrStepPositive,
      WeightStepIssueCode.minMax => l.weightStepErrMinMax,
      WeightStepIssueCode.segmentCount => l.weightStepErrSegCount,
      WeightStepIssueCode.segmentFromTo => l.weightStepErrSegFromTo,
      WeightStepIssueCode.segmentOrder => l.weightStepErrSegOrder,
      WeightStepIssueCode.valueCount => l.weightStepErrValueCount,
      WeightStepIssueCode.valuePositive => l.weightStepErrValuePositive,
    };
    if (_mode == WeightStepMode.SEGMENTS && i.index != null) return l.weightStepErrSegPrefix(i.index! + 1, base);
    return base;
  }

  Future<bool?> _save() async {
    final d = _draft();
    if (validateWeightStep(d).isNotEmpty) {
      setState(() => _showErrors = true);
      return null;
    }
    await ref.read(settingsProvider.notifier).setExerciseWeightStep(widget.exerciseId, d.toProfile());
    return true;
  }

  Future<void> _clear() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final msg = AppLocalizations.of(context).weightStepSaveFailed;
    try {
      await ref.read(settingsProvider.notifier).setExerciseWeightStep(widget.exerciseId, null);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
    nav.pop(true);
  }

  Widget _num(Key key, TextEditingController c, String label) => TextField(
    key: key,
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, suffixText: Units.unitName(_unit), isDense: true),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final fail = AppColors.of(context).fail;
    final draft = _draft();
    final issues = validateWeightStep(draft);
    final preview = issues.isEmpty ? weightStepPreview(draft.toProfile()) : '';

    return FormSheet<bool>(
      title: l.weightStepTitle,
      submitLabel: l.commonSave,
      onSubmit: _save,
      failureMessage: (_) => l.weightStepSaveFailed,
      children: [
        Text(widget.exerciseName, style: text.titleMedium),
        Text(l.weightStepHint, style: text.bodySmall),
        SegmentedButton<WeightStepMode>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: WeightStepMode.STEP,
              label: Text(l.weightStepModeStep, key: const Key('ws-mode-step')),
            ),
            ButtonSegment(
              value: WeightStepMode.SEGMENTS,
              label: Text(l.weightStepModeSegments, key: const Key('ws-mode-segments')),
            ),
            ButtonSegment(
              value: WeightStepMode.LIST,
              label: Text(l.weightStepModeList, key: const Key('ws-mode-list')),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        if (_mode == WeightStepMode.STEP) _num(const Key('ws-step'), _step, l.weightStepStepLabel),
        if (_mode == WeightStepMode.SEGMENTS) ...[
          for (var i = 0; i < _segs.length; i++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _num(Key('ws-seg-from-$i'), _segs[i].from, l.weightStepSegFrom)),
                const SizedBox(width: 8),
                Expanded(child: _num(Key('ws-seg-to-$i'), _segs[i].to, l.weightStepSegTo)),
                const SizedBox(width: 8),
                Expanded(child: _num(Key('ws-seg-step-$i'), _segs[i].step, l.weightStepSegStep)),
                IconButton(
                  key: Key('ws-seg-remove-$i'),
                  tooltip: l.weightStepSegRemove,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _segs.length > 1
                      ? () => setState(() {
                          _segs.removeAt(i).dispose();
                        })
                      : null,
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('ws-seg-add'),
              icon: const Icon(Icons.add),
              label: Text(l.weightStepSegAdd),
              onPressed: _segs.length >= weightStepMaxSegments
                  ? null
                  : () => setState(() {
                      final s = _SegCtrl();
                      _listen(s);
                      _segs.add(s);
                    }),
            ),
          ),
        ],
        if (_mode == WeightStepMode.LIST)
          TextField(
            key: const Key('ws-values'),
            controller: _values,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l.weightStepValuesLabel,
              suffixText: Units.unitName(_unit),
              helperText: l.weightStepValuesCount(draft.values.length, weightStepMaxValues),
              isDense: true,
            ),
          ),
        if (_mode != WeightStepMode.LIST)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _num(const Key('ws-min'), _min, l.weightStepMinLabel)),
              const SizedBox(width: 8),
              Expanded(child: _num(const Key('ws-max'), _max, l.weightStepMaxLabel)),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.weightStepPreviewLabel, style: text.labelMedium),
            const SizedBox(height: 4),
            Text(
              preview.isEmpty ? l.weightStepPreviewEmpty : '$preview ${Units.unitName(_unit)}',
              key: const Key('ws-preview'),
              style: preview.isEmpty ? text.bodySmall : text.bodyMedium,
            ),
          ],
        ),
        if (_showErrors && issues.isNotEmpty)
          Column(
            key: const Key('ws-errors'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final i in issues) Text(_message(l, i), style: text.bodySmall?.copyWith(color: fail)),
            ],
          ),
        if (_existing != null)
          OutlinedButton(
            key: const Key('ws-clear'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: _clear,
            child: Text(l.weightStepClear),
          ),
      ],
    );
  }
}
