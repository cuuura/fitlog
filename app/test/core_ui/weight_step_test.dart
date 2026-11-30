import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/weight_step.dart';
import 'package:fitlog/core/units.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
            stepKey: (c) => Key('w-$c'),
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

  test('stepRepsText: 정수, 0 아래로 내려가지 않는다', () {
    expect(stepRepsText('', 1), '1');
    expect(stepRepsText('3', 5), '8');
    expect(stepRepsText('3', -5), '0');
    expect(stepRepsText('0', -1), '0');
  });

  test('Units.roundPlate: kg 2.5, lb 5 배수', () {
    expect(Units.roundPlate(61.3, WeightUnit.KG), 62.5);
    expect(Units.roundPlate(61.2, WeightUnit.KG), 60);
    expect(Units.roundPlate(61.0, WeightUnit.LB), Units.fromDisplay(135, WeightUnit.LB));
    expect(Units.format(Units.roundPlate(63, WeightUnit.LB), WeightUnit.LB, withUnit: false), '140');
  });

  testWidgets('KG: +0.5 / +1 / +5 / -5 가 바로 가감된다', (t) async {
    final c = TextEditingController(text: '60');
    await pump(t, WeightUnit.KG, c);
    await t.tap(find.byKey(const Key('w-p5')));
    expect(c.text, '65');
    await t.tap(find.byKey(const Key('w-p0.5')));
    expect(c.text, '65.5');
    await t.tap(find.byKey(const Key('w-p1')));
    expect(c.text, '66.5');
    await t.tap(find.byKey(const Key('w-m5')));
    expect(c.text, '61.5');
    await t.tap(find.byKey(const Key('w-m1')));
    expect(c.text, '60.5');
    await t.tap(find.byKey(const Key('w-m0.5')));
    expect(c.text, '60');
  });

  testWidgets('LB: lb 숫자 기준으로 가감', (t) async {
    final c = TextEditingController(text: '135');
    await pump(t, WeightUnit.LB, c);
    await t.tap(find.byKey(const Key('w-m5')));
    expect(c.text, '130');
    await t.tap(find.byKey(const Key('w-p0.5')));
    expect(c.text, '130.5');
    await t.tap(find.byKey(const Key('w-p1')));
    expect(c.text, '131.5');
    await t.tap(find.byKey(const Key('w-p5')));
    expect(c.text, '136.5');
  });

  testWidgets('음수로 내려가지 않는다', (t) async {
    final c = TextEditingController(text: '2');
    await pump(t, WeightUnit.KG, c);
    await t.tap(find.byKey(const Key('w-m5')));
    expect(c.text, '0');
    await t.tap(find.byKey(const Key('w-m1')));
    expect(c.text, '0');
  });

  testWidgets('부호 있는 칸은 음수 허용', (t) async {
    final c = TextEditingController(text: '2');
    await pump(t, WeightUnit.KG, c, signed: true);
    await t.tap(find.byKey(const Key('w-m1')));
    await t.tap(find.byKey(const Key('w-m1')));
    await t.tap(find.byKey(const Key('w-m1')));
    expect(c.text, '-1');
  });

  testWidgets('큰 글자 360dp 폭에서도 넘치지 않는다', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(t, WeightUnit.KG, TextEditingController(text: '60'));
    expect(t.takeException(), isNull);
  });

  testWidgets('횟수: +1 / +5 / -5 / 0 바닥', (t) async {
    final c = TextEditingController(text: '3');
    await t.pumpWidget(host(Scaffold(
      body: RepsStepField(controller: c, stepKey: (k) => Key('r-$k'), decoration: const InputDecoration(labelText: '횟수')),
    )));
    await t.tap(find.byKey(const Key('r-p1')));
    expect(c.text, '4');
    await t.tap(find.byKey(const Key('r-p5')));
    expect(c.text, '9');
    await t.tap(find.byKey(const Key('r-m5')));
    expect(c.text, '4');
    await t.tap(find.byKey(const Key('r-m5')));
    expect(c.text, '0');
    await t.tap(find.byKey(const Key('r-m1')));
    expect(c.text, '0');
  });

  testWidgets('버튼 터치 영역은 40dp 이상', (t) async {
    await pump(t, WeightUnit.KG, TextEditingController(text: '1'));
    for (final k in ['m5', 'm1', 'm0.5', 'p0.5', 'p1', 'p5']) {
      expect(t.getSize(find.byKey(Key('w-$k'))).height, greaterThanOrEqualTo(40));
      expect(t.getSize(find.byKey(Key('w-$k'))).width, greaterThanOrEqualTo(40));
    }
  });
}
