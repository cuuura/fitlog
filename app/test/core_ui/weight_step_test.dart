import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/weight_step.dart';
import 'package:fitlog/core/units.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixed_providers.dart';
import 'harness.dart';

Future<ProviderContainer> pump(WidgetTester t, WeightUnit unit, TextEditingController c, {bool signed = false}) async {
  final container = ProviderContainer(overrides: [settingsProvider.overrideWith(() => FixedSettings(Settings(weightUnit: unit)))]);
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: host(
        Scaffold(
          body: WeightStepField(
            fieldKey: const Key('f'),
            minusKey: const Key('minus'),
            plusKey: const Key('plus'),
            controller: c,
            unit: unit,
            allowNegative: signed,
            decoration: const InputDecoration(labelText: '무게'),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('stepWeightText: 0 아래로 내려가지 않고 0을 뗀다', () {
    expect(stepWeightText('', 5, WeightUnit.KG), '5');
    expect(stepWeightText('0.5', -1, WeightUnit.KG), '0');
    expect(stepWeightText('100', 0.5, WeightUnit.KG), '100.5');
    expect(stepWeightText('100,5', 0.5, WeightUnit.KG), '101');
    expect(stepWeightText('135', -5, WeightUnit.LB), '130');
    expect(stepWeightText('135', 0.5, WeightUnit.LB), '135.5');
    expect(stepWeightText('2', -5, WeightUnit.LB), '0');
    expect(stepWeightText('2', -5, WeightUnit.KG, allowNegative: true), '-3');
  });

  test('Units.roundPlate: kg 2.5, lb 5 배수', () {
    expect(Units.roundPlate(61.3, WeightUnit.KG), 62.5);
    expect(Units.roundPlate(61.2, WeightUnit.KG), 60);
    expect(Units.roundPlate(61.0, WeightUnit.LB), Units.fromDisplay(135, WeightUnit.LB));
    expect(Units.format(Units.roundPlate(63, WeightUnit.LB), WeightUnit.LB, withUnit: false), '140');
  });

  testWidgets('기본 단위 5, KG: ± 와 0.5 · 1 선택', (t) async {
    final c = TextEditingController(text: '60');
    await pump(t, WeightUnit.KG, c);
    await t.tap(find.byKey(const Key('plus')));
    expect(c.text, '65');
    await t.tap(find.byKey(const Key('weight-step-0.5')));
    await t.pump();
    await t.tap(find.byKey(const Key('plus')));
    expect(c.text, '65.5');
    await t.tap(find.byKey(const Key('weight-step-1')));
    await t.pump();
    await t.tap(find.byKey(const Key('minus')));
    expect(c.text, '64.5');
  });

  testWidgets('LB: 단위는 lb 숫자 기준, 0 아래로 안 내려감', (t) async {
    final c = TextEditingController(text: '135');
    await pump(t, WeightUnit.LB, c);
    await t.tap(find.byKey(const Key('minus')));
    expect(c.text, '130');
    await t.tap(find.byKey(const Key('weight-step-0.5')));
    await t.pump();
    await t.tap(find.byKey(const Key('plus')));
    expect(c.text, '130.5');
    c.text = '0.5';
    await t.tap(find.byKey(const Key('minus')));
    expect(c.text, '0');
    await t.tap(find.byKey(const Key('minus')));
    expect(c.text, '0');
  });

  testWidgets('부호 있는 칸은 음수 허용', (t) async {
    final c = TextEditingController(text: '2');
    await pump(t, WeightUnit.KG, c, signed: true);
    await t.tap(find.byKey(const Key('weight-step-1')));
    await t.pump();
    await t.tap(find.byKey(const Key('minus')));
    await t.tap(find.byKey(const Key('minus')));
    await t.tap(find.byKey(const Key('minus')));
    expect(c.text, '-1');
  });

  testWidgets('고른 단위는 기기에 저장되고 다시 열면 복원된다', (t) async {
    final c = TextEditingController(text: '10');
    await pump(t, WeightUnit.KG, c);
    await t.tap(find.byKey(const Key('weight-step-0.5')));
    await t.pump();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(weightStepPrefsKey), 0.5);

    // 새 앱 시작: 저장된 값을 읽는다.
    SharedPreferences.setMockInitialValues({weightStepPrefsKey: 1.0});
    final c2 = TextEditingController(text: '10');
    final container = await pump(t, WeightUnit.KG, c2);
    container.read(weightStepProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(container.read(weightStepProvider), 1);
    await t.tap(find.byKey(const Key('plus')));
    expect(c2.text, '11');
  });
}
