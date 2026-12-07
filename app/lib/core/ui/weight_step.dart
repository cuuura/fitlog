// 무게·횟수 입력 칸 + 즉시 가감 버튼(QuickStepButtons). 단위 선택 없이 칸 아래에
// 무게는 −5 −1 −0.5 / +0.5 +1 +5, 횟수는 −5 −1 / +1 +5 를 바로 눌러 가감한다.
// 버튼 키는 [stepKey]로 만든다(코드는 quick_step.dart 참고): 예) `weight-p5-<setId>`.
// `centered`를 켜면 한 줄: −큰값…−작은값 · 입력칸 · +작은값…+큰값 (세트 시트용, 칸이 버튼 한가운데).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/dto.dart';
import '../units.dart';
import 'quick_step.dart';

/// [text]의 무게(표시 단위)에 [delta]를 더한 새 입력 문구. 빈 칸은 0으로 본다.
/// [allowNegative]가 아니면 0 아래로 내려가지 않는다. 표시는 [Units.format]처럼 불필요한 0을 뗀다.
String stepWeightText(
  String text,
  double delta,
  WeightUnit unit, {
  bool allowNegative = false,
}) {
  final cur = double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
  var v = ((cur + delta) * 100).roundToDouble() / 100;
  if (!allowNegative && v < 0) v = 0;
  return Units.format(Units.fromDisplay(v, unit), unit, withUnit: false);
}

/// [text]의 횟수에 [delta]를 더한 새 문구(정수, 0 아래로 내려가지 않음). 빈 칸은 0.
String stepRepsText(String text, double delta, {int? emptyBase}) {
  final cur = double.tryParse(text.trim().replaceAll(',', '.')) ?? (emptyBase ?? 0);
  final v = (cur + delta).round();
  return (v < 0 ? 0 : v).toString();
}

void _setText(TextEditingController c, String t) => c.value = TextEditingValue(
  text: t,
  selection: TextSelection.collapsed(offset: t.length),
);

/// 가운데 입력칸 한 줄: −버튼(큰 값부터) · [field] · +버튼(작은 값부터).
/// 버튼은 각각 Expanded(높이 48, 글자는 FittedBox로 줄임)라 320dp·글자 1.3배에서도 넘치지 않는다.
class _CenteredStepRow extends StatelessWidget {
  const _CenteredStepRow({
    required this.steps,
    required this.field,
    required this.onStep,
    this.keyOf,
    this.fieldFlex = 5,
  });

  final List<double> steps;
  final Widget field;
  final void Function(double delta) onStep;
  final Key? Function(String code)? keyOf;

  /// 버튼 하나가 flex 2일 때 입력칸의 flex(폭 약 25~30%가 되게 고른다).
  final int fieldFlex;

