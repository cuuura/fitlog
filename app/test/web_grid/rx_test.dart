// 처방 칸 글 파서·표기와 정의 대응.
import 'package:fitlog/features/program_editor/table_editor/rx.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('처방 파서', () {
    test('퍼센트 x 횟수 여러 표기', () {
      for (final s in ['70%x5', '70% × 5', '70 % x 5', '70%X5', '70%*5']) {
        final r = parseRx(s);
        expect(r.kind, RxKind.pct, reason: s);
        expect(r.value, closeTo(0.7, 1e-9), reason: s);
        expect(r.reps, 5, reason: s);
        expect(r.amrap, isFalse);
      }
    });

    test('+ 는 AMRAP', () {
      final r = parseRx('90% × 3+');
      expect(r.reps, 3);
      expect(r.amrap, isTrue);
      expect(formatRx(r), '90% × 3+');
    });

    test('kg·맨몸·작업 무게', () {
      expect(formatRx(parseRx('100kgx5')), '100 kg × 5');
      expect(formatRx(parseRx('62,5 kg x 8')), '62.5 kg × 8');
      expect(formatRx(parseRx('100 x 5')), '100 kg × 5');
      expect(formatRx(parseRx('맨몸 × 10')), '맨몸 × 10');
      expect(formatRx(parseRx('BWx10')), '맨몸 × 10');
      expect(formatRx(parseRx('작업 80% x 5')), '작업 80% × 5');
      expect(parseRx('RPE8x5').kind, RxKind.rpe);
    });

    test('5x5@80% 는 세트 수·횟수·무게', () {
      final r = parseRx('5x5@80%');
      expect(r.count, 5);
      expect(r.reps, 5);
      expect(r.kind, RxKind.pct);
      expect(r.value, closeTo(0.8, 1e-9));
      final k = parseRx('3x8@60kg');
      expect(k.count, 3);
      expect(k.kind, RxKind.kg);
      expect(k.value, 60);
    });

    test('횟수만, 범위, 5x5 는 세트 수 x 횟수', () {
      expect(parseRx('8').kind, isNull);
      expect(parseRx('8').reps, 8);
      final r = parseRx('8~12');
      expect((r.reps, r.repsMax), (8, 12));
      expect(formatRx(parseRx('70% x 8-12')), '70% × 8~12');
      final c = parseRx('5x5');
      expect((c.count, c.reps, c.kind), (5, 5, null));
    });

    test('빈 칸·쉼은 skip', () {
      for (final s in ['', ' ', '쉼', '-', '—', 'rest']) {
        expect(parseRx(s).skip, isTrue, reason: '"$s"');
      }
      expect(formatRx(Rx.skipped), '쉼');
    });

    test('그 주 kg 더하기', () {
      final r = parseRx('65% × 5 +5kg');
      expect(r.addKg, 5);
      expect(formatRx(r), '65% × 5 +5kg');
    });

    test('오류', () {
      for (final s in ['abc', '70%x', '200%x5', 'x5', '70%x5x5x5', '10~5']) {
        expect(() => parseRx(s), throwsA(isA<RxFormatException>()), reason: s);
      }
    });

    test('휴식 파서·표기', () {
      expect(parseRestSec('3분'), 180);
      expect(parseRestSec('90초'), 90);
      expect(parseRestSec('90'), 90);
      expect(parseRestSec('1:30'), 90);
      expect(parseRestSec('1분 30초'), 90);
      expect(parseRestSec(''), isNull);
      expect(() => parseRestSec('abc'), throwsA(isA<RxFormatException>()));
      expect(formatRest(180), '3분');
      expect(formatRest(90), '1분 30초');
      expect(formatRest(45), '45초');
    });

    test('반올림: 가장 가까운 값, 동률은 내림', () {
      expect(roundToStep(61.25, 2.5), 60);
      expect(roundToStep(63.75, 2.5), 62.5);
      expect(roundToStep(63.8, 2.5), 65);
    });
  });

  group('정의 대응', () {
    test('주차 칸은 기본값과 다른 것만 weekly 에 적는다', () {
      final set = <String, dynamic>{
        'reps': 5,
        'load': {'type': 'PERCENT_TM', 'value': 0.65},
      };
      writeRx(set, 2, parseRx('70% × 3'));
      expect(set['weekly'], [
        {},
        {'value': 0.7, 'reps': 3},
      ]);
      expect(formatRx(effectiveRx(set, 1)), '65% × 5');
      expect(formatRx(effectiveRx(set, 2)), '70% × 3');
      writeRx(set, 2, parseRx('65% × 5'));
      expect(set.containsKey('weekly'), isFalse);
    });

    test('쉼은 skip, 다른 종류는 쓸 수 없음', () {
      final set = <String, dynamic>{
        'reps': 5,
        'load': {'type': 'PERCENT_TM', 'value': 0.65},
      };
      writeRx(set, 3, Rx.skipped);
      expect(formatRx(effectiveRx(set, 3)), '쉼');
      expect(() => writeRx(set, 1, parseRx('100kg x 5')), throwsA(isA<RxNotWritable>()));
      expect(() => writeRx(set, null, Rx.skipped), throwsA(isA<RxNotWritable>()));
    });

    test('kg 칸의 주차 변화는 addKg', () {
      final set = <String, dynamic>{
        'reps': 8,
        'load': {'type': 'FIXED', 'kg': 60},
      };
      writeRx(set, 3, parseRx('62.5 kg × 8'));
      expect((set['weekly'] as List)[2], {'addKg': 2.5});
      expect(formatRx(effectiveRx(set, 3)), '62.5 kg × 8');
    });

    test('AMRAP 켜기·끄기', () {
      final set = <String, dynamic>{
        'reps': 5,
        'load': {'type': 'WORKING'},
      };
      writeRx(set, null, parseRx('5+'));
      expect(set['amrap'], isTrue);
      writeRx(set, null, parseRx('5'));
      expect(set.containsKey('amrap'), isFalse);
    });
  });
}
