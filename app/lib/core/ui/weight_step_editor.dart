// 중량 단계 편집기(단위 / 구간 / 목록 + 미리보기·오류). 종목별 시트(weight_step_sheet.dart)와 기구 시트가 함께 쓴다.
// 키: `ws-mode-step|segments|list`, `ws-step`, `ws-min`, `ws-max`, `ws-seg-{from|to|step}-<i>`, `ws-seg-remove-<i>`,
// `ws-seg-add`, `ws-values`, `ws-preview`, `ws-errors`.
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../theme.dart';
import '../units.dart';
import '../weight_steps.dart';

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

/// 편집기의 입력 상태. 쓰는 쪽이 만들고 dispose 한다. 바뀔 때마다 알린다.
class WeightStepEditorController extends ChangeNotifier {
  WeightStepEditorController({WeightStepProfile? initial, required this.unit}) : mode = initial?.mode ?? WeightStepMode.STEP {
    final p = initial;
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
      c.addListener(notifyListeners);
    }
    for (final s in _segs) {
      _listen(s);
    }
  }

  WeightUnit unit;
  WeightStepMode mode;
  final _step = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();
  final _values = TextEditingController();
  final List<_SegCtrl> _segs = [];

  void _listen(_SegCtrl s) {
    s.from.addListener(notifyListeners);
    s.to.addListener(notifyListeners);
    s.step.addListener(notifyListeners);
  }

  void setMode(WeightStepMode m) {
    mode = m;
    notifyListeners();
  }

  void addSegment() {
    final s = _SegCtrl();
    _listen(s);
    _segs.add(s);
    notifyListeners();
  }

  void removeSegment(int i) {
    _segs.removeAt(i).dispose();
    notifyListeners();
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

  WeightStepDraft draft() {
    final step = _parse(_step.text);
    final min = _parse(_min.text);
    final max = _parse(_max.text);
    var bad = false;
    switch (mode) {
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
      unit: unit,
      mode: mode,
      step: step.value,
      min: min.value,
      max: max.value,
      segments: segs,
      values: vals,
      // 목록 모드의 글자 오류는 값 개수 오류와 따로 알린다.
      bad: bad || (mode == WeightStepMode.LIST && valsBad),
    );
  }

  List<WeightStepIssue> issues() => validateWeightStep(draft());

  /// 검증을 통과하면 프로필, 아니면 null.
  WeightStepProfile? profileOrNull() {
    final d = draft();
    return validateWeightStep(d).isEmpty ? d.toProfile() : null;
  }
}

/// 검증 오류의 화면 문구.
String weightStepIssueMessage(AppLocalizations l, WeightStepIssue i, WeightStepMode mode) {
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
  if (mode == WeightStepMode.SEGMENTS && i.index != null) return l.weightStepErrSegPrefix(i.index! + 1, base);
  return base;
}

class WeightStepEditor extends StatelessWidget {
  const WeightStepEditor({super.key, required this.controller, this.showErrors = false});
  final WeightStepEditorController controller;
  final bool showErrors;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: controller, builder: (context, _) => _build(context));
  }

  Widget _num(Key key, TextEditingController c, String label) => TextField(
    key: key,
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, suffixText: Units.unitName(controller.unit), isDense: true),
  );

  Widget _build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final fail = AppColors.of(context).fail;
    final c = controller;
    final draft = c.draft();
    final issues = validateWeightStep(draft);
    final preview = issues.isEmpty ? weightStepPreview(draft.toProfile()) : '';
    final unit = Units.unitName(c.unit);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          selected: {c.mode},
          onSelectionChanged: (s) => c.setMode(s.first),
        ),
        const SizedBox(height: 12),
        if (c.mode == WeightStepMode.STEP) _num(const Key('ws-step'), c._step, l.weightStepStepLabel),
        if (c.mode == WeightStepMode.SEGMENTS) ...[
          for (var i = 0; i < c._segs.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _num(Key('ws-seg-from-$i'), c._segs[i].from, l.weightStepSegFrom)),
                  const SizedBox(width: 8),
                  Expanded(child: _num(Key('ws-seg-to-$i'), c._segs[i].to, l.weightStepSegTo)),
                  const SizedBox(width: 8),
                  Expanded(child: _num(Key('ws-seg-step-$i'), c._segs[i].step, l.weightStepSegStep)),
                  IconButton(
                    key: Key('ws-seg-remove-$i'),
                    tooltip: l.weightStepSegRemove,
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: c._segs.length > 1 ? () => c.removeSegment(i) : null,
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('ws-seg-add'),
              icon: const Icon(Icons.add),
              label: Text(l.weightStepSegAdd),
              onPressed: c._segs.length >= weightStepMaxSegments ? null : c.addSegment,
            ),
          ),
        ],
        if (c.mode == WeightStepMode.LIST)
          TextField(
            key: const Key('ws-values'),
            controller: c._values,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l.weightStepValuesLabel,
              suffixText: unit,
              helperText: l.weightStepValuesCount(draft.values.length, weightStepMaxValues),
              isDense: true,
            ),
          ),
        if (c.mode != WeightStepMode.LIST) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _num(const Key('ws-min'), c._min, l.weightStepMinLabel)),
              const SizedBox(width: 8),
              Expanded(child: _num(const Key('ws-max'), c._max, l.weightStepMaxLabel)),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.weightStepPreviewLabel, style: text.labelMedium),
            const SizedBox(height: 4),
            Text(
              preview.isEmpty ? l.weightStepPreviewEmpty : '$preview $unit',
              key: const Key('ws-preview'),
              style: preview.isEmpty ? text.bodySmall : text.bodyMedium,
            ),
          ],
        ),
        if (showErrors && issues.isNotEmpty)
          Column(
            key: const Key('ws-errors'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final i in issues) Text(weightStepIssueMessage(l, i, c.mode), style: text.bodySmall?.copyWith(color: fail)),
            ],
          ),
      ],
    );
  }
}
