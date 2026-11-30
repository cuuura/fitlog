// 1RM 환산·현재 1RM 선택·신체 수치 판정. 화면과 저장소가 함께 쓰는 순수 함수(body-strength.md §3·§6).
import 'dart:math' as math;

import 'api/dto.dart' show E1rmFormula;
import 'api/program_dto.dart' show OneRmMeasurement, OneRmMethod;

/// 환산에 쓸 수 있는 횟수 범위(서버 CHECK 1~10).
const oneRmCalcMinReps = 1;
const oneRmCalcMaxReps = 10;

/// 1RM 값 범위(kg, 서버 CHECK 1~500).
const oneRmMinKg = 1.0;
const oneRmMaxKg = 500.0;

/// 무게×횟수를 설정 추정식으로 1RM에 환산한다. 0.1kg 단위로 반올림. 횟수 1이면 무게 그대로.
double calcOneRm(double weightKg, int reps, E1rmFormula formula) => _round1(calcOneRmRaw(weightKg, reps, formula));

/// 반올림 전 환산값(PR 판정은 서버와 같이 소수 둘째 자리로 반올림해 쓴다).
double calcOneRmRaw(double weightKg, int reps, E1rmFormula formula) {
  if (reps <= 1) return weightKg;
  final raw = switch (formula) {
    E1rmFormula.EPLEY => weightKg * (1 + reps / 30),
    E1rmFormula.BRZYCKI => weightKg * 36 / (37 - reps),
    E1rmFormula.LOMBARDI => weightKg * math.pow(reps, 0.10),
  };
  return raw.toDouble();
}

double _round1(double v) => (v * 10).round() / 10;

/// 한 종목의 현재 1RM 기록: 실측(TESTED) > 환산(CALCULATED), 같은 종류 안에서는 최근 값. 없으면 null.
OneRmMeasurement? currentMeasured(Iterable<OneRmMeasurement> list) {
  OneRmMeasurement? best;
  for (final m in list) {
    if (best == null) {
      best = m;
      continue;
    }
    final mt = m.method == OneRmMethod.TESTED, bt = best.method == OneRmMethod.TESTED;
    if (mt != bt) {
      if (mt) best = m;
    } else if (m.measuredAt.isAfter(best.measuredAt)) {
      best = m;
    }
  }
  return best;
}

// ---------- 신체 수치 ----------

const bodyWeightMinKg = 20.0, bodyWeightMaxKg = 300.0;
const bodyFatMinPct = 3.0, bodyFatMaxPct = 60.0;
const skeletalMuscleMinKg = 10.0, skeletalMuscleMaxKg = 80.0;

/// 직전 값과 이만큼(비율)을 넘게 다르면 저장 전에 "맞나요?"를 묻는다.
const bodyJumpRatio = 0.2;

/// 값이 직전 값보다 20% 넘게 다른가(직전이 없으면 false).
bool bodyJumped(double value, double? previous) {
  if (previous == null || previous <= 0) return false;
  return (value - previous).abs() / previous > bodyJumpRatio;
}

enum BmiClass { under, normal, preObese, obese }

/// 아시아·태평양 기준: 18.5 미만 저체중 / 23 미만 정상 / 25 미만 비만 전 단계 / 이상 비만.
BmiClass bmiClass(double bmi) {
  if (bmi < 18.5) return BmiClass.under;
  if (bmi < 23) return BmiClass.normal;
  if (bmi < 25) return BmiClass.preObese;
  return BmiClass.obese;
}

double bmiOf(double weightKg, double heightCm) => weightKg / ((heightCm / 100) * (heightCm / 100));

/// 3대 합계 ÷ 체중, 소수 둘째 자리(서버 strength-summary와 같은 규칙).
double? bodyweightMultiple(double? totalKg, double? weightKg) {
  if (totalKg == null || weightKg == null || weightKg <= 0) return null;
  return (totalKg / weightKg * 100).round() / 100;
}
