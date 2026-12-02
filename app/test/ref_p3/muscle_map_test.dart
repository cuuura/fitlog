// P3 K 근육 지도: 부품(320dp·라이트/다크·접근성)과 세 화면(미리보기·홈 회복 카드·부위별 볼륨).
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/core/ui/muscle_map.dart';
import 'package:fitlog/features/session/start_preview_sheet.dart';
import 'package:fitlog/features/stats/muscle_volume_page.dart';
import 'package:fitlog/features/stats/stats_logic.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b2/harness.dart';

Widget _app(Widget home, {Brightness b = Brightness.light, List<Override> overrides = const []}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    theme: b == Brightness.light ? AppTheme.light() : AppTheme.dark(),
    localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
    home: home,
  ),
);

void _narrow(WidgetTester t) {
  t.view.physicalSize = const Size(320 * 3, 640 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

const _all = {
  'CHEST': 1.0, 'BACK': 0.8, 'LATS': 0.7, 'TRAPS': 0.6, 'SHOULDERS': 0.5, 'REAR_DELTS': 0.4,
  'BICEPS': 0.3, 'TRICEPS': 0.9, 'FOREARMS': 0.2, 'QUADS': 1.0, 'HAMSTRINGS': 0.6, 'GLUTES': 0.7,
  'CALVES': 0.4, 'ADDUCTORS': 0.5, 'ABS': 0.8, 'OBLIQUES': 0.3, 'LOWER_BACK': 0.5, 'FULL_BODY': 1.0, 'NOPE': 1.0,
};

void main() {
  group('MuscleMap 부품', () {
    for (final b in Brightness.values) {
      testWidgets('320dp에서 넘침 없이 그려지고 모르는 키는 무시한다 (${b.name})', (t) async {
        _narrow(t);
        await t.pumpWidget(
          _app(
            const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: Column(children: [MuscleMap(key: Key('muscle-map'), intensity: _all, height: 400)]),
              ),
            ),
            b: b,
          ),
        );
        expect(t.takeException(), isNull);
        final paint = t.getSize(
          find.descendant(of: find.byKey(const Key('muscle-map')), matching: find.byType(CustomPaint)).first,
        );
        // 높이를 크게 줘도 폭(288)에 맞춰 줄어든다
        expect(paint.width, lessThanOrEqualTo(288));
        expect(paint.height / paint.width, closeTo(200 / 220, 0.01));
      });
    }

    testWidgets('글자 1.3배에서도 넘침이 없다', (t) async {
      _narrow(t);
      await t.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.3)),
            child: const Scaffold(body: MuscleMap(intensity: _all)),
          ),
        ),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('접근성 설명에 상위 부위가 세트 수와 함께 나온다', (t) async {
      late AppLocalizations l;
      await t.pumpWidget(
        _app(
          Builder(
            builder: (c) {
              l = AppLocalizations.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      final text = muscleSetsSummary(l, {'CHEST': 8, 'BACK': 6, 'BICEPS': 2.5, 'ABS': 1, 'FULL_BODY': 20, 'X': 9});
      expect(text, '가슴 8세트, 등 6세트, 이두 2.5세트');
      expect(muscleSetsSummary(l, {}), isNull);

      final h = t.ensureSemantics();
      await t.pumpWidget(
        _app(Scaffold(body: MuscleMap(intensity: const {'CHEST': 1}, semanticsLabel: l.muscleMapSemantics(text!)))),
      );
      expect(find.bySemanticsLabel(RegExp('가슴 8세트, 등 6세트')), findsOneWidget);
      h.dispose();
    });

    test('normalizeMuscleSets는 최댓값을 1로 맞추고 모르는 키를 뺀다', () {
      final n = normalizeMuscleSets({'CHEST': 8, 'BACK': 4, 'ZZZ': 99, 'ABS': 0});
      expect(n, {'CHEST': 1.0, 'BACK': 0.5});
    });
  });

  group('세 화면에 근육 지도가 있다', () {
    testWidgets('시작 전 미리보기', (t) async {
      _narrow(t);
      final bench = Exercise(
        id: 'b',
        nameKo: '벤치 프레스',
        type: ExerciseType.BARBELL,
        primaryMuscle: Muscle.CHEST,
        secondaryMuscles: const [Muscle.TRICEPS],
        builtIn: true,
        updatedAt: DateTime.utc(2026),
      );
      final data = StartPreviewData(
        title: '데이 A',
        items: [
          PreviewExercise(name: '벤치 프레스', exercise: bench, sets: [for (var i = 0; i < 4; i++) const PreviewSet()]),
        ],
      );
      final h = t.ensureSemantics();
      await t.pumpWidget(
        _app(
          Builder(
            builder: (c) => TextButton(
              onPressed: () => showStartPreview(c, data: data, askReadiness: false),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await _settle(t);
      expect(find.byKey(const Key('muscle-map')), findsOneWidget);
      expect(find.byKey(const Key('preview-bar-CHEST')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('가슴 4세트, 삼두 2세트')), findsOneWidget);
      expect(t.takeException(), isNull);
      h.dispose();
    });

    testWidgets('홈 근육 회복 카드: 회복 안 된 부위를 칠한 지도가 보인다', (t) async {
      _narrow(t);
      final h = Harness();
      final noon = DateTime.utc(2026, 11, 26, 9);
      final at = noon.subtract(const Duration(hours: 24));
      h.now = at;
      final s = await h.sessions.startSession(tz: 'Asia/Seoul');
      final se = await h.sessions.addExercise(s.id, squat.id);
      for (var i = 0; i < 4; i++) {
        await h.sessions.addSet(se.id, WorkoutSet(id: 'ws$i', position: i, weightKg: 100, reps: 5, completedAt: at));
      }
      await h.sessions.endSession(s.id);
      h.now = noon;
      await h.pump(t);
      await _settle(t);
      expect(find.byKey(const Key('home-recovery-card')), findsOneWidget);
      expect(find.byKey(const Key('muscle-map')), findsOneWidget);
      expect(find.text('진할수록 회복이 더 필요해요'), findsOneWidget);
      expect(find.byKey(const Key('recovery-row-tomorrow')), findsOneWidget);
    });

    testWidgets('부위별 볼륨: 최근 주 기준 지도', (t) async {
      _narrow(t);
      const data = WeeklyVolume([
        WeekVolume(
          weekStart: '2026-11-23',
          totalSets: 14,
          muscles: [
            MuscleVolume(muscle: 'CHEST', sets: 8, volumeKg: 3000),
            MuscleVolume(muscle: 'BACK', sets: 6, volumeKg: 2000),
          ],
        ),
      ]);
      await t.pumpWidget(
        _app(const MuscleVolumePage(), overrides: [weeklyVolumeProvider.overrideWith((ref) async => data)]),
      );
      await _settle(t);
      expect(find.byKey(const Key('muscle-map')), findsOneWidget);
      expect(find.byKey(const Key('volume-chart')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
