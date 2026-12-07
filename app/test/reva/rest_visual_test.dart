import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/reminders/notification_tap.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/rest_timer/rest_sound.dart';
import 'package:fitlog/features/rest_timer/rest_timer_bar.dart';
import 'package:fitlog/features/rest_timer/rest_timer_controller.dart';
import 'package:fitlog/features/rest_timer/rest_timer_notifier.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime t(int sec) => DateTime.utc(2026, 11, 26, 10).add(Duration(seconds: sec));

void main() {
  group('세트 진행 시간 기준', () {
    test('마지막 휴식 종료와 마지막 세트 완료 중 늦은 쪽, 세션 시작 전 값은 무시', () {
      final r = RestTimerState(lastEndedAt: t(100));
      expect(r.setStartedAt(sessionStartedAt: t(0), lastSetCompletedAt: t(60)), t(100));
      expect(r.setStartedAt(sessionStartedAt: t(0), lastSetCompletedAt: t(130)), t(130));
      expect(r.setStartedAt(sessionStartedAt: t(200), lastSetCompletedAt: null), isNull);
      expect(const RestTimerState().setStartedAt(sessionStartedAt: t(0)), isNull);
    });

    test('컨트롤러: 건너뛰면 종료 시각이 남고, 새 휴식을 시작하면 지워진다', () {
      var now = t(0);
      final c = ProviderContainer(overrides: [
        clockProvider.overrideWithValue(() => now),
        restTimerNotifierProvider.overrideWithValue(NoopRestTimerNotifier()),
      ]);
      addTearDown(c.dispose);
      final ctl = c.read(restTimerProvider.notifier);
      ctl.start(60);
      now = t(20);
      ctl.stop();
      expect(c.read(restTimerProvider).lastEndedAt, t(20));
      ctl.stop(); // 멈춘 상태에서 다시 불러도 유지
      expect(c.read(restTimerProvider).lastEndedAt, t(20));
      ctl.start(30);
      expect(c.read(restTimerProvider).lastEndedAt, isNull);
      now = t(60);
      ctl.checkFinished();
      expect(c.read(restTimerProvider).lastEndedAt, t(50));
    });
  });

  group('종료 소리 채널', () {
    test('채널 id는 선택마다 다르다', () {
      expect(restDoneChannelId(RestSound.bell, true), 'rest_done_bell_alarm');
      expect(restDoneChannelId(RestSound.device, false), 'rest_done_device_notif');
      expect(const RestSoundSettings().channelId, 'rest_done_device_alarm');
    });

    test('설정 저장·복원', () async {
      SharedPreferences.setMockInitialValues({});
      expect((await loadRestSoundSettings()).alarmStream, isTrue);
      await saveRestSoundSettings(const RestSoundSettings(sound: RestSound.chime, alarmStream: false));
      final s = await loadRestSoundSettings();
      expect(s.sound, RestSound.chime);
      expect(s.alarmStream, isFalse);
    });
  });

  group('알림 탭 라우팅', () {
    GoRouter makeRouter() => GoRouter(routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('home')),
          GoRoute(path: Routes.session, builder: (_, _) => const Text('session')),
        ]);

    testWidgets('휴식 알림: 세션이 있으면 세션 화면, 이미 세션이면 한 번만', (tester) async {
      final r = makeRouter();
      await tester.pumpWidget(MaterialApp.router(routerConfig: r));
      routeNotificationTap(r, restTimerNotificationPayload, sessionActive: false);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      routeNotificationTap(r, restTimerNotificationPayload, sessionActive: true);
      await tester.pumpAndSettle();
      expect(r.state.uri.path, Routes.session);
      routeNotificationTap(r, restTimerNotificationPayload, sessionActive: true);
      await tester.pumpAndSettle();
      r.pop();
      await tester.pumpAndSettle();
      expect(r.state.uri.path, '/');
    });
  });

  group('위젯', () {
    Widget app(ProviderContainer c, Widget child) => UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            builder: (ctx, w) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3), size: const Size(360, 780)),
              child: w!,
            ),
            home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: child)),
          ),
        );

    testWidgets('막대 링과 큰 시트: 360x780·글자 1.3배에서 넘치지 않고, 끝나면 시트가 닫힌다', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var now = t(0);
      final c = ProviderContainer(overrides: [
        clockProvider.overrideWithValue(() => now),
        restTimerNotifierProvider.overrideWithValue(NoopRestTimerNotifier()),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(app(c, const RestTimerBar(nextText: '다음 벤치 프레스 92.5kg×3 세트 길게 길게')));
      c.read(restTimerProvider.notifier).start(120, label: '벤치 프레스 2세트 후');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('restTimerProgress')), findsOneWidget);

      await tester.tap(find.byKey(const Key('restTimerOpen')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('restSheetRing')), findsOneWidget);
      expect(tester.getSize(find.byKey(const Key('restSheetRing'))).width, 220);
      expect(find.text('02:00'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('restSheetMinus')));
      await tester.pump();
      expect(c.read(restTimerProvider).totalSec, 90);
      expect(tester.takeException(), isNull);

      now = t(85); // 마지막 10초 경고 상태에서도 정상
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('restSheetSkip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('restSheetRing')), findsNothing);
      expect(find.byKey(const Key('restTimerRemaining')), findsNothing);
    });
  });
}
