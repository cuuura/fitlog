import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// 웹: Blob을 만들어 보이지 않는 링크를 눌러 브라우저 다운로드를 시작한다.
Future<void> saveExportFile({required String fileName, required String content, required String mimeType}) async {
  // UTF-8 바이트로 넣는다(문자열을 그대로 넣어도 UTF-8이지만 charset을 분명히 한다).
  final bytes = utf8.encode(content).toJS;
  final blob = web.Blob([bytes].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  try {
    final a = web.HTMLAnchorElement()
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.append(a);
    a.click();
    a.remove();
  } finally {
    web.URL.revokeObjectURL(url);
  }
}
