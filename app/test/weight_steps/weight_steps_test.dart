// 종목별 중량 단계: 계산·검증 도우미, 설정 DTO, 저장 메서드, 시트, 세션 카드 메뉴 진입점.
import 'dart:convert';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/ui/weight_step_sheet.dart';
import 'package:fitlog/core/weight_steps.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';
import '../b2/harness.dart';
import '../support/open_session.dart';

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

WeightStepIssueCode? _first(WeightStepDraft d) => validateWeightStep(d).firstOrNull?.code;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('validWeights / weightStepPreview', () {
    test('STEP: min 없으면 step의 배수(0 제외), max까지', () {
      const p = WeightStepProfile(mode: WeightStepMode.STEP, step: 5, max: 25);
      expect(validWeights(p), [5, 10, 15, 20, 25]);
    });

    test('STEP: min이 있으면 min + k*step, 소수 오차 없이', () {
      const p = WeightStepProfile(mode: WeightStepMode.STEP, step: 0.1, min: 0.2, max: 0.5);
      expect(validWeights(p), [0.2, 0.3, 0.4, 0.5]);
      const q = WeightStepProfile(mode: WeightStepMode.STEP, step: 5, min: 30, max: 230, unit: WeightUnit.LB);
      expect(validWeights(q).first, 30);
      expect(validWeights(q).last, 230);
      expect(validWeights(q).length, 41);
    });

    test('STEP: max가 없으면 limit에서 멈추고, step이 0이면 빈 목록', () {
      expect(validWeights(const WeightStepProfile(mode: WeightStepMode.STEP, step: 2.5), limit: 4), [2.5, 5, 7.5, 10]);
      expect(validWeights(const WeightStepProfile(mode: WeightStepMode.STEP, step: 0)), isEmpty);
      expect(validWeights(const WeightStepProfile(mode: WeightStepMode.STEP)), isEmpty);
    });

    test('SEGMENTS: 구간 합집합(라잉 레그컬 예시), min·max로 자른다', () {
      const segs = [
        WeightStepSegment(from: 15, to: 50, step: 5),
        WeightStepSegment(from: 60, to: 170, step: 10),
      ];
      final all = validWeights(const WeightStepProfile(mode: WeightStepMode.SEGMENTS, segments: segs));
      expect(all.take(3), [15, 20, 25]);
      expect(all.contains(50), isTrue);
      expect(all.contains(55), isFalse);
      expect(all.contains(60), isTrue);
      expect(all.last, 170);
      final cut = validWeights(const WeightStepProfile(mode: WeightStepMode.SEGMENTS, segments: segs, min: 20, max: 60));
      expect(cut, [20, 25, 30, 35, 40, 45, 50, 60]);
    });

    test('LIST: 오름차순·중복 제거', () {
      expect(validWeights(const WeightStepProfile(mode: WeightStepMode.LIST, values: [14, 10, 12, 10])), [10, 12, 14]);
    });

    test('미리보기: 짧으면 전부, 길면 앞 9개 … 끝 3개, 상한 없는 STEP은 … 만', () {
      expect(
        weightStepPreview(const WeightStepProfile(mode: WeightStepMode.LIST, values: [10, 12.5, 14])),
        '10 · 12.5 · 14',
      );
      const seg = WeightStepProfile(
        mode: WeightStepMode.SEGMENTS,
        segments: [WeightStepSegment(from: 15, to: 50, step: 5), WeightStepSegment(from: 60, to: 170, step: 10)],
      );
      expect(weightStepPreview(seg), '15 · 20 · 25 · 30 · 35 · 40 · 45 · 50 · 60 … 150 · 160 · 170');
      expect(weightStepPreview(const WeightStepProfile(mode: WeightStepMode.STEP, step: 5)), '5 · 10 · 15 · 20 · 25 · 30 · 35 · 40 · 45 …');
      expect(weightStepPreview(const WeightStepProfile(mode: WeightStepMode.STEP)), '');
    });
  });

  group('validateWeightStep', () {
    test('정상 초안은 오류가 없고 프로필로 바뀐다', () {
      const d = WeightStepDraft(mode: WeightStepMode.STEP, step: 5, min: 15, max: 170);
      expect(validateWeightStep(d), isEmpty);
      expect(d.toProfile(), const WeightStepProfile(mode: WeightStepMode.STEP, step: 5, min: 15, max: 170));
    });

    test('STEP: 단위가 없거나 0 이하', () {
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP)), WeightStepIssueCode.number);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 0)), WeightStepIssueCode.stepPositive);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: -5)), WeightStepIssueCode.stepPositive);
    });

    test('숫자 범위: 0~1000, 소수 둘째 자리까지', () {
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 5, max: 1000.5)), WeightStepIssueCode.range);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 5, max: 1000)), isNull);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 1.005)), WeightStepIssueCode.range);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 1.25)), isNull);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 5, min: -1)), WeightStepIssueCode.range);
    });

    test('min > max, 글자 오류', () {
      expect(
        validateWeightStep(const WeightStepDraft(mode: WeightStepMode.STEP, step: 5, min: 50, max: 40)),
        [const WeightStepIssue(WeightStepIssueCode.minMax)],
      );
      expect(_first(const WeightStepDraft(mode: WeightStepMode.STEP, step: 5, bad: true)), WeightStepIssueCode.number);
    });

    test('SEGMENTS: 개수 1~10, from<to, step>0, 겹침·순서', () {
      WeightStepSegmentDraft g(double f, double t, double s) => WeightStepSegmentDraft(from: f, to: t, step: s);
      expect(_first(const WeightStepDraft(mode: WeightStepMode.SEGMENTS)), WeightStepIssueCode.segmentCount);
      expect(
        _first(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: List.generate(11, (i) => g(i * 10.0, i * 10.0 + 5, 1)))),
        WeightStepIssueCode.segmentCount,
      );
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: List.generate(10, (i) => g(i * 10.0, i * 10.0 + 5, 1)))),
        isEmpty,
      );
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: [g(50, 50, 5)])),
        [const WeightStepIssue(WeightStepIssueCode.segmentFromTo, index: 0)],
      );
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: [g(10, 50, 0)])),
        [const WeightStepIssue(WeightStepIssueCode.stepPositive, index: 0)],
      );
      // 겹침(50이 두 구간에 걸침)과 내림차순
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: [g(15, 50, 5), g(50, 100, 10)])),
        [const WeightStepIssue(WeightStepIssueCode.segmentOrder, index: 1)],
      );
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: [g(60, 170, 10), g(15, 50, 5)])),
        [const WeightStepIssue(WeightStepIssueCode.segmentOrder, index: 1)],
      );
      expect(
        validateWeightStep(WeightStepDraft(mode: WeightStepMode.SEGMENTS, segments: [g(15, 50, 5), const WeightStepSegmentDraft(from: 60)])),
        [const WeightStepIssue(WeightStepIssueCode.number, index: 1)],
      );
    });

    test('LIST: 1~60개, 양수', () {
      expect(_first(const WeightStepDraft(mode: WeightStepMode.LIST)), WeightStepIssueCode.valueCount);
      expect(
        _first(WeightStepDraft(mode: WeightStepMode.LIST, values: List.generate(61, (i) => i + 1.0))),
        WeightStepIssueCode.valueCount,
      );
      expect(validateWeightStep(WeightStepDraft(mode: WeightStepMode.LIST, values: List.generate(60, (i) => i + 1.0))), isEmpty);
      expect(
        validateWeightStep(const WeightStepDraft(mode: WeightStepMode.LIST, values: [10, 0])),
        [const WeightStepIssue(WeightStepIssueCode.valuePositive, index: 1)],
      );
      // LIST에서는 min·max를 보지 않는다.
      expect(validateWeightStep(const WeightStepDraft(mode: WeightStepMode.LIST, values: [10], min: 50, max: 1)), isEmpty);
    });

    test('toProfile은 현재 모드에 안 쓰는 값을 버린다', () {
      const d = WeightStepDraft(
        mode: WeightStepMode.LIST,
        step: 5,
        min: 1,
        segments: [WeightStepSegmentDraft(from: 1, to: 2, step: 1)],
        values: [10, 12],
      );
      expect(d.toProfile().toJson(), {
        'unit': 'KG',
        'mode': 'LIST',
        'values': [10.0, 12.0],
      });
    });
  });

  group('Settings.exerciseWeightSteps', () {
    test('왕복: 모든 모드를 읽고 toJson으로 되돌린다', () {
      final j = {
        'exerciseWeightSteps': {
          'a': {'unit': 'KG', 'mode': 'STEP', 'step': 5, 'min': 15, 'max': 170},
          'b': {
            'unit': 'LB',
            'mode': 'SEGMENTS',
            'segments': [
              {'from': 15, 'to': 50, 'step': 5},
              {'from': 60, 'to': 170, 'step': 10},
            ],
          },
          'c': {'unit': 'KG', 'mode': 'LIST', 'values': [10, 12, 14, 16]},
        },
      };
      final s = Settings.fromJson(j);
      expect(s.exerciseWeightSteps.keys, ['a', 'b', 'c']);
      expect(s.exerciseWeightSteps['b']!.unit, WeightUnit.LB);
      expect(s.exerciseWeightSteps['b']!.segments.last, const WeightStepSegment(from: 60, to: 170, step: 10));
      final back = Settings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>);
      expect(back.exerciseWeightSteps, s.exerciseWeightSteps);
    });

    test('모르는 필드는 무시, 모르는 mode·unit 항목과 깨진 항목은 건너뛰고, 없으면 빈 맵', () {
      expect(Settings.fromJson(const {}).exerciseWeightSteps, isEmpty);
      expect(Settings.fromJson({'exerciseWeightSteps': null}).exerciseWeightSteps, isEmpty);
      final s = Settings.fromJson({
        'exerciseWeightSteps': {
          'ok': {'mode': 'STEP', 'step': 5, 'future': 'x', 'nested': {'a': 1}},
          'badMode': {'mode': 'MAGIC', 'step': 5},
          'badUnit': {'unit': 'STONE', 'mode': 'STEP', 'step': 5},
          'nullVal': null,
          'junk': 3,
          'brokenList': {'mode': 'LIST', 'values': ['x']},
        },
      });
      expect(s.exerciseWeightSteps.keys, ['ok']);
      expect(s.exerciseWeightSteps['ok']!.unit, WeightUnit.KG);
    });

    test('일반 PUT 본문(toPutJson)에는 없다', () {
      final j = const Settings(
        exerciseWeightSteps: {'a': WeightStepProfile(mode: WeightStepMode.STEP, step: 5)},
      ).toPutJson();
      expect(j.containsKey('exerciseWeightSteps'), isFalse);
    });
  });

  group('SettingsController.setExerciseWeightStep', () {
    late FakeAdapter a;
    ProviderContainer make() => authContainer(
      adapter: a,
      extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))],
    );
    setUp(() {
      a = FakeAdapter((o) async => o.method == 'PUT' ? json(const Settings().toJson()) : json(const Settings().toJson()));
    });

    test('merge-patch로 그 종목만 보내고, 성공하면 로컬 상태·캐시를 갱신한다', () async {
      const p = WeightStepProfile(mode: WeightStepMode.STEP, step: 5, min: 15);
      final c = make();
      await c.read(settingsProvider.notifier).setExerciseWeightStep('ex-1', p);
      expect(a.log.single.data, {
        'exerciseWeightSteps': {'ex-1': p.toJson()},
      });
      expect(c.read(exerciseWeightStepProvider('ex-1')), p);
      expect(c.read(exerciseWeightStepProvider('ex-2')), isNull);
      expect(c.read(exerciseWeightStepProvider(null)), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(settingsCacheKey)!)['exerciseWeightSteps']['ex-1']['step'], 5);
    });

    test('null이면 키를 null로 보내 지우고 로컬에서도 뺀다', () async {
      final c = make();
      final n = c.read(settingsProvider.notifier);
      await n.setExerciseWeightStep('ex-1', const WeightStepProfile(mode: WeightStepMode.LIST, values: [10]));
      await n.setExerciseWeightStep('ex-1', null);
      expect(a.log.last.data, {
        'exerciseWeightSteps': {'ex-1': null},
      });
      expect(c.read(settingsProvider).exerciseWeightSteps, isEmpty);
    });

    test('서버가 거부하면 예외를 던지고 상태는 그대로', () async {
      a.handler = (o) => errorBody(500, 'X');
      final c = make();
      await expectLater(
        c.read(settingsProvider.notifier).setExerciseWeightStep('ex-1', const WeightStepProfile(mode: WeightStepMode.STEP, step: 5)),
        throwsA(anything),
      );
      expect(c.read(exerciseWeightStepProvider('ex-1')), isNull);
    });
  });

  group('WeightStepSheet', () {
    late FakeAdapter a;
    late ProviderContainer c;

    Future<void> openSheet(WidgetTester t, {Settings settings = const Settings()}) async {
      SharedPreferences.setMockInitialValues({settingsCacheKey: jsonEncode(settings.toJson())});
      a = FakeAdapter((o) async => json(settings.toJson()));
      c = authContainer(
        adapter: a,
        extra: [authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut))],
      );
      c.read(settingsProvider); // 캐시 로드 시작
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpWidget(
        containerApp(
          c,
          Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                key: const Key('open'),
                onPressed: () => showWeightStepSheet(ctx, exerciseId: 'ex-1', exerciseName: '레그컬'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('open')));
      await settle(t);
    }

    String preview(WidgetTester t) => t.widget<Text>(find.byKey(const Key('ws-preview'))).data!;

    testWidgets('단위 모드: 입력하면 미리보기가 바뀌고 저장하면 STEP 패치가 나간다', (t) async {
      await openSheet(t);
      expect(find.byKey(const Key('ws-clear')), findsNothing);
      await t.enterText(find.byKey(const Key('ws-step')), '5');
      await t.enterText(find.byKey(const Key('ws-min')), '15');
      await t.enterText(find.byKey(const Key('ws-max')), '35');
      await settle(t);
      expect(preview(t), '15 · 20 · 25 · 30 · 35 kg');
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightSteps': {
          'ex-1': {'unit': 'KG', 'mode': 'STEP', 'step': 5.0, 'min': 15.0, 'max': 35.0},
        },
      });
      expect(find.byKey(const Key('ws-step')), findsNothing, reason: '저장하면 시트가 닫힌다');
      expect(c.read(exerciseWeightStepProvider('ex-1'))!.max, 35);
    });

    testWidgets('잘못된 값이면 저장하지 않고 한국어 오류를 보인다', (t) async {
      await openSheet(t);
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log, isEmpty);
      expect(find.byKey(const Key('ws-errors')), findsOneWidget);
      expect(find.text('숫자를 입력해 주세요'), findsOneWidget);
      await t.enterText(find.byKey(const Key('ws-step')), '0');
      await settle(t);
      expect(find.text('단위는 0보다 커야 해요'), findsOneWidget);
    });

    testWidgets('구간 모드: 행 추가(최대 10)·삭제, 겹치면 막고 정상이면 SEGMENTS 패치', (t) async {
      await openSheet(t);
      await t.tap(find.byKey(const Key('ws-mode-segments')));
      await settle(t);
      expect(find.byKey(const Key('ws-seg-remove-0')), findsOneWidget);
      expect(t.widget<IconButton>(find.byKey(const Key('ws-seg-remove-0'))).onPressed, isNull, reason: '마지막 한 줄은 못 지움');
      for (var i = 0; i < 9; i++) {
        await t.ensureVisible(find.byKey(const Key('ws-seg-add')));
        await t.tap(find.byKey(const Key('ws-seg-add')));
        await settle(t, 1);
      }
      expect(find.byKey(const Key('ws-seg-from-9')), findsOneWidget);
      expect(t.widget<TextButton>(find.byKey(const Key('ws-seg-add'))).onPressed, isNull, reason: '10개가 상한');
      for (var i = 9; i >= 2; i--) {
        await t.ensureVisible(find.byKey(Key('ws-seg-remove-$i')));
        await t.tap(find.byKey(Key('ws-seg-remove-$i')));
        await settle(t, 1);
      }
      await t.enterText(find.byKey(const Key('ws-seg-from-0')), '15');
      await t.enterText(find.byKey(const Key('ws-seg-to-0')), '50');
      await t.enterText(find.byKey(const Key('ws-seg-step-0')), '5');
      await t.enterText(find.byKey(const Key('ws-seg-from-1')), '50');
      await t.enterText(find.byKey(const Key('ws-seg-to-1')), '170');
      await t.enterText(find.byKey(const Key('ws-seg-step-1')), '10');
      await settle(t);
      await t.ensureVisible(find.byKey(const Key('sheet-submit')));
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log, isEmpty, reason: '50이 두 구간에 걸쳐 겹친다');
      expect(find.text('2번째 구간: 구간이 겹치거나 오름차순이 아니에요'), findsOneWidget);
      await t.enterText(find.byKey(const Key('ws-seg-from-1')), '60');
      await settle(t);
      await t.ensureVisible(find.byKey(const Key('sheet-submit')));
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightSteps': {
          'ex-1': {
            'unit': 'KG',
            'mode': 'SEGMENTS',
            'segments': [
              {'from': 15.0, 'to': 50.0, 'step': 5.0},
              {'from': 60.0, 'to': 170.0, 'step': 10.0},
            ],
          },
        },
      });
    });

    testWidgets('목록 모드: 쉼표로 구분한 값을 정렬·중복 제거해 미리보고 저장한다', (t) async {
      await openSheet(t);
      await t.tap(find.byKey(const Key('ws-mode-list')));
      await settle(t);
      expect(find.byKey(const Key('ws-min')), findsNothing);
      await t.enterText(find.byKey(const Key('ws-values')), '14, 10, 12.5, 10');
      await settle(t);
      expect(preview(t), '10 · 12.5 · 14 kg');
      expect(find.text('4/60개'), findsOneWidget);
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightSteps': {
          'ex-1': {
            'unit': 'KG',
            'mode': 'LIST',
            'values': [14.0, 10.0, 12.5, 10.0],
          },
        },
      });
    });

    testWidgets('종목 단위가 lb면 lb로 입력·저장한다', (t) async {
      await openSheet(t, settings: const Settings(exerciseUnits: {'ex-1': WeightUnit.LB}));
      await t.enterText(find.byKey(const Key('ws-step')), '5');
      await settle(t);
      expect(preview(t), startsWith('5 · 10'));
      expect(preview(t), endsWith(' lb'));
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect((a.log.single.data as Map)['exerciseWeightSteps']['ex-1']['unit'], 'LB');
    });

    testWidgets('이미 있으면 값을 채워 열고, 지우기는 null 패치를 보낸다', (t) async {
      await openSheet(
        t,
        settings: const Settings(
          exerciseWeightSteps: {'ex-1': WeightStepProfile(mode: WeightStepMode.LIST, values: [10, 12, 14])},
        ),
      );
      expect(t.widget<TextField>(find.byKey(const Key('ws-values'))).controller!.text, '10, 12, 14');
      await t.ensureVisible(find.byKey(const Key('ws-clear')));
      await t.tap(find.byKey(const Key('ws-clear')));
      await settle(t);
      expect(a.log.single.data, {
        'exerciseWeightSteps': {'ex-1': null},
      });
      expect(find.byKey(const Key('ws-values')), findsNothing);
      expect(c.read(exerciseWeightStepProvider('ex-1')), isNull);
    });

    testWidgets('서버 오류면 시트를 닫지 않고 오류 문구를 보인다', (t) async {
      await openSheet(t);
      a.handler = (o) => errorBody(500, 'X');
      await t.enterText(find.byKey(const Key('ws-step')), '5');
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      expect(find.text('중량 단계를 저장하지 못했어요'), findsOneWidget);
      expect(find.byKey(const Key('ws-step')), findsOneWidget);
    });
  });

  group('진입점', () {
    testWidgets('진행 중 세션 카드 메뉴에 중량 단계가 있고 시트가 열린다', (t) async {
      final h = Harness();
      await h.pump(t);
      final s0 = await h.sessions.startSession(tz: 'Asia/Seoul');
      final se = await h.sessions.addExercise(s0.id, squat.id);
      await h.sessions.addSet(se.id, const WorkoutSet(id: 'w-sq', position: 0));
      await settle(t);
      await openActiveSession(t);
      await settle(t);
      await t.tap(find.byKey(Key('exercise-menu-${se.id}')));
      await settle(t);
      await t.tap(find.byKey(Key('weight-step-${se.id}')));
      await settle(t);
      expect(find.byKey(const Key('ws-step')), findsOneWidget);
      expect(find.text('스쿼트'), findsWidgets);
    });
  });
}
