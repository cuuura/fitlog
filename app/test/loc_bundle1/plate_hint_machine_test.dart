// contracts/v1.2/location-uses-bundle1.md 1-2: 기구 기준 원판 안내.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/features/session/plate_hint.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l = AppLocalizationsKo();
  const gym = GymLocation(
    id: 'l',
    name: 'g',
    barKg: 20,
    plates: [PlateStock(kg: 20, pairs: 4), PlateStock(kg: 10, pairs: 4), PlateStock(kg: 5, pairs: 4)],
  );
  String? hint(GymMachine? m, double w, {ExerciseType type = ExerciseType.MACHINE, GymLocation? loc = gym}) =>
      plateHintTextFor(l: l, type: type, weightKg: w, unit: WeightUnit.KG, location: loc, machine: m);

  test('PER_SIDE 80 -> 한쪽 20×2, 빈 무게는 별도 표기', () {
    const m = GymMachine(id: 'm', name: '레그프레스', loadBasis: LoadBasis.PER_SIDE);
    expect(hint(m, 80), contains('한쪽 40kg = 20×2'));
    const sled = GymMachine(id: 'm', name: '썰매', loadBasis: LoadBasis.PER_SIDE, emptyWeightKg: 50);
    final h = hint(sled, 80)!;
    expect(h, contains('한쪽 40kg = 20×2'));
    expect(h, contains('빈 무게 50kg 별도'));
  });

  test('TOTAL + 빈 무게 15: 55 -> 봉 15 + 한쪽 20', () {
    const m = GymMachine(id: 'm', name: '스미스', loadBasis: LoadBasis.TOTAL, emptyWeightKg: 15);
    expect(hint(m, 55, type: ExerciseType.BARBELL), '55 kg (봉 15kg + 한쪽 20kg = 20)');
    expect(hint(m, 15), '15 kg (봉 15kg만)');
  });

  test('STACK·모름 기구는 안내 없음(바벨 종목이어도)', () {
    const stack = GymMachine(id: 'm', name: '스택', loadBasis: LoadBasis.STACK);
    const unknown = GymMachine(id: 'm', name: '모름');
    expect(hint(stack, 80), isNull);
    expect(hint(unknown, 80, type: ExerciseType.BARBELL), isNull);
  });

  test('기구가 없으면 지금처럼 바벨 안내', () {
    expect(hint(null, 100, type: ExerciseType.BARBELL), isNotNull);
    expect(hint(null, 100), isNull);
  });
}
