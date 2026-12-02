// 3대 수준 배지: 순수 함수 경계값과 MY 카드·3대 화면·웹 3대 화면·설명 시트.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/big3.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/analysis/analysis_repository.dart';
import 'package:fitlog/features/me/big3_logic.dart';
import 'package:fitlog/features/web/web_mode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';
import '../v15_analysis/fake_analysis.dart';
import 'big3_pages_test.dart' show FakeRecords, ex;

class _Env extends AppEnv {
  _Env({super.settings})
    : super(
        start: DateTime.utc(2026, 11, 28, 3),
        seed: [ex(big3Lifts[0].id, '스쿼트'), ex(big3Lifts[1].id, '벤치프레스'), ex(big3Lifts[2].id, '데드리프트')],
      ) {
    records = recs;
  }
  final recs = FakeRecords();
}

/// 합계 422.5(140+100+182.5)를 만드는 기록(100은 추정 포함이므로 모두 측정으로).
void _lifts(_Env e) {
  final ids = [big3Lifts[0].id, big3Lifts[1].id, big3Lifts[2].id];
  final kgs = [140.0, 100.0, 182.5];
  for (var i = 0; i < 3; i++) {
    final m = OneRmMeasurement(id: 'm$i', weightKg: kgs[i], measuredAt: DateTime.utc(2026, 11, 20));
    e.recs.recordsByExercise[ids[i]] = ExerciseRecords(exerciseId: ids[i], formula: 'EPLEY', latestMeasured: m);
    e.recs.measured[ids[i]] = [m];
  }
}

Future<_Env> _open(
  WidgetTester t, {
  String initial = '/me',
  Settings settings = const Settings(),
  double? weight = 100,
  Size size = const Size(400, 900),
  double textScale = 1.0,
  bool web = false,
}) async {
  final e = _Env(settings: settings);
  _lifts(e);
  if (weight != null) await e.body.add(BodyMeasurement(id: 'b', measuredAt: DateTime.utc(2026, 11, 25), weightKg: weight));
  await e.pump(
    t,
    initial: initial,
    size: size,
    textScale: textScale,
    extraOverrides: [
      isWebProvider.overrideWithValue(web),
      analysisRepositoryProvider.overrideWithValue(FakeAnalysisRepo()),
      analysisActiveInstanceIdProvider.overrideWith((ref) async => 'inst1'),
    ],
  );
  return e;
}

