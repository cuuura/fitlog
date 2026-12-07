// 가져오기 결과 설명: 0건이면 안내, 권한 없는 항목 표시, 360dp·글자 1.3배에서 넘치지 않는다.
import 'package:fitlog/features/health/health_import.dart';
import 'package:fitlog/features/health/health_report_dialog.dart';
import 'package:fitlog/features/health/health_source.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

HealthImportReport report({bool zero = true}) => HealthImportReport(
  at: DateTime.utc(2026, 12, 7, 1),
  from: DateTime.utc(2026, 11, 30),
  to: DateTime.utc(2026, 12, 7, 1),
  types: [
    for (final m in healthReadMetrics)
      HealthTypeReport(
        metric: m,
        granted: m != HealthMetric.bmr,
        raw: zero ? 0 : 2,
        newest: zero ? null : DateTime.utc(2026, 12, 7, 0, 5),
        sources: zero ? const {} : const {'com.sec.android.app.shealth': 2},
      ),
  ],
);

Future<void> pumpOpen(WidgetTester t, HealthImportReport r) async {
  t.view.physicalSize = const Size(360, 780);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      locale: const Locale('ko'),
      localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
      home: Builder(
        builder: (context) => Scaffold(body: TextButton(onPressed: () => showHealthReport(context, r), child: const Text('open'))),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('0개: 원시 값 0, 쓰기 허용 안내, 권한 없는 항목, 복사', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpOpen(t, report());
    expect(find.byKey(const Key('health-report-zero-guide')), findsOneWidget);
    expect(find.textContaining('체성분 쓰기'), findsOneWidget);
    expect(find.byKey(const Key('health-report-missing')), findsOneWidget);
    expect(find.text('기초대사량 · 권한 없음'), findsOneWidget);
    expect(find.text('체중 · 0개'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('health-report-copy')));
    await t.pump();
    expect(copied, contains('FitLog Health Connect diagnostics'));
    expect(copied, contains('bmr: permission=NO'));
  });

  testWidgets('값이 있으면 쓴 앱 이름과 가장 최근 측정을 보여 주고 안내는 없다', (t) async {
    await pumpOpen(t, report(zero: false));
    expect(find.byKey(const Key('health-report-zero-guide')), findsNothing);
    expect(find.textContaining('삼성헬스 10'), findsOneWidget);
    expect(find.byKey(const Key('health-report-newest')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
