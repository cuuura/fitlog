// 체성분 항목 표(v2.0 body-composition.md §1·§2): 입력 시트·목록·OCR 확인 시트가 같이 쓴다.
// 범위는 서버 DB CHECK 와 같다(벗어나면 서버가 VALIDATION 으로 거절).
import 'api/dto.dart';

enum BodyUnit { kg, pct, kcal, level, point }

/// 입력 칸 하나에 해당하는 항목. [key]는 DTO·서버 JSON 키(OCR 응답 fields 키도 같다).
enum BodyField {
  weight('weightKg', 20, 300, BodyUnit.kg),
  bodyFat('bodyFatPct', 3, 60, BodyUnit.pct),
  skeletalMuscle('skeletalMuscleKg', 10, 80, BodyUnit.kg),
  bodyFatMass('bodyFatMassKg', 1, 150, BodyUnit.kg),
  leanBodyMass('leanBodyMassKg', 10, 150, BodyUnit.kg),
  totalBodyWater('totalBodyWaterKg', 5, 100, BodyUnit.kg),
  protein('proteinKg', 1, 40, BodyUnit.kg),
  mineral('mineralKg', 0.5, 15, BodyUnit.kg),
  boneMass('boneMassKg', 0.5, 15, BodyUnit.kg),
  visceralFat('visceralFatLevel', 1, 30, BodyUnit.level),
  bmr('bmrKcal', 500, 5000, BodyUnit.kcal),
  inbodyScore('inbodyScore', 0, 120, BodyUnit.point);

  const BodyField(this.key, this.min, this.max, this.unit);
  final String key;
  final double min, max;
  final BodyUnit unit;

  bool get isInt => unit == BodyUnit.level || unit == BodyUnit.kcal || unit == BodyUnit.point;

  /// 입력 시트 "더 보기"에 넣는 확장 항목(앞 세 개는 기본 칸).
  static const extended = [
    bodyFatMass,
    leanBodyMass,
    totalBodyWater,
    protein,
    mineral,
    visceralFat,
    bmr,
    inbodyScore,
  ];

  static BodyField? byKey(String key) => values.where((f) => f.key == key).firstOrNull;

  double? of(BodyMeasurement m) => switch (this) {
    weight => m.weightKg,
    bodyFat => m.bodyFatPct,
    skeletalMuscle => m.skeletalMuscleKg,
    bodyFatMass => m.bodyFatMassKg,
    leanBodyMass => m.leanBodyMassKg,
    totalBodyWater => m.totalBodyWaterKg,
    protein => m.proteinKg,
    mineral => m.mineralKg,
    boneMass => m.boneMassKg,
    visceralFat => m.visceralFatLevel?.toDouble(),
    bmr => m.bmrKcal?.toDouble(),
    inbodyScore => m.inbodyScore?.toDouble(),
  };

  bool inRange(double v) => v >= min && v <= max;
}

/// 항목 값 맵으로 측정 기록을 만든다(저장 시트·OCR 저장·Health Connect 가져오기 공통).
BodyMeasurement bodyMeasurementFrom({
  required String id,
  required DateTime measuredAt,
  required Map<BodyField, double> values,
  MeasurementSource source = MeasurementSource.MANUAL,
  String? externalKey,
  String? importBatchId,
}) {
  double? d(BodyField f) => values[f];
  int? i(BodyField f) => values[f]?.round();
  return BodyMeasurement(
    id: id,
    measuredAt: measuredAt,
    weightKg: d(BodyField.weight),
    bodyFatPct: d(BodyField.bodyFat),
    skeletalMuscleKg: d(BodyField.skeletalMuscle),
    bodyFatMassKg: d(BodyField.bodyFatMass),
    leanBodyMassKg: d(BodyField.leanBodyMass),
    totalBodyWaterKg: d(BodyField.totalBodyWater),
    proteinKg: d(BodyField.protein),
    mineralKg: d(BodyField.mineral),
    boneMassKg: d(BodyField.boneMass),
    visceralFatLevel: i(BodyField.visceralFat),
    bmrKcal: i(BodyField.bmr),
    inbodyScore: i(BodyField.inbodyScore),
    externalKey: externalKey,
    source: source,
    importBatchId: importBatchId,
  );
}
