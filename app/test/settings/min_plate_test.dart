import 'dart:convert';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/units.dart';
import 'package:fitlog/features/settings/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({settingsCacheKey: jsonEncode(const Settings().toJson())}));

  group('Settings.minPlateStepKg DTO', () {
    test('없거나 null이면 기본 2.5, 숫자·문자열·이상한 값에도 죽지 않는다', () {
      expect(Settings.fromJson(const {}).minPlateStepKg, isNull);
      expect(Settings.fromJson(const {}).minStepKg, 2.5);
      expect(Settings.fromJson(const {'minPlateStepKg': null}).minStepKg, 2.5);
      expect(Settings.fromJson(const {'minPlateStepKg': 1}).minStepKg, 1.0);
      expect(Settings.fromJson(const {'minPlateStepKg': 1.25}).minStepKg, 1.25);
      expect(Settings.fromJson(const {'minPlateStepKg': '5'}).minStepKg, 5.0);
      expect(Settings.fromJson(const {'minPlateStepKg': 'abc'}).minStepKg, 2.5);
      expect(Settings.fromJson(const {'minPlateStepKg': true}).minStepKg, 2.5);
    });

    test('PUT 본문에 실리고 copyWith로 바뀐다', () {
      final s = const Settings().copyWith(minPlateStepKg: () => 1.25);
      expect(s.toPutJson()['minPlateStepKg'], 1.25);
      expect(s.copyWith(minPlateStepKg: () => null).toPutJson()['minPlateStepKg'], isNull);
    });
  });

  test('Units.roundPlate: 사용자 최소 원판 단위를 따른다', () {
    expect(Units.roundPlate(104, WeightUnit.KG), 105); // 기본 2.5
    expect(Units.roundPlate(104, WeightUnit.KG, minStepKg: 1), 104);
    expect(Units.roundPlate(103.8, WeightUnit.KG, minStepKg: 1.25), 103.75);
    expect(Units.roundPlate(104, WeightUnit.KG, minStepKg: 5), 105);
    // lb: 1.25kg -> 2.5lb 배수
    final lb = Units.toDisplay(Units.roundPlate(61.0, WeightUnit.LB, minStepKg: 1.25), WeightUnit.LB);
    expect((lb / 2.5 - (lb / 2.5).round()).abs() < 0.01, isTrue);
  });

  group('설정 화면 "가장 작은 원판" 행', () {
    testWidgets('값을 보여 주고, 시트에서 고르면 PUT에 실린다', (tester) async {
      final a = FakeAdapter((o) => o.method == 'PUT' ? json(o.data) : errorBody(500, 'X'));
      final c = authContainer(
        adapter: a,
        extra: [
          authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut)),
        ],
      );
      await tester.pumpWidget(containerApp(c, const SettingsPage()));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const Key('minPlateStep')), 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const Key('minPlateStep')));
      await tester.pump();
      expect(find.text('가장 작은 원판'), findsOneWidget);
      expect(find.text('2.5 kg (lb 종목 5 lb)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('minPlateStep')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('minPlate-1.25')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('minPlate-submit')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      final put = a.log.lastWhere((o) => o.method == 'PUT');
      expect((put.data as Map)['minPlateStepKg'], 1.25);
      expect(c.read(settingsProvider).minStepKg, 1.25);
      expect(find.text('1.25 kg (lb 종목 2.5 lb)'), findsOneWidget);
    });
  });
}
