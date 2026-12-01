// 붙여넣기·복사용 표 글 읽기/쓰기(탭·쉼표 구분, 따옴표 처리).

/// 구분자([delim]: 탭·쉼표·세미콜론) 글(엑셀·구글 시트·CSV) → 칸 격자. 따옴표로 감싼 칸 안의 탭·줄바꿈을 지킨다.
List<List<String>> parseDelimited(String text, String delim) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuote = false;
  var wasQuoted = false;
  final t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  void endCell() {
    row.add(cell.toString());
    cell.clear();
    wasQuoted = false;
  }

  for (var i = 0; i < t.length; i++) {
    final ch = t[i];
    if (inQuote) {
      if (ch == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuote = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty && !wasQuoted) {
      inQuote = true;
      wasQuoted = true;
    } else if (ch == delim) {
      endCell();
    } else if (ch == '\n') {
      endCell();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty || wasQuoted) {
    endCell();
    rows.add(row);
  }
  return rows;
}

/// 칸 격자 → 탭 구분 글. 탭·줄바꿈·따옴표가 있는 칸은 따옴표로 감싼다.
String buildTsv(List<List<String>> grid) => grid
    .map(
      (r) => r.map((c) => (c.contains('\t') || c.contains('\n') || c.contains('"')) ? '"${c.replaceAll('"', '""')}"' : c).join('\t'),
    )
    .join('\n');


List<List<String>> parseTsv(String text) => parseDelimited(text, '\t');
