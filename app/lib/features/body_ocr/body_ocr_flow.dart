// 결과지 찍기 흐름(v2.0 body-composition.md §4.2): 사진 고르기 → 기기 글자 인식 → 서버 해석 → 확인 시트.
// 오프라인이거나 아무것도 못 찾으면 안내 후 직접 입력 시트로 보낸다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/dto.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import '../profile/body_sheet.dart';
import 'body_ocr_confirm_sheet.dart';
import 'body_ocr_services.dart';

/// 카메라/갤러리 선택 시트를 열고 흐름을 끝까지 진행한다. 저장했으면 true.
Future<bool> startBodyOcrFlow(BuildContext context, WidgetRef ref) async {
  final source = await showFormSheet<ResultImageSource>(
    context,
    builder: (c) {
      final l = AppLocalizations.of(c);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('ocr-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l.bodyOcrCamera),
              onTap: () => Navigator.pop(c, ResultImageSource.camera),
            ),
            ListTile(
              key: const Key('ocr-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l.bodyOcrGallery),
              onTap: () => Navigator.pop(c, ResultImageSource.gallery),
            ),
          ],
        ),
      );
    },
  );
  if (source == null || !context.mounted) return false;
  return runBodyOcr(context, ref, source);
}

/// 사진 고르기부터 저장까지. 테스트는 이 함수를 직접 부른다.
Future<bool> runBodyOcr(BuildContext context, WidgetRef ref, ResultImageSource source) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));

  final String? path;
  try {
    path = await ref.read(resultImagePickerProvider).pick(source);
  } catch (_) {
    say(l.bodyOcrPickFailed);
    return false;
  }
  if (path == null) return false;

  say(l.bodyOcrWorking);
  final RecognizedText text;
  try {
    text = await ref.read(bodyTextRecognizerProvider).recognize(path);
  } catch (_) {
    messenger.hideCurrentSnackBar();
    say(l.bodyOcrRecognizeFailed);
    if (context.mounted) await showBodySheet(context);
    return false;
  }
  if (text.isEmpty) {
    messenger.hideCurrentSnackBar();
    say(l.bodyOcrNoText);
    if (context.mounted) await showBodySheet(context);
    return false;
  }

  final BodyOcrResult result;
  try {
    result = await ref.read(bodyOcrParserProvider).parse(text);
  } on ApiException catch (e) {
    messenger.hideCurrentSnackBar();
    say(e.code == 'NETWORK' ? l.bodyOcrOffline : l.bodyOcrParseFailed);
    if (context.mounted) await showBodySheet(context);
    return false;
  } catch (_) {
    messenger.hideCurrentSnackBar();
    say(l.bodyOcrParseFailed);
    if (context.mounted) await showBodySheet(context);
    return false;
  }
  messenger.hideCurrentSnackBar();
  if (result.nothingFound) {
    say(l.bodyOcrNothing);
    if (context.mounted) await showBodySheet(context);
    return false;
  }
  if (!context.mounted) return false;
  final saved = await showBodyOcrConfirmSheet(context, result: result, rawText: text.text);
  if (saved == true && context.mounted) {
    say(l.bodyOcrSaved);
    return true;
  }
  return false;
}
