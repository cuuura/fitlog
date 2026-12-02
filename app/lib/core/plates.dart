// PRG-10 원판 계산(contracts/v1.1/analysis.md §3). 순수 함수 — 서버가 몰라도 되고 오프라인에서도 쓴다.
import 'api/analysis_dto.dart';
import 'api/dto.dart';
import 'units.dart';

/// 장소가 없을 때 쓰는 kg 원판(무제한).
const defaultPlatesKg = <double>[25, 20, 15, 10, 5, 2.5, 1.25];

/// 장소가 없고 표시 단위가 lb일 때 쓰는 lb 원판(무제한).
const defaultPlatesLb = <double>[45, 35, 25, 10, 5, 2.5];

const defaultBarKg = 20.0;
const defaultBarLb = 45.0;

/// 한쪽에 거는 원판 조합.
class PlatePlan {
  const PlatePlan({
    required this.plates,
    required this.achieved,
    required this.exact,
    required this.unit,
    required this.perSideTarget,
  });

  /// 한쪽 원판, 큰 것부터. 빈 봉이면 비어 있다.
  final List<double> plates;

  /// 이 조합으로 만들 수 있는 총 무게([unit] 단위, 봉 포함).
  final double achieved;

  /// 요청한 무게를 정확히 만들었는가. false면 [achieved]가 가장 가까운 아래 무게.
  final bool exact;

  /// 숫자의 단위. 장소 원판은 kg로 저장되므로 lb 표시여도 장소가 있으면 kg일 수 있다.
  final WeightUnit unit;

  /// 한쪽에 걸어야 하는 무게(봉 제외).
  final double perSideTarget;

  bool get isBarOnly => plates.isEmpty;

  /// "20+15+5". 같은 원판이 여럿이어도 그대로 늘어놓는다.
  String get breakdown => plates.map(_trim).join('+');

  @override
  bool operator ==(Object other) =>
      other is PlatePlan &&
      other.exact == exact &&
      other.unit == unit &&
      other.achieved == achieved &&
      other.plates.length == plates.length &&
      [for (var i = 0; i < plates.length; i++) other.plates[i] == plates[i]].every((e) => e);

  @override
  int get hashCode => Object.hash(exact, unit, achieved, Object.hashAll(plates));
}

