// 표 보기(넓은 웹 편집기 안): 보기 전환, 키보드·선택, 일괄 막대, 붙여넣기 대화상자, CSV, 저장.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/export/export_saver.dart';
import 'package:fitlog/features/program_editor/editor_common.dart';
import 'package:fitlog/features/program_editor/program_definition.dart';
import 'package:fitlog/features/program_editor/program_editor_page.dart';
import 'package:fitlog/features/program_editor/table_editor/grid_controller.dart';
import 'package:fitlog/features/program_editor/table_editor/table_editor.dart';
import 'package:fitlog/features/session/session_controller.dart' show deviceTimezoneProvider;
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixed_providers.dart';
import 'grid_fixtures.dart';

class _FakeSaver implements ExportSaver {
  final saved = <({String fileName, String content, String mimeType})>[];
  @override
  Future<void> save({required String fileName, required String content, required String mimeType}) async =>
      saved.add((fileName: fileName, content: content, mimeType: mimeType));
}

Exercise _ex(String id, String ko, String en, Muscle m) =>
    Exercise(id: id, nameKo: ko, nameEn: en, type: ExerciseType.BARBELL, primaryMuscle: m, builtIn: true, updatedAt: DateTime.utc(2026));

Future<void> _key(WidgetTester t, LogicalKeyboardKey k, {bool ctrl = false, bool shift = false, String? character}) async {
  if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyDownEvent(k, character: character);
  await t.sendKeyUpEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pump();
}

String _cell(WidgetTester t, int d, int e, int s, int c) {
  final f = find.byKey(Key('grid-cell-$d-$e-$s-$c'));
  final texts = t.widgetList<Text>(find.descendant(of: f, matching: find.byType(Text))).map((x) => x.data ?? '').toList();
  if (texts.isEmpty) return '';
  return texts.first == '—' ? '쉼' : texts.first;
}

