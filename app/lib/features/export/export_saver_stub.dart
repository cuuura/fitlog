import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 모바일: 임시 폴더에 쓰고 공유 시트를 연다.
Future<void> saveExportFile({required String fileName, required String content, required String mimeType}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsString(content, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType, name: fileName)]));
}
