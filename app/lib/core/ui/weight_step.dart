// 무게 ± 가감 단위(0.5 · 1 · 5). 설정 단위(kg/lb) 숫자 기준이며 모든 무게 칸이 하나를 공유한다.
// 기기에만 저장한다(shared_preferences, 서버 설정과 무관).
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import '../units.dart';

/// 고를 수 있는 가감 단위(표시 단위 숫자).
const List<double> kWeightSteps = [0.5, 1, 5];
const double kDefaultWeightStep = 5;
const weightStepPrefsKey = 'weight.step';

String _stepText(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

class WeightStepController extends Notifier<double> {
  int _rev = 0;

  @override
  double build() {
    Future.microtask(_load);
    return kDefaultWeightStep;
  }

  Future<void> _load() async {
    final rev = _rev;
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getDouble(weightStepPrefsKey);
      if (v == null || !ref.mounted || rev != _rev || !kWeightSteps.contains(v)) return;
      state = v;
    } catch (_) {}
  }

  Future<void> set(double step) async {
    if (!kWeightSteps.contains(step)) return;
    _rev++;
    state = step;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(weightStepPrefsKey, step);
    } catch (_) {}
  }
}

final weightStepProvider = NotifierProvider<WeightStepController, double>(WeightStepController.new);

/// [text]의 무게(표시 단위)에 [delta]를 더한 새 입력 문구. 빈 칸은 0으로 본다.
/// [allowNegative]가 아니면 0 아래로 내려가지 않는다. 표시는 [Units.format]처럼 불필요한 0을 뗀다.
String stepWeightText(String text, double delta, WeightUnit unit, {bool allowNegative = false}) {
  final cur = double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
  var v = ((cur + delta) * 100).roundToDouble() / 100;
  if (!allowNegative && v < 0) v = 0;
  return Units.format(Units.fromDisplay(v, unit), unit, withUnit: false);
}

/// 가감 단위 고르기: "가감 단위 (kg)  [0.5] [1] [5]". 한 화면에 한 번만 두고 무게 칸들이 같이 쓴다.
class WeightStepSelector extends ConsumerWidget {
  const WeightStepSelector({super.key, required this.unit});

  /// 이 칸들이 쓰는 표시 단위(kg/lb). 칸마다 단위가 섞여 있으면 null(라벨에 "kg/lb").
  final WeightUnit? unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final step = ref.watch(weightStepProvider);
    final unitName = unit == null ? 'kg/lb' : (unit == WeightUnit.KG ? 'kg' : 'lb');
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(l.weightStepLabel(unitName), style: Theme.of(context).textTheme.labelMedium),
        for (final s in kWeightSteps)
          Semantics(
            label: l.weightStepOption(_stepText(s), unitName),
            excludeSemantics: true,
            child: ChoiceChip(
              key: Key('weight-step-${_stepText(s)}'),
              visualDensity: VisualDensity.compact,
              label: Text(_stepText(s)),
              selected: step == s,
              onSelected: (_) => ref.read(weightStepProvider.notifier).set(s),
            ),
          ),
      ],
    );
  }
}

/// 무게 입력 칸: 양쪽에 − / + 버튼, 값은 사용자 표시 단위. 아래에 가감 단위 선택([showSelector]).
/// 한 화면에 칸이 여럿이면 [showSelector]를 끄고 [WeightStepSelector]를 따로 한 번 둔다.
class WeightStepField extends ConsumerWidget {
  const WeightStepField({
    super.key,
    required this.controller,
    required this.unit,
    this.fieldKey,
    this.minusKey,
    this.plusKey,
    this.decoration = const InputDecoration(),
    this.focusNode,
    this.onChanged,
    this.onStep,
    this.allowNegative = false,
    this.big = false,
    this.compact = false,
    this.autofocus = false,
    this.showSelector = true,
    this.textAlign = TextAlign.center,
    this.style,
    this.minusTooltip,
    this.plusTooltip,
  });

  final TextEditingController controller;

  /// 입력값의 표시 단위(kg/lb). 호출하는 화면이 정한다.
  final WeightUnit unit;
  /// 안쪽 TextField, − 버튼, + 버튼의 키(테스트·위치 찾기용).
  final Key? fieldKey, minusKey, plusKey;

  /// 라벨·오류 등. prefix/suffix 아이콘은 이 위젯이 채운다.
  final InputDecoration decoration;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;

  /// 있으면 기본 가감 동작 대신 이것을 부른다(부호 있는 표시 단위 변화량).
  final void Function(double delta)? onStep;
  final bool allowNegative, big, compact, autofocus, showSelector;
  final TextAlign textAlign;
  final TextStyle? style;
  final String? minusTooltip, plusTooltip;

  void _press(WidgetRef ref, double sign) {
    final delta = sign * ref.read(weightStepProvider);
    if (onStep != null) {
      onStep!(delta);
      return;
    }
    final t = stepWeightText(controller.text, delta, unit, allowNegative: allowNegative);
    controller.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    onChanged?.call(t);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final iconSize = big ? 24.0 : 20.0;
    final box = compact ? 36.0 : 48.0;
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
      decoration: decoration.copyWith(
        prefixIcon: IconButton(
          key: minusKey,
          visualDensity: compact ? VisualDensity.compact : null,
          tooltip: minusTooltip ?? l.qaStepDecrease,
          icon: Icon(Icons.remove, size: iconSize),
          onPressed: () => _press(ref, -1),
        ),
        suffixIcon: IconButton(
          key: plusKey,
          visualDensity: compact ? VisualDensity.compact : null,
          tooltip: plusTooltip ?? l.qaStepIncrease,
          icon: Icon(Icons.add, size: iconSize),
          onPressed: () => _press(ref, 1),
        ),
        prefixIconConstraints: BoxConstraints(minWidth: box, minHeight: box),
        suffixIconConstraints: BoxConstraints(minWidth: box, minHeight: box),
      ),
    );
    if (!showSelector) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [field, const SizedBox(height: 4), WeightStepSelector(unit: unit)],
    );
  }
}