void main() {
  late MemoryProgramRepository repo;
  late _FakeSaver saver;
  String? clipboard;

  Future<void> pump(WidgetTester t, {bool web = true, Map<String, Object?>? def, double width = 1400}) async {
    t.view.physicalSize = Size(width, 1000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
        return null;
      }
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    clipboard = null;
    saver = _FakeSaver();
    repo = MemoryProgramRepository();
    repo.programs['p1'] = Program(id: 'p1', name: '5/3/1 풍', builtIn: false, dayCount: 2, definition: def ?? weeklyDef());
    final router = GoRouter(
      initialLocation: '${Routes.programEditor}?programId=p1',
      routes: [
        GoRoute(path: Routes.programs, builder: (_, _) => const Scaffold(body: Text('programs-page'))),
        GoRoute(
          path: Routes.pickExercise,
          builder: (c, _) => Scaffold(body: TextButton(key: const Key('pick-squat'), onPressed: () => c.pop(squatId), child: const Text('스쿼트 고르기'))),
        ),
        GoRoute(path: Routes.programEditor, builder: (_, s) => ProgramEditorPage(programId: s.uri.queryParameters['programId'])),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          isWebProvider.overrideWithValue(web),
          authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
          settingsProvider.overrideWith(() => FixedSettings()),
          programRepositoryProvider.overrideWithValue(repo),
          exportSaverProvider.overrideWithValue(saver),
          exerciseRepositoryProvider.overrideWithValue(
            MemoryExerciseRepository(
              seed: [
                _ex(ohpId, '오버헤드 프레스', 'Overhead Press', Muscle.SHOULDERS),
                _ex(dlId, '데드리프트', 'Deadlift', Muscle.BACK),
                _ex(chinId, '친업', 'Chin-up', Muscle.BACK),
                _ex(rowId, '바벨 로우', 'Barbell Row', Muscle.BACK),
                _ex(squatId, '스쿼트', 'Squat', Muscle.QUADS),
              ],
            ),
          ),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 26, 3)),
          deviceTimezoneProvider.overrideWithValue(() async => 'Asia/Seoul'),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> openTable(WidgetTester t) async {
    await t.tap(find.byKey(const Key('view-table')));
    await t.pumpAndSettle();
  }

  Future<void> tapCell(WidgetTester t, int d, int e, int s, int c) async {
    await t.tap(find.byKey(Key('grid-cell-$d-$e-$s-$c')));
    await t.pump(const Duration(milliseconds: 400)); // 두 번 누르기 판정 시간
  }

  String selText(WidgetTester t) => t.widget<Text>(find.byKey(const Key('grid-selection-text'))).data!;

  testWidgets('웹이 아니면 보기 전환이 없다(모바일 편집기 그대로)', (t) async {
    await pump(t, web: false);
    expect(find.byKey(const Key('editor-view-switch')), findsNothing);
    expect(find.byKey(const Key('table-editor')), findsNothing);
  });

  testWidgets('3단 보기 ↔ 표 보기: 표에서 고친 내용이 3단에 그대로, 되돌아가도 유지', (t) async {
    await pump(t);
    expect(find.byKey(const Key('wide-editor')), findsOneWidget);
    expect(find.byKey(const Key('table-editor')), findsNothing);
    await openTable(t);
    expect(find.byKey(const Key('table-editor')), findsOneWidget);
    // 열 머리글: 세트 수, 1~4주, 휴식
    expect(find.descendant(of: find.byKey(const Key('grid-header')), matching: find.text('4주')), findsOneWidget);
    expect(_cell(t, 0, 0, 0, 1), '65% × 5');
    expect(_cell(t, 0, 0, 1, 2), '80% × 3');
    // 접힘: 둘째 날
    expect(find.text('2 · 데드리프트'), findsOneWidget);
    // 세트 수 칸을 고친다
    await tapCell(t, 0, 0, 0, 0);
    await _key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byKey(const Key('grid-edit')), '4');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(_cell(t, 0, 0, 0, 0), '4');
    // 3단 보기로: 같은 정의(첫 세트 count 4)
    await t.tap(find.byKey(const Key('view-three')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wide-editor')), findsOneWidget);
    final count = t.widget<TextField>(find.descendant(of: find.byKey(const Key('wide-count-0-0')), matching: find.byType(TextField))).controller!.text;
    expect(count, '4');
    // 다시 표 보기: 그대로, 실행 취소 기록도 이어진다
    await openTable(t);
    expect(_cell(t, 0, 0, 0, 0), '4');
    expect(find.text('바뀐 칸 1 · 저장 안 됨'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-undo')));
    await t.pumpAndSettle();
    expect(_cell(t, 0, 0, 0, 0), '1');
    expect(find.byKey(const Key('grid-changed')), findsNothing);
  });

  testWidgets('방향키 이동, Shift+방향키 범위 선택, Esc', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 1);
    expect(selText(t), startsWith('1칸 선택'));
    await _key(t, LogicalKeyboardKey.arrowRight);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    expect(selText(t), startsWith('4칸 선택'));
    expect(selText(t), contains('2주~3주'));
    expect(selText(t), contains('오버헤드 프레스 2~3세트'));
    await _key(t, LogicalKeyboardKey.escape);
    expect(selText(t), startsWith('1칸 선택'));
    await _key(t, LogicalKeyboardKey.tab);
    expect(selText(t), contains('4주'));
  });

  testWidgets('마우스 드래그로 사각 범위 선택', (t) async {
    await pump(t);
    await openTable(t);
    final from = t.getCenter(find.byKey(const Key('grid-cell-0-0-0-1')));
    final to = t.getCenter(find.byKey(const Key('grid-cell-0-0-2-3')));
    final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await g.moveTo(t.getCenter(find.byKey(const Key('grid-cell-0-0-1-2'))));
    await g.moveTo(to);
    await g.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(selText(t), startsWith('9칸 선택'));
  });

  testWidgets('글자를 치면 고치기, Enter 로 반영하고 아래로, Esc 취소, 잘못된 글은 열린 채', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 2);
    // 숫자 7 을 치면 바로 고치기 시작(글자가 칸에 들어간다)
    await _key(t, LogicalKeyboardKey.digit7, character: '7');
    final field = find.byKey(const Key('grid-edit'));
    expect(field, findsOneWidget);
    expect(t.widget<TextField>(field).controller!.text, '7');
    await t.enterText(field, '72.5% x 3');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(_cell(t, 0, 0, 0, 2), '72.5% × 3');
    expect(selText(t), contains('2세트')); // 아래 칸으로 이동
    // Esc 취소
    await _key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byKey(const Key('grid-edit')), '1% x 1');
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('grid-edit')), findsNothing);
    expect(_cell(t, 0, 0, 1, 2), '80% × 3');
    // 잘못된 글
    await _key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byKey(const Key('grid-edit')), '뭐게');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.byKey(const Key('grid-edit')), findsOneWidget);
    expect(find.text('알아듣지 못했어요. 예: 70% × 5'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(_cell(t, 0, 0, 1, 2), '80% × 3');
  });

  testWidgets('Ctrl+C/V 탭 구분 글, Ctrl+D·Ctrl+R 채우기, Delete, Ctrl+Z', (t) async {
    await pump(t);
    await openTable(t);
    // 복사
    await tapCell(t, 0, 0, 0, 1);
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.keyC, ctrl: true);
    await t.pump();
    expect(clipboard, '65% × 5\t70% × 3\n75% × 5\t80% × 3');
    // 엑셀에서 복사한 것처럼 3줄을 3~4주 자리에 붙인다
    clipboard = '60%x5\t62.5%x5\n65%x5\t67.5%x5';
    await tapCell(t, 0, 0, 0, 3);
    await _key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await t.pumpAndSettle();
    expect(_cell(t, 0, 0, 0, 3), '60% × 5');
    expect(_cell(t, 0, 0, 0, 4), '62.5% × 5');
    expect(_cell(t, 0, 0, 1, 3), '65% × 5');
    expect(_cell(t, 0, 0, 1, 4), '67.5% × 5');
    // Ctrl+D: 1주 1~3번째 줄을 위 줄 값으로
    await tapCell(t, 0, 0, 0, 1);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.keyD, ctrl: true);
    expect(_cell(t, 0, 0, 1, 1), '65% × 5');
    expect(_cell(t, 0, 0, 2, 1), '65% × 5');
    // Ctrl+R: 1주 값을 오른쪽 주로
    await tapCell(t, 0, 0, 0, 1);
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    await _key(t, LogicalKeyboardKey.keyR, ctrl: true);
    expect(_cell(t, 0, 0, 0, 2), '65% × 5');
    expect(_cell(t, 0, 0, 0, 3), '65% × 5');
    // Delete: 쉼
    await tapCell(t, 0, 0, 0, 4);
    await _key(t, LogicalKeyboardKey.delete);
    expect(_cell(t, 0, 0, 0, 4), '쉼');
    // Ctrl+Z / Ctrl+Shift+Z
    await _key(t, LogicalKeyboardKey.keyZ, ctrl: true);
    expect(_cell(t, 0, 0, 0, 4), '62.5% × 5');
    await _key(t, LogicalKeyboardKey.keyZ, ctrl: true, shift: true);
    expect(_cell(t, 0, 0, 0, 4), '쉼');
  });

  testWidgets('여러 줄 붙여넣기가 표 끝을 넘으면 줄 추가 확인', (t) async {
    await pump(t);
    await openTable(t);
    clipboard = '70%x5\n70%x5\n70%x5';
    await tapCell(t, 1, 0, 0, 1); // 마지막 줄(2일 데드리프트)
    await _key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await t.pumpAndSettle();
    expect(find.text('줄 2개를 더 추가해서 붙여넣을까요?'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-paste-add-rows')));
    await t.pumpAndSettle();
    expect(_cell(t, 1, 0, 2, 1), '70% × 5');
    // 취소하면 아무 것도 붙지 않음
    clipboard = '40%x5\n40%x5\n40%x5\n40%x5';
    await tapCell(t, 1, 0, 2, 1);
    await _key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await t.pumpAndSettle();
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    expect(_cell(t, 1, 0, 2, 1), '70% × 5');
  });

  testWidgets('일괄 막대: ±2.5%, 횟수 바꾸기, 오른쪽 채우기, 마지막 세트 +, 지우기', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 2);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    await _key(t, LogicalKeyboardKey.arrowDown, shift: true);
    expect(selText(t), startsWith('3칸 선택'));
    await t.tap(find.byKey(const Key('bulk-pct-up')));
    await t.pump();
    expect(_cell(t, 0, 0, 0, 2), '72.5% × 3');
    expect(_cell(t, 0, 0, 2, 2), '92.5% × 3+');
    await t.tap(find.byKey(const Key('bulk-pct-down')));
    await t.pump();
    expect(_cell(t, 0, 0, 0, 2), '70% × 3');
    // kg 버튼은 % 칸에는 꺼져 있다
    expect(t.widget<OutlinedButton>(find.byKey(const Key('bulk-kg-up'))).onPressed, isNull);
    // 횟수 바꾸기…(시트)
    await t.tap(find.byKey(const Key('bulk-reps')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('bulk-reps-field')), '2');
    await t.tap(find.byKey(const Key('sheet-submit')));
    await t.pumpAndSettle();
    expect(_cell(t, 0, 0, 0, 2), '70% × 2');
    expect(_cell(t, 0, 0, 2, 2), '90% × 2+');
    // 마지막 세트 +: 켜져 있으니 끄기
    expect(find.text('마지막 세트 + (AMRAP) 끄기'), findsOneWidget);
    await t.tap(find.byKey(const Key('bulk-amrap')));
    await t.pump();
    expect(_cell(t, 0, 0, 2, 2), '90% × 2');
    expect(find.text('마지막 세트 + (AMRAP) 켜기'), findsOneWidget);
    // 오른쪽 주로 채우기: 2주 3칸 → 3~4주(범위를 2~4주로 넓혀서)
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    await _key(t, LogicalKeyboardKey.arrowRight, shift: true);
    await t.tap(find.byKey(const Key('bulk-fill-right')));
    await t.pump();
    expect(_cell(t, 0, 0, 0, 4), '70% × 2');
    // 지우기
    await t.tap(find.byKey(const Key('bulk-clear')));
    await t.pump();
    expect(_cell(t, 0, 0, 0, 3), '쉼');
  });

  testWidgets('계산된 무게: TM 입력 → 칸 아래 작게, 끄면 숨김, 오른쪽 칸에 세트별 무게', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 2);
    expect(find.byKey(const Key('grid-side-sets')), findsOneWidget);
    expect(find.text('2주 · 오버헤드 프레스'), findsOneWidget);
    expect(find.text('TM을 몰라서 무게는 계산하지 않아요.'), findsOneWidget);
    expect(find.text('42.5 kg'), findsNothing);
    await t.enterText(find.byKey(const Key('grid-tm-input-ohp')), '60');
    await t.pump();
    expect(find.text('42.5 kg'), findsWidgets); // 칸 아래 + 오른쪽 칸 타일(42.5)
    expect(find.descendant(of: find.byKey(const Key('grid-cell-0-0-0-2')), matching: find.text('42.5 kg')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('grid-side-set-0')), matching: find.text('42.5')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('grid-side-set-2')), matching: find.text('55')), findsOneWidget);
    expect(find.text('TM 60 kg 기준 · 2.5 kg 단위로 반올림'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-show-kg')));
    await t.pump();
    expect(find.descendant(of: find.byKey(const Key('grid-cell-0-0-0-2')), matching: find.text('42.5 kg')), findsNothing);
  });

  testWidgets('진행 규칙 요약과 규칙 고치기(기존 규칙 시트)', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 1);
    expect(find.text('진행 규칙 · 오버헤드 프레스'), findsOneWidget);
    expect(find.byKey(const Key('grid-side-rule-text')), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-edit-rule')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('Ctrl+Enter: 종목 줄 추가(종목 고르기 화면 → 새 줄)', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 1, 0, 0, 1);
    await _key(t, LogicalKeyboardKey.enter, ctrl: true);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick-squat')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('grid-row-1-1-0')), findsOneWidget);
    expect(find.text('스쿼트'), findsWidgets);
  });

  testWidgets('접기/펼치기와 한 날만 보기', (t) async {
    await pump(t);
    await openTable(t);
    expect(find.byKey(const Key('grid-row-1-0-0')), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-day-toggle-1')));
    await t.pump();
    expect(find.byKey(const Key('grid-row-1-0-0')), findsNothing);
    expect(find.text('접힘 · 종목 1줄'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-day-toggle-1')));
    await t.pump();
    await t.tap(find.byKey(const Key('grid-days-0')));
    await t.pump();
    expect(find.byKey(const Key('grid-row-1-0-0')), findsNothing);
    expect(find.byKey(const Key('grid-row-0-0-0')), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-days-all')));
    await t.pump();
    expect(find.byKey(const Key('grid-row-1-0-0')), findsOneWidget);
  });

  testWidgets('저장 호출: 표에서 고친 뒤 Ctrl+S → 저장소에 반영', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 2);
    await _key(t, LogicalKeyboardKey.enter);
    await t.enterText(find.byKey(const Key('grid-edit')), '72.5%x3');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await _key(t, LogicalKeyboardKey.keyS, ctrl: true);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final saved = (await repo.getProgram('p1')).definition;
    final set = ((((saved['days'] as List).first as Map)['exercises'] as List).first as Map)['sets'][0] as Map;
    expect((set['weekly'] as List)[1], {'value': 0.725, 'reps': 3});
    expect(find.text('programs-page'), findsOneWidget);
  });

  testWidgets('저장 버튼(표 위쪽)도 같은 저장', (t) async {
    await pump(t);
    await openTable(t);
    await tapCell(t, 0, 0, 0, 1);
    await _key(t, LogicalKeyboardKey.delete);
    await t.tap(find.byKey(const Key('grid-save')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('programs-page'), findsOneWidget);
  });

  testWidgets('CSV 내보내기: BOM, 지금 표 그대로, 웹 다운로드 저장기 사용', (t) async {
    await pump(t);
    await openTable(t);
    await t.tap(find.byKey(const Key('grid-csv')));
    await t.pumpAndSettle();
    expect(saver.saved, hasLength(1));
    final f = saver.saved.single;
    expect(f.fileName, '5_3_1_풍.csv');
    expect(f.mimeType, 'text/csv');
    expect(f.content.startsWith('﻿'), isTrue);
    expect(f.content, contains('날,순서,종목,구분,세트 수,1주,2주,3주,4주,휴식'));
    expect(f.content, contains('프레스,1,오버헤드 프레스,메인,1,65% × 5,70% × 3,75% × 5,40% × 5,3분'));
  });

  group('시트에서 붙여넣기 대화상자', () {
    Future<void> openPaste(WidgetTester t, String text) async {
      await t.tap(find.byKey(const Key('grid-paste')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('paste-raw')), text);
      await t.pumpAndSettle();
    }

    const sheet = 'Day\tLift\tSet\tW1\tW2\tW3\tW4\n'
        '1\tOHP\t1\t65%x5\t70%x3\t75%x5\t40%x5\n'
        '1\tChin-up\t5\tBWx10\tBWx10\tBWx10\tBWx5\n'
        '2\tPendlay row\t5\t60kgx8\t60kgx8\t62.5kgx8\t';

    testWidgets('형식 인식·열 뜻 고치기·이름 맞추기 → 지금 프로그램에 날로 추가 → 되돌리기', (t) async {
      await pump(t);
      await openTable(t);
      await openPaste(t, sheet);
      expect(find.text('주차별 표 · 첫 줄은 머리글'), findsOneWidget);
      expect(find.text('3줄 · 날 2개 · 4주'), findsOneWidget);
      expect(find.byKey(const Key('paste-matched')), findsOneWidget);
      expect(find.byKey(const Key('paste-unmatched')), findsNothing); // Pendlay row 는 별칭
      // 모드: 지금 프로그램에 날로 추가
      await t.tap(find.byKey(const Key('paste-mode-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('paste-submit')));
      await t.pumpAndSettle();
      // 날 4개
      expect(find.byKey(const Key('grid-day-3')), findsOneWidget);
      expect(find.byKey(const Key('grid-day-4')), findsNothing);
      // 되돌리기
      await t.tap(find.text('되돌리기'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('grid-day-2')), findsNothing);
    });

    testWidgets('못 찾은 종목은 드롭다운 추천에서 고르면 넣을 수 있다 · 바꾸기', (t) async {
      await pump(t);
      await openTable(t);
      await openPaste(t, '날,종목,처방\n1,Cable fly,3x12@20kg\n1,OHP,65% × 5');
      expect(find.byKey(const Key('paste-unmatched')), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('paste-submit'))).onPressed, isNull);
      await t.tap(find.byKey(const Key('paste-pick-Cable fly')));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('바벨 로우').last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('paste-unmatched')), findsNothing);
      await t.tap(find.byKey(const Key('paste-mode-replace')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('paste-submit')));
      await t.pumpAndSettle();
      // 날 1개로 바뀜
      expect(find.byKey(const Key('grid-day-0')), findsOneWidget);
      expect(find.byKey(const Key('grid-day-1')), findsNothing);
      expect(find.text('바벨 로우'), findsWidgets);
      await t.tap(find.text('되돌리기'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('grid-day-1')), findsOneWidget);
    });

    testWidgets('새 프로그램으로 만들기: 저장소에 새 프로그램', (t) async {
      await pump(t);
      await openTable(t);
      await openPaste(t, sheet);
      await t.enterText(find.byKey(const Key('paste-name')), '붙여넣은 5/3/1');
      await t.tap(find.byKey(const Key('paste-submit')));
      await t.pumpAndSettle();
      final created = repo.programs.values.where((p) => p.id != 'p1').toList();
      expect(created, hasLength(1));
      expect(created.single.name, '붙여넣은 5/3/1');
      expect((created.single.definition['days'] as List).length, 2);
      expect(created.single.definition['cycleWeeks'], 4);
    });

    testWidgets('열 뜻 드롭다운으로 고치기', (t) async {
      await pump(t);
      await openTable(t);
      await openPaste(t, sheet);
      // 세트 번호 열(2번)을 세트 수로
      await t.tap(find.byKey(const Key('paste-role-2')));
      await t.pumpAndSettle();
      await t.tap(find.text('세트 수').last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('paste-summary')), findsOneWidget);
    });
  });

  testWidgets('오류 목록: 고칠 곳 N개 → 그 칸으로 가기', (t) async {
    final def = ProgramDef(weeklyDef());
    final ctl = GridController(def: def, baseline: deepCopy(def.json), onChanged: () {});
    var ruleKey = '';
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TableEditorView(
                controller: ctl,
                names: LiftNames(MemoryExerciseRepository()),
                errors: const EditorErrors([
                  (path: '/days/1/exercises/0/sets/0/weekly/3', message: '횟수가 비어 있어요.'),
                  (path: '/name', message: '이름이 필요해요.'),
                ]),
                onEditRule: (k) => ruleKey = k,
                onPickExercise: () async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('고칠 곳 2개'), findsOneWidget);
    expect(find.byKey(const Key('grid-error-jump-0')), findsOneWidget);
    expect(find.byKey(const Key('grid-error-jump-1')), findsNothing); // 줄에 못 붙는 에러는 이동 버튼 없음
    expect(find.textContaining('데드리프트 dl 1세트 · 4주: 횟수가 비어 있어요.'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-error-jump-0')));
    await t.pump();
    expect((ctl.focusRow, ctl.focusCol), (5, 4));
    // 에러 칸은 툴팁으로 설명
    expect(find.byTooltip('횟수가 비어 있어요.'), findsOneWidget);
    await t.tap(find.byKey(const Key('grid-edit-rule')));
    expect(ruleKey, 'dl');
  });
}