String _trim(double v) {
  final s = v.toStringAsFixed(2);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

int _h(double v) => (v * 100).round();

/// 바벨 무게 [weightKg]에 필요한 한쪽 원판을 큰 것부터 탐욕으로 고른다.
///
/// - [location]에 원판이 있으면 그 쌍 수 한도 안에서(kg), 봉은 `barKg`. 원판 목록이 비어 있으면 기본 원판(무제한)에 봉만 따른다.
/// - 장소가 없으면 [unit]이 kg일 때 25·20·15·10·5·2.5·1.25(봉 20), lb일 때 45·35·25·10·5·2.5(봉 45lb)를 무제한으로 쓴다.
/// - 무게가 봉보다 가볍거나 봉 무게와 같으면 빈 조합(봉 무게 미만이면 null).
/// - 정확히 못 만들면 [PlatePlan.exact]=false, [PlatePlan.achieved]=가장 가까운 아래 무게.
///
/// 장소 원판은 kg로 저장돼 있어 lb 표시여도 장소가 있으면 결과 숫자는 kg다([PlatePlan.unit]).
///
/// [barKg]를 주면 기구 기준 계산: 단위는 kg 고정, 봉(빈 무게) 대신 이 값을 쓴다(한쪽 합계만 볼 때는 0).
PlatePlan? computePlates({required double weightKg, required WeightUnit unit, GymLocation? location, double? barKg}) {
  final hasStock = location != null && location.plates.isNotEmpty;
  final useLocationUnits = location != null || barKg != null; // 장소·기구가 있으면 kg 기준
  final calcUnit = useLocationUnits || unit == WeightUnit.KG ? WeightUnit.KG : WeightUnit.LB;

  final double bar;
  if (barKg != null) {
    bar = barKg;
  } else if (location != null) {
    bar = location.barKg;
  } else {
    bar = calcUnit == WeightUnit.KG ? defaultBarKg : defaultBarLb;
  }
  final target = calcUnit == WeightUnit.KG ? weightKg : Units.toDisplay(weightKg, WeightUnit.LB);

  // kg 저장값은 소수 둘째 자리라 lb로 되돌리면 오차가 생긴다. 화면에 보이는 0.1lb 단위로 맞춘다.
  final targetH = calcUnit == WeightUnit.LB ? (target * 10).round() * 10 : _h(target);
  final barH = _h(bar);
  if (targetH < barH) return null;
  var remH = (targetH - barH) ~/ 2; // 정수 100분의 1 단위. 홀수 남으면 아래로 내림 처리
  final oddLeft = (targetH - barH) % 2 != 0;

  final stock = <(double, int?)>[];
  if (hasStock) {
    final sorted = [...location.plates]..sort((a, b) => b.kg.compareTo(a.kg));
    for (final p in sorted) {
      // pairs 가 null 이면 충분히 있다(제한 없음, 계약 gym-registration-fixes 3-2).
      if (p.kg > 0 && (p.pairs == null || p.pairs! > 0)) stock.add((p.kg, p.pairs));
    }
  } else {
    final list = calcUnit == WeightUnit.KG ? defaultPlatesKg : defaultPlatesLb;
    for (final p in list) {
      stock.add((p, null));
    }
  }

  final perSideTarget = (targetH - barH) / 200;
  final chosen = <double>[];
  for (final (kg, limit) in stock) {
    final ph = _h(kg);
    if (ph <= 0) continue;
    var n = remH ~/ ph;
    if (limit != null && n > limit) n = limit;
    for (var i = 0; i < n; i++) {
      chosen.add(kg);
    }
    remH -= n * ph;
  }
  final usedH = chosen.fold<int>(0, (a, b) => a + _h(b));
  final achieved = (barH + 2 * usedH) / 100;
  final exact = remH == 0 && !oddLeft;
  return PlatePlan(plates: chosen, achieved: achieved, exact: exact, unit: calcUnit, perSideTarget: perSideTarget);
}

/// 장소 덤벨 목록(kg)에서 [weightKg]와 가장 가까운 값. 같은 거리면 가벼운 쪽. 목록이 비면 null.
double? nearestDumbbell(double weightKg, List<double> dumbbells) {
  if (dumbbells.isEmpty) return null;
  double? best;
  for (final d in dumbbells) {
    if (best == null) {
      best = d;
      continue;
    }
    final db = (d - weightKg).abs();
    final bb = (best - weightKg).abs();
    if (db < bb - 1e-9 || ((db - bb).abs() <= 1e-9 && d < best)) best = d;
  }
  return best;
}

/// 세트 무게 옆에 붙이는 문구. 정확하면 "100 kg (20+15+5)", 못 만들면 "100 kg ≈ 97.5kg (20+15+5)".
/// 빈 봉이면 괄호 안에 [barOnlyLabel]. 원판 숫자의 단위가 표시 단위와 다르면(장소 원판은 kg) 괄호 끝에 단위를 붙인다.
String formatPlateHint({
  required double weightKg,
  required PlatePlan plan,
  required WeightUnit displayUnit,
  required String barOnlyLabel,
}) {
  String unitName(WeightUnit u) => u == WeightUnit.KG ? 'kg' : 'lb';
  final shown = Units.format(weightKg, displayUnit);
  final inner = plan.isBarOnly
      ? barOnlyLabel
      : (plan.unit == displayUnit ? plan.breakdown : '${plan.breakdown}${unitName(plan.unit)}');
  if (plan.exact) return '$shown ($inner)';
  final ach = '${_trim(plan.achieved)}${unitName(plan.unit)}';
  return '$shown ≈ $ach ($inner)';
}

/// 같은 원판을 묶어 "20×2+5"로. 한 장이면 숫자만("25+15").
String groupedBreakdown(List<double> plates) {
  final out = <String>[];
  var i = 0;
  while (i < plates.length) {
    var j = i;
    while (j < plates.length && plates[j] == plates[i]) {
      j++;
    }
    final n = j - i;
    out.add(n > 1 ? '${_trim(plates[i])}×$n' : _trim(plates[i]));
    i = j;
  }
  return out.join('+');
}
