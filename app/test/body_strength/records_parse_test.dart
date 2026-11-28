import 'package:fitlog/core/api/program_dto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('records parses server currentOneRm object', () {
    final r = ExerciseRecords.fromJson({
      'exerciseId': 'x',
      'formula': 'EPLEY',
      'currentOneRm': {'oneRmKg': 65.0, 'source': 'INFERRED', 'inferredFrom': 'b', 'inferenceRatio': 0.65},
    });
    expect(r.oneRmKg, 65.0);
    expect(r.oneRmSource, OneRmSource.INFERRED);
    expect(r.inferredFrom, 'b');
    expect(r.inferenceRatio, 0.65);
  });
}
