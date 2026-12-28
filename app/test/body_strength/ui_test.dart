// 신체·근력 수치 화면(body-strength.md §6): 시트 검증·20% 확인, 환산 미리보기·저장, TM 제안 수락→adjust,
// 첫 설정 건너뛰기, 출처 라벨(환산·다른 종목에서 유추).
import 'package:fitlog/core/api/api_client.dart' show ApiException;
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/first_setup.dart';
import 'package:fitlog/core/big3.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fitlog/data/memory/memory_repositories.dart' show NoopSyncService;

import '../support/app_env.dart';

final _sq = big3Lifts[0].id, _bn = big3Lifts[1].id;

AppEnv _env({Settings settings = const Settings()}) => AppEnv(
  settings: settings,
  start: DateTime.utc(2026, 11, 28, 3),
  seed: [exercise(_sq, '스쿼트', ExerciseType.BARBELL, Muscle.QUADS), exercise(_bn, '벤치프레스', ExerciseType.BARBELL, Muscle.CHEST)],
);

Future<void> _enter(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

void main() {
  group('신체 수치 시트', () {
    testWidgets('범위 밖은 저장되지 않고, 하나만 있어도 저장된다', (t) async {
      final e = _env(settings: const Settings(heightCm: 180));
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-body-add');
      // 아무것도 안 넣고 저장 → 한 가지 이상
      await _tap(t, 'body-edit-save');
      expect(find.text('체중·체지방률·골격근량 중 하나는 입력해 주세요.'), findsOneWidget);
      // 범위 밖
      await _enter(t, 'body-edit-weight', '301');
      await _enter(t, 'body-edit-fat', '2');
      await _tap(t, 'body-edit-save');
      expect(find.textContaining('20~300 kg'), findsOneWidget);
      expect(find.textContaining('3~60 %'), findsOneWidget);
      expect(find.byKey(const Key('body-edit-save')), findsOneWidget, reason: '시트 유지');
      expect((await e.body.watchMeasurements().first), isEmpty);
      // 체지방률만
      await _enter(t, 'body-edit-weight', '');
      await _enter(t, 'body-edit-fat', '18.5');
      await _tap(t, 'body-edit-save');
      expect(find.byKey(const Key('body-edit-save')), findsNothing, reason: '저장하면 닫힘');
      final saved = (await e.body.watchMeasurements().first).single;
      expect((saved.weightKg, saved.bodyFatPct, saved.skeletalMuscleKg), (null, 18.5, null));
      expect(find.byKey(const Key('me-body-fat')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('me-body-fat')), matching: find.text('18.5')), findsOneWidget);
    });

    testWidgets('직전 값과 20% 넘게 다르면 맞나요? 확인, 취소하면 저장 안 함', (t) async {
      final e = _env();
      await e.body.add(BodyMeasurement(id: 'b0', measuredAt: DateTime.utc(2026, 11, 20), weightKg: 80));
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-body-add');
      await _enter(t, 'body-edit-weight', '100');
      await _tap(t, 'body-edit-save');
      expect(find.byKey(const Key('body-jump-ok')), findsOneWidget);
      expect(find.textContaining('많이 달라요'), findsOneWidget);
      await t.tap(find.text('취소'));
      await settle(t);
      expect((await e.body.watchMeasurements().first).length, 1);
      // 맞아요 → 저장
      await _tap(t, 'body-edit-save');
      await _tap(t, 'body-jump-ok');
      final list = await e.body.watchMeasurements().first;
      expect(list.length, 2);
      expect(list.first.weightKg, 100);
      // 20% 이내는 묻지 않는다
      await _tap(t, 'me-body-add');
      await _enter(t, 'body-edit-weight', '101');
      await _tap(t, 'body-edit-save');
      expect(find.byKey(const Key('body-jump-ok')), findsNothing);
      expect((await e.body.watchMeasurements().first).length, 3);
    });

    testWidgets('내 수치 카드: BMI 분류와 근육량 한 줄', (t) async {
      final e = _env(settings: const Settings(heightCm: 178));
      await e.body.add(BodyMeasurement(id: 'b', measuredAt: DateTime.utc(2026, 11, 25), weightKg: 78.4));
      await e.pump(t, initial: Routes.me);
      expect(find.text('내 수치'), findsOneWidget);
      expect(find.text('24.7'), findsOneWidget);
      expect(find.text('비만 전 단계'), findsOneWidget);
      expect(find.text('근육량이 많으면 높게 나와요'), findsOneWidget);
    });
  });

  group('1RM 시트', () {
    Future<void> openCalc(WidgetTester t, AppEnv e) async {
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-big3-add');
      await _tap(t, 'onerm-mode-calc');
    }

    testWidgets('환산: 기본 Epley 미리보기, 저장하면 환산 방식·횟수·근거 무게가 남는다', (t) async {
      final e = _env();
      await openCalc(t, e);
      expect(find.byKey(const Key('onerm-reps')), findsOneWidget);
      await _enter(t, 'onerm-weight', '100');
      await _enter(t, 'onerm-reps', '5');
      expect(find.textContaining('116.7'), findsOneWidget);
      await _tap(t, 'onerm-save');
      final m = e.records.measured[_sq]!.single;
      expect((m.weightKg, m.method, m.reps, m.sourceWeightKg), (116.7, OneRmMethod.CALCULATED, 5, 100));
      e.router.go(Routes.exerciseRecords(_sq));
      await settle(t);
      expect(find.textContaining('×5회'), findsOneWidget, reason: '이력 줄에 환산 근거');
    });

    testWidgets('환산: 설정 추정식을 따른다(Brzycki), 횟수 범위 검증', (t) async {
      final e = _env(settings: const Settings(e1rmFormula: E1rmFormula.BRZYCKI));
      await openCalc(t, e);
      await _enter(t, 'onerm-weight', '100');
      await _enter(t, 'onerm-reps', '5');
      expect(find.textContaining('112.5'), findsOneWidget);
      await _enter(t, 'onerm-reps', '11');
      await _tap(t, 'onerm-save');
      expect(find.text('횟수는 1~10회로 입력해 주세요.'), findsOneWidget);
      expect(e.records.measured[_sq], isNull);
    });

    testWidgets('실측: 범위(1~500kg) 밖은 저장 불가, 저장은 TESTED', (t) async {
      final e = _env();
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-big3-add');
      await _enter(t, 'onerm-weight', '501');
      await _tap(t, 'onerm-save');
      expect(find.textContaining('1~500 kg'), findsOneWidget);
      await _enter(t, 'onerm-weight', '140');
      await _tap(t, 'onerm-save');
      final m = e.records.measured[_sq]!.single;
      expect((m.weightKg, m.method, m.reps), (140, OneRmMethod.TESTED, null));
    });
  });

  group('TM 제안', () {
    Instance inst() => Instance(
      id: 'i1',
      programId: 'p',
      name: '5x5',
      status: InstanceStatus.ACTIVE,
      skipPolicy: SkipPolicy.SHIFT,
      startDate: DateTime(2026, 11, 1),
      state: const InstanceState(tm: {'squat': 125}),
    );

    TmSuggestions sug() => const TmSuggestions(
      oneRmKg: 150,
      suggestions: [
        TmSuggestion(
          instanceId: 'i1',
          programName: '5x5',
          liftKey: 'squat',
          currentTmKg: 125,
          suggestedTmKg: 135,
          tmPercent: 0.9,
        ),
      ],
    );

    Future<void> save150(WidgetTester t, AppEnv e) async {
      await e.pump(t, initial: Routes.me);
      await _tap(t, 'me-big3-add');
      await _enter(t, 'onerm-weight', '150');
      await _tap(t, 'onerm-save');
    }

    testWidgets('수락하면 인스턴스마다 adjust(tm)로 한 번 호출한다', (t) async {
      final e = _env();
      e.programs.instances['i1'] = inst();
      e.programs.tmSuggestionsByExercise[_sq] = sug();
      await save150(t, e);
      expect(e.programs.tmSuggestionCalls.single.oneRmKg, 150);
      expect(find.byKey(const Key('tm-apply')), findsOneWidget);
      expect(find.textContaining('125 → 135'), findsOneWidget);
      await _tap(t, 'tm-apply');
      expect(find.byKey(const Key('tm-apply')), findsNothing);
      final c = e.programs.patchCalls.single;
      expect(c.instanceId, 'i1');
      expect(c.patch.adjustTm, {'squat': 135.0});
      expect(c.patch.toJson()['adjust'], {'tm': {'squat': 135.0}});
    });

    testWidgets('체크를 모두 끄면 바꾸지 않고, 그대로 두기는 호출 없음', (t) async {
      final e = _env();
      e.programs.instances['i1'] = inst();
      e.programs.tmSuggestionsByExercise[_sq] = sug();
      await save150(t, e);
      await t.tap(find.byType(CheckboxListTile));
      await settle(t);
      await _tap(t, 'tm-apply');
      expect(find.byKey(const Key('tm-none')), findsOneWidget);
      await _tap(t, 'tm-skip');
      expect(e.programs.patchCalls, isEmpty);
    });

    testWidgets('오프라인·실패면 조용히 넘어간다(시트 없음, 저장은 유지)', (t) async {
      final e = _env();
      e.programs.tmSuggestionsFailure = const ApiException(code: 'NETWORK', message: 'x');
      await save150(t, e);
      expect(find.byKey(const Key('tm-apply')), findsNothing);
      expect(e.records.measured[_sq]!.single.weightKg, 150);
    });
  });

  group('첫 설정', () {
    testWidgets('로그인 직후 한 번: 건너뛰기하면 다시 안 뜬다', (t) async {
      final e = _env();
      await e.pump(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsOneWidget);
      expect(find.text('기타'), findsNothing);
      await _tap(t, 'first-setup-skip');
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
      expect(await e.body.watchMeasurements().first, isEmpty);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing, reason: '한 번 본 계정');
    });

    testWidgets('이미 값이 있으면 안 띄운다', (t) async {
      final e = _env(settings: const Settings(heightCm: 170));
      await e.pump(t);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
    });

    testWidgets('새 기기(웹): 로컬은 비었어도 서버 설정에 키가 있으면 안 띄운다', (t) async {
      final e = _env()..serverSettings = const Settings(heightCm: 172);
      await e.pump(t);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
    });

    testWidgets('새 기기(웹): 동기화로 내려받은 체중이 있으면 안 띄운다', (t) async {
      final e = _env();
      e.sync = _PullBodySync(e);
      await e.pump(t);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
    });

    testWidgets('새 기기(웹): 서버 기록에 실측 1RM이 있으면 안 띄운다', (t) async {
      final e = _env();
      e.records.recordsByExercise[_bn] = ExerciseRecords(
        exerciseId: _bn,
        formula: 'EPLEY',
        oneRmKg: 100,
        oneRmSource: OneRmSource.MEASURED,
      );
      await e.pump(t);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      expect(find.byKey(const Key('first-setup-skip')), findsNothing);
    });

    testWidgets('입력하고 저장하면 키·체중·1RM(실측)이 저장된다', (t) async {
      final e = _env();
      await e.pump(t);
      e.container.read(firstSetupPendingProvider.notifier).set(true);
      await settle(t);
      await _enter(t, 'first-setup-height', '175');
      await _enter(t, 'first-setup-weight', '70');
      await _enter(t, 'first-setup-squat', '140');
      await t.tap(find.byKey(const Key('first-setup-sex-FEMALE')));
      await t.pump();
      await _tap(t, 'first-setup-save');
      expect(find.byKey(const Key('first-setup-save')), findsNothing);
      expect(e.container.read(settingsProvider).heightCm, 175);
      expect(e.container.read(settingsProvider).sex, Sex.FEMALE);
      expect((await e.body.watchMeasurements().first).single.weightKg, 70);
      final m = e.records.measured[_sq]!.single;
      expect((m.weightKg, m.method), (140, OneRmMethod.TESTED));
    });
  });

  group('출처 라벨', () {
    testWidgets('종목 기록: 다른 종목에서 유추는 회색 라벨과 근거, 환산은 환산', (t) async {
      final e = _env();
      const ohp = ohpExerciseId;
      e.records.recordsByExercise[ohp] = ExerciseRecords(
        exerciseId: ohp,
        formula: 'EPLEY',
        oneRmKg: 65,
        oneRmSource: OneRmSource.INFERRED,
        inferredFrom: _bn,
        inferenceRatio: 0.65,
      );
      e.records.recordsByExercise[_sq] = ExerciseRecords(
        exerciseId: _sq,
        formula: 'EPLEY',
        latestMeasured: OneRmMeasurement(
          id: 'c',
          weightKg: 150,
          measuredAt: DateTime.utc(2026, 11, 20),
          method: OneRmMethod.CALCULATED,
          reps: 5,
          sourceWeightKg: 128,
        ),
      );
      await e.pump(t, initial: Routes.exerciseRecords(ohp));
      expect(find.descendant(of: find.byKey(const Key('records-current-source')), matching: find.text('다른 종목에서 유추')), findsOneWidget);
      expect(find.text('벤치프레스 × 65%'), findsOneWidget);
      e.router.go(Routes.exerciseRecords(_sq));
      await settle(t);
      expect(find.descendant(of: find.byKey(const Key('records-current-source')), matching: find.text('환산')), findsOneWidget);
    });
  });
}

/// 동기화(내려받기)를 하면 서버에 있던 체중 기록이 로컬에 생기는 대역.
class _PullBodySync extends NoopSyncService {
  _PullBodySync(this.e);
  final AppEnv e;
  @override
  Future<void> syncNow() => e.body.add(BodyMeasurement(id: 'srv-1', measuredAt: e.now, weightKg: 70));
}
