// 범위 선택·일괄 수정·채우기·붙여넣기·실행 취소·계산 무게 (위젯 없이 컨트롤러로).
import 'package:fitlog/features/program_editor/program_definition.dart';
import 'package:fitlog/features/program_editor/table_editor/grid_controller.dart';
import 'package:fitlog/features/program_editor/table_editor/grid_model.dart';
import 'package:fitlog/features/program_editor/table_editor/rx.dart';
import 'package:flutter_test/flutter_test.dart';

import 'grid_fixtures.dart';

GridController make(ProgramDef def, {Map<String, double> tm = const {}, int? notified}) =>
    GridController(def: def, baseline: deepCopy(def.json), onChanged: () {}, tm: tm);

void main() {
  late ProgramDef def;
  late GridController g;
  setUp(() {
    def = weekly();
    g = make(def);
  });

  test('줄·열 구성: 주차별이면 주 열, 아니면 한 열', () {
    expect(g.rows.length, 6); // 프레스 3 + BBB 1 + 친업 1 + 데드 1
    expect(g.layout.weekly, isTrue);
    expect(g.layout.weeks, 4);
    expect(g.layout.cols, 6); // 세트 수, 1~4주, 휴식
    final single = make(ProgramDef(fiveByFiveDef()));
    expect(single.layout.weekly, isFalse);
    expect(single.layout.cols, 3);
    expect(single.textAt(0, 1), '작업 × 5');
    expect(single.textAt(0, 0), '5');
  });

  test('범위 선택: Shift+이동·드래그, 선택 칸 수', () {
    g.select(0, 2);
    g.move(2, 1, extend: true);
    expect((g.r0, g.c0, g.r1, g.c1), (0, 2, 2, 3));
    expect(g.selectedCount, 6);
    expect(g.isSelected(1, 3), isTrue);
    expect(g.isSelected(3, 3), isFalse);
    g.move(0, 0);
    g.select(5, 5);
    g.move(1, 1); // 끝에서 더 못 감
    expect((g.focusRow, g.focusCol), (5, 5));
    g.select(1, 1);
    expect(g.selectedCount, 1);
  });

  test('+2.5% / −2.5%: % 칸만, kg 칸은 건너뜀', () {
    g.select(0, 2);
    g.select(2, 2, extend: true); // 2주 프레스 1~3세트
    final r = g.adjustPctSel(0.025);
    expect(r.ok, 3);
    expect(g.textAt(0, 2), '72.5% × 3');
    expect(g.textAt(1, 2), '82.5% × 3');
    expect(g.textAt(2, 2), '92.5% × 3+');
    g.adjustPctSel(-0.025);
    expect(g.textAt(0, 2), '70% × 3');
    // 친업(맨몸)은 % 아님
    g.select(4, 1);
    expect(g.selectionHasPct, isFalse);
    expect(g.adjustPctSel(0.025).ok, 0);
  });

  test('kg 칸 ±2.5kg', () {
    final k = make(ProgramDef(fiveByFiveDef()));
    k.select(1, 1);
    expect(k.selectionHasKg, isTrue);
    k.adjustKgSel(2.5);
    expect(k.textAt(1, 1), '102.5 kg × 5');
    k.adjustKgSel(-5);
    expect(k.textAt(1, 1), '97.5 kg × 5');
  });

  test('횟수 바꾸기·마지막 세트 + 켜고 끄기', () {
    g.select(0, 3);
    g.select(2, 3, extend: true);
    g.setRepsSel(4);
    expect(g.textAt(0, 3), '75% × 4');
    expect(g.textAt(2, 3), '95% × 4+'); // AMRAP(+)은 그대로 둔다
    // 마지막 세트(3번째) 2주: 90% × 3+ (기본 amrap)
    g.select(2, 2);
    expect(g.selectionAmrapOn, isTrue);
    g.toggleAmrapSel();
    expect(g.textAt(2, 2), '90% × 3');
    expect(g.textAt(2, 1), '85% × 5+'); // 다른 주는 그대로
    g.toggleAmrapSel();
    expect(g.textAt(2, 2), '90% × 3+');
  });

  test('아래·오른쪽 채우기', () {
    g.select(0, 1);
    g.select(2, 1, extend: true);
    g.fillDownSel(); // 1주: 65% × 5 를 아래로
    expect(g.textAt(1, 1), '65% × 5');
    expect(g.textAt(2, 1), '65% × 5');
    expect(effectiveRx(def.sets(0, 0)[2] as Json, 1).amrap, isFalse); // 복사한 글에 + 가 없으므로 그 주 AMRAP 이 꺼진다
    // 한 줄 선택이면 위 칸을 복사
    g.select(1, 2);
    g.fillDownSel();
    expect(g.textAt(1, 2), g.textAt(0, 2));
    // 오른쪽 채우기: 1주 → 2~4주
    g.select(0, 1);
    g.select(0, 4, extend: true);
    g.fillRightSel();
    expect([for (var c = 1; c <= 4; c++) g.textAt(0, c)], everyElement('65% × 5'));
    expect(def.sets(0, 0)[0].containsKey('weekly'), isFalse); // 기본값과 같으면 weekly 가 사라진다
  });

  test('지우기: 주차 칸은 쉼, 휴식 칸은 비움', () {
    g.select(0, 2);
    g.clear();
    expect(g.textAt(0, 2), '쉼');
    g.select(0, 5);
    g.clear();
    expect(g.textAt(0, 5), '');
    expect(def.sets(0, 0)[0].containsKey('restSec'), isFalse);
    // 단일 열 프로그램의 처방 칸은 못 비움
    final k = make(ProgramDef(fiveByFiveDef()));
    k.select(0, 1);
    expect(k.clear().failed, 1);
    expect(k.textAt(0, 1), '작업 × 5');
  });

  test('칸에 글 넣기: 잘못된 글은 false 이고 바뀌지 않음', () {
    expect(g.setCell(0, 1, '70%x5'), isTrue);
    expect(g.textAt(0, 1), '70% × 5');
    expect(g.setCell(0, 1, 'abc'), isFalse);
    expect(g.textAt(0, 1), '70% × 5');
    expect(g.setCell(0, 1, '100kg x 5'), isFalse); // % 줄에 kg 를 주차 칸으로는 못 넣는다
    expect(g.setCell(0, 0, '4'), isTrue);
    expect(def.sets(0, 0)[0]['count'], 4);
    expect(g.setCell(0, 0, '0'), isFalse);
    expect(g.setCell(0, 5, '2분'), isTrue);
    expect(def.sets(0, 0)[0]['restSec'], 120);
  });

  test('붙여넣기: 탭 격자를 그 자리에, 한 칸을 여러 칸에, 넘치면 줄 추가', () {
    g.select(0, 1);
    var r = g.pasteGrid([
      ['60% x 5', '65% x 5'],
      ['70% x 5', '75% x 5'],
    ]);
    expect(r.res.ok, 4);
    expect(g.textAt(0, 1), '60% × 5');
    expect(g.textAt(1, 2), '75% × 5');
    // 한 칸 → 선택 범위 전체
    g.select(0, 3);
    g.select(1, 4, extend: true);
    g.pasteGrid([
      ['80%x3'],
    ]);
    expect([g.textAt(0, 3), g.textAt(0, 4), g.textAt(1, 3), g.textAt(1, 4)], everyElement('80% × 3'));
    // 모르는 칸은 건너뜀
    g.select(0, 1);
    r = g.pasteGrid([
      ['xyz', '66% x 5'],
    ]);
    expect((r.res.ok, r.res.failed), (1, 1));
    // 넘침
    g.select(5, 1);
    final grid = [
      ['70% x 5'],
      ['70% x 5'],
      ['70% x 5'],
    ];
    expect(g.overflowRows(grid), 2);
    final before = g.rows.length;
    final r2 = g.pasteGrid(grid, addRows: true);
    expect(r2.added, 2);
    expect(g.rows.length, before + 2);
    expect(g.textAt(before + 1, 1), '70% × 5');
  });

  test('복사 글은 탭·줄바꿈 구분(엑셀 호환)', () {
    g.select(0, 0);
    g.select(1, 2, extend: true);
    expect(g.copyText(), '1\t65% × 5\t70% × 3\n1\t75% × 5\t80% × 3');
  });

  test('실행 취소·다시 실행(편집기 전체 스냅숏)', () {
    final before = def.toJson();
    g.setCell(0, 1, '50%x5');
    g.select(0, 2);
    g.adjustPctSel(0.1);
    expect(g.canUndo, isTrue);
    g.undo();
    expect(g.textAt(0, 2), '70% × 3');
    expect(g.textAt(0, 1), '50% × 5');
    g.undo();
    expect(def.toJson(), before);
    expect(g.canUndo, isFalse);
    g.redo();
    expect(g.textAt(0, 1), '50% × 5');
    g.redo();
    expect(g.textAt(0, 2), '80% × 3');
    // 새 고치기는 다시 실행 기록을 지운다
    g.undo();
    g.setCell(0, 0, '2');
    expect(g.canRedo, isFalse);
  });

  test('밖(3단 보기)에서 고친 것도 한 번의 실행 취소로 되돌린다', () {
    def.exercise(0, 0)['accessory'] = true; // 3단 보기에서 고친 것
    g.sync();
    g.setCell(0, 1, '50%x5');
    g.undo();
    expect(def.exercise(0, 0)['accessory'], isTrue);
    g.undo();
    expect(def.exercise(0, 0).containsKey('accessory'), isFalse);
  });

  test('바뀐 칸 수: 저장된 상태와 다른 칸', () {
    expect(g.changedCount, 0);
    g.setCell(0, 1, '50%x5');
    g.setCell(1, 2, '70%x3');
    expect(g.changedCount, 2);
    expect(g.isChanged(g.rows[0], 1), isTrue);
    expect(g.isChanged(g.rows[0], 2), isFalse);
    g.setCell(0, 1, '65%x5'); // 원래대로
    expect(g.changedCount, 1);
    g.duplicateRow(); // 새 줄: 칸 전부 바뀐 칸
    expect(g.changedCount, greaterThan(5));
  });

  test('접기·한 날만 보기', () {
    g.toggleDay(0);
    expect(g.rows.length, 1);
    g.toggleDay(0);
    g.showOnly(1);
    expect(g.rows.length, 1);
    expect(g.rows.single.d, 1);
    g.showOnly(null);
    expect(g.rows.length, 6);
  });

  test('주 열 추가', () {
    final k = make(ProgramDef(fiveByFiveDef()));
    k.addWeek();
    expect(k.layout.weekly, isTrue);
    expect(k.layout.weeks, 2);
    k.setCell(0, 2, '작업 80% × 5'); // 기본이 작업 무게라 % 만 바꿀 수 있다
    expect(k.textAt(0, 2), '작업 80% × 5');
    expect(k.def.sets(0, 0)[0]['weekly'], [
      {},
      {'value': 0.8},
    ]);
  });

  test('줄 복제·삭제·종목 추가', () {
    g.select(0, 1);
    g.duplicateRow();
    expect(g.rows.length, 7);
    expect(def.sets(0, 0).length, 4);
    g.deleteRow();
    expect(g.rows.length, 6);
    g.select(5, 1);
    g.addExercise(squatId, nameForKey: 'Squat');
    expect(def.exercises(1).length, 2);
    expect(g.rows.length, 7);
    expect(def.liftExerciseId(def.exercise(1, 1)['lift'] as String), squatId);
  });

  group('계산된 무게', () {
    test('TM × % 를 roundingKg 로 반올림, TM 을 모르면 null', () {
      final k = make(def, tm: {'ohp': 60});
      expect(computeKgFor(def, k.rows[0], 2, tm: k.tmAll), 42.5); // 60×0.70=42 → 42.5
      expect(computeKgFor(def, k.rows[1], 2, tm: k.tmAll), 47.5); // 48 → 47.5
      expect(computeKgFor(def, k.rows[2], 2, tm: k.tmAll), 55); // 54 → 55
      expect(computeKgFor(def, k.rows[5], 1, tm: k.tmAll), isNull); // 데드 TM 모름
      expect(computeKgFor(def, k.rows[4], 1, tm: k.tmAll), isNull); // 맨몸
    });

    test('입력해 본 TM, tmFrom, 반올림 단위', () {
      def.lifts['sumo'] = {
        'exercise': {'id': dlId},
        'tmFrom': 'dl',
      };
      def.json['roundingKg'] = 5;
      final k = make(def);
      k.setTmInput('dl', 100);
      expect(tmOf(def, 'sumo', k.tmAll), 100);
      expect(computeKgFor(def, k.rows[5], 1, tm: k.tmAll), 65);
      expect(computeKgFor(def, k.rows[5], 2, tm: k.tmAll), 70);
      k.setTmInput('dl', null);
      expect(computeKgFor(def, k.rows[5], 1, tm: k.tmAll), isNull);
    });

    test('addKg 가 있는 주', () {
      final set = <String, dynamic>{
        'reps': 5,
        'load': {'type': 'PERCENT_TM', 'value': 0.7},
        'weekly': [
          {},
          {'addKg': 5},
        ],
      };
      final d = ProgramDef({
        'lifts': {
          'a': {'exercise': {'id': 'x'}},
        },
        'days': [
          {
            'key': 'A',
            'name': 'a',
            'exercises': [
              {
                'lift': 'a',
                'sets': [set],
              },
            ],
          },
        ],
      });
      expect(computeKg(d, 'a', effectiveRx(set, 2), tm: {'a': 100}), 75);
    });
  });

  group('주차 열 ↔ 정의 필드', () {
    test('weekly 의 skip·count·repsMax·addKg 도 칸에 보인다', () {
      final set = <String, dynamic>{
        'reps': 8,
        'repsMax': 12,
        'load': {'type': 'PERCENT_TM', 'value': 0.6},
        'weekly': [
          {},
          {'skip': true},
          {'addKg': -5, 'reps': 10, 'repsMax': 12},
        ],
      };
      expect(formatRx(effectiveRx(set, 1)), '60% × 8~12');
      expect(formatRx(effectiveRx(set, 2)), '쉼');
      expect(formatRx(effectiveRx(set, 3)), '60% × 10~12 -5kg');
    });
  });
}
