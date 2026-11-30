import 'package:fitlog/core/api/dto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pull skips entities this app version does not know', () {
    final r = PullResult.fromJson({
      'changes': [
        {'entity': 'future_thing', 'id': 'a', 'op': 'UPSERT', 'clientUpdatedAt': '2026-11-28T00:00:00Z'},
        {'entity': 'body_measurement', 'id': 'b', 'op': 'DELETE', 'clientUpdatedAt': '2026-11-28T00:00:00Z'},
      ],
      'nextSince': 5,
      'hasMore': false,
    });
    expect(r.changes.map((c) => c.id), ['b']);
    expect(r.nextSince, 5);
  });
}
