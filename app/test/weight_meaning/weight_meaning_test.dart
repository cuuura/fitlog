// 무게 의미·1RM 신뢰도(v1.2 3단계): DTO 관대한 파싱, 시트 저장 패치, 꼬리표, lowerIsBetter, 오래된 1RM 안내.
import 'dart:convert';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/api/stats_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/pr_calc.dart';
import 'package:fitlog/core/pr_lower.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/one_rm_notice.dart';
import 'package:fitlog/core/ui/weight_meaning.dart';
import 'package:fitlog/features/session/session_controller.dart' show exerciseMapProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Exercise ex(String id, {WeightMeaning? meaning}) => Exercise(
  id: id,
  nameKo: '종목',
  type: ExerciseType.DUMBBELL,
  primaryMuscle: Muscle.CHEST,
  weightMeaning: meaning,
  builtIn: true,
  updatedAt: DateTime.utc(2026, 12, 2),
);

Widget host(Widget child) => app(Scaffold(body: child));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('DTO', () {
    test('Settings: exerciseWeightMeanings 관대한 파싱, PUT 본문에서 제외', () {
      final s = Settings.fromJson({
        'exerciseWeightMeanings': {'a': 'ASSISTED', 'b': 'NORMAL', 'c': 'WEIRD', 'd': null, 'e': 'PER_HAND'},
      });
      expect(s.exerciseWeightMeanings, {'a': 'ASSISTED', 'b': 'NORMAL', 'e': 'PER_HAND'});
      expect(s.toPutJson().containsKey('exerciseWeightMeanings'), isFalse);
      expect(Settings.fromJson(const {}).exerciseWeightMeanings, isEmpty);
    });

    test('Exercise.weightMeaning: 없음·NORMAL·모르는 값은 null', () {
      Map<String, Object?> base(Object? m) => {
        'id': 'x',
        'nameKo': 'x',
        'type': 'DUMBBELL',
        'primaryMuscle': 'CHEST',
        'builtIn': true,
        'updatedAt': '2026-12-02T00:00:00Z',
        'weightMeaning': m,
      };
      expect(Exercise.fromJson(base('PER_HAND')).weightMeaning, WeightMeaning.PER_HAND);
      expect(Exercise.fromJson(base('ASSISTED')).weightMeaning, WeightMeaning.ASSISTED);
      expect(Exercise.fromJson(base(null)).weightMeaning, isNull);
      expect(Exercise.fromJson(base('NORMAL')).weightMeaning, isNull);
      expect(Exercise.fromJson(base('NEW_THING')).weightMeaning, isNull);
      expect(ex('a', meaning: WeightMeaning.PER_HAND).toJson()['weightMeaning'], 'PER_HAND');
      expect(ex('a').toJson().containsKey('weightMeaning'), isFalse);
    });

    test('ExerciseRecords: lowerIsBetter·freshness, 없으면 기본값', () {
      final r = ExerciseRecords.fromJson({
        'exerciseId': 'x',
        'formula': 'EPLEY',
        'lowerIsBetter': true,
        'currentOneRm': {
          'oneRmKg': 100,
          'source': 'MEASURED',
          'ageDays': 240,
          'confidence': 'LOW',
          'recentEstimateKg': 85.5,
          'staleWarning': {'code': 'STALE_ONE_RM', 'message': '오래됨'},
        },
      });
      expect(r.lowerIsBetter, isTrue);
      expect(r.freshness.ageDays, 240);
      expect(r.freshness.confidence, OneRmConfidence.LOW);
      expect(r.freshness.recentEstimateKg, 85.5);
      expect(r.freshness.staleWarning, '오래됨');
      final old = ExerciseRecords.fromJson({'exerciseId': 'x', 'formula': 'EPLEY'});
      expect(old.lowerIsBetter, isFalse);
      expect(old.freshness.isEmpty, isTrue);
    });

    test('SuggestItem: staleWarning이 문자열·true·모르는 confidence여도 예외 없음', () {
      Map<String, Object?> item(Object? w, Object? c) => {
        'key': 'squat',
        'exerciseId': 'e',
        'needs': 'TM',
        'staleWarning': w,
        'confidence': c,
        'ageDays': 200.0,
      };
      expect(SuggestItem.fromJson(item('STALE', 'HIGH')).freshness.staleWarning, 'STALE');
      expect(SuggestItem.fromJson(item(true, 'MAYBE')).freshness.staleWarning, '');
      expect(SuggestItem.fromJson(item(true, 'MAYBE')).freshness.confidence, isNull);
      expect(SuggestItem.fromJson(item(null, null)).freshness.staleWarning, isNull);
    });

    test('lowerIsBetter: 비교 PR은 낮은 값이 PR, 로컬 PR 계산도 같다', () {
      ExerciseComparison cmp(bool lower) => ExerciseComparison.fromJson({
        'exerciseId': 'x',
        'lowerIsBetter': lower,
        'current': {'sessionId': 's', 'startedAt': '2026-12-02T00:00:00Z', 'topWeightKg': 30, 'setCount': 1, 'volumeKg': 0},
        'bestWeight': {'weightKg': 35, 'reps': 5, 'sessionId': 's0', 'setId': 'x', 'achievedAt': '2026-11-01T00:00:00Z'},
      });
      expect(cmp(true).isWeightPr, isTrue);
      expect(cmp(false).isWeightPr, isFalse);
      PrSet p(String s, int day, double w) =>
          PrSet(sessionId: s, startedAt: DateTime.utc(2026, 12, day), exerciseId: 'a', weightKg: w, reps: 5);
      final sets = [p('s1', 1, 40), p('s2', 2, 35), p('s3', 3, 37.5)];
      expect(prCountsWithLower(sets, E1rmFormula.EPLEY, {'a'}), {'s1': 1, 's2': 1});
      expect(prCountsWithLower(sets, E1rmFormula.EPLEY, const {}), prCountsBySession(sets, E1rmFormula.EPLEY));
    });
  });

  group('effective meaning', () {
    test('덮어쓰기 > 종목 기본값 > 보통, NORMAL은 보통으로 덮어씀', () {
      expect(effectiveWeightMeaning(const {}, 'a', WeightMeaning.PER_HAND), WeightMeaning.PER_HAND);
      expect(effectiveWeightMeaning(const {'a': 'NORMAL'}, 'a', WeightMeaning.PER_HAND), isNull);
      expect(effectiveWeightMeaning(const {'a': 'ASSISTED'}, 'a', null), WeightMeaning.ASSISTED);
    });
  });

  group('WeightMeaningSheet / tag', () {
    late FakeAdapter a;
    late ProviderContainer c;

    Future<void> open(WidgetTester t, {WeightMeaning? def}) async {
      const settings = Settings();
      SharedPreferences.setMockInitialValues({settingsCacheKey: jsonEncode(settings.toJson())});
      a = FakeAdapter((o) async => json(settings.toJson()));
      c = authContainer(
        adapter: a,
        extra: [
          authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut)),
          exerciseMapProvider.overrideWith((ref) => Stream.value({'ex-1': ex('ex-1', meaning: def)})),
        ],
      );
      c.read(settingsProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpWidget(
        containerApp(
          c,
          Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  const WeightMeaningTag(exerciseId: 'ex-1'),
                  TextButton(
                    key: const Key('open'),
                    onPressed: () => showWeightMeaningSheet(ctx, exerciseId: 'ex-1', exerciseName: '덤벨 프레스'),
                    child: const Text('open'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(t);
    }

    testWidgets('한 손을 고르고 저장하면 merge-patch가 나간다', (t) async {
      await open(t);
      expect(find.byKey(const Key('wm-tag')), findsNothing);
      await t.tap(find.byKey(const Key('open')));
      await settle(t);
      await t.tap(find.byKey(const Key('wm-per-hand')));
      await settle(t, 2);
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightMeanings': {'ex-1': 'PER_HAND'},
      });
      expect(c.read(settingsProvider).exerciseWeightMeanings['ex-1'], 'PER_HAND');
      expect(find.text('한 손'), findsOneWidget, reason: '저장하면 꼬리표가 생긴다');
    });

    testWidgets('기본값이 한 손인 종목을 보통으로 바꾸면 NORMAL', (t) async {
      await open(t, def: WeightMeaning.PER_HAND);
      expect(find.text('한 손'), findsOneWidget);
      await t.tap(find.byKey(const Key('open')));
      await settle(t);
      await t.tap(find.byKey(const Key('wm-normal')));
      await settle(t, 2);
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightMeanings': {'ex-1': 'NORMAL'},
      });
      expect(find.byKey(const Key('wm-tag')), findsNothing);
    });

    testWidgets('보조 종목에는 보조 꼬리표', (t) async {
      await open(t, def: WeightMeaning.ASSISTED);
      expect(find.text('보조'), findsOneWidget);
    });
  });

  group('OneRmNotice', () {
    testWidgets('staleWarning이면 주황 안내와 최근 추정, LOW면 추정 꼬리표', (t) async {
      await t.pumpWidget(
        host(
          const OneRmNotice(
            freshness: OneRmFreshness(
              ageDays: 240,
              confidence: OneRmConfidence.LOW,
              recentEstimateKg: 92.5,
              staleWarning: 'x',
            ),
          ),
        ),
      );
      expect(find.text('1RM이 8개월 전 값이에요. 최근 기록으로는 약 92.5 kg'), findsOneWidget);
      expect(find.byKey(const Key('onerm-low-tag')), findsOneWidget);
      expect(find.text('추정'), findsOneWidget);
    });

    testWidgets('경고도 LOW도 없으면 아무것도 그리지 않는다', (t) async {
      await t.pumpWidget(host(const OneRmNotice(freshness: OneRmFreshness(confidence: OneRmConfidence.HIGH, ageDays: 30))));
      expect(find.byKey(const Key('onerm-stale-notice')), findsNothing);
      expect(find.byKey(const Key('onerm-low-tag')), findsNothing);
    });
  });
}
