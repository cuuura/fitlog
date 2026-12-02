// 체성분 항목의 화면 이름·단위·출처 칩 글자(입력 시트·목록·OCR 확인 시트 공통).
import '../../core/api/dto.dart';
import '../../core/body_fields.dart';
import '../../l10n/gen/app_localizations.dart';

String bodyFieldLabel(AppLocalizations l, BodyField f) => switch (f) {
  BodyField.weight => l.meBodyCellWeight,
  BodyField.bodyFat => l.bodyMetricFat,
  BodyField.skeletalMuscle => l.bodyMetricMuscle,
  BodyField.bodyFatMass => l.bodyFieldFatMass,
  BodyField.leanBodyMass => l.bodyFieldLeanMass,
  BodyField.totalBodyWater => l.bodyFieldWater,
  BodyField.protein => l.bodyFieldProtein,
  BodyField.mineral => l.bodyFieldMineral,
  BodyField.boneMass => l.bodyFieldBone,
  BodyField.visceralFat => l.bodyFieldVisceral,
  BodyField.bmr => l.bodyFieldBmr,
  BodyField.inbodyScore => l.bodyFieldScore,
};

String bodyFieldUnit(BodyField f) => switch (f.unit) {
  BodyUnit.kg => 'kg',
  BodyUnit.pct => '%',
  BodyUnit.kcal => 'kcal',
  BodyUnit.level => '',
  BodyUnit.point => '',
};

/// 값 한 줄 표시(소수는 필요한 만큼만).
String bodyFieldValueText(BodyField f, double v) {
  final n = f.isInt || v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(v * 10 == (v * 10).roundToDouble() ? 1 : 2);
  final u = bodyFieldUnit(f);
  return u.isEmpty ? n : '$n$u';
}

/// 출처 칩 글자. 직접·사진·Health Connect(·건강). 그 외(AI·가져오기)는 기존 SourceBadge 가 맡으니 null.
String? bodySourceChipLabel(AppLocalizations l, MeasurementSource s) => switch (s) {
  MeasurementSource.MANUAL => l.bodyChipManual,
  MeasurementSource.OCR => l.bodyChipPhoto,
  MeasurementSource.HEALTH_CONNECT => l.bodySourceHealth,
  MeasurementSource.HEALTHKIT => l.bodyChipHealthKit,
  _ => null,
};
