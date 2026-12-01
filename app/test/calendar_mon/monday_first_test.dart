// 날짜 선택기는 한국어·영어 모두 월요일 시작(2026-12-01 사용자 요청).
import 'package:fitlog/core/monday_first.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (locale, mon, sun) in [(const Locale('ko'), '월', '일'), (const Locale('en'), 'M', 'S')]) {
    testWidgets('날짜 선택기 첫 칸은 월요일: ${locale.languageCode}', (t) async {
      await t.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              expect(MaterialLocalizations.of(c).firstDayOfWeekIndex, 1);
              return TextButton(
                onPressed: () => showDatePicker(
                  context: c,
                  initialDate: DateTime(2026, 12, 1),
                  firstDate: DateTime(2026),
                  lastDate: DateTime(2027),
                ),
                child: const Text('open'),
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final headers = find.descendant(of: find.byType(GridView).first, matching: find.byType(Text));
      final texts = [for (final e in headers.evaluate().take(7)) (e.widget as Text).data];
      expect(texts.first, mon);
      expect(texts.last, sun);
    });
  }
}
