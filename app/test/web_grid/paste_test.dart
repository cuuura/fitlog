// 시트에서 붙여넣기: 형식 인식, 종목 이름 맞추기, 정의로 만들기, CSV 왕복.
import 'dart:convert';

import 'package:fitlog/features/program_editor/program_definition.dart';
import 'package:fitlog/features/program_editor/table_editor/paste_import.dart';
import 'package:fitlog/features/program_editor/table_editor/table_csv.dart';
import 'package:fitlog/features/program_editor/table_editor/table_text.dart';
import 'package:flutter_test/flutter_test.dart';

import 'grid_fixtures.dart';

const mockupText = '''Day\tLift\tSet\tW1\tW2\tW3\tW4
1\tOHP\t1\t65%x5\t70%x3\t75%x5\t40%x5
1\tOHP\t2\t75%x5\t80%x3\t85%x3\t50%x5
1\tOHP\t3\t85%x5+\t90%x3+\t95%x1+\t60%x5
1\tOHP BBB\t5\t50%x10\t50%x10\t50%x10
1\tChin-up\t5\tBWx10\tBWx10\tBWx10\tBWx5
2\tDeadlift\t1\t65%x5\t70%x3\t75%x5\t40%x5
2\tPendlay row\t5\t60kgx8\t60kgx8\t62.5kgx8\t''';

/// 정의에서 종목 id·구분·세트만 뽑는다(종목 키·날 키는 달라도 같은 프로그램).
List<Object?> shape(ProgramDef d) => [
  for (var i = 0; i < d.days.length; i++)
    {
      'name': d.day(i)['name'],
      'exercises': [
        for (var e = 0; e < d.exercises(i).length; e++)
          {
            'id': d.liftExerciseId(d.exercise(i, e)['lift'] as String),
            'accessory': d.exercise(i, e)['accessory'] == true,
            'sets': d.sets(i, e),
          },
      ],
    },
];

PasteDraft draftOf(String text, NameMatcher m) {
  final t = readPaste(text)!;
  final d = buildDraft(t);
  matchNames(d, m);
  return d;
}

