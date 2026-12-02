// 체성분 확장 DTO(v2.0 body-composition.md §2·§4.1): 왕복, 모르는 필드·값 견딤, OCR 응답 해석.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/body_fields.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BodyMeasurement', () {
    final full = BodyMeasurement(
      id: 'b1',
      measuredAt: DateTime.utc(2026, 11, 30, 0, 12),
      weightKg: 72.3,
      bodyFatPct: 18.5,
      skeletalMuscleKg: 33.1,
      bodyFatMassKg: 13.4,
      leanBodyMassKg: 58.9,
      totalBodyWaterKg: 43.2,
      proteinKg: 11.6,
      mineralKg: 4.1,
      boneMassKg: 3.2,
      visceralFatLevel: 7,
      bmrKcal: 1612,
      inbodyScore: 78,
      externalKey: 'HEALTH_CONNECT:2026-11-30T00:12Z',
      source: MeasurementSource.OCR,
    );

    test('모든 필드가 JSON 왕복에서 유지된다', () {
      final json = full.toJson();
      expect(json['bodyFatMassKg'], 13.4);
      expect(json['visceralFatLevel'], 7);
      expect(json['externalKey'], 'HEALTH_CONNECT:2026-11-30T00:12Z');
      final back = BodyMeasurement.fromJson(json);
      expect(back.toJson(), json);
      expect(back.source, MeasurementSource.OCR);
      expect(back.inbodyScore, 78);
    });

    test('옛 payload(새 필드 없음)도 읽고, 보낼 때는 값 있는 필드만 낸다', () {
      final old = BodyMeasurement.fromJson({'id': 'b2', 'measuredAt': '2026-11-20T01:00:00.000Z', 'weightKg': 70});
      expect(old.bodyFatMassKg, isNull);
      expect(old.bmrKcal, isNull);
      expect(old.toJson().keys, containsAll(['id', 'measuredAt', 'weightKg', 'source']));
      expect(old.toJson().containsKey('bodyFatMassKg'), isFalse);
      expect(old.toJson().containsKey('externalKey'), isFalse);
    });

    test('모르는 필드와 모르는 source 값을 견딘다', () {
      final m = BodyMeasurement.fromJson({
        'id': 'b3',
        'measuredAt': '2026-11-20T01:00:00.000Z',
        'weightKg': 70,
        'futureField': {'x': 1},
        'source': 'SOMETHING_NEW',
        'visceralFatLevel': 9.0, // 서버가 소수로 줘도 정수로
      });
      expect(m.source, MeasurementSource.MANUAL);
      expect(m.visceralFatLevel, 9);
    });

    test('withId 는 값은 그대로 id 만 바꾼다', () {
      final c = full.withId('new');
      expect(c.id, 'new');
      expect(c.toJson()..remove('id'), full.toJson()..remove('id'));
    });
  });

  group('BodyField', () {
    test('항목 표로 값을 읽고 기록을 만든다', () {
      final m = bodyMeasurementFrom(
        id: 'x',
        measuredAt: DateTime.utc(2026, 11, 1),
        values: {BodyField.weight: 70, BodyField.bmr: 1500.4, BodyField.visceralFat: 8},
        source: MeasurementSource.HEALTH_CONNECT,
      );
      expect(m.bmrKcal, 1500);
      expect(BodyField.bmr.of(m), 1500);
      expect(BodyField.weight.of(m), 70);
      expect(BodyField.protein.of(m), isNull);
      expect(BodyField.byKey('leanBodyMassKg'), BodyField.leanBodyMass);
      expect(BodyField.byKey('nope'), isNull);
    });

    test('범위는 서버 CHECK 와 같다', () {
      expect(BodyField.bodyFatMass.inRange(150), isTrue);
      expect(BodyField.bodyFatMass.inRange(151), isFalse);
      expect(BodyField.inbodyScore.inRange(0), isTrue);
      expect(BodyField.visceralFat.inRange(31), isFalse);
      expect(BodyField.mineral.inRange(0.4), isFalse);
    });
  });

  group('BodyOcrResult', () {
    test('계약 예시를 읽는다(LOW 구분, 모르는 키·값 무시)', () {
      final r = BodyOcrResult.fromJson({
        'fields': {
          'weightKg': {'value': 72.3, 'raw': '체중 72.3 kg', 'confidence': 'HIGH'},
          'bodyFatPct': {'value': 18.5, 'raw': '체지방률 18.5', 'confidence': 'LOW'},
          'proteinKg': {'value': 11.6, 'confidence': 'WEIRD'},
          'unknownField': {'value': 1, 'confidence': 'HIGH'},
          'broken': 'x',
          'bmrKcal': {'raw': '값 없음'},
        },
        'measuredAt': '2026-11-30T09:12:00+09:00',
        'bmi': 23.4,
        'warnings': [
          {'code': 'FAT_PCT_MISMATCH', 'message': '체지방률이 체지방량/체중과 맞지 않아요'},
        ],
        'futureTopLevel': 1,
      });
      expect(r.fields.keys, containsAll(['weightKg', 'bodyFatPct', 'proteinKg', 'unknownField']));
      expect(r.fields.containsKey('bmrKcal'), isFalse);
      expect(r.fields['weightKg']!.high, isTrue);
      expect(r.fields['bodyFatPct']!.high, isFalse);
      expect(r.fields['proteinKg']!.high, isFalse, reason: '모르는 confidence 는 조심 쪽(LOW)');
      expect(r.fields['weightKg']!.raw, '체중 72.3 kg');
      expect(r.measuredAt, DateTime.utc(2026, 11, 30, 0, 12));
      expect(r.bmi, 23.4);
      expect(r.warnings.single.code, 'FAT_PCT_MISMATCH');
      expect(r.nothingFound, isFalse);
    });

    test('빈 fields 는 nothingFound', () {
      final r = BodyOcrResult.fromJson({
        'fields': {},
        'warnings': [
          {'code': 'NOTHING_FOUND'},
        ],
      });
      expect(r.nothingFound, isTrue);
      expect(r.measuredAt, isNull);
      expect(r.warnings.single.code, 'NOTHING_FOUND');
    });

    test('measuredAt 형식이 이상해도 나머지는 살린다', () {
      final r = BodyOcrResult.fromJson({
        'fields': {
          'weightKg': {'value': 70, 'confidence': 'HIGH'},
        },
        'measuredAt': 'not-a-date',
      });
      expect(r.measuredAt, isNull);
      expect(r.fields, hasLength(1));
    });
  });
}
