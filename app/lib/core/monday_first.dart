// 앱·웹의 모든 날짜 선택기(showDatePicker)를 월요일 시작·일요일 끝으로 보이게 한다(2026-12-01 사용자 요청).
// 한국어 머티리얼 로캘은 일요일 시작이라, 같은 번역을 쓰되 firstDayOfWeekIndex만 1(월)로 바꾼 머티리얼 로캘을 쓴다.
// 직접 그리는 달력(features/calendar, 웹 계획·주간)은 이미 calendar_logic.weekStart(월요일)를 따른다.
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

import '../l10n/gen/app_localizations.dart';

/// MaterialApp에 넣을 로캘 대리자 묶음(머티리얼만 월요일 시작판).
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  // 같은 종류(머티리얼) 대리자는 앞의 것이 쓰이므로 월요일판을 기본 묶음보다 앞에 둔다.
  MondayFirstMaterialLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

class _KoMon extends MaterialLocalizationKo {
  const _KoMon({
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });
  @override
  int get firstDayOfWeekIndex => 1;
}

class _EnMon extends MaterialLocalizationEn {
  const _EnMon({
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });
  @override
  int get firstDayOfWeekIndex => 1;
}

class MondayFirstMaterialLocalizations extends LocalizationsDelegate<MaterialLocalizations> {
  const MondayFirstMaterialLocalizations._();
  static const LocalizationsDelegate<MaterialLocalizations> delegate = MondayFirstMaterialLocalizations._();

  @override
  bool isSupported(Locale locale) => GlobalMaterialLocalizations.delegate.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      // 기본 대리자가 intl 날짜 기호를 준비한다(SynchronousFuture라 then도 동기로 돈다). ko·en 외에는 그 결과를 그대로 쓴다.
      GlobalMaterialLocalizations.delegate.load(locale).then((base) => _build(locale, base));

  MaterialLocalizations _build(Locale locale, MaterialLocalizations base) {
    final lang = locale.languageCode;
    if (lang != 'ko' && lang != 'en') return base;
    final n = intl.DateFormat.localeExists(lang) ? lang : null;
    final args = (
      y: intl.DateFormat.y(n),
      ymd: intl.DateFormat.yMd(n),
      ymmmd: intl.DateFormat.yMMMd(n),
      mmmEd: intl.DateFormat.MMMEd(n),
      long: intl.DateFormat.yMMMMEEEEd(n),
      ymmmm: intl.DateFormat.yMMMM(n),
      mmmd: intl.DateFormat.MMMd(n),
      dec: intl.NumberFormat.decimalPattern(intl.NumberFormat.localeExists(lang) ? lang : null),
      two: intl.NumberFormat('00', intl.NumberFormat.localeExists(lang) ? lang : null),
    );
    final MaterialLocalizations out = lang == 'ko'
        ? _KoMon(
            fullYearFormat: args.y,
            compactDateFormat: args.ymd,
            shortDateFormat: args.ymmmd,
            mediumDateFormat: args.mmmEd,
            longDateFormat: args.long,
            yearMonthFormat: args.ymmmm,
            shortMonthDayFormat: args.mmmd,
            decimalFormat: args.dec,
            twoDigitZeroPaddedFormat: args.two,
          )
        : _EnMon(
            fullYearFormat: args.y,
            compactDateFormat: args.ymd,
            shortDateFormat: args.ymmmd,
            mediumDateFormat: args.mmmEd,
            longDateFormat: args.long,
            yearMonthFormat: args.ymmmm,
            shortMonthDayFormat: args.mmmd,
            decimalFormat: args.dec,
            twoDigitZeroPaddedFormat: args.two,
          );
    return out;
  }

  @override
  bool shouldReload(MondayFirstMaterialLocalizations old) => false;
}
