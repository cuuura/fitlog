// 가운데 입력칸(centered) 스텝 필드, 세트 표, 세트 시트.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/ui/set_sheet.dart';
import 'package:fitlog/core/ui/set_table.dart';
import 'package:fitlog/core/ui/weight_step.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

class _Entry implements SetSheetEntry {
  _Entry(
    this.keyId, {
    String w = '',
    String r = '',
    String rm = '',
    String rr = '',
    this.warmup = false,
  }) : weight = TextEditingController(text: w),
       reps = TextEditingController(text: r),
       repsMax = TextEditingController(text: rm),
       rir = TextEditingController(text: rr);
  @override
  final String keyId;
  @override
  final TextEditingController weight, reps, repsMax, rir;
  @override
  bool warmup;
}

Widget _stepHost({double width = 320, double scale = 1}) {
  final w = TextEditingController(text: '60'),
      r = TextEditingController(text: '8');
  return host(
    MediaQuery(
      data: MediaQueryData(
        size: Size(width, 600),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              WeightStepField(
                centered: true,
                fieldKey: const Key('w'),
                stepKey: (c) => Key('w-$c'),
                controller: w,
                unit: WeightUnit.KG,
              ),
              RepsStepField(
                centered: true,
                fieldKey: const Key('r'),
                stepKey: (c) => Key('r-$c'),
                controller: r,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('centered 스텝 필드', () {
    testWidgets('−는 칸 왼쪽(큰 값부터), +는 오른쪽(작은 값부터)', (t) async {
      await t.pumpWidget(_stepHost());
      final field = t.getCenter(find.byKey(const Key('w'))).dx;
      final order = [
        for (final c in ['m5', 'm1', 'm0.5'])
          t.getCenter(find.byKey(Key('w-$c'))).dx,
      ];
      expect(
        order[0] < order[1] && order[1] < order[2] && order[2] < field,
        isTrue,
      );
      final plus = [
        for (final c in ['p0.5', 'p1', 'p5'])
          t.getCenter(find.byKey(Key('w-$c'))).dx,
      ];
      expect(field < plus[0] && plus[0] < plus[1] && plus[1] < plus[2], isTrue);
      expect(
        find.byKey(const Key('r-m0.5')),
        findsNothing,
        reason: '횟수에 소수 단위 없음',
      );
      final rf = t.getCenter(find.byKey(const Key('r'))).dx;
      expect(t.getCenter(find.byKey(const Key('r-m1'))).dx < rf, isTrue);
      expect(t.getCenter(find.byKey(const Key('r-p1'))).dx > rf, isTrue);
      expect(
        t.getSize(find.byKey(const Key('w-p5'))).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('버튼이 값을 가감하고 직접 입력도 된다', (t) async {
      await t.pumpWidget(_stepHost());
      await t.tap(find.byKey(const Key('w-p5')));
      await t.tap(find.byKey(const Key('w-m0.5')));
      expect(
        t.widget<TextField>(find.byKey(const Key('w'))).controller!.text,
        '64.5',
      );
      await t.tap(find.byKey(const Key('r-m5')));
      await t.tap(find.byKey(const Key('r-p1')));
      expect(
        t.widget<TextField>(find.byKey(const Key('r'))).controller!.text,
        '4',
      );
      await t.enterText(find.byKey(const Key('r')), '12');
      expect(
        t.widget<TextField>(find.byKey(const Key('r'))).controller!.text,
        '12',
      );
    });

    testWidgets('320dp · 글자 1.3배에서 넘치지 않는다', (t) async {
      await t.pumpWidget(_stepHost(width: 320, scale: 1.3));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  });

  group('SetTable', () {
    testWidgets('줄 탭·선택 배경·추가 버튼', (t) async {
      final taps = <int>[];
      var added = 0;
      await t.pumpWidget(
        host(
          Scaffold(
            body: SetTable(
              setHeader: '세트',
              weightHeader: 'kg',
              repsHeader: '회',
              lastHeader: 'RIR',
              rows: [
                const SetTableRowData(
                  id: 'a',
                  label: 'W1',
                  weight: '40',
                  reps: '10',
                  warmup: true,
                  rowKey: Key('row-a'),
                ),
                const SetTableRowData(
                  id: 'b',
                  label: '1',
                  weight: '80',
                  reps: '8–10',
                  last: '2',
                  selected: true,
                  rowKey: Key('row-b'),
                ),
              ],
              onRowTap: taps.add,
              onReorder: (_, _) {},
              addLabel: '세트 추가',
              addHint: '80 × 8–10 복사',
              onAdd: () => added++,
              addKey: const Key('add'),
            ),
          ),
        ),
      );
      expect(find.text('8–10'), findsOneWidget);
      expect(find.text('W1'), findsOneWidget);
      await t.tap(find.byKey(const Key('row-b')));
      await t.tap(find.byKey(const Key('add')));
      expect(taps, [1]);
      expect(added, 1);
      Color? bg(String k) => t
          .widget<Material>(
            find
                .ancestor(
                  of: find.byKey(Key(k)),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color;
      expect(bg('row-b'), isNot(Colors.transparent));
      expect(bg('row-a'), Colors.transparent);
    });

    test('setOrdinals: 워밍업·본 세트를 따로 센다', () {
      expect(setOrdinals([true, true, false, false, false]), [1, 2, 1, 2, 3]);
    });
  });

  group('SetSheet', () {
    testWidgets('아래 세트에도 같은 값 적용: 같은 종류만, 다음 세트로 이동', (t) async {
      final es = [
        _Entry('0', w: '40', r: '10', warmup: true),
        _Entry('1', w: '80', r: '8'),
        _Entry('2', w: '70', r: '5'),
        _Entry('3', w: '60', r: '5'),
      ];
      var changes = 0;
      final index = <int>[];
      await t.pumpWidget(
        opener(
          (c) => showSetSheet(
            c,
            initialIndex: 1,
            count: () => es.length,
            entryAt: (i) => es[i],
            titleOf: (i) => '세트 ${i + 1}',
            exerciseName: '스쿼트',
            unit: WeightUnit.KG,
            keyPrefix: 'x',
            onChanged: () => changes++,
            onIndexChanged: index.add,
          ),
        ),
      );
      await open(t);
      expect(find.text('세트 2'), findsOneWidget);
      await t.tap(find.byKey(const Key('x-set-apply-below')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('x-w-p5-1')));
      await t.pumpAndSettle();
      expect([for (final e in es) e.weight.text], ['40', '85', '85', '85']);
      expect([for (final e in es) e.reps.text], ['10', '8', '8', '8']);
      expect(changes, greaterThan(0));
      // 자세히: 접힌 요약 -> 펼쳐 RIR 칩
      expect(find.text('없음'), findsOneWidget);
      await t.tap(find.byKey(const Key('x-set-details')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('x-rir-1-2')));
      await t.pumpAndSettle();
      expect([for (final e in es) e.rir.text], ['', '2', '2', '2']);
      await t.tap(find.byKey(const Key('x-set-next')));
      await t.pumpAndSettle();
      expect(find.text('세트 3'), findsOneWidget);
      expect(index, [2]);
      await t.tap(find.byKey(const Key('x-set-done')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('x-set-done')), findsNothing);
    });

    testWidgets('휴지통은 onDelete를 부르고 시트를 닫는다', (t) async {
      final es = [_Entry('0', w: '40'), _Entry('1', w: '50')];
      int? deleted;
      await t.pumpWidget(
        opener(
          (c) => showSetSheet(
            c,
            initialIndex: 1,
            count: () => es.length,
            entryAt: (i) => es[i],
            titleOf: (i) => '$i',
            exerciseName: 'x',
            unit: WeightUnit.LB,
            keyPrefix: 'x',
            onDelete: (i) => deleted = i,
          ),
        ),
      );
      await open(t);
      expect(find.text('lb'), findsOneWidget);
      await t.tap(find.byKey(const Key('x-remove-set-1')));
      await t.pumpAndSettle();
      expect(deleted, 1);
      expect(find.byKey(const Key('x-set-done')), findsNothing);
    });
  });
}
