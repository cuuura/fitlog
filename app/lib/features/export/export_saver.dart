import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'export_saver_stub.dart' if (dart.library.js_interop) 'export_saver_web.dart' as impl;

/// 내보낸 파일을 저장한다. 모바일은 임시 폴더에 쓰고 공유 시트를 열고, 웹은 브라우저 다운로드를 시작한다.
/// 테스트는 가짜로 바꾼다.
abstract interface class ExportSaver {
  Future<void> save({required String fileName, required String content, required String mimeType});
}

/// 플랫폼에 맞는 저장 구현(이름은 기존과 같다).
class SharePlusExportSaver implements ExportSaver {
  const SharePlusExportSaver();

  @override
  Future<void> save({required String fileName, required String content, required String mimeType}) =>
      impl.saveExportFile(fileName: fileName, content: content, mimeType: mimeType);
}

final exportSaverProvider = Provider<ExportSaver>((ref) => const SharePlusExportSaver());
