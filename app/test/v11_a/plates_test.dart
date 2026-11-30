import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/plates.dart';
import 'package:flutter_test/flutter_test.dart';

double lbToKg(double lb) => (lb * 0.45359237 * 100).round() / 100;

void main() {
  PlatePlan p(double kg, {GymLocation? loc, WeightUnit unit = WeightUnit.KG}) =>
      computePlates(weightKg: kg, unit: unit, location: loc)!;

  final gym = GymLocation(
    id: 'l',
    name: 'g',
    plates: const [PlateStock(kg: 20, pairs: 1), PlateStock(kg: 15, pairs: 2), PlateStock(kg: 5, pairs: 2)],
  );

  test('장소 없음: 100kg = 25+15 (큰 것부터 탐욕)', () {
    final r = p(100);
    expect(r.plates, [25, 15]);
    expect(r.exact, isTrue);
  });

  test('계약 예: 25가 없는 장소는 100kg = 20+15+5', () {
    final r = p(100, loc: gym);
    expect(r.plates, [20, 15, 5]);
    expect(r.breakdown, '20+15+5');
    expect(r.exact, isTrue);
    expect(r.achieved, 100);
  });

  test('빈 봉과 봉보다 가벼운 무게', () {
    expect(p(20).isBarOnly, isTrue);
    expect(p(20).exact, isTrue);
    expect(computePlates(weightKg: 15, unit: WeightUnit.KG), isNull);
  });

  test('정확히 못 만들면 가장 가까운 아래 무게와 inexact', () {
    final r = p(21);
    expect(r.exact, isFalse);
    expect(r.achieved, 20);
    expect(r.plates, isEmpty);
    final r2 = p(103.0);
    expect(r2.exact, isFalse);
    expect(r2.achieved, 102.5);
  });

  test('pairs 한도: 20kg 한 쌍과 10kg 한 쌍뿐이면 140kg 는 못 채운다', () {
    final loc = GymLocation(
      id: 'l',
      name: 'g',
      plates: const [PlateStock(kg: 20, pairs: 1), PlateStock(kg: 10, pairs: 1)],
    );
    final r = p(140, loc: loc);
    expect(r.plates, [20, 10]);
    expect(r.exact, isFalse);
    expect(r.achieved, 80);
  });

  test('장소의 봉 무게를 쓴다(15kg 봉)', () {
    final loc = GymLocation(id: 'l', name: 'g', barKg: 15, plates: const [PlateStock(kg: 10, pairs: 2)]);
    final r = p(35, loc: loc);
    expect(r.plates, [10]);
    expect(r.exact, isTrue);
  });

  test('장소에 원판 목록이 비면 기본 원판(무제한)', () {
    final r = p(60, loc: const GymLocation(id: 'l', name: 'g'));
    expect(r.plates, [20]);
    expect(r.exact, isTrue);
  });

  test('lb: 장소 없으면 45lb 봉과 45·35·25·10·5·2.5 원판', () {
    final r = p(lbToKg(225), unit: WeightUnit.LB);
    expect(r.unit, WeightUnit.LB);
    expect(r.plates, [45, 45]);
    expect(r.exact, isTrue);
    expect(r.achieved, 225);
    expect(p(lbToKg(135), unit: WeightUnit.LB).plates, [45]);
  });

  test('lb 값이 kg 반올림 오차로 어긋나도 185lb 는 정확(45+25)', () {
    final r = p(lbToKg(185), unit: WeightUnit.LB);
    expect(r.plates, [45, 25]);
    expect(r.exact, isTrue);
  });

  test('문구', () {
    expect(
      formatPlateHint(weightKg: 100, plan: p(100, loc: gym), displayUnit: WeightUnit.KG, barOnlyLabel: '빈 봉'),
      '100 kg (20+15+5)',
    );
    expect(
      formatPlateHint(weightKg: 21, plan: p(21), displayUnit: WeightUnit.KG, barOnlyLabel: '빈 봉'),
      '21 kg ≈ 20kg (빈 봉)',
    );
    // lb 표시 + 장소(kg 원판)는 괄호 끝에 kg
    expect(
      formatPlateHint(weightKg: 100, plan: p(100, loc: gym, unit: WeightUnit.LB), displayUnit: WeightUnit.LB, barOnlyLabel: '빈 봉'),
      endsWith('(20+15+5kg)'),
    );
  });

  test('덤벨: 가장 가까운 값, 같은 거리면 가벼운 쪽, 빈 목록은 null', () {
    expect(nearestDumbbell(22, [10, 20, 22.5, 30]), 22.5);
    expect(nearestDumbbell(25, [20, 30]), 20);
    expect(nearestDumbbell(10, const []), isNull);
  });
}
