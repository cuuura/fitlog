// 체성분 화면(v2.0): 직접 입력 "더 보기", 목록 칩·확장 항목, 결과지 사진 인식 확인 시트(가짜 API), 설정의 Health Connect 항목.
import 'package:fitlog/core/api/api_client.dart' show ApiException;
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/body_ocr/body_ocr_services.dart';
import 'package:fitlog/features/health/health_import.dart';
import 'package:fitlog/features/health/health_providers.dart';
import 'package:fitlog/features/health/health_source.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';
import 'health_import_test.dart' show FakeHealthSource, rec;

class _FakePicker implements ResultImagePicker {
  final String? path = '/tmp/result.jpg';
  ResultImageSource? asked;
  @override
  Future<String?> pick(ResultImageSource source) async {
    asked = source;
    return path;
  }
}

class _FakeRecognizer implements BodyTextRecognizer {
  _FakeRecognizer(this.text);
  final String text;
  @override
  Future<RecognizedText> recognize(String imagePath) async => RecognizedText(text: text, lines: text.split('\n'));
}

class _FakeParser implements BodyOcrParser {
  _FakeParser({this.result, this.error});
  final BodyOcrResult? result;
  final Object? error;
  final sent = <String>[];
  @override
  Future<BodyOcrResult> parse(RecognizedText text) async {
    sent.add(text.text);
    if (error != null) throw error!;
    return result!;
  }
}

const _sheetText = '체중 72.3 kg\n골격근량 33.1\n체지방률 18.5 %\n기초대사량 1612 kcal';

BodyOcrResult _result() => BodyOcrResult.fromJson({
  'fields': {
    'weightKg': {'value': 72.3, 'raw': '체중 72.3 kg', 'confidence': 'HIGH'},
    'skeletalMuscleKg': {'value': 33.1, 'raw': '골격근량 33.1', 'confidence': 'HIGH'},
    'bodyFatPct': {'value': 18.5, 'raw': '체지방률 18.5 %', 'confidence': 'LOW'},
    'bmrKcal': {'value': 1612, 'raw': '기초대사량 1612 kcal', 'confidence': 'HIGH'},
  },
  'measuredAt': '2026-11-27T09:12:00+09:00',
  'warnings': [
    {'code': 'FAT_PCT_MISMATCH', 'message': '체지방률이 체지방량/체중과 맞지 않아요'},
  ],
});

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

Future<void> _enter(WidgetTester t, String key, String text) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

