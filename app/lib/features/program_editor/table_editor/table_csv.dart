// 지금 표 그대로 CSV 로. 열: 날, 순서, 종목, 구분, 세트 수, (1주…N주 | 처방), 휴식.
// 같은 글을 '시트에서 붙여넣기'에 넣으면 같은 프로그램이 된다(paste_import 가 머리글을 알아본다).
import '../../export/csv_build.dart';
import '../program_definition.dart';
import 'grid_model.dart';

/// [labelOf] 는 종목 키 → 화면에 보이는(붙여넣을 때 다시 맞출 수 있는) 종목 이름.
List<List<String?>> tableRows(ProgramDef def, {required String Function(String key) labelOf, int extraWeeks = 0}) {
  final lay = layoutOf(def, extraWeeks: extraWeeks);
  final head = <String?>[
    '날',
    '순서',
    '종목',
    '구분',
    '세트 수',
    if (lay.weekly) for (var w = 1; w <= lay.weeks; w++) '$w주' else '처방',
    '휴식',
  ];
  final out = <List<String?>>[head];
  for (final r in rowsOf(def)) {
    final day = def.day(r.d);
    final ex = def.exercise(r.d, r.e);
    final key = ex['lift'] as String? ?? '';
    out.add([
      '${day['name'] ?? ''}',
      '${r.e + 1}',
      labelOf(key),
      ex['accessory'] == true ? '보조' : '메인',
      for (var c = 0; c < lay.cols; c++) cellText(def, r, c, lay),
    ]);
  }
  return out;
}

/// UTF-8 BOM 이 붙은 CSV 글.
String buildTableCsv(ProgramDef def, {required String Function(String key) labelOf, int extraWeeks = 0}) =>
    buildCsv(tableRows(def, labelOf: labelOf, extraWeeks: extraWeeks));
