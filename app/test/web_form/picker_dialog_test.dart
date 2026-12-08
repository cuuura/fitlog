import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/exercise_picker/exercise_picker_page.dart';
import 'package:fitlog/features/first_setup/first_setup_page.dart';
import 'package:fitlog/features/web/picker_route.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

String? picked;
bool pushed = false;

Future<void> _pump(WidgetTester t, {required bool web, required Size size}) async {
  picked = null;
  pushed = false;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final h = Harness();
  final router = GoRouter(
    initialLocation: '/start',
    routes: [
      GoRoute(
        path: '/start',
        builder: (_, _) => Builder(
          builder: (c) => Scaffold(
            body: Column(
              children: [
                const Text('behind-page'),
                TextButton(
                  key: const Key('open-picker'),
                  onPressed: () async {
                    picked = await c.push<String>(Routes.pickExercise);
                    pushed = true;
                  },
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
      GoRoute(path: Routes.pickExercise, pageBuilder: (c, s) => pickExercisePage(c, s, web: web)),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [...h.overrides, isWebProvider.overrideWithValue(web)],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ko'),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('wide web: picker opens as a dialog and returns the id', (t) async {
    await _pump(t, web: true, size: const Size(1400, 900));
    await t.tap(find.byKey(const Key('open-picker')));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(Dialog), matching: find.byType(ExercisePickerPage)), findsOneWidget);
    expect(find.text('behind-page'), findsOneWidget);
    expect(t.getSize(find.byType(ExercisePickerPage)).width, lessThanOrEqualTo(960));
    await t.tap(find.byKey(const Key('exercise-ex-squat')));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(pushed, isTrue);
    expect(picked, 'ex-squat');
  });

  testWidgets('wide web: barrier tap closes with null', (t) async {
    await _pump(t, web: true, size: const Size(1400, 900));
    await t.tap(find.byKey(const Key('open-picker')));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(pushed, isTrue);
    expect(picked, isNull);
  });

  testWidgets('narrow: full page, no dialog', (t) async {
    await _pump(t, web: true, size: const Size(600, 900));
    await t.tap(find.byKey(const Key('open-picker')));
    await t.pumpAndSettle();
    expect(find.byType(ExercisePickerPage), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await t.tap(find.byKey(const Key('exercise-ex-squat')));
    await t.pumpAndSettle();
    expect(picked, 'ex-squat');
  });

  testWidgets('non-web wide: full page', (t) async {
    await _pump(t, web: false, size: const Size(1400, 900));
    await t.tap(find.byKey(const Key('open-picker')));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(ExercisePickerPage), findsOneWidget);
  });

  testWidgets('FirstSetupPage wide: centered card max 640 with save button', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final h = Harness();
    await t.pumpWidget(
      ProviderScope(
        overrides: [...h.overrides, isWebProvider.overrideWithValue(true)],
        child: MaterialApp(
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: const FirstSetupPage(),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    final card = find.byKey(const Key('first-setup-card'));
    expect(card, findsOneWidget);
    expect(t.getSize(card).width, lessThanOrEqualTo(640));
    expect(find.byKey(const Key('first-setup-save')), findsOneWidget);
    expect(find.byKey(const Key('first-setup-skip')), findsOneWidget);
    final hy = t.getTopLeft(find.byKey(const Key('first-setup-height'))).dy;
    expect(t.getTopLeft(find.byKey(const Key('first-setup-weight'))).dy, hy);
    expect(t.getTopLeft(find.byKey(const Key('first-setup-squat'))).dy, t.getTopLeft(find.byKey(const Key('first-setup-dead'))).dy);
  });
}
