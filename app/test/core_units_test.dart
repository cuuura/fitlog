import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/units.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Units.lbFriendly', () {
    final table = {2.5: 5.0, 5.0: 10.0, 1.25: 2.5, 1.0: 2.0, 0.5: 1.0, 20.0: 45.0, 10.0: 22.5};
    table.forEach((kg, lb) {
      test('${kg}kg -> $lb lb', () {
        expect(Units.lbFriendlyLb(kg), lb);
        expect(Units.lbFriendly(kg), closeTo(lb * Units.kgPerLb, 1e-9));
      });
    });

    test('동률은 올림, 2.5lb 미만은 1lb 단위', () {
      // 1.25lb 는 q=1 이고 1.25 -> 1, 1.5lb(0.68kg) -> 2
      expect(Units.lbFriendlyLb(1.5 * Units.kgPerLb), 2);
      expect(Units.lbFriendlyLb(1.25 * Units.kgPerLb), 1);
      // 2.5lb 는 q=2.5
      expect(Units.lbFriendlyLb(2.5 * Units.kgPerLb), 2.5);
    });

    test('lb 로 입력한 값을 kg 로 저장했다가 다시 보면 같은 lb', () {
      for (final lb in [1.0, 2.0, 2.5, 5.0, 10.0, 45.0]) {
        final kg = Units.fromDisplay(lb, WeightUnit.LB);
        expect(Units.lbFriendlyLb(kg), lb, reason: '$lb lb -> $kg kg');
      }
      expect(Units.fromDisplay(5, WeightUnit.LB), 2.27);
    });

    test('KG 는 그대로 표시', () {
      expect(Units.toProgramDisplay(2.5, WeightUnit.KG), 2.5);
      expect(Units.formatProgram(2.5, WeightUnit.KG), '2.5 kg');
      expect(Units.formatProgram(2.5, WeightUnit.LB), '5 lb');
    });
  });
}
