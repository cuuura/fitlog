import 'api/dto.dart';

/// 저장·전송은 항상 kg(소수 둘째 자리). lb는 표시에서만 변환한다 (conventions.md).
abstract final class Units {
  static const kgPerLb = 0.45359237;

  static double roundKg(double kg) => (kg * 100).roundToDouble() / 100;

  /// kg 값을 사용자 단위 숫자로.
  static double toDisplay(double kg, WeightUnit unit) => unit == WeightUnit.KG ? kg : kg / kgPerLb;

  /// 사용자가 입력한 숫자를 저장용 kg로.
  static double fromDisplay(double value, WeightUnit unit) => roundKg(unit == WeightUnit.KG ? value : value * kgPerLb);

  /// 프로그램 kg 파라미터(증량·바·고정 무게 등)를 lb 사용자에게 보여 줄 "원판 친화" lb 값.
  /// lb < 2.5 이면 1lb, 아니면 2.5lb 배수로 가장 가까운 값(동률 올림). 계약 weight-unit.md §3.
  static double lbFriendlyLb(double kg) {
    final lb = kg / kgPerLb;
    // kg 를 소수 둘째 자리로 저장하며 생기는 오차(최대 약 0.011lb)만큼 문턱을 낮춰, 2.5lb 입력이 다시 2.5로 보이게 한다.
    final q = lb >= 2.5 - 0.012 ? 2.5 : 1.0;
    // 부동소수 오차(예: 2.5/q 가 x.4999…)로 동률이 내림되지 않게 아주 작은 값을 더한다.
    return (lb / q + 1e-9).roundToDouble() * q;
  }

  /// [lbFriendlyLb] 를 kg 로(반올림 없이). 2.5kg→5lb 의 kg 값.
  static double lbFriendly(double kg) => lbFriendlyLb(kg) * kgPerLb;

  /// 프로그램 kg 파라미터를 사용자 단위 숫자로. KG 는 그대로, LB 는 [lbFriendlyLb].
  static double toProgramDisplay(double kg, WeightUnit unit) => unit == WeightUnit.KG ? kg : lbFriendlyLb(kg);

  /// 프로그램 kg 파라미터 표시 문자열. 예: "+2.5kg" 용 숫자, lb 는 "5 lb".
  static String formatProgram(double kg, WeightUnit unit, {bool withUnit = true}) {
    final v = toProgramDisplay(kg, unit);
    final s = _trim(v.toStringAsFixed(unit == WeightUnit.KG ? 2 : 1));
    return withUnit ? '$s ${unitName(unit)}' : s;
  }

  static String unitName(WeightUnit unit) => unit == WeightUnit.KG ? 'kg' : 'lb';

  /// TM·작업 무게 제안 반올림: kg는 [minStepKg](사용자 가장 작은 원판, 기본 2.5kg) 배수,
  /// lb는 그 값의 lb 원판 환산([lbFriendlyLb]: 2.5kg→5lb, 1.25kg→2.5lb) 배수(lb 공간에서 반올림해 kg 둘째 자리로).
  static double roundPlate(double kg, WeightUnit unit, {double minStepKg = 2.5}) {
    if (unit == WeightUnit.KG) return roundKg((kg / minStepKg).round() * minStepKg);
    final stepLb = lbFriendlyLb(minStepKg);
    return roundKg(((kg / kgPerLb) / stepLb).round() * stepLb * kgPerLb);
  }

  /// 예: 62.5 kg, 137.8 lb. 불필요한 0은 뺀다.
  static String format(double kg, WeightUnit unit, {bool withUnit = true}) {
    final v = toDisplay(kg, unit);
    final s = unit == WeightUnit.KG ? _trim(v.toStringAsFixed(2)) : _trim(v.toStringAsFixed(1));
    return withUnit ? '$s ${unit == WeightUnit.KG ? 'kg' : 'lb'}' : s;
  }

  static String _trim(String s) => s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}