void main() {
  final matcher = NameMatcher(exerciseOptions);

  group('형식 인식', () {
    test('주차별 표 · 머리글 있음 · 탭 구분', () {
      final t = readPaste(mockupText)!;
      expect(t.hasHeader, isTrue);
      expect(t.delimiter, '\t');
      expect(t.isWeekly, isTrue);
      expect(t.weeks, 4);
      expect([for (final r in t.roles) r.id], ['day', 'lift', 'setIndex', 'week:1', 'week:2', 'week:3', 'week:4']);
      final d = buildDraft(t);
      expect(d.days.map((x) => x.name), ['1일차', '2일차']);
      expect(d.rowCount, 7);
      expect(d.weeks, 4);
      // OHP 세 줄은 세트 번호 1,2,3 → 줄마다 1세트, BBB 는 '5' → 세트 수 5
      final ohp = d.days[0].exercises[0];
      expect(ohp.sets.map((s) => s.count), [1, 1, 1]);
      expect(d.days[0].exercises[1].sets.single.count, 5);
      // 비어 있는 4주 칸은 쉼
      expect(d.days[0].exercises[1].sets.single.rx.last.skip, isTrue);
    });

    test('쉼표 구분 · 머리글 없음 · 세트 목록', () {
      const text = '1,Squat,5,100kg\n1,Squat,5,100kg\n1,Squat,5,100kg\n1,Bench,8,60kg';
      final t = readPaste(text)!;
      expect(t.hasHeader, isFalse);
      expect(t.delimiter, ',');
      final roles = [for (final r in t.roles) r.id];
      expect(roles.first, 'day');
      expect(roles[1], 'lift');
    });

    test('세트 목록(머리글 있음)은 같은 줄을 세트 수로 합친다', () {
      const text = 'Day,Lift,Set,Reps,Weight\n1,Squat,1,5,100\n1,Squat,2,5,100\n1,Squat,3,5,100\n1,Squat,4,3,110';
      final t = readPaste(text)!;
      expect(t.isWeekly, isFalse);
      final d = buildDraft(t);
      final sets = d.days.single.exercises.single.sets;
      expect(sets.map((s) => s.count), [3, 1]);
      final def = ProgramDef.blank();
      d.days.single.exercises.single.exerciseId = squatId;
      applyDraft(def, d, PasteMode.newProgram, name: 'x');
      expect(def.sets(0, 0), [
        {
          'count': 3,
          'reps': 5,
          'load': {'type': 'FIXED', 'kg': 100.0},
        },
        {
          'reps': 3,
          'load': {'type': 'FIXED', 'kg': 110.0},
        },
      ]);
    });

    test('열 뜻을 고치면 다시 읽는다', () {
      final t = readPaste(mockupText)!;
      t.roles[3] = const PasteCol('ignore');
      final d = buildDraft(t);
      expect(d.weeks, 4); // W2~W4 가 남아 있어 최대 주 번호는 그대로
      expect(d.days[0].exercises[0].sets[0].rx.first.skip, isTrue);
    });

    test('큰따옴표 칸과 BOM', () {
      final g = parseTsv('a\t"b\tc"\n"d""e"\tf');
      expect(g, [
        ['a', 'b\tc'],
        ['d"e', 'f'],
      ]);
      expect(readPaste('﻿날,종목,처방\n1,스쿼트,"5x5@80%"'), isNotNull);
    });

    test('빈 글은 null', () {
      expect(readPaste('  \n '), isNull);
    });
  });

  group('종목 이름 맞추기', () {
    test('대소문자·공백·기호를 무시한 영어 이름, 한글 이름', () {
      expect(matcher.exact('deadlift')?.id, dlId);
      expect(matcher.exact('  DEAD LIFT ')?.id, dlId);
      expect(matcher.exact('chin up')?.id, chinId);
      expect(matcher.exact('Chin-up')?.id, chinId);
      expect(matcher.exact('오버헤드프레스')?.id, ohpId);
      expect(matcher.exact('Overhead  Press')?.id, ohpId);
    });

    test('별칭과 첫 낱말', () {
      expect(matcher.exact('OHP')?.id, ohpId);
      expect(matcher.exact('DL')?.id, dlId);
      expect(matcher.exact('OHP BBB'), isNull);
      expect(matcher.byFirstWord('OHP BBB')?.id, ohpId);
    });

    test('못 찾으면 비슷한 순서로 추천', () {
      expect(matcher.exact('Squatt'), isNull);
      expect(matcher.suggest('Squatt').first.id, squatId);
      expect(matcher.suggest('Barbell rowing').first.id, rowId);
      expect(matcher.suggest('zzzzz'), isNotEmpty);
    });

    test('붙여넣기 전체: 맞춘 것·못 맞춘 것, 고르면 해결', () {
      final t = readPaste('날,종목,처방\n1,OHP,65% x 5\n1,Cable fly,3x12@20kg')!;
      final d = buildDraft(t);
      final matched = matchNames(d, matcher);
      expect(matched.keys, ['OHP']);
      expect(d.unresolved, ['Cable fly']);
      d.assign('Cable fly', rowId);
      expect(d.unresolved, isEmpty);
      final def = ProgramDef.blank();
      applyDraft(def, d, PasteMode.newProgram, name: '새 것');
      expect(def.json['name'], '새 것');
      expect(def.days.length, 1);
      expect(def.sets(0, 1), [
        {
          'count': 3,
          'reps': 12,
          'load': {'type': 'FIXED', 'kg': 20.0},
        },
      ]);
    });

    test('기억한 이름은 다음에도 자동', () {
      rememberedNames[normName('내 로우')] = rowId;
      expect(matcher.exact('내  로우')?.id, rowId);
      rememberedNames.clear();
    });
  });

  group('정의로 만들기', () {
    test('목업 예: 주차별 표 → 날 2개·4주', () {
      final d = draftOf(mockupText, matcher);
      expect(d.unresolved, isEmpty); // Pendlay row 는 별칭으로 바벨 로우
      final def = ProgramDef.blank();
      final warnings = applyDraft(def, d, PasteMode.newProgram, name: '5/3/1');
      expect(warnings, isEmpty);
      expect(def.json['cycleWeeks'], 4);
      expect(def.days.length, 2);
      // OHP 1세트: 65% 5회, 2주 70% 3회…
      final s0 = def.sets(0, 0)[0] as Json;
      expect(s0['load'], {'type': 'PERCENT_TM', 'value': 0.65});
      expect(s0['reps'], 5);
      expect(s0['weekly'], [
        {},
        {'value': 0.7, 'reps': 3},
        {'value': 0.75},
        {'value': 0.4},
      ]);
      // 3세트는 AMRAP
      final s2 = def.sets(0, 0)[2] as Json;
      expect(s2['amrap'], isTrue);
      expect((s2['weekly'] as List)[3], {'value': 0.6, 'amrap': false});
      // BBB(두 번째 종목 줄)는 5세트, 4주는 쉼
      final bbb = def.sets(0, 1).single as Json;
      expect(bbb['count'], 5);
      expect((bbb['weekly'] as List).last, {'skip': true});
      // 친업은 맨몸
      expect((def.sets(0, 2).single as Json)['load'], {'type': 'BODYWEIGHT'});
      // 2일 로우: kg 가 주마다 달라짐 → addKg
      final row = def.sets(1, 1).single as Json;
      expect(row['load'], {'type': 'FIXED', 'kg': 60.0});
      expect((row['weekly'] as List)[2], {'addKg': 2.5});
      expect((row['weekly'] as List)[3], {'skip': true});
    });

    test('지금 프로그램에 날로 추가 / 바꾸기', () {
      final d = draftOf(mockupText, matcher);
      final def = weekly();
      applyDraft(def, d, PasteMode.addDays);
      expect(def.days.length, 4);
      expect(def.days.last['name'], '2일차');
      final d2 = draftOf(mockupText, matcher);
      applyDraft(def, d2, PasteMode.replace);
      expect(def.days.length, 2);
      expect(def.json['name'], '5/3/1 풍'); // 이름은 그대로
      // 같은 종목은 키를 다시 쓴다(ohp)
      expect(def.exercise(0, 0)['lift'], 'ohp');
    });

    test('알아듣지 못한 칸은 경고하고 쉼으로', () {
      final d = draftOf('날,종목,1주,2주\n1,OHP,65%x5,뭔지모름', matcher);
      expect(d.warnings, hasLength(1));
      expect(d.days.single.exercises.single.sets.single.rx.last.skip, isTrue);
    });
  });

  group('CSV 왕복', () {
    String csvOf(ProgramDef def) => buildTableCsv(def, labelOf: (k) => labelFor(def, k));

    test('BOM 이 붙고 머리글·열이 표 그대로', () {
      final csv = csvOf(weekly());
      expect(csv.startsWith('﻿'), isTrue);
      final lines = const LineSplitter().convert(csv.substring(1));
      expect(lines.first, '날,순서,종목,구분,세트 수,1주,2주,3주,4주,휴식');
      expect(lines[1], '프레스,1,오버헤드 프레스,메인,1,65% × 5,70% × 3,75% × 5,40% × 5,3분');
      expect(lines[4], '프레스,2,오버헤드 프레스,보조,5,50% × 10,50% × 10,55% × 10,쉼,1분 30초');
      expect(lines.length, 1 + 6);
    });

    test('주차별 프로그램: 내보낸 CSV 를 붙여넣으면 같은 프로그램', () {
      final def = weekly();
      final text = csvOf(def);
      final d = draftOf(text, matcher);
      expect(d.unresolved, isEmpty);
      final back = ProgramDef.blank();
      applyDraft(back, d, PasteMode.newProgram, name: def.json['name'] as String);
      expect(shape(back), shape(def));
      expect(back.json['cycleWeeks'], 4);
    });

    test('주차 변화 없는 5x5 도 왕복(처방 한 열)', () {
      final def = ProgramDef(fiveByFiveDef());
      final csv = csvOf(def);
      expect(const LineSplitter().convert(csv.substring(1)).first, '날,순서,종목,구분,세트 수,처방,휴식');
      final back = ProgramDef.blank();
      applyDraft(back, draftOf(csv, matcher), PasteMode.newProgram, name: '5x5');
      expect(shape(back), shape(def));
      expect(back.json.containsKey('cycleWeeks'), isFalse);
    });

    test('같은 종목이 날 안에서 두 번 나와도(메인·보조) 왕복', () {
      final def = weekly();
      final back = ProgramDef.blank();
      applyDraft(back, draftOf(csvOf(def), matcher), PasteMode.newProgram, name: 'x');
      expect(back.exercises(0).length, 3);
      expect(back.exercise(0, 1)['accessory'], isTrue);
    });
  });
}
