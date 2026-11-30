// 무게·횟수 입력 칸 + 즉시 가감 버튼(QuickStepButtons). 단위 선택 없이 칸 아래에
// 무게는 −5 −1 −0.5 / +0.5 +1 +5, 횟수는 −5 −1 / +1 +5 를 바로 눌러 가감한다.
// 버튼 키는 [stepKey]로 만든다(코드는 quick_step.dart 참고): 예) `weight-p5-<setId>`.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/dto.dart';
import '../units.dart';
import 'quick_step.dart';

/// [text]의 무게(표시 단위)에 [delta]를 더한 새 입력 문구. 빈 칸은 0으로 본다.
/// [allowNegative]가 아니면 0 아래로 내려가지 않는다. 표시는 [Units.format]처럼 불필요한 0을 뗀다.
String stepWeightText(String text, double delta, WeightUnit unit, {bool allowNegative = false}) {
  final cur = double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
  var v = ((cur + delta) * 100).roundToDouble() / 100;
  if (!allowNegative && v < 0) v = 0;
  return Units.format(Units.fromDisplay(v, unit), unit, withUnit: false);
}

/// [text]의 횟수에 [delta]를 더한 새 문구(정수, 0 아래로 내려가지 않음). 빈 칸은 0.
String stepRepsText(String text, double delta) {
  final cur = double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
  final v = (cur + delta).round();
  return (v < 0 ? 0 : v).toString();
}

void _setText(TextEditingController c, String t) =>
    c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));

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
    onStep: (delta) {
      if (onStep != null) {
        onStep!(delta);
        return;
      }
      final t = stepWeightText(controller.text, delta, unit, allowNegative: allowNegative);
      _setText(controller, t);
      onChanged?.call(t);
    },
  );
}

/// 횟수 칸의 가감 버튼만.
class RepsStepButtons extends StatelessWidget {
  const RepsStepButtons({super.key, required this.controller, this.stepKey, this.onChanged, this.big = false});

  final TextEditingController controller;
  final Key? Function(String code)? stepKey;
  final ValueChanged<String>? onChanged;
  final bool big;

  @override
  Widget build(BuildContext context) => QuickStepButtons(
    steps: kRepsQuickSteps,
    keyOf: stepKey,
    big: big,
    onStep: (delta) {
      final t = stepRepsText(controller.text, delta);
      _setText(controller, t);
      onChanged?.call(t);
    },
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
  final TextAlign textAlign;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      keyboardType: TextInputType.numberWithOptions(decimal: true, signed: allowNegative),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(allowNegative ? r'[-0-9.,]' : r'[0-9.,]'))],
      textAlign: textAlign,
      style: style,
      onChanged: onChanged,
      decoration: decoration,
    );
    if (!showButtons) return field;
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
    this.style,
  });

  final TextEditingController controller;
  final Key? fieldKey;
  final Key? Function(String code)? stepKey;
  final InputDecoration decoration;
  final ValueChanged<String>? onChanged;
  final bool big;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      TextField(
        key: fieldKey,
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.center,
        style: style,
        onChanged: onChanged,
        decoration: decoration,
      ),
      const SizedBox(height: 4),
      RepsStepButtons(controller: controller, stepKey: stepKey, onChanged: onChanged, big: big),
    ],
  );
}