void main() {
  group('big3Level', () {
    test('남성 경계: 2.0 미만 입문, 2.0 초급, 3.0 중급, 4.0 상급, 5.0 최상급', () {
      Big3Level at(double mult) => big3Level(mult * 100, 100, Sex.MALE)!.level;
      expect(at(1.99), Big3Level.novice);
      expect(at(2.0), Big3Level.beginner);
      expect(at(2.99), Big3Level.beginner);
      expect(at(3.0), Big3Level.intermediate);
      expect(at(4.0), Big3Level.advanced);
      expect(at(4.99), Big3Level.advanced);
      expect(at(5.0), Big3Level.elite);
      expect(at(7.0), Big3Level.elite);
    });

    test('여성 경계 1.2 / 2.0 / 2.8 / 3.6', () {
      Big3Level at(double mult) => big3Level(mult * 50, 50, Sex.FEMALE)!.level;
      expect(at(1.19), Big3Level.novice);
      expect(at(1.2), Big3Level.beginner);
      expect(at(2.0), Big3Level.intermediate);
      expect(at(2.8), Big3Level.advanced);
      expect(at(3.6), Big3Level.elite);
    });

    test('성별 미입력은 중간값 1.6 / 2.5 / 3.4 / 4.3', () {
      Big3Level at(double mult) => big3Level(mult * 80, 80, null)!.level;
      expect(at(1.59), Big3Level.novice);
      expect(at(1.6), Big3Level.beginner);
      expect(at(2.5), Big3Level.intermediate);
      expect(at(3.4), Big3Level.advanced);
      expect(at(4.3), Big3Level.elite);
      for (var i = 0; i < 4; i++) {
        expect(big3LevelNeutral[i], closeTo((big3LevelMale[i] + big3LevelFemale[i]) / 2, 1e-9));
      }
    });

    test('체중이나 합계가 없거나 0 이하면 null', () {
      expect(big3Level(null, 80, Sex.MALE), isNull);
      expect(big3Level(300, null, Sex.MALE), isNull);
      expect(big3Level(300, 0, Sex.MALE), isNull);
      expect(big3Level(0, 80, Sex.MALE), isNull);
      expect(big3Level(null, null, null), isNull);
    });

    test('다음 단계까지 남은 kg, 최상급은 없음', () {
      final r = big3Level(300, 100, Sex.MALE)!; // 3.0배 중급, 상급(4.0)까지 100
      expect(r.level, Big3Level.intermediate);
      expect(r.next, Big3Level.advanced);
      expect(r.remainingKg, closeTo(100, 1e-9));
      expect(r.multiple, closeTo(3.0, 1e-9));
      final r2 = big3Level(197.5, 100, Sex.MALE)!; // 입문, 초급(200)까지 2.5
      expect(r2.level, Big3Level.novice);
      expect(r2.remainingKg, closeTo(2.5, 1e-9));
      final top = big3Level(600, 100, Sex.MALE)!;
      expect(top.next, isNull);
      expect(top.remainingKg, isNull);
    });
  });

  group('배지 화면', () {
    testWidgets('MY 카드: 남성 422.5/100kg = 4.2배 상급, 최상급까지 +77.5 kg', (t) async {
      await _open(t, settings: const Settings(sex: Sex.MALE));
      expect(find.byKey(const Key('big3-level-badge')), findsOneWidget);
      expect(find.text('상급 · 체중의 4.2배'), findsOneWidget);
      expect(find.text('최상급까지 +77.5 kg'), findsOneWidget);
    });

    testWidgets('성별 미입력이면 중간 기준(4.2배=상급, 최상급 430까지 +7.5 kg)', (t) async {
      await _open(t);
      expect(find.text('상급 · 체중의 4.2배'), findsOneWidget);
      expect(find.text('최상급까지 +7.5 kg'), findsOneWidget);
    });

    testWidgets('체중 기록이 없으면 배지 없음', (t) async {
      await _open(t, weight: null);
      expect(find.byKey(const Key('big3-level-badge')), findsNothing);
      expect(find.text('합계 422.5 kg'), findsOneWidget);
    });

    testWidgets('3대 화면에도 배지, 눌러서 설명 시트(기준표·안내 문구)', (t) async {
      await _open(t, initial: '/me/big3', settings: const Settings(sex: Sex.FEMALE));
      expect(find.text('최상급 · 체중의 4.2배'), findsOneWidget);
      expect(find.text('가장 높은 단계예요'), findsOneWidget);
      await t.tap(find.byKey(const Key('big3-level-badge')));
      await settle(t);
      expect(find.text('3대 수준 기준'), findsOneWidget);
      expect(find.byKey(const Key('big3-level-table')), findsOneWidget);
      expect(find.text('체중 대비 추정이며 공식 기준이 아니에요'), findsOneWidget);
      expect(find.text('3.6배'), findsOneWidget);
      expect(find.text('5.0배'), findsOneWidget);
      await t.tap(find.byKey(const Key('big3-level-close')));
      await settle(t);
      expect(find.text('3대 수준 기준'), findsNothing);
    });

    testWidgets('웹 넓은 화면 3대 화면에도 배지와 시트', (t) async {
      await _open(t, initial: Routes.big3, size: const Size(1280, 800), web: true, settings: const Settings(sex: Sex.MALE));
      expect(find.text('상급 · 체중의 4.2배'), findsOneWidget);
      await t.tap(find.byKey(const Key('big3-level-badge')));
      await settle(t);
      expect(find.text('체중 대비 추정이며 공식 기준이 아니에요'), findsOneWidget);
    });

    // 3대 화면의 종목 줄(기존)은 320dp·1.3배에서 이미 넘쳐서, 그 화면은 글자 1.0배로 확인한다.
    for (final (path, scale) in [('/me', 1.3), ('/me/big3', 1.0)]) {
      testWidgets('320dp에서도 넘치지 않음 ($path, 글자 $scale배)', (t) async {
        await _open(t, initial: path, size: const Size(320, 700), textScale: scale);
        await t.scrollUntilVisible(find.byKey(const Key('big3-level-badge')), 100, scrollable: find.byType(Scrollable).first);
        expect(find.byKey(const Key('big3-level-badge')), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.byKey(const Key('big3-level-badge')));
        await t.pump();
        await t.tap(find.byKey(const Key('big3-level-badge')));
        await settle(t);
        expect(find.byKey(const Key('big3-level-table')), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });
}

