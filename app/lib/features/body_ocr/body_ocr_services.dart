// 결과지 사진 인식(v2.0 body-composition.md §4)의 기기·서버 경계. 플러그인은 이 인터페이스 뒤에 두고 테스트는 가짜를 쓴다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_providers.dart';
import '../../core/api/dto.dart';

/// 기기에서 인식한 글자.
class RecognizedText {
  const RecognizedText({required this.text, this.lines = const []});
  final String text;
  final List<String> lines;
  bool get isEmpty => text.trim().isEmpty;
}

enum ResultImageSource { camera, gallery }

/// 카메라·갤러리에서 사진 한 장을 고른다. 취소하면 null. 사진은 기기 밖으로 나가지 않는다.
abstract interface class ResultImagePicker {
  Future<String?> pick(ResultImageSource source);
}

class PluginResultImagePicker implements ResultImagePicker {
  @override
  Future<String?> pick(ResultImageSource source) async {
    final f = await ImagePicker().pickImage(
      source: source == ResultImageSource.camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2400, // 인식에는 충분하고 메모리를 아낀다.
      imageQuality: 90,
    );
    return f?.path;
  }
}

/// 사진 파일 → 글자(기기 안에서, 한국어 모델).
abstract interface class BodyTextRecognizer {
  Future<RecognizedText> recognize(String imagePath);
}

class MlKitBodyTextRecognizer implements BodyTextRecognizer {
  @override
  Future<RecognizedText> recognize(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
    try {
      final r = await recognizer.processImage(InputImage.fromFilePath(imagePath));
      return RecognizedText(
        text: r.text,
        lines: [
          for (final b in r.blocks)
            for (final l in b.lines) l.text,
        ],
      );
    } finally {
      await recognizer.close();
    }
  }
}

/// 인식한 글자 → 항목(서버 `POST /v1/body/ocr/parse`). 글자만 보낸다.
abstract interface class BodyOcrParser {
  Future<BodyOcrResult> parse(RecognizedText text);
}

class ApiBodyOcrParser implements BodyOcrParser {
  ApiBodyOcrParser(this._ref);
  final Ref _ref;

  @override
  Future<BodyOcrResult> parse(RecognizedText t) => _ref
      .read(apiClientProvider)
      .parseBodyOcr(t.text.length > 20000 ? t.text.substring(0, 20000) : t.text, lines: t.lines.isEmpty ? null : t.lines);
}

final resultImagePickerProvider = Provider<ResultImagePicker>((ref) => PluginResultImagePicker());
final bodyTextRecognizerProvider = Provider<BodyTextRecognizer>((ref) => MlKitBodyTextRecognizer());
final bodyOcrParserProvider = Provider<BodyOcrParser>((ref) => ApiBodyOcrParser(ref));