  Widget _button(double size, {required bool minus}) => Expanded(
    flex: 2,
    child: OutlinedButton(
      key: keyOf?.call(quickStepCode(size, minus: minus)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () => onStep(minus ? -size : size),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${minus ? '−' : '+'}${quickStepNum(size)}',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sorted = [...steps]..sort();
    final kids = <Widget>[
      for (final s in sorted.reversed) _button(s, minus: true),
      Expanded(flex: fieldFlex, child: field),
      for (final s in sorted) _button(s, minus: false),
    ];
    return Row(
      children: [
        for (var i = 0; i < kids.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          kids[i],
        ],
      ],
    );
  }
}

void _stepWeight(
  TextEditingController c,
  WeightUnit unit,
  double delta,
  ValueChanged<String>? onChanged,
  void Function(double delta)? onStep,
  bool allowNegative,
) {
  if (onStep != null) {
    onStep(delta);
    return;
  }
  final t = stepWeightText(c.text, delta, unit, allowNegative: allowNegative);
  _setText(c, t);
  onChanged?.call(t);
}

void _stepReps(
  TextEditingController c,
  double delta,
  ValueChanged<String>? onChanged, {
  int? emptyBase,
}) {
  final t = stepRepsText(c.text, delta, emptyBase: emptyBase);
  _setText(c, t);
  onChanged?.call(t);
}

/// 가운데 배치용 칸 모양: 좁은 칸에 맞게 안쪽 여백을 줄이고 단위를 뒤에 붙인다.
InputDecoration _centeredDecoration(InputDecoration d, {String? suffix}) =>
    d.copyWith(
      isDense: true,
      suffixText: d.suffixText ?? suffix,
      contentPadding:
          d.contentPadding ??
          const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
    );

/// 무게 칸의 가감 버튼만(칸을 따로 배치할 때). 누르면 [controller]를 바꾸고 [onChanged]를 부른다.
class WeightStepButtons extends StatelessWidget {
  const WeightStepButtons({
    super.key,
    required this.controller,
    required this.unit,
    this.stepKey,
    this.onChanged,
    this.onStep,
    this.allowNegative = false,
    this.big = false,
  });

  final TextEditingController controller;
  final WeightUnit unit;
  final Key? Function(String code)? stepKey;
  final ValueChanged<String>? onChanged;

  /// 있으면 기본 동작 대신 이것을 부른다(부호 있는 표시 단위 변화량).
  final void Function(double delta)? onStep;
  final bool allowNegative, big;

  @override
  Widget build(BuildContext context) => QuickStepButtons(
    steps: kWeightQuickSteps,
    keyOf: stepKey,
    big: big,
    onStep: (delta) =>
        _stepWeight(controller, unit, delta, onChanged, onStep, allowNegative),
  );
}

/// 횟수 칸의 가감 버튼만.
class RepsStepButtons extends StatelessWidget {
  const RepsStepButtons({
    super.key,
    required this.controller,
    this.stepKey,
    this.onChanged,
    this.big = false,
    this.emptyBase,
  });

  final TextEditingController controller;
  final Key? Function(String code)? stepKey;
  final ValueChanged<String>? onChanged;
  final bool big;

  /// 칸이 비어 있을 때 가감을 시작할 값(목표 횟수의 아래 끝). 없으면 0.
  final int? emptyBase;

  @override
  Widget build(BuildContext context) => QuickStepButtons(
    steps: kRepsQuickSteps,
    keyOf: stepKey,
    big: big,
    onStep: (delta) => _stepReps(controller, delta, onChanged, emptyBase: emptyBase),
  );
}

/// 무게 입력 칸(값은 사용자 표시 단위) + 아래 즉시 가감 버튼. [showButtons]를 끄면 칸만.
class WeightStepField extends StatelessWidget {
  const WeightStepField({
    super.key,
    required this.controller,
    required this.unit,
    this.fieldKey,
    this.stepKey,
    this.decoration = const InputDecoration(),
    this.focusNode,
    this.onChanged,
    this.onStep,
    this.allowNegative = false,
    this.big = false,
    this.autofocus = false,
    this.showButtons = true,
    this.centered = false,
    this.textAlign = TextAlign.center,
    this.style,
  });

  final TextEditingController controller;

  /// 입력값의 표시 단위(kg/lb). 호출하는 화면이 정한다.
  final WeightUnit unit;

  /// 안쪽 TextField의 키.
  final Key? fieldKey;

  /// 버튼 키 만들기(코드 m5 m1 m0.5 p0.5 p1 p5).
  final Key? Function(String code)? stepKey;
  final InputDecoration decoration;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final void Function(double delta)? onStep;
  final bool allowNegative, big, autofocus, showButtons;

  /// true면 칸을 −/+ 버튼 한가운데 한 줄로 둔다(단위 글자는 칸 뒤에 붙는다).
  final bool centered;
  final TextAlign textAlign;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      keyboardType: TextInputType.numberWithOptions(
        decimal: true,
        signed: allowNegative,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          RegExp(allowNegative ? r'[-0-9.,]' : r'[0-9.,]'),
        ),
      ],
      textAlign: textAlign,
      style: style,
      onChanged: onChanged,
      decoration: centered
          ? _centeredDecoration(
              decoration,
              suffix:
                  decoration.suffixText ??
                  (unit == WeightUnit.KG ? 'kg' : 'lb'),
            )
          : decoration,
    );
    if (!showButtons) return field;
    if (centered) {
      return _CenteredStepRow(
        steps: kWeightQuickSteps,
        field: field,
        keyOf: stepKey,
        onStep: (delta) => _stepWeight(
          controller,
          unit,
          delta,
          onChanged,
          onStep,
          allowNegative,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        const SizedBox(height: 4),
        WeightStepButtons(
          controller: controller,
          unit: unit,
          stepKey: stepKey,
          onChanged: onChanged,
          onStep: onStep,
          allowNegative: allowNegative,
          big: big,
        ),
      ],
    );
  }
}

/// 횟수 입력 칸(정수) + 아래 즉시 가감 버튼.
class RepsStepField extends StatelessWidget {
  const RepsStepField({
    super.key,
    required this.controller,
    this.fieldKey,
    this.stepKey,
    this.decoration = const InputDecoration(),
    this.onChanged,
    this.big = false,
    this.centered = false,
    this.style,
  });

  final TextEditingController controller;
  final Key? fieldKey;
  final Key? Function(String code)? stepKey;
  final InputDecoration decoration;
  final ValueChanged<String>? onChanged;
  final bool big;

  /// true면 칸을 −/+ 버튼 한가운데 한 줄로 둔다. 단위 글자는 [decoration]의 suffixText로 준다.
  final bool centered;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      style: style,
      onChanged: onChanged,
      decoration: centered ? _centeredDecoration(decoration) : decoration,
    );
    if (centered) {
      return _CenteredStepRow(
        steps: kRepsQuickSteps,
        field: field,
        keyOf: stepKey,
        fieldFlex: 3,
        onStep: (delta) => _stepReps(controller, delta, onChanged),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        const SizedBox(height: 4),
        RepsStepButtons(
          controller: controller,
          stepKey: stepKey,
          onChanged: onChanged,
          big: big,
        ),
      ],
    );
  }
}

/// 가운데 배치 칸([WeightStepField]·[RepsStepField]의 `centered`)에 라벨·도움말·오류 글을 붙이는 틀.
/// 칸이 좁아 InputDecoration의 라벨·오류 글을 쓰면 잘리므로 칸 위·아래 Text로 둔다.
class LabeledStepField extends StatelessWidget {
  const LabeledStepField({
    super.key,
    required this.label,
    required this.child,
    this.helper,
    this.error,
  });

  final String label;
  final Widget child;
  final String? helper, error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        child,
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          )
        else if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              helper!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