void main() {
  group('직접 입력 "더 보기"', () {
    testWidgets('확장 항목을 넣어 저장하고, 목록에 값 있는 항목과 출처 칩이 보인다', (t) async {
      final e = AppEnv(start: DateTime.utc(2026, 11, 28, 3));
      await e.pump(t, initial: Routes.body);
      await _tap(t, 'body-add-sheet');
      await _enter(t, 'body-edit-weight', '72.5');
      expect(find.byKey(const Key('body-edit-bodyFatMassKg')), findsNothing, reason: '접혀 있음');
      await t.tap(find.text('더 보기'));
      await settle(t);
      await _enter(t, 'body-edit-bodyFatMassKg', '13.4');
      await _enter(t, 'body-edit-leanBodyMassKg', '58.9');
      await _enter(t, 'body-edit-visceralFatLevel', '7');
      await _enter(t, 'body-edit-bmrKcal', '1612');
      await _tap(t, 'body-edit-save');

      final m = (await e.body.watchMeasurements().first).single;
      expect((m.weightKg, m.bodyFatMassKg, m.leanBodyMassKg, m.visceralFatLevel, m.bmrKcal), (72.5, 13.4, 58.9, 7, 1612));
      expect(m.source, MeasurementSource.MANUAL);
      expect(m.proteinKg, isNull);

      final ext = find.byKey(Key('body-ext-${m.id}'));
      expect(ext, findsOneWidget);
      final text = (t.widget(ext) as Text).data!;
      expect(text, contains('체지방량 13.4kg'));
      expect(text, contains('제지방량 58.9kg'));
      expect(text, contains('내장지방 레벨 7'));
      expect(text, contains('기초대사량 1612kcal'));
      expect(text, isNot(contains('단백질')), reason: '값 없는 항목은 숨김');
      expect(find.byKey(Key('source-chip-${m.id}')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('source-chip-${m.id}')), matching: find.text('직접')), findsOneWidget);
    });

    testWidgets('확장 항목 범위 밖은 저장되지 않고 오류가 나온다', (t) async {
      final e = AppEnv(start: DateTime.utc(2026, 11, 28, 3));
      await e.pump(t, initial: Routes.body);
      await _tap(t, 'body-add-sheet');
      await _enter(t, 'body-edit-weight', '72');
      await t.tap(find.text('더 보기'));
      await settle(t);
      await _enter(t, 'body-edit-visceralFatLevel', '31');
      await _enter(t, 'body-edit-inbodyScore', '130');
      await _tap(t, 'body-edit-save');
      expect(await e.body.watchMeasurements().first, isEmpty);
      expect(find.textContaining('1~30'), findsOneWidget);
      expect(find.textContaining('0~120'), findsOneWidget);
    });

    testWidgets('고치기: 확장 값이 있으면 펼쳐져 있고, 안 고친 확장 값·출처·뼈 무게는 그대로 저장된다', (t) async {
      final e = AppEnv(start: DateTime.utc(2026, 11, 28, 3));
      final orig = BodyMeasurement(
        id: 'hc-1',
        measuredAt: DateTime.utc(2026, 11, 27, 1),
        weightKg: 70,
        leanBodyMassKg: 55.5,
        boneMassKg: 3.1,
        externalKey: 'HEALTH_CONNECT:2026-11-27T01:00Z',
        source: MeasurementSource.HEALTH_CONNECT,
      );
      await e.body.add(orig);
      await e.pump(t, initial: Routes.body);
      expect(find.byKey(const Key('source-chip-hc-1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('source-chip-hc-1')), matching: find.text('Health Connect')), findsOneWidget);
      await _tap(t, 'body_hc-1');
      expect(find.byKey(const Key('body-edit-leanBodyMassKg')), findsOneWidget, reason: '값이 있어 펼쳐짐');
      await _enter(t, 'body-edit-weight', '69.5');
      await _tap(t, 'body-edit-save');
      final m = (await e.body.watchMeasurements().first).single;
      expect(m.weightKg, 69.5);
      expect(m.leanBodyMassKg, 55.5);
      expect(m.boneMassKg, 3.1);
      expect(m.source, MeasurementSource.HEALTH_CONNECT);
      expect(m.externalKey, orig.externalKey);
    });
  });

  group('결과지 사진 인식', () {
    Future<(AppEnv, _FakeParser, _FakePicker)> open(WidgetTester t, _FakeParser parser, {String text = _sheetText}) async {
      final e = AppEnv(start: DateTime.utc(2026, 11, 28, 3));
      final picker = _FakePicker();
      await e.pump(
        t,
        initial: Routes.body,
        extraOverrides: [
          resultImagePickerProvider.overrideWithValue(picker),
          bodyTextRecognizerProvider.overrideWithValue(_FakeRecognizer(text)),
          bodyOcrParserProvider.overrideWithValue(parser),
        ],
      );
      return (e, parser, picker);
    }

    testWidgets('인식 → 확인 시트(LOW 주황 안내·원문 접기) → 고쳐서 저장하면 OCR 출처로 남는다', (t) async {
      final (e, parser, picker) = await open(t, _FakeParser(result: _result()));
      await _tap(t, 'body-ocr');
      await _tap(t, 'ocr-camera');
      expect(picker.asked, ResultImageSource.camera);
      expect(parser.sent.single, _sheetText, reason: '인식한 글자만 서버로 간다');

      expect(find.text('결과지 확인'), findsOneWidget);
      expect(find.byKey(const Key('ocr-low-hint')), findsOneWidget);
      expect(find.text('확인이 필요해요'), findsOneWidget, reason: 'LOW 는 체지방률 하나');
      expect(find.byKey(const Key('ocr-warning-FAT_PCT_MISMATCH')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('ocr-field-weightKg'))).controller!.text, '72.3');
      expect(t.widget<TextField>(find.byKey(const Key('ocr-field-bmrKcal'))).controller!.text, '1612');
      expect(find.byKey(const Key('ocr-field-proteinKg')), findsNothing, reason: '못 찾은 항목은 칸이 없다');

      // 원문은 접혀 있다가 펼치면 보인다.
      expect(find.byKey(const Key('ocr-raw-text')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('ocr-raw')));
      await t.tap(find.text('인식한 원문 보기'));
      await settle(t);
      expect(find.byKey(const Key('ocr-raw-text')), findsOneWidget);

      // 체지방률을 고치면 LOW 표시가 사라진다.
      await _enter(t, 'ocr-field-bodyFatPct', '18.0');
      expect(find.text('확인이 필요해요'), findsNothing);
      await _tap(t, 'ocr-save');

      final m = (await e.body.watchMeasurements().first).single;
      expect(m.source, MeasurementSource.OCR);
      expect((m.weightKg, m.skeletalMuscleKg, m.bodyFatPct, m.bmrKcal), (72.3, 33.1, 18.0, 1612));
      expect(m.measuredAt, DateTime.utc(2026, 11, 27, 0, 12), reason: '결과지의 측정 일시');
      expect(m.id.length, 36);
      expect(find.byKey(Key('source-chip-${m.id}')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('source-chip-${m.id}')), matching: find.text('사진')), findsOneWidget);
    });

    testWidgets('확인 시트에서 범위 밖 값은 저장되지 않는다', (t) async {
      final (e, _, _) = await open(t, _FakeParser(result: _result()));
      await _tap(t, 'body-ocr');
      await _tap(t, 'ocr-gallery');
      await _enter(t, 'ocr-field-weightKg', '500');
      await _tap(t, 'ocr-save');
      expect(await e.body.watchMeasurements().first, isEmpty);
      expect(find.textContaining('20~300'), findsOneWidget);
    });

    testWidgets('오프라인이면 안내하고 직접 입력 시트가 열린다', (t) async {
      final (e, _, _) = await open(t, _FakeParser(error: const ApiException(code: 'NETWORK', message: 'offline')));
      await _tap(t, 'body-ocr');
      await _tap(t, 'ocr-camera');
      expect(find.textContaining('인터넷에 연결돼 있지 않아'), findsOneWidget);
      expect(find.byKey(const Key('body-edit-weight')), findsOneWidget, reason: '직접 입력 시트');
      expect(await e.body.watchMeasurements().first, isEmpty);
    });

    testWidgets('아무 항목도 못 찾으면 안내 후 직접 입력 시트', (t) async {
      await open(t, _FakeParser(result: const BodyOcrResult()));
      await _tap(t, 'body-ocr');
      await _tap(t, 'ocr-camera');
      expect(find.textContaining('항목을 찾지 못했어요'), findsOneWidget);
      expect(find.byKey(const Key('body-edit-weight')), findsOneWidget);
    });

    testWidgets('사진에서 글자가 없으면 서버를 부르지 않고 직접 입력 시트', (t) async {
      final (_, parser, _) = await open(t, _FakeParser(result: _result()), text: '  ');
      await _tap(t, 'body-ocr');
      await _tap(t, 'ocr-camera');
      expect(parser.sent, isEmpty);
      expect(find.byKey(const Key('body-edit-weight')), findsOneWidget);
    });

    testWidgets('웹 같은 비 안드로이드에서는 버튼이 없다', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final e = AppEnv(start: DateTime.utc(2026, 11, 28, 3));
      await e.pump(t, initial: Routes.body);
      expect(find.byKey(const Key('body-add-sheet')), findsOneWidget);
      expect(find.byKey(const Key('body-ocr')), findsNothing);
    });
  });

  group('설정: Health Connect', () {
    Future<(AppEnv, FakeHealthSource)> open(WidgetTester t, FakeHealthSource src) async {
      final e = AppEnv(start: DateTime.utc(2026, 12, 2, 3));
      await e.pump(
        t,
        initial: Routes.settings,
        extraOverrides: [
          healthSourceProvider.overrideWithValue(src),
          healthImportServiceProvider.overrideWithValue(
            HealthImportService(source: src, body: e.body, userId: () => 'u1', now: () => e.now),
          ),
        ],
      );
      return (e, src);
    }

    Future<void> reveal(WidgetTester t, String key) => t.scrollUntilVisible(
      find.byKey(Key(key)),
      300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );

    testWidgets('켜면 권한을 요청하고 바로 가져오며, 마지막 가져온 정보와 지금 가져오기가 보인다', (t) async {
      final src = FakeHealthSource(permitted: false)
        ..records = [
          rec(HealthMetric.weight, 70, DateTime.utc(2026, 11, 30, 0, 12)),
          rec(HealthMetric.bodyFat, 19, DateTime.utc(2026, 11, 30, 0, 12)),
        ];
      final (e, _) = await open(t, src);
      await reveal(t, 'health-switch');
      expect(find.text('건강 앱 연동 (Health Connect)'), findsOneWidget);
      expect(find.byKey(const Key('health-import-now')), findsNothing, reason: '꺼져 있으면 숨김');

      await t.tap(find.byKey(const Key('health-switch')));
      await settle(t);
      expect(src.permitted, isTrue);
      final m = (await e.body.watchMeasurements().first).single;
      expect((m.weightKg, m.bodyFatPct, m.source), (70, 19, MeasurementSource.HEALTH_CONNECT));
      // 가져온 뒤 결과 설명이 뜬다: 새 기록 1건, 체중·체지방 읽은 개수, 쓴 앱, 복사 버튼.
      expect(find.byKey(const Key('health-report-dialog')), findsOneWidget);
      expect(find.textContaining('새 기록 1건'), findsOneWidget);
      expect(find.byKey(const Key('health-report-type-weight')), findsOneWidget);
      expect(find.byKey(const Key('health-report-copy')), findsOneWidget);
      expect(find.byKey(const Key('health-report-zero-guide')), findsNothing);
      await t.tap(find.byKey(const Key('health-report-close')));
      await settle(t);
      await reveal(t, 'health-import-now');
      expect(find.text('허용됨'), findsOneWidget);
      expect(find.textContaining('1개'), findsWidgets);

      // 지금 가져오기: 새 값이 들어온다.
      src.records = [...src.records, rec(HealthMetric.weight, 69, DateTime.utc(2026, 12, 1, 8, 0))];
      await t.tap(find.byKey(const Key('health-import-now')));
      await settle(t);
      expect(await e.body.watchMeasurements().first, hasLength(2));
      await t.tap(find.byKey(const Key('health-report-close')));
      await settle(t);
    });

    testWidgets('권한을 거부하면 켜지지 않는다', (t) async {
      final src = FakeHealthSource(permitted: false)..grantOnRequest = false;
      final (e, _) = await open(t, src);
      await reveal(t, 'health-switch');
      await t.tap(find.byKey(const Key('health-switch')));
      await settle(t);
      expect(t.widget<Switch>(find.descendant(of: find.byKey(const Key('health-switch')), matching: find.byType(Switch))).value, isFalse);
      expect(find.textContaining('권한을 허용해야'), findsOneWidget);
      expect(await e.body.watchMeasurements().first, isEmpty);
    });

    testWidgets('Health Connect 앱이 없으면 설치 안내를 보여 주고 누르면 설치 화면을 연다', (t) async {
      final src = FakeHealthSource(avail: HealthAvailability.needsInstall);
      await open(t, src);
      await reveal(t, 'health-install');
      expect(find.textContaining('설치하거나 업데이트'), findsOneWidget);
      await t.tap(find.byKey(const Key('health-install')));
      await settle(t);
      expect(src.installOpened, isTrue);
    });

    testWidgets('미지원 기기는 이유를 보여 준다', (t) async {
      await open(t, FakeHealthSource(avail: HealthAvailability.unavailable));
      await reveal(t, 'health-unavailable');
      expect(find.textContaining('쓸 수 없어요'), findsOneWidget);
    });

    testWidgets('안드로이드가 아니면 항목이 없다', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await open(t, FakeHealthSource());
      expect(find.byKey(const Key('health-switch')), findsNothing);
      expect(find.text('건강 앱 연동 (Health Connect)'), findsNothing);
    });
  });
}
