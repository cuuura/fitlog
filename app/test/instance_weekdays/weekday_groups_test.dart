import 'package:fitlog/features/programs/program_phase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final phased = <String, Object?>{
    'days': [
      for (final k in ['A1', 'B1', 'A1D', 'B1D', 'X']) {'key': k, 'name': k},
    ],
    'phases': [
      {'key': 'build', 'name': 'Build', 'weeks': 3, 'days': ['A1', 'B1']},
      {'key': 'recover', 'name': 'Recover', 'weeks': 1, 'days': ['A1D', 'B1D']},
    ],
  };
  final plain = <String, Object?>{
    'days': [
      for (final k in ['A', 'B']) {'key': k, 'name': k},
    ],
  };

  test('단계가 다르면 같은 요일을 써도 겹침이 아니다', () {
    expect(weekdaysConflict(phased, {'A1': 'MON', 'B1': 'TUE', 'A1D': 'MON', 'B1D': 'TUE'}), isFalse);
    expect(weekdaySiblings(phased, 'A1'), {'B1'});
    expect(weekdaySiblings(phased, 'X'), isEmpty);
  });

  test('같은 단계 안에서 겹치면 겹침이다', () {
    expect(weekdaysConflict(phased, {'A1': 'MON', 'B1': 'MON'}), isTrue);
  });

  test('단계가 없으면 전체가 한 묶음이다', () {
    expect(weekdaysConflict(plain, {'A': 'MON', 'B': 'MON'}), isTrue);
    expect(weekdaysConflict(plain, {'A': 'MON', 'B': 'TUE'}), isFalse);
    expect(weekdaySiblings(plain, 'A'), {'B'});
  });
}
