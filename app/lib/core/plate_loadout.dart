// 원판 장착 무게 계산기(contracts/v1.2/plate-loadout.md 1절). 서버 PlateLoadout.kt 와 같은 결과를 내는 순수 Dart.
// 정수(0.25kg 단위)로만 계산해 부동소수 오차를 만들지 않는다. 처방의 적절성 판단과 무관하다.
import 'api/analysis_dto.dart' show GymLocation, GymMachine, LoadBasis, MachineKind, PlateStock;
import 'api/dto.dart' show ExerciseType;

/// 무게 기록 기준. PER_SIDE=양쪽 원판 합계(빈 무게 제외), TOTAL=빈 무게+양쪽 원판 합계, PER_ARM=한 팔 원판.
// ignore: constant_identifier_names
enum PlateBasis { TOTAL, PER_SIDE, PER_ARM }

PlateBasis? plateBasisFrom(Object? raw) => PlateBasis.values.where((b) => b.name == raw).firstOrNull;

const _unitsPerKg = 4; // 0.25kg 격자
const _maxPerSideUnits = 300 * _unitsPerKg;
const _maxPlatesPerSide = 20;

int _toUnits(double kg) => (kg * _unitsPerKg).round();
double _toKg(int units) => units / _unitsPerKg;

class PlateLoadout {
  PlateLoadout({required List<PlateStock> plates, required this.basis, this.emptyKg = 0}) : _plates = _normalize(plates) {
    _build();
  }

  final PlateBasis basis;
  final double emptyKg;

  /// (원판 단위, 한쪽 최대 장수), 가벼운 것부터.
  final List<(int, int)> _plates;

  final Map<int, List<int>> _counts = {}; // 한쪽 합(단위) → 종류별 장수(_plates 순서)
  List<int> _sums = const [];

  static List<(int, int)> _normalize(List<PlateStock> plates) {
    final byUnit = <int, int>{};
    for (final p in plates) {
      final u = _toUnits(p.kg);
      if (u <= 0) continue;
      final lim = (p.pairs == null || p.pairs! > _maxPlatesPerSide) ? _maxPlatesPerSide : p.pairs!;
      if (lim <= 0) continue;
      byUnit[u] = (byUnit[u] ?? 0) + lim;
    }
    final list = [for (final e in byUnit.entries) (e.key, e.value > _maxPlatesPerSide ? _maxPlatesPerSide : e.value)];
    list.sort((a, b) => a.$1.compareTo(b.$1));
    return list;
  }

  void _build() {
    // 종류별로 0..limit 장을 더해 가며 합마다 최소 장수 구성을 유지한다(가벼운 것부터 처리 → 같은 장수면 무거운 원판 쪽 우선).
    var cur = <int, List<int>>{0: List<int>.filled(_plates.length, 0)};
    int total(List<int> c) => c.fold(0, (a, b) => a + b);
    for (var i = 0; i < _plates.length; i++) {
      final (w, limit) = _plates[i];
      final next = <int, List<int>>{};
      for (final e in cur.entries) {
        for (var k = limit; k >= 0; k--) {
          final s = e.key + k * w;
          if (s > _maxPerSideUnits) continue;
          final cand = [...e.value]..[i] = k;
          final n = total(cand);
          if (n > _maxPlatesPerSide) continue;
          final old = next[s];
          if (old == null || n < total(old)) next[s] = cand;
        }
      }
      cur = next;
    }
    _sums = cur.keys.toList()..sort();
    _counts.addAll(cur);
  }

  int _record(int s) => switch (basis) {
    PlateBasis.PER_SIDE => 2 * s,
    PlateBasis.TOTAL => _toUnits(emptyKg) + 2 * s,
    PlateBasis.PER_ARM => s,
  };

  /// 기록할 수 있는 무게(kg), 오름차순.
  List<double> values() => [for (final s in _sums) _toKg(_record(s))];

  /// [kg] 이하의 가장 큰 기록 무게. 없으면 최솟값.
  double floor(double kg) {
    final x = (kg * _unitsPerKg + 1e-6).floor();
    var best = _sums.first;
    for (final s in _sums) {
      if (_record(s) <= x) best = s;
    }
    return _toKg(_record(best));
  }

  /// [kg] 이상의 가장 작은 기록 무게(보조 종목). 없으면 최댓값.
  double ceil(double kg) {
    final x = (kg * _unitsPerKg - 1e-6).ceil();
    for (final s in _sums) {
      if (_record(s) >= x) return _toKg(_record(s));
    }
    return _toKg(_record(_sums.last));
  }

  /// 기록 무게 [kg]의 한쪽(한 팔) 원판 목록, 큰 것부터 · 장수 최소. 만들 수 없으면 null.
  List<double>? combo(double kg) {
    final x = (kg * _unitsPerKg).round();
    for (final s in _sums) {
      if (_record(s) != x) continue;
      final c = _counts[s]!;
      return [
        for (var i = _plates.length - 1; i >= 0; i--)
          for (var k = 0; k < c[i]; k++) _toKg(_plates[i].$1),
      ];
    }
    return null;
  }
}

/// 오프라인 기구 변경 내림용 원판 계산기(계약 plate-loadout.md 2절과 같은 조건). 해당 없으면 null.
/// - 기구가 있고 weightSteps 가 없으며(kind PLATE_LOADED·SMITH 또는 loadBasis PER_SIDE·TOTAL·PER_ARM) 장소 원판이 있으면 기구 기준.
/// - 기구가 없는 BARBELL 종목이면 TOTAL, 빈 무게 = 장소 봉.
PlateLoadout? plateLoadoutFor({GymLocation? location, GymMachine? machine, ExerciseType? type}) {
  if (location == null || location.plates.isEmpty) return null;
  if (machine != null) {
    if (machine.weightSteps != null) return null;
    final b = machine.loadBasis;
    final platey = machine.kind == MachineKind.PLATE_LOADED || machine.kind == MachineKind.SMITH;
    final basisOk = b == LoadBasis.PER_SIDE || b == LoadBasis.TOTAL || b == LoadBasis.PER_ARM;
    if (!platey && !basisOk) return null;
    final PlateBasis basis;
    switch (b) {
      case LoadBasis.PER_SIDE:
        basis = PlateBasis.PER_SIDE;
      case LoadBasis.TOTAL:
        basis = PlateBasis.TOTAL;
      case LoadBasis.PER_ARM:
        basis = PlateBasis.PER_ARM;
      case LoadBasis.STACK:
        return null;
      case null:
        basis = machine.kind == MachineKind.SMITH ? PlateBasis.TOTAL : PlateBasis.PER_SIDE;
    }
    return PlateLoadout(plates: location.plates, basis: basis, emptyKg: machine.emptyWeightKg ?? 0);
  }
  if (type == ExerciseType.BARBELL) {
    return PlateLoadout(plates: location.plates, basis: PlateBasis.TOTAL, emptyKg: location.barKg);
  }
  return null;
}
