// 화면에 보이는 표를 CSV 문자열로. 엑셀에서 한글이 깨지지 않게 맨 앞에 UTF-8 BOM 을 붙인다(서버 /v1/export.csv 와 같다).

/// CSV 한 칸: 쉼표·따옴표·줄바꿈이 있으면 따옴표로 감싼다.
String csvCell(String? v) {
  if (v == null || v.isEmpty) return '';
  final needs = v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r');
  return needs ? '"${v.replaceAll('"', '""')}"' : v;
}

/// [rows] 의 첫 줄은 머리글. 줄 끝은 \n.
String buildCsv(List<List<String?>> rows, {bool bom = true}) {
  final b = StringBuffer(bom ? '﻿' : '');
  for (final r in rows) {
    b.write(r.map(csvCell).join(','));
    b.write('\n');
  }
  return b.toString();
}
